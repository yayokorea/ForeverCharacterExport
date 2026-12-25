local _, Addon = ...
-- luacheck: read globals C_Timer

-- Equipment section. Evidence (pinned Blizzard UI commit, see references/upstream):
--  * Slot names: Camelot PaperDollFrame.xml frames CharacterHeadSlot ... CharacterRangedSlot, CharacterAmmoSlot;
--    PaperDollFrame.lua:1997-2000 derives the slot name by stripping "Character", and :1959 resolves the slot ID with
--    C_PaperDollInfo.GetInventorySlotInfo(slotName). Slot IDs are therefore never hardcoded here.
--  * PaperDollFrame.lua:2178-2186 (PaperDollItemSlotButton_Update): GetInventoryItemTexture("player", id) == nil
--    means the slot is empty (hasItem = textureName ~= nil). PaperDollFrameStats.lua:685 treats a nil
--    GetInventoryItemID("player", slot) as "nothing equipped" as well.
--  * Per-slot reads used by that UI: GetInventoryItemLink (:2172), GetInventoryItemID (:2221),
--    GetInventoryItemQuality (:2219), GetInventoryItemCount (:2185), GetInventoryItemBroken (:2187),
--    GetInventoryItemDurability(slotID) -> durability, maxDurability (:1598).
--  * Ranged / ammo: IsRangedSlotShown (:1933), AmmoNeeded (:1952), UnitUsesAmmo("player") (:1517),
--    UnitHasRelicSlot("player") (:2201). The Camelot UI does have a separate AmmoSlot (XML + :3669).
--  * C_Item.GetDetailedItemLevelInfo(itemInfo) and C_Item.GetItemInfoInstant(itemInfo) are declared in
--    ItemDocumentation.lua; GetItemInfoInstant(itemID) is called with an item ID in PaperDollFrameStats.lua:692.
--  * ItemDocumentation.lua:969-1016 declares GetItemSpell and GetItemStats. Both may return nothing.
--  * Pinned TooltipInfoDocumentation.lua declares C_TooltipInfo.GetInventoryItem(unit, slot).
--    Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua reads lines, type, leftText and rightText.
--    TooltipInfoSharedDocumentation.lua defines the line types used below. Runtime support can vary.
--  * Blizzard_PTRFeedback/Blizzard_Reports.lua documents item strings and the enchant, gem and bonus ID fields.

-- Display order follows the Camelot character sheet. Entries: { slotName, label }.
local SLOTS = {
    { "HeadSlot", "Head" }, { "NeckSlot", "Neck" }, { "ShoulderSlot", "Shoulder" }, { "BackSlot", "Back" },
    { "ChestSlot", "Chest" }, { "ShirtSlot", "Shirt" }, { "TabardSlot", "Tabard" }, { "WristSlot", "Wrist" },
    { "HandsSlot", "Hands" }, { "WaistSlot", "Waist" }, { "LegsSlot", "Legs" }, { "FeetSlot", "Feet" },
    { "Finger0Slot", "Ring 1" }, { "Finger1Slot", "Ring 2" },
    { "Trinket0Slot", "Trinket 1" }, { "Trinket1Slot", "Trinket 2" },
    { "MainHandSlot", "Main hand" }, { "SecondaryHandSlot", "Off hand" }, { "RangedSlot", "Ranged/Relic" },
}
local AMMO = { "AmmoSlot", "Ammo" }

-- Display-only labels for the numeric quality (the number is always printed too).
local QUALITY = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Artifact", "Heirloom" }

-- A Probe that returned nothing (nil). Distinct from unsupported/restricted/error, which carry no values.
local function returnedNothing(result)
    if type(result.values) ~= "table" then return false end
    for key in pairs(result.values) do
        if key ~= "n" then return false end
    end
    return true
end

local function resultState(self, result, status, reason)
    local state = self:State(status, reason)
    state.api, state.values = result.api, result.values
    return state
end

function Addon:ReadSpellDescription(spellID, probe)
    local api = "C_Spell.GetSpellDescription"
    local result = probe and probe(api, spellID) or self:Probe(api, spellID)
    if returnedNothing(result) then
        result.reason = "API returned nothing (documented: spell not found)"
    elseif result.status == "ok" then
        local value = self:Val(result)
        if value == "" then
            return resultState(self, result, "not_collected", "description not loaded (API returned an empty string)")
        elseif type(value) ~= "string" then
            return resultState(self, result, "error", "unexpected description type " .. type(value))
        end
    end
    return result
end

local TOOLTIP_LINE_FIELDS = { "type", "leftText", "rightText" }

function Addon:ReadTooltipLines(api, ...)
    -- TooltipDataLine entries carry ColorMixin fields (leftColor/rightColor, args.colorVal) with function members.
    local result
    if api == "C_TooltipInfo.GetBagItem" then
        -- TooltipDataHandler:HasDataInstanceID uses this field to correlate TOOLTIP_DATA_UPDATE.
        result = self:ProbeListFieldWithNumber(api, "lines", TOOLTIP_LINE_FIELDS, "dataInstanceID", ...)
    else
        result = self:ProbeListField(api, "lines", TOOLTIP_LINE_FIELDS, ...)
    end
    local data = self:Val(result)
    if returnedNothing(result) then
        return resultState(self, result, "not_collected", "tooltip data unavailable")
    elseif result.status == "ok" then
        if type(data) ~= "table" or type(data.lines) ~= "table" then
            return resultState(self, result, "error", "unexpected tooltip data")
        elseif #data.lines == 0 then
            return resultState(self, result, "not_collected", "tooltip returned without lines")
        end
    end
    return result
end

local function readIdentity(self, entry, isAmmo)
    local slot = { slotName = entry[1], label = entry[2], isAmmo = isAmmo or nil }
    slot.info = self:Probe("C_PaperDollInfo.GetInventorySlotInfo", entry[1])
    local id = self:Val(slot.info, 1)
    if type(id) ~= "number" or id < 0 or id ~= math.floor(id) then
        return slot
    end
    slot.slotID = id

    slot.texture = self:Probe("GetInventoryItemTexture", "player", id)
    slot.itemIdRead = self:Probe("GetInventoryItemID", "player", id)
    slot.link = self:Probe("GetInventoryItemLink", "player", id)
    local texture, itemID, link = self:Val(slot.texture), self:Val(slot.itemIdRead), self:Val(slot.link)
    local hasTexture = (type(texture) == "number" and texture > 0) or (type(texture) == "string" and texture ~= "")
    local hasID = type(itemID) == "number" and itemID > 0
    local hasLink = type(link) == "string" and link ~= ""
    if not (hasTexture or hasID or hasLink) then
        -- The Camelot UI treats nil texture or nil item ID as evidence of an empty slot.
        if returnedNothing(slot.texture) or returnedNothing(slot.itemIdRead) then
            local clear = true
            for _, result in ipairs({ slot.texture, slot.itemIdRead, slot.link }) do
                if not returnedNothing(result) and result.status ~= "unsupported" then clear = false end
            end
            if clear then
                slot.occupied = false
                for _, key in ipairs({ "texture", "itemIdRead", "link" }) do
                    local result = slot[key]
                    if returnedNothing(result) then
                        slot[key] = resultState(self, result, "empty", "no item in this slot")
                    end
                end
            end
        end
        return slot
    end

    slot.occupied = true
    local name, linkID = self:LinkInfo(link)
    slot.itemName = name
    slot.itemID = linkID or (hasID and itemID or nil)
    slot.itemString = type(link) == "string" and link:match("|H(item:[^|]*)|h") or nil
    if slot.itemID and not slot.itemName then
        slot.nameRead = self:Probe("C_Item.GetItemNameByID", slot.itemID)
        slot.itemName = self:Val(slot.nameRead)
    end
    if isAmmo and returnedNothing(slot.link) then slot.link.info = true end
    return slot
end

local function tooltipHasUseSpell(self, tooltip)
    local data = self:Val(tooltip)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    for _, row in ipairs(data.lines) do
        -- TooltipInfoSharedDocumentation.lua: ItemSpellTriggerLearn=38, ItemSpellTriggerOnUse=44.
        if type(row) == "table" and (row.type == 38 or row.type == 44) then return true end
    end
    return false
end

local function readDetails(self, slot, previous, memo)
    local function needs(key)
        local prior = previous and previous[key]
        if prior and (prior.status == "ok" or prior.status == "unsupported" or prior.status == "empty") then
            slot[key] = prior
            return false
        end
        return true
    end
    local link = self:Val(slot.link)
    if needs("tooltip") then
        slot.tooltip = self:ReadTooltipLines("C_TooltipInfo.GetInventoryItem", "player", slot.slotID)
    end
    if needs("stats") then
        if slot.isAmmo and returnedNothing(slot.link) then
            slot.stats = self:State("empty", "ammo slot has no item link; see tooltip")
            slot.stats.info = true
        else
            slot.stats = type(link) == "string" and self:ItemFact(memo, link, "stats", "C_Item.GetItemStats", link)
                or self:State("not_collected", "item link unavailable")
            if returnedNothing(slot.stats) then
                slot.stats = resultState(self, slot.stats, "not_collected", "item stats unavailable")
            elseif slot.stats.status == "ok" and type(self:Val(slot.stats)) ~= "table" then
                slot.stats = resultState(self, slot.stats, "error", "unexpected item stats")
            end
        end
    end
    if needs("spell") then
        slot.spell = slot.itemID and self:Probe("C_Item.GetItemSpell", slot.itemID)
            or self:State("not_collected", "item ID unavailable")
        if returnedNothing(slot.spell) then
            if tooltipHasUseSpell(self, slot.tooltip) == false then
                slot.spell = resultState(self, slot.spell, "empty",
                    "no on-use item spell returned; tooltip has no Use/Learn trigger")
            else
                slot.spell = resultState(self, slot.spell, "not_collected", "item spell unavailable")
            end
        end
    end
    local spellID = self:Val(slot.spell, 2)
    if type(spellID) == "number" and spellID > 0 and needs("spellDescription") then
        slot.spellDescription = self:ReadSpellDescription(spellID)
    end
end

local function readSlot(self, entry, isAmmo, memo)
    local slot = readIdentity(self, entry, isAmmo)
    if slot.occupied ~= true then return slot end
    readDetails(self, slot, nil, memo)
    local id = slot.slotID
    slot.quality = self:Probe("GetInventoryItemQuality", "player", id)
    slot.count = self:Probe("GetInventoryItemCount", "player", id)
    if isAmmo then
        return slot
    end
    slot.durability = self:Probe("GetInventoryItemDurability", id)
    slot.broken = self:Probe("GetInventoryItemBroken", "player", id)
    -- Camelot's durability display skips items without a durability pair.
    if returnedNothing(slot.durability) then slot.durability.info = true end
    if returnedNothing(slot.broken) then slot.broken.info = true end
    local linkText = self:Val(slot.link)
    if type(linkText) == "string" then
        slot.itemLevel = self:ItemFact(memo, linkText, "level", "C_Item.GetDetailedItemLevelInfo", linkText)
    else
        slot.itemLevel = self:State("not_collected", "no item link to query the item level with")
    end
    if type(slot.itemID) == "number" then
        slot.itemType = self:ItemFact(memo, linkText, "type", "C_Item.GetItemInfoInstant", slot.itemID)
    else
        slot.itemType = self:State("not_collected", "no item ID to query the item type with")
    end

    local cur, max = self:Val(slot.durability, 1), self:Val(slot.durability, 2)
    if type(cur) == "number" and type(max) == "number" and max > 0 and cur >= 0 then
        slot.durabilityPct = cur / max * 100
    end
    return slot
end

local function readEquipment(self, capture)
    local memo = capture and capture.itemFacts or {}
    local section = { detail = self:IsDetailFull("equipment") and "full" or "summary" }
    self:Read(section, "rangedSlotShown", "C_PaperDollInfo.IsRangedSlotShown")
    self:Read(section, "ammoNeeded", "C_PaperDollInfo.AmmoNeeded")
    self:Read(section, "usesAmmo", "UnitUsesAmmo", "player")
    self:Read(section, "hasRelicSlot", "UnitHasRelicSlot", "player")

    section.slots = {}
    local summary = { total = #SLOTS, equipped = 0, empty = 0, unresolved = 0, durabilityRead = 0, broken = 0 }
    for index, entry in ipairs(SLOTS) do
        local slot = readSlot(self, entry, false, memo)
        section.slots[index] = slot
        if slot.occupied == true then
            summary.equipped = summary.equipped + 1
            if slot.durabilityPct then
                summary.durabilityRead = summary.durabilityRead + 1
                if not summary.lowestPct or slot.durabilityPct < summary.lowestPct then
                    summary.lowestPct, summary.lowestSlot = slot.durabilityPct, slot.label
                end
            end
            local brokenFlag = self:Val(slot.broken, 1)
            local cur = self:Val(slot.durability, 1)
            if (brokenFlag and brokenFlag ~= 0) or (slot.durabilityPct and cur == 0) then
                slot.isBroken = true
                summary.broken = summary.broken + 1
            end
        elseif slot.occupied == false then
            summary.empty = summary.empty + 1
        else
            summary.unresolved = summary.unresolved + 1
        end
    end
    section.summary = summary
    section.ammo = readSlot(self, AMMO, true, memo)
    return section
end

-- On a normal logout every inventory read can return nil before PLAYER_LOGOUT, which looks exactly like a character
-- wearing nothing; /reload still returns the gear (GitHub issue 1). So only a capture from play can confirm it.
local function collect(self, _, capture)
    local section = readEquipment(self, capture)
    if not (capture and capture.atLogout) or section.summary.equipped > 0 then return section end
    local saved = self.equipmentCapture
    if not saved then
        return self:State("not_collected", "no equipment readable at logout and no capture from this session")
    end
    if saved.summary.equipped == 0 and section.summary.unresolved == 0 then return section end
    return saved
end

local DETAIL_FIELDS = { "stats", "spell", "tooltip", "spellDescription" }

local function sameItem(self, first, second)
    return first and first.slotName == second.slotName and first.slotID == second.slotID
        and first.itemID == second.itemID and first.occupied == second.occupied
        and self:Val(first.link) == self:Val(second.link)
end

local function needsRetry(result)
    return not result or (result.status ~= "ok" and result.status ~= "unsupported" and result.status ~= "empty")
end

local function capturedEquipment(report)
    local section = report and report.sections and report.sections.equipment
    if type(section) == "table" and not section.disabled and (section.status == nil or section.status == "ok")
        and section.slots then
        return section
    end
end

local function sameValue(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for key, value in pairs(a) do
        if not sameValue(value, b[key]) then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

function Addon:CollectEquipmentDetails(report)
    local equipment = capturedEquipment(report)
    if equipment and equipment.savedAt then return {} end -- nothing live is left to retry against
    local items, memo = {}, {}
    local function fallback(entry, isAmmo, original)
        local slot = original
        local priorLink = original and original.link
        local linkUnread = needsRetry(priorLink) and (not priorLink or not priorLink.info)
        -- Resolve a failed slot or link again. Slot details from a different item are never reused.
        if not original or original.occupied == nil
            or (original.occupied and (not original.itemID or linkUnread)) then
            slot = readIdentity(self, entry, isAmmo)
        end
        if slot.occupied ~= true then
            if not sameValue(slot, original) then items[#items + 1] = slot end
            return
        end
        local previous = sameItem(self, original, slot) and original or nil
        local retry = not previous
        if previous then
            local spellID = self:Val(previous.spell, 2)
            retry = needsRetry(previous.stats) or needsRetry(previous.spell) or needsRetry(previous.tooltip)
                or (type(spellID) == "number" and spellID > 0 and needsRetry(previous.spellDescription))
        end
        if retry then
            if slot == original then
                slot = {}
                for key, value in pairs(original) do slot[key] = value end
            end
            readDetails(self, slot, previous, memo)
        end
        if slot == original then return end
        if not previous or slot.itemName ~= original.itemName then
            items[#items + 1] = slot
            return
        end
        for _, key in ipairs(DETAIL_FIELDS) do
            if not sameValue(slot[key], original[key]) then
                items[#items + 1] = slot
                return
            end
        end
    end
    for index, entry in ipairs(SLOTS) do
        fallback(entry, false, equipment and equipment.slots[index])
    end
    fallback(AMMO, true, equipment and equipment.ammo)
    return items
end

-- Other sections must judge worn items from the same source as the equipment section.
function Addon:ReadEquippedItemID(report, slotName, slotID)
    local api = "GetInventoryItemID"
    local equipment = capturedEquipment(report)
    if equipment and equipment.savedAt then
        for _, slot in ipairs(equipment.slots) do
            if slot.slotName == slotName and slot.itemIdRead then
                if slot.occupied ~= false then return slot.itemIdRead end
                return { status = "not_collected", api = api, values = { n = 1 } } -- the live empty-slot shape
            end
        end
    end
    return self:Probe(api, "player", slotID)
end

function Addon:EquipmentSavedAt(report)
    local equipment = capturedEquipment(report)
    return equipment and equipment.savedAt
end

-- Session-only capture for the logout export. Reads run from a timer, never inside the event itself: signals raised
-- while the client tears the character down then cannot overwrite good gear, because no later frame runs.
-- Events: PaperDollInfoDocumentation.lua, UnitDocumentation.lua, SystemDocumentation.lua (71139).
local CHANGE_DELAY, DURABILITY_DELAY = 0.5, 5
local RETRY_DELAYS = { 2, 5, 15 }
local queued = {}

-- Stats are left out: items such as shirts never return any.
local function incomplete(slot)
    return slot.occupied == nil or (slot.occupied and (not slot.itemName or needsRetry(slot.tooltip)))
end

local function captureEquipment(self, attempt)
    if self.outOfWorld or not self:IsAutoSaveEnabled() then return end
    local savedAt = self:Now()
    if not self:IsValidEpoch(savedAt) then return end
    local section = readEquipment(self)
    local summary, previous = section.summary, self.equipmentCapture
    local retry = summary.equipped == 0
    for _, slot in ipairs(section.slots) do retry = retry or incomplete(slot) end
    -- An empty read replaces known gear only after the client reported an equipment change.
    local confirmed = summary.equipped > 0 or (summary.unresolved == 0
        and (not previous or previous.summary.equipped == 0 or self.equipmentChanged))
    if confirmed then
        section.detail, section.savedAt = "full", savedAt
        self.equipmentCapture, self.equipmentChanged = section, nil
    end
    -- Item data can still be loading right after login.
    if retry and RETRY_DELAYS[attempt] then self:QueueEquipmentCapture(RETRY_DELAYS[attempt], attempt + 1) end
end

function Addon:QueueEquipmentCapture(delay, attempt)
    delay = delay or CHANGE_DELAY
    if queued[delay] or self.outOfWorld or not self:IsAutoSaveEnabled() then return end
    if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then return end
    queued[delay] = true
    C_Timer.After(delay, function()
        queued[delay] = nil
        local ok, err = pcall(captureEquipment, self, attempt or 1)
        if not ok and #self.handlerErrors < 20 then
            self.handlerErrors[#self.handlerErrors + 1] = "equipment capture: " .. self:Failure(err).reason
        end
    end)
end

Addon:On("PLAYER_ENTERING_WORLD", function(self)
    self.outOfWorld = nil
    self:QueueEquipmentCapture()
end)
Addon:On("PLAYER_LEAVING_WORLD", function(self) self.outOfWorld = true end)
Addon:On("PLAYER_EQUIPMENT_CHANGED", function(self)
    if self.outOfWorld then return end
    self.equipmentChanged = true
    self:QueueEquipmentCapture()
end)
Addon:On("UNIT_INVENTORY_CHANGED", function(self, _, unit)
    -- UnitTokenVariant can be secret; comparing it first would raise.
    local ok, token = self:Sanitize(unit)
    if ok and token == "player" then self:QueueEquipmentCapture() end
end)
Addon:On("UPDATE_INVENTORY_DURABILITY", function(self) self:QueueEquipmentCapture(DURABILITY_DELAY) end)
-- The logout/quit countdown starts while the character is still in the world: refresh on the next frame.
for _, event in ipairs({ "PLAYER_CAMPING", "PLAYER_QUITING" }) do
    Addon:On(event, function(self) self:QueueEquipmentCapture(0) end)
end

local function field(label, result, fmt)
    local tag = Addon:Describe(result)
    if tag then return label .. "=" .. tag end
    local text = fmt and fmt(result.values[1], result.values) or Addon:Fmt(result.values[1])
    return label .. "=" .. text
end

local function qualityText(value)
    local name = QUALITY[value]
    if name then return value .. " (" .. name .. ")" end
    return Addon:Fmt(value)
end

local function durabilityText(value, values)
    local max = values[2]
    if type(value) == "number" and type(max) == "number" and max > 0 then
        return string.format("%s/%s (%d%%)", value, max, math.floor(value / max * 100))
    end
    return Addon:Fmt(value) .. "/" .. Addon:Fmt(max)
end

local function typeText(_, values)
    return Addon:Fmt(values[2]) .. "/" .. Addon:Fmt(values[3]) .. " " .. Addon:Fmt(values[4])
end

local STATS = {
    ITEM_MOD_AGILITY_SHORT = "AGI", ITEM_MOD_STRENGTH_SHORT = "STR", ITEM_MOD_INTELLECT_SHORT = "INT",
    ITEM_MOD_STAMINA_SHORT = "STA", ITEM_MOD_SPIRIT_SHORT = "SPI", RESISTANCE0_NAME = "Armor",
    ITEM_MOD_ARMOR_SHORT = "Armor", ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "DPS",
    ITEM_MOD_ATTACK_POWER_SHORT = "Attack Power", ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "Ranged Attack Power",
    ITEM_MOD_SPELL_POWER_SHORT = "Spell Power", ITEM_MOD_HIT_RATING_SHORT = "Hit",
    ITEM_MOD_CRIT_RATING_SHORT = "Crit", ITEM_MOD_HASTE_RATING_SHORT = "Haste",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "Defense", ITEM_MOD_DODGE_RATING_SHORT = "Dodge",
}

local function statsText(stats)
    if not next(stats) then return "<empty: no stats returned>" end
    local parts = {}
    for key, value in pairs(stats) do
        local label = STATS[key]
        if label and type(value) == "number" then
            if label == "DPS" then
                parts[#parts + 1] = string.format("%.2f DPS", value)
            else
                parts[#parts + 1] = (value > 0 and "+" or "") .. value .. " " .. label
            end
        else
            parts[#parts + 1] = Addon:Fmt(key) .. "=" .. Addon:Fmt(value)
        end
    end
    table.sort(parts)
    return table.concat(parts, ", ")
end

-- TooltipInfoSharedDocumentation.lua:54,77 (ItemBinding=20, UsageRequirement=43) and pinned TooltipDataLineType values.
local ITEM_LINES = {
    [3] = true, [9] = true, [10] = true, [15] = true, [20] = true, [30] = true,
    [38] = true, [43] = true, [44] = true, [45] = true, [46] = true,
}

local function itemName(slot)
    local name = type(slot.itemName) == "string" and slot.itemName ~= "" and Addon:Clean(slot.itemName)
        or Addon:Describe(slot.nameRead or slot.link) or "<not_collected: item name unavailable>"
    local id = slot.itemID or Addon:Describe(slot.itemIdRead) or "<not_collected: item ID unavailable>"
    return name .. " (" .. id .. ")"
end

local function slotState(slot)
    if slot.slotID == nil then
        return Addon:Describe(slot.info) or "<not_collected: invalid slot ID>"
    end
    local fields = {}
    for _, key in ipairs({ "texture", "itemIdRead", "link" }) do
        local tag = Addon:Describe(slot[key])
        if tag then fields[#fields + 1] = tag end
    end
    return #fields > 0 and table.concat(fields, " ") or "<error: unexpected inventory values>"
end

local function modifierText(itemString)
    if not itemString then return end
    local fields = {}
    for token in (itemString .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = token end
    local parts = {}
    local function add(index, label)
        local id = tonumber(fields[index])
        if id and id > 0 then parts[#parts + 1] = label .. id end
    end
    add(3, "enchant ID ")
    for index = 4, 7 do add(index, "gem " .. (index - 3) .. " ID ") end
    local count = tonumber(fields[14])
    if count and count > 0 and count == math.floor(count) then
        local bonuses = {}
        for index = 15, math.min(14 + count, #fields) do
            local id = tonumber(fields[index])
            if id and id > 0 then bonuses[#bonuses + 1] = tostring(id) end
        end
        if #bonuses > 0 then parts[#parts + 1] = "bonus IDs " .. table.concat(bonuses, ", ") end
    end
    if #parts > 0 then return table.concat(parts, ", ") end
end

local function itemDetailLines(slot, full, fields, seenDescriptions)
    local lines = {}
    local function add(key, label, format)
        local result = slot[key]
        if fields and not fields[key] then return end
        if not result then return end
        lines[#lines + 1] = label .. (Addon:Describe(result) or format(result.values))
    end
    if not fields then
        local modifiers = modifierText(slot.itemString)
        if modifiers then lines[#lines + 1] = "Modifiers: " .. modifiers end
    end
    if not (slot.isAmmo and slot.stats and slot.stats.info) then
        add("stats", "Stats: ", function(values) return statsText(values[1]) end)
    end
    if not (slot.spell and slot.spell.status == "empty") then
        add("spell", "Item spell: ", function(values)
            return Addon:Fmt(values[1]) .. " (" .. Addon:Fmt(values[2]) .. ")"
        end)
    end
    add("spellDescription", "Effect: ", function(values)
        local spellID = Addon:Val(slot.spell, 2)
        local prior = seenDescriptions and seenDescriptions[spellID]
        if prior and prior.text == values[1] then return "see " .. prior.label .. " for spell " .. spellID end
        if seenDescriptions and spellID then
            seenDescriptions[spellID] = { text = values[1], label = slot.label }
        end
        return Addon:Fmt(values[1])
    end)
    if not fields or fields.tooltip then
        local tag = Addon:Describe(slot.tooltip)
        if tag then
            lines[#lines + 1] = "Item tooltip: " .. tag
        else
            local rows = Addon:Val(slot.tooltip).lines
            for index, row in ipairs(rows) do
                if type(row) == "table" and (ITEM_LINES[row.type]
                    or (full and index > 1 and (row.type == nil or row.type == 0))) then
                    local left = type(row.leftText) == "string" and Addon:Clean(row.leftText) or ""
                    local right = type(row.rightText) == "string" and Addon:Clean(row.rightText) or ""
                    local text = left ~= "" and right ~= "" and (left .. " / " .. right) or left .. right
                    if text ~= "" then lines[#lines + 1] = text end
                end
            end
        end
    end
    if full and not fields then
        local raw = slot.itemString
            or (slot.isAmmo and returnedNothing(slot.link) and "<empty: ammo slot has no item link>")
            or Addon:Describe(slot.link) or "<not_collected: item string unavailable>"
        lines[#lines + 1] = "Item string: " .. raw
    end
    return lines
end

local function slotLine(slot)
    local header = slot.label
    if slot.occupied ~= true then return header .. ": " .. slotState(slot) end
    local parts = { itemName(slot) }
    parts[#parts + 1] = field("quality", slot.quality, qualityText)
    if slot.link.status == "restricted" or slot.link.status == "error" then
        parts[#parts + 1] = field("link", slot.link)
    end
    if slot.isAmmo then
        parts[#parts + 1] = field("count", slot.count) .. " (shared with bag ammo stock)"
        return header .. ": " .. table.concat(parts, "  ")
    end
    parts[#parts + 1] = field("ilvl", slot.itemLevel)
    local count = Addon:Val(slot.count, 1)
    if type(count) ~= "number" or count > 1 then
        parts[#parts + 1] = field("count", slot.count)
    end
    if slot.durability.status == "ok" and not returnedNothing(slot.durability) then
        parts[#parts + 1] = field("durability", slot.durability, durabilityText)
    elseif not returnedNothing(slot.durability) then
        parts[#parts + 1] = "durability=" .. Addon:Describe(slot.durability)
    end
    if slot.isBroken then
        parts[#parts + 1] = "BROKEN"
    elseif slot.broken.status ~= "ok" and not returnedNothing(slot.broken) then
        parts[#parts + 1] = "broken=" .. Addon:Describe(slot.broken)
    end
    parts[#parts + 1] = field("type", slot.itemType, typeText)
    return header .. ": " .. table.concat(parts, "  ")
end

local function render(_, section, out, report)
    local sections = report and report.options and report.options.sections
    local options = sections and sections.equipment
    local detail = options and options.detail or section.detail
    local full = detail == "full"
    if section.savedAt then out:Stale("Equipment", { capturedAt = section.savedAt, data = section }) end
    out:Result("ranged slot shown", section.rangedSlotShown)
    out:Result("ammo needed", section.ammoNeeded)
    out:Result("uses ammo", section.usesAmmo)
    out:Result("has relic slot", section.hasRelicSlot)
    local s = section.summary or {}
    out:Add(string.format("Equipped %d/%d slots, empty %d, unresolved %d",
        s.equipped or 0, s.total or 0, s.empty or 0, s.unresolved or 0))
    local combatEquipped, cosmeticEquipped, mainHand2H, offHandEmpty = 0, 0, false, false
    for _, slot in ipairs(section.slots or {}) do
        if slot.slotName == "ShirtSlot" or slot.slotName == "TabardSlot" then
            if slot.occupied == true then cosmeticEquipped = cosmeticEquipped + 1 end
        else
            if slot.occupied == true then combatEquipped = combatEquipped + 1 end
            if slot.slotName == "MainHandSlot" and slot.occupied == true
                and Addon:Val(slot.itemType, 4) == "INVTYPE_2HWEAPON" then
                mainHand2H = true
            elseif slot.slotName == "SecondaryHandSlot" and slot.occupied == false then
                offHandEmpty = true
            end
        end
    end
    local combatTotal = (mainHand2H and offHandEmpty) and 16 or 17
    if (s.total or 0) > 0 then
        out:Add(string.format("Slot breakdown: combat %d/%d, cosmetic (Shirt/Tabard) %d/2%s",
            combatEquipped, combatTotal, cosmeticEquipped,
            (mainHand2H and offHandEmpty) and " (off-hand unavailable with 2H weapon)" or ""))
    end
    if s.lowestPct then
        out:Add(string.format("Lowest durability %d%% (%s), broken items %d",
            math.floor(s.lowestPct), s.lowestSlot, s.broken))
    end
    local empty = {}
    local function writeSlot(slot)
        if slot.occupied == false then
            empty[#empty + 1] = slot.label
        else
            out:Add(slotLine(slot))
            if slot.occupied then
                for _, line in ipairs(itemDetailLines(slot, full)) do out:Add("  " .. line) end
            end
        end
    end
    for _, slot in ipairs(section.slots or {}) do
        writeSlot(slot)
    end
    if section.ammo then
        writeSlot(section.ammo)
    end
    if #empty > 0 then out:Add("Empty slots: " .. table.concat(empty, ", ")) end
end

-- Only differences from the equipment section belong under Spell Details.
function Addon:RenderEquipmentDetails(items, out, full, report, seenDescriptions)
    local equipment = capturedEquipment(report)
    local originals, lines, empty = {}, {}, {}
    if equipment then
        for _, slot in ipairs(equipment.slots) do originals[slot.slotName] = slot end
        if equipment.ammo then originals[equipment.ammo.slotName] = equipment.ammo end
    end
    for _, slot in ipairs(items or {}) do
        local original = originals[slot.slotName]
        if slot.occupied then
            local fields
            if sameItem(self, original, slot) then
                fields = {}
                for _, key in ipairs(DETAIL_FIELDS) do
                    fields[key] = not sameValue(original[key], slot[key])
                end
            end
            local details = itemDetailLines(slot, full, fields, seenDescriptions)
            if not fields or #details > 0 or slot.itemName ~= original.itemName then
                lines[#lines + 1] = slot.label .. ": " .. itemName(slot)
                for _, line in ipairs(details) do lines[#lines + 1] = "  " .. line end
            end
        elseif slot.occupied == false then
            if not original or original.occupied ~= false then empty[#empty + 1] = slot.label end
        elseif not original or original.occupied ~= nil or slotState(slot) ~= slotState(original) then
            lines[#lines + 1] = slot.label .. ": " .. slotState(slot)
        end
    end
    if #empty > 0 then lines[#lines + 1] = "Empty slots: " .. table.concat(empty, ", ") end
    if #lines > 0 then
        out:Add("")
        out:Add("### Equipped item details")
        for _, line in ipairs(lines) do out:Add(line) end
    end
end

Addon:RegisterCollector("equipment", collect, render)
