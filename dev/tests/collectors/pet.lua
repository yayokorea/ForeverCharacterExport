-- Mocked contract tests for the pet collector. Not a WoW runtime.
local Addon = AddonUnderTest

local function check(condition, message)
    if not condition then error(message, 2) end
end

local function has(text, needle)
    return string.find(text, needle, 1, true) ~= nil
end

local PET_BANK = { SpellBookSpellBank = { Pet = 1 } }

-- Pet spellbook rows shaped like the real koKR ground truth (SpellBookItemInfo, SpellBookDocumentation.lua:1012).
local function row(fields)
    local item = { actionID = 1, iconID = 1, isOffSpec = false, isPassive = false, itemType = 3, name = "x",
        subName = "" }
    for key, value in pairs(fields) do item[key] = value end
    return item
end

local function petBook()
    return {
        row({ actionID = 117440514, name = "공격", subName = "소환수 명령" }),
        row({ actionID = 18040320, name = "공격 속도 증가 IV", isPassive = true, spellID = 1263104 }),
        row({ actionID = 100663298, name = "공격적", subName = "소환수 태세" }),
        row({ actionID = 3238005337, name = "포효", spellID = 2649, subName = "1 레벨" }),
    }
end

local function spellApis(book, autoCast)
    return {
        Enum = PET_BANK,
        C_SpellBook = {
            HasPetSpells = function() if #book > 0 then return #book, "PET" end end,
            GetSpellBookItemInfo = function(slot, bank)
                check(bank == 1, "pet bank expected")
                return book[slot]
            end,
            GetSpellBookItemAutoCast = autoCast or function(slot, bank)
                check(bank == 1, "pet bank expected")
                if slot == 4 then return true, true end
                return false, false
            end,
        },
    }
end

local function stablePet(fields)
    local pet = {
        slotID = 1, icon = 1, name = "살쾡이", level = 9, familyName = "살쾡이", specialization = "야성",
        type = "t", petAbilities = { 1, 2 }, specAbilities = {}, displayID = 1, isFavorite = false, isExotic = false,
        petNumber = 77, creatureID = 5, specID = 0, loyaltyLevel = 2, loyaltyName = "충성", happinessLevel = 3,
        experience = 10, experienceNeeded = 100,
    }
    for key, value in pairs(fields or {}) do pet[key] = value end
    return pet
end

-- A full set of "pet is out" mocks. Pass overrides (false removes an API).
local function mocks(overrides)
    local api = {
        UnitExists = function() return true end,
        UnitName = function() return "살쾡이", nil end,
        UnitLevel = function() return 9 end,
        UnitCreatureFamily = function() return "살쾡이", 4 end,
        UnitCreatureType = function() return "야수", 1 end,
        UnitHealth = function() return 250 end,
        UnitHealthMax = function() return 300 end,
        UnitPowerType = function() return 2, "FOCUS", 1, 1, 0 end,
        UnitPower = function() return 80 end,
        UnitPowerMax = function() return 100 end,
        UnitIsDeadOrGhost = function() return false end,
        GetPetExperience = function() return 40, 120 end,
        UnitClassBase = function() return "HUNTER", 3 end,
        C_PetInfo = {
            GetPetLoyalty = function() return "충성" end,
            GetPetHappiness = function() return 3, 100, 1 end,
            GetPetTrainingPoints = function() return 5, 2 end,
            GetPetFoodTypes = function() return { "고기", "생선" } end,
        },
        C_StableInfo = {
            IsAtStableMaster = function() return false end,
            GetNumStableSlots = function() return 2 end,
            GetNumStablePets = function() return 1 end,
            GetStablePetInfo = function(index)
                if index == 1 then return stablePet() end
                if index == 2 then return stablePet({ name = "곰", level = 12, familyName = "곰", petNumber = 78 }) end
            end,
        },
    }
    for key, value in pairs(spellApis(petBook())) do api[key] = value end
    for key, value in pairs(overrides or {}) do api[key] = value end
    return api
end

local function run(overrides, fn)
    WithGlobals(mocks(overrides), function()
        local section = Addon.collectors.pet(Addon)
        local out = Addon:NewWriter()
        Addon.formatters.pet(Addon, section, out)
        fn(section, out:Output())
    end)
end

Tests["collector.pet.normal"] = function()
    run(nil, function(section, text)
        check(section.status == nil, "no top-level status on a data section")
        check(section.exists.status == "ok" and section.name.values.n == 2 and section.name.values[2] == nil,
            "UnitName keeps the trailing nil")
        check(section.deadOrGhost.values[1] == false, "false is data")
        check(#section.spells == 4 and section.spellTraversal == nil, "all four pet spells read")
        check(has(text, "name: 살쾡이"), text)
        check(has(text, "level (live pet): 9"), text)
        check(has(text, "family: 살쾡이 (id 4)") and has(text, "creature type: 야수 (id 1)"), text)
        check(has(text, "health: 250 / 300"), text)
        check(has(text, "power type: FOCUS (id 2)") and has(text, "power: 80 / 100"), text)
        check(has(text, "dead or ghost: false"), text)
        check(has(text, "experience (GetPetExperience): 40 / 120"), text)
        check(has(text, "loyalty (GetPetLoyalty): 충성"), text)
        check(has(text, "total=5 used=2 remaining=3"), text)
        check(has(text, "happiness=3 damagePercentage=100 loyaltyRate=1"), text)
        check(has(text, "food types (GetPetFoodTypes): 고기, 생선"), text)
        check(has(text, "entries: 4 (command 1, stance 1, ability 1, passive 1)"), text)
        check(has(text, 'slot 1: [command] 공격 (actionID 117440514) subName="소환수 명령" itemType=3'), text)
        check(has(text, "slot 2: [passive] 공격 속도 증가 IV (spellID 1263104, actionID 18040320) subName=\"\""), text)
        check(has(text, "slot 3: [stance] 공격적"), text)
        check(has(text, 'slot 4: [ability] 포효 (spellID 2649, actionID 3238005337) subName="1 레벨" itemType=3 autoCast=on'), text)
        check(not has(text, "stable level 9"), text)
        check(has(text, "stable loyalty level=2"), text)
        check(has(text, "slot 2: 곰 (곰) | stable level 12"), text)
        check(has(text, "stable slots (GetNumStableSlots): 2"), text)
    end)
end

Tests["collector.pet.stable_level_and_named_abilities_keep_their_stable_source"] = function()
    run({
        C_Spell = { GetSpellName = function(id) if id == 45671 then return "Claw" end end },
        C_StableInfo = {
            IsAtStableMaster = function() return false end,
            GetNumStableSlots = function() return 0 end,
            GetNumStablePets = function() return 0 end,
            GetStablePetInfo = function()
                return stablePet({ level = 8, loyaltyName = "Stable label", petAbilities = { 45671, 45672 } })
            end,
        },
    }, function(section, text)
        check(has(text, "level (live pet): 9") and has(text, "stable level 8"), text)
        check(has(text, "stable loyalty level=2 | stable loyalty name=Stable label"), text)
        check(has(text, "Stable source: stable data, freshness unknown"), text)
        check(has(text, "family/learnable abilities (not necessarily trained): Claw, <not_collected: 1 names unavailable>"), text)
        check(not has(text, "45671") and not has(text, "45672"), text)
        check(section.stable.pets[1].info.values[1].petAbilities[1] == 45671, "raw stable ability ID")
        check(section.stable.abilityNames[45671].values[1] == "Claw", "raw name lookup")
    end)
end

Tests["collector.pet.forever_stable_rank_grouping_autocast_and_training_points"] = function()
    local book = {
        row({ actionID = 1, name = "물기", spellID = 17255, subName = "2 레벨" }),
        row({ actionID = 2, name = "할퀴기", spellID = 16829, subName = "3 레벨" }),
        row({ actionID = 3, name = "포효", spellID = 2649, subName = "1 레벨" }),
    }
    local api = spellApis(book, function(slot)
        if slot == 1 then return true, false end
        if slot == 2 then return true, true end
        return false, false
    end)
    api.C_PetInfo = {
        GetPetLoyalty = function() return "충성" end,
        GetPetHappiness = function() return 3, 125, 1 end,
        GetPetTrainingPoints = function() return 95, 33 end,
        GetPetFoodTypes = function() return { "고기" } end,
    }
    api.C_Spell = { GetSpellName = function(id)
        if id <= 108 then return "물기" end
        return "할퀴기"
    end }
    api.C_StableInfo = {
        IsAtStableMaster = function() return false end,
        GetNumStableSlots = function() return 1 end,
        GetNumStablePets = function() return 0 end,
        GetStablePetInfo = function(index)
            if index == 1 then
                return stablePet({ petAbilities = { 101, 102, 103, 201, 202 } })
            end
        end,
    }
    run(api, function(_, text)
        check(has(text, "total=95 used=33 remaining=62"), text)
        check(has(text, "물기 (spellID 17255") and has(text, "autoCast=off"), text)
        check(has(text, "할퀴기 (spellID 16829") and has(text, "autoCast=on"), text)
        check(has(text, "포효 (spellID 2649") and has(text, "autoCast=not allowed"), text)
        check(has(text, "family/learnable abilities (not necessarily trained): 물기 x3, 할퀴기 x2"), text)
    end)
end

Tests["collector.pet.localized_action_subtexts"] = function()
    local localized = {
        { "Pet Command", "Pet Stance" },
        { "소환수 명령", "소환수 태세" },
        { "宠物命令", "宠物姿态" },
        { "寵物指令", "寵物姿態" },
        { "Begleiterbefehl", "Begleiterhaltung" },
        { "Commande du familier", "Posture de familier" },
        { "Comando de mascota", "Actitud de mascota" },
        { "Comando do ajudante", "Postura do ajudante" },
        { "Управление питомцем/прислужником", "Поведение питомца/прислужника" },
        { "Comando del famiglio", "Postura del famiglio" },
    }
    local book = {}
    for _, labels in ipairs(localized) do
        book[#book + 1] = row({ name = "Command", subName = labels[1] })
        book[#book + 1] = row({ name = "Stance", subName = labels[2] })
    end
    book[#book + 1] = row({ name = "Other", subName = "Unknown action" })
    book[#book + 1] = row({ name = "Blank" })
    local api = spellApis(book)
    api.PET_ACTION_SUBTEXT = false
    api.PET_MODE_SUBTEXT = ""
    run(api, function(_, text)
        for index = 1, #localized do
            check(has(text, "slot " .. (index * 2 - 1) .. ": [command] Command"), text)
            check(has(text, "slot " .. (index * 2) .. ": [stance] Stance"), text)
        end
        check(has(text, "[pet_action] Other") and has(text, "[pet_action] Blank"), text)
        check(has(text, 'subName=""'), text)
    end)
end

Tests["collector.pet.client_subtexts_and_spell_precedence"] = function()
    local api = spellApis({
        row({ name = "Attack", subName = "Client command" }),
        row({ name = "Defensive", subName = "Client stance" }),
        row({ name = "Growl", spellID = 2649, subName = "Client command" }),
        row({ name = "Passive ability", isPassive = true, spellID = 1, subName = "Client stance" }),
    })
    api.PET_ACTION_SUBTEXT = "Client command"
    api.PET_MODE_SUBTEXT = "Client stance"
    run(api, function(_, text)
        check(has(text, "[command] Attack") and has(text, "[stance] Defensive"), text)
        check(has(text, "[ability] Growl") and has(text, "[passive] Passive ability"), text)
    end)
end

Tests["collector.pet.no_pet_unit_is_not_a_statement_about_owned_pets"] = function()
    local book = {}
    local api = spellApis(book)
    api.UnitExists = function() return false end
    run(api, function(section, text)
        check(section.unitDetails.status == "empty", "no pet unit is empty")
        check(has(section.unitDetails.reason, "not a statement about owned pets"), section.unitDetails.reason)
        check(section.name == nil and section.experience == nil, "no unit details are read without a unit")
        check(section.spellTraversal.status == "empty" and #section.spells == 0, "HasPetSpells nothing is empty")
        check(has(text, "<empty: current pet unit absent; not a statement about owned pets>"), text)
        check(has(text, "player class (UnitClassBase): HUNTER (classID 3)"), text)
        check(has(text, "<empty: HasPetSpells reports no current pet spells>"), text)
        -- stable data is still read: slot 3 is nil while away from a stable master.
        check(has(text, "slot 3: <not_collected: no PetInfo returned: empty slot or stable data not loaded"), text)
    end)
end

Tests["collector.pet.unit_state_unreadable_stays_not_collected"] = function()
    run({ UnitExists = function() end }, function(section, text)
        check(section.unitDetails.status == "not_collected", "nil UnitExists is not 'no pet'")
        check(has(text, "current pet unit state unavailable"), text)
    end)
end

Tests["collector.pet.stable_empty_slot_at_master"] = function()
    local empty = mocks().C_StableInfo
    empty.IsAtStableMaster = function() return true end
    empty.GetNumStableSlots = function() return 2 end
    empty.GetStablePetInfo = function(index) if index == 1 then return stablePet() end end
    run({ C_StableInfo = empty }, function(section, text)
        check(section.stable.pets[2].info.status == "empty" and section.stable.pets[3].info.status == "empty",
            "nil PetInfo at the stable master is an empty slot")
        check(has(text, "slot 2: <empty: no pet in this slot (stable master open) [C_StableInfo.GetStablePetInfo]>"), text)
        check(not has(text, "Blizzard_StableUI.lua"), text)
    end)
end

Tests["collector.pet.missing_apis_are_unsupported"] = function()
    run({ GetPetExperience = false, C_PetInfo = false, C_StableInfo = false, UnitCreatureFamily = false },
        function(section, text)
            check(section.experience.status == "unsupported" and section.loyalty.status == "unsupported", "unsupported")
            check(section.stable.pets[1].info.status == "unsupported", "stable slot 1 unsupported")
            check(section.stable.traversal.status == "not_collected", "slot count unavailable is stated")
            check(has(text, "experience (GetPetExperience): <unsupported: function unavailable at runtime [GetPetExperience]>"),
                text)
            check(has(text, "happiness (GetPetHappiness raw): <unsupported"), text)
            check(has(text, "food types (GetPetFoodTypes): <unsupported"), text)
            check(has(text, "family: <unsupported"), text)
            check(has(text, "level (live pet): 9"), "other unit facts survive: " .. text)
            check(has(text, "entries: 4"), "spellbook survives: " .. text)
        end)
end

Tests["collector.pet.missing_pet_bank_enum"] = function()
    run({ Enum = {} }, function(section)
        check(section.spellTraversal.status == "unsupported" and #section.spells == 0, "no bank enum, no traversal")
    end)
end

Tests["collector.pet.restricted_values_are_tagged_not_printed"] = function()
    local book = petBook()
    local api = spellApis(book)
    api.UnitHealth = function() return FCE_SECRET end
    api.UnitName = function() return FCE_DENIED end
    api.C_SpellBook.GetSpellBookItemInfo = function(slot)
        if slot == 2 then return { name = FCE_SECRET } end
        return book[slot]
    end
    run(api, function(section, text)
        check(section.health.status == "restricted" and section.name.status == "restricted", "restricted")
        check(section.spells[2].info.status == "restricted", "restricted spell row")
        check(has(text, "health: current=<restricted"), text)
        check(has(text, "name: <restricted"), text)
        check(has(text, "slot 2: <restricted"), text)
        check(has(text, "entries: 4 (command 1, stance 1, ability 1, unreadable 1)"), text)
        check(has(text, "level (live pet): 9"), "other facts survive: " .. text)
    end)
end

Tests["collector.pet.nil_returns_stay_not_collected"] = function()
    run({
        UnitLevel = function() end,
        C_PetInfo = {
            GetPetLoyalty = function() end,
            GetPetHappiness = function() end,
            GetPetTrainingPoints = function() end,
            GetPetFoodTypes = function() end,
        },
        GetPetExperience = function() end,
    }, function(section, text)
        check(section.level.status == "not_collected", "nil level")
        check(section.happiness.status == "not_collected" and section.loyalty.status == "not_collected", "nil pet info")
        check(has(text, "level (live pet): <not_collected"), text)
        check(has(text, "happiness (GetPetHappiness raw): <not_collected"), text)
        check(has(text, "training points (total, used): <not_collected"), text)
    end)
end

Tests["collector.pet.empty_diet_and_empty_loyalty_are_explicit"] = function()
    run({
        C_PetInfo = {
            GetPetLoyalty = function() return "" end,
            GetPetHappiness = function() return 2, 0, 0 end,
            GetPetTrainingPoints = function() return 0, 0 end,
            GetPetFoodTypes = function() return {} end,
        },
        GetPetExperience = function() return 0, 0 end,
    }, function(_, text)
        check(has(text, "food types (GetPetFoodTypes): <empty: API returned an empty diet list>"), text)
        check(has(text, 'loyalty (GetPetLoyalty): "" (empty string)'), text)
        check(has(text, "experience (GetPetExperience): 0 / 0 (expNeeded 0)"), text)
        check(has(text, "happiness=2 damagePercentage=0 loyaltyRate=0"), text)
    end)
end

Tests["collector.pet.one_failing_spell_slot_does_not_erase_the_rest"] = function()
    local book = petBook()
    local api = spellApis(book)
    api.C_SpellBook.GetSpellBookItemInfo = function(slot)
        if slot == 3 then error("slot unavailable") end
        if slot == 4 then return nil end
        return book[slot]
    end
    run(api, function(section, text)
        check(section.spells[3].info.status == "error" and section.spells[4].info.status == "not_collected", "states")
        check(has(text, "slot 1: [command] 공격") and has(text, "slot 2: [passive]"), text)
        check(has(text, "slot 3: <error: ") and has(text, "slot unavailable"), text)
        check(has(text, "slot 4: <not_collected"), text)
        check(has(text, "entries: 4 (command 1, passive 1, unreadable 2)"), text)
    end)
end

Tests["collector.pet.spell_count_guards"] = function()
    local api = spellApis({})
    api.C_SpellBook.HasPetSpells = function() return -1, "PET" end
    run(api, function(section)
        check(section.spellTraversal.status == "error" and #section.spells == 0, "negative count is an error")
    end)
    api.C_SpellBook.HasPetSpells = function() return 700, "PET" end
    api.C_SpellBook.GetSpellBookItemInfo = function() return row({ name = "x", spellID = 1 }) end
    run(api, function(section)
        check(#section.spells == 700, "every pet spell is read")
    end)
end

Tests["collector.pet.stable_slot_count_is_validated"] = function()
    local stable = mocks().C_StableInfo
    stable.GetNumStableSlots = function() return -3 end
    run({ C_StableInfo = stable }, function(section)
        check(section.stable.traversal.status == "error" and #section.stable.pets == 1, "invalid count reads slot 1 only")
    end)
end

Tests["collector.pet.stable_freshness_tracks_show_and_update_events"] = function()
    check(type(Addon.handlers.PET_STABLE_SHOW) == "table" and type(Addon.handlers.PET_STABLE_UPDATE) == "table",
        "PET_STABLE_SHOW and PET_STABLE_UPDATE must be registered")
    local now = 1000
    local ok, err = pcall(function()
        Addon.petStableObservedAt, Addon.petStableEvent = nil, nil
        run({ GetServerTime = function() return now end }, function(_, text)
            check(has(text, "Stable source: stable data, freshness unknown"), text)
        end)
        WithGlobals({ GetServerTime = function() return now end }, function()
            Addon.Dispatch(nil, "PET_STABLE_SHOW")
        end)
        now = 1900 -- 15 minutes later
        run({ GetServerTime = function() return now end }, function(section, text)
            check(section.stable.observedAt == 1000 and section.stable.observedEvent == "PET_STABLE_SHOW",
                "records PET_STABLE_SHOW timestamp")
            check(has(text, "Stable source: stable data (last PET_STABLE_SHOW "), text)
            check(has(text, "15m ago)"), text)
        end)
        now = 1850
        WithGlobals({ GetServerTime = function() return now end }, function()
            Addon.Dispatch(nil, "PET_STABLE_UPDATE")
        end)
        now = 1900 -- 50 seconds later
        run({ GetServerTime = function() return now end }, function(section, text)
            check(section.stable.observedAt == 1850 and section.stable.observedEvent == "PET_STABLE_UPDATE",
                "records PET_STABLE_UPDATE timestamp")
            check(has(text, "Stable source: stable data (last PET_STABLE_UPDATE "), text)
            check(has(text, "50s ago)"), text)
        end)
        -- While talking to the stable master, source stays "stable master".
        local atMaster = mocks().C_StableInfo
        atMaster.IsAtStableMaster = function() return true end
        run({ GetServerTime = function() return now end, C_StableInfo = atMaster }, function(_, text)
            check(has(text, "Stable source: stable master\n"), text)
        end)
        -- Missing GetServerTime falls back to freshness unknown.
        WithGlobals({ GetServerTime = function() end }, function()
            Addon.Dispatch(nil, "PET_STABLE_UPDATE")
        end)
        run({ GetServerTime = function() end }, function(_, text)
            check(has(text, "Stable source: stable data, freshness unknown"), text)
        end)
    end)
    Addon.petStableObservedAt, Addon.petStableEvent = nil, nil
    if not ok then error(err, 0) end
end
