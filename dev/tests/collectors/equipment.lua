-- Mocked contract tests for the equipment collector. Not a WoW runtime.
local Addon = AddonUnderTest

local NAMES = {
    "HeadSlot", "NeckSlot", "ShoulderSlot", "BackSlot", "ChestSlot", "ShirtSlot", "TabardSlot", "WristSlot",
    "HandsSlot", "WaistSlot", "LegsSlot", "FeetSlot", "Finger0Slot", "Finger1Slot", "Trinket0Slot",
    "Trinket1Slot", "MainHandSlot", "SecondaryHandSlot", "RangedSlot", "AmmoSlot",
}
-- Arbitrary mock IDs (the addon must take whatever the API returns): slot i has ID i, ranged = 18 as in the real client.
local function mockIds()
    local ids = {}
    for i, name in ipairs(NAMES) do ids[name] = i end
    ids.RangedSlot, ids.AmmoSlot, ids.SecondaryHandSlot = 18, 0, 17
    ids.MainHandSlot = 21
    return ids
end

local function link(id, name)
    return "|cff1eff00|Hitem:" .. id .. ":0:0:0|h[" .. name .. "]|h|r"
end

-- items[slotID] = { id=, name=, tex=, quality=, count=, dur={cur,max}|nil, broken=, ilvl= }
local function world(items, extra)
    local ids = mockIds()
    local env = {
        ["C_PaperDollInfo"] = {
            IsRangedSlotShown = function() return true end,
            AmmoNeeded = function() return true end,
            GetInventorySlotInfo = function(slotName)
                if ids[slotName] == nil then return end
                return ids[slotName], 134400, slotName == "RangedSlot"
            end,
        },
        ["C_Item"] = {
            GetDetailedItemLevelInfo = function(l)
                local id = tonumber(string.match(l, "item:(%d+)"))
                for _, item in pairs(items) do
                    if item.id == id and item.ilvl then return item.ilvl, false, item.ilvl end
                end
            end,
            GetItemInfoInstant = function(id) return id, "Armor", "Leather", "INVTYPE_CHEST", 1, 4, 2 end,
        },
        UnitUsesAmmo = function() return true end,
        UnitHasRelicSlot = function() return false end,
        GetInventoryItemTexture = function(_, slot) return items[slot] and items[slot].tex or nil end,
        GetInventoryItemID = function(_, slot) return items[slot] and items[slot].id or nil end,
        GetInventoryItemLink = function(_, slot)
            local item = items[slot]
            return item and link(item.id, item.name) or nil
        end,
        GetInventoryItemQuality = function(_, slot) return items[slot] and items[slot].quality or nil end,
        GetInventoryItemCount = function(_, slot) return items[slot] and (items[slot].count or 1) or nil end,
        GetInventoryItemBroken = function(_, slot) return items[slot] and items[slot].broken and 1 or nil end,
        GetInventoryItemDurability = function(slot)
            local dur = items[slot] and items[slot].dur
            if dur then return dur[1], dur[2] end
        end,
    }
    for key, value in pairs(extra or {}) do env[key] = value end
    return env
end

local function run(report)
    local section = Addon.collectors.equipment(Addon)
    local out = Addon:NewWriter()
    Addon.formatters.equipment(Addon, section, out, report)
    return section, out:Output()
end

local function sample()
    return {
        [1] = { id = 100, name = "Helm of Test", tex = 1, quality = 4, dur = { 90, 100 }, ilvl = 70 },
        [5] = { id = 101, name = "Chest of Test", tex = 2, quality = 3, dur = { 45, 100 }, ilvl = 66 },
        [11] = { id = 102, name = "Cracked Legs", tex = 3, quality = 2, dur = { 0, 60 }, broken = true, ilvl = 20 },
        [13] = { id = 103, name = "Ring of Test", tex = 4, quality = 3, ilvl = 60 }, -- no durability value
        [18] = { id = 2506, name = "뿔나무 곡궁", tex = 5, quality = 1, dur = { 30, 40 }, ilvl = 5 },
        [0] = { id = 2512, name = "Rough Arrow", tex = 6, quality = 1, count = 842 },
    }
end

Tests["collector.equipment.normal_data"] = function()
    WithGlobals(world(sample()), function()
        local section, text = run()
        assert(section.summary.equipped == 5, "equipped " .. tostring(section.summary.equipped))
        assert(section.summary.empty == 14 and section.summary.unresolved == 0)
        assert(string.find(text, "Head: Helm of Test (100)", 1, true), text)
        assert(string.find(text, "quality=4 (Epic)", 1, true))
        assert(string.find(text, "ilvl=70", 1, true))
        assert(string.find(text, "durability=90/100 (90%)", 1, true))
        assert(string.find(text, "type=Armor/Leather INVTYPE_CHEST", 1, true))
        -- the bow that the old output missed
        assert(string.find(text, "Ranged/Relic: 뿔나무 곡궁 (2506)", 1, true), text)
        -- summary: Lowest durability comes from the broken legs (0%), broken count from the API flag
        assert(string.find(text, "Lowest durability 0% (Legs)", 1, true), text)
        assert(string.find(text, "broken items 1", 1, true))
        assert(string.find(text, "BROKEN", 1, true))
        assert(string.find(text, "Equipped 5/19 slots", 1, true))
        -- A ring with no durability skips the durability field.
        assert(not string.match(text, "Ring 1:[^\n]*durability="), text)
        -- ammo slot (exists in the Camelot UI): ID 0 is a valid ID, count is printed
        assert(string.find(text, "Ammo: Rough Arrow (2512)", 1, true), text)
        assert(string.find(text, "count=842", 1, true))
        assert(string.find(text, "ranged slot shown: true", 1, true))
    end)
end

Tests["collector.equipment.empty_slot_only_for_valid_slot_with_no_item"] = function()
    WithGlobals(world(sample()), function()
        local _, text = run()
        assert(string.find(text, "Empty slots: Neck, Shoulder, Back, Shirt, Tabard", 1, true), text)
    end)
    -- Unresolved slot ID: never <empty slot>, never a guessed number.
    local env = world(sample())
    env["C_PaperDollInfo"].GetInventorySlotInfo = function(slotName)
        if slotName == "NeckSlot" then return end
        return mockIds()[slotName], 1, false
    end
    WithGlobals(env, function()
        local section, text = run()
        assert(string.find(text, "Neck: <not_collected", 1, true), text)
        assert(not string.find(text, "Neck: <empty slot>", 1, true))
        assert(section.summary.unresolved == 1)
        assert(section.slots[2].slotID == nil)
    end)
end

Tests["collector.equipment.truly_empty_character"] = function()
    WithGlobals(world({}), function()
        local section, text = run()
        assert(section.summary.equipped == 0 and section.summary.empty == 19)
        assert(string.find(text, "Empty slots: Head, Neck", 1, true))
        assert(not string.find(text, "Lowest durability", 1, true), text)
        assert(string.find(text, "Ranged/Relic, Ammo", 1, true))
    end)
end

Tests["collector.equipment.ranged_not_shown_and_ammo_hidden"] = function()
    local env = world({})
    env["C_PaperDollInfo"].IsRangedSlotShown = function() return false end
    env["C_PaperDollInfo"].AmmoNeeded = function() return false end
    WithGlobals(env, function()
        local _, text = run()
        assert(string.find(text, "ranged slot shown: false", 1, true), text)
        assert(string.find(text, "ammo needed: false", 1, true))
    end)
end

Tests["collector.equipment.missing_apis_are_unsupported_not_empty"] = function()
    WithGlobals({
        ["C_PaperDollInfo"] = false, GetInventoryItemTexture = false, GetInventoryItemID = false,
        GetInventoryItemLink = false, UnitUsesAmmo = false, UnitHasRelicSlot = false,
    }, function()
        local section, text = run()
        assert(section.rangedSlotShown.status == "unsupported")
        assert(section.summary.unresolved == 19 and section.summary.empty == 0)
        assert(not string.find(text, "Empty slots:", 1, true), text)
        assert(string.find(text, "ranged slot shown: <unsupported", 1, true))
        assert(string.find(text, "Head: <unsupported", 1, true))
    end)
    -- Slot IDs fine, but every item read is unsupported: unresolved, not empty.
    local env = world(sample())
    env.GetInventoryItemTexture, env.GetInventoryItemID, env.GetInventoryItemLink = nil, nil, nil
    WithGlobals(env, function()
        local section, text = run()
        assert(section.summary.unresolved == 19 and section.summary.equipped == 0)
        assert(not string.find(text, "Empty slots:", 1, true), text)
    end)
end

Tests["collector.equipment.restricted_value_is_tagged"] = function()
    local env = world(sample())
    env.GetInventoryItemDurability = function(slot)
        if slot == 1 then return FCE_SECRET, 100 end
        if slot == 5 then return 45, 100 end
    end
    env.GetInventoryItemLink = function(_, slot)
        if slot == 11 then return FCE_DENIED end
        local item = sample()[slot]
        return item and link(item.id, item.name) or nil
    end
    WithGlobals(env, function()
        local section, text = run()
        assert(section.slots[1].durability.status == "restricted")
        assert(string.find(text, "durability=<restricted", 1, true), text)
        -- the other slots are not lost
        assert(string.find(text, "Chest of Test (101)", 1, true))
        -- unreadable link for the legs: item still present (texture/ID), name tagged, ID kept
        assert(string.find(text, "Legs: <unsupported: function unavailable at runtime [C_Item.GetItemNameByID]> (102)", 1, true),
            text)
        assert(string.find(text, "link=<restricted", 1, true), text)
        assert(string.find(text, "Lowest durability 45% (Chest)", 1, true), text)
    end)
end

Tests["collector.equipment.partial_failure_keeps_other_fields"] = function()
    local env = world(sample())
    env["C_Item"] = {} -- item level and item type unsupported
    env.GetInventoryItemQuality = function() error("boom") end
    WithGlobals(env, function()
        local section, text = run()
        assert(section.summary.equipped == 5)
        assert(string.find(text, "Helm of Test (100)", 1, true))
        assert(string.find(text, "ilvl=<unsupported", 1, true), text)
        assert(string.find(text, "type=<unsupported", 1, true))
        assert(string.find(text, "quality=<error", 1, true))
        assert(string.find(text, "durability=90/100 (90%)", 1, true))
    end)
end

Tests["collector.equipment.slot_ids_come_from_the_api"] = function()
    local env = world({ [77] = { id = 9, name = "Odd Helm", tex = 1, quality = 1, dur = { 1, 2 } } })
    env["C_PaperDollInfo"].GetInventorySlotInfo = function(slotName)
        if slotName == "HeadSlot" then return 77, 1, false end
        return nil
    end
    WithGlobals(env, function()
        local _, text = run()
        assert(string.find(text, "Head: Odd Helm (9)", 1, true), text)
        assert(string.find(text, "durability=1/2 (50%)", 1, true))
    end)
end

Tests["collector.equipment.unknown_item_reads_are_not_grouped_with_empty_slots"] = function()
    local env = world({})
    env.GetInventoryItemID = function(_, slot)
        if slot == 1 then return FCE_DENIED end
        if slot == 2 then error("item unavailable", 0) end
    end
    WithGlobals(env, function()
        local section, text = run()
        assert(section.summary.unresolved == 2 and section.summary.empty == 17)
        assert(string.find(text, "Head: <not_collected", 1, true))
        assert(string.find(text, "<restricted:", 1, true))
        assert(string.find(text, "<error: item unavailable", 1, true))
        assert(string.find(text, "Empty slots: Shoulder, Back", 1, true))
    end)
end

Tests["collector.equipment.stats_effects_and_item_string_survive_summary_and_full"] = function()
    local env = world({ [1] = sample()[1] })
    env.GetInventoryItemLink = function(_, slot)
        if slot == 1 then return "|Hitem:100:123:456:0:0:0:0:0:60:0:0:0:2:789:999|h[Helm of Test]|h" end
    end
    env.C_Item.GetItemStats = function(linkText)
        assert(string.find(linkText, "item:100:123:456", 1, true))
        return { ITEM_MOD_AGILITY_SHORT = 8, RESISTANCE0_NAME = 49, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 3.8,
            RAW_BONUS = 2 }
    end
    env.C_Item.GetItemSpell = function(id)
        assert(id == 100)
        return "Mend", 91
    end
    env.C_Spell = { GetSpellDescription = function() return "" end }
    env.C_TooltipInfo = { GetInventoryItem = function(unit, slot)
        assert(unit == "player" and slot == 1)
        local color = { r = 1, g = 1, b = 1, GetRGB = function() return 1, 1, 1 end }
        return { lines = {
            { type = 22, leftText = "Helm of Test", leftColor = color },
            { type = 15, leftText = "|cff00ff00Enchant: +5 Agility|r", leftColor = color },
            { type = 3, leftText = "Sapphire", leftColor = color },
            { type = 30, leftText = "Socket Bonus: +4 Stamina", leftColor = color },
            { type = 45, leftText = "Equip: Adds a benefit.", leftColor = color },
            { type = 46, leftText = "Chance on hit: Does something.", leftColor = color },
            { type = 0, leftText = "Set: Adds a set benefit.", leftColor = color, args = { { colorVal = color } } },
        } }
    end }
    WithGlobals(env, function()
        local section, text = run()
        for _, expected in ipairs({ "+8 AGI", "+49 Armor", "3.80 DPS", "RAW_BONUS=2", "Item spell: Mend (91)",
            "Modifiers: enchant ID 123, gem 1 ID 456, bonus IDs 789, 999",
            "Enchant: +5 Agility", "Sapphire", "Socket Bonus: +4 Stamina", "Equip: Adds a benefit.",
            "Chance on hit: Does something.", "Effect: <not_collected: description not loaded" }) do
            assert(string.find(text, expected, 1, true), expected .. " missing in " .. text)
        end
        assert(not string.find(text, "Item string:", 1, true))
        assert(section.slots[1].itemString == "item:100:123:456:0:0:0:0:0:60:0:0:0:2:789:999")
        local report = { options = { sections = { equipment = { detail = "full" } } } }
        local _, full = run(report)
        assert(string.find(full, section.slots[1].itemString, 1, true))
        assert(string.find(full, "Set: Adds a set benefit.", 1, true))
    end)
end

Tests["collector.equipment.forever_tooltip_binding_reqlevel_ammo_and_slot_breakdown"] = function()
    local items = {
        [5] = { id = 101, name = "Chest of Test", tex = 2, quality = 3, dur = { 45, 100 }, ilvl = 20 },
        [6] = { id = 102, name = "Starter Shirt", tex = 3, quality = 1, ilvl = 1 },
        [21] = { id = 200, name = "Big Polearm", tex = 4, quality = 2, dur = { 50, 50 }, ilvl = 20 },
        [0] = { id = 2515, name = "Sharp Arrow", tex = 6, quality = 1, count = 1363 },
    }
    local env = world(items)
    env.GetInventoryItemLink = function(_, slot)
        if slot == 0 then return nil end -- Forever AmmoSlot has no item link
        local item = items[slot]
        return item and link(item.id, item.name) or nil
    end
    env.C_Item.GetItemNameByID = function(id) if id == 2515 then return "Sharp Arrow" end end
    env.C_Item.GetItemInfoInstant = function(id)
        if id == 200 then return id, "Weapon", "Polearms", "INVTYPE_2HWEAPON", 1, 2, 6 end
        return id, "Armor", "Leather", "INVTYPE_CHEST", 1, 4, 2
    end
    env.C_Item.GetItemSpell = function() return nil end
    env.C_Item.GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 4 } end
    env.C_TooltipInfo = { GetInventoryItem = function(_, slot)
        if slot == 5 then
            return { lines = {
                { type = 22, leftText = "Chest of Test" },
                { type = 20, leftText = "Soulbound" },
                { type = 43, leftText = "Requires Level 14" },
            } }
        end
        return { lines = { { type = 22, leftText = "Item" } } }
    end }
    WithGlobals(env, function()
        local section, text = run()
        assert(string.find(text, "Slot breakdown: combat 2/16, cosmetic (Shirt/Tabard) 1/2 "
            .. "(off-hand unavailable with 2H weapon)", 1, true), text)
        assert(string.find(text, "Soulbound", 1, true), text)
        assert(string.find(text, "Requires Level 14", 1, true), text)
        assert(string.find(text, "Ammo: Sharp Arrow (2515)  quality=1 (Common)  count=1363 (shared with bag ammo stock)",
            1, true), text)
        assert(not string.find(text, "Item spell: <not_collected", 1, true), text)
        assert(not string.find(text, "Stats: <not_collected: item link unavailable>", 1, true), text)
        assert(section.slots[5].spell.status == "empty")
        assert(section.ammo.stats.status == "empty" and section.ammo.stats.info == true)
    end)
end
