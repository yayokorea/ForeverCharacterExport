-- Standalone synthetic inputs for measure_reports.py. Load after the shared Lua test prelude.
local addonName = "ForeverCharacterExport"
local capturedAt = 1796227200
local now = capturedAt
local enabled = {
    character = true, equipment = true, bags = true, bank = true,
    quests = true, spells = true, skills = true, spelldetails = true,
}

local function returns(...)
    local values, count = {...}, select("#", ...)
    return function() return unpack(values, 1, count) end
end

GetServerTime = function() return now end
date = function(format, epoch) return os.date("!" .. format, epoch) end

-- Player identity, worn gear, paper-doll stats, map, and guild.
GetLocale = returns("koKR")
UnitName = returns("솔바람")
GetRealmName = returns("Silver Pine")
GetNormalizedRealmName = returns("SilverPine")
UnitRace = returns("나이트 엘프", "NightElf", 4)
UnitClass = returns("사냥꾼", "HUNTER", 3)
UnitSex = returns(3)
UnitFactionGroup = returns("Alliance", "얼라이언스")
UnitLevel = returns(36)
UnitXP = returns(24580)
UnitXPMax = returns(67100)
GetXPExhaustion = returns(8400)
IsResting = returns(false)
GetMoney = returns(276432)
GetZoneText = returns("가시덤불 골짜기")
GetRealZoneText = GetZoneText
GetSubZoneText = returns("반란군 야영지")
GetBindLocation = returns("Booty Bay")
C_Map = {
    GetBestMapForUnit = returns(1434),
    GetMapInfo = returns({ mapID = 1434, name = "가시덤불 골짜기", mapType = 3, parentMapID = 1415 }),
    GetPlayerMapPosition = returns({ x = 0.38, y = 0.19 }),
}
UnitHealth, UnitHealthMax = returns(FCE_SECRET), returns(1590)
UnitPowerType = returns(0, "MANA", 0, 0, 1)
UnitPower, UnitPowerMax = returns(1120), returns(1450)
IsInGuild = returns(true)
GetGuildInfo = returns("새벽 순찰대", "Scout", 3)
InCombatLockdown, UnitAffectingCombat = returns(false), returns(false)
local attributes = { 44, 98, 62, 45, 48 }
UnitStat = function(_, index)
    local value = attributes[index]
    return value, value, 0, 0
end
UnitArmor = returns(1075, 1075, 1075, 0, 0)
UnitDefenseSkill = returns(174, 0)
UnitAttackPower, UnitRangedAttackPower = returns(84, 0, 0), returns(202, 20, 0)
UnitDamage = returns(35, 56, 0, 0, 0, 0, 1)
UnitRangedDamage = returns(2.8, 68, 102, 0, 0, 1)
UnitAttackSpeed = returns(2.9)
GetCritChance, GetRangedCritChance, GetSpellCritChance = returns(7.3), returns(9.7), returns(4)
GetDodgeChance, GetParryChance, GetBlockChance = returns(7.2), returns(4.8), returns(0)
GetMeleeHaste, GetRangedHaste, UnitSpellHaste = returns(0), returns(0), returns(0)
GetExpertise = returns(0, 0, 0)
GetArmorPenetration, GetSpellBonusHealing, GetSpellPenetration = returns(0), returns(0), returns(0)
GetManaRegen = returns(11, 4)
GetHitModifier, GetRangedHitModifier, GetSpellHitModifier = returns(0), returns(0), returns(0)
GetSpellBonusDamage = returns(0)

local items = {
    [2515] = { "뾰족한 화살", 1, 6, 2, "Projectile", "Arrow" },
    [3030] = { "Razor Arrow", 1, 6, 2, "Projectile", "Arrow" },
    [2589] = { "리넨 옷감", 1, 7, 5, "Trade Goods", "Cloth" },
    [4306] = { "Silk Cloth", 1, 7, 5, "Trade Goods", "Cloth" },
    [4234] = { "질긴 가죽", 1, 7, 6, "Trade Goods", "Leather" },
    [5637] = { "Large Fang", 1, 7, 11, "Trade Goods", "Other" },
    [929] = { "치유 물약", 1, 0, 1, "Consumable", "Potion" },
    [1708] = { "Sweet Nectar", 1, 0, 5, "Consumable", "Food & Drink" },
    [4599] = { "훈제 햄 스테이크", 1, 0, 5, "Consumable", "Food & Drink" },
    [6948] = { "Hearthstone", 1, 15, 0, "Miscellaneous", "Junk" },
    [4048] = { "Emblazoned Hat", 2, 4, 2, "Armor", "Leather", "INVTYPE_HEAD" },
    [4251] = { "언덕지기의 어깨보호구", 2, 4, 2, "Armor", "Leather", "INVTYPE_SHOULDER" },
    [4058] = { "Glyphed Breastplate", 2, 4, 2, "Armor", "Leather", "INVTYPE_CHEST" },
    [4062] = { "문장 장화", 2, 4, 2, "Armor", "Leather", "INVTYPE_FEET" },
    [3822] = { "Runic Darkblade", 2, 2, 8, "Weapon", "Two-Handed Swords", "INVTYPE_2HWEAPON" },
    [3026] = { "강화 활", 1, 2, 2, "Weapon", "Bows", "INVTYPE_RANGED" },
}

local function itemLink(id)
    local color = items[id][2] == 2 and "ff1eff00" or "ffffffff"
    return "|c" .. color .. "|Hitem:" .. id .. "::::::::36:::::|h[" .. items[id][1] .. "]|h|r"
end

local inventory = {
    [0] = { 3030, 200 }, [1] = { 4048, 1 }, [3] = { 4251, 1 }, [5] = { 4058, 1 },
    [8] = { 4062, 1 }, [16] = { 3822, 1 }, [18] = { 3026, 1 },
}
local slots = {
    AmmoSlot = 0, HeadSlot = 1, NeckSlot = 2, ShoulderSlot = 3, ShirtSlot = 4, ChestSlot = 5, WaistSlot = 6,
    LegsSlot = 7, FeetSlot = 8, WristSlot = 9, HandsSlot = 10, Finger0Slot = 11, Finger1Slot = 12,
    Trinket0Slot = 13, Trinket1Slot = 14, BackSlot = 15, MainHandSlot = 16, SecondaryHandSlot = 17,
    RangedSlot = 18, TabardSlot = 19,
}
C_PaperDollInfo = {
    GetInventorySlotInfo = function(name) return slots[name], 132000, false end,
    IsRangedSlotShown = returns(true),
    AmmoNeeded = returns(true),
}
UnitUsesAmmo, UnitHasRelicSlot = returns(true), returns(false)
GetInventoryItemID = function(_, slot) return inventory[slot] and inventory[slot][1] end
GetInventoryItemLink = function(_, slot) return inventory[slot] and itemLink(inventory[slot][1]) end
GetInventoryItemCount = function(_, slot) return inventory[slot] and inventory[slot][2] or 0 end
GetInventoryItemTexture = function(_, slot) return inventory[slot] and (130000 + slot) end
GetInventoryItemQuality = function(_, slot) return inventory[slot] and items[inventory[slot][1]][2] end
GetInventoryItemDurability = function(slot) if inventory[slot] and slot ~= 0 then return 29, 40 end end
GetInventoryItemBroken = returns(false)
C_Item = {
    GetItemNameByID = function(id) return items[id] and items[id][1] end,
    GetItemInfoInstant = function(id)
        local item = items[id]
        if item then return id, item[5], item[6], item[7] or "", 132000 + id, item[3], item[4] end
    end,
    GetDetailedItemLevelInfo = function(link)
        if link:find("item:3030:", 1, true) then return 25, false, 25 end
        return 36, false, 36
    end,
    GetItemStats = function(link)
        if link:find("item:3030:", 1, true) then return {} end
        return { ITEM_MOD_AGILITY_SHORT = 7, ITEM_MOD_STAMINA_SHORT = 4 }
    end,
    GetItemSpell = returns(nil),
}

-- Repeat stacks across slots and containers, with genuinely empty slots between them.
local bags = {
    [0] = { "Backpack", 16, { {6948, 1}, {929, 5}, {3030, 200}, {3030, 200}, {1708, 9}, {4599, 4} } },
    [1] = { "사냥용 화살통", 12, { {3030, 200}, {3030, 200}, {3030, 200}, {3030, 137}, {2515, 200} } },
    [2] = { "Brown Leather Satchel", 10, { {4234, 20}, {4234, 20}, {4234, 11}, {5637, 4} } },
    [3] = { "녹색 가죽 가방", 10, { {4306, 20}, {4306, 20}, {4306, 8}, {2589, 20}, {929, 3} } },
    [4] = { "Small Silk Pack", 10, { {4599, 9}, {1708, 5}, {2589, 17} } },
    [5] = { "", 0, {} },
    [6] = { "Character Bank", 98, { {4234, 20}, {4234, 20}, {4306, 20}, {4306, 20}, {4306, 16},
        {2589, 20}, {2589, 20}, {2589, 14}, {5637, 8} } },
    [15] = { "공용 창고", 98, { {2515, 200}, {2515, 200}, {2515, 200}, {3030, 200},
        {3030, 200}, {3030, 146}, {4234, 7} } },
}
local slotsByBag = {}
for id, bag in pairs(bags) do
    local bySlot = {}
    for index, stack in ipairs(bag[3]) do
        bySlot[index + math.floor((index - 1) / 3)] = stack
    end
    slotsByBag[id] = bySlot
end

local function containerItem(id, slot)
    return slotsByBag[id][slot]
end
C_Container = {
    GetContainerNumSlots = function(id) return bags[id][2] end,
    GetContainerNumFreeSlots = function(id) return bags[id][2] - #bags[id][3], id == 1 and 1 or 0 end,
    GetBagName = function(id) return bags[id][1] end,
    HasContainerItem = function(id, slot) return containerItem(id, slot) ~= nil end,
    GetContainerItemInfo = function(id, slot)
        local item = containerItem(id, slot)
        if not item then return end
        if id == 4 and slot == 2 then return FCE_DENIED end
        if id == 4 and slot == 3 then error("synthetic bag read failure", 0) end
        return { itemID = item[1], itemName = items[item[1]][1], stackCount = item[2], quality = items[item[1]][2],
            hyperlink = itemLink(item[1]), iconFileID = 132000 + item[1], isLocked = false, isReadable = false,
            hasLoot = false, isFiltered = false, hasNoValue = false, isBound = item[1] == 6948 }
    end,
}
C_Bank = {
    CanViewBank = function(bankType) return bankType == 0 or bankType == 2 end,
    FetchPurchasedBankTabData = function(bankType)
        if bankType == 0 then return { { ID = 6, bankType = 0, name = "Crafting Supplies" } } end
        return { { ID = 15, bankType = 2, name = "보급품" } }
    end,
}
Enum.BagIndex = { Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5,
    CharacterBankTab_1 = 6, AccountBankTab_1 = 15 }
Enum.BankType = { Character = 0, Account = 2 }
Enum.ItemClass = { Projectile = 6 }

local quests = {
    { title = "가시덤불 골짜기", isHeader = true, isCollapsed = true },
    { 19001, "Tiger Mastery", "Young Stranglethorn Tigers slain: 6/10", 6, 10, "monster" },
    { 19002, "악어 가죽 수집", "악어 가죽: 5/10", 5, 10, "item" },
    { 19003, "Panther Mastery", "Panthers slain: 10/10", 10, 10, "monster" },
    { 19004, "잃어버린 보급품", "보급 상자: 2/6", 2, 6, "item" },
    { title = "Dustwallow Marsh", isHeader = true, isCollapsed = false },
    { 19005, "Marsh Patrol", "Marsh Raptors slain: 3/8", 3, 8, "monster" },
    { 19006, "진흙늪의 소문", "전령에게 보고", 0, 1, "object" },
    { 19007, "Missing Courier", "Find the courier", 1, 1, "object" },
    { 19008, "습지대의 약초", "약초: 4/8", 4, 8, "item" },
}
local questsByID, completedIDs = {}, {}
for _, quest in ipairs(quests) do
    if quest[1] then questsByID[quest[1]] = quest end
end
for i = 1, 180 do
    completedIDs[i] = 10000 + i + math.floor(i / 9) * 3
end
C_QuestLog = {
    GetNumQuestLogEntries = returns(#quests, 8),
    GetMaxNumQuestsCanAccept = returns(25),
    GetInfo = function(index)
        local quest = quests[index]
        if quest.isHeader then return quest end
        return { title = quest[2], questID = quest[1], isHeader = false, level = 35,
            isOnMap = true, hasLocalPOI = true, frequency = 0 }
    end,
    IsComplete = function(id) return questsByID[id][4] == questsByID[id][5] end,
    ReadyForTurnIn = function(id) return questsByID[id][4] == questsByID[id][5] end,
    GetQuestObjectives = function(id)
        local quest = questsByID[id]
        return { { text = quest[3], numFulfilled = quest[4], numRequired = quest[5],
            finished = quest[4] == quest[5], type = quest[6] } }
    end,
    GetAllCompletedQuestIDs = returns(completedIDs),
    GetTitleForQuestID = function(id)
        if id % 3 == 0 then return "정찰 보고서 " .. id end
        if id % 3 == 1 then return "Supply Run " .. id end
        -- A nil title is an ordinary cold client cache entry.
    end,
}

local skills = {
    { name = "Weapon Skills", isHeader = true, isCollapsed = false },
    { 45, "활", 172, 180, 6 }, { 55, "Two-Handed Swords", 156, 180, 6 },
    { 46, "Guns", 64, 180, 6 }, { 95, "방어", 174, 180, 6 },
    { name = "Professions", isHeader = true, isCollapsed = false },
    { 165, "가죽세공", 180, 225, 11 }, { 393, "Skinning", 212, 225, 11 },
    { name = "Secondary Skills", isHeader = true, isCollapsed = false },
    { 129, "응급치료", 177, 225, 9 }, { 185, "Cooking", 142, 225, 9 }, { 356, "낚시", 110, 150, 9 },
    { name = "Languages", isHeader = true, isCollapsed = false },
    { 98, "Common", 300, 300, 10 }, { 113, "다르나서스어", 300, 300, 10 },
}
local skillByID = {}
for index, row in ipairs(skills) do
    if not row.isHeader then
        local skill = { skillID = row[1], name = row[2], rank = row[3], maxRank = row[4],
            skillLineCategoryID = row[5], modifier = 0, tempPoints = 0, isHeader = false }
        skillByID[skill.skillID], skills[index] = skill, skill
    end
end
C_SkillInfo = {
    GetNumSkillLines = returns(#skills),
    GetSkillLineInfo = function(index) return skills[index] end,
    GetSkillLineInfoByID = function(id) return skillByID[id] end,
}

local spells = {
    { 75, "자동 사격", "Automatically shoots the target with a ranged weapon.", 1, 0, 35 },
    { 5116, "Concussive Shot", "Dazes the target, slowing movement speed by 50% for 4 sec.", 8, 35, 35 },
    { 13551, "독사 쐐기", "대상을 중독시켜 15초에 걸쳐 자연 피해를 입힙니다.", 26, 80, 35 },
    { 14282, "Arcane Shot", "An instant shot that causes Arcane damage to the target.", 36, 105, 35 },
    { 13163, "원숭이의 상", "회피 확률이 8%만큼 증가합니다.", 4, 20, 0 },
    { 14319, "Immolation Trap", "Places a trap that burns the first enemy to approach.", 36, 100, 0 },
}
local spellByID = {}
for _, spell in ipairs(spells) do spellByID[spell[1]] = spell end
Enum.SpellBookSpellBank = { Player = 0, Pet = 1 }
C_SpellBook = {
    GetNumSpellBookSkillLines = returns(2),
    GetSpellBookSkillLineInfo = function(index)
        return { name = index == 1 and "사격" or "Survival", itemIndexOffset = (index - 1) * 4,
            numSpellBookItems = index == 1 and 4 or 2, shouldHide = false }
    end,
    GetSpellBookItemInfo = function(slot, bank)
        local spell = bank == 0 and spells[slot]
        if spell then
            return { name = spell[2], spellID = spell[1], actionID = spell[1], itemType = 1, isOffSpec = false }
        end
    end,
}
C_Spell = {
    GetSpellName = function(id) return spellByID[id] and spellByID[id][2] end,
    GetSpellDescription = function(id) return spellByID[id] and spellByID[id][3] end,
    GetSpellLevelLearned = function(id) return spellByID[id][4] end,
    SpellHasRange = function(id) return spellByID[id][6] > 0 end,
    GetSpellInfo = function(id)
        local spell = spellByID[id]
        return { name = spell[2], spellID = id, castTime = 0, minRange = 0, maxRange = spell[6],
            iconID = 132000 + id }
    end,
    GetSpellPowerCost = function(id)
        local mana = spellByID[id][5]
        return mana == 0 and {} or { { name = "MANA", type = 0, cost = mana } }
    end,
}

local function run(addon, mode)
    local full = mode == "full"
    addon.Dispatch(nil, "ADDON_LOADED", addonName)
    for _, name in ipairs(addon.order) do
        assert(addon:SetSectionEnabled(name, enabled[name] == true))
        assert(addon:IsSectionEnabled(name) == (enabled[name] == true))
    end
    for _, name in ipairs(addon.detailSections) do
        if enabled[name] then
            assert(addon:SetDetailFull(name, full))
            assert(addon:IsDetailFull(name) == full)
        end
    end
    for name in pairs(enabled) do assert(addon.collectors[name], "Missing collector: " .. name) end

    now = capturedAt - 3600
    addon.Dispatch(nil, "BANKFRAME_OPENED")
    addon.Dispatch(nil, "BANKFRAME_CLOSED")
    assert(addon:Persisted("bank").capturedAt == now and not addon.bankOpen)
    now = capturedAt
    addon.Dispatch(nil, "TIME_PLAYED_MSG", 248400, 9600)
    assert(#addon.handlerErrors == 0, table.concat(addon.handlerErrors, "\n"))
    local report = addon:Collect()
    assert(addon:Val(report.startedAt) == capturedAt and addon:Val(report.finishedAt) == capturedAt)
    for name in pairs(enabled) do
        local section = report.sections[name]
        assert(not section.disabled and section.status ~= "error", name .. ": " .. tostring(section.reason))
    end
    local rendered = addon:Report(report)
    for _, marker in ipairs({ "솔바람", "Silver Pine" }) do
        assert(rendered:find(marker, 1, true), "Missing report marker: " .. marker)
    end
    assert(not rendered:find("formatter failed", 1, true), rendered)
    return rendered
end

return {
    run = run,
    parameters = [[
Target 1.60.1 / 70790 / Interface 16001, koKR mock client, UTC clock for reproducibility.
Level 36 Hunter with English and Korean names, 8 active and 180 completed quests with a partial title cache.
Five carried bags (23 occupied slots), empty reagent slot, two bank tabs (16 stacks) captured an hour before export.
Eleven skill rows plus four headers, seven equipped slots including ammo, six player spells.
Enabled: character, equipment, bags, bank, quests, spells, skills, spelldetails.
Explicit Summary/Full settings wherever supported. Other sections are disabled in each run.
Mocks: identity, progression, guild, map, combat and inventory globals; C_Map, C_PaperDollInfo, C_Item,
C_Container, C_Bank, C_QuestLog, C_SkillInfo, C_SpellBook and C_Spell calls assigned in this fixture.
The prelude provides build metadata, access guards and frame stubs. Unset APIs remain unavailable.
One restricted health value, a denied bag read and an API error exercise the real Probe status paths.
Bank snapshots and played time come from normal event handlers. Report timestamp: ]] .. capturedAt,
}
