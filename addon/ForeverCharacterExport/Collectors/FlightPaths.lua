-- luacheck: read globals C_TaxiMap TaxiNodeGetType
local _, Addon = ...

-- Evidence (references/upstream-71139/Interface/AddOns/):
--  * TAXIMAP_OPENED (payload: system) and TAXIMAP_CLOSED: TaxiMapDocumentation.lua:62-82. The flight master map is
--    the only time the node list is readable, so the nodes are snapshotted on this event and persisted.
--  * GetTaxiMapID() -> uiMapID of the open taxi map: Blizzard_FlightMap/Blizzard_FlightMap.lua:87 (UI code only;
--    no generated declaration), so it is Probed and a non-ok result aborts the capture with a visible state.
--  * C_TaxiMap.GetAllTaxiNodes(uiMapID) -> TaxiNodeInfo[] (nodeID, name, state, slotIndex, isMapLayerTransition):
--    TaxiMapDocumentation.lua:10-25,128-142; used by FM_FlightPathDataProvider.lua:34.
--  * C_TaxiMap.GetTaxiNodesForMap(uiMapID) -> MapTaxiNodeInfo[] (nodeID, name, faction, isUndiscovered):
--    TaxiMapDocumentation.lua:26-41,114-126. In Forever 1.60.1 (build 71139), GetTaxiNodesForMap returns
--    isUndiscovered=false for all nodes (including undiscovered same-faction and opposite-faction points), so
--    isUndiscovered=false alone must never be treated as confirmed discovery; only state Current(0)/Reachable(1)
--    from GetAllTaxiNodes confirms a discovered flight point, while state Unreachable(2) stays unconfirmed.
--  * TaxiNodeGetType(slotIndex) -> "CURRENT"/"REACHABLE"/"DISTANT"/"UNREACHABLE"/"NONE":
--    Blizzard_UIPanels_Game/Shared/TaxiFrame.lua:14-32,66. Captured opportunistically as plain text when available.
--  * Enum.FlightPathState {Current=0, Reachable=1, Unreachable=2}: TaxiMapDocumentation.lua:100-112; used by
--    FM_FlightPathDataProvider.lua:121,247. Map-layer transition nodes are not real flight paths
--    (FM_FlightPathDataProvider.lua:37) and are left out of every count.
--  * C_Map.GetMapInfo(uiMapID) -> {mapID, name, ...} or nothing: MapDocumentation.lua:312-326,696-706.
--  * UnitFactionGroup("player") -> factionGroupTag, localized: UnitDocumentation.lua:1207-1222.
--  * Projection under access guards keeps scalar diagnostics without copying vector2 mixins through Probe.

local NODE_CAP = 500
local lastAttempt -- session only: why the latest TAXIMAP_OPENED did not produce a snapshot

local function guards()
    return type(issecretvalue) == "function" and type(canaccessvalue) == "function"
end

local function accessible(value)
    return not issecretvalue(value) and canaccessvalue(value)
end

local function validID(id)
    return type(id) == "number" and id > 0 and id < math.huge and id % 1 == 0
end

local TAXI_FIELDS = { "nodeID", "name", "state", "isMapLayerTransition", "slotIndex" }
local MAP_FIELDS = { "nodeID", "name", "faction", "isUndiscovered" }
local FACTIONS = { [0] = "neutral", [1] = "horde", [2] = "alliance" }

-- Returns { status = "ok", api = ..., nodes = { scalar-only tables } } or a failure State carrying .api.
local function readNodes(name, fields, mapID)
    local api = "C_TaxiMap." .. name
    local function fail(status, reason)
        local state = Addon:State(status, reason)
        state.api = api
        return state
    end
    local fn = type(C_TaxiMap) == "table" and C_TaxiMap[name] or nil
    if type(fn) ~= "function" then
        return fail("unsupported", "function unavailable at runtime")
    end
    if not guards() then
        return fail("not_collected", "access guards unavailable; value not read")
    end
    local ok, list = pcall(fn, mapID)
    if not ok then
        local state = Addon:Failure(list)
        state.api = api
        return state
    end
    if not accessible(list) then
        return fail("restricted", "API returned a secret or inaccessible value")
    end
    if list == nil then
        return fail("not_collected", "API returned no value; readiness/availability unresolved")
    end
    if type(list) ~= "table" then
        return fail("error", "unexpected return type " .. type(list))
    end
    local nodes, count, lastIndex = {}, 0, 0
    for index, node in pairs(list) do
        if not accessible(index) then return fail("restricted", "node list key is secret or inaccessible") end
        if not validID(index) then return fail("error", "node list is not an array") end
        if not accessible(node) then
            return fail("restricted", "node " .. index .. " is secret or inaccessible")
        end
        if index > NODE_CAP then
            return fail("error", "node list exceeds index limit " .. NODE_CAP)
        end
        if type(node) ~= "table" then
            return fail("error", "node " .. index .. " is not a table")
        end
        local item = {}
        for _, field in ipairs(fields) do
            local value = node[field]
            if not accessible(value) then
                return fail("restricted", "node " .. index .. " field " .. field .. " is secret or inaccessible")
            end
            local kind = type(value)
            if kind == "string" or kind == "number" or kind == "boolean" then item[field] = value end
        end
        nodes[index] = item
        count = count + 1
        lastIndex = math.max(index, lastIndex)
    end
    if count == 0 then
        local result = fail("empty", name .. " returned 0 nodes")
        result.nodes = nodes
        return result
    end
    if count ~= lastIndex then return fail("error", "node list is not a dense array") end
    for index, node in ipairs(nodes) do
        if not validID(node.nodeID) then return fail("error", "node " .. index .. " has an invalid nodeID") end
    end
    return { status = "ok", api = api, nodes = nodes }
end

local function enumName(enumTable, value)
    if type(enumTable) ~= "table" or type(value) ~= "number" then return nil end
    for key, candidate in pairs(enumTable) do
        if candidate == value and type(key) == "string" then return string.lower(key) end
    end
end

local function describeFailure(result)
    return Addon:Describe(result) or "<not_collected: unknown>"
end

-- A historical point can have an ordinary display name. Only the explicit zzOLD marker confirms an internal row.
local function isInternal(name)
    return type(name) == "string" and name:lower():match("^%s*zzold") ~= nil
end

local function mergeEvidence(saved, value)
    if saved == nil then return value end
    if value == nil or saved == value then return saved end
    return "conflict" -- conflicting observations, kept unknown even when a later duplicate matches one of them
end

local function joinNodes(map)
    local joined, byID, unidentified, untrustedMapFalse = {}, {}, false, false
    local function add(rows, discoverySource, legacy)
        for _, row in ipairs(type(rows) == "table" and rows or {}) do
            if type(row) ~= "table" or not validID(row.nodeID) then
                unidentified = true
            else
                local id = row.nodeID
                local node = byID[id]
                if not node then
                    node = { nodeID = id }
                    byID[id] = node
                    joined[#joined + 1] = node
                end
                if type(row.name) == "string" and row.name ~= "" then node.name = node.name or row.name end
                node.excluded = node.excluded or row.isMapLayerTransition == true or isInternal(row.name)
                if discoverySource then
                    if type(row.faction) == "number" then node.faction = mergeEvidence(node.faction, row.faction) end
                    local rawDiscovery = "unknown"
                    if legacy or row.isUndiscovered == true then
                        rawDiscovery = "undiscovered"
                    elseif row.isUndiscovered == false then
                        rawDiscovery = "map_false"
                    end
                    node.mapDiscovery = mergeEvidence(node.mapDiscovery, rawDiscovery)
                else
                    node.listedAtMaster = true
                    if type(row.state) == "number" then
                        node.state = mergeEvidence(node.state, row.state)
                        if type(row.stateName) == "string" then node.stateName = row.stateName end
                    end
                    if type(row.taxiType) == "string" and row.taxiType ~= "" then
                        node.taxiType = mergeEvidence(node.taxiType, row.taxiType)
                    end
                end
            end
        end
    end

    if map.taxi and map.forMap then
        add(map.taxi.nodes, false)
        add(map.forMap.nodes, true, map.forMap.legacyUndiscovered)
    else
        -- Old snapshots kept explicit undiscovered rows, but discarded per-ID evidence for discovered points.
        add(map.nodes, false)
        add(map.undiscovered, true, true)
    end

    for _, node in ipairs(joined) do
        if node.mapDiscovery == "conflict" then
            node.discovery = "unknown"
        elseif node.state == 0 or node.state == 1 then
            -- A current/reachable point confirms discovery unless map data explicitly contradicts it.
            if node.mapDiscovery == "undiscovered" then
                node.discovery = "unknown"
            else
                node.discovery = "discovered"
            end
        elseif node.mapDiscovery == "undiscovered" then
            node.discovery = "undiscovered"
        else
            node.discovery = "unknown"
            if not node.excluded and node.mapDiscovery == "map_false" then
                untrustedMapFalse = true
            end
        end
    end
    return joined, unidentified, untrustedMapFalse
end

local function uniqueMaps(maps)
    local unique, index = {}, {}
    for _, map in ipairs(maps) do
        if type(map) == "table" and validID(map.mapID) then
            local key = map.mapID .. ":" .. (type(map.captureFaction) == "string" and map.captureFaction or "unknown")
            local slot = index[key]
            if not slot then
                unique[#unique + 1] = map
                index[key] = #unique
            elseif (tonumber(map.capturedAt) or 0) >= (tonumber(unique[slot].capturedAt) or 0) then
                unique[slot] = map
            end
        end
    end
    return unique
end

local function capture(self, system)
    local idResult = self:Probe("GetTaxiMapID")
    local mapID = self:Val(idResult)
    if not validID(mapID) then
        if idResult.status == "ok" then
            lastAttempt = self:State("error", "GetTaxiMapID returned an invalid map ID")
            lastAttempt.api = "GetTaxiMapID"
        else
            lastAttempt = idResult
        end
        return
    end
    local all = readNodes("GetAllTaxiNodes", TAXI_FIELDS, mapID)
    local forMap = readNodes("GetTaxiNodesForMap", MAP_FIELDS, mapID)
    -- Empty arrays aren't evidence the player lost these points. Without any usable source,
    -- leave the prior observation and its timestamps alone.
    if all.status ~= "ok" and forMap.status ~= "ok" then
        lastAttempt = all.status == "empty" and forMap.status ~= "empty" and forMap or all
        return
    end
    local now = self:Now()
    local record = { mapID = mapID, capturedAt = now, taxi = all, forMap = forMap, sourceIssues = {} }
    if all.status == "ok" then all.capturedAt = now end
    if forMap.status == "ok" then forMap.capturedAt = now end
    if accessible(system) and type(system) == "number" then record.system = system end
    local mapInfo = self:Val(self:ProbeFields("C_Map.GetMapInfo", { "name" }, mapID))
    if type(mapInfo) == "table" and type(mapInfo.name) == "string" then record.mapName = mapInfo.name end
    local faction = self:Val(self:Probe("UnitFactionGroup", "player"))
    if faction == "Alliance" or faction == "Horde" or faction == "Neutral" then
        record.captureFaction = faction:lower()
    end
    local hasTaxiType = type(TaxiNodeGetType) == "function"
    for _, node in ipairs(all.nodes or {}) do
        node.stateName = enumName(Enum and Enum.FlightPathState, node.state)
        if hasTaxiType and validID(node.slotIndex) then
            local taxiType = self:Val(self:Probe("TaxiNodeGetType", node.slotIndex))
            if type(taxiType) == "string" and taxiType ~= "" then node.taxiType = taxiType end
        end
    end

    -- Persist replaces the whole entry. Keep independent captures for other maps and character factions.
    local maps = {}
    local existing = self:Persisted("flightpaths")
    if existing and type(existing.data.maps) == "table" then
        for _, old in ipairs(uniqueMaps(existing.data.maps)) do
            if old.mapID ~= mapID or old.captureFaction ~= record.captureFaction then
                maps[#maps + 1] = old
            else
                record.mapName = record.mapName or old.mapName
                for _, key in ipairs({ "taxi", "forMap" }) do
                    local result, previous = record[key], old[key]
                    if result.status ~= "ok" then
                        if not previous and key == "taxi" and type(old.nodes) == "table" and #old.nodes > 0 then
                            previous = { status = "ok", nodes = old.nodes }
                        elseif not previous and key == "forMap" and type(old.undiscovered) == "table"
                            and #old.undiscovered > 0 then
                            previous = { status = "ok", nodes = old.undiscovered, legacyUndiscovered = true }
                        end
                        if previous and previous.status == "ok" then
                            record.sourceIssues[key] = result
                            -- Older snapshots used one timestamp for both sources. Never stamp old data as new.
                            record[key] = { status = "ok", nodes = previous.nodes, api = previous.api,
                                capturedAt = previous.capturedAt or (not old.sourceIssues and old.capturedAt) or nil,
                                legacyUndiscovered = previous.legacyUndiscovered }
                        end
                    end
                end
            end
        end
    end
    maps[#maps + 1] = record
    local ok, err = self:Persist("flightpaths", { maps = maps })
    if ok then
        lastAttempt = nil
    else
        lastAttempt = self:State("error", "snapshot not stored: " .. tostring(err))
    end
end

Addon:On("TAXIMAP_OPENED", function(self, _, system)
    -- A flight master visit is the only opportunity; presets control export, not event capture.
    local ok, err = pcall(capture, self, system)
    if not ok then
        lastAttempt = self:Failure(err)
    end
end)

local function discoveryCount(confirmed, unknown, incomplete)
    if incomplete and unknown == 0 then
        return confirmed > 0 and ("unknown (" .. confirmed .. " verified)") or "unknown"
    end
    if unknown == 0 then return tostring(confirmed) end
    return "unknown (" .. confirmed .. "–" .. (confirmed + unknown) .. " among listed points)"
end

local function reportFaction(self, out, faction, nodes, incomplete, taxiListOk)
    local known, undiscovered, unknown = 0, 0, 0
    for _, node in ipairs(nodes) do
        if node.discovery == "discovered" then
            known = known + 1
        elseif node.discovery == "undiscovered" then
            undiscovered = undiscovered + 1
        else
            unknown = unknown + 1
        end
    end
    out:Add("#### Node faction: " .. faction)
    out:Add("known flight points: " .. discoveryCount(known, unknown, incomplete))
    out:Add("not yet discovered: " .. discoveryCount(undiscovered, unknown, incomplete))
    for _, node in ipairs(nodes) do
        local state = taxiListOk and not node.listedAtMaster and "not listed at captured flight master" or "unknown"
        if type(node.state) == "number" then
            state = node.stateName or ("state=" .. node.state)
        elseif node.state == "conflict" then
            state = "unknown"
        end
        local extra = ""
        if type(node.taxiType) == "string" and node.taxiType ~= "conflict" then
            extra = "; taxi type: " .. self:Clean(node.taxiType)
        end
        out:Add("- " .. (node.name and self:Clean(node.name) or "<no name>") .. " (" .. node.nodeID
            .. ") [discovery: " .. (node.discovery or "unknown") .. "; captured flight master reachability: " .. state
            .. extra .. "]")
    end
    return unknown > 0
end

local function partial(map, joined, unidentified, untrusted)
    if unidentified or untrusted or not map.taxi or map.taxi.status ~= "ok"
        or not map.forMap or map.forMap.status ~= "ok" or map.forMap.legacyUndiscovered
        or (map.sourceIssues and next(map.sourceIssues)) then return true end
    for _, node in ipairs(joined) do
        if not node.excluded and node.discovery == "unknown" then return true end
    end
    return false
end

local function reportMap(self, out, map, evidence)
    out:Add("### " .. (type(map.mapName) == "string" and self:Clean(map.mapName) or "unnamed map")
        .. " (taxi mapID " .. map.mapID .. "), captured " .. self:Date(map.capturedAt)
        .. ", " .. self:Age(map.capturedAt))
    local captureFaction = type(map.captureFaction) == "string" and map.captureFaction or "unknown"
    for _, pair in ipairs({ { "taxi", "Flight master reachability" }, { "forMap", "Map discovery" } }) do
        local key, label = pair[1], pair[2]
        local source = map[key]
        if source and source.status == "ok" then
            local at = source.capturedAt or (not map.sourceIssues and map.capturedAt)
            out:Add(label .. " observed: " .. (type(at) == "number" and self:Date(at) or "time unknown"))
        elseif source then
            out:Add(label .. " not observed: " .. describeFailure(source))
        end
        if map.sourceIssues and map.sourceIssues[key] then
            out:Add(label .. ": older observation retained; latest read: " .. describeFailure(map.sourceIssues[key]))
        end
    end
    out:Add("Character faction at capture: " .. captureFaction)

    local joined, unidentified, untrustedMapFalse = unpack(evidence)
    local groups, order = {}, {}
    for _, node in ipairs(joined) do
        if not node.excluded then
            local faction = FACTIONS[node.faction]
                or (type(node.faction) == "number" and ("faction=" .. node.faction)) or "unknown"
            if not groups[faction] then
                groups[faction] = {}
                order[#order + 1] = faction
            end
            local group = groups[faction]
            group[#group + 1] = node
        end
    end

    local forMap = map.forMap
    local sourceIssue
    if not forMap then
        sourceIssue = map.undiscoveredNote or "legacy snapshot lacks full per-node discovery evidence"
    elseif forMap.legacyUndiscovered then
        sourceIssue = "legacy snapshot only kept explicit undiscovered rows"
    elseif forMap.status ~= "ok" then
        sourceIssue = describeFailure(forMap)
    elseif untrustedMapFalse then
        sourceIssue = "GetTaxiNodesForMap isUndiscovered=false does not confirm discovery in Forever; "
            .. "only current/reachable nodes from GetAllTaxiNodes are confirmed"
    end
    if not sourceIssue and map.taxi and map.taxi.status ~= "ok" then sourceIssue = describeFailure(map.taxi) end
    local incomplete = partial(map, joined, unidentified, untrustedMapFalse)
    local taxiListOk = type(map.taxi) == "table" and map.taxi.status == "ok"
    for _, faction in ipairs(order) do
        if reportFaction(self, out, faction, groups[faction], incomplete, taxiListOk) then
            unidentified = true
        end
    end
    if incomplete or unidentified then
        out:Add("Discovery coverage: reduced scope"
            .. (sourceIssue and (" (" .. sourceIssue .. ")") or " (incomplete or conflicting per-node evidence)"))
        if #order == 0 then out:Add("Discovery totals: unknown") end
    elseif #order == 0 then
        out:Add("<empty: no reportable flight points in the captured lists>")
    end
end

-- Join once per report; never duplicate these derived rows in SavedVariables or Raw Diagnostics.
local prepared = setmetatable({}, { __mode = "k" })
Addon:RegisterCollector("flightpaths", function(self)
    local section = {}
    local entry = self:Persisted("flightpaths")
    if entry then
        section.snapshot = entry
        local evidence = {}
        prepared[section] = evidence
        for _, map in ipairs(type(entry.data.maps) == "table" and uniqueMaps(entry.data.maps) or {}) do
            evidence[map] = { joinNodes(map) }
            if partial(map, unpack(evidence[map])) then section.partialCoverage = true end
        end
    else
        section.snapshot = self:State("not_collected", "no snapshot stored yet; open a flight master map once")
    end
    section.lastAttempt = lastAttempt
    return section
end, function(self, section, out)
    local snapshot = section.snapshot
    if type(snapshot) == "table" and snapshot.status then
        out:Add(self:Describe(snapshot))
    else
        local data = out:Stale("flight paths", snapshot)
        local maps = data and type(data.maps) == "table" and uniqueMaps(data.maps) or {}
        if #maps == 0 then
            out:Add("<error: stored snapshot has no usable maps>")
        else
            local oldestAt, newestAt
            for _, map in ipairs(maps) do
                local t = map.capturedAt
                if type(t) == "number" then
                    if not oldestAt or t < oldestAt then oldestAt = t end
                    if not newestAt or t > newestAt then newestAt = t end
                end
            end
            if #maps > 1 and oldestAt and newestAt and oldestAt < newestAt then
                local newestAge, oldestAge = self:Age(newestAt), self:Age(oldestAt)
                if newestAge ~= oldestAge then
                    out:Add("captured map ages: " .. newestAge .. " to " .. oldestAge
                        .. " across " .. #maps .. " maps")
                end
            end
            for _, map in ipairs(maps) do
                reportMap(self, out, map, (prepared[section] or {})[map] or { joinNodes(map) })
            end
        end
    end
    if section.lastAttempt then
        out:Add("latest flight master map open this session did not store a snapshot: "
            .. describeFailure(section.lastAttempt))
    end
end)
