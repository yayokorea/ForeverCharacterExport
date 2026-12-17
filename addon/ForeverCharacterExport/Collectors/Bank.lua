local _, Addon = ...
-- luacheck: read globals C_Timer ItemLocation

-- Bank (snapshot). The bank can only be read while it is open, so contents are stored by events and printed
-- as a stale snapshot. Uses Addon:ReadContainer / WriteContainers from Bags.lua (loaded first).
--
-- Evidence (references/upstream-71139/Interface/AddOns/):
--  * Events: BANKFRAME_OPENED, BANKFRAME_CLOSED, PLAYERBANKSLOTS_CHANGED, PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED,
--    BANK_TABS_CHANGED (Blizzard_APIDocumentationGenerated/BankDocumentation.lua:382-414; Camelot/BankFrame.lua:
--    BankFrameEvents, BankItemButtonBagEvents), BAG_UPDATE/BAG_UPDATE_DELAYED (ContainerDocumentation.lua),
--    PLAYER_INTERACTION_MANAGER_FRAME_SHOW/HIDE with payload `type` (PlayerInteractionManagerDocumentation.lua:
--    99-120). Camelot opens the bank through the interaction manager for Enum.PlayerInteractionType.Banker /
--    CharacterBanker / AccountBanker (Mainline/BankFrameTemplates.lua:133-135).
--  * Container ids of the bank come from C_Bank.FetchPurchasedBankTabData(bankType)[i].ID and are read with
--    C_Container.GetContainerNumSlots(ID) (Camelot/BankFrame.lua GetNumPagesForBankType; BankFrameTemplates.lua:
--    1067,1127). C_Bank.CanViewBank(bankType): Camelot/BankFrame.lua RefreshPageTabs. Enum.BankType.Character /
--    Account: ItemConstantsDocumentation.lua:17-27. No bank bag id is hardcoded.
--  * TooltipInfoDocumentation.lua:1398 / GameTooltip.lua:972: TOOLTIP_DATA_UPDATE(nil) is broad; a number
--    matches tooltipData.dataInstanceID. ItemDocumentation.lua: GET_ITEM_INFO_RECEIVED(itemID, success).


local BANK_TYPES = {
    { key = "Character", label = "Character bank" },
    { key = "Account", label = "Account bank" },
}

local function stateOf(result)
    local status = result.status
    if status == "ok" then status = "error" end
    return { status = status, reason = result.reason or "unexpected value", api = result.api }
end

-- Reads every viewable bank type with its raw slots, independent of the current report mode.
-- data.types[i] = { key, label, bankType, viewable, tabs = {containers}, tabsState, viewState, state }
-- data.readableBags: number of containers whose size was read (0 means nothing useful, do not persist).
function Addon:ReadBank(details)
    local data = { types = {}, readableBags = 0, tabListOk = false }
    local enum = type(Enum) == "table" and Enum.BankType
    for _, spec in ipairs(BANK_TYPES) do
        local entry = { key = spec.key, label = spec.label, tabs = {} }
        data.types[#data.types + 1] = entry
        local bankType = type(enum) == "table" and enum[spec.key]
        if type(bankType) ~= "number" then
            entry.state = { status = "unsupported", reason = "Enum.BankType." .. spec.key .. " unavailable" }
        else
            entry.bankType = bankType
            local view = self:Probe("C_Bank.CanViewBank", bankType)
            if view.status == "ok" and view.values[1] == false then
                entry.viewable = false
            else
                if view.status == "ok" and view.values[1] == true then
                    entry.viewable = true
                else
                    entry.viewState = stateOf(view) -- unknown; still try the tab list
                end
                local tabsResult = self:Probe("C_Bank.FetchPurchasedBankTabData", bankType)
                local list = self:Val(tabsResult, 1)
                if type(list) ~= "table" then
                    entry.tabsState = stateOf(tabsResult)
                else
                    data.tabListOk = true
                    for index, tab in ipairs(list) do
                        if type(tab) == "table" and type(tab.ID) == "number" then
                            local bag = self:ReadContainer(tab.ID, { details = details })
                            if type(tab.name) == "string" and tab.name ~= "" then bag.tabName = tab.name end
                            entry.tabs[#entry.tabs + 1] = bag
                            if type(bag.size) == "number" then data.readableBags = data.readableBags + 1 end
                        else
                            local api = "C_Bank.FetchPurchasedBankTabData"
                            entry.tabs[#entry.tabs + 1] = { id = index, items = {}, emptySlots = {}, unreadable = {},
                                unreadableCount = 0,
                                sizeState = { status = "error", reason = "tab entry without numeric ID", api = api } }
                        end
                    end
                end
            end
        end
    end
    return data
end

-- The GUID identifies an instance; links alone identify only a variant. The ItemLocation factory returns
-- a mixin, not persistable data. Only the guarded scalar GUID from C_Item.GetItemGUID is kept.
-- Evidence: Blizzard_ObjectAPI/Mainline/ItemLocation.lua, ItemDocumentation.lua:GetItemGUID.
local function itemGUID(self, bagID, slot)
    if type(ItemLocation) ~= "table" or type(ItemLocation.CreateFromBagAndSlot) ~= "function"
        or type(issecretvalue) ~= "function" or type(canaccessvalue) ~= "function" then return end
    local ok, location = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bagID, slot)
    if not ok or issecretvalue(location) or not canaccessvalue(location) or type(location) ~= "table" then return end
    local guid = self:Val(self:Probe("C_Item.GetItemGUID", location))
    if type(guid) == "string" and guid ~= "" then return guid end
end

local function sameContext(old, current)
    return old and current and old.guid and old.guid == current.guid and old.link and old.link == current.link
        and old.slot == current.slot and old.itemID == current.itemID and old.count == current.count
        and old.bound == current.bound and old.quality == current.quality and old.locked == current.locked
        and old.loot == current.loot and old.noValue == current.noValue and old.readable == current.readable
end

local HISTORY_FIELDS = { "tooltip", "vendor", "bindType", "auction" }

local function isPending(state)
    return state and state.status == "not_collected"
end

local function isPrice(value)
    return type(value) == "number" and value >= 0 and value < math.huge and value == math.floor(value)
end

local function observedValue(self, item, field)
    local d = item and item.details
    if not d then return end
    if field == "tooltip" then
        local tip = d.tooltip
        if tip and tip.status == "ok" and tip.api == "C_TooltipInfo.GetBagItem" then return tip.text end
    elseif field == "auction" then
        local value = self:Val(d.auction)
        if isPrice(value) then return value end
    elseif field == "bindType" then
        if type(d.bindType) == "number" then return d.bindType end
    elseif not item.noValue and isPrice(d.vendor) then
        return d.vendor
    end
end

local function needsHistory(item, field)
    local d = item.details
    if field == "tooltip" then return d.tooltip.slotPending end
    if field == "auction" then return isPending(d.auction) end
    if field == "vendor" and item.noValue then return false end
    return d[field] == nil and isPending(d.infoState)
end

local function indexBy(rows, field)
    local map = {}
    for _, row in ipairs(rows or {}) do if row[field] ~= nil then map[row[field]] = row end end
    return map
end

local function datedValue(value, capturedAt)
    if value ~= nil and type(capturedAt) == "number" then
        return { capturedAt = capturedAt, data = { value = value } }
    end
end

-- Keep one prior observation per pending detail. Only the exact slot tooltip can supply tooltip history;
-- values that become ready in different captures retain their own dates. Never splice them into an item.
local function recordHistory(self, tab, previous, capturedAt)
    if not previous then return end
    local old, history = indexBy(previous.items, "slot"), indexBy(previous.earlier, "slot")
    local function remember(entry)
        tab.earlier = tab.earlier or {}
        tab.earlier[#tab.earlier + 1] = entry
    end
    for _, item in ipairs(tab.items) do
        local prior, entry = old[item.slot], history[item.slot]
        if sameContext(prior, item) then
            local details = {}
            for _, field in ipairs(HISTORY_FIELDS) do
                if needsHistory(item, field) then
                    local value = datedValue(observedValue(self, prior, field), capturedAt)
                    if not value and entry then
                        -- Older snapshots stored a full row with a single timestamp.
                        if entry.details then
                            value = entry.details[field]
                        elseif sameContext(entry.data, item) then
                            value = datedValue(observedValue(self, entry.data, field), entry.capturedAt)
                        end
                    end
                    details[field] = value
                end
            end
            if next(details) then remember({ slot = item.slot, details = details }) end
        end
    end
    -- An unidentified occupied slot can show its last known contents, but cannot carry proven-item history.
    for _, state in ipairs(tab.unreadable) do
        if state.occupied and state.status == "not_collected" then
            local prior, entry = old[state.slot], history[state.slot]
            if prior and type(capturedAt) == "number" then
                remember({ slot = state.slot, capturedAt = capturedAt, data = prior })
            elseif entry and entry.data and type(entry.capturedAt) == "number" then
                remember(entry)
            end
        end
    end
end

local function pending(item)
    local d = item.details
    return not item.link or d.tooltip.slotPending or (d.infoState and d.infoState.status == "not_collected")
end

local function addTarget(index, id, row)
    if id == nil then return end
    index[id] = index[id] or {}
    index[id][row] = true
end

local function register(scan, tab, item, unread)
    local row = { bag = tab.id, slot = (item or unread).slot, item = item, unread = unread }
    if item then
        addTarget(scan.byItem, item.itemID, row)
        local tip = item.details.tooltip
        if tip.slotPending then
            scan.pendingTips[row] = true
            row.tooltipID = tip.slotDataInstanceID
            addTarget(scan.byTooltip, row.tooltipID, row)
        end
        if item.link and (not tip.slotPending or row.tooltipID) then return end
    end
    scan.unkeyed[row] = true
end

local function capture(self, session, trigger)
    local data = self:ReadBank(true)
    if not data.tabListOk or data.readableBags == 0 then
        session.scan, session.failed = nil, true
        self.bankSnapshotNote = trigger .. ": not stored (tab list or container sizes unreadable)"
        return
    end
    local previous = self:Persisted("bank")
    local types = indexBy(previous and previous.data.types, "key")
    local scan = { bags = {}, byItem = {}, byTooltip = {}, pendingTips = {}, unkeyed = {}, todo = {} }
    for _, entry in ipairs(data.types) do
        if entry.tabsState or entry.viewState then scan.partial = true end
        if entry.tabsState and entry.tabsState.status == "not_collected" then
            scan.missingLists = scan.missingLists or {}
            scan.missingLists[entry.bankType] = true
        end
        local oldType = types[entry.key]
        local tabs = indexBy(oldType and oldType.tabs, "id")
        for _, tab in ipairs(entry.tabs) do
            if tab.sizeState then scan.partial = true end
            if not tab.sizeState or tab.sizeState.api ~= "C_Bank.FetchPurchasedBankTabData" then
                scan.bags[tab.id] = true
            end
            for _, item in ipairs(tab.items) do
                item.guid = itemGUID(self, tab.id, item.slot)
                if pending(item) then register(scan, tab, item) end
                item.details.tooltip.slotDataInstanceID = nil -- correlation belongs only to this open session
            end
            for _, state in ipairs(tab.unreadable) do
                if state.status == "not_collected" then register(scan, tab, nil, state) end
            end
            recordHistory(self, tab, tabs[tab.id], previous and previous.capturedAt)
        end
    end
    session.scan, session.failed = scan, nil
    data.trigger = trigger
    local ok, err = self:Persist("bank", data)
    self.bankSnapshotNote = not ok and (trigger .. ": not stored (" .. tostring(err) .. ")") or nil
end

local function readable(value)
    return type(issecretvalue) == "function" and type(canaccessvalue) == "function"
        and not issecretvalue(value) and canaccessvalue(value)
end

-- Recheck only signalled slots first. A real change earns a coherent full capture with a fresh timestamp.
-- No progress: keep the original time and observations; just follow a replacement tooltip request ID.
local function advanced(self, scan, row)
    local kind, item = self:ReadContainerSlot(row.bag, row.slot)
    if row.unread then
        return kind ~= "unreadable" or item.status ~= row.unread.status or item.occupied ~= row.unread.occupied
    end
    if kind ~= "item" then return true end
    local old = row.item
    local before, after = old.details, item.details
    if old.guid and old.guid ~= itemGUID(self, row.bag, row.slot) then return true end
    if old.itemID ~= item.itemID or old.link ~= item.link or old.count ~= item.count or old.bound ~= item.bound
        or old.locked ~= item.locked or old.quality ~= item.quality or old.readable ~= item.readable
        or old.loot ~= item.loot or old.noValue ~= item.noValue then return true end
    if before.tooltip.status ~= after.tooltip.status or before.tooltip.api ~= after.tooltip.api
        or before.tooltip.slotPending ~= after.tooltip.slotPending or before.tooltip.text ~= after.tooltip.text
        or (before.infoState and before.infoState.status) ~= (after.infoState and after.infoState.status) then
        return true
    end
    local id = after.tooltip.slotPending and after.tooltip.slotDataInstanceID
    if id ~= row.tooltipID then
        if row.tooltipID then
            local oldGroup = scan.byTooltip[row.tooltipID]
            oldGroup[row] = nil
            if not next(oldGroup) then scan.byTooltip[row.tooltipID] = nil end
        end
        row.tooltipID = id
        addTarget(scan.byTooltip, id, row)
        if item.link then scan.unkeyed[row] = after.tooltip.slotPending and not id or nil end
    end
    return false
end

local function timer(callback, delay)
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(delay or 0.15, callback) end
end

-- Timers hold session/scan tokens, not a global retry flag. A close/reopen or a real inventory capture
-- invalidates old callbacks. In particular, synchronous signals produced by our own reads are ignored.
local snapshot
local BACKOFF = { 0.15, 0.6, 1.5 }
local CHUNK = 32
local function queue(self, session, scan, rows, trigger, poll)
    if poll and session.polls >= #BACKOFF then return end
    if rows and next(rows) then
        -- Deduplicate the index itself: a burst of broad notifications does not repeatedly walk the bank.
        scan.todo[rows] = true
        if not poll then scan.signal = trigger end
    end
    if scan.queued or not next(scan.todo) then return end
    scan.queued = true
    if poll then session.polls = session.polls + 1 end
    local delay = poll and BACKOFF[session.polls] or BACKOFF[scan.signalDelay or 1]
    local work, cursor
    local function run()
        if self.bankSession ~= session or session.scan ~= scan then return end
        if not work then
            work, cursor = {}, 1
            local seen = {}
            for group in pairs(scan.todo) do
                for row in pairs(group) do
                    if not seen[row] then work[#work + 1], seen[row] = row, true end
                end
            end
            trigger = scan.signal or trigger
            scan.todo, scan.signal = {}, nil
        end
        session.reading = true
        local ok, changed = pcall(function()
            local last = math.min(cursor + CHUNK - 1, #work)
            while cursor <= last do
                local row = work[cursor]
                cursor = cursor + 1
                if advanced(self, scan, row) then return true end
            end
        end)
        session.reading = nil
        if ok and not changed and cursor <= #work then
            timer(run, 0) -- finish this finite batch next frame; do not drop the tail
            return
        end
        scan.queued = nil
        if not ok then
            self.bankSnapshotNote = self:Describe(self:Failure(changed))
        elseif changed then
            snapshot(self, session, trigger, true)
        else
            -- Only speculative polls have an attempt budget. Real signals always get a trailing check,
            -- at a capped backoff after inconclusive bursts, even at the same server timestamp.
            scan.signalDelay = math.min((scan.signalDelay or 1) + 1, #BACKOFF)
            if next(scan.todo) then
                queue(self, session, scan, nil, scan.signal)
            else
                queue(self, session, scan, scan.unkeyed, "pending bank slot", true)
            end
        end
    end
    timer(run, delay)
end

snapshot = function(self, session, trigger, retry)
    if not retry then session.polls = 0 end
    self.bankDirty, session.reading = nil, true
    local ok, err = pcall(capture, self, session, trigger)
    session.reading = nil
    if not ok then self.bankSnapshotNote = self:Describe(self:Failure(err)); return end
    local scan = session.scan
    if not session.failed and scan then
        queue(self, session, scan, scan.unkeyed, "pending bank slot", true)
    end
end

local function isBankInteraction(interactionType)
    local kinds = type(Enum) == "table" and Enum.PlayerInteractionType
    if type(kinds) ~= "table" or not readable(interactionType)
        or type(interactionType) ~= "number" then return false end
    return interactionType == kinds.Banker or interactionType == kinds.CharacterBanker
        or interactionType == kinds.AccountBanker
end

local function open(self, event)
    self.bankOpen = true
    local session = self.bankSession
    if session and not session.failed and session.scan and not session.scan.partial then return end
    self.bankSession = session or {}
    snapshot(self, self.bankSession, event)
end

local function close(self)
    self.bankOpen, self.bankDirty, self.bankSession = false, nil, nil
end

Addon:On("BANKFRAME_OPENED", open)
Addon:On("BANKFRAME_CLOSED", close)
Addon:On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(self, event, interactionType)
    if isBankInteraction(interactionType) then open(self, event) end
end)
Addon:On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(self, _, interactionType)
    if isBankInteraction(interactionType) then close(self) end
end)

-- BAG_UPDATE has an ID; BAG_UPDATE_DELAYED has none. Complete scans ignore unrelated bags.
-- When a tab list was nil, a new bank bag cannot yet be recognized by ID. Probe only the
-- unresolved metadata (at most the two bank types); read inventory only when a list becomes available.
local function hasNewList(self, missing)
    for bankType in pairs(missing) do
        local list = self:Val(self:Probe("C_Bank.FetchPurchasedBankTabData", bankType))
        if type(list) == "table" then return true end
    end
end

local function flushBags(self, session, event)
    if self.bankDirty == true or session.failed then
        snapshot(self, session, event)
        return
    end
    self.bankDirty = nil
    local missing = session.scan and session.scan.missingLists
    if not missing then return end
    session.reading = true
    local ok, available = pcall(hasNewList, self, missing)
    session.reading = nil
    if not ok then
        self.bankSnapshotNote = self:Describe(self:Failure(available))
    elseif available then
        snapshot(self, session, event)
    end
end

local function dirty(self, event, onlyMetadata)
    local session = self.bankSession
    if not session or session.reading then return end
    if not onlyMetadata then
        self.bankDirty, session.changeEvent = true, event
    elseif not self.bankDirty then
        self.bankDirty, session.changeEvent = "metadata", event
    end
    -- One fallback per open session at a time, including bursts interleaved with BAG_UPDATE_DELAYED.
    if session.changeQueued then return end
    session.changeQueued = true
    timer(function()
        if self.bankSession ~= session then return end
        session.changeQueued = nil
        if self.bankDirty then flushBags(self, session, session.changeEvent) end
    end)
end
-- Camelot's BankItemButtonBagMixin also refreshes the bank on BAG_CONTAINER_UPDATE (container replacement).
for _, event in ipairs({ "PLAYERBANKSLOTS_CHANGED", "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED",
    "BAG_CONTAINER_UPDATE" }) do
    Addon:On(event, function(self, name) dirty(self, name) end)
end
Addon:On("BAG_UPDATE", function(self, event, bagID)
    local session = self.bankSession
    local scan = session and not session.reading and session.scan
    if not scan or not readable(bagID) or type(bagID) ~= "number" or bagID % 1 ~= 0 then return end
    if scan.bags[bagID] then dirty(self, event)
    elseif scan.missingLists then dirty(self, event, true) end
end)
for _, event in ipairs({ "BANK_TABS_CHANGED", "BANK_TAB_SETTINGS_UPDATED" }) do
    Addon:On(event, function(self)
        if self.bankSession then snapshot(self, self.bankSession, event) end
    end)
end
Addon:On("BAG_UPDATE_DELAYED", function(self, event)
    local session = self.bankSession
    if session and not session.reading then flushBags(self, session, event) end
end)

local function ready(self, event, key, index)
    local session = self.bankSession
    local scan = session and not session.reading and session.scan
    if not scan or not readable(key) then return end
    if key == nil and index == "byTooltip" then
        queue(self, session, scan, scan.pendingTips, event)
    elseif type(key) == "number" and key > -math.huge and key < math.huge then
        queue(self, session, scan, scan[index][key], event)
    end
end
Addon:On("GET_ITEM_INFO_RECEIVED", function(self, event, itemID, success)
    if readable(success) and success == true then ready(self, event, itemID, "byItem") end
end)
Addon:On("TOOLTIP_DATA_UPDATE", function(self, event, dataInstanceID)
    ready(self, event, dataInstanceID, "byTooltip")
end)

local HISTORY_LABELS = {
    tooltip = "observation", vendor = "vendor sell price", bindType = "bind type", auction = "Auctionator last scan",
}
local HISTORY_VALUES = {
    vendor = "Vendor sell price", bindType = "Bind type (item data)", auction = "Auctionator last scan",
}

local function writeHistory(self, out, tab)
    for _, record in ipairs(tab.earlier or {}) do
        local slot = " for bag " .. tab.id .. " slot " .. record.slot
        if record.details then
            for _, field in ipairs(HISTORY_FIELDS) do
                if record.details[field] then
                    local old = out:Stale("Earlier " .. HISTORY_LABELS[field] .. slot, record.details[field])
                    if old then
                        out:Add("  Historical detail only; not current inventory, price, or tooltip.")
                        if field == "tooltip" then
                            out:Add("    Actual slot tooltip:\n      " .. old.value:gsub("\n", "\n      "))
                        else
                            local units = field == "bindType" and "" or " copper each"
                            out:Add("    " .. HISTORY_VALUES[field] .. ": " .. old.value .. units)
                        end
                    end
                end
            end
        else -- Legacy format (also still used for unidentified occupied slots).
            local old = out:Stale("Earlier observation" .. slot, record)
            if old then
                out:Add("  Prior slot contents only; not current inventory or a current tooltip.")
                out:Add("  " .. self:Clean(old.name or "?") .. " (" .. old.itemID .. ") x"
                    .. old.count .. " at that time")
                out:Add(self:ContainerItemDetailText(old))
            end
        end
    end
end

Addon:RegisterCollector("bank", function(self)
    local section = { open = self.bankOpen == true, mode = self:IsDetailFull("bank") and "full" or "summary" }
    local entry = self:Persisted("bank")
    section.snapshot = entry
    if not entry then
        section.snapshotState = self:State("not_collected", "no snapshot stored yet; open the bank once")
    end
    section.snapshotNote = self.bankSnapshotNote
    if section.open then
        section.live = self:ReadBank(section.mode == "full")
    end
    return section
end, function(self, section, out)
    if type(section) ~= "table" then
        out:Add("<not_collected: bank section missing>")
        return
    end
    local function writeData(data)
        if type(data) ~= "table" or type(data.types) ~= "table" then
            out:Add("<error: bank data has an unexpected shape>")
            return
        end
        for _, entry in ipairs(data.types) do
            local kind = entry.bankType and (" (BankType " .. entry.bankType .. ")") or ""
            out:Add("### " .. tostring(entry.label) .. kind)
            if entry.state then
                out:Add(self:Describe(entry.state))
            elseif entry.viewable == false then
                out:Add("not viewable (C_Bank.CanViewBank returned false)")
            else
                if entry.viewState then
                    out:Add("view check: " .. self:Describe(entry.viewState))
                end
                if entry.tabsState then
                    out:Add("tabs: " .. self:Describe(entry.tabsState))
                elseif #entry.tabs == 0 then
                    out:Add("tabs: none purchased (C_Bank.FetchPurchasedBankTabData returned an empty list)")
                else
                    self:WriteContainers(out, entry.tabs, { mode = section.mode })
                    if section.mode == "full" then
                        for _, tab in ipairs(entry.tabs) do
                            writeHistory(self, out, tab)
                        end
                    end
                end
            end
        end
    end

    if section.open and section.live then
        out:Add("bank is OPEN now: live read below (not a stored snapshot)")
        writeData(section.live)
        if section.live.readableBags > 0 then
            if section.snapshot then
                local stored = out:Stale("bank last stored snapshot", section.snapshot)
                if stored then out:Add("(stored snapshot not listed: the live read above is newer)") end
            end
            if section.snapshotNote then out:Add("last snapshot attempt this session: " .. section.snapshotNote) end
            return
        end
        if section.snapshot then
            out:Add("live read produced no readable container; falling back to the stored snapshot (stale):")
        end
    end
    if not section.snapshot then
        out:Add("bank: <not_collected: no snapshot stored yet; open the bank once>")
    else
        local data = out:Stale("bank", section.snapshot)
        if data then
            out:Add("trigger: " .. tostring(data.trigger))
            writeData(data)
        end
    end
    if section.snapshotNote then
        out:Add("last snapshot attempt this session: " .. section.snapshotNote)
    end
end)
