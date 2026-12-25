local _, Addon = ...
-- luacheck: read globals Enum

-- CombatDetails section: pet combat stats, plus player combat details that the character section does not read.
-- Read-only. No spec/form/equipment/filter change, no window opened, no server data requested.
--
-- Evidence (paths under references/upstream/Interface/AddOns/; "Stats" = Blizzard_UIPanels_Game/Camelot/
-- PaperDollFrameStats.lua, "PDF" = .../Camelot/PaperDollFrame.lua, "Consts" = .../Camelot/PaperDollFrameConstants.lua,
-- "Doc" = Blizzard_APIDocumentationGenerated/):
--   Pet pane stat list (health, power, mana regen, move speed; armor, damage, attack power, spell power, hit, crit,
--     haste, expertise, dodge): Consts:94-117. The player pane list Consts:35-92.
--   Pet armor      UnitArmor(unit) -> base, effective, real, bonus: Doc UnitDocumentation.lua:645; Stats:487.
--   Pet damage     UnitDamage(unit) -> min, max, offMin, offMax, posBuff, negBuff, percent:
--                  Doc UnitDocumentation.lua:1047; PDF:978 (pet main-hand row) and PDF:882.
--   Pet speed      UnitAttackSpeed(unit) -> main, off?, ranged?: Doc UnitDocumentation.lua:682; PDF:882, PDF:1053.
--   Pet atk power  UnitAttackPower(unit) -> attackPower, posBuff, negBuff: Doc UnitDocumentation.lua:664; Stats:382.
--   Pet spell pwr  GetPetSpellBonusDamage(): Doc PlayerScriptDocumentation.lua:808; PDF:1097.
--   Pet hit        GetPetHitChanceModifier / GetPetSpellHitChanceModifier:
--                  Doc PlayerScriptDocumentation.lua:788 / :818; Stats:532 / :534.
--                  Owner inputs of the UI total: GetCombatRatingBonus(CR_HIT_MELEE|CR_HIT_SPELL)
--                  Doc PlayerScriptDocumentation.lua:319, GetHitModifier :533, GetSpellHitModifier :1113;
--                  Stats:530-535.
--   Pet crit       GetPetCritChance() -> meleeCrit, spellCrit: Doc PlayerScriptDocumentation.lua:767; Stats:599.
--   Pet haste      GetPetMeleeHaste(): Doc PlayerScriptDocumentation.lua:798; Stats:196.
--                  UnitSpellHaste(unit): Doc UnitDocumentation.lua:3132; Stats:189 (called with the pet unit).
--   Pet dodge      GetPetDodgeChance(): Doc PlayerScriptDocumentation.lua:778; PDF:789.
--   Pet defense / resistance: UnitDefenseSkill(unit) Doc UnitDocumentation.lua:1069 and
--                  UnitResistance(unit, damageClass) Doc UnitDocumentation.lua:3014 accept any UnitToken,
--                  and the UI helpers take a unit argument
--                  (PDF:718, PDF:753), but the 70790 pet pane never calls them with "pet". UNVERIFIED for pets.
--   Pet mana regen PaperDollFrame_SetWarlockPetManaRegen, Stats:146-165 (constants Stats:3-5): a UI-computed value
--                  floor(owner effective intellect * pct), never an API read. Inputs: UnitClass Doc :911,
--                  UnitPowerMax("pet", Enum.PowerType.Mana) Doc :2801 (Enum.PowerType: Doc
--                  PowerTypeConstantsDocumentation.lua:18), UnitCreatureFamily Doc :996, UnitStat Doc :3198
--                  with LE_UNIT_STAT_INTELLECT (Stats:155).
--   Pet identity   UnitExists Doc :1192, UnitName Doc :2489.
--   Player offhand hit GetOffhandHitModifier(): Doc PlayerScriptDocumentation.lua:660; Stats:525. IsDualWielding :1297.
--   Player block   GetShieldBlock(): Doc PlayerScriptDocumentation.lua:1040; Stats:444 and PDF:819 (the two UI files
--                  describe the number differently). C_PaperDollInfo.OffhandHasShield: Doc PaperDollInfoDocumentation
--                  .lua:267; Consts:87.
--   Player resist  UnitResistance(unit, damageClass) -> base, real, effective, bonus: Doc UnitDocumentation.lua:3014;
--                  PDF:718. School order Holy, Fire, Nature, Frost, Shadow, Arcane: PDF:255-272.
--                  Enum.Damageclass has no value declaration in the mirror, so values are only read from the
--                  runtime enum, never hardcoded.
--   Player regen   GetHealthRegen / GetHealthRegenFromSpirit -> regen, combatRegen: Doc PlayerScriptDocumentation.lua
--                  :513 / :523; GetManaRegenFromSpirit :582; UI use Stats:298-301.
--   Weapon skill   Stats:22-40 (subclass -> skillLineID, feral skill), Stats:681-715 (equipped-weapon rule).
--                  GetShapeshiftForm has no declaration; its only evidence is the UI call Stats:683.
--                  GetInventoryItemID Stats:687; C_Item.GetItemInfoInstant -> itemID, type, subType, equipLoc, icon,
--                  classID, subClassID: Doc ItemDocumentation.lua:659; Stats:692. Enum.ItemClass Doc
--                  ItemConstantsDocumentation.lua:269, Enum.ItemWeaponSubclass :618.
--                  C_SkillInfo.GetSkillLineInfoByID: Doc SkillInfoDocumentation.lua:74 (SkillLineAttributes :113-133);
--                  Stats:710. Slot IDs come from C_PaperDollInfo.GetInventorySlotInfo (Doc PaperDollInfoDocumentation
--                  .lua:164), because INVSLOT_* is not defined in the mirror.
--   Context        InCombatLockdown Doc RestrictedActionsDocumentation.lua:45, GetServerTime
--                  Doc SystemTimeDocumentation.lua:30.

local floor = math.floor

local PLAYER, PET = "player", "pet"

-- Stats:3-5. File-local constants of the 70790 UI, copied with that citation.
local IMP_CREATURE_FAMILY_ID = 23
local WARLOCK_PET_MANA_REGEN_PCT = 0.1
local IMP_MANA_REGEN_PCT = 0.3

-- PDF:255-272 order.
local SCHOOLS = { "Holy", "Fire", "Nature", "Frost", "Shadow", "Arcane" }

-- Stats:22-38: Enum.ItemWeaponSubclass name -> skillLineID. Keys are resolved from the runtime enum.
local WEAPON_SKILLS = {
    { "Sword1H", 43 }, { "Axe1H", 44 }, { "Bows", 45 }, { "Guns", 46 }, { "Mace1H", 54 }, { "Sword2H", 55 },
    { "Staff", 136 }, { "Mace2H", 160 }, { "Axe2H", 172 }, { "Dagger", 173 }, { "Thrown", 176 },
    { "Crossbow", 226 }, { "Wand", 228 }, { "Polearm", 229 }, { "Unarmed", 162 },
}
local UNARMED_SKILL = 162 -- Stats:688, empty slot rule
local FERAL_SKILL = 3014 -- Stats:40

local WEAPON_SLOTS = {
    { name = "MainHandSlot", label = "Main hand", isMainHand = true },
    { name = "SecondaryHandSlot", label = "Off hand" },
    { name = "RangedSlot", label = "Ranged" },
}

local function unavailable(self, status, reason, api)
    local result = self:State(status, reason)
    result.api = api
    return result
end

-- A Probe that returned no values at all (nil), as opposed to unsupported/restricted/error.
local function returnedNothing(result)
    return type(result) == "table" and result.status == "not_collected" and type(result.values) == "table"
        and result.values[1] == nil
end

local function isNumber(value)
    return type(value) == "number"
end

-- ---------------------------------------------------------------------------------------------------------------
-- Collection

local function readResistances(self, unit)
    local list = {}
    for _, name in ipairs(SCHOOLS) do
        local entry = { school = name }
        local enum = Enum and Enum.Damageclass
        if type(enum) ~= "table" then
            entry.result = unavailable(self, "unsupported", "Enum.Damageclass unavailable; no numeric fallback",
                "Enum.Damageclass." .. name)
        elseif type(enum[name]) ~= "number" then
            entry.result = unavailable(self, "unsupported", "Enum.Damageclass." .. name .. " unavailable at runtime",
                "Enum.Damageclass." .. name)
        else
            entry.id = enum[name]
            entry.result = self:Probe("UnitResistance", unit, enum[name])
        end
        list[#list + 1] = entry
    end
    return list
end

-- PaperDollFrameStats.lua:530-535: owner hit (rating bonus and modifier) plus the pet modifier.
-- A computed value; every input is kept so it can be audited.
local function computePetHit(self, pet)
    local api = "calculated pet hit"
    local inputs = {
        ownerMeleeRating = isNumber(_G.CR_HIT_MELEE) and self:Probe("GetCombatRatingBonus", _G.CR_HIT_MELEE)
            or unavailable(self, "not_collected", "constant CR_HIT_MELEE is not defined", "GetCombatRatingBonus"),
        ownerMeleeModifier = self:Probe("GetHitModifier"),
        ownerSpellRating = isNumber(_G.CR_HIT_SPELL) and self:Probe("GetCombatRatingBonus", _G.CR_HIT_SPELL)
            or unavailable(self, "not_collected", "constant CR_HIT_SPELL is not defined", "GetCombatRatingBonus"),
        ownerSpellModifier = self:Probe("GetSpellHitModifier"),
    }
    pet.hitInputs = inputs
    local values = {
        self:Val(inputs.ownerMeleeRating, 1), self:Val(inputs.ownerMeleeModifier, 1),
        self:Val(inputs.ownerSpellRating, 1), self:Val(inputs.ownerSpellModifier, 1),
        self:Val(pet.hitModifier, 1), self:Val(pet.spellHitModifier, 1),
    }
    for index = 1, 6 do
        if not isNumber(values[index]) then
            return unavailable(self, "not_collected",
                "an input was not read as a number (see inputs); total not computed", api)
        end
    end
    local melee = values[1] + values[2] + values[5]
    local spell = values[3] + values[4] + values[6]
    return { status = "ok", api = api, values = { n = 3, melee, spell, math.max(melee, spell) } }
end

-- PaperDollFrameStats.lua:146-165. Keep inapplicable results distinct from zero regeneration.
local function computePetManaRegen(self, ctx, pet)
    local api = "estimated pet mana regeneration"
    local class = ctx.classToken
    if type(class) ~= "string" then
        return unavailable(self, "not_collected", "player class token unread; formula applicability unknown", api)
    end
    if class ~= "WARLOCK" then
        local note = unavailable(self, "empty",
            "this estimate applies to warlock pets only. Player class: " .. class, api)
        note.info = true
        return note
    end
    local mana = Enum and Enum.PowerType and Enum.PowerType.Mana
    if type(mana) ~= "number" then
        return unavailable(self, "unsupported", "Enum.PowerType.Mana unavailable", "Enum.PowerType.Mana")
    end
    local powerMax = self:Probe("UnitPowerMax", PET, mana)
    pet.manaMax = powerMax
    local maxValue = self:Val(powerMax, 1)
    if not isNumber(maxValue) then
        return unavailable(self, "not_collected", "pet mana max not read as a number", api)
    end
    if maxValue <= 0 then
        local note = unavailable(self, "empty",
            "this estimate requires a pet mana pool. Maximum pet mana: " .. maxValue, api)
        note.info = true
        return note
    end
    local familyID = self:Val(pet.family, 2)
    if not isNumber(familyID) then
        return unavailable(self, "not_collected", "pet creature family id unread; cannot choose the coefficient", api)
    end
    local stat = ctx.intellect
    local ownerIntellect = self:Val(stat, 2)
    if not isNumber(ownerIntellect) then
        return unavailable(self, "not_collected", "owner effective intellect unread (UnitStat/LE_UNIT_STAT_INTELLECT)",
            api)
    end
    local pct = (familyID == IMP_CREATURE_FAMILY_ID) and IMP_MANA_REGEN_PCT or WARLOCK_PET_MANA_REGEN_PCT
    local mp5 = floor(ownerIntellect * pct)
    return { status = "ok", api = api, values = { n = 1, mp5 },
        inputs = { playerClass = class, petManaMax = maxValue, petFamilyID = familyID, coefficient = pct,
            impFamilyID = IMP_CREATURE_FAMILY_ID, ownerEffectiveIntellect = ownerIntellect,
            formula = "floor(ownerEffectiveIntellect * coefficient)" } }
end

local function collectPet(self, ctx)
    local pet = {}
    local exists = self:Read(pet, "exists", "UnitExists", PET)
    if exists ~= true then
        pet.unit = self:State(exists == false and "empty" or "not_collected",
            exists == false and "current pet unit absent; not a statement about owned or stabled pets"
                or "current pet unit state unavailable; pet stats not read")
        return pet
    end
    self:Read(pet, "name", "UnitName", PET)
    pet.family = self:Probe("UnitCreatureFamily", PET)
    pet.armor = self:Probe("UnitArmor", PET)
    pet.damage = self:Probe("UnitDamage", PET)
    pet.attackSpeed = self:Probe("UnitAttackSpeed", PET)
    pet.attackPower = self:Probe("UnitAttackPower", PET)
    pet.spellPower = self:Probe("GetPetSpellBonusDamage")
    pet.hitModifier = self:Probe("GetPetHitChanceModifier")
    pet.spellHitModifier = self:Probe("GetPetSpellHitChanceModifier")
    pet.hitTotal = computePetHit(self, pet)
    pet.crit = self:Probe("GetPetCritChance")
    pet.meleeHaste = self:Probe("GetPetMeleeHaste")
    pet.spellHaste = self:Probe("UnitSpellHaste", PET)
    pet.dodge = self:Probe("GetPetDodgeChance")
    pet.defense = self:Probe("UnitDefenseSkill", PET)
    pet.resistances = readResistances(self, PET)
    pet.manaRegen = computePetManaRegen(self, ctx, pet)
    return pet
end

local function collectPlayer(self)
    local player = {}
    player.dualWielding = self:Probe("IsDualWielding")
    if self:Val(player.dualWielding) == true then
        player.offhandHitModifier = self:Probe("GetOffhandHitModifier")
    end
    player.shieldBlock = self:Probe("GetShieldBlock")
    player.offhandHasShield = self:Probe("C_PaperDollInfo.OffhandHasShield")
    player.resistances = readResistances(self, PLAYER)
    player.healthRegen = self:Probe("GetHealthRegen")
    player.healthRegenFromSpirit = self:Probe("GetHealthRegenFromSpirit")
    player.manaRegenFromSpirit = self:Probe("GetManaRegenFromSpirit")
    return player
end

-- Subclass id -> { skillLineID, enumName }, built from the runtime enum only.
local function subclassMap()
    local enum = Enum and Enum.ItemWeaponSubclass
    if type(enum) ~= "table" then return nil end
    local map = {}
    for _, row in ipairs(WEAPON_SKILLS) do
        local id = enum[row[1]]
        if type(id) == "number" then map[id] = { skillLineID = row[2], name = row[1] } end
    end
    return map
end

local function skillSummary(self, skillLineID)
    local result = self:Probe("C_SkillInfo.GetSkillLineInfoByID", skillLineID)
    if result.status ~= "ok" then return result end
    local info = result.values[1]
    if type(info) ~= "table" then
        return unavailable(self, "error", "unexpected skill line shape " .. type(info), result.api)
    end
    return { status = "ok", api = result.api, values = { n = 1, { skillID = info.skillID, name = info.name,
        rank = info.rank, modifier = info.modifier, maxRank = info.maxRank } } }
end

-- PaperDollFrameStats.lua:681-715 maps each equipped slot to its weapon skill.
local function weaponSlot(self, ctx, slot, report)
    local rec = { slotName = slot.name, label = slot.label }
    rec.slotInfo = self:Probe("C_PaperDollInfo.GetInventorySlotInfo", slot.name)
    local slotID = self:Val(rec.slotInfo, 1)
    if not isNumber(slotID) then
        rec.state = self:State("not_collected", "slot ID unresolved; no weapon read")
        return rec
    end
    rec.slotID = slotID

    -- Stats:683: any druid shapeshift form overrides the equipped weapon (checked before the item).
    if type(ctx.classToken) ~= "string" then
        rec.state = self:State("not_collected", "player class unread; the druid-form rule cannot be evaluated")
        return rec
    end
    if ctx.classToken == "DRUID" then
        if not isNumber(ctx.form) then
            rec.state = self:State("not_collected", "druid, but GetShapeshiftForm was not read as a number")
            return rec
        end
    end

    rec.itemID = self:ReadEquippedItemID(report, slot.name, slotID)
    local itemID = self:Val(rec.itemID, 1)
    if returnedNothing(rec.itemID) then
        -- UI contract (Stats:687-688): no item ID for a valid slot means nothing is equipped. Keep only the
        -- evidence string so an empty slot is not reported as an unread value in the coverage footer.
        rec.itemID = nil
        rec.emptyEvidence = "GetInventoryItemID returned no value for a valid slot ID"
        if slot.isMainHand then
            rec.kind, rec.skillLineID = "skill", UNARMED_SKILL
            rec.basis = "unarmed with an empty main hand"
            rec.skill = skillSummary(self, UNARMED_SKILL)
        else
            rec.kind = "empty"
            rec.note = "slot empty"
        end
        return rec
    end
    if not isNumber(itemID) then
        rec.state = self:State("not_collected", "equipped item ID not read as a number")
        return rec
    end

    rec.itemInfo = self:Probe("C_Item.GetItemInfoInstant", itemID)
    local classID, subClassID = self:Val(rec.itemInfo, 6), self:Val(rec.itemInfo, 7)
    if not isNumber(classID) or not isNumber(subClassID) then
        rec.state = self:State("not_collected", "item classID/subClassID not read")
        return rec
    end
    rec.classID, rec.subClassID = classID, subClassID
    local weaponClass = Enum and Enum.ItemClass and Enum.ItemClass.Weapon
    if not isNumber(weaponClass) then
        rec.state = unavailable(self, "unsupported", "Enum.ItemClass.Weapon unavailable", "Enum.ItemClass.Weapon")
        return rec
    end
    if classID ~= weaponClass then
        rec.kind = "no_skill"
        rec.note = "equipped item is not a weapon (classID " .. classID
            .. ")"
        return rec
    end
    local map = subclassMap()
    if not map then
        rec.state = unavailable(self, "unsupported", "Enum.ItemWeaponSubclass unavailable; no numeric fallback",
            "Enum.ItemWeaponSubclass")
        return rec
    end
    local row = map[subClassID]
    if not row then
        rec.kind = "no_skill"
        rec.note = "weapon subclass " .. subClassID .. " has no mapped weapon skill"
        return rec
    end
    rec.kind, rec.skillLineID = "skill", row.skillLineID
    rec.basis = "weapon subclass " .. row.name
    rec.skill = skillSummary(self, row.skillLineID)
    return rec
end

local function collect(self, report)
    local section = {
        scope = "Player and current pet combat snapshot. Weapon skill mapping follows the in-game character panel.",
        capturedAt = self:Timestamp(),
        equipmentSavedAt = self:EquipmentSavedAt(report),
    }
    local ctx = {}
    section.context = {}
    local c = section.context
    self:Read(c, "inCombatLockdown", "InCombatLockdown")
    ctx.form = self:Read(c, "shapeshiftForm", "GetShapeshiftForm")
    c.playerClass = self:Probe("UnitClass", PLAYER)
    ctx.classToken = self:Val(c.playerClass, 2)
    local stat = _G.LE_UNIT_STAT_INTELLECT
    ctx.intellect = isNumber(stat) and self:Probe("UnitStat", PLAYER, stat)
        or unavailable(self, "not_collected", "constant LE_UNIT_STAT_INTELLECT is not defined", "UnitStat")

    section.pet = collectPet(self, ctx)
    section.player = collectPlayer(self)
    section.weaponSkills = {}
    if ctx.classToken == "DRUID" and isNumber(ctx.form) and ctx.form ~= 0 then
        -- The native skill lookup returns before inspecting any slot. This is a form skill, not three weapons.
        section.weaponSkills[1] = { label = "Effective form weapon skill", kind = "skill", skillLineID = FERAL_SKILL,
            basis = "druid shapeshift form " .. ctx.form, skill = skillSummary(self, FERAL_SKILL) }
    else
        for _, slot in ipairs(WEAPON_SLOTS) do
            section.weaponSkills[#section.weaponSkills + 1] = weaponSlot(self, ctx, slot, report)
        end
    end
    section.completeness = "fixed field list; no truncation"
    return section
end

-- ---------------------------------------------------------------------------------------------------------------
-- Formatting (labels in Korean, API names and status tags kept as is)

local function num(value)
    if type(value) ~= "number" then return Addon:Fmt(value) end
    if value == floor(value) then return string.format("%d", value) end
    return string.format("%.2f", value)
end

local function pct(value)
    if type(value) ~= "number" then return Addon:Fmt(value) end
    return string.format("%.2f%%", value)
end

local function resistLines(self, out, list)
    local allZero = #list > 0
    for _, entry in ipairs(list) do
        for index = 1, 4 do
            if self:Val(entry.result, index) ~= 0 then allZero = false break end
        end
        if not allZero then break end
    end
    if allZero then
        out:Add("Resistances: 0 across all schools")
        return
    end
    out:Add("Resistances")
    for _, entry in ipairs(list) do
        out:Result("  " .. entry.school .. (entry.id and (" (damageClass " .. entry.id .. ")") or ""), entry.result,
            function(_, values)
                return string.format("base=%s real=%s effective=%s bonus=%s", num(values[1]), num(values[2]),
                    num(values[3]), num(values[4]))
            end)
    end
end

local function formatPetManaRegen(self, out, node)
    local tag = self:Describe(node)
    if tag then
        out:Add("Pet mana regeneration (estimated): " .. tag)
        return
    end
    out:Add("Pet mana regeneration (estimated): MP5 " .. num(node.values[1]))
end

local function formatPet(self, section, out, otherPet)
    local pet = section.pet
    local exists = self:Val(pet.exists)
    local otherExists = otherPet and self:Val(otherPet.exists)
    if exists == false and otherExists == false then return end
    out:Add("### Pet combat stats")
    if exists ~= true or otherExists ~= true then out:Result("Pet present", pet.exists) end
    if pet.unit then
        out:State("Pet unit", pet.unit)
        return
    end
    local name, family = self:Val(pet.name), self:Val(pet.family)
    if otherExists ~= true or type(name) ~= "string" or name == "" or name ~= self:Val(otherPet.name) then
        out:Result("Name", pet.name)
    end
    local familyID = self:Val(pet.family, 2)
    if otherExists ~= true or type(family) ~= "string" or family == "" or family ~= self:Val(otherPet.family)
        or familyID ~= self:Val(otherPet.family, 2) then
        out:Result("Family", pet.family, function(value, values)
            return self:Fmt(value) .. " (id " .. self:Fmt(values[2]) .. ")"
        end)
    end
    out:Result("Armor", pet.armor, function(_, values)
        return string.format("effective=%s base=%s real=%s bonus=%s", num(values[2]), num(values[1]), num(values[3]),
            num(values[4]))
    end)
    out:Result("Damage", pet.damage, function(_, values)
        return string.format("%s-%s, physical bonus +%s/%s, multiplier %s",
            num(values[1]), num(values[2]), num(values[5]), num(values[6]), num(values[7]))
    end)
    out:Result("Attack speed", pet.attackSpeed, function(value, values)
        local text = "mainhand=" .. num(value)
        if values[2] ~= nil then text = text .. " offhand=" .. num(values[2]) end
        if values[3] ~= nil then text = text .. " ranged=" .. num(values[3]) end
        return text
    end)
    out:Result("Attack power", pet.attackPower, function(value, values)
        return string.format("base=%s posBuff=%s negBuff=%s", num(value), num(values[2]), num(values[3]))
    end)
    out:Result("Spell power", pet.spellPower, num)
    out:Result("Pet hit modifier", pet.hitModifier, pct)
    out:Result("Pet spell hit modifier", pet.spellHitModifier, pct)
    out:Result("Total pet hit (calculated from owner hit and pet modifier)", pet.hitTotal, function(value, values)
        return string.format("melee/ranged=%s spell=%s highest=%s", pct(value), pct(values[2]), pct(values[3]))
    end)
    out:Result("Critical strike", pet.crit, function(value, values)
        return string.format("melee=%s spell=%s", pct(value), pct(values[2]))
    end)
    out:Result("Melee haste", pet.meleeHaste, pct)
    out:Result("Spell haste", pet.spellHaste, pct)
    out:Result("Dodge", pet.dodge, pct)
    out:Result("Defense skill", pet.defense,
        function(value, values)
            return string.format("base=%s modifier=%s", num(value), num(values[2]))
        end)
    resistLines(self, out, pet.resistances)
    formatPetManaRegen(self, out, pet.manaRegen)
    out:Add("Direct pet regeneration rates are unavailable.")
end

local function formatPlayer(self, section, out)
    local p = section.player
    out:Add("### Additional player combat stats")
    out:Result("Dual wielding", p.dualWielding)
    if p.offhandHitModifier then out:Result("Off-hand hit modifier", p.offhandHitModifier, pct) end
    -- Off-hand hit display: PaperDollFrameStats.lua:525.
    -- Conflicting block descriptions: PaperDollFrameStats.lua:530-535.
    out:Result("Shield block", p.shieldBlock, num)
    out:Result("Shield in off hand", p.offhandHasShield)
    resistLines(self, out, p.resistances)
    -- Camelot/PaperDollFrameStats.lua:296-308: all four regen APIs return per-second rates; the game UI displays
    -- them per 5 seconds (* 5), applying a 0.75 standing penalty to GetHealthRegenFromSpirit().
    local function per5(v)
        return type(v) == "number" and num(v * 5) or Addon:Fmt(v)
    end
    out:Result("Health regeneration", p.healthRegen, function(value, values)
        return string.format("healthRegen=%s combatHealthRegen=%s per sec (UI per 5s: %s / combat %s)",
            num(value), num(values[2]), per5(value), per5(values[2]))
    end)
    out:Result("Health regeneration from spirit", p.healthRegenFromSpirit, function(value, values)
        local stand = type(value) == "number" and num(value * 0.75 * 5) or Addon:Fmt(value)
        local standCombat = type(values[2]) == "number" and num(values[2] * 0.75 * 5) or Addon:Fmt(values[2])
        return string.format(
            "healthRegen=%s combatHealthRegen=%s per sec (UI standing x0.75 per 5s: %s / combat %s; "
                .. "sitting per 5s: %s / combat %s)",
            num(value), num(values[2]), stand, standCombat, per5(value), per5(values[2]))
    end)
    out:Result("Mana regeneration from spirit", p.manaRegenFromSpirit, function(value, values)
        return string.format("powerRegen=%s combatPowerRegen=%s per sec (UI per 5s: %s / combat %s)",
            num(value), num(values[2]), per5(value), per5(values[2]))
    end)
end

local function formatSkillLink(self, out, rec)
    local label = rec.label
    if rec.slotName then
        label = label .. " (" .. rec.slotName .. (rec.slotID and (", slot " .. rec.slotID) or "") .. ")"
    end
    if rec.state then
        out:Add(label .. ": " .. self:Describe(rec.state))
        return
    end
    if rec.kind == "empty" or rec.kind == "no_skill" then
        out:Add(label .. ": No associated weapon skill. " .. rec.note)
        return
    end
    local skill = rec.skill
    local tag = self:Describe(skill)
    if tag then
        out:Add(label .. ": skillLineID " .. rec.skillLineID .. " (" .. rec.basis .. ") skill data: " .. tag)
        return
    end
    local info = skill.values[1]
    out:Add(string.format("%s: skillLineID %s %s (rank %s, modifier %s, max %s) [%s]", label, rec.skillLineID,
        self:Fmt(info.name), num(info.rank), num(info.modifier), num(info.maxRank), rec.basis))
end

local function formatWeapons(self, section, out)
    out:Add("### Equipped weapon skills")
    if section.equipmentSavedAt then
        out:Stale("Worn weapons", { capturedAt = section.equipmentSavedAt, data = section })
    end
    for _, rec in ipairs(section.weaponSkills) do formatSkillLink(self, out, rec) end
end

local function format(self, section, out, report)
    local sections = report and report.sections or {}
    local character, classstate, pet = sections.character, sections.classstate, sections.pet
    local c = section.context
    if character and (character.disabled or (character.status and character.status ~= "ok")) then character = nil end
    local lockdown, form = self:Val(c.inCombatLockdown), self:Val(c.shapeshiftForm)
    local sameLockdown = type(lockdown) == "boolean" and character
        and character.combat and lockdown == self:Val(character.combat.lockdown)
    local sameForm = type(form) == "number" and classstate and not classstate.disabled
        and (not classstate.status or classstate.status == "ok")
        and classstate.forms and form == self:Val(classstate.forms.current)
    local class, classToken, classID = self:Val(c.playerClass), self:Val(c.playerClass, 2), self:Val(c.playerClass, 3)
    local otherClass = character and character.id and character.id.class
    local sameClass = type(class) == "string" and class == self:Val(otherClass)
        and type(classToken) == "string" and classToken == self:Val(otherClass, 2)
        and type(classID) == "number" and classID == self:Val(otherClass, 3)
    if not sameLockdown or not sameForm or not sameClass then
        out:Add("### Combat context")
        if not sameLockdown then out:Result("In combat lockdown", c.inCombatLockdown) end
        if not sameForm then out:Result("Shapeshift form", c.shapeshiftForm) end
        if not sameClass then
            out:Result("Player class", c.playerClass, function(value, values)
                return self:Fmt(values[2]) .. " (" .. self:Fmt(value) .. ")"
            end)
        end
    end
    if pet and (pet.disabled or (pet.status and pet.status ~= "ok")) then pet = nil end
    formatPet(self, section, out, pet)
    formatPlayer(self, section, out)
    formatWeapons(self, section, out)
end

Addon:RegisterCollector("combatdetails", collect, format)
