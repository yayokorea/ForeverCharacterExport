local _, Addon = ...
-- luacheck: read globals Enum

-- Planning section: six independent read-only sub-blocks. One failing API (or one Lua error) must not hide the others;
-- every block carries its own state/completeness. Nothing here changes user state: no spec switch, no equip, no
-- trainer filter change, no window opened, no server data request (research doc section 7).
--
-- Evidence. Paths are relative to Interface/AddOns/. "upstream" = references/upstream/ (local copy of the pinned
-- Blizzard UI commit eac30af5...). UNVERIFIED = not found in references/upstream/; the declaration or call site
-- exists only in the research cache dev/.tools/forever-research/ (same pinned commit, files the local copy lacks).
-- Those calls stay behind Probe, so a missing global is reported as unsupported, never as empty.
--
-- (12) Trainer services. ALL UNVERIFIED (cache only): Blizzard_TrainerUI/Mainline/Blizzard_TrainerUI.lua. The
--   research doc names GetTrainerServiceInfo / GetTrainerServiceCost / GetTrainerServiceSkillReq (item 12);
--   GetNumTrainerServices, C_Trainer.GetTrainerType and the TRAINER_SHOW / TRAINER_CLOSED events are NOT named there
--   but block 12 cannot work without them (reported as a rule-1 deviation).
--   * GetNumTrainerServices() -> count (:460). GetTrainerServiceInfo(i) -> name, serviceType, texture, reqLevel,
--     subText, category (:469, :618). Only "used" and "unavailable" appear as serviceType values (:664,:674,:676),
--     so the type is printed raw. GetTrainerServiceSkillReq(i) -> skill, rank, hasSkillReq; a nil skill means no
--     skill requirement (:637-:638). GetTrainerServiceCost(i) -> moneyCost, isProfession (:692); for a pet trainer
--     the cost is training points, not money (:709-:717, TRAINING_POINTS_ABBREV). C_Trainer.GetTrainerType() ->
--     Enum.TrainerType (:444; Blizzard_APIDocumentationGenerated/TrainerDocumentation.lua:20,
--     TrainerConstantsDocumentation.lua:13-16: General 0, TalentsObsolete 1, Tradeskills 2, Pet 3).
--   * Window state: events TRAINER_SHOW / TRAINER_CLOSED (TrainerDocumentation.lua:43,61) plus
--     PLAYER_INTERACTION_MANAGER_FRAME_HIDE for Enum.PlayerInteractionType.Trainer
--     (Blizzard_TrainerUI_Bootstrap.lua:32; PlayerInteractionManagerDocumentation.lua:99-120). Blizzard_TrainerUI is
--     LoadOnDemand, so it is never loaded; if ClassTrainerFrame already exists in _G, IsShown() == false also resets
--     a stale open flag. The /fce window is a plain CreateFrame frame (UI.lua), not a UIPanel, and Collect() runs
--     before it is shown, so opening it does not close a trainer. Not persisted (live only).
--   * The list the UI shows can be narrowed by the trainer filters (SavedVariables TRAINER_FILTER_*, TrainerUI.toc:3),
--     so completeness is reported as unknown. Filters are never changed.
-- (13) Spec groups and equipment sets.
--   * GetNumSpecGroups() -> number (upstream Blizzard_PlayerSpells/Camelot/ClassTalents/Blizzard_ClassTalentsFrame.lua:
--     124, Blizzard_PlayerSpells/Blizzard_PlayerSpellsFrame.lua:901). C_SpecializationInfo.GetActiveSpecGroup and
--     GetCombatConfigIDForSpecGroup(groupIndex) -> configID|nil (upstream SpecializationInfoDocumentation.lua:41,90;
--     ClassTalentsFrame.lua:112,120,183: a nil config means the group has no combat config).
--   * C_Traits.GetConfigInfo / GetTreeCurrencyInfo(configID, treeID, excludeStagedChanges): same calls as Talents.lua
--     (upstream SharedTraitsDocumentation.lua; Blizzard_SharedTalentUtil.lua:148-155). Only config + point currency
--     are read for each group; nodes are not walked.
--   * C_EquipmentSet.GetEquipmentSetIDs() -> {id...} (upstream PaperDollFrame.lua:3217). GetEquipmentSetInfo(id)
--     -> name, iconFileID, setID, isEquipped, numItems, numEquipped, numInInventory, numLost, numIgnored (call
--     sites upstream PaperDollFrame.lua:2788,3159,3193 use returns 1-4 and 8; the full return list is the
--     declaration in the research cache EquipmentManagerDocumentation.lua:128-148 = UNVERIFIED for returns 5-9).
--     GetEquipmentSetAssignedSpec(id) -> specIndex|nil (PaperDollFrame.lua:2603,3121). GetIgnoredSlots(id) ->
--     {slot=bool} (PaperDollFrame.lua:1560-1563). Set contents (GetItemIDs) are NOT read: that call is declared only
--     in the research cache and is not named by the research doc.
-- (14) Flyouts. Discovered from the spellbook only: C_SpellBook.GetSpellBookItemInfo(slot, Enum.SpellBookSpellBank.
--   Player) with itemType Flyout (4) where actionID is the flyoutID (upstream SpellBookDocumentation.lua:1016-1018,
--   SpellBookConstantsDocumentation.lua:27-31, Blizzard_SpellBookItem.lua:160). Upstream call sites:
--   `local _, _, numSlots = GetFlyoutInfo(flyoutID)` (Blizzard_PlayerSpellsFrame.lua:676) and
--   `local _, overrideSpellID, isKnown = GetFlyoutSlotInfo(flyoutID, i)` (:680). UNVERIFIED in upstream (cache
--   Blizzard_ActionBar/Shared/SpellFlyout.lua:295,313; both named by the research doc item 14): GetFlyoutInfo
--   return 4 = isKnown, GetFlyoutSlotInfo returns 1, 4, 5 = spellID, spellName, slotSpecID. Returns 1-2 of
--   GetFlyoutInfo are unnamed in every source and are not interpreted.
--   Action-bar flyout discovery is NOT done: GetActionInfo has no source in the mirror (see ActionBars.lua).
-- (15) Cooldowns and charges (time-stamped snapshot).
--   * C_Spell.GetSpellCooldown(spellIdentifier) -> SpellCooldownInfo|nil, C_Spell.GetSpellCharges(spellIdentifier)
--     -> SpellChargeInfo|nil, both SecretWhenCooldownsRestricted (upstream SpellDocumentation.lua:291-324). Only
--     71139 SpellSharedDocumentation.lua defines SpellCooldownInfo and SpellChargeInfo. isEnabled=false
--     is on hold; isActive indicates an active timer. isOnGCD is not trustworthy outside SPELL_UPDATE_COOLDOWN.
--     A charge recharge timer is distinct from how many charges are currently usable.
--   * C_Item.GetItemCooldown(itemInfo) -> startTimeSeconds, durationSeconds, enableCooldownTimer (upstream
--     ItemDocumentation.lua:434-449; declaration only, no secret flag). Items = equipped slots only (slot IDs from
--     C_PaperDollInfo.GetInventorySlotInfo and GetInventoryItemID, as Equipment.lua); bag items are not scanned.
--   * remaining = startTime + duration - GetTime() (same clock arithmetic as upstream Blizzard_UnitPopupShared/
--     UnitPopupSharedButtonMixins.lua:2217 for another cooldown API; that spell/item startTime uses the GetTime
--     clock is assumed from that pattern and is NOT proven). GetTime: SystemTimeDocumentation.lua:57.
-- (16) PvP rank cap/season/next reward. Camelot/PVPRankFrame.lua (upstream): faction 2800 (:1);
--   C_MajorFactions.GetMajorFactionProgressionInfo (:91,134; fields MajorFactionsDocumentation.lua:287-298),
--   GetTotalReputationForRenownLevel (:147-151; MajorFactionsDocumentation.lua:126), GetRenownRewardsForLevel
--   (:185; MajorFactionsDocumentation.lua:110; reward fields :323-339), C_SeasonInfo.GetTimeUntilCurrentPVPSeasonEnd
--   (:80 call site; 0 = season end not known, :79; the declaration is only in the research cache
--   SeasonInfoDocumentation.lua:29 = UNVERIFIED), GetCurrentArenaSeason() (:35,55,101;
--   a value of 0 hides the season, :103). Weekly cap and next reward follow :140-200.

local PVP_RANK_POINTS_FACTION_ID = 2800
local ITEM_SPELL, ITEM_FLYOUT = 1, 4 -- SpellBookConstantsDocumentation.lua:27-31

local CAP = {
    trainer = 100, specGroups = 4, trees = 6, sets = 20, flyouts = 20, flyoutSlots = 40, spellSlots = 400,
    cooldownList = 40, rewardScan = 60, rewardList = 6,
}

-- Equipped slots checked for item cooldowns (names verified in Equipment.lua; ammo has no on-use cooldown).
local ITEM_SLOTS = {
    "HeadSlot", "NeckSlot", "ShoulderSlot", "BackSlot", "ChestSlot", "ShirtSlot", "TabardSlot", "WristSlot",
    "HandsSlot", "WaistSlot", "LegsSlot", "FeetSlot", "Finger0Slot", "Finger1Slot", "Trinket0Slot", "Trinket1Slot",
    "MainHandSlot", "SecondaryHandSlot", "RangedSlot",
}

local F = {} -- per-block formatters, defined at the end of the file


local function isNumber(v)
    return type(v) == "number"
end

-- A Probe that returned nil: ok call, no value. The API contract decides what that means.
local function returnedNothing(result)
    return type(result) == "table" and result.status == "not_collected" and type(result.values) == "table"
end

-- Run one block reader under pcall so a Lua error in it cannot blank the other blocks.
local function guard(self, parent, key, fn, ...)
    local ok, result = pcall(fn, self, ...)
    if ok and type(result) == "table" then
        parent[key] = result
    else
        local state = self:Failure(ok and "block reader returned no table" or result)
        state.api = "Planning." .. key
        parent[key] = { state = state, complete = false }
    end
end

-- ---------------------------------------------------------------------------------------------------------------
-- (12) Trainer

local function isTrainerInteraction(interactionType)
    local kinds = type(Enum) == "table" and Enum.PlayerInteractionType
    return type(kinds) == "table" and isNumber(kinds.Trainer) and interactionType == kinds.Trainer
end

-- Check an already-loaded ClassTrainerFrame without loading Blizzard_TrainerUI.
local function trainerFrameClosed()
    local frame = _G.ClassTrainerFrame
    if type(frame) ~= "table" and type(frame) ~= "userdata" then return false end
    local okFn, isShown = pcall(function() return frame.IsShown end)
    if not okFn or type(isShown) ~= "function" then return false end
    local ok, shown = pcall(isShown, frame)
    if not ok then return false end
    if type(issecretvalue) == "function" and issecretvalue(shown) then return false end
    if type(canaccessvalue) == "function" and not canaccessvalue(shown) then return false end
    return shown == false
end

local function trainerTypeName(value)
    local enum = type(Enum) == "table" and Enum.TrainerType
    if type(enum) ~= "table" or not isNumber(value) then return nil end
    local match
    for name, member in pairs(enum) do
        if member == value and type(name) == "string" and (not match or name < match) then
            match = name
        end
    end
    return match
end

Addon:On("TRAINER_SHOW", function(self)
    self.planningTrainerOpen = true
    self.planningTrainerSeenAt = self:Now()
end)
Addon:On("TRAINER_CLOSED", function(self)
    self.planningTrainerOpen = false
end)
Addon:On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(self, _, interactionType)
    if isTrainerInteraction(interactionType) then
        self.planningTrainerOpen = false
    end
end)

local function readTrainer(self)
    local block = {}
    local open = self.planningTrainerOpen
    if open == true and trainerFrameClosed() then
        self.planningTrainerOpen = false
        open = false
    end
    if open ~= true then
        block.open = false
        block.state = self:State("not_collected", open == false
            and "trainer window not open (open a trainer, then export)"
            or "no TRAINER_SHOW seen since login; reopen the trainer window, then export")
        block.state.info = true
        return block
    end
    block.open = true
    block.openedAt = self.planningTrainerSeenAt
    block.trainerType = self:Probe("C_Trainer.GetTrainerType")
    local count = self:Read(block, "count", "GetNumTrainerServices")
    if not isNumber(count) or count < 0 or count ~= math.floor(count) then
        block.complete = false
        return block
    end
    local limit = math.min(count, CAP.trainer)
    block.listed = limit
    block.truncated = count > limit
    block.services = {}
    for index = 1, limit do
        local entry = { index = index }
        entry.info = self:Probe("GetTrainerServiceInfo", index)
        entry.cost = self:Probe("GetTrainerServiceCost", index)
        entry.skillReq = self:Probe("GetTrainerServiceSkillReq", index)
        -- TrainerUI.lua:637-638: a nil skill is "no skill requirement", not an unread value.
        if returnedNothing(entry.skillReq) then entry.skillReq.info = true end
        block.services[#block.services + 1] = entry
    end
    -- complete stays nil: the trainer UI filters are not read, so the list may be narrowed.
    block.note = "list may be narrowed by the trainer window filters (not read, not changed)"
    return block
end

-- ---------------------------------------------------------------------------------------------------------------
-- (13a) Spec groups

local function readSpecGroups(self)
    local block = { groups = {} }
    local num = self:Read(block, "numGroups", "GetNumSpecGroups")
    local active = self:Read(block, "activeGroup", "C_SpecializationInfo.GetActiveSpecGroup")
    if not isNumber(num) or num < 0 then
        block.complete = false
        return block
    end
    local limit = math.min(num, CAP.specGroups)
    block.truncated = num > limit
    local complete = not block.truncated
    for group = 1, limit do
        local entry = { group = group, trees = {} }
        if isNumber(active) then entry.isActive = (group == active) end
        block.groups[#block.groups + 1] = entry
        local configID = self:Read(entry, "configID", "C_SpecializationInfo.GetCombatConfigIDForSpecGroup", group)
        if not isNumber(configID) then
            complete = false
        else
            entry.configIDValue = configID
            local config = self:Read(entry, "config", "C_Traits.GetConfigInfo", configID)
            if type(config) ~= "table" or type(config.treeIDs) ~= "table" then
                complete = false
            else
                for index, treeID in ipairs(config.treeIDs) do
                    if index > CAP.trees then
                        entry.treesTruncated = true
                        complete = false
                        break
                    end
                    -- excludeStagedChanges = true: committed state only (as Talents.lua).
                    local tree = { treeID = treeID,
                        currency = self:Probe("C_Traits.GetTreeCurrencyInfo", configID, treeID, true) }
                    if tree.currency.status ~= "ok" then complete = false end
                    entry.trees[#entry.trees + 1] = tree
                end
            end
        end
    end
    block.complete = complete
    return block
end

-- ---------------------------------------------------------------------------------------------------------------
-- (13b) Equipment sets

local function readEquipmentSets(self)
    local block = { sets = {} }
    block.idList = self:Probe("C_EquipmentSet.GetEquipmentSetIDs")
    local ids = self:Val(block.idList)
    if type(ids) ~= "table" then
        block.complete = false
        return block
    end
    local limit = math.min(#ids, CAP.sets)
    block.total = #ids
    block.truncated = #ids > limit
    local complete = not block.truncated
    for index = 1, limit do
        local setID = ids[index]
        local set = { setID = setID }
        block.sets[#block.sets + 1] = set
        if not isNumber(setID) then
            complete = false
        else
            set.info = self:Probe("C_EquipmentSet.GetEquipmentSetInfo", setID)
            set.spec = self:Probe("C_EquipmentSet.GetEquipmentSetAssignedSpec", setID)
            set.ignored = self:Probe("C_EquipmentSet.GetIgnoredSlots", setID)
            -- MayReturnNothing; the UI treats a nil spec as "not assigned" (PaperDollFrame.lua:3121).
            if returnedNothing(set.spec) then set.spec.info = true end
            if set.info.status ~= "ok" then complete = false end
        end
    end
    block.complete = complete
    return block
end

-- ---------------------------------------------------------------------------------------------------------------
-- Shared spellbook pass for (14) and (15). Plain data only: probes are kept just for failures.

local function playerBank()
    local banks = type(Enum) == "table" and Enum.SpellBookSpellBank
    if type(banks) == "table" and isNumber(banks.Player) then return banks.Player end
end

local function scanSpellbook(self)
    local scan = { spells = {}, flyouts = {}, okReads = 0, unreadable = 0, failures = {} }
    local count = self:Read(scan, "numSkillLines", "C_SpellBook.GetNumSpellBookSkillLines")
    local bank = playerBank()
    if not bank then
        scan.state = self:State("unsupported", "Enum.SpellBookSpellBank.Player unavailable at runtime")
        scan.complete = false
        return scan
    end
    if not isNumber(count) or count < 0 then
        scan.complete = false
        return scan
    end
    local total = 0
    local complete = true
    for lineIndex = 1, count do
        local line = self:Probe("C_SpellBook.GetSpellBookSkillLineInfo", lineIndex)
        local info = self:Val(line)
        if type(info) ~= "table" then
            complete = false
            scan.unreadable = scan.unreadable + 1
            if #scan.failures < 3 then scan.failures[#scan.failures + 1] = line end
        elseif info.shouldHide ~= true and info.offSpecID == nil then
            local offset, size = info.itemIndexOffset, info.numSpellBookItems
            if not isNumber(offset) or not isNumber(size) or offset < 0 or size < 0 then
                complete = false
            else
                scan.okReads = scan.okReads + 1
                for slot = offset + 1, offset + size do
                    if total >= CAP.spellSlots then
                        scan.truncated = true
                        complete = false
                        break
                    end
                    total = total + 1
                    local item = self:ProbeSpellBookItemInfo(slot, bank)
                    local spell = self:Val(item)
                    if type(spell) ~= "table" then
                        complete = false
                        scan.unreadable = scan.unreadable + 1
                        if #scan.failures < 3 then scan.failures[#scan.failures + 1] = item end
                    else
                        scan.okReads = scan.okReads + 1
                        if spell.isOffSpec ~= true then
                            local name = type(spell.name) == "string" and spell.name or nil
                            if spell.itemType == ITEM_FLYOUT and isNumber(spell.actionID) then
                                scan.flyouts[#scan.flyouts + 1] = { slot = slot, flyoutID = spell.actionID,
                                    name = name }
                            elseif spell.itemType == ITEM_SPELL and spell.isPassive ~= true then
                                local id = isNumber(spell.spellID) and spell.spellID or spell.actionID
                                if isNumber(id) then
                                    scan.spells[#scan.spells + 1] = { slot = slot, spellID = id, name = name }
                                end
                            end
                        end
                    end
                end
            end
        end
        if scan.truncated then break end
    end
    scan.slotsRead = total
    scan.complete = complete
    return scan
end

-- ---------------------------------------------------------------------------------------------------------------
-- (14) Flyouts

local function readFlyouts(self, scan)
    local block = { flyouts = {}, spellbookComplete = scan.complete, spellbookState = scan.state,
        okReads = scan.okReads,
        spellbook = { numSkillLines = scan.numSkillLines, failures = scan.failures, slotsRead = scan.slotsRead,
            truncated = scan.truncated, unreadable = scan.unreadable, spellsFound = #scan.spells } }
    if scan.state or scan.complete == nil then
        block.complete = false
        return block
    end
    local limit = math.min(#scan.flyouts, CAP.flyouts)
    block.total = #scan.flyouts
    block.truncated = #scan.flyouts > limit
    local complete = scan.complete and not block.truncated
    for index = 1, limit do
        local source = scan.flyouts[index]
        local entry = { slot = source.slot, flyoutID = source.flyoutID, name = source.name, slots = {} }
        block.flyouts[#block.flyouts + 1] = entry
        entry.info = self:Probe("GetFlyoutInfo", source.flyoutID)
        local numSlots = self:Val(entry.info, 3)
        if not isNumber(numSlots) then
            complete = false
        else
            entry.numSlots = numSlots
            entry.isKnown = self:Val(entry.info, 4)
            local shown = math.min(numSlots, CAP.flyoutSlots)
            if numSlots > shown then
                entry.slotsTruncated = true
                complete = false
            end
            for slot = 1, shown do
                local result = self:Probe("GetFlyoutSlotInfo", source.flyoutID, slot)
                if result.status ~= "ok" then complete = false end
                entry.slots[#entry.slots + 1] = { index = slot, info = result }
            end
        end
    end
    block.complete = complete
    return block
end

-- ---------------------------------------------------------------------------------------------------------------
-- (15) Cooldowns and charges

local KNOWN_COOLDOWN_KEYS = {
    startTime = true, duration = true, isEnabled = true, isActive = true, modRate = true, isOnGCD = true,
}

local function readSpellCooldowns(self, scan, now)
    local block = { entries = {}, counts = { checked = 0, ready = 0, active = 0, held = 0, noValue = 0, restricted = 0,
        errors = 0, badShape = 0, chargeSpells = 0, chargesRestricted = 0, chargesErrors = 0 }, okReads = 0 }
    if scan.state or scan.complete == nil then
        block.complete = false
        block.spellbookState = scan.state
        return block
    end
    local counts = block.counts
    local samples = {}
    for _, spell in ipairs(scan.spells) do
        local cd = block.unsupported or self:Probe("C_Spell.GetSpellCooldown", spell.spellID)
        if cd.status == "unsupported" then
            block.unsupported = cd
        end
        counts.checked = counts.checked + 1
        local state, remaining
        local info = self:Val(cd)
        if cd.status == "ok" then
            if type(info) == "table" and info.isEnabled == false then
                state = "held"
            elseif type(info) == "table" and info.isEnabled == true and info.isActive == false then
                state = "ready" -- inactive cooldown only; not a claim that a spell can be cast
            elseif type(info) == "table" and info.isEnabled == true and info.isActive == true
                and isNumber(info.duration) and info.duration > 0 then
                state = "active"
                if isNumber(info.startTime) and isNumber(now) and info.modRate == 1 then
                    remaining = math.max(0, info.startTime + info.duration - now)
                end
            else
                counts.badShape = counts.badShape + 1
                samples.badShape = samples.badShape or self:State("error", "invalid cooldown activity or timing fields")
            end
        elseif returnedNothing(cd) then
            counts.noValue = counts.noValue + 1
        elseif cd.status == "restricted" then
            counts.restricted = counts.restricted + 1
            samples.restricted = samples.restricted or cd
        else
            counts.errors = counts.errors + 1
            samples.errors = samples.errors or cd
        end
        local charges = self:Probe("C_Spell.GetSpellCharges", spell.spellID)
        local hasCharges = false
        if charges.status == "ok" and type(self:Val(charges)) == "table" then
            local chargeInfo = self:Val(charges)
            hasCharges = true
            counts.chargeSpells = counts.chargeSpells + 1
            if not isNumber(chargeInfo.currentCharges) or not isNumber(chargeInfo.maxCharges)
                or type(chargeInfo.isActive) ~= "boolean" then
                counts.chargesErrors = counts.chargesErrors + 1
                samples.chargesErrors = samples.chargesErrors or self:State("error", "invalid charge fields")
            end
        elseif charges.status == "restricted" then
            counts.chargesRestricted = counts.chargesRestricted + 1
        elseif not returnedNothing(charges) then
            counts.chargesErrors = counts.chargesErrors + 1
            samples.chargesErrors = samples.chargesErrors or charges
        end
        if state then counts[state] = counts[state] + 1 end
        if state == "active" or state == "held" or hasCharges then
            if #block.entries < CAP.cooldownList then
                block.entries[#block.entries + 1] = { spellID = spell.spellID, name = spell.name, cd = cd,
                    charges = hasCharges and charges or nil, activity = state, remaining = remaining }
            else
                block.entriesTruncated = (block.entriesTruncated or 0) + 1
            end
        elseif state == "ready" then
            block.okReads = block.okReads + 1
        end
    end
    block.samples = samples
    -- Spells that report an identical start/duration share one timer (annotation only; not decided to be the GCD).
    local groups = {}
    for _, entry in ipairs(block.entries) do
        local info = self:Val(entry.cd)
        if entry.activity == "active" and type(info) == "table" and isNumber(info.startTime)
            and isNumber(info.duration) then
            entry.timerKey = info.startTime .. "/" .. info.duration
            groups[entry.timerKey] = (groups[entry.timerKey] or 0) + 1
        end
    end
    for _, entry in ipairs(block.entries) do
        if entry.timerKey then entry.timerShared = groups[entry.timerKey] end
    end
    block.complete = scan.complete and not block.unsupported and counts.restricted == 0 and counts.errors == 0
        and counts.noValue == 0 and counts.badShape == 0 and counts.chargesRestricted == 0 and counts.chargesErrors == 0
        and not block.entriesTruncated
    return block
end

local function readItemCooldowns(self, now, report)
    local block = { entries = {}, counts = { slots = #ITEM_SLOTS, empty = 0, unresolved = 0, checked = 0, ready = 0,
        active = 0, disabled = 0, restricted = 0, errors = 0 }, okReads = 0 }
    block.equipmentSavedAt = self:EquipmentSavedAt(report)
    local counts = block.counts
    for _, slotName in ipairs(ITEM_SLOTS) do
        local slotInfo = self:Probe("C_PaperDollInfo.GetInventorySlotInfo", slotName)
        local slotID = self:Val(slotInfo)
        if not isNumber(slotID) then
            counts.unresolved = counts.unresolved + 1
        else
            block.okReads = block.okReads + 1
            local idResult = self:ReadEquippedItemID(report, slotName, slotID)
            local itemID = self:Val(idResult)
            if returnedNothing(idResult) then
                counts.empty = counts.empty + 1
            elseif not isNumber(itemID) then
                counts.unresolved = counts.unresolved + 1
            else
                local cd = self:Probe("C_Item.GetItemCooldown", itemID)
                counts.checked = counts.checked + 1
                local start, duration = self:Val(cd, 1), self:Val(cd, 2)
                local enabled = self:Val(cd, 3)
                if cd.status == "ok" and enabled == false then
                    counts.disabled = counts.disabled + 1
                elseif cd.status == "ok" and enabled == true and isNumber(duration) and isNumber(start) then
                    local remaining = isNumber(start) and isNumber(now) and (start + duration - now) or nil
                    if duration > 0 and (remaining == nil or remaining > 0) then
                        counts.active = counts.active + 1
                        block.entries[#block.entries + 1] = { slotName = slotName, slotID = slotID, itemID = itemID,
                            cd = cd, remaining = remaining }
                    else
                        counts.ready = counts.ready + 1
                        block.okReads = block.okReads + 1
                    end
                elseif cd.status == "restricted" then
                    counts.restricted = counts.restricted + 1
                    block.sample = block.sample or cd
                else
                    counts.errors = counts.errors + 1
                    block.sample = block.sample or cd
                end
            end
        end
    end
    block.complete = counts.unresolved == 0 and counts.restricted == 0 and counts.errors == 0
    return block
end

local function readCooldowns(self, scan, now, report)
    local block = {}
    guard(self, block, "spells", readSpellCooldowns, scan, now)
    guard(self, block, "items", readItemCooldowns, now, report)
    return block
end

-- ---------------------------------------------------------------------------------------------------------------
-- (16) PvP weekly cap / season / next reward

local function readPvp(self, now)
    local block = { factionID = PVP_RANK_POINTS_FACTION_ID }
    block.progression = self:Probe("C_MajorFactions.GetMajorFactionProgressionInfo", PVP_RANK_POINTS_FACTION_ID)
    block.seasonEnd = self:Probe("C_SeasonInfo.GetTimeUntilCurrentPVPSeasonEnd")
    block.season = self:Probe("GetCurrentArenaSeason")
    local seconds = self:Val(block.seasonEnd)
    if isNumber(seconds) and seconds > 0 and isNumber(now) and now > 0 then
        block.seasonEndsAtServerTime = now + seconds
    end
    local progress = self:Val(block.progression)
    if type(progress) ~= "table" then
        block.complete = false
        return block
    end
    local function total(level)
        if not isNumber(level) then return nil end
        return self:Probe("C_MajorFactions.GetTotalReputationForRenownLevel", PVP_RANK_POINTS_FACTION_ID, level)
    end
    block.totals = {
        current = total(progress.renownLevel),
        currentWeekMax = total(progress.currentWeekProgressiveMaxLevel),
        previousWeekMax = total(progress.previousWeekProgressiveMaxLevel),
        seasonMax = total(progress.maxLevel),
    }
    local cur = self:Val(block.totals.current)
    local weekMax = self:Val(block.totals.currentWeekMax)
    local prevMax = self:Val(block.totals.previousWeekMax)
    if isNumber(cur) and isNumber(progress.renownReputationEarned) then
        block.totalEarned = cur + progress.renownReputationEarned
    end
    if isNumber(weekMax) and isNumber(prevMax) then
        block.weeklyIncrease = weekMax - prevMax
    end
    -- Next reward: first level above the current rank whose reward list is non-empty (PVPRankFrame.lua:180-192).
    if isNumber(progress.renownLevel) and isNumber(progress.maxLevel) then
        local scanned, failures = 0, 0
        block.reward = { scanFrom = progress.renownLevel + 1, scanTo = progress.maxLevel }
        for level = progress.renownLevel + 1, progress.maxLevel do
            if scanned >= CAP.rewardScan then
                block.reward.truncated = true
                break
            end
            scanned = scanned + 1
            local result = self:Probe("C_MajorFactions.GetRenownRewardsForLevel", PVP_RANK_POINTS_FACTION_ID, level)
            local list = self:Val(result)
            if type(list) == "table" and #list > 0 then
                block.reward.level = level
                block.reward.items = {}
                for index, reward in ipairs(list) do
                    if index > CAP.rewardList then
                        block.reward.itemsTruncated = true
                        break
                    end
                    if type(reward) == "table" then
                        block.reward.items[#block.reward.items + 1] = {
                            renownRewardID = reward.renownRewardID, name = reward.name,
                            toastDescription = reward.toastDescription,
                            description = reward.description, itemID = reward.itemID, spellID = reward.spellID,
                            mountID = reward.mountID, titleMaskID = reward.titleMaskID,
                            isAccountUnlock = reward.isAccountUnlock,
                        }
                    end
                end
                break
            elseif result.status ~= "ok" then
                failures = failures + 1
                block.reward.firstFailure = block.reward.firstFailure or result
            end
        end
        block.reward.scanned = scanned
        block.reward.failures = failures
    end
    block.complete = block.progression.status == "ok" and not (block.reward and (block.reward.failures or 0) > 0)
        and not (block.reward and block.reward.truncated)
    return block
end

-- ---------------------------------------------------------------------------------------------------------------

Addon:RegisterCollector("planning", function(self, report)
    local section = { capturedAt = self:Timestamp(), time = self:Probe("GetTime") }
    local now = self:Val(section.time)
    guard(self, section, "trainer", readTrainer)
    guard(self, section, "specGroups", readSpecGroups)
    guard(self, section, "equipmentSets", readEquipmentSets)
    local ok, scan = pcall(scanSpellbook, self)
    if not ok or type(scan) ~= "table" then
        local state = self:Failure(scan)
        state.api = "Planning.spellbook"
        scan = { spells = {}, flyouts = {}, state = state, complete = false }
    end
    guard(self, section, "flyouts", readFlyouts, scan)
    if type(section.flyouts) == "table" and not section.flyouts.spellbook then
        section.flyouts.spellbook = { state = scan.state }
    end
    guard(self, section, "cooldowns", readCooldowns, scan, now, report)
    guard(self, section, "pvp", readPvp, self:Val(section.capturedAt))
    return section
end, function(self, section, out, report)
    for _, item in ipairs({
        { "trainer", "Trainer services" },
        { "specGroups", "Talent groups" },
        { "equipmentSets", "Equipment sets" },
        { "flyouts", "Spellbook flyouts" },
        { "cooldowns", "Cooldowns and charges" },
        { "pvp", "PvP weekly cap, season, and next reward" },
    }) do
        local key, title = item[1], item[2]
        local block = section[key]
        local ok, err = pcall(function()
            if type(block) ~= "table" then
                out:Add("### " .. title .. ": <not_collected: block missing>")
            elseif block.state and block.open == nil then
                -- The block reader itself failed (guard); nothing else to format.
                out:Add("### " .. title .. " [Completeness: incomplete]")
                out:Add("  Status: " .. (self:Describe(block.state) or "ok"))
            else
                F[key](self, block, out, title, section, report)
            end
        end)
        if not ok then
            out:Add("### " .. title .. ": <error: formatter failed: " .. self:Failure(err).reason .. ">")
        end
    end
end)

-- ---------------------------------------------------------------------------------------------------------------
-- Readable report

local function seconds(value)
    local sign = value < 0 and "-" or ""
    value = math.floor(math.abs(value))
    if value >= 86400 then
        return sign .. math.floor(value / 86400) .. "d " .. math.floor((value % 86400) / 3600) .. "h"
    elseif value >= 3600 then
        return sign .. math.floor(value / 3600) .. "h " .. math.floor((value % 3600) / 60) .. "m"
    elseif value >= 60 then
        return sign .. math.floor(value / 60) .. "m " .. (value % 60) .. "s"
    end
    return sign .. value .. "s"
end

local function coin(copper)
    copper = math.floor(copper)
    return string.format("%dg %ds %dc", math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100)
end

local function completeness(block)
    if block.complete == true then return "complete" end
    if block.complete == false then return "incomplete" end
    return "unknown"
end

local function head(self, out, title, block, extra)
    -- Titles that start with spaces are sub-blocks and get no "###" marker.
    local marker = string.sub(title, 1, 2) == "  " and "" or "### "
    local text = marker .. title .. " [Completeness: " .. completeness(block)
        .. (extra and (" - " .. extra) or "") .. "]"
    out:Add(text)
    if block.state then
        out:Add("  Status: " .. (self:Describe(block.state) or "ok"))
    end
end

-- A name or a "<not_collected>" fallback; both cleaned for plain text.
local function nameOf(self, value)
    if type(value) == "string" and value ~= "" then return self:Clean(value) end
    return "<not_collected: name missing>"
end

function F.trainer(self, block, out, title)
    if block.open == false then
        head(self, out, title, block, "trainer window closed")
        out:Add("  Open a trainer window and export again to capture its services. "
            .. "Trainer API availability still needs in-game confirmation.")
        return
    end
    local unit = "cost unit unknown"
    local pet
    local kind = self:Val(block.trainerType)
    if isNumber(kind) then
        if type(Enum) == "table" and type(Enum.TrainerType) == "table" and isNumber(Enum.TrainerType.Pet) then
            pet = kind == Enum.TrainerType.Pet
            unit = pet and "cost in training points" or "cost in copper"
        end
    end
    head(self, out, title, block, block.note)
    if isNumber(block.openedAt) then
        out:Add("  Trainer window opened: " .. self:Date(block.openedAt))
    end
    out:Result("  Trainer type", block.trainerType, function(value)
        local name = trainerTypeName(value)
        return name and (self:Fmt(value) .. " (" .. name .. ")") or self:Fmt(value)
    end)
    out:Result("  Service count", block.count)
    if not block.services then return end
    out:Add("  Services shown: " .. block.listed .. (block.truncated and " (truncated at the limit)" or "")
        .. " / " .. unit .. " / service types shown as returned")
    for _, entry in ipairs(block.services) do
        local tag = self:Describe(entry.info)
        local line = "  - #" .. entry.index .. " "
        if tag then
            line = line .. tag
        else
            local v = entry.info.values
            line = line .. nameOf(self, v[1]) .. " | type=" .. self:Fmt(v[2]) .. " | reqLevel=" .. self:Fmt(v[4])
            if type(v[5]) == "string" and v[5] ~= "" then line = line .. " | sub=" .. self:Clean(v[5]) end
            if type(v[6]) == "string" and v[6] ~= "" then line = line .. " | category=" .. self:Clean(v[6]) end
        end
        local costTag = self:Describe(entry.cost)
        if costTag then
            line = line .. " | cost=" .. costTag
        else
            local cost = entry.cost.values[1]
            if isNumber(cost) and pet == false then
                line = line .. " | cost=" .. coin(cost) .. " (" .. cost .. "c)"
            elseif isNumber(cost) and pet then
                line = line .. " | cost=" .. cost .. " training points"
            else
                line = line .. " | cost=" .. self:Fmt(cost) .. " (unit unknown)"
            end
            if entry.cost.values[2] ~= nil then line = line .. " | isProfession=" .. self:Fmt(entry.cost.values[2]) end
        end
        local skillTag = self:Describe(entry.skillReq)
        if entry.skillReq.status == "ok" then
            local s = entry.skillReq.values
            line = line .. " | skillReq=" .. self:Fmt(s[1]) .. " " .. self:Fmt(s[2])
                .. " (met=" .. self:Fmt(s[3]) .. ")"
        elseif returnedNothing(entry.skillReq) then
            line = line .. " | skillReq=none"
        else
            line = line .. " | skillReq=" .. skillTag
        end
        out:Add(line)
    end
end

local function sameTreePoints(self, tree, talents)
    local points = self:Val(tree.currency)
    if type(points) ~= "table" or #points == 0 then return false end
    for _, talentTree in ipairs(talents.trees or {}) do
        if talentTree.treeID == tree.treeID then
            local other = self:Val(talentTree.currency)
            if type(other) ~= "table" or #points ~= #other then return false end
            for index, currency in ipairs(points) do
                local match = other[index]
                if type(currency) ~= "table" or type(match) ~= "table"
                    or not isNumber(currency.spent) or currency.spent ~= match.spent
                    or not isNumber(currency.quantity) or currency.quantity ~= match.quantity then
                    return false
                end
            end
            return true
        end
    end
    return false
end

function F.specGroups(self, block, out, title, _, report)
    head(self, out, title, block, block.truncated and "truncated at the group limit" or nil)
    out:Result("  Group count", block.numGroups)
    local talents = report and report.sections and report.sections.talents
    if talents and (talents.disabled or talents.traversal or talents.status and talents.status ~= "ok") then
        talents = nil
    end
    local active = self:Val(block.activeGroup)
    if not talents or not isNumber(active) or active ~= self:Val(talents.activeGroup) then
        out:Result("  Active group", block.activeGroup)
    end
    for _, group in ipairs(block.groups) do
        local label = "  Group " .. group.group .. (group.isActive and " (active)" or
            (group.isActive == false and " (inactive)" or " (active status unknown)")) .. ": "
        local tag = self:Describe(group.configID)
        if tag then
            out:Add(label .. "config ID " .. tag .. " (group may be absent or its data may still be loading)")
        else
            local config = self:Val(group.config)
            local other = talents and self:Val(talents.config)
            local sameConfig = group.isActive and type(other) == "table" and type(config) == "table"
                and group.group == self:Val(talents.activeGroup) and group.configIDValue == talents.configIDValue
                and type(config.name) == "string" and config.name ~= "" and config.name == other.name
                and isNumber(config.type) and config.type == other.type
            local text = label .. "config " .. group.configIDValue
            if type(config) == "table" then
                text = text .. " name=" .. nameOf(self, config.name) .. " type=" .. self:Fmt(config.type)
            else
                text = text .. " " .. (self:Describe(group.config) or "<error: config shape>")
            end
            if not sameConfig then out:Add(text) end
            for _, tree in ipairs(group.trees) do
                if not sameConfig or not sameTreePoints(self, tree, talents) then
                    local currencies = self:Val(tree.currency)
                    if type(currencies) == "table" then
                        local parts = {}
                        for _, c in ipairs(currencies) do
                            if type(c) == "table" and isNumber(c.spent) and isNumber(c.quantity) then
                                parts[#parts + 1] = "spent " .. c.spent .. " / remaining " .. c.quantity
                            end
                        end
                        local amounts = #parts > 0 and table.concat(parts, "; ")
                            or "<not_collected: no usable currency entry>"
                        out:Add("    tree " .. tostring(tree.treeID) .. ": " .. amounts)
                    else
                        out:Add("    tree " .. tostring(tree.treeID) .. ": " .. (self:Describe(tree.currency)
                            or "<error: currency shape>"))
                    end
                end
            end
            if group.treesTruncated then out:Add("    ... tree list truncated") end
        end
    end
end

function F.equipmentSets(self, block, out, title)
    head(self, out, title, block, block.truncated and "truncated at the set limit" or nil)
    local tag = self:Describe(block.idList)
    if tag then
        out:Add("  Set list: " .. tag)
        return
    end
    out:Add("  Sets: " .. block.total .. (block.truncated and " (truncated)" or "")
        .. ". Set contents are not collected.")
    for _, set in ipairs(block.sets) do
        local infoTag = set.info and self:Describe(set.info)
        if not set.info then
            out:Add("  - set " .. tostring(set.setID) .. ": <error: set ID is not a number>")
        elseif infoTag then
            out:Add("  - set " .. tostring(set.setID) .. ": " .. infoTag)
        else
            local v = set.info.values
            out:Add("  - " .. nameOf(self, v[1]) .. " (setID " .. self:Fmt(v[3]) .. ") setEquipped=" .. self:Fmt(v[4])
                .. " items=" .. self:Fmt(v[5]) .. " equipped=" .. self:Fmt(v[6]) .. " inBags=" .. self:Fmt(v[7])
                .. " lost=" .. self:Fmt(v[8]) .. " ignored=" .. self:Fmt(v[9]))
            if set.spec.status == "ok" then
                out:Add("      Assigned talent group index: " .. self:Fmt(set.spec.values[1]))
            elseif returnedNothing(set.spec) then
                out:Add("      Assigned talent group: none")
            else
                out:Add("      Assigned talent group: " .. self:Describe(set.spec))
            end
            local ignoredTag = self:Describe(set.ignored)
            if ignoredTag then
                if not returnedNothing(set.ignored) then out:Add("      Ignored slots: " .. ignoredTag) end
            else
                local ignored = {}
                for slot, flag in pairs(set.ignored.values[1] or {}) do
                    if flag == true and isNumber(slot) then ignored[#ignored + 1] = slot end
                end
                table.sort(ignored)
                if #ignored > 0 then out:Add("      Ignored slots: " .. table.concat(ignored, ",")) end
            end
        end
    end
end

function F.flyouts(self, block, out, title)
    local full = self:IsDetailFull("planning")
    head(self, out, title, block, "spellbook only")
    if block.spellbookState then
        out:Add("  Spellbook read: " .. (self:Describe(block.spellbookState) or "ok"))
    end
    local book = block.spellbook or {}
    if book.numSkillLines and self:Describe(book.numSkillLines) then
        out:Add("  Spellbook skill line count: " .. self:Describe(book.numSkillLines))
    end
    if book.slotsRead then
        out:Add("  Spellbook slots read: " .. book.slotsRead
            .. ((book.unreadable or 0) > 0 and (", unreadable " .. book.unreadable) or "")
            .. (book.truncated and ", truncated at the slot limit" or ""))
    end
    if not block.total then return end
    if block.total == 0 then
        out:Add("  Spellbook flyouts found: 0"
            .. (block.spellbookComplete and "" or " (spellbook read was incomplete)"))
        return
    end
    out:Add("  Flyouts found: " .. block.total .. (block.truncated and " (truncated)" or ""))
    out:Add("  Note: Flyout slots include unlearned spells that do not appear as top-level spellbook future entries.")
    for _, flyout in ipairs(block.flyouts) do
        local tag = self:Describe(flyout.info)
        local line = "  - " .. nameOf(self, flyout.name) .. " (flyoutID " .. flyout.flyoutID .. ", book slot "
            .. flyout.slot .. ")"
        if tag then
            out:Add(line .. ": " .. tag)
        else
            out:Add(line .. " known=" .. self:Fmt(flyout.isKnown) .. " slots=" .. self:Fmt(flyout.numSlots)
                .. (flyout.slotsTruncated and " (truncated at the slot limit)" or ""))
            local hidden = 0
            for _, slot in ipairs(flyout.slots) do
                local slotTag = self:Describe(slot.info)
                if not full and not slotTag and slot.info.values[3] == false then
                    -- Summary: a slot the player has not learned (isKnownSlot == false) is only counted.
                    hidden = hidden + 1
                elseif slotTag then
                    out:Add("      " .. slot.index .. ": " .. slotTag)
                else
                    local v = slot.info.values
                    local text = "      " .. slot.index .. ": " .. nameOf(self, v[4]) .. " spellID=" .. self:Fmt(v[1])
                    if v[2] ~= nil and v[2] ~= v[1] then text = text .. " overrideSpellID=" .. self:Fmt(v[2]) end
                    text = text .. " learned=" .. self:Fmt(v[3])
                    if v[5] ~= nil and v[5] ~= 0 then text = text .. " specID=" .. self:Fmt(v[5]) end
                    out:Add(text)
                end
            end
            if hidden > 0 then
                out:Add("      (Summary hides " .. hidden .. " unlearned slots. Enable full detail to list them.)")
            end
        end
    end
end

local function extraFields(self, info)
    local keys = {}
    for key, value in pairs(info) do
        local kind = type(value)
        if not KNOWN_COOLDOWN_KEYS[key] and (kind == "boolean" or kind == "number" or kind == "string") then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for _, key in ipairs(keys) do parts[#parts + 1] = tostring(key) .. "=" .. self:Fmt(info[key]) end
    return parts
end

local function cooldownText(self, info, remaining, nowTag)
    local parts = {}
    if remaining ~= nil then
        parts[#parts + 1] = "remaining " .. seconds(remaining)
    else
        parts[#parts + 1] = "remaining " .. (nowTag or "<not_collected: timer estimate unavailable>")
    end
    parts[#parts + 1] = "total " .. seconds(info.duration) .. " (start " .. self:Fmt(info.startTime) .. ")"
    parts[#parts + 1] = "isEnabled=" .. self:Fmt(info.isEnabled)
    if info.modRate ~= nil then parts[#parts + 1] = "modRate=" .. self:Fmt(info.modRate) .. " (not applied)" end
    return table.concat(parts, " | ")
end

local function formatSpellCooldowns(self, block, out, nowTag)
    head(self, out, "  Spells", block)
    if block.spellbookState then
        out:Add("    Spellbook read: " .. (self:Describe(block.spellbookState) or "ok"))
    end
    if block.unsupported then
        out:Add("    " .. self:Describe(block.unsupported))
    end
    local c = block.counts
    out:Add("    Spells checked: " .. c.checked .. " | not on cooldown: " .. c.ready .. ", on cooldown: " .. c.active
        .. ", on hold: " .. c.held .. ", no value: " .. c.noValue
        .. ", restricted: " .. c.restricted .. ", errors: " .. c.errors
        .. (c.badShape > 0 and (", unexpected results: " .. c.badShape) or ""))
    out:Add("    Spells with charges: " .. c.chargeSpells .. " (charge data restricted: " .. c.chargesRestricted
        .. ", errors: " .. c.chargesErrors .. ")")
    if c.restricted > 0 or c.chargesRestricted > 0 then
        out:Add("    <restricted: cooldown data is restricted in some contexts. Readiness is unknown>")
    end
    out:Add("    Global cooldown identity is unverified outside a SPELL_UPDATE_COOLDOWN event.")
    for _, entry in ipairs(block.entries) do
        local info = self:Val(entry.cd)
        local text = "    - " .. nameOf(self, entry.name) .. " (spellID " .. entry.spellID .. ") "
        if entry.activity == "active" and type(info) == "table" then
            text = text .. cooldownText(self, info, entry.remaining, nowTag)
            if entry.timerShared and entry.timerShared > 1 then
                text = text .. " | shared timer: " .. entry.timerShared .. " spells"
            end
            local extra = extraFields(self, info)
            if #extra > 0 then text = text .. " | Other fields: " .. table.concat(extra, ",") end
        elseif entry.activity == "held" then
            text = text .. "on hold (cooldown timer disabled)"
        elseif entry.activity == "ready" then
            text = text .. "not on cooldown"
        else
            text = text .. "cooldown unknown: " .. (self:Describe(entry.cd) or "invalid cooldown fields")
        end
        if entry.charges then
            local charge = self:Val(entry.charges)
            text = text .. " | charges available=" .. self:Fmt(charge.currentCharges)
                .. "/" .. self:Fmt(charge.maxCharges)
                .. " recharging=" .. self:Fmt(charge.isActive)
            if charge.isActive == true then
                text = text .. " (start=" .. self:Fmt(charge.cooldownStartTime)
                    .. ", duration=" .. self:Fmt(charge.cooldownDuration) .. ", rate=" .. self:Fmt(charge.chargeModRate)
                    .. ")"
            end
        end
        out:Add(text)
    end
    if block.entriesTruncated then
        out:Add("    ... " .. block.entriesTruncated .. " more (list limit " .. CAP.cooldownList .. ", truncated)")
    end
    local samples = {}
    for name in pairs(block.samples or {}) do samples[#samples + 1] = name end
    table.sort(samples)
    for _, name in ipairs(samples) do
        out:Add("    Example issue (" .. name .. "): " .. (self:Describe(block.samples[name]) or "ok"))
    end
end

local function formatItemCooldowns(self, block, out, nowTag)
    head(self, out, "  Equipped items", block)
    if block.equipmentSavedAt then
        out:Stale("    Worn items", { capturedAt = block.equipmentSavedAt, data = block })
    end
    local c = block.counts
    out:Add("    Slots: " .. c.slots .. " | empty: " .. c.empty .. ", unresolved: " .. c.unresolved
        .. ", checked: " .. c.checked .. " (not on cooldown: " .. c.ready .. ", on cooldown: " .. c.active
        .. ", timer disabled: " .. c.disabled .. ", restricted: " .. c.restricted .. ", errors: " .. c.errors .. ")")
    for _, entry in ipairs(block.entries) do
        local v = entry.cd.values
        local remaining = entry.remaining ~= nil and ("remaining " .. seconds(entry.remaining))
            or ("remaining " .. (nowTag or "<not_collected: timer estimate unavailable>"))
        out:Add("    - " .. entry.slotName .. " item " .. entry.itemID .. " " .. remaining .. " | total "
            .. seconds(v[2]) .. " (start " .. self:Fmt(v[1]) .. ") enableCooldownTimer=" .. self:Fmt(v[3]))
    end
    if block.sample then out:Add("    Example issue: " .. (self:Describe(block.sample) or "ok")) end
end

function F.cooldowns(self, block, out, title, section)
    local nowTag = self:Describe(section.time)
    if block.state then
        head(self, out, title, block)
        return
    end
    local complete = type(block.spells) == "table" and block.spells.complete == true
        and type(block.items) == "table" and block.items.complete == true
    out:Add("### " .. title .. " [Captured at: " .. self:Date(self:Val(section.capturedAt)) .. ", GetTime="
        .. self:Fmt(self:Val(section.time)) .. ". Values change over time] [Completeness: "
        .. (complete and "complete" or "partial") .. "]")
    for _, part in ipairs({ { "spells", formatSpellCooldowns }, { "items", formatItemCooldowns } }) do
        local sub = block[part[1]]
        if type(sub) ~= "table" then
            out:Add("  " .. part[1] .. ": <not_collected: block missing>")
        elseif sub.state then
            head(self, out, "  " .. part[1], sub)
        else
            part[2](self, sub, out, nowTag)
        end
    end
end

function F.pvp(self, block, out, title)
    head(self, out, title, block)
    local progress = self:Val(block.progression)
    if type(progress) ~= "table" then
        out:Result("  Progression data (faction ID " .. block.factionID .. ")",
            block.progression)
    else
        out:Add("  Rank " .. self:Fmt(progress.renownLevel) .. " / season max " .. self:Fmt(progress.maxLevel)
            .. " | points at current rank: " .. self:Fmt(progress.renownReputationEarned)
            .. (isNumber(progress.renownLevelThreshold) and progress.renownLevelThreshold > 0
                and (" / " .. progress.renownLevelThreshold) or " (no positive threshold reported)") .. " | weekNumber="
            .. self:Fmt(progress.weekNumber))
        out:Add("  Weekly rank cap: " .. self:Fmt(progress.currentWeekProgressiveMaxLevel) .. " / last week: "
            .. self:Fmt(progress.previousWeekProgressiveMaxLevel))
        local names = { current = "Current rank", currentWeekMax = "This week's rank cap",
            previousWeekMax = "Last week's rank cap", seasonMax = "Season max rank" }
        for _, key in ipairs({ "current", "currentWeekMax", "previousWeekMax", "seasonMax" }) do
            local result = block.totals and block.totals[key]
            if result then
                local tag = self:Describe(result)
                out:Add("  " .. names[key] .. " total points required: "
                    .. (tag or self:Fmt(result.values[1])))
            end
        end
        local capTotal = block.totals and self:Val(block.totals.currentWeekMax)
        if isNumber(block.totalEarned) then
            if capTotal == 0 then
                out:Add("  Season points: " .. block.totalEarned
                    .. " | weekly cap: none displayed")
            else
                out:Add("  Season points: " .. block.totalEarned
                    .. " | weekly cap total: " .. self:Fmt(capTotal))
            end
        else
            out:Add("  Season points: <not_collected: rank total or current rank points unavailable>")
        end
        if isNumber(block.weeklyIncrease) then
            out:Add("  Weekly cap increase: " .. block.weeklyIncrease)
        end
    end
    local seasonTag = self:Describe(block.seasonEnd)
    if seasonTag then
        out:Add("  Season ends in: " .. seasonTag)
    else
        local secs = block.seasonEnd.values[1]
        if secs == 0 then
            out:Add("  Season ends in: <not_collected: end time unknown (no season timer reported)>")
        elseif isNumber(secs) then
            out:Add("  Season ends in: " .. seconds(secs) .. " (at capture)"
                .. (block.seasonEndsAtServerTime
                    and (", estimated from server time: " .. self:Date(block.seasonEndsAtServerTime)) or ""))
        else
            out:Add("  Season ends in: <error: unexpected value " .. self:Fmt(secs) .. ">")
        end
    end
    local seasonNumberTag = self:Describe(block.season)
    if seasonNumberTag then
        out:Add("  Current season: " .. seasonNumberTag)
    elseif block.season.values[1] == 0 then
        out:Add("  Current season: 0 (no season displayed in game)")
    else
        out:Add("  Current season: " .. self:Fmt(block.season.values[1]))
    end
    local reward = block.reward
    if reward then
        if reward.level then
            out:Add("  Next reward: rank " .. reward.level)
            for _, item in ipairs(reward.items or {}) do
                local label = type(item.name) == "string" and item.name ~= "" and self:Clean(item.name)
                    or (type(item.toastDescription) == "string" and item.toastDescription ~= ""
                        and (self:Clean(item.toastDescription) .. " (from toastDescription)"))
                    or nil
                local text = "    - " .. (label or "<not_collected: name missing>")
                if type(item.description) == "string" and item.description ~= "" then
                    text = text .. ": " .. self:Clean(item.description)
                end
                for _, key in ipairs({ "itemID", "spellID", "mountID", "titleMaskID", "renownRewardID" }) do
                    if item[key] ~= nil then text = text .. " " .. key .. "=" .. self:Fmt(item[key]) end
                end
                if item.isAccountUnlock ~= nil then
                    text = text .. " account unlock=" .. self:Fmt(item.isAccountUnlock)
                end
                out:Add(text)
            end
            if reward.itemsTruncated then out:Add("    ... reward list truncated") end
        elseif reward.truncated then
            out:Add("  Next reward: <not_collected: " .. reward.scanned .. " ranks checked, scan limit reached>")
        elseif reward.failures > 0 then
            out:Add("  Next reward: <not_collected: " .. reward.failures .. " ranks unreadable. "
                .. "Further rewards may exist: "
                .. (self:Describe(reward.firstFailure) or "ok") .. ">")
        elseif reward.scanFrom > reward.scanTo then
            out:Add("  Next reward: already at the season's maximum rank")
        else
            out:Add("  Next reward: ranks " .. reward.scanFrom .. "-" .. reward.scanTo .. " have no rewards")
        end
    end
end
