-- Mocked contract tests for the character collector. Not a WoW runtime.
local Addon = AddonUnderTest

local function fullApis(overrides)
    local apis = {
        UnitName = function() return "Yayo", "" end,
        GetRealmName = function() return "Forever" end,
        GetNormalizedRealmName = function() return "Forever" end,
        UnitRace = function() return "Orc", "Orc", 2 end,
        UnitClass = function() return "Hunter", "HUNTER", 3 end,
        UnitSex = function() return 2 end,
        UnitFactionGroup = function() return "Horde", "Horde" end,
        UnitLevel = function() return 42 end,
        GetLocale = function() return "koKR" end,
        UnitXP = function() return 1500 end,
        UnitXPMax = function() return 6000 end,
        GetXPExhaustion = function() return 600 end,
        IsResting = function() return true end,
        GetMoney = function() return 123456 end,
        GetZoneText = function() return "Tanaris" end,
        GetSubZoneText = function() return "" end,
        GetRealZoneText = function() return "Tanaris" end,
        GetBindLocation = function() return "Orgrimmar" end,
        UnitHealth = function() return 2000 end,
        UnitHealthMax = function() return 2500 end,
        UnitPowerType = function() return 0, "MANA", 0, 0, 1 end,
        UnitPower = function() return 800 end,
        UnitPowerMax = function() return 1000 end,
        IsInGuild = function() return true end,
        GetGuildInfo = function() return "Guild", "Officer", 1, "Forever" end,
        InCombatLockdown = function() return false end,
        UnitAffectingCombat = function() return false end,
        UnitStat = function(_, index) return 100 + index, 120 + index, 20, -1 end,
        UnitArmor = function() return 100, 900, 800, 100 end,
        UnitDefenseSkill = function() return 210, 5 end,
        UnitAttackPower = function() return 100, 10, -2 end,
        UnitRangedAttackPower = function() return 300, 20, -5 end,
        IsDualWielding = function() return false end,
        UnitDamage = function() return 10, 20, 0, 0, 1, -1, 1 end,
        UnitRangedDamage = function() return 2.3, 50, 90, 0, 0, 1 end,
        UnitAttackSpeed = function() return 2.6, nil, 2.3 end,
        GetCritChance = function() return 5.5 end,
        GetRangedCritChance = function() return 12.25 end,
        GetSpellCritChance = function() return 3 end,
        GetDodgeChance = function() return 6.5 end,
        GetParryChance = function() return 4 end,
        GetBlockChance = function() return 0 end,
        GetMeleeHaste = function() return 1 end,
        GetRangedHaste = function() return 2, 3 end,
        UnitSpellHaste = function() return 0 end,
        GetExpertise = function() return 1, 2, 3 end,
        GetArmorPenetration = function() return 0 end,
        GetSpellBonusHealing = function() return 7 end,
        GetSpellPenetration = function() return 0 end,
        GetManaRegen = function() return 4, 2 end,
        GetCombatRatingBonus = function(index) return index end,
        GetHitModifier = function() return 1 end,
        GetRangedHitModifier = function() return 2 end,
        GetSpellHitModifier = function() return 3 end,
        GetSpellBonusDamage = function(school) return school * 10 end,
        CR_HIT_MELEE = 6, CR_HIT_RANGED = 7, CR_HIT_SPELL = 8, MAX_SPELL_SCHOOLS = 7,
        LE_UNIT_STAT_STRENGTH = 1, LE_UNIT_STAT_AGILITY = 2, LE_UNIT_STAT_STAMINA = 3,
        LE_UNIT_STAT_INTELLECT = 4, LE_UNIT_STAT_SPIRIT = 5,
        C_Map = {
            GetBestMapForUnit = function() return 1446 end,
            GetMapInfo = function() return { mapID = 1446, name = "Tanaris", mapType = 3, parentMapID = 12 } end,
            GetPlayerMapPosition = function() return { x = 0.5, y = 0.25 } end,
        },
    }
    for key, value in pairs(overrides or {}) do apis[key] = value end
    return apis
end

local function render(apis)
    local text, section
    WithGlobals(apis, function()
        section = Addon.collectors.character(Addon)
        local out = Addon:NewWriter()
        Addon.formatters.character(Addon, section, out)
        text = out:Output()
    end)
    return text, section
end

local function has(text, needle)
    assert(string.find(text, needle, 1, true), "missing: " .. needle .. "\n" .. text)
end

-- Isolate played-time state and the saved variables for one test.
local function isolated(fn)
    local info, db, request, persist = Addon.playedInfo, Addon.db, Addon.playedRequest, Addon.playedPersist
    Addon.playedInfo, Addon.db, Addon.playedRequest, Addon.playedPersist = nil, { snapshots = {} }, nil, nil
    local ok, err = pcall(fn)
    Addon.playedInfo, Addon.db, Addon.playedRequest, Addon.playedPersist = info, db, request, persist
    if not ok then error(err, 0) end
end

Tests["collector.character.normal"] = function()
    isolated(function()
        local text = render(fullApis())
        has(text, "name: Yayo")
        has(text, "realm: Forever")
        has(text, "race: Orc (token Orc, id 2)")
        has(text, "class: Hunter (token HUNTER, id 3)")
        has(text, "sex (client code): 2")
        has(text, "faction: Horde (localized Horde)")
        has(text, "level: 42")
        has(text, "game locale: koKR")
        has(text, "xp: 1500 / 6000 (25.00%)")
        has(text, "xp to next level: 4500")
        has(text, "rested xp: 600 (10.00% of this level)")
        has(text, "resting: true")
        has(text, "money: 12g 34s 56c")
        has(text, "money (raw copper): 123456")
        has(text, "zone: Tanaris")
        has(text, "subzone: <empty string: none>")
        has(text, "map ID: 1446")
        has(text, "map name: Tanaris (type 3, parent map 12)")
        has(text, "map position: x=50.00 y=25.00")
        has(text, "bind location (hearthstone): Orgrimmar")
        has(text, "health: 2000")
        has(text, "primary power type: 0 (token MANA)")
        has(text, "primary power: 800")
        has(text, "primary power max: 1000")
        has(text, "guild: Guild | rank Officer (rank index 1")
        has(text, "in combat (lockdown): false")
        -- Every primary stat prints effective, unbuffed base (stat - posBuff - negBuff), posBuff, negBuff, raw stat.
        has(text, "strength: effective=121 base=82 posBuff=+20 negBuff=-1 (raw stat=101)")
        has(text, "agility: effective=122 base=83 posBuff=+20 negBuff=-1 (raw stat=102)")
        has(text, "stamina: effective=123")
        has(text, "intellect: effective=124")
        has(text, "spirit: effective=125")
        has(text, "armor: effective=900 baseline=100 real=800 bonus=100")
        has(text, "melee attack power: effective=108 base=100 posBuff=10 negBuff=-2")
        has(text, "ranged attack power: effective=315 base=300 posBuff=20 negBuff=-5")
        has(text, "ranged damage: 50-90, speed 2.30")
        has(text, "attack speed: mainhand=2.60 ranged=2.30")
        has(text, "crit melee: 5.50%")
        has(text, "crit ranged: 12.25%")
        has(text, "crit spell: 3.00%")
        has(text, "hit melee: 7.00% (rating bonus 6.00% + modifier 1.00%)")
        has(text, "hit ranged: 9.00% (rating bonus 7.00% + modifier 2.00%)")
        has(text, "hit spell: 11.00% (rating bonus 8.00% + modifier 3.00%)")
        has(text, "haste ranged: UI sum 5.00% / effective multiplicative 5.06% (base 2.00%, quiver 3.00%)")
        has(text, "expertise: mainhand=1.00% ranged=3.00%")
        has(text, "dodge: 6.50%")
        has(text, "spell power by school: school 2=20, school 3=30, school 4=40, school 5=50, school 6=60, school 7=70")
        has(text, "mana regen: base=4 casting=2 per sec (UI per 5s: 20 / casting 10)")
        assert(not string.find(text, "main stat", 1, true), "no main stat label may be printed")
    end)
end

Tests["collector.character.realm_fields_preserve_independent_states"] = function()
    -- Forever 1.60.1 returns "" for GetRealmName/GetNormalizedRealmName while UnitName("player") carries the realm.
    local text, section = render(fullApis({
        UnitName = function() return "Yayo", "Different Realm" end,
        GetRealmName = function() return "" end,
        GetNormalizedRealmName = function() return "" end,
    }))
    has(text, 'realm: Different Realm (from UnitName("player"); GetRealmName returned empty string)\n'
        .. "realm (normalized): <empty>\n")
    assert(section.id.realm.status == "empty" and section.id.realm.values[1] == "")
    assert(section.id.realmNormalized.status == "empty" and section.id.realmNormalized.values[1] == "")

    text = render(fullApis({
        UnitName = function() return "Yayo", "" end,
        GetRealmName = function() return "" end,
        GetNormalizedRealmName = function() return "" end,
    }))
    has(text, "realm: <empty>\nrealm (normalized): <empty>\n")

    text = render(fullApis({ GetRealmName = function() end, GetNormalizedRealmName = false }))
    has(text, "realm: <not_collected:")
    has(text, "realm (normalized): <unsupported:")

    text = render(fullApis({ GetRealmName = function() return FCE_SECRET end,
        GetNormalizedRealmName = function() return "NormalizedRealm" end }))
    has(text, "realm: <restricted:")
    has(text, "realm (normalized): NormalizedRealm\n")

    text = render(fullApis({ GetNormalizedRealmName = function() return false end }))
    has(text, "realm: Forever\n")
    has(text, "realm (normalized): <error:")
end

Tests["collector.character.empty_values"] = function()
    isolated(function()
        local text = render(fullApis({
            GetXPExhaustion = function() end,
            IsInGuild = function() return false end,
            GetGuildInfo = function() error("must not be called when not in a guild") end,
            UnitXPMax = function() return 0 end,
        }))
        has(text, "rested xp: <empty: nil return; the default XP bar treats this as no rested XP")
        has(text, "in guild: false")
        has(text, "guild: <empty: IsInGuild returned false [GetGuildInfo]>")
        has(text, "xp: 1500 / 0")
    end)
end

Tests["collector.character.missing_apis_are_unsupported"] = function()
    isolated(function()
        local text = render({})
        has(text, "name: <unsupported: function unavailable at runtime [UnitName]>")
        has(text, "strength: <unsupported")
        has(text, "ranged attack power: <unsupported")
        has(text, "map position: <not_collected: no map ID")
        has(text, "xp to next level: <not_collected")
        has(text, "hit melee: rating bonus <not_collected: constant CR_HIT_MELEE is not defined")
        has(text, "spell power by school: <not_collected: constant MAX_SPELL_SCHOOLS is not defined>")
        local counts = Addon:Tally(Addon.collectors.character(Addon))
        assert(counts.ok == 0 and counts.unsupported > 20, "unsupported APIs must be counted")
    end)
end

Tests["collector.character.restricted_value_keeps_other_stats"] = function()
    isolated(function()
        local text = render(fullApis({
            UnitHealth = function() return FCE_SECRET end,
            UnitStat = function(_, index)
                if index == 2 then return FCE_DENIED end
                return 10, 11, 0, 0
            end,
            GetRangedCritChance = function() return FCE_SECRET end,
        }))
        has(text, "health: <restricted: API returned a secret or inaccessible value [UnitHealth]>")
        has(text, "agility: <restricted")
        has(text, "crit ranged: <restricted")
        has(text, "strength: effective=11 base=10 posBuff=0 negBuff=0 (raw stat=10)")
        has(text, "crit melee: 5.50%")
        has(text, "armor: effective=900")
    end)
end

Tests["collector.character.nil_returns_stay_not_collected"] = function()
    isolated(function()
        local text = render(fullApis({
            UnitLevel = function() end,
            GetBindLocation = function() end,
            GetCritChance = function() end,
            GetGuildInfo = function() end,
            C_Map = {
                GetBestMapForUnit = function() return 1446 end,
                GetMapInfo = function() end,
                GetPlayerMapPosition = function() end,
            },
        }))
        has(text, "level: <not_collected: API returned no value; readiness/availability unresolved [UnitLevel]>")
        has(text, "bind location (hearthstone): <not_collected")
        has(text, "crit melee: <not_collected")
        has(text, "map position: <not_collected: no position returned (not available in this zone or instance)")
        has(text, "map name: <not_collected")
        has(text, "guild: <not_collected: IsInGuild is true but GetGuildInfo returned nothing")
        assert(not string.find(text, "crit melee: 0", 1, true))
    end)
end

Tests["collector.character.map_position_object_with_methods"] = function()
    isolated(function()
        local mixin = { x = 0.1, y = 0.9, GetXY = function(self) return self.x, self.y end }
        local text = render(fullApis({
            C_Map = {
                GetBestMapForUnit = function() return 1446 end,
                GetMapInfo = function() return { mapID = 1446, name = "Tanaris", mapType = 3, parentMapID = 12 } end,
                GetPlayerMapPosition = function() return mixin end,
            },
        }))
        has(text, "map position: x=10.00 y=90.00")
        -- Only GetXY (no plain fields) still works; a secret coordinate is restricted.
        local viaMethod = { GetXY = function() return 0.2, 0.3 end }
        text = render(fullApis({ C_Map = { GetBestMapForUnit = function() return 1 end,
            GetMapInfo = function() return nil end, GetPlayerMapPosition = function() return viaMethod end } }))
        has(text, "map position: x=20.00 y=30.00")
        text = render(fullApis({ C_Map = { GetBestMapForUnit = function() return 1 end,
            GetMapInfo = function() return nil end,
            GetPlayerMapPosition = function() return { x = FCE_SECRET, y = 0.5 } end } }))
        has(text, "map position: <restricted")
        text = render(fullApis({ C_Map = { GetBestMapForUnit = function() return 1 end,
            GetMapInfo = function() return nil end,
            GetPlayerMapPosition = function() error("boom") end } }))
        has(text, "map position: <error: ")
        has(text, "boom")
    end)
end

Tests["collector.character.stat_index_fallback"] = function()
    isolated(function()
        local seen = {}
        local text, section = render(fullApis({
            LE_UNIT_STAT_STRENGTH = false, LE_UNIT_STAT_AGILITY = false, LE_UNIT_STAT_STAMINA = false,
            LE_UNIT_STAT_INTELLECT = false, LE_UNIT_STAT_SPIRIT = false,
            UnitStat = function(_, index) seen[#seen + 1] = index return 1, 1, 0, 0 end,
        }))
        assert(table.concat(seen, ",") == "1,2,3,4,5", table.concat(seen, ","))
        has(text, "agility: effective=1 base=1 posBuff=0 negBuff=0 (raw stat=1)")
        assert(section.statIndex.agility.index == 2 and section.statIndex.agility.source == "UI stat list order")
    end)
end

Tests["collector.character.spell_power_compacts_only_confirmed_zero_and_uses_client_names"] = function()
    local text, section = render(fullApis({ GetSpellBonusDamage = function() return 0 end }))
    has(text, "spell power by school: 0 across all spell schools")
    assert(section.spellDamage[2].values[1] == 0 and section.spellDamage[7].values[1] == 0)

    text, section = render(fullApis({
        DAMAGE_SCHOOL2 = "신성",
        DAMAGE_SCHOOL3 = "화염",
        GetSpellBonusDamage = function(school)
            if school == 2 then return FCE_SECRET end
            if school == 3 then return 8 end
            return 0
        end,
    }))
    has(text, "신성=<restricted:")
    has(text, "화염=8")
    has(text, "school 7=0")
    assert(section.spellSchoolNames[2] == "신성")
    assert(not text:find("0 across all spell schools", 1, true))
end

Tests["collector.character.played_live_and_stale"] = function()
    isolated(function()
        local apis = fullApis()
        -- Nothing received yet and nothing stored.
        local text = render(apis)
        has(text, "played time: <not_collected: no snapshot stored yet>")
        has(text, "played: <not_collected: no TIME_PLAYED_MSG received this session")
        has(text, "played refresh: use /fce played or /played, then export again")
        -- A stored snapshot from an earlier session is printed as stale, never as live.
        WithGlobals({ GetServerTime = function() return 900 end }, function()
            assert(Addon:Persist("played", { total = 90061, level = 3600 }))
        end)
        text = render(apis)
        has(text, "played time: [stale snapshot captured")
        has(text, "played total: 1d 1h 1m 1s (90061 seconds)")
        assert(not string.find(text, "[live:", 1, true), text)
        -- Event this session: live, with age; the stale snapshot is no longer shown.
        WithGlobals({ GetServerTime = function() return 1000 end }, function()
            Addon.Dispatch(nil, "TIME_PLAYED_MSG", 7200, 600)
        end)
        assert(Addon.playedInfo.total == 7200 and Addon.playedInfo.level == 600)
        assert(Addon:Persisted("played").data.total == 7200)
        WithGlobals({ GetServerTime = function() return 1030 end }, function()
            text = render(apis)
        end)
        has(text, "played total: 0d 2h 0m 0s (7200 seconds) [live: TIME_PLAYED_MSG received this session, 30s ago]")
        has(text, "played this level: 0d 0h 10m 0s (600 seconds) [live")
        assert(not string.find(text, "stale", 1, true), text)
    end)
end

Tests["collector.character.played_event_rejects_bad_payload"] = function()
    isolated(function()
        Addon.Dispatch(nil, "TIME_PLAYED_MSG")
        Addon.Dispatch(nil, "TIME_PLAYED_MSG", "x", 1)
        Addon.Dispatch(nil, "TIME_PLAYED_MSG", 5, nil)
        Addon.Dispatch(nil, "TIME_PLAYED_MSG", FCE_SECRET, 1)
        assert(Addon.playedInfo == nil)
        assert(Addon:Persisted("played") == nil)
    end)
end

Tests["collector.character.played_persist_without_saved_variables"] = function()
    isolated(function()
        Addon.db = nil
        Addon.Dispatch(nil, "TIME_PLAYED_MSG", 100, 50)
        assert(Addon.playedInfo.total == 100, "live value is kept even when saving fails")
        assert(Addon.playedPersist == "saved variables not loaded", tostring(Addon.playedPersist))
        local text = render(fullApis())
        has(text, "played total: 0d 0h 1m 40s (100 seconds) [live")
        has(text, "played persist: <error: saved variables not loaded>")
    end)
end

Tests["collector.character.login_and_collection_do_not_request_played_time"] = function()
    isolated(function()
        local calls = 0
        WithGlobals({ RequestTimePlayed = function() calls = calls + 1 end }, function()
            Addon.Dispatch(nil, "PLAYER_LOGIN")
            render(fullApis())
            assert(calls == 0, "played time should only be requested on demand")
        end)
        assert(Addon.playedRequest == nil)
    end)
end

Tests["collector.character.played_request_failure_preserves_saved_snapshot"] = function()
    isolated(function()
        assert(Addon:Persist("played", { total = 3600, level = 300 }))
        WithGlobals({ RequestTimePlayed = false }, function()
            assert(not Addon:RequestPlayedTime())
            has(render(fullApis()), "played request: unavailable: RequestTimePlayed missing")
        end)
        WithGlobals({ RequestTimePlayed = function() error("request rejected") end }, function()
            assert(not Addon:RequestPlayedTime())
            local text = render(fullApis())
            has(text, "played request: failed:")
            has(text, "request rejected")
            has(text, "played time: [stale snapshot captured")
            has(text, "played total: 0d 1h 0m 0s (3600 seconds)")
        end)
    end)
end

Tests["collector.character.in_combat_note"] = function()
    isolated(function()
        local text = render(fullApis({ InCombatLockdown = function() return true end }))
        has(text, "in combat (lockdown): true")
        has(text, "note: in combat, so secret-value restrictions may hide stats below")
    end)
end

Tests["collector.character.forever_unit_stat_posbuff_and_ranged_haste"] = function()
    isolated(function()
        -- Live Forever 1.60.1 Hunter fixture: Agility = (62, 62, 10, 0), GetRangedHaste = (15, 10).
        local text = render(fullApis({
            UnitStat = function(_, index)
                if index == 2 then return 62, 62, 10, 0 end
                return 36, 36, 3, 0
            end,
            GetRangedHaste = function() return 15, 10 end,
        }))
        has(text, "agility: effective=62 base=52 posBuff=+10 negBuff=0 (raw stat=62)")
        has(text, "haste ranged: UI sum 25.00% / effective multiplicative 26.50% (base 15.00%, quiver 10.00%)")
    end)
end

Tests["collector.character.offhand_only_when_dual_wielding_is_verified"] = function()
    local function capture(dual)
        return render(fullApis({ IsDualWielding = dual, UnitDamage = function() return 4, 8, 53, 74, 0, 0, 1 end }))
    end
    local known, section = capture(function() return false end)
    assert(not string.find(known, "offhand 53-74", 1, true))
    assert(section.stats.meleeDamage.values[3] == 53, "raw tuple remains in diagnostics")
    has(capture(function() return true end), "offhand 53-74")
    local unknown = capture(false)
    has(unknown, "off-hand applicability: <unsupported")
    assert(not string.find(unknown, "offhand 53-74", 1, true))
end

Tests["collector.character.totals_beyond_a_32_bit_integer_are_printed"] = function()
    -- The client's %d raises "integer overflow" above 2^31 - 1; Lua 5.1 here would print it either way.
    local format = string.format
    local strict = function(pattern, ...)
        for index = 1, select("#", ...) do
            local value = select(index, ...)
            assert(not (pattern:find("%%d") and type(value) == "number" and value > 2147483647), "integer overflow")
        end
        return format(pattern, ...)
    end
    WithGlobals({ UnitXP = function() return 1000 end, UnitXPMax = function() return 3000000000 end }, function()
        string.format = strict
        local ok, err = pcall(function()
            local section = Addon.collectors.character(Addon)
            local out = Addon:NewWriter()
            Addon.formatters.character(Addon, section, out)
            assert(out:Output():find("xp: 1000 / 3000000000 (", 1, true), out:Output())
        end)
        string.format = format
        assert(ok, err)
    end)
end
