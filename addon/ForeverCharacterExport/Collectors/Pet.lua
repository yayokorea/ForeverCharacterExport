local _, Addon = ...
-- luacheck: read globals Enum PET_ACTION_SUBTEXT PET_MODE_SUBTEXT

-- Pet section. Evidence (all paths under references/upstream-71139/Interface/AddOns/):
--   Blizzard_APIDocumentationGenerated/UnitDocumentation.lua: UnitExists :1192, UnitName :2489, UnitLevel :2474,
--     UnitIsDeadOrGhost :1931, UnitCreatureFamily :996, UnitCreatureType :1030, UnitHealth :1526,
--     UnitHealthMax :1472, UnitPowerType :2859, UnitPower :2732, UnitPowerMax :2801, UnitClassBase :930
--   .../PetInfoDocumentation.lua: C_PetInfo.GetPetFoodTypes :26, GetPetHappiness :35, GetPetLoyalty :47,
--     GetPetTrainingPoints :82-90 (returns totalPoints, usedPoints)
--   Blizzard_UIPanels_Game/Camelot/PaperDollFrame.lua: GetPetExperience() -> exp, expNeeded :527 and :3706,
--     C_PetInfo.GetPetLoyalty :536
--   .../SpellBookDocumentation.lua: HasPetSpells, GetSpellBookItemInfo, GetSpellBookItemAutoCast :161-178,
--     SpellBookItemInfo struct :1012-1026
--   Blizzard_StableUI/Camelot/Blizzard_StableUI.lua: C_StableInfo.GetStablePetInfo(index) :86 :223 :268 :351,
--     GetNumStableSlots :97 :354 :383; slot 1 is the current pet (CURRENT_PET_SLOT :2), unlocked stable slots are
--     2..numSlots+1 (:354); a nil PetInfo is shown as an empty slot (:361-363). Camelot StableUI does not render
--     PetInfo.petAbilities, which in Forever lists all learnable family spell ranks rather than trained spells.
--   .../StableInfoDocumentation.lua: GetNumStablePets, IsAtStableMaster :112, PetInfo struct (ability IDs),
--     PET_STABLE_SHOW :201, PET_STABLE_UPDATE :207 (Blizzard_StableUI.lua:9-10).
--   PetInfo has no timestamp or freshness flag; record session observation times from PET_STABLE_SHOW/UPDATE.
local NO_VALUE = "returned no value"

local function recordStableEvent(self, event)
    self.petStableEvent = event
    self.petStableObservedAt = self:Now()
end

Addon:On("PET_STABLE_SHOW", recordStableEvent)
Addon:On("PET_STABLE_UPDATE", recordStableEvent)

local function isCount(value)
    return type(value) == "number" and value >= 0 and value % 1 == 0
end

-- A nil PetInfo is an empty slot only while the stable UI semantics apply (talking to the stable master).
local function interpretStableSlot(info, atMaster)
    if type(info) == "table" and info.status == "not_collected"
        and string.find(info.reason or "", NO_VALUE, 1, true) then
        if atMaster == true then
            return { status = "empty", api = info.api,
                reason = "no pet in this slot (stable master open)" }
        end
        info.reason = "no PetInfo returned: empty slot or stable data not loaded (not at a stable master)"
    end
    return info
end

local function collectUnit(self, section)
    local exists = self:Read(section, "exists", "UnitExists", "pet")
    if exists ~= true then
        section.unitDetails = self:State(exists == false and "empty" or "not_collected",
            exists == false and "current pet unit absent; not a statement about owned pets"
                or "current pet unit state unavailable; not a statement about owned pets")
        section.playerClass = self:Probe("UnitClassBase", "player")
        return
    end
    self:Read(section, "name", "UnitName", "pet")
    self:Read(section, "level", "UnitLevel", "pet")
    self:Read(section, "family", "UnitCreatureFamily", "pet")
    self:Read(section, "creatureType", "UnitCreatureType", "pet")
    self:Read(section, "health", "UnitHealth", "pet")
    self:Read(section, "healthMax", "UnitHealthMax", "pet")
    self:Read(section, "powerType", "UnitPowerType", "pet")
    self:Read(section, "power", "UnitPower", "pet")
    self:Read(section, "powerMax", "UnitPowerMax", "pet")
    self:Read(section, "deadOrGhost", "UnitIsDeadOrGhost", "pet")
    self:Read(section, "experience", "GetPetExperience")
    self:Read(section, "loyalty", "C_PetInfo.GetPetLoyalty")
    self:Read(section, "happiness", "C_PetInfo.GetPetHappiness")
    self:Read(section, "trainingPoints", "C_PetInfo.GetPetTrainingPoints")
    self:Read(section, "foodTypes", "C_PetInfo.GetPetFoodTypes")
end

local function collectSpells(self, section)
    local count = self:Read(section, "spellCount", "C_SpellBook.HasPetSpells")
    section.spells = {}
    if section.spellCount.status == "empty" then
        section.spellTraversal = self:State("empty", "HasPetSpells reports no current pet spells")
    elseif section.spellCount.status ~= "ok" then
        section.spellTraversal = self:State("not_collected", "pet spell count unavailable")
    elseif count == nil or count == 0 then
        -- HasPetSpells explicitly documents no returns when there are no pet spells.
        section.spellTraversal = self:State("empty", "HasPetSpells reports no current pet spells")
    elseif not isCount(count) then
        section.spellTraversal = self:State("error", "unexpected pet spell count")
    elseif not Enum or not Enum.SpellBookSpellBank or type(Enum.SpellBookSpellBank.Pet) ~= "number" then
        section.spellTraversal = self:State("unsupported", "Enum.SpellBookSpellBank.Pet unavailable")
    else
        for slot = 1, count do
            local info = self:Probe("C_SpellBook.GetSpellBookItemInfo", slot, Enum.SpellBookSpellBank.Pet)
            local item = self:Val(info)
            local autoCast
            if type(item) == "table" and item.spellID ~= nil and item.isPassive ~= true then
                autoCast = self:Probe("C_SpellBook.GetSpellBookItemAutoCast", slot, Enum.SpellBookSpellBank.Pet)
            end
            section.spells[#section.spells + 1] = {
                slot = slot,
                info = info,
                autoCast = autoCast,
            }
        end
    end
end

local function collectStable(self, section)
    local stable = { pets = {}, abilityNames = {} }
    section.stable = stable
    stable.atMaster = self:Probe("C_StableInfo.IsAtStableMaster")
    stable.numSlots = self:Probe("C_StableInfo.GetNumStableSlots")
    stable.numPets = self:Probe("C_StableInfo.GetNumStablePets")
    local atMaster = self:Val(stable.atMaster, 1)
    stable.observedAt = self.petStableObservedAt
    stable.observedEvent = self.petStableEvent
    stable.source = atMaster == true and "stable master"
        or (type(stable.observedAt) == "number" and "stable data (observed this session)"
            or "stable data, freshness unknown")
    local numSlots = self:Val(stable.numSlots, 1)
    local last = 1
    if stable.numSlots.status ~= "ok" then
        stable.traversal = self:State("not_collected", "stable slot count unavailable; only current-pet slot 1 read")
    elseif not isCount(numSlots) then
        stable.traversal = self:State("error", "unexpected stable slot count; only current-pet slot 1 read")
    else
        last = numSlots + 1
    end
    for index = 1, last do
        local info = self:Probe("C_StableInfo.GetStablePetInfo", index)
        stable.pets[#stable.pets + 1] = { index = index, info = interpretStableSlot(info, atMaster) }
        local pet = self:Val(info)
        if type(pet) == "table" then
            for _, field in ipairs({ "petAbilities", "specAbilities" }) do
                if type(pet[field]) == "table" then
                    for _, spellID in ipairs(pet[field]) do
                        if type(spellID) == "number" and spellID > 0 and not stable.abilityNames[spellID] then
                            stable.abilityNames[spellID] = self:Probe("C_Spell.GetSpellName", spellID)
                        end
                    end
                end
            end
        end
    end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Formatting

-- Fallback spellbook subtexts from Blizzard GlobalStrings.lua client extracts:
-- https://github.com/tekkub/wow-globalstrings/tree/master/GlobalStrings
local PET_ACTION_KIND = {
    ["Pet Command"] = "command",
    ["Pet Stance"] = "stance",
    ["소환수 명령"] = "command",
    ["소환수 태세"] = "stance",
    ["宠物命令"] = "command",
    ["宠物姿态"] = "stance",
    ["寵物指令"] = "command",
    ["寵物姿態"] = "stance",
    ["Begleiterbefehl"] = "command",
    ["Begleiterhaltung"] = "stance",
    ["Commande du familier"] = "command",
    ["Posture de familier"] = "stance",
    ["Comando de mascota"] = "command",
    ["Actitud de mascota"] = "stance",
    ["Comando do ajudante"] = "command",
    ["Postura do ajudante"] = "stance",
    ["Управление питомцем/прислужником"] = "command",
    ["Поведение питомца/прислужника"] = "stance",
    ["Comando del famiglio"] = "command",
    ["Postura del famiglio"] = "stance",
}

local function classify(item)
    if item.isPassive == true then return "passive" end
    if item.spellID ~= nil then return "ability" end
    local subName = item.subName
    if type(subName) ~= "string" or subName == "" then return "pet_action" end
    if subName == PET_ACTION_SUBTEXT then return "command" end
    if subName == PET_MODE_SUBTEXT then return "stance" end
    return PET_ACTION_KIND[subName] or "pet_action"
end

local KIND_ORDER = { "command", "stance", "ability", "passive", "pet_action" }

local function quoted(self, text)
    if text == nil then return "<nil>" end
    return '"' .. self:Fmt(text) .. '"'
end

local function autoCastSuffix(self, autoCast)
    if type(autoCast) ~= "table" then return "" end
    local tag = self:Describe(autoCast)
    if tag then return " autoCast=" .. tag end
    local allowed, enabled = autoCast.values[1], autoCast.values[2]
    if allowed == false then return " autoCast=not allowed" end
    if allowed == true and enabled == true then return " autoCast=on" end
    if allowed == true and enabled == false then return " autoCast=off" end
    return " autoCast=allowed:" .. self:Fmt(allowed) .. "/enabled:" .. self:Fmt(enabled)
end

local function spellLine(self, slot, info, autoCast)
    local tag = self:Describe(info)
    if tag then return "slot " .. slot .. ": " .. tag, nil end
    local item = info.values[1]
    if type(item) ~= "table" then
        local api = tostring(info.api)
        return "slot " .. slot .. ": <error: unexpected return type " .. type(item) .. " [" .. api .. "]>", nil
    end
    local kind = classify(item)
    local ids = {}
    if item.spellID ~= nil then ids[#ids + 1] = "spellID " .. self:Fmt(item.spellID) end
    ids[#ids + 1] = "actionID " .. self:Fmt(item.actionID)
    local line = "slot " .. slot .. ": [" .. kind .. "] " .. self:Fmt(item.name) .. " (" .. table.concat(ids, ", ")
        .. ") subName=" .. quoted(self, item.subName) .. " itemType=" .. self:Fmt(item.itemType)
    if item.isOffSpec == true then line = line .. " offSpec" end
    line = line .. autoCastSuffix(self, autoCast)
    return line, kind
end

local function formatSpells(self, section, out)
    out:Add("### Pet spellbook")
    out:Result("pet spell count (HasPetSpells)", section.spellCount)
    if section.spellTraversal then out:State("pet spell traversal", section.spellTraversal) end
    local spells = section.spells or {}
    if #spells == 0 then return end
    local lines, counts, unreadable = {}, {}, 0
    for _, entry in ipairs(spells) do
        local line, kind = spellLine(self, entry.slot, entry.info, entry.autoCast)
        lines[#lines + 1] = line
        if kind then counts[kind] = (counts[kind] or 0) + 1 else unreadable = unreadable + 1 end
    end
    local parts = {}
    for _, kind in ipairs(KIND_ORDER) do
        if counts[kind] then parts[#parts + 1] = kind .. " " .. counts[kind] end
    end
    if unreadable > 0 then parts[#parts + 1] = "unreadable " .. unreadable end
    out:Add("entries: " .. #spells .. " (" .. table.concat(parts, ", ") .. ")")
    for _, line in ipairs(lines) do out:Add(line) end
end

local function pair(self, out, label, cur, max)
    local curTag, maxTag = self:Describe(cur), self:Describe(max)
    if not curTag and not maxTag then
        out:Add(label .. ": " .. self:Fmt(cur.values[1]) .. " / " .. self:Fmt(max.values[1]))
    else
        out:Add(label .. ": current=" .. (curTag or self:Fmt(cur.values[1]))
            .. " max=" .. (maxTag or self:Fmt(max.values[1])))
    end
end

local function nameId(self, label, out, result)
    out:Result(label, result, function(value, values)
        return self:Fmt(value) .. " (id " .. self:Fmt(values[2]) .. ")"
    end)
end

local function formatUnit(self, section, out)
    out:Add("### Pet unit")
    out:Result("Pet present", section.exists)
    if section.unitDetails then
        out:State("pet unit", section.unitDetails)
        if section.playerClass then
            out:Result("player class (UnitClassBase)", section.playerClass, function(value, values)
                return self:Fmt(value) .. " (classID " .. self:Fmt(values[2]) .. ")"
            end)
        end
        return
    end
    out:Result("name", section.name)
    out:Result("level (live pet)", section.level)
    nameId(self, "family", out, section.family)
    nameId(self, "creature type", out, section.creatureType)
    pair(self, out, "health", section.health, section.healthMax)
    out:Result("power type", section.powerType, function(value, values)
        return self:Fmt(values[2]) .. " (id " .. self:Fmt(value) .. ")"
    end)
    pair(self, out, "power", section.power, section.powerMax)
    out:Result("dead or ghost", section.deadOrGhost)
    out:Result("experience (GetPetExperience)", section.experience, function(value, values)
        local text = self:Fmt(value) .. " / " .. self:Fmt(values[2])
        if values[2] == 0 then text = text .. " (expNeeded 0)" end
        return text
    end)
    out:Result("loyalty (GetPetLoyalty)", section.loyalty, function(value)
        if value == "" then return '"" (empty string)' end
        return self:Fmt(value)
    end)
    out:Result("training points (total, used)", section.trainingPoints, function(value, values)
        local used = values[2]
        local remaining = type(value) == "number" and type(used) == "number" and (value - used) or nil
        if remaining ~= nil then
            return "total=" .. self:Fmt(value) .. " used=" .. self:Fmt(used) .. " remaining=" .. self:Fmt(remaining)
        end
        return "total=" .. self:Fmt(value) .. " used=" .. self:Fmt(used)
    end)
    out:Result("happiness (GetPetHappiness raw)", section.happiness, function(value, values)
        return "happiness=" .. self:Fmt(value) .. " damagePercentage=" .. self:Fmt(values[2])
            .. " loyaltyRate=" .. self:Fmt(values[3]) .. " (the declaration gives no meaning for these numbers)"
    end)
    out:Result("food types (GetPetFoodTypes)", section.foodTypes, function(value)
        if type(value) ~= "table" then return self:Fmt(value) end
        if #value == 0 then return "<empty: API returned an empty diet list>" end
        local foods = {}
        for index, food in ipairs(value) do
            if index > 50 then break end
            foods[#foods + 1] = self:Fmt(food)
        end
        return table.concat(foods, ", ")
    end)
end

local function abilityList(self, ids, results)
    if type(ids) ~= "table" or #ids == 0 then return nil end
    local order, counts, unresolved = {}, {}, 0
    for _, id in ipairs(ids) do
        local name = self:Val(results and results[id])
        if type(name) == "string" and name ~= "" then
            local clean = self:Clean(name)
            if not counts[clean] then
                order[#order + 1] = clean
                counts[clean] = 0
            end
            counts[clean] = counts[clean] + 1
        else
            unresolved = unresolved + 1
        end
    end
    local names = {}
    for _, clean in ipairs(order) do
        local n = counts[clean]
        names[#names + 1] = n > 1 and (clean .. " x" .. n) or clean
    end
    if unresolved > 0 then names[#names + 1] = "<not_collected: " .. unresolved .. " names unavailable>" end
    return table.concat(names, ", ")
end

local function stableLine(self, entry, section, stable)
    local label = "slot " .. entry.index .. (entry.index == 1 and " (current pet slot)" or "")
    local tag = self:Describe(entry.info)
    if tag then return label .. ": " .. tag end
    local pet = self:Val(entry.info)
    if type(pet) ~= "table" then
        return label .. ": <error: unexpected return type " .. type(pet) .. " [" .. tostring(entry.info.api) .. "]>"
    end
    local active = entry.index == 1 and self:Val(section.exists) == true
    local name, family, level = self:Val(section.name), self:Val(section.family), self:Val(section.level)
    local loyalty, experience, happiness = self:Val(section.loyalty), self:Val(section.experience),
        self:Val(section.happiness)
    local samePet = active and type(name) == "string" and name ~= "" and name == pet.name
        and (family == nil or family == pet.familyName)
    local parts = {}
    if not samePet then
        parts[#parts + 1] = self:Fmt(pet.name) .. " (" .. self:Fmt(pet.familyName) .. ")"
    end
    if not samePet or type(level) ~= "number" or level ~= pet.level then
        parts[#parts + 1] = "stable level " .. self:Fmt(pet.level)
    end
    if type(pet.specialization) == "string" and pet.specialization ~= "" then
        parts[#parts + 1] = "specialization=" .. self:Clean(pet.specialization)
    end
    -- The live PetInfo API returns a label, not a level. A matching label cannot stand in for the stable number.
    if type(pet.loyaltyLevel) == "number" then
        parts[#parts + 1] = "stable loyalty level=" .. self:Fmt(pet.loyaltyLevel)
    end
    if type(pet.loyaltyName) == "string" and pet.loyaltyName ~= "" and (not samePet or loyalty ~= pet.loyaltyName) then
        parts[#parts + 1] = "stable loyalty name=" .. self:Clean(pet.loyaltyName)
    end
    if (not samePet or type(experience) ~= "number")
        and type(pet.experience) == "number" and type(pet.experienceNeeded) == "number" then
        parts[#parts + 1] = "experience=" .. pet.experience .. "/" .. pet.experienceNeeded
    end
    if (not samePet or type(happiness) ~= "number") and type(pet.happinessLevel) == "number" then
        parts[#parts + 1] = "happiness=" .. pet.happinessLevel
    end
    if pet.isFavorite == true then parts[#parts + 1] = "favorite" end
    if pet.isExotic == true then parts[#parts + 1] = "exotic" end
    local abilities = abilityList(self, pet.petAbilities, stable.abilityNames)
    local specAbilities = abilityList(self, pet.specAbilities, stable.abilityNames)
    if abilities then parts[#parts + 1] = "family/learnable abilities (not necessarily trained): " .. abilities end
    if specAbilities then parts[#parts + 1] = "specialization abilities: " .. specAbilities end
    if #parts == 0 then parts[1] = "see live pet above" end
    return label .. ": " .. table.concat(parts, " | ")
end

local function formatStable(self, section, out)
    out:Add("### Stable")
    local stable = section.stable
    if type(stable) ~= "table" then
        out:Add("stable: <not_collected: no stable data>")
        return
    end
    local source = stable.source or "stable data, freshness unknown"
    if source ~= "stable master" and type(stable.observedAt) == "number" then
        local event = type(stable.observedEvent) == "string" and stable.observedEvent or "PET_STABLE_UPDATE"
        source = "stable data (last " .. event .. " " .. self:Date(stable.observedAt) .. ", "
            .. self:Age(stable.observedAt) .. ")"
    end
    out:Add("Stable source: " .. source)
    if stable.atMaster.status ~= "ok" then out:Result("at stable master", stable.atMaster) end
    out:Result("stable slots (GetNumStableSlots)", stable.numSlots)
    out:Result("stabled pets (GetNumStablePets)", stable.numPets)
    if stable.traversal then out:State("stable traversal", stable.traversal) end
    for _, entry in ipairs(stable.pets or {}) do
        out:Add(stableLine(self, entry, section, stable))
    end
end

Addon:RegisterCollector("pet", function(self)
    local section = {
        scope = "current pet unit, pet spell bank and C_StableInfo slots; a missing pet unit says nothing about "
            .. "owned or stabled pets",
    }
    collectUnit(self, section)
    collectSpells(self, section)
    collectStable(self, section)
    return section
end, function(self, section, out)
    formatUnit(self, section, out)
    formatSpells(self, section, out)
    formatStable(self, section, out)
end)
