local _, Addon = ...
-- luacheck: read globals Constants

-- Bags (live read) plus the container helpers shared with Bank.lua (which loads after this file).
--
-- Evidence (all under references/upstream/Interface/AddOns/):
--  * Bag index enum (Backpack 0 .. Bag_4 4, ReagentBag 5, Keyring -1): Blizzard_APIDocumentationGenerated/
--    BagIndexConstantsDocumentation.lua. Held bags are Backpack..NUM_TOTAL_BAG_FRAMES
--    (NumBagSlots + NumReagentBagSlots): Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua:1-3,80,400.
--    Camelot bag bar has backpack, 4 bag slots, a reagent bag slot and a keyring:
--    Blizzard_MainMenuBarBagButtons/Camelot/MainMenuBarBagButtons.xml:57-78,
--    Camelot/MainMenuBarBagButtons.lua (KEYRING_CONTAINER).
--  * C_Container.GetContainerNumSlots / GetContainerNumFreeSlots / GetContainerItemInfo / HasContainerItem /
--    GetBagName / ContainerIDToInventoryID: ContainerDocumentation.lua (ContainerItemInfo struct at :766);
--    UI use: ContainerFrame.lua:120-126,925,2081 (GetInventoryItemLink("player", ContainerIDToInventoryID(id))),
--    MainMenuBarBagButtons.lua (Shared):273-320.
--  * Ammo: C_Item.GetItemInfoInstant returns classID as 6th value (ItemDocumentation.lua:659-678; used
--    Shared/MainMenuBarBagButtons.lua:257); Enum.ItemClass.Projectile (ItemConstantsDocumentation.lua:282).


local floor = math.floor

-- A State table with the failing API attached (counted by Addon:Tally).
local function stateFrom(result)
    local status = result.status
    if status == "ok" then
        status = "error"
    end
    return { status = status, reason = result.reason or "unexpected value", api = result.api }
end

local function problem(status, reason, api)
    return { status = status, reason = reason, api = api }
end

local function enumName(bagID)
    local index = type(Enum) == "table" and Enum.BagIndex
    if type(index) ~= "table" then return nil end
    for name, value in pairs(index) do
        if value == bagID then return name end
    end
end

-- Returns "item", entry | "empty" | "unreadable", state. Emptiness is never inferred from a nil item info:
-- C_Container.HasContainerItem (non-nilable bool), or membership in GetContainerFreeSlots, decides it.
local function readSlot(self, bagID, slot, ctx)
    local infoApi = "C_Container.GetContainerItemInfo"
    local has = ctx.probe("C_Container.HasContainerItem", bagID, slot)
    local occupied
    if has.status == "ok" and type(has.values[1]) == "boolean" then
        occupied = has.values[1]
    else
        if not ctx.loaded then
            -- Fallback oracle, read once per container: the list of free slot indexes.
            ctx.loaded = true
            local list = self:Val(ctx.probe("C_Container.GetContainerFreeSlots", bagID), 1)
            if type(list) == "table" then
                ctx.freeSet = {}
                for _, index in pairs(list) do
                    if type(index) == "number" then ctx.freeSet[index] = true end
                end
            end
        end
        if ctx.freeSet then
            occupied = not ctx.freeSet[slot]
        end
    end
    if occupied == false then
        return "empty"
    end
    local result = ctx.probe(infoApi, bagID, slot)
    if result.status ~= "ok" then
        if result.status == "not_collected" and occupied == nil then
            local why = self:Describe(has) or "HasContainerItem gave no bool"
            local reason = "no item info and emptiness unconfirmed (" .. why .. ")"
            return "unreadable", problem("not_collected", reason, infoApi)
        elseif result.status == "not_collected" then
            local state = problem("not_collected", "slot holds an item but item info was not returned", infoApi)
            state.occupied = true
            return "unreadable", state
        end
        return "unreadable", stateFrom(result)
    end
    local info = result.values[1]
    if type(info) ~= "table" then
        return "unreadable", problem("error", "unexpected " .. type(info) .. " item info", infoApi)
    end
    local linkName, linkID = self:LinkInfo(info.hyperlink)
    local itemID = type(info.itemID) == "number" and info.itemID or linkID
    if not itemID or itemID <= 0 or itemID % 1 ~= 0 then
        return "unreadable", problem("error", "item info without itemID", infoApi)
    end
    if type(info.stackCount) ~= "number" or info.stackCount < 1 or info.stackCount % 1 ~= 0 then
        return "unreadable", problem("error", "item info without stackCount", infoApi)
    end
    local name = type(info.itemName) == "string" and info.itemName ~= "" and info.itemName or linkName
    local bound
    if type(info.isBound) == "boolean" then bound = info.isBound end
    return "item", {
        slot = slot,
        itemID = itemID,
        name = name,
        count = info.stackCount,
        quality = type(info.quality) == "number" and info.quality or nil,
        locked = info.isLocked == true or nil,
        link = type(info.hyperlink) == "string" and info.hyperlink or nil,
        bound = bound,
        readable = info.isReadable == true or nil,
        loot = info.hasLoot == true or nil,
        noValue = info.hasNoValue == true or nil,
    }
end

-- Bank readiness notifications target a single slot. Use exactly the same guarded occupancy/identity rules.
function Addon:ReadContainerSlot(bagID, slot)
    local function probe(path, ...) return self:Probe(path, ...) end
    local kind, payload = readSlot(self, bagID, slot, { probe = probe })
    if kind == "item" then payload.details = self:ReadContainerItemDetails(payload, bagID, nil, true) end
    return kind, payload
end

-- Reads one container. Returns a small plain table (safe to persist):
--  id, enumName, name, size, free, family, emptySlots{}, items{ {slot,itemID,name,count,quality,link,...} },
--  unreadable{ State+slot }, unreadableCount, sizeState/freeState (State when that value was unreadable),
--  bagItem{itemID,name} / bagItemState.
-- opts.bagItem: also read the bag item equipped in this slot. opts.noTotals: keep out of slot totals.
-- opts.details: read instance tooltips and item values for occupied slots.
function Addon:ReadContainer(bagID, opts)
    opts = opts or {}
    local bag = {
        id = bagID,
        enumName = enumName(bagID),
        items = {},
        emptySlots = {},
        unreadable = {},
        unreadableCount = 0,
        noTotals = opts.noTotals or nil,
        okReads = 0,
    }
    local function probe(path, ...)
        local result = self:Probe(path, ...)
        if result.status == "ok" then bag.okReads = bag.okReads + 1 end
        return result
    end
    local sizeResult = probe("C_Container.GetContainerNumSlots", bagID)
    local size = self:Val(sizeResult, 1)
    if type(size) ~= "number" or size < 0 or size % 1 ~= 0 then
        bag.sizeState = stateFrom(sizeResult)
        if sizeResult.status == "ok" then
            bag.sizeState.reason = "unexpected container size value"
        end
        return bag
    end
    bag.size = size
    if size == 0 then
        bag.free = 0 -- an explicit size of 0 means there is no slot to be free
        return bag
    end

    local nameResult = probe("C_Container.GetBagName", bagID)
    local bagName = self:Val(nameResult, 1)
    if type(bagName) == "string" and bagName ~= "" then
        bag.name = bagName
    end

    local freeResult = probe("C_Container.GetContainerNumFreeSlots", bagID)
    local freeApi = self:Val(freeResult, 1)
    if type(freeApi) == "number" and freeApi >= 0 and freeApi <= size and freeApi == floor(freeApi) then
        bag.family = self:Val(freeResult, 2)
        if type(bag.family) ~= "number" then bag.family = nil end
    else
        bag.freeState = stateFrom(freeResult)
        if freeResult.status == "ok" then bag.freeState.reason = "unexpected free-slot value" end
        freeApi = nil
    end

    if opts.bagItem then
        local inv = self:Val(probe("C_Container.ContainerIDToInventoryID", bagID), 1)
        if type(inv) == "number" then
            local linkResult = probe("GetInventoryItemLink", "player", inv)
            local link = self:Val(linkResult, 1)
            if type(link) == "string" then
                local itemName, itemID = self:LinkInfo(link)
                bag.bagItem = { itemID = itemID, name = itemName }
            else
                bag.bagItemState = stateFrom(linkResult)
            end
        else
            bag.bagItemState = problem("not_collected", "no inventory slot for this container id",
                "C_Container.ContainerIDToInventoryID")
        end
    end

    local ctx = { probe = probe }

    for slot = 1, size do
        local kind, payload = readSlot(self, bagID, slot, ctx)
        if kind == "item" then
            if opts.details then
                payload.details = self:ReadContainerItemDetails(payload, bagID, opts.memo, opts.correlate)
            end
            bag.items[#bag.items + 1] = payload
        elseif kind == "empty" then
            bag.emptySlots[#bag.emptySlots + 1] = slot
        else
            bag.unreadableCount = bag.unreadableCount + 1
            payload.slot = slot
            bag.unreadable[#bag.unreadable + 1] = payload
        end
    end

    if type(freeApi) == "number" then
        bag.free = freeApi
        if bag.unreadableCount == 0 and freeApi ~= #bag.emptySlots then
            bag.freeMismatch = #bag.emptySlots
        end
    elseif bag.unreadableCount == 0 then
        bag.free = #bag.emptySlots
        bag.freeCounted = true
    end
    return bag
end

-- Use the API's opaque item link data, excluding the display name and color.
local function itemPayload(item)
    return item.link and item.link:match("|H([^|]+)|h")
end

local function itemTraits(item)
    return (item.quality and (" quality=" .. item.quality) or " quality=<not_collected>")
        .. (item.bound == true and " bound" or "")
        .. (item.readable and " readable" or "")
        .. (item.loot and " contains loot" or "")
        .. (item.noValue and " no vendor value" or "")
end

local function variantKey(item, payload)
    return table.concat({ item.itemID, tostring(item.quality), tostring(item.bound), tostring(item.readable),
        tostring(item.loot), tostring(item.noValue), payload or "" }, "/")
end

-- Totals and the aggregated item list over a list of bags (as returned by ReadContainer).
function Addon:SummarizeContainers(bags, full)
    local summary = {
        total = 0, free = 0, special = 0, unreadBags = 0, unreadableSlots = 0, freeUnknown = 0, stacks = 0, items = {},
    }
    local byVariant, payloads, distinctPayloads = {}, {}, {}
    for _, bag in ipairs(bags) do
        if type(bag.size) ~= "number" then
            summary.unreadBags = summary.unreadBags + 1
        else
            if not bag.noTotals then
                summary.total = summary.total + bag.size
                if type(bag.free) == "number" then
                    summary.free = summary.free + bag.free
                    if bag.family and bag.family ~= 0 then summary.special = summary.special + bag.free end
                else
                    summary.freeUnknown = summary.freeUnknown + 1
                end
            end
            summary.unreadableSlots = summary.unreadableSlots + bag.unreadableCount
            for _, item in ipairs(bag.items) do
                summary.stacks = summary.stacks + 1
                local id = item.itemID
                local payload = itemPayload(item) or false
                if payloads[id] ~= nil and payloads[id] ~= payload then distinctPayloads[id] = true end
                payloads[id] = payload
                if not full then
                    local key = variantKey(item, payload)
                    local entry = byVariant[key]
                    if not entry then
                        entry = { itemID = id, name = item.name, count = 0, key = key,
                            traits = itemTraits(item), payload = payload }
                        byVariant[key] = entry
                        summary.items[#summary.items + 1] = entry
                    end
                    entry.count = entry.count + item.count
                    entry.name = entry.name or item.name
                end
            end
        end
    end
    table.sort(summary.items, function(a, b)
        if (a.name == nil) ~= (b.name == nil) then return a.name ~= nil end
        if a.name ~= b.name then return a.name < b.name end
        if a.itemID ~= b.itemID then return a.itemID < b.itemID end
        return a.key < b.key
    end)
    summary.distinctPayloads = distinctPayloads
    return summary
end

local function ranges(list)
    local parts, first, prev = {}, nil, nil
    local function flush()
        if first then
            parts[#parts + 1] = first == prev and tostring(first) or (first .. "-" .. prev)
        end
    end
    for _, value in ipairs(list) do
        if prev and value == prev + 1 then
            prev = value
        else
            flush()
            first, prev = value, value
        end
    end
    flush()
    return table.concat(parts, ",")
end

local function itemText(self, name, itemID)
    return (name and self:Clean(name) or "<not_collected: name not cached>") .. " (" .. tostring(itemID) .. ")"
end

local function bagHeader(self, bag)
    local text = "### Bag " .. tostring(bag.id)
    if bag.enumName then text = text .. " [" .. bag.enumName .. "]" end
    if bag.tabName then text = text .. " " .. self:Clean(bag.tabName) end
    if bag.name and bag.name ~= bag.tabName then text = text .. " \"" .. self:Clean(bag.name) .. "\"" end
    if bag.bagItem then
        text = text .. " | bag item: " .. itemText(self, bag.bagItem.name, bag.bagItem.itemID)
    elseif bag.bagItemState then
        text = text .. " | bag item: " .. (self:Describe(bag.bagItemState) or "?")
    end
    return text
end

local function linkText(self, summary, id, payload)
    if summary.distinctPayloads[id] then
        return " link=" .. (payload and self:Clean(payload) or "<not_collected>")
    end
    return ""
end

local function writeStacks(self, out, items, summary)
    local first, last, key, counts, details
    local function flush()
        if not first then return end
        local slots = first.slot == last.slot and tostring(first.slot) or (first.slot .. "-" .. last.slot)
        local stacks = "x" .. table.concat(counts, ", x")
        if #counts > 1 then stacks = stacks .. " (per slot)" end
        local payload = itemPayload(first)
        local link = payload and (" link=" .. self:Clean(payload))
            or linkText(self, summary, first.itemID, payload)
        out:Add("  [" .. slots .. "] " .. itemText(self, first.name, first.itemID) .. " " .. stacks
            .. itemTraits(first) .. (first.locked and " locked" or "") .. link)
        out:Add(details)
    end
    for _, item in ipairs(items) do
        local variant = variantKey(item, itemPayload(item))
        local itemDetails = self:ContainerItemDetailText(item)
        if last and item.slot == last.slot + 1 and variant == key and item.name == first.name
            and item.locked == first.locked and itemDetails == details then
            counts[#counts + 1] = item.count
        else
            flush()
            first, key, counts, details = item, variant, { item.count }, itemDetails
        end
        last = item
    end
    flush()
end

local function unknownSlots(self, bag)
    local statuses, parts = {}, {}
    for _, state in ipairs(bag.unreadable) do
        statuses[state.status] = (statuses[state.status] or 0) + 1
    end
    for _, status in ipairs(self.statusOrder) do
        if statuses[status] then parts[#parts + 1] = status .. "=" .. statuses[status] end
    end
    local rest = bag.unreadableCount - #bag.unreadable
    if rest > 0 then parts[#parts + 1] = "unclassified=" .. rest end
    local detail = #parts > 0 and (" (" .. table.concat(parts, ", ") .. ")") or ""
    return " | unknown slots " .. bag.unreadableCount .. detail
end

-- Prints totals and every container. Summary adds the aggregated item list. opts.afterTotals(summary)
-- (called right after the totals line, used for the ammo line).
function Addon:WriteContainers(out, bags, opts)
    opts = opts or {}
    local full = opts.mode ~= "summary"
    local summary = self:SummarizeContainers(bags, full)

    local line = "slots: " .. summary.free .. " free / " .. summary.total .. " total"
    if summary.freeUnknown == 0 and summary.unreadBags == 0 then
        line = line .. " (" .. (summary.total - summary.free) .. " used)"
    end
    if summary.special > 0 then
        line = line .. "; " .. summary.special .. " of the free slots are in special-family bags (not general space)"
    end
    if summary.freeUnknown > 0 then
        line = line .. " [PARTIAL: free count unreadable for " .. summary.freeUnknown .. " container(s)]"
    end
    if summary.unreadBags > 0 then
        line = line .. " [PARTIAL: " .. summary.unreadBags .. " container(s) unreadable, see below]"
    end
    if summary.unreadableSlots > 0 then
        line = line .. " [PARTIAL: " .. summary.unreadableSlots .. " slot(s) unreadable]"
    end
    out:Add(line)
    if opts.afterTotals then opts.afterTotals(summary) end

    if summary.stacks == 0 then
        out:Add("items: none read (" .. (summary.unreadBags + summary.unreadableSlots > 0
            and "NOT proof of empty: some containers/slots were unreadable" or "all readable slots are empty") .. ")")
    elseif full then
        out:Add("item stacks read: " .. summary.stacks)
    else
        out:Add("items (" .. #summary.items .. " variants in " .. summary.stacks .. " stacks, sorted by name):")
        for _, item in ipairs(summary.items) do
            out:Add("- " .. itemText(self, item.name, item.itemID) .. " x" .. item.count .. item.traits
                .. linkText(self, summary, item.itemID, item.payload))
        end
    end

    for _, bag in ipairs(bags) do
        if type(bag.size) ~= "number" then
            local state = self:Describe(bag.sizeState) or "<not_collected: size unreadable>"
            out:Add(bagHeader(self, bag) .. ": " .. state)
        elseif bag.size == 0 then
            out:Add(bagHeader(self, bag) .. ": size 0 (no container in this slot) | free 0 | unknown slots 0")
        elseif bag.noTotals and bag.unreadableCount == 0 and #bag.emptySlots == bag.size and not bag.freeMismatch then
            out:Add(bagHeader(self, bag) .. " | size " .. bag.size .. " | free " .. bag.size
                .. " | unknown slots 0 | empty keyring")
        else
            local head = bagHeader(self, bag) .. " | size " .. bag.size .. " | free "
                .. (bag.free ~= nil and tostring(bag.free) or (self:Describe(bag.freeState) or "<not_collected>"))
            if bag.freeCounted then head = head .. " (counted)" end
            if bag.family and bag.family ~= 0 then head = head .. " | bagFamily " .. bag.family end
            out:Add(head .. (not full and unknownSlots(self, bag) or ""))
            if bag.freeMismatch then
                out:Add("  [free-slot API and counted empty slots disagree: " .. tostring(bag.free) .. " vs "
                    .. bag.freeMismatch .. "]")
            end
            if full then writeStacks(self, out, bag.items, summary) end
            if full and #bag.emptySlots > 0 then
                out:Add("  empty slots (" .. #bag.emptySlots .. "): " .. ranges(bag.emptySlots))
            end
            if full and bag.unreadableCount > 0 then
                out:Add("  UNREADABLE slots (" .. bag.unreadableCount .. ", not proof of empty):")
                for _, state in ipairs(bag.unreadable) do
                    out:Add("  [" .. tostring(state.slot) .. "] " .. (self:Describe(state) or "?"))
                end
                if bag.unreadableCount > #bag.unreadable then
                    out:Add("  ... " .. (bag.unreadableCount - #bag.unreadable) .. " more unreadable slots")
                end
            end
        end
    end
    return summary
end

-- Held bag ids: Backpack .. (NumBagSlots + NumReagentBagSlots), like the base UI's NUM_TOTAL_BAG_FRAMES loops.
local function bagIDs()
    local index = type(Enum) == "table" and Enum.BagIndex
    if type(index) ~= "table" then
        return nil, "Enum.BagIndex unavailable; bag ids unknown"
    end
    local first = index.Backpack
    if type(first) ~= "number" then
        return nil, "Enum.BagIndex.Backpack unavailable; bag ids unknown"
    end
    local last, source = index.ReagentBag, "Enum.BagIndex.ReagentBag"
    local constants = type(Constants) == "table" and Constants.InventoryConstants
    if type(constants) == "table" and type(constants.NumBagSlots) == "number"
        and type(constants.NumReagentBagSlots) == "number" then
        last = first + constants.NumBagSlots + constants.NumReagentBagSlots
        source = "Constants.InventoryConstants NumBagSlots+NumReagentBagSlots"
    end
    if type(last) ~= "number" or last < first or last - first > 20 then
        return nil, "bag id range unreadable (ReagentBag/InventoryConstants unavailable)"
    end
    local ids = {}
    for id = first, last do ids[#ids + 1] = id end
    return ids, source, type(index.Keyring) == "number" and index.Keyring or nil
end

-- Sum of stacks whose class is Projectile. Only claims "none" when every item type was classified.
local function computeAmmo(self, bags)
    local projectile = type(Enum) == "table" and type(Enum.ItemClass) == "table" and Enum.ItemClass.Projectile
    if type(projectile) ~= "number" then
        return self:State("not_collected", "Enum.ItemClass.Projectile unavailable; items cannot be classified")
    end
    local api = "C_Item.GetItemInfoInstant"
    local ammo, byID, items = { total = 0, items = {}, unclassified = 0 }, {}, {}
    for _, bag in ipairs(bags) do
        for _, item in ipairs(bag.items) do
            local entry = byID[item.itemID]
            if not entry then
                entry = { itemID = item.itemID, name = item.name, count = 0 }
                items[#items + 1], byID[item.itemID] = entry, entry
            end
            entry.count = entry.count + item.count
            entry.name = entry.name or item.name
        end
    end
    for _, item in ipairs(items) do
        local result = self:Probe(api, item.itemID)
        if result.status == "unsupported" then
            local state = self:State("unsupported", "function unavailable at runtime; items cannot be classified")
            state.api = api
            return state
        end
        local classID = self:Val(result, 6)
        if type(classID) ~= "number" then
            ammo.unclassified = ammo.unclassified + 1
        elseif classID == projectile then
            ammo.total = ammo.total + item.count
            ammo.items[#ammo.items + 1] = item
        end
    end
    if ammo.unclassified > 0 then
        ammo.unclassifiedState = problem("not_collected", ammo.unclassified .. " item type(s) not classified", api)
    end
    return ammo
end

local function readBags(self, mode, memo)
    local ids, source, keyring = bagIDs()
    if not ids then
        return self:State("not_collected", source)
    end
    local section = { mode = mode, bagIdSource = source, ids = { ids[1], ids[#ids] }, bags = {} }
    for _, id in ipairs(ids) do
        section.bags[#section.bags + 1] = self:ReadContainer(id, {
            bagItem = id ~= ids[1], details = section.mode == "full", memo = memo,
        })
    end
    if keyring then
        section.bags[#section.bags + 1] = self:ReadContainer(keyring, {
            noTotals = true, details = section.mode == "full", memo = memo,
        })
        section.keyringId = keyring
    end
    section.ammo = computeAmmo(self, section.bags)
    return section
end

local function hasItems(section)
    for _, bag in ipairs(section.bags or {}) do
        if #bag.items > 0 then return true end
    end
    return false
end

-- Every character carries a backpack with slots, so a size of 0 (or none at all) means the client has no bag data.
local function hasBackpack(section)
    local backpack = section.bags and section.bags[1]
    return backpack ~= nil and type(backpack.size) == "number" and backpack.size > 0
end

-- Capture for the logout export (see LogoutCapture.lua). BAG_UPDATE_DELAYED: ContainerDocumentation.lua (71139).
local CAPTURE_DELAY, COMBAT_CAPTURE_DELAY = 2, 10

Addon:RegisterLogoutCapture("bags", function(self, savedAt)
    local section = readBags(self, "full", {})
    if section.status then return false end
    if not hasBackpack(section) then return true end
    local loading = false
    for _, bag in ipairs(section.bags) do
        loading = loading or bag.unreadableCount > 0
        for _, item in ipairs(bag.items) do
            loading = loading or not item.name or item.details.tooltip.status == "not_collected"
        end
    end
    section.savedAt = savedAt
    self.bagCapture = section
    return loading
end)

Addon:On("BAG_UPDATE_DELAYED", function(self)
    self:QueueCapture("bags", self:InCombat() and COMBAT_CAPTURE_DELAY or CAPTURE_DELAY)
end)

Addon:RegisterCollector("bags", function(self, _, capture)
    local section = readBags(self, self:IsDetailFull("bags") and "full" or "summary",
        capture and capture.itemFacts or {})
    if not (capture and capture.atLogout) or section.status or hasItems(section) then return section end
    -- Nothing readable while logging out: only a capture from play can tell empty bags from dropped ones.
    if self.bagCapture and (capture.cleared or hasItems(self.bagCapture)) then return self.bagCapture end
    if capture.cleared or not hasBackpack(section) then
        return self:State("not_collected", "no bag contents readable at logout and no capture from this session")
    end
    return section
end, function(self, section, out)
    if type(section) ~= "table" or type(section.bags) ~= "table" then
        out:Add("<not_collected: bag section missing>")
        return
    end
    if section.savedAt then out:Stale("Bags", { capturedAt = section.savedAt, data = section }) end
    local ids = section.ids or {}
    out:Add("bag ids scanned: " .. tostring(ids[1]) .. ".." .. tostring(ids[2])
        .. (section.keyringId and (" + keyring " .. section.keyringId .. " (not counted in slot totals)") or "")
        .. " [range from " .. tostring(section.bagIdSource) .. "]")
    self:WriteContainers(out, section.bags, {
        mode = section.mode,
        afterTotals = function(summary)
            local ammo = section.ammo
            if type(ammo) == "table" and ammo.status == nil and ammo.total ~= nil then
                local partial = ammo.unclassified + summary.unreadableSlots + summary.unreadBags
                if ammo.total > 0 then
                    local parts = {}
                    for _, item in ipairs(ammo.items) do
                        parts[#parts + 1] = itemText(self, item.name, item.itemID) .. " x" .. item.count
                    end
                    out:Add("ammo: " .. ammo.total .. " in bags (" .. table.concat(parts, ", ") .. ")"
                        .. (partial > 0 and " [PARTIAL: some items/slots could not be read or classified]" or ""))
                elseif partial > 0 then
                    out:Add("ammo: <not_collected: none seen, but some items/slots could not be read or classified>")
                else
                    out:Add("ammo: none in bags (every item type classified; none is a projectile)")
                end
            else
                out:Add("ammo: " .. self:Describe(ammo))
            end
        end,
    })
end)
