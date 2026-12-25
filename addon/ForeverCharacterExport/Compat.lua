local _, Addon = ...
-- luacheck: read globals canaccesstable
local unpack = unpack

local function pack(...)
    return { n = select("#", ...), ... }
end

function Addon:State(status, reason)
    return { status = status, reason = reason }
end

-- Check before comparison, formatting, arithmetic, or traversing API values.
-- FrameScriptDocumentation.lua (71139): canaccesstable is separate, a readable table value can still deny its contents.
local function accessible(value)
    if issecretvalue(value) or not canaccessvalue(value) then return false end
    return type(value) ~= "table" or type(canaccesstable) ~= "function" or canaccesstable(value)
end

local function copy(value, seen, depth, budget)
    if not accessible(value) then
        error("FCE_RESTRICTED", 0)
    end
    local kind = type(value)
    if kind == "nil" or kind == "boolean" or kind == "number" or kind == "string" then
        return value
    end
    if kind ~= "table" then
        error("FCE_UNSUPPORTED_VALUE_TYPE", 0)
    end
    if depth > 16 or seen[value] then
        error("FCE_CYCLIC_OR_DEEP_VALUE", 0)
    end
    seen[value] = true
    local result = {}
    for key, child in pairs(value) do
        budget.count = budget.count + 1
        if budget.count > 100000 then
            error("FCE_VALUE_LIMIT", 0)
        end
        local safeKey = copy(key, seen, depth + 1, budget)
        if type(safeKey) ~= "string" and type(safeKey) ~= "number" then
            error("FCE_UNSUPPORTED_KEY_TYPE", 0)
        end
        result[safeKey] = copy(child, seen, depth + 1, budget)
    end
    seen[value] = nil
    return result
end

local function pickObject(value, fields, depth, budget)
    if not accessible(value) then
        error("FCE_RESTRICTED", 0)
    end
    if type(value) ~= "table" then
        return copy(value, {}, depth, budget)
    end
    local picked = {}
    for _, key in ipairs(fields) do
        picked[key] = copy(value[key], {}, depth + 1, budget)
    end
    return picked
end

local function pickListField(value, listKey, itemFields, budget)
    if not accessible(value) then
        error("FCE_RESTRICTED", 0)
    end
    if type(value) ~= "table" then
        return value
    end
    local raw = value[listKey]
    if not accessible(raw) then
        error("FCE_RESTRICTED", 0)
    end
    if type(raw) ~= "table" then
        return { [listKey] = copy(raw, {}, 1, budget) }
    end
    local list = {}
    for index, row in ipairs(raw) do
        budget.count = budget.count + 1
        if budget.count > 100000 then
            error("FCE_VALUE_LIMIT", 0)
        end
        list[index] = pickObject(row, itemFields, 2, budget)
    end
    return { [listKey] = list }
end

-- Shared by Probe, ProbeFields, and ProbeListField. project == nil copies every return value whole; otherwise project
-- narrows the FIRST return value before copying so unread function/userdata members (such as mixin-style color
-- objects) do not fail the read.
local function probeInternal(self, path, project, ...)
    local fn = _G
    for part in string.gmatch(path, "[^.]+") do
        if type(fn) ~= "table" then
            fn = nil
            break
        end
        fn = fn[part]
    end
    if type(fn) ~= "function" then
        local result = self:State("unsupported", "function unavailable at runtime")
        result.api = path
        return result
    end
    if type(issecretvalue) ~= "function" or type(canaccessvalue) ~= "function" then
        local result = self:State("not_collected", "access guards unavailable; value not read")
        result.api = path
        return result
    end
    local arguments = pack(...)
    local ok, values = pcall(function()
        local returned = pack(fn(unpack(arguments, 1, arguments.n)))
        if project then
            returned[1] = project(returned[1])
        end
        return copy(returned, {}, 0, { count = 0 })
    end)
    local result
    if ok then
        -- nil is unresolved unless the specific API contract says it means empty.
        result = { status = "ok", values = values }
        if values.n == 0 or (values.n == 1 and values[1] == nil) then
            result.status = path == "C_SpellBook.HasPetSpells" and "empty" or "not_collected"
            result.reason = result.status == "empty" and "documented no-pet-spells return"
                or "API returned no value; readiness/availability unresolved"
        end
    else
        result = self:Failure(values)
    end
    result.api = path
    return result
end

function Addon:Probe(path, ...)
    return probeInternal(self, path, nil, ...)
end

-- Probe that keeps only the listed scalar fields of the first (table) return value.
function Addon:ProbeFields(path, fields, ...)
    return probeInternal(self, path, function(first)
        return pickObject(first, fields, 0, { count = 0 })
    end, ...)
end

-- Probe that keeps only one list field of the first (table) return value and only itemFields from each list entry.
function Addon:ProbeListField(path, listKey, itemFields, ...)
    return probeInternal(self, path, function(first)
        return pickListField(first, listKey, itemFields, { count = 0 })
    end, ...)
end

-- The optional number is only a correlation hint, not required for consuming readable list data.
function Addon:ProbeListFieldWithNumber(path, listKey, itemFields, numberKey, ...)
    return probeInternal(self, path, function(first)
        local projected = pickListField(first, listKey, itemFields, { count = 0 })
        if type(projected) == "table" then
            local number = first[numberKey]
            if accessible(number) and type(number) == "number" then
                projected[numberKey] = number
            end
        end
        return projected
    end, ...)
end

function Addon:First(result)
    if result.status == "ok" then
        return result.values[1]
    end
end

-- SystemTimeDocumentation.lua (71139): GetServerTime returns a number. A persisted capture needs
-- a comparable epoch; an invalid or regressing clock must never replace useful dated data.
function Addon:IsValidEpoch(value)
    return type(value) == "number" and value > 0 and value < math.huge and value == math.floor(value)
end

function Addon:Timestamp()
    local result = self:Probe("GetServerTime")
    if result.status == "ok" and not self:IsValidEpoch(self:First(result)) then
        result.status, result.reason = "error", "invalid server epoch"
    end
    return result
end

function Addon:Read(section, key, api, ...)
    local result = self:Probe(api, ...)
    section[key] = result
    return self:First(result)
end

-- Value i of an ok result, else nil. Use Describe() (Format.lua) to learn why a value is missing.
function Addon:Val(result, index)
    if type(result) == "table" and result.status == "ok" and type(result.values) == "table" then
        return result.values[index or 1]
    end
end

function Addon:Now()
    return self:First(self:Timestamp())
end

function Addon:InCombat()
    return self:Val(self:Probe("InCombatLockdown")) == true
end

-- Copy through the access guards. Returns ok, value-or-error. Used before anything is persisted.
function Addon:Sanitize(value)
    if type(issecretvalue) ~= "function" or type(canaccessvalue) ~= "function" then
        return false, "access guards unavailable"
    end
    local ok, safe = pcall(copy, value, {}, 0, { count = 0 })
    if not ok then return false, self:Failure(safe).reason end
    return true, safe
end

-- Persisted snapshots (SavedVariablesPerCharacter). Rules:
--  * Only for data the client can read only while a UI is open (bank, taxi map) or only via an event (played time).
--  * Always read back with its capture time and printed as stale. Never a fallback for a failed live read.
--    (Worn gear at logout is the labelled, session-only exception: see Equipment.lua.)
function Addon:Persist(key, data)
    -- Windows close and containers empty out while the client drops the character; keep the last good snapshot.
    if self.outOfWorld then return false, "character is leaving the world" end
    local db = self.db
    if type(db) ~= "table" or type(db.snapshots) ~= "table" then
        return false, "saved variables not loaded"
    end
    local capturedAt = self:Now()
    if not self:IsValidEpoch(capturedAt) then return false, "capture time unavailable" end
    local previous = self:Persisted(key)
    if previous and self:IsValidEpoch(previous.capturedAt) and previous.capturedAt > capturedAt then
        return false, "capture time predates saved snapshot"
    end
    local ok, safe = self:Sanitize(data)
    if not ok then
        return false, safe
    end
    db.snapshots[key] = { capturedAt = capturedAt, data = safe }
    return true
end

function Addon:Persisted(key)
    local db = self.db
    if type(db) == "table" and type(db.snapshots) == "table" then
        local entry = db.snapshots[key]
        if type(entry) == "table" and type(entry.data) == "table" then
            return entry
        end
    end
end
