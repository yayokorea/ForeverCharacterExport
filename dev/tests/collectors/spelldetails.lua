-- Mocked contract tests for the spelldetails collector (not a WoW runtime).
local PLAYER = 0

local function withSettings(full, fn)
    local addon = AddonUnderTest
    local savedDB, savedAccount = addon.db, addon.accountDB
    addon:InitializeSettings({}, {}, false)
    assert(addon:SetSectionOption("spelldetails", "detail", full and "full" or "summary"))
    local ok, text, section = pcall(fn, addon)
    addon.db, addon.accountDB = savedDB, savedAccount
    if not ok then error(text, 0) end
    return text, section
end

local function run(full, report)
    return withSettings(full, function(addon)
        local section = addon.collectors.spelldetails(addon, report)
        local out = addon:NewWriter()
        addon.formatters.spelldetails(addon, section, out, report)
        return out:Output(), section
    end)
end

local function has(text, needle)
    assert(string.find(text, needle, 1, true), "missing '" .. needle .. "' in:\n" .. text)
end

local function lacks(text, needle)
    assert(not string.find(text, needle, 1, true), "unexpected '" .. needle .. "' in:\n" .. text)
end

local function spell(name, id, extra)
    local item = { actionID = id, spellID = id, itemType = 1, name = name, subName = "", iconID = 1,
        isPassive = false, isOffSpec = false }
    for key, value in pairs(extra or {}) do item[key] = value end
    return item
end

local function equipmentMocks(options)
    options = options or {}
    local slotIds = { HeadSlot = 1, Trinket0Slot = 13, MainHandSlot = 16 }
    local links = options.links or {
        [1] = "|cff1eff00|Hitem:100:0:0:0|h[Hunter Helm]|h|r",
        [13] = "|cffffffff|Hitem:200:5:0:0|h[Whistle]|h|r",
    }
    return {
        C_PaperDollInfo = { GetInventorySlotInfo = function(name) return slotIds[name] end },
        GetInventoryItemLink = function(_, slot) return links[slot] end,
        GetInventoryItemID = function(_, slot)
            local link = links[slot]
            return link and tonumber(string.match(link, "item:(%d+)")) or nil
        end,
        C_Item = options.item or {
            GetItemStats = function(link)
                if string.find(link, "item:100", 1, true) then return { STAT_A = 7, STAT_B = 3 } end
            end,
            GetItemSpell = function(id)
                if id == 200 then return "Call Pet", 883 end
            end,
        },
    }
end

local function fixture(options)
    options = options or {}
    local lines = options.lines or {
        { name = "General", iconID = 1, itemIndexOffset = 0, numSpellBookItems = 3, isGuild = false, shouldHide = false },
        { name = "Hunter", iconID = 1, itemIndexOffset = 3, numSpellBookItems = 4, isGuild = false, shouldHide = false },
        { name = "Off", iconID = 1, itemIndexOffset = 7, numSpellBookItems = 1, isGuild = false, shouldHide = false,
            offSpecID = 253 },
    }
    local items = options.items or {
        [1] = spell("Mount Up", 1),
        [2] = spell("Pet Flyout", 7, { itemType = 4, spellID = nil }),
        [3] = spell("Tracking", 2, { isPassive = true }),
        [4] = spell("Shot", 3),
        [5] = spell("Shot Again", 3), -- same spell ID on a second skill line / slot
        [6] = spell("Future Shot", 4, { itemType = 2 }),
        [7] = spell("Other Spec", 5, { isOffSpec = true }),
    }
    local mocks = equipmentMocks(options)
    mocks.Enum = options.enum or { SpellBookSpellBank = { Player = PLAYER, Pet = 1 } }
    mocks.C_SpellBook = {
        GetNumSpellBookSkillLines = function() return #lines end,
        GetSpellBookSkillLineInfo = function(index) return lines[index] end,
        GetSpellBookItemInfo = function(slot, bank)
            assert(bank == PLAYER, "must read the Player bank only")
            assert(slot < 8, "off-spec skill line slots must not be read")
            return items[slot]
        end,
    }
    local descriptions = options.descriptions or {
        [1] = "Summons a mount. Second line.", [2] = "", [3] = "Shoots |cff00ff00an arrow|r.",
    }
    mocks.C_Spell = options.spell or {
        GetSpellDescription = function(id) return descriptions[id] end,
        GetSpellInfo = function(id)
            if id == 4 then return nil end
            return { name = "S" .. id, iconID = 1, originalIconID = 1, castTime = 1500, minRange = 0, maxRange = 40,
                spellID = id }
        end,
        GetSpellLevelLearned = function(id) return id * 2 end,
        GetSpellPowerCost = function(id)
            if id == 3 then return { { amount = 30, kind = "x" } } end
        end,
    }
    return mocks
end

Tests["collector.spelldetails.compact_default_has_no_description_text"] = function()
    WithGlobals(fixture(), function()
        local text, section = run(false)
        assert(section.detail == "summary")
        -- Unique spell IDs 1, 2, 3 (ID 3 repeated once, flyout / future / off-spec only counted).
        has(text, "Unique spells: 3")
        has(text, "duplicate IDs: 1")
        has(text, "unlearned: 1")
        has(text, "non-spell entries: 1")
        has(text, "off-spec: 1")
        has(text, "Shown: 3 / 3 (complete)")
        lacks(text, "Summons a mount")
        lacks(text, "Future Shot")
        lacks(text, "Other Spec")
        lacks(text, "Pet Flyout")
    end)
end

Tests["collector.spelldetails.empty_description_is_not_loaded_but_nil_is_not_found"] = function()
    local mocks = fixture()
    -- spell 3 has no entry: the API returns nothing (documented: not found)
    local descriptions = { [1] = "Summons a mount.", [2] = "" }
    mocks.C_Spell.GetSpellDescription = function(id) return descriptions[id] end
    WithGlobals(mocks, function()
        local text, section = run(true)
        local byId = {}
        for _, entry in ipairs(section.spells) do byId[entry.spellID] = entry end
        assert(byId[1].description.status == "ok")
        assert(byId[2].description.status == "not_collected")
        assert(string.find(byId[2].description.reason, "not loaded", 1, true))
        assert(byId[3].description.status == "not_collected")
        assert(string.find(byId[3].description.reason, "spell not found", 1, true))
        has(text, "Description: Summons a mount.")
        has(text, "Description: <not_collected: description not loaded")
        has(text, "Description: <not_collected: API returned nothing (documented: spell not found)")
    end)
end

Tests["collector.spelldetails.nil_cost_is_ambiguous_never_free_or_zero"] = function()
    WithGlobals(fixture(), function()
        local text, section = run(true)
        has(text, "cost=<not_collected: no cost data returned>")
        has(text, "cost={amount=30, kind=x}")
        lacks(text, "cost=0")
        lacks(text, "cost=free")
        for _, entry in ipairs(section.spells) do
            if entry.spellID == 1 then assert(entry.cost.status == "not_collected") end
        end
    end)
end

Tests["collector.spelldetails.full_mode_prints_cleaned_description_and_fields"] = function()
    WithGlobals(fixture(), function()
        local text = run(true)
        has(text, "- Mount Up (id=1, General) cast=1.5 s, range=0–40")
        has(text, "learned level=2")
        has(text, "Description: Summons a mount. Second line.")
        has(text, "Shoots an arrow.")
        has(text, "passive")
        -- Same spell ID is detailed once.
        assert(select(2, string.gsub(text, "%(id=3", "")) == 1, "spell ID 3 repeated")
    end)
end

Tests["collector.spelldetails.truncates_at_the_cap_with_a_marker"] = function()
    local items, lines = {}, { { name = "General", iconID = 1, itemIndexOffset = 0, numSpellBookItems = 40,
        isGuild = false, shouldHide = false } }
    for slot = 1, 40 do items[slot] = spell("Spell " .. slot, 1000 + slot) end
    local mocks = fixture({ items = items, lines = lines, descriptions = {} })
    mocks.C_SpellBook.GetSpellBookItemInfo = function(slot) return items[slot] end
    WithGlobals(mocks, function()
        local text, section = run(false)
        assert(#section.spells == 10 and section.spellsTruncated == true)
        has(text, "Shown: 10 / 40 (truncated)")
        lacks(text, "Spell 11 ")
    end)
    -- full mode cap
    items = {}
    lines[1].numSpellBookItems = 300
    for slot = 1, 300 do items[slot] = spell("Spell " .. slot, 2000 + slot) end
    mocks = fixture({ items = items, lines = lines, descriptions = {} })
    mocks.C_SpellBook.GetSpellBookItemInfo = function(slot) return items[slot] end
    WithGlobals(mocks, function()
        local text = run(true)
        has(text, "Shown: 250 / 300 (truncated)")
    end)
end

Tests["collector.spelldetails.long_description_is_clipped_on_a_utf8_boundary"] = function()
    local syllable = "\234\176\128" -- U+AC00, three bytes
    -- The cap counts characters: 400 Korean characters are 1200 bytes and still fit.
    WithGlobals(fixture({ descriptions = { [1] = syllable:rep(400) } }), function()
        local text = run(true)
        has(text, "Description: " .. syllable:rep(400))
        assert(not text:find("truncated, original", 1, true))
    end)
    WithGlobals(fixture({ descriptions = { [1] = syllable:rep(600) } }), function()
        local text = run(true)
        has(text, "Description: " .. syllable:rep(500) .. "... (truncated, original length 600 characters)")
    end)
end

Tests["collector.spelldetails.missing_c_spell_is_unsupported_but_spell_list_survives"] = function()
    local mocks = fixture()
    mocks.C_Spell = false
    WithGlobals(mocks, function()
        local text, section = run(true)
        has(text, "Unsupported spell fields: C_Spell.GetSpellDescription, C_Spell.GetSpellInfo, "
            .. "C_Spell.GetSpellLevelLearned, C_Spell.GetSpellPowerCost")
        has(text, "- Mount Up (id=1, General)")
        has(text, "- Shot (id=3, Hunter)") -- listed under its first skill line
        assert(section.spells[1].description.status == "unsupported")
        lacks(text, "cost=")
        lacks(text, "learned level=")
    end)
end

Tests["collector.spelldetails.restricted_description_does_not_erase_others"] = function()
    local mocks = fixture()
    mocks.C_Spell.GetSpellDescription = function(id)
        if id == 1 then return FCE_SECRET end
        if id == 2 then error("desc boom", 0) end
        return "ok text"
    end
    WithGlobals(mocks, function()
        local text = run(true)
        has(text, "Description: <restricted")
        has(text, "Description: <error: desc boom [C_Spell.GetSpellDescription]>")
        has(text, "Description: ok text")
    end)
end

Tests["collector.spelldetails.missing_bank_enum_is_unsupported_but_equipment_survives"] = function()
    WithGlobals(fixture({ enum = {} }), function()
        local text, section = run(false)
        assert(section.spells == nil)
        has(text, "Spellbook: <unsupported: Enum.SpellBookSpellBank.Player unavailable at runtime>")
        has(text, "Head: Hunter Helm (100)")
    end)
end

Tests["collector.spelldetails.equipment_summary_preserves_stats_and_effects"] = function()
    local mocks = fixture()
    mocks.C_Spell.GetSpellDescription = function(id)
        if id == 883 then return "Calls your pet." end
    end
    WithGlobals(mocks, function()
        local text = run(false)
        has(text, "### Equipped item details")
        has(text, "Head: Hunter Helm (100)")
        has(text, "Stats: STAT_A=7, STAT_B=3")
        has(text, "Trinket 1: Whistle (200)")
        has(text, "Item spell: Call Pet (883)")
        has(text, "Effect: Calls your pet.")
        has(text, "Empty slots: Main hand")
        lacks(text, "item:200:5")
    end)
end

Tests["collector.spelldetails.equipment_full_keeps_item_string_and_unloaded_effect"] = function()
    WithGlobals(fixture(), function()
        local text = run(true)
        has(text, "Item string: item:200:5:0:0")
        has(text, "Item string: item:100:0:0:0")
        has(text, "Stats: STAT_A=7, STAT_B=3")
        has(text, "Effect: <not_collected: API returned nothing (documented: spell not found)")
    end)
end

Tests["collector.spelldetails.restricted_or_failed_item_apis_are_tagged"] = function()
    local mocks = fixture()
    mocks.C_Item = {
        GetItemStats = function() return FCE_SECRET end,
        GetItemSpell = function() error("spell boom", 0) end,
    }
    WithGlobals(mocks, function()
        local text = run(false)
        has(text, "Stats: <restricted")
        has(text, "Item spell: <error: spell boom [C_Item.GetItemSpell]>")
    end)
end

Tests["collector.spelldetails.unreadable_slot_makes_the_spell_list_incomplete"] = function()
    local mocks = fixture()
    local original = mocks.C_SpellBook.GetSpellBookItemInfo
    mocks.C_SpellBook.GetSpellBookItemInfo = function(slot, bank)
        if slot == 2 then return { name = FCE_SECRET, spellID = 7 } end
        return original(slot, bank)
    end
    WithGlobals(mocks, function()
        local text = run(false)
        has(text, "unreadable slots: 1")
        has(text, "incomplete, unreadable slots or skill lines: 1")
        lacks(text, "(complete)")
    end)
end

Tests["collector.spelldetails.unusable_skill_line_count_is_an_error_not_zero_spells"] = function()
    for _, bad in ipairs({ -1, 1.5, "x" }) do
        local mocks = fixture()
        mocks.C_SpellBook.GetNumSpellBookSkillLines = function() return bad end
        WithGlobals(mocks, function()
            local text, section = run(false)
            assert(section.spells == nil and section.spellTotal == nil)
            has(text, "Spellbook: <error: unexpected skill line count")
            lacks(text, "Unique spells: 0")
            lacks(text, " (complete)")
        end)
    end
end

-- fixture() plus a spellbook that serves any slot (the stock fixture asserts slot < 8).
local function bigBook(items, size)
    local mocks = fixture()
    mocks.C_SpellBook = {
        GetNumSpellBookSkillLines = function() return 1 end,
        GetSpellBookSkillLineInfo = function()
            return { name = "All", iconID = 1, itemIndexOffset = 0, numSpellBookItems = size, shouldHide = false }
        end,
        GetSpellBookItemInfo = function(slot) return items[slot] end,
    }
    mocks.C_Spell.GetSpellDescription = function() return "text" end
    return mocks
end

Tests["collector.spelldetails.compact_picks_active_spells_before_passives"] = function()
    local items = {}
    for i = 1, 8 do items[i] = spell("Passive " .. i, 100 + i, { isPassive = true }) end
    items[9] = spell("Active A", 200)
    items[10] = spell("Active B", 201)
    WithGlobals(bigBook(items, 10), function()
        local text, section = run(false)
        assert(section.activeTotal == 2 and section.passiveTotal == 8)
        local first = string.find(text, "Active A", 1, true)
        local firstPassive = string.find(text, "Passive 1", 1, true)
        assert(first and firstPassive and first < firstPassive, text)
        has(text, "Active spells: 2 / passive spells: 8. Shown: 2 active, 8 passive")
    end)
end

Tests["collector.spelldetails.compact_truncation_prefers_active"] = function()
    local items = {}
    for i = 1, 12 do items[i] = spell("Passive " .. i, 100 + i, { isPassive = true }) end
    items[13] = spell("Last Active", 300)
    WithGlobals(bigBook(items, 13), function()
        local text = run(false)
        has(text, "Last Active")
        has(text, "Shown: 10 / 13")
        has(text, "9 passive")
    end)
end

Tests["collector.spelldetails.empty_equipment_slot_is_empty_not_unread"] = function()
    WithGlobals(fixture(), function()
        local _, section = run(false)
        local counts = AddonUnderTest:Tally(section)
        local problems = select(2, AddonUnderTest:Tally(section))
        for _, p in ipairs(problems) do
            assert(p.status == "empty" or (p.api ~= "GetInventoryItemLink" and p.api ~= "GetInventoryItemID"),
                "empty slot reads must not be unread values: " .. tostring(p.api) .. " " .. tostring(p.status))
        end
        assert(counts.empty > 0)
    end)
end

Tests["collector.spelldetails.spell_text_update_is_counted"] = function()
    local before = AddonUnderTest.spellTextUpdates
    AddonUnderTest.Dispatch(nil, "SPELL_TEXT_UPDATE", 123)
    assert(AddonUnderTest.spellTextUpdates == before + 1)
end

Tests["collector.spelldetails.both_sections_reuse_successful_item_reads"] = function()
    local mocks = fixture()
    local calls = {}
    mocks.C_Item.GetItemStats = function(link)
        calls[link] = (calls[link] or 0) + 1
        return { ITEM_MOD_AGILITY_SHORT = 7 }
    end
    mocks.C_Item.GetItemSpell = function() return "Item Benefit", 883 end
    mocks.C_Spell.GetSpellDescription = function() return "Benefit text." end
    WithGlobals(mocks, function()
        local addon = AddonUnderTest
        local equipment = addon.collectors.equipment(addon)
        local report = { sections = { equipment = equipment } }
        local text = run(true, report)
        lacks(text, "### Equipped item details")
        lacks(text, "Hunter Helm")
        local out = addon:NewWriter()
        addon.formatters.equipment(addon, equipment, out, report)
        has(out:Output(), "Stats: +7 AGI")
        has(out:Output(), "Effect: Benefit text.")
        for _, count in pairs(calls) do assert(count == 1, "successful item details were read twice") end
    end)
end

Tests["collector.spelldetails.failed_or_disabled_equipment_section_keeps_item_details"] = function()
    WithGlobals(fixture(), function()
        for _, equipment in ipairs({
            { status = "error", reason = "collector failed" },
            { status = "not_collected", disabled = true },
            { status = "unsupported" },
        }) do
            local text = run(false, { sections = { equipment = equipment } })
            has(text, "Head: Hunter Helm (100)")
            has(text, "Stats: STAT_A=7, STAT_B=3")
            has(text, "Item spell: Call Pet (883)")
        end
    end)
end

Tests["collector.spelldetails.partial_equipment_failure_keeps_only_different_detail"] = function()
    local mocks = fixture()
    local pass = 1
    mocks.C_Item.GetItemStats = function(link)
        if not string.find(link, "item:100", 1, true) then return {} end
        if pass == 1 then error("stats missing", 0) end
        return { ITEM_MOD_AGILITY_SHORT = 7 }
    end
    mocks.C_Item.GetItemSpell = function(id)
        if id == 100 then return "Recovered Helm's Effect", 883 end
        return "Call Pet", 883
    end
    mocks.C_Spell.GetSpellDescription = function() return "Benefit text." end
    WithGlobals(mocks, function()
        local addon = AddonUnderTest
        local equipment = addon.collectors.equipment(addon)
        assert(equipment.slots[1].stats.status == "error")
        local report = { sections = { equipment = equipment } }
        pass = 2
        local text = run(true, report)
        has(text, "Head: Hunter Helm (100)")
        has(text, "Stats: +7 AGI")
        lacks(text, "Recovered Helm's Effect")
        lacks(text, "Trinket 1: Whistle")
        assert(equipment.slots[1].stats.status == "error", "fallback mutated the original snapshot")
    end)
end

Tests["collector.spelldetails.changed_item_keeps_distinct_modifiers_and_effects"] = function()
    local mocks = fixture()
    local recovered = false
    local initial = mocks.GetInventoryItemLink
    mocks.GetInventoryItemLink = function(unit, slot)
        if slot ~= 1 then return initial(unit, slot) end
        if not recovered then return FCE_DENIED end
        return "|Hitem:101:4:0:0|h[New Helm]|h"
    end
    mocks.GetInventoryItemID = function(_, slot)
        if slot == 1 then return recovered and 101 or 100 end
        if slot == 13 then return 200 end
    end
    mocks.C_Item.GetItemSpell = function(id) return "Effect " .. id, id end
    WithGlobals(mocks, function()
        local addon = AddonUnderTest
        local equipment = addon.collectors.equipment(addon)
        local report = { sections = { equipment = equipment } }
        assert(equipment.slots[1].itemID == 100)
        recovered = true
        local text = run(true, report)
        has(text, "Head: New Helm (101)")
        has(text, "Modifiers: enchant ID 4")
        has(text, "Item string: item:101:4:0:0")
        has(text, "Item spell: Effect 101 (101)")
        lacks(text, "Item spell: Effect 100 (100)")
    end)
end

Tests["collector.spelldetails.reuses_only_equal_printed_effect_descriptions"] = function()
    local mocks = fixture()
    mocks.C_Item.GetItemSpell = function() return "Mount effect", 1 end
    WithGlobals(mocks, function()
        local text = run(true)
        has(text, "Effect: see Spellbook for spell 1")
        assert(select(2, string.gsub(text, "Summons a mount%.", "")) == 1)
    end)
end

Tests["collector.spelldetails.cast_range_and_level_zero_require_evidence"] = function()
    local mocks = bigBook({
        spell("Quick", 1), spell("Channel", 2), spell("Passive", 3, { isPassive = true }), spell("Unknown", 4),
        spell("Negative", 5), spell("Timed", 6),
    }, 6)
    mocks.C_Spell.GetSpellInfo = function(id)
        return { spellID = id, castTime = id == 5 and -1 or id == 6 and 1500 or 0, minRange = 0,
            maxRange = id == 6 and 40 or 0 }
    end
    mocks.C_Spell.SpellHasRange = function(id)
        if id == 1 then return false end
        if id == 2 then return true end
        if id == 4 then return FCE_SECRET end
    end
    mocks.C_Spell.GetSpellLevelLearned = function(id) return id == 1 and 0 or 10 end
    mocks.SPELL_CAST_TIME_INSTANT = "Sofort"
    mocks.SPELL_CAST_CHANNELED = "Kanalisiert"
    mocks.C_TooltipInfo = { GetSpellByID = function(id)
        assert(id == 1 or id == 2 or id == 4 or id == 5, "only castTime <= 0 active spells need tooltip evidence")
        if id == 4 or id == 5 then return end
        local color = { r = 1, g = 1, b = 1, GetRGB = function() return 1, 1, 1 end }
        return { lines = { { type = 13, leftText = "Name", leftColor = color },
            { type = 0, leftText = "25 Mana", rightText = id == 1 and "Sofort" or "Kanalisiert",
                leftColor = color, rightColor = color } } }
    end }
    WithGlobals(mocks, function()
        local text, section = run(true)
        has(text, "cast=instant, range=<empty: no range reported>")
        has(text, "cast=channeled, range=<not_collected: distance unknown, SpellHasRange=true and bounds 0–0>")
        has(text, "cast=passive")
        has(text, "cast=<not_collected: cast type unknown, API returned 0>, range=<restricted:")
        has(text, "cast=<not_collected: unknown cast time, raw -1>")
        has(text, "cast=1.5 s, range=0–40")
        has(text, "learned level=<not_collected: learned level unknown, raw 0>")
        has(text, "learned level=10")
        assert(AddonUnderTest:Val(section.spells[5].info).castTime == -1)
    end)
end

Tests["collector.spelldetails.forever_negative_casttime_next_swing_melee_and_passive_cost"] = function()
    local mocks = bigBook({
        spell("Arcane Shot", 3044),
        spell("Raptor Strike", 2973),
        spell("Passive Skinning", 8613, { isPassive = true }),
    }, 3)
    mocks.C_Spell.GetSpellInfo = function(id)
        if id == 3044 then return { spellID = id, castTime = -869565, minRange = 8, maxRange = 35 } end
        return { spellID = id, castTime = 0, minRange = 0, maxRange = 0 }
    end
    mocks.C_Spell.SpellHasRange = function(id) return id == 2973 end
    mocks.C_Spell.GetSpellPowerCost = function(id)
        if id == 2973 then return { { cost = 10, name = "MANA", type = 0 } } end
    end
    mocks.SPELL_CAST_TIME_INSTANT = "즉시 시전"
    mocks.SPELL_ON_NEXT_SWING = "다음 근거리 공격"
    mocks.C_TooltipInfo = { GetSpellByID = function(id)
        if id == 3044 then
            return { lines = { { type = 13, leftText = "신비한 사격" }, { type = 0, leftText = "즉시 시전" } } }
        elseif id == 2973 then
            return { lines = { { type = 13, leftText = "랩터의 일격" }, { type = 0, leftText = "다음 근거리 공격" } } }
        end
    end }
    WithGlobals(mocks, function()
        local text, section = run(true)
        has(text, "Arcane Shot (id=3044, All) cast=instant (raw castTime -869565), range=8–35")
        has(text, "Raptor Strike (id=2973, All) cast=next melee, range=<not_collected: distance unknown, SpellHasRange=true and bounds 0–0>, cost=10 MANA")
        has(text, "Passive Skinning (id=8613, passive, All) cast=passive, range=<empty: no range reported>, cost=none (passive)")
        assert(section.spells[3].cost.status == "empty")
    end)
end

Tests["collector.spelldetails.cost_formats_all_resources_and_preserves_extra_fields"] = function()
    local mocks = fixture()
    mocks.C_Spell.GetSpellPowerCost = function(id)
        if id == 1 then
            return { { cost = 25, name = "MANA", type = 0, minCost = 25, costPercent = 0, costPerSec = 0,
                requiredAuraID = 0, hasRequiredAura = false } }
        end
        if id == 2 then return {} end
        return { { cost = 30, type = 2, minCost = 10, costPercent = 5, costPerSec = 3, requiredAuraID = 9,
            hasRequiredAura = false, addedField = "value" }, { cost = 8, name = "ALTERNATE", type = 10 } }
    end
    WithGlobals(mocks, function()
        local text = run(false)
        has(text, "cost=25 MANA, learned level=2")
        has(text, "cost=<empty: no cost entries returned>")
        has(text, "cost=30 FOCUS, min 10, 5% base, 3% base/s, aura 9 (absent), {addedField=value} / 8 ALTERNATE")
    end)
end
