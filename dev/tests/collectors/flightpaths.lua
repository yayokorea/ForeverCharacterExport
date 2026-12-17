-- Mocked contract tests for the flightpaths collector (not a WoW runtime).
local Addon = AddonUnderTest

local function has(text, needle)
    assert(string.find(text, needle, 1, true), "missing '" .. needle .. "' in:\n" .. text)
end

local function hasNot(text, needle)
    assert(not string.find(text, needle, 1, true), "unexpected '" .. needle .. "' in:\n" .. text)
end

local function run()
    local section = Addon.collectors.flightpaths(Addon)
    local out = Addon:NewWriter()
    Addon.formatters.flightpaths(Addon, section, out)
    return out:Output(), section
end

local FLIGHT_ENUMS = {
    FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 },
    FlightPathFaction = { Neutral = 0, Horde = 1, Alliance = 2 },
}

-- Each test gets private character and account settings and a cleared "latest attempt" state.
local function withDb(fn)
    local savedDb, savedAccountDb = Addon.db, Addon.accountDB
    local db = { snapshots = {}, minimap = {} }
    Addon:InitializeSettings(db, {}, false)
    -- one successful capture clears the collector's session-only failure note left by an earlier test
    WithGlobals({ Enum = FLIGHT_ENUMS, GetTaxiMapID = function() return 1 end, C_TaxiMap = {
        GetAllTaxiNodes = function() return { { nodeID = 1, name = "x", state = 0 } } end,
        GetTaxiNodesForMap = function() return {} end,
    } }, function() Addon.Dispatch(nil, "TAXIMAP_OPENED", 1) end)
    db.snapshots.flightpaths = nil
    local ok, err = pcall(fn)
    Addon.db, Addon.accountDB = savedDb, savedAccountDb
    if not ok then error(err, 0) end
end

-- position is a mixin-like table with a method, as the real vector2 is; it must not break the capture.
local function position() return { x = 0.5, y = 0.5, GetXY = function() return 0.5, 0.5 end } end

local function taxi(mapID, all, forMap)
    return {
        GetAllTaxiNodes = function(id)
            assert(id == mapID, "wrong map id")
            return all
        end,
        GetTaxiNodesForMap = function(id)
            assert(id == mapID, "wrong map id")
            return forMap
        end,
    }
end

local function capture(globals, ...)
    local merged = { Enum = FLIGHT_ENUMS }
    for key, value in pairs(globals) do merged[key] = value end
    local args, count = { ... }, select("#", ...)
    WithGlobals(merged, function() Addon.Dispatch(nil, "TAXIMAP_OPENED", unpack(args, 1, count)) end)
end

local function eastern()
    return taxi(1415, {
        { nodeID = 10, name = "Stormwind, Elwynn", state = 0, position = position(), slotIndex = 1,
          isMapLayerTransition = false },
        { nodeID = 11, name = "Ironforge, Dun Morogh", state = 1, position = position(), slotIndex = 2,
          isMapLayerTransition = false },
        { nodeID = 12, name = "Far Away", state = 2, position = position(), slotIndex = 3,
          isMapLayerTransition = false },
        { nodeID = 99, name = "Layer Hop", state = 1, position = position(), slotIndex = 4,
          isMapLayerTransition = true },
    }, {
        { nodeID = 10, name = "Stormwind, Elwynn", faction = 2, isUndiscovered = false, position = position() },
        { nodeID = 11, name = "Ironforge, Dun Morogh", faction = 2, isUndiscovered = false, position = position() },
        { nodeID = 12, name = "Far Away", faction = 0, isUndiscovered = false, position = position() },
        { nodeID = 13, name = "Darkshire", faction = 2, isUndiscovered = true, position = position() },
        { nodeID = 14, name = "Orgrimmar", faction = 1, isUndiscovered = true, position = position() },
        { nodeID = 99, name = "Layer Hop", faction = 0, isUndiscovered = true },
    })
end

Tests["collector.flightpaths.none_stored"] = function()
    withDb(function()
        local text, section = run()
        has(text, "<not_collected: no snapshot stored yet; open a flight master map once>")
        assert(section.snapshot.status == "not_collected")
        local counts = Addon:Tally(section)
        assert(counts.not_collected == 1)
    end)
end

Tests["collector.flightpaths.event_stores_and_formats"] = function()
    withDb(function()
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = eastern(),
            C_Map = { GetMapInfo = function() return { mapID = 1415, name = "Eastern Kingdoms" } end } }, 1)
        local entry = Addon:Persisted("flightpaths")
        assert(entry and #entry.data.maps == 1, "snapshot was not stored")
        local text = run()
        has(text, "[stale snapshot captured ")
        has(text, "### Eastern Kingdoms (taxi mapID 1415), captured ")
        has(text, "#### Node faction: alliance\nknown flight points: unknown (2 verified)\n"
            .. "not yet discovered: unknown (1 verified)")
        has(text, "- Stormwind, Elwynn (10) [discovery: discovered; captured flight master reachability: current]")
        has(text, "- Ironforge, Dun Morogh (11) [discovery: discovered; captured flight master reachability: reachable]")
        has(text, "- Far Away (12) [discovery: unknown; captured flight master reachability: unreachable]")
        has(text, "- Darkshire (13) [discovery: undiscovered; captured flight master reachability: not listed at captured flight master]")
        has(text, "#### Node faction: horde\nknown flight points: unknown\nnot yet discovered: unknown (1 verified)")
        has(text, "isUndiscovered=false does not confirm discovery in Forever")
        hasNot(text, "trainer reachability")
        hasNot(text, "Layer Hop")
        hasNot(text, "latest flight master map open")
        local map = entry.data.maps[1]
        assert(map.taxi.nodes[4].isMapLayerTransition and map.forMap.nodes[6].nodeID == 99)
        assert(map.taxi.nodes[1].position == nil and map.taxi.nodes[1].slotIndex == 1)
    end)
end

Tests["collector.flightpaths.second_continent_keeps_first"] = function()
    withDb(function()
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = eastern(),
            C_Map = { GetMapInfo = function() return { name = "Eastern Kingdoms" } end } })
        local kalimdor = taxi(1414, {
            { nodeID = 10, name = "Orgrimmar, Durotar", state = 0, isMapLayerTransition = false },
        }, {
            { nodeID = 10, name = "Orgrimmar, Durotar", faction = 1, isUndiscovered = false },
        })
        capture({ GetTaxiMapID = function() return 1414 end, C_TaxiMap = kalimdor,
            C_Map = { GetMapInfo = function() return { name = "Kalimdor" } end } }, 1)
        -- same continent again replaces its own record only
        capture({ GetTaxiMapID = function() return 1414 end, C_TaxiMap = kalimdor,
            C_Map = { GetMapInfo = function() return { name = "Kalimdor" } end } }, 1)
        local maps = Addon:Persisted("flightpaths").data.maps
        assert(#maps == 2, "expected 2 maps, got " .. #maps)
        local text = run()
        has(text, "### Eastern Kingdoms (taxi mapID 1415)")
        has(text, "### Kalimdor (taxi mapID 1414)")
        has(text, "- Orgrimmar, Durotar (10) [discovery: discovered; captured flight master reachability: current]")
    end)
end

Tests["collector.flightpaths.event_without_payload"] = function()
    withDb(function()
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = eastern() })
        local map = Addon:Persisted("flightpaths").data.maps[1]
        assert(map.mapName == nil and map.system == nil)
        local text = run()
        has(text, "### unnamed map (taxi mapID 1415)")
    end)
end

Tests["collector.flightpaths.unsupported_taxi_api"] = function()
    withDb(function()
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = false }, 1)
        assert(Addon:Persisted("flightpaths") == nil)
        local text, section = run()
        has(text, "<not_collected: no snapshot stored yet; open a flight master map once>")
        has(text, "did not store a snapshot: <unsupported: function unavailable at runtime [C_TaxiMap.GetAllTaxiNodes]>")
        assert(section.lastAttempt.status == "unsupported")
    end)
end

Tests["collector.flightpaths.missing_map_id_is_not_guessed"] = function()
    withDb(function()
        capture({ GetTaxiMapID = false, C_TaxiMap = eastern() }, 1)
        assert(Addon:Persisted("flightpaths") == nil)
        local text = run()
        has(text, "did not store a snapshot: <unsupported: function unavailable at runtime [GetTaxiMapID]>")
        capture({ GetTaxiMapID = function() end, C_TaxiMap = eastern() }, 1)
        assert(Addon:Persisted("flightpaths") == nil)
        has(run(), "<not_collected: API returned no value")
    end)
end

Tests["collector.flightpaths.restricted_nodes_not_stored"] = function()
    withDb(function()
        local secret = taxi(1415, { { nodeID = 10, name = FCE_SECRET, state = 0 } }, {})
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = secret }, 1)
        assert(Addon:Persisted("flightpaths") == nil)
        has(run(), "did not store a snapshot: <restricted")
    end)
end

Tests["collector.flightpaths.empty_node_list_not_stored"] = function()
    withDb(function()
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = taxi(1415, {}, {}) }, 1)
        assert(Addon:Persisted("flightpaths") == nil)
        local text, section = run()
        has(text, "<empty: GetAllTaxiNodes returned 0 nodes")
        assert(section.lastAttempt.status == "empty")
    end)
end

Tests["collector.flightpaths.discovery_failure_keeps_reachability"] = function()
    withDb(function()
        local api = eastern()
        api.GetTaxiNodesForMap = function() error("boom") end
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = api }, 1)
        local text = run()
        has(text, "known flight points: unknown (2–3 among listed points)")
        has(text, "- Stormwind, Elwynn (10) [discovery: discovered; captured flight master reachability: current]")
        has(text, "Discovery coverage: reduced scope (<error: ")
        has(text, "not yet discovered: unknown (0–1 among listed points)")
    end)
end

Tests["collector.flightpaths.no_saved_variables"] = function()
    local savedDb = Addon.db
    Addon.db = nil
    local ok, err = pcall(function()
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = eastern() }, 1)
        local text = run()
        has(text, "snapshot not stored: saved variables not loaded")
    end)
    Addon.db = savedDb
    if not ok then error(err, 0) end
end

Tests["collector.flightpaths.enum_missing_keeps_numeric_state"] = function()
    withDb(function()
        capture({ Enum = {}, GetTaxiMapID = function() return 1415 end, C_TaxiMap = eastern() }, 1)
        local text = run()
        has(text, "- Stormwind, Elwynn (10) [discovery: discovered; captured flight master reachability: state=0]")
    end)
end

Tests["collector.flightpaths.missing_or_conflicting_discovery_gives_range"] = function()
    withDb(function()
        local api = taxi(1415, {
            { nodeID = 10, name = "Missing flag", state = 2 },
            { nodeID = 11, name = "Conflicting flags", state = 2 },
            { nodeID = 11, name = "Duplicate trainer row", state = 2 },
            { nodeID = 12, name = "Current point", state = 0 },
            { nodeID = 13, name = "Verified discovered", state = 2 },
        }, {
            { nodeID = 10, faction = 2, isUndiscovered = 0 },
            { nodeID = 11, faction = 2, isUndiscovered = false },
            { nodeID = 11, faction = 2, isUndiscovered = true },
            { nodeID = 12, faction = 2, isUndiscovered = true },
            { nodeID = 13, faction = 2, isUndiscovered = false },
            { nodeID = 14, name = "Absent flag", faction = 2 },
        })
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = api })
        local text, section = run()
        has(text, "known flight points: unknown (0–5 among listed points)")
        has(text, "not yet discovered: unknown (0–5 among listed points)")
        has(text, "- Conflicting flags (11) [discovery: unknown; captured flight master reachability: unreachable]")
        has(text, "- Current point (12) [discovery: unknown; captured flight master reachability: current]")
        has(text, "- Verified discovered (13) [discovery: unknown; captured flight master reachability: unreachable]")
        has(text, "- Absent flag (14) [discovery: unknown; captured flight master reachability: not listed at captured flight master]")
        hasNot(text, "Duplicate trainer row")
        assert(section.snapshot.data.maps[1].forMap.nodes[1].isUndiscovered == 0)
    end)
end

Tests["collector.flightpaths.internal_ids_excluded_across_sources"] = function()
    withDb(function()
        local api = taxi(1415, {
            { nodeID = 10, name = "Ordinary-looking placeholder", state = 2 },
            { nodeID = 11, name = "zzOLDTrainer", state = 1 },
            { nodeID = 12, name = "Old Town, Stormwind", state = 1 },
        }, {
            { nodeID = 10, name = "zzOLD - placeholder", faction = 2, isUndiscovered = true },
            { nodeID = 11, name = "Other placeholder", faction = 2, isUndiscovered = false },
            { nodeID = 12, name = "Old Town, Stormwind", faction = 2, isUndiscovered = false },
        })
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = api })
        local text, section = run()
        has(text, "known flight points: 1\nnot yet discovered: 0")
        has(text, "Old Town, Stormwind")
        hasNot(text, "placeholder")
        hasNot(text, "zzOLD")
        local map = section.snapshot.data.maps[1]
        assert(map.taxi.nodes[2].name == "zzOLDTrainer")
        assert(map.forMap.nodes[1].name == "zzOLD - placeholder")
    end)
end

Tests["collector.flightpaths.same_map_keeps_character_factions_separate"] = function()
    withDb(function()
        for _, faction in ipairs({ "Alliance", "Horde", "Horde" }) do
            local api = taxi(1415, {
                { nodeID = 10, name = faction .. " capture", state = 2 },
            }, { { nodeID = 10, faction = faction == "Horde" and 1 or 2, isUndiscovered = false } })
            capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = api,
                UnitFactionGroup = function(unit) assert(unit == "player"); return faction, "localized" end })
        end
        local text, section = run()
        assert(#section.snapshot.data.maps == 2)
        has(text, "Character faction at capture: alliance\n#### Node faction: alliance")
        has(text, "Character faction at capture: horde\n#### Node faction: horde")
        hasNot(text, "localized")
    end)
end

Tests["collector.flightpaths.legacy_totals_untrusted_and_saved_rows_deduplicated"] = function()
    withDb(function()
        Addon:Persist("flightpaths", { maps = {
            { mapID = 1415, mapName = "Superseded", capturedAt = 100 },
            { mapID = 1415, mapName = "Legacy", capturedAt = 200, discoveredOnMap = 399, known = 400,
                nodes = {
                    { nodeID = 1, name = "Legacy unreachable", state = 2, stateName = "unreachable" },
                    { nodeID = 1, name = "Duplicate" },
                    { nodeID = 2, name = "zzOLD Legacy", state = 2 },
                    { nodeID = 4, name = "Legacy transition", isMapLayerTransition = true },
                },
                undiscovered = {
                    { nodeID = 2, name = "Legacy hidden", faction = 2 },
                    { nodeID = 3, name = "Legacy undiscovered", faction = 2 },
                    { nodeID = 3, name = "Duplicate", faction = 2 },
                },
            },
        } })
        local text, section = run()
        has(text, "### Legacy (taxi mapID 1415)")
        has(text, "known flight points: unknown (0–1 among listed points)")
        has(text, "- Legacy unreachable (1) [discovery: unknown; captured flight master reachability: unreachable]")
        has(text, "not yet discovered: unknown (1 verified)")
        has(text, "legacy snapshot lacks full per-node discovery evidence")
        assert(section.snapshot.data.maps[2].known == 400)
        for _, excluded in ipairs({ "Superseded", "399", "400", "Duplicate", "zzOLD", "Legacy hidden",
            "Legacy transition" }) do
            hasNot(text, excluded)
        end
    end)
end

Tests["collector.flightpaths.restricted_discovery_keeps_safe_trainer_data"] = function()
    withDb(function()
        local api = taxi(1415, { { nodeID = 10, name = "Trainer point", state = 2 } },
            { { nodeID = 10, isUndiscovered = FCE_SECRET } })
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = api }, FCE_SECRET)
        local text, section = run()
        has(text, "Discovery coverage: reduced scope (<restricted:")
        has(text, "Trainer point (10) [discovery: unknown; captured flight master reachability: unreachable]")
        local map = section.snapshot.data.maps[1]
        assert(map.forMap.status == "restricted" and map.forMap.nodes == nil and map.system == nil)
    end)
end

Tests["collector.flightpaths.discovery_source_empty_unavailable_or_missing"] = function()
    withDb(function()
        for _, expected in ipairs({ "empty", "not_collected", "unsupported" }) do
            local api = taxi(1415, { { nodeID = 10, name = "Trainer point", state = 2 } }, nil)
            if expected == "empty" then api.GetTaxiNodesForMap = function() return {} end end
            if expected == "unsupported" then api.GetTaxiNodesForMap = nil end
            capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = api })
            local text, section = run()
            has(text, "not yet discovered: unknown (0–1 among listed points)")
            has(text, "Discovery coverage: reduced scope (<" .. expected .. ": ")
            assert(section.snapshot.data.maps[1].forMap.status == expected)
        end
    end)
end

Tests["collector.flightpaths.empty_trainer_list_keeps_map_only_discovery_unconfirmed"] = function()
    withDb(function()
        local api = taxi(1415, {}, { { nodeID = 10, name = "Map-only point", faction = 0, isUndiscovered = false } })
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = api })
        local text, section = run()
        has(text, "known flight points: unknown (0–1 among listed points)")
        has(text, "not yet discovered: unknown (0–1 among listed points)")
        has(text, "Map-only point (10) [discovery: unknown; captured flight master reachability: unknown]")
        assert(section.snapshot.data.maps[1].taxi.status == "empty")
    end)
end

Tests["collector.flightpaths.forever_all_false_undiscovered_and_mixed_ages"] = function()
    withDb(function()
        -- Forever 1.60.1 returns isUndiscovered=false for all nodes (same-faction unreachable + enemy faction).
        local ek = taxi(1463, {
            { nodeID = 2, name = "Lakeshire", state = 0, slotIndex = 1 },
            { nodeID = 4, name = "Stormwind", state = 1, slotIndex = 2 },
            { nodeID = 7, name = "Menethil Harbor", state = 2, slotIndex = 3 },
        }, {
            { nodeID = 2, name = "Lakeshire", faction = 2, isUndiscovered = false },
            { nodeID = 4, name = "Stormwind", faction = 2, isUndiscovered = false },
            { nodeID = 7, name = "Menethil Harbor", faction = 2, isUndiscovered = false },
            { nodeID = 20, name = "Grom'gol", faction = 1, isUndiscovered = false },
        })
        local kal = taxi(1414, {
            { nodeID = 30, name = "Auberdine", state = 0, slotIndex = 1 },
        }, {
            { nodeID = 30, name = "Auberdine", faction = 2, isUndiscovered = false },
        })
        WithGlobals({ GetServerTime = function() return 1000000 end }, function()
            capture({ GetTaxiMapID = function() return 1414 end, C_TaxiMap = kal,
                C_Map = { GetMapInfo = function() return { name = "Kalimdor" } end } })
        end)
        WithGlobals({ GetServerTime = function() return 2500000 end }, function()
            capture({ GetTaxiMapID = function() return 1463 end, C_TaxiMap = ek,
                C_Map = { GetMapInfo = function() return { name = "Eastern Kingdoms" } end },
                TaxiNodeGetType = function(slot)
                    if slot == 1 then return "CURRENT" end
                    if slot == 2 then return "REACHABLE" end
                    return "DISTANT"
                end })
        end)
        WithGlobals({ GetServerTime = function() return 2651200 end }, function()
            local text = run()
            has(text, "captured map ages: 42h ago to 19d ago across 2 maps")
            has(text, "- Lakeshire (2) [discovery: discovered; captured flight master reachability: current; taxi type: CURRENT]")
            has(text, "- Stormwind (4) [discovery: discovered; captured flight master reachability: reachable; taxi type: REACHABLE]")
            has(text, "- Menethil Harbor (7) [discovery: unknown; captured flight master reachability: unreachable; taxi type: DISTANT]")
            has(text, "- Grom'gol (20) [discovery: unknown; captured flight master reachability: not listed at captured flight master]")
            has(text, "#### Node faction: horde\nknown flight points: unknown (0–1 among listed points)")
            hasNot(text, "Grom'gol (20) [discovery: discovered")
        end)
    end)
end

Tests["collector.flightpaths.failed_or_disabled_capture_keeps_snapshot"] = function()
    withDb(function()
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = eastern() })
        local before = Addon:Persisted("flightpaths")
        capture({ GetTaxiMapID = function() return 1415 end, C_TaxiMap = taxi(1415, { [2] = {} }, {}) })
        local text, section = run()
        has(text, "[stale snapshot captured ")
        has(text, "<error: node list is not a dense array [C_TaxiMap.GetAllTaxiNodes]>")
        assert(section.snapshot == before)
        assert(Addon:SetSectionEnabled("flightpaths", false))
        local called = false
        capture({ GetTaxiMapID = function() called = true; return 1415 end, C_TaxiMap = eastern() })
        assert(called and Addon:Persisted("flightpaths") ~= before)
        assert(Addon:Collect().sections.flightpaths.disabled)
    end)
end

Tests["collector.flightpaths.independent_sources_keep_own_age_even_when_export_off"] = function()
    withDb(function()
        local mapID = 1415
        local function visit(at, source)
            WithGlobals({ GetServerTime = function() return at end }, function()
                capture({ GetTaxiMapID = function() return mapID end, C_TaxiMap = source })
            end)
        end
        assert(Addon:SetSectionEnabled("flightpaths", false))
        visit(100, taxi(mapID, {{ nodeID = 5, name = "First stop", state = 0 }},
            {{ nodeID = 5, faction = 2, isUndiscovered = false }}))
        local failedTaxi = taxi(mapID, nil, {{ nodeID = 6, name = "New map-only", faction = 2, isUndiscovered = true }})
        failedTaxi.GetAllTaxiNodes = function() return FCE_SECRET end
        visit(200, failedTaxi)
        local text, section = run()
        local map = section.snapshot.data.maps[1]
        assert(section.partialCoverage and map.sourceIssues.taxi.status == "restricted")
        assert(map.taxi.capturedAt == 100 and map.forMap.capturedAt == 200)
        has(text, "Flight master reachability: older observation retained")
        has(text, "First stop"); has(text, "New map-only")
        visit(300, taxi(mapID, {{ nodeID = 7, name = "Third stop", state = 0 }}, {}))
        text, section = run(); map = section.snapshot.data.maps[1]
        assert(map.sourceIssues.forMap.status == "empty" and map.sourceIssues.taxi == nil)
        assert(map.taxi.capturedAt == 300 and map.forMap.capturedAt == 200)
        hasNot(text, "First stop"); has(text, "New map-only"); has(text, "Third stop")
        local saved = section.snapshot
        local calls = 0
        local function forbidden() calls = calls + 1; error("no visit") end
        WithGlobals({ GetTaxiMapID = forbidden, C_TaxiMap = {
            GetAllTaxiNodes = forbidden, GetTaxiNodesForMap = forbidden } }, function()
            Addon.Dispatch(nil, "TAXIMAP_CLOSED")
            assert(Addon:SetSectionEnabled("flightpaths", true))
            local report = Addon:Collect(); assert(report.sections.flightpaths.snapshot == saved)
        end)
        assert(calls == 0)
    end)
end
