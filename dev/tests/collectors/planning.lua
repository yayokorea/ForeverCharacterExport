-- Mocked contract tests for the planning collector (not a WoW runtime).
-- luacheck: read globals GetTime
local Addon = AddonUnderTest

-- Full detail prints every flyout slot.
local function run(full, report)
    local savedDb, savedAccount = Addon.db, Addon.accountDB
    Addon:InitializeSettings({}, {})
    Addon:SetSectionOption("planning", "detail", full and "full" or "summary")
    local ok, text, section = pcall(function()
        local collected = Addon.collectors.planning(Addon)
        local out = Addon:NewWriter()
        Addon.formatters.planning(Addon, collected, out, report)
        return out:Output(), collected
    end)
    Addon.db, Addon.accountDB = savedDb, savedAccount
    if not ok then error(text, 0) end
    return text, section
end

local function has(text, needle)
    assert(string.find(text, needle, 1, true), "missing '" .. needle .. "' in:\n" .. text)
end

local function lacks(text, needle)
    assert(not string.find(text, needle, 1, true), "unexpected '" .. needle .. "' in:\n" .. text)
end

local function withTrainer(open, fn)
    Addon.Dispatch(nil, open and "TRAINER_SHOW" or "TRAINER_CLOSED")
    local ok, err = pcall(fn)
    Addon.planningTrainerOpen = nil
    if not ok then error(err, 0) end
end

-- A spellbook with one skill line. items[slot] = SpellBookItemInfo-like table.
local function spellbookApi(items, size)
    return {
        GetNumSpellBookSkillLines = function() return 1 end,
        GetSpellBookSkillLineInfo = function()
            return { name = "Hunter", itemIndexOffset = 0, numSpellBookItems = size or #items, shouldHide = false }
        end,
        GetSpellBookItemInfo = function(slot) return items[slot] end,
    }
end

local function spell(id, name, extra)
    local info = { actionID = id, spellID = id, itemType = 1, name = name, isPassive = false, isOffSpec = false }
    for key, value in pairs(extra or {}) do info[key] = value end
    return info
end

-- A full, healthy fixture. overrides replace whole globals.
local function mock(overrides)
    local items = {
        spell(100, "Arcane Shot"),
        spell(101, "Hunter's Mark"),
        spell(102, "Passive Thing", { isPassive = true }),
        { actionID = 900, itemType = 4, name = "Traps", isPassive = false, isOffSpec = false },
        spell(103, "Off Spec", { isOffSpec = true }),
    }
    local globals = {
        Enum = { SpellBookSpellBank = { Player = 0 }, TrainerType = { General = 0, Pet = 3 } },
        GetTime = function() return 1000 end,
        C_SpellBook = spellbookApi(items),
        C_Spell = {
            GetSpellCooldown = function(id)
                if id == 100 then return { startTime = 990, duration = 30, isActive = true, isEnabled = true, modRate = 1 } end
                if id == 101 then return { startTime = 0, duration = 0, isActive = false, isEnabled = true, modRate = 1 } end
            end,
            GetSpellCharges = function(id)
                if id == 101 then return { currentCharges = 2, maxCharges = 3, isActive = true } end
            end,
        },
        GetFlyoutInfo = function(id)
            if id == 900 then return "x", "y", 2, true end
        end,
        GetFlyoutSlotInfo = function(id, i)
            if id ~= 900 then return end
            if i == 1 then return 1001, 1002, true, "Freezing Trap", 0 end
            return 1003, 1003, false, "Explosive Trap", 0
        end,
        C_PaperDollInfo = {
            GetInventorySlotInfo = function(name)
                if name == "Trinket0Slot" then return 13 end
                if name == "HeadSlot" then return 1 end
            end,
        },
        GetInventoryItemID = function(_, slot)
            if slot == 13 then return 5000 end
            if slot == 1 then return 5001 end
        end,
        C_Item = {
            GetItemCooldown = function(id)
                if id == 5000 then return 995, 60, true end
                return 0, 0, false
            end,
        },
        GetNumSpecGroups = function() return 2 end,
        C_SpecializationInfo = {
            GetActiveSpecGroup = function() return 1 end,
            GetCombatConfigIDForSpecGroup = function(group) if group == 1 then return 310 end end,
        },
        C_Traits = {
            GetConfigInfo = function(id) return { ID = id, name = "Main", type = 1, treeIDs = { 77 } } end,
            GetTreeCurrencyInfo = function() return { { spent = 5, quantity = 2 } } end,
        },
        C_EquipmentSet = {
            GetEquipmentSetIDs = function() return { 4, 9 } end,
            GetEquipmentSetInfo = function(id)
                if id == 4 then return "PvE", 134, 4, true, 2, 2, 0, 0, 0 end
                return "PvP", 135, 9, false, 2, 1, 1, 0, 1
            end,
            GetEquipmentSetAssignedSpec = function(id) if id == 4 then return 1 end end,
            GetIgnoredSlots = function() return { [3] = true, [4] = false } end,
        },
        GetNumTrainerServices = function() return 2 end,
        GetTrainerServiceInfo = function(i) return "Spell " .. i, "available", 1, 10 * i, "Rank " .. i, "Category" end,
        GetTrainerServiceCost = function(i) return 12345 * i, false end,
        GetTrainerServiceSkillReq = function(i) if i == 2 then return "Skinning", 100, false end end,
        C_Trainer = { GetTrainerType = function() return 0 end },
        C_MajorFactions = {
            GetMajorFactionProgressionInfo = function()
                return { renownLevel = 3, previousWeekProgressiveMaxLevel = 4, currentWeekProgressiveMaxLevel = 6,
                    maxLevel = 10, renownReputationEarned = 40, renownLevelThreshold = 150, weekNumber = 2 }
            end,
            GetTotalReputationForRenownLevel = function(_, level) return level * 100 end,
            GetRenownRewardsForLevel = function(_, level)
                if level == 7 then
                    return { { renownRewardID = 1, name = "Reward Mount", description = "A mount", mountID = 55 } }
                end
                return {}
            end,
        },
        C_SeasonInfo = { GetTimeUntilCurrentPVPSeasonEnd = function() return 3 * 86400 end },
        GetCurrentArenaSeason = function() return 2 end,
    }
    for key, value in pairs(overrides or {}) do globals[key] = value end
    return globals
end

Tests["collector.planning.normal"] = function()
    WithGlobals(mock(), function()
        withTrainer(true, function()
            local text, section = run(true)
            -- trainer
            has(text, "### Trainer services [Completeness: unknown - list may be narrowed")
            has(text, "Trainer type: 0 (General)")
            has(text, "Spell 1 | type=available | reqLevel=10 | sub=Rank 1 | category=Category")
            has(text, "cost=1g 23s 45c (12345c)")
            has(text, "skillReq=none")
            has(text, "skillReq=Skinning 100 (met=false)")
            -- spec groups
            has(text, "Group 1 (active): config 310 name=Main")
            has(text, "tree 77: spent 5 / remaining 2")
            has(text, "Group 2 (inactive): config ID <not_collected")
            -- equipment sets
            has(text, "- PvE (setID 4) setEquipped=true items=2 equipped=2 inBags=0 lost=0 ignored=0")
            has(text, "Assigned talent group index: 1")
            lacks(text, "GetItemIDs")
            has(text, "- PvP (setID 9) setEquipped=false")
            has(text, "Assigned talent group: none")
            has(text, "Ignored slots: 3")
            -- flyouts
            has(text, "Flyout slots include unlearned spells")
            has(text, "- Traps (flyoutID 900, book slot 4) known=true slots=2")
            has(text, "1: Freezing Trap spellID=1001 overrideSpellID=1002 learned=true")
            has(text, "2: Explosive Trap spellID=1003 learned=false")
            -- cooldowns: one active spell, one not-on-cooldown spell with charges, passive/off-spec never checked
            has(text, "Spells checked: 2 | not on cooldown: 1, on cooldown: 1")
            has(text, "Arcane Shot (spellID 100) remaining 20s | total 30s (start 990)")
            has(text, "Hunter's Mark (spellID 101) not on cooldown | charges available=2/3 recharging=true")
            lacks(text, "Passive Thing")
            lacks(text, "Off Spec")
            has(text, "Global cooldown identity is unverified")
            -- items (equipped slots only)
            has(text, "Trinket0Slot item 5000 remaining 55s | total 1m 0s (start 995) enableCooldownTimer=true")
            has(text, "Slots: 19 | empty: 0, unresolved: 17, checked: 2 (not on cooldown: 0, on cooldown: 1, timer disabled: 1")
            -- pvp
            has(text, "Rank 3 / season max 10 | points at current rank: 40 / 150")
            has(text, "Weekly rank cap: 6 / last week: 4")
            has(text, "Season points: 340 | weekly cap total: 600")
            has(text, "Weekly cap increase: 200")
            has(text, "Season ends in: 3d")
            has(text, "Current season: 2")
            has(text, "Next reward: rank 7")
            has(text, "Reward Mount: A mount mountID=55")
            assert(section.trainer.open == true and section.cooldowns.spells.counts.active == 1)
        end)
    end)
end

Tests["collector.planning.trainer_not_open"] = function()
    WithGlobals(mock(), function()
        withTrainer(false, function()
            local text, section = run()
            has(text, "### Trainer services [Completeness: unknown - trainer window closed]")
            has(text, "<not_collected: trainer window not open")
            lacks(text, "Spell 1")
            -- informational: not counted as an unread API value
            assert(section.trainer.state.info == true)
        end)
        -- never seen a TRAINER_SHOW this session
        local text = run()
        has(text, "no TRAINER_SHOW seen since login")
    end)
end

Tests["collector.planning.trainer_pet_cost_unit_and_truncation"] = function()
    WithGlobals(mock({
        C_Trainer = { GetTrainerType = function() return 3 end },
        GetNumTrainerServices = function() return 150 end,
    }), function()
        withTrainer(true, function()
            local text, section = run()
            has(text, "Trainer type: 3 (Pet)")
            has(text, "cost in training points")
            has(text, "cost=12345 training points")
            lacks(text, "cost=1g")
            has(text, "Services shown: 100 (truncated at the limit)")
            assert(section.trainer.truncated == true and #section.trainer.services == 100)
        end)
    end)
end

Tests["collector.planning.trainer_unknown_type_does_not_guess_the_unit"] = function()
    WithGlobals(mock({ C_Trainer = false }), function()
        withTrainer(true, function()
            local text = run()
            has(text, "Trainer type: <unsupported")
            has(text, "cost=12345 (unit unknown)")
        end)
    end)
    WithGlobals(mock({ C_Trainer = { GetTrainerType = function() return 99 end } }), function()
        withTrainer(true, function()
            local text = run()
            has(text, "Trainer type: 99\n")
            lacks(text, "Trainer type: 99 (")
        end)
    end)
end

Tests["collector.planning.trainer_closes_on_interaction_hide_and_hidden_frame"] = function()
    local enums = {
        SpellBookSpellBank = { Player = 0 },
        TrainerType = { General = 0, Tradeskills = 2, Pet = 3 },
        PlayerInteractionType = { Trainer = 7, Banker = 8 },
    }
    WithGlobals(mock({ Enum = enums }), function()
        withTrainer(true, function()
            -- Unrelated interaction hide must not close the trainer state.
            Addon.Dispatch(nil, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 8)
            assert(Addon.planningTrainerOpen == true)
            -- Matching Trainer interaction hide resets open state.
            Addon.Dispatch(nil, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 7)
            assert(Addon.planningTrainerOpen == false)
            local text, section = run()
            assert(section.trainer.open == false)
            has(text, "### Trainer services [Completeness: unknown - trainer window closed]")
            has(text, "trainer window not open")
        end)
    end)
    -- If ClassTrainerFrame is already loaded and reports IsShown() == false, reset a stuck open flag.
    WithGlobals(mock({
        Enum = enums,
        ClassTrainerFrame = { IsShown = function() return false end },
    }), function()
        withTrainer(true, function()
            local text, section = run()
            assert(section.trainer.open == false and Addon.planningTrainerOpen == false)
            has(text, "trainer window not open")
            lacks(text, "Service count:")
        end)
    end)
    -- If ClassTrainerFrame is loaded and shown, trainer remains open.
    WithGlobals(mock({
        Enum = enums,
        C_Trainer = { GetTrainerType = function() return 2 end },
        ClassTrainerFrame = { IsShown = function() return true end },
    }), function()
        withTrainer(true, function()
            local text, section = run()
            assert(section.trainer.open == true)
            has(text, "Trainer type: 2 (Tradeskills)")
            has(text, "Service count: 2")
        end)
    end)
end

Tests["collector.planning.blocks_are_independent"] = function()
    -- A Lua error inside one block reader must not hide the other blocks.
    local realProbe = Addon.Probe
    WithGlobals(mock(), function()
        Addon.Probe = function(self, path, ...)
            if path == "GetNumSpecGroups" or path == "C_EquipmentSet.GetEquipmentSetIDs" then
                error("boom " .. path, 0)
            end
            return realProbe(self, path, ...)
        end
        local ok, text, section = pcall(run)
        Addon.Probe = realProbe
        assert(ok, text)
        has(text, "### Talent groups [Completeness: incomplete]")
        has(text, "### Equipment sets [Completeness: incomplete]")
        has(text, "boom GetNumSpecGroups")
        assert(section.specGroups.state.status == "error")
        -- the rest is unaffected
        has(text, "Traps (flyoutID 900")
        has(text, "Arcane Shot (spellID 100)")
        has(text, "Next reward: rank 7")
    end)
end

Tests["collector.planning.unsupported_apis_stay_visible_and_separate"] = function()
    WithGlobals(mock({
        GetNumSpecGroups = false, C_EquipmentSet = false, GetFlyoutInfo = false, C_MajorFactions = false,
        C_Spell = false,
    }), function()
        local text = run()
        has(text, "<unsupported: function unavailable at runtime [GetNumSpecGroups]>")
        has(text, "Set list: <unsupported")
        has(text, "flyoutID 900, book slot 4): <unsupported")
        has(text, "<unsupported: function unavailable at runtime [C_Spell.GetSpellCooldown]>")
        has(text, "[C_MajorFactions.GetMajorFactionProgressionInfo]")
        -- item cooldowns do not depend on the spell API or the spellbook pass
        has(text, "Trinket0Slot item 5000")
    end)
end

Tests["collector.planning.restricted_cooldowns_do_not_leak_or_pretend_ready"] = function()
    WithGlobals(mock({
        C_Spell = {
            GetSpellCooldown = function() return { startTime = FCE_SECRET, duration = FCE_SECRET, isEnabled = true } end,
            GetSpellCharges = function() return { currentCharges = FCE_SECRET } end,
        },
    }), function()
        local text, section = run()
        has(text, "restricted: 2")
        has(text, "Spells with charges: 0 (charge data restricted: 2")
        has(text, "<restricted: cooldown data is restricted")
        has(text, "not on cooldown: 0, on cooldown: 0")
        has(text, "[Completeness: partial]")
        assert(section.cooldowns.spells.complete == false)
        assert(#section.cooldowns.spells.entries == 0)
        assert(section.cooldowns.spells.samples.restricted.status == "restricted")
    end)
end

Tests["collector.planning.unknown_gcd_and_extra_fields_are_shown_not_interpreted"] = function()
    WithGlobals(mock({
        C_Spell = {
            GetSpellCooldown = function(id)
                if id == 100 or id == 101 then
                    return { startTime = 999, duration = 1.5, isActive = true, isEnabled = true, modRate = 1, mysteryFlag = true }
                end
            end,
            GetSpellCharges = function() end,
        },
    }), function()
        local text = run()
        has(text, "shared timer: 2 spells")
        has(text, "Other fields: mysteryFlag=true")
        lacks(text, "GCD=true")
    end)
end

Tests["collector.planning.cooldown_list_is_capped_with_marker"] = function()
    local items = {}
    for id = 1, 60 do items[#items + 1] = spell(id, "S" .. id) end
    WithGlobals(mock({
        C_SpellBook = spellbookApi(items),
        C_Spell = {
            GetSpellCooldown = function() return { startTime = 990, duration = 30, isActive = true, isEnabled = true } end,
            GetSpellCharges = function() end,
        },
    }), function()
        local text, section = run()
        assert(#section.cooldowns.spells.entries == 40)
        assert(section.cooldowns.spells.entriesTruncated == 20)
        has(text, "... 20 more (list limit 40, truncated)")
        has(text, "Spells checked: 60")
        assert(section.cooldowns.spells.complete == false)
    end)
end

Tests["collector.planning.nil_returns_do_not_flood_coverage"] = function()
    local items = {}
    for id = 1, 200 do items[#items + 1] = spell(id, "S" .. id) end
    WithGlobals(mock({
        C_SpellBook = spellbookApi(items),
        C_Spell = { GetSpellCooldown = function() end, GetSpellCharges = function() end },
    }), function()
        local text, section = run()
        has(text, "Spells checked: 200")
        has(text, "no value: 200")
        local counts = Addon:Tally(section)
        -- 200 nil results are counted in the text, not as 400 unread API values
        assert(counts.not_collected < 20, "not_collected=" .. counts.not_collected)
    end)
end

Tests["collector.planning.spellbook_cap_is_marked"] = function()
    local items = {}
    for id = 1, 450 do items[#items + 1] = spell(id, "S" .. id) end
    WithGlobals(mock({
        C_SpellBook = spellbookApi(items),
        C_Spell = { GetSpellCooldown = function() end, GetSpellCharges = function() end },
    }), function()
        local text, section = run()
        assert(section.flyouts.spellbook.truncated == true and section.flyouts.spellbook.slotsRead == 400)
        has(text, "Spellbook slots read: 400, truncated at the slot limit")
        assert(section.cooldowns.spells.complete == false and section.flyouts.complete == false)
    end)
end

Tests["collector.planning.no_flyouts_is_empty_only_when_the_book_was_fully_read"] = function()
    WithGlobals(mock({ C_SpellBook = spellbookApi({ spell(1, "A") }) }), function()
        local text, section = run()
        has(text, "Spellbook flyouts found: 0")
        lacks(text, "spellbook read was incomplete")
        assert(section.flyouts.complete == true)
    end)
    -- one unreadable book slot: zero flyouts is not proof
    local book = spellbookApi({ spell(1, "A"), spell(2, "B") })
    book.GetSpellBookItemInfo = function(slot) if slot == 1 then return spell(1, "A") end end
    WithGlobals(mock({ C_SpellBook = book }), function()
        local text, section = run()
        has(text, "Spellbook flyouts found: 0 (spellbook read was incomplete)")
        assert(section.flyouts.complete == false)
    end)
end

Tests["collector.planning.spellbook_unsupported_marks_flyouts_and_spell_cooldowns_only"] = function()
    WithGlobals(mock({ Enum = {}, C_SpellBook = spellbookApi({}) }), function()
        local text, section = run()
        has(text, "Enum.SpellBookSpellBank.Player unavailable at runtime")
        assert(section.flyouts.complete == false and section.cooldowns.spells.complete == false)
        has(text, "Trinket0Slot item 5000") -- item cooldowns still collected
        has(text, "Next reward: rank 7")
    end)
end

Tests["collector.planning.pvp_unknowns_are_not_zero"] = function()
    WithGlobals(mock({
        C_SeasonInfo = { GetTimeUntilCurrentPVPSeasonEnd = function() return 0 end },
        GetCurrentArenaSeason = function() return 0 end,
        C_MajorFactions = {
            GetMajorFactionProgressionInfo = function()
                return { renownLevel = 0, previousWeekProgressiveMaxLevel = 0, currentWeekProgressiveMaxLevel = 0,
                    maxLevel = 10, renownReputationEarned = 0, renownLevelThreshold = 150, weekNumber = 1 }
            end,
            GetTotalReputationForRenownLevel = function() return 0 end,
            GetRenownRewardsForLevel = function() return {} end,
        },
    }), function()
        local text, section = run()
        has(text, "Season ends in: <not_collected: end time unknown (no season timer reported)")
        has(text, "Current season: 0 (no season displayed in game)")
        has(text, "weekly cap: none displayed")
        has(text, "Next reward: ranks 1-10 have no rewards")
        assert(section.pvp.seasonEndsAtServerTime == nil)
    end)
end

Tests["collector.planning.pvp_missing_faction_and_failed_reward_scan"] = function()
    WithGlobals(mock({
        C_MajorFactions = { GetMajorFactionProgressionInfo = function() end },
    }), function()
        local text, section = run()
        has(text, "Progression data (faction ID 2800): <not_collected")
        assert(section.pvp.complete == false)
    end)
    WithGlobals(mock({
        C_MajorFactions = {
            GetMajorFactionProgressionInfo = function()
                return { renownLevel = 3, previousWeekProgressiveMaxLevel = 3, currentWeekProgressiveMaxLevel = 3,
                    maxLevel = 6, renownReputationEarned = 1, renownLevelThreshold = 100, weekNumber = 1 }
            end,
            GetTotalReputationForRenownLevel = function(_, level) return level end,
            GetRenownRewardsForLevel = function() error("blocked") end,
        },
    }), function()
        local text = run()
        has(text, "Next reward: <not_collected: 3 ranks unreadable. Further rewards may exist")
        lacks(text, "have no rewards")
    end)
end

Tests["collector.planning.pvp_reward_scan_is_capped"] = function()
    local calls = 0
    WithGlobals(mock({
        C_MajorFactions = {
            GetMajorFactionProgressionInfo = function()
                return { renownLevel = 0, previousWeekProgressiveMaxLevel = 0, currentWeekProgressiveMaxLevel = 0,
                    maxLevel = 500, renownReputationEarned = 0, renownLevelThreshold = 100, weekNumber = 1 }
            end,
            GetTotalReputationForRenownLevel = function() return 0 end,
            GetRenownRewardsForLevel = function() calls = calls + 1 return {} end,
        },
    }), function()
        local text = run()
        assert(calls == 60, "calls=" .. calls)
        has(text, "Next reward: <not_collected: 60 ranks checked, scan limit reached>")
    end)
end

Tests["collector.planning.spec_group_without_config_is_not_zero_talents"] = function()
    WithGlobals(mock({ GetNumSpecGroups = function() return 1 end }), function()
        local text, section = run()
        has(text, "Group count: 1")
        lacks(text, "Group 2")
        assert(section.specGroups.complete == true)
    end)
    WithGlobals(mock({
        C_SpecializationInfo = {
            GetActiveSpecGroup = function() return 1 end,
            GetCombatConfigIDForSpecGroup = function() end,
        },
    }), function()
        local text, section = run()
        has(text, "group may be absent or its data may still be loading")
        assert(section.specGroups.complete == false)
    end)
end

Tests["collector.planning.empty_equipment_sets_are_a_real_empty_list"] = function()
    WithGlobals(mock({
        C_EquipmentSet = { GetEquipmentSetIDs = function() return {} end },
    }), function()
        local text, section = run()
        has(text, "Sets: 0.")
        assert(section.equipmentSets.complete == true)
    end)
end

Tests["collector.planning.equipment_set_contents_are_not_read"] = function()
    local called = false
    local sets = mock().C_EquipmentSet
    sets.GetItemIDs = function() called = true return {} end
    WithGlobals(mock({ C_EquipmentSet = sets }), function()
        local text = run()
        assert(not called, "set contents must not be read (no upstream evidence)")
        has(text, "Set contents are not collected.")
    end)
end

Tests["collector.planning.item_cooldown_restricted_is_counted"] = function()
    WithGlobals(mock({ C_Item = { GetItemCooldown = function() return FCE_SECRET, 5, true end } }), function()
        local text, section = run()
        has(text, "restricted: 2, errors: 0)")
        assert(section.cooldowns.items.complete == false and #section.cooldowns.items.entries == 0)
    end)
end

Tests["collector.planning.registered_and_ordered"] = function()
    assert(type(Addon.collectors.planning) == "function" and type(Addon.formatters.planning) == "function")
    local found
    for _, name in ipairs(Addon.order) do if name == "planning" then found = true end end
    assert(found)
end

Tests["collector.planning.flyout_summary_lists_learned_slots_and_counts_the_rest"] = function()
    WithGlobals(mock(), function()
        local text = run(false)
        has(text, "1: Freezing Trap spellID=1001 overrideSpellID=1002 learned=true")
        lacks(text, "2: Explosive Trap")
        has(text, "Summary hides 1 unlearned slots")
    end)
end

Tests["collector.planning.trainer_closed_tells_the_player_what_to_do"] = function()
    WithGlobals(mock(), function()
        local text = run(false)
        has(text, "Open a trainer window and export again")
    end)
end

Tests["collector.planning.dedupes_matching_active_group_and_retains_both_raw_reads"] = function()
    WithGlobals(mock(), function()
        local talents = Addon.collectors.talents(Addon)
        local function render(other)
            return run(false, { sections = { talents = other } })
        end
        local text, planning = render(talents)
        lacks(text, "Group 1 (active): config 310")
        lacks(text, "tree 77: spent 5")
        has(text, "Group 2 (inactive)")
        assert(planning.specGroups.groups[1].configIDValue == 310)
        assert(planning.specGroups.groups[1].trees[1].currency.values[1][1].spent == 5)
        has(render(nil), "Group 1 (active): config 310")
        has(render({ disabled = true }), "tree 77: spent 5")
        has(render({ status = "error" }), "Group 1 (active): config 310")
        talents.trees[1].currency = Addon:State("restricted", "combat")
        has(render(talents), "tree 77: spent 5")
    end)
end

Tests["collector.planning.server_epoch_not_session_uptime"] = function()
    WithGlobals(mock({ GetTime = function() return 15 end, GetServerTime = function() return 1700000000 end }),
        function()
            local _, section = run()
            assert(section.pvp.seasonEndsAtServerTime == 1700000000 + 3 * 86400)
        end)
    WithGlobals(mock({ GetServerTime = function() return nil end }), function()
        local text, section = run()
        assert(section.pvp.seasonEndsAtServerTime == nil)
        has(text, "Season ends in: 3d"); lacks(text, "estimated from server time")
    end)
end

Tests["collector.planning.held_timer_and_readable_charges_do_not_imply_ready"] = function()
    WithGlobals(mock({ C_Spell = {
        GetSpellCooldown = function(id)
            if id == 100 then return FCE_SECRET end
            return { startTime = 1000, duration = 30, isEnabled = false, isActive = false, isOnGCD = true }
        end,
        GetSpellCharges = function(id)
            return { currentCharges = id == 100 and 1 or 2, maxCharges = 2, isActive = id == 100,
                cooldownStartTime = 999, cooldownDuration = 3, chargeModRate = 1 }
        end,
    } }), function()
        local text, section = run()
        local counts = section.cooldowns.spells.counts
        assert(counts.held == 1 and counts.ready == 0 and counts.active == 0 and counts.restricted == 1)
        has(text, "Arcane Shot (spellID 100) cooldown unknown: <restricted")
        has(text, "charges available=1/2 recharging=true")
        has(text, "on hold (cooldown timer disabled) | charges available=2/2 recharging=false")
        lacks(text, "isOnGCD=true")
    end)
end
