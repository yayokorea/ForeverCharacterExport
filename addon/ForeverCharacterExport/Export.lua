local _, Addon = ...
-- luacheck: read globals hooksecurefunc

-- Deterministic Lua-style text, with explicit nil slots in packed API returns.
local function serialize(value, depth)
    local kind = type(value)
    if kind == "string" then
        return string.format("%q", value)
    elseif kind ~= "table" then
        return tostring(value)
    end
    local keys, lines = {}, { "{" }
    for key in pairs(value) do
        keys[#keys + 1] = key
    end
    if type(value.n) == "number" then
        for index = 1, value.n do
            if value[index] == nil then
                keys[#keys + 1] = index
            end
        end
    end
    table.sort(keys, function(a, b)
        if type(a) == type(b) then
            return a < b
        end
        return type(a) < type(b)
    end)
    for _, key in ipairs(keys) do
        lines[#lines + 1] = string.rep("  ", depth + 1) .. "[" .. serialize(key, 0) .. "] = "
            .. serialize(value[key], depth + 1) .. ","
    end
    lines[#lines + 1] = string.rep("  ", depth) .. "}"
    return table.concat(lines, "\n")
end

function Addon:Export(report, cached)
    local counts = {}
    for _, name in ipairs(self.order) do
        counts[name] = self:Tally(report.sections[name], false)
    end
    return "ForeverCharacterExport diagnostic\n" .. serialize({
        status = cached and "stale" or "snapshot",
        reason = cached and "earlier snapshot in this session; freshness not established"
            or report.conditions or "collection",
        viewedAt = self:Timestamp(),
        report = report,
        diagnostics = { apiCounts = counts, eventStatus = self.eventStatus, handlerErrors = self.handlerErrors },
    }, 0)
end

local function buildText(self, report)
    local build = report.build
    local tag = self:Describe(build)
    if tag then return "WoW " .. tag end
    local function field(index)
        local value = self:Val(build, index)
        if type(value) == "string" and value ~= "" or type(value) == "number" then return tostring(value) end
        return "<not_collected>"
    end
    return "WoW " .. field(1) .. " (build " .. field(2) .. ", interface " .. field(4) .. ")"
end

function Addon:DiagnosticSummary(report)
    if type(report) ~= "table" then return "No report collected yet." end
    local out = self:NewWriter()
    out:Add("=== Diagnostic Summary ===")
    out:Add("Addon: ForeverCharacterExport " .. tostring(report.addonVersion or self.version)
        .. " | " .. buildText(self, report))
    local registered, failedEvents = 0, 0
    for _, status in pairs(self.eventStatus or {}) do
        if status == "registered" then
            registered = registered + 1
        else
            failedEvents = failedEvents + 1
        end
    end
    local handlerErrs = type(self.handlerErrors) == "table" and #self.handlerErrors or 0
    out:Add("Events: " .. registered .. " registered, " .. failedEvents .. " unavailable | Handler errors: "
        .. handlerErrs)

    local tallies = { ok = 0, stale = 0, action = 0, warn = 0, unsupported = 0, error = 0, off = 0, info = 0 }
    local notable = {}
    for _, entry in ipairs(self:SectionSummary(report)) do
        local level = entry.level or "warn"
        tallies[level] = (tallies[level] or 0) + 1
        if level ~= "ok" and level ~= "off" then
            local detail = entry.reportText or level
            if entry.reportReason and entry.reportReason ~= "" then
                detail = detail .. " - " .. entry.reportReason
            end
            notable[#notable + 1] = "  - " .. entry.name .. " [" .. level .. "]: " .. detail
        end
    end
    out:Add("Sections (" .. #self.order .. "): OK=" .. tallies.ok .. " Saved=" .. tallies.stale
        .. " Action=" .. tallies.action .. " Warn=" .. tallies.warn .. " Unsupported=" .. tallies.unsupported
        .. " Error=" .. tallies.error .. " Info=" .. tallies.info .. " Off=" .. tallies.off)
    if tallies.off == #self.order then
        out:Add("No sections enabled for this report.")
    elseif #notable > 0 then
        out:Add("Section details:")
        for _, line in ipairs(notable) do out:Add(line) end
    else
        out:Add("All enabled sections reported OK.")
    end
    if handlerErrs > 0 then
        out:Add("Handler errors:")
        for _, err in ipairs(self.handlerErrors) do out:Add("  - " .. tostring(err)) end
    end
    return out:Output()
end

function Addon:DiagnosticSection(report, name)
    if type(report) ~= "table" then return "No report collected yet." end
    local section = report.sections and report.sections[name]
    local counts = section and self:Tally(section, false) or {}
    return "ForeverCharacterExport diagnostic [section=" .. tostring(name) .. "]\n" .. serialize({
        section = name,
        addonVersion = report.addonVersion or self.version,
        viewedAt = self:Timestamp(),
        apiCounts = counts,
        scope = report.scope and report.scope[name] or nil,
        data = section,
        handlerErrors = self.handlerErrors,
    }, 0)
end

local LIMITS = {
    "Unaccepted quests and NPC quest availability",
    "Live auction listings",
    "Other characters and server-side data unavailable to the client",
    "Keybinds, macro bodies and UI settings",
}

function Addon:Report(report, cached, formatFailures)
    local out = self:NewWriter()
    out:Add("# ForeverCharacterExport " .. (report.addonVersion or self.version) .. " | " .. buildText(self, report))
    local startedAt = self:Val(report.startedAt)
    out:Add("# captured " .. self:Date(startedAt) .. (self:IsValidEpoch(startedAt) and (" | epoch " .. startedAt) or "")
        .. (cached and " | STALE: earlier snapshot of this session, viewed " .. self:Date(self:Now()) or ""))
    out:Add("# tags: <empty> = the API answered with a real empty value | <not_collected: why> = could not be read, "
        .. "NOT proof of none | <unsupported>/<restricted>/<error> = see reason | "
        .. "[stale ...] = saved earlier, not live")
    if report.options then
        local options = report.options
        local choice = options.choice or options.characterPreset or options.preset or "unknown"
        local base = options.characterPreset or options.preset
        local detail = choice == "custom" and base and (" (base: " .. base .. ")") or ""
        out:Add("# collection preset: " .. choice .. detail)
    end
    if type(report.disabled) == "table" and #report.disabled > 0 then
        out:Add("# excluded from this report (not collected): "
            .. table.concat(report.disabled, ", "))
    end
    if report.cleared then
        out:Add("# NOTE: written while logging out, after the game had already dropped this character's data. "
            .. "Missing, zero or shorter values are not proof of none. "
            .. "Sections marked [stale ...] were captured earlier.")
    end
    local summary = self:SectionSummary(report)
    for _, entry in ipairs(summary) do
        local name = entry.name
        local section = report.sections[name]
        if entry.level ~= "off" then
            out:Section(name, not entry.isNormal and ("[" .. entry.reportText .. "]") or nil)
            local scope = self:ScopeText(report.scope and report.scope[name], true)
            if scope then out:Add(scope) end
            local options = report.options and report.options.sections[name]
            if options and options.maxRecipes then
                out:Add("Recipe display limit: " .. options.maxRecipes .. " (" .. options.detail .. ")")
            end
            local formatter = self.formatters[name]
            if type(section) == "table" and self.knownStatus[section.status] and section.status ~= "ok" then
                out:State("section", section)
            elseif type(section) ~= "table" then
                out:Add("<not_collected: no section data>")
            elseif type(formatter) ~= "function" then
                if formatFailures then formatFailures[name] = true end
                out:Add("<not_collected: no formatter registered>")
            else
                if entry.reportReason then out:Add(entry.reportReason) end
                local previousOptions = self.collectionOptions
                self.collectionOptions = report.options
                local ok, err = pcall(formatter, self, section, out, report)
                self.collectionOptions = previousOptions
                if not ok then
                    if formatFailures then formatFailures[name] = true end
                    local failure = self:Failure(err)
                    out:Add("<" .. failure.status .. ": formatter failed: " .. failure.reason .. ">")
                end
            end
        end
    end
    out:Section("coverage")
    out:Add("Outside this export:")
    for _, line in ipairs(LIMITS) do out:Add("- " .. line) end
    local actions = self:NeedsAction(report, true, summary)
    if #actions > 0 then
        out:Add("Needs a player action first:")
        for _, line in ipairs(actions) do out:Add("- " .. line) end
    end
    out:Add("# end")
    return out:Output()
end

-- Only a whole critical section failing bars replacement. A restricted field, empty equipment slot,
-- closed bank, incomplete recipe or other partial result remains useful in a Full report.
local function hardFailure(section)
    return type(section) ~= "table" or section.status == "error" or section.status == "restricted"
        or section.status == "unsupported" or section.status == "not_collected"
end

-- A leveling character needs a positive XP maximum. GetMaxPlayerLevel is documented in
-- PlayerScriptDocumentation.lua and reflects the player's level cap.
local function invalidLevelingXP(self, character)
    if not character.progress or self:Val(character.progress.xpMax) ~= 0 then return false end
    local level = self:Val(character.id.level)
    local cap = self:Val(self:Probe("GetMaxPlayerLevel"))
    return type(level) == "number" and type(cap) == "number" and level < cap
end

-- Seconds: the countdown lasts 20; its event follows Logout() or Quit() at once.
local REQUEST_WINDOW, REQUEST_REPEAT = 60, 5

local function newer(self, entry, epoch)
    return type(entry) == "table" and self:IsValidEpoch(entry.capturedAt) and entry.capturedAt > epoch
end

-- PLAYER_LOGOUT fires before WoW writes account SavedVariables, including on UI reload.
-- SystemDocumentation.lua declares the event and UnitDocumentation.lua declares UnitGUID.
local function save(self, atLogout)
    if not self:IsAutoSaveEnabled() then return end
    local guid = self:Val(self:Probe("UnitGUID", "player"))
    if type(guid) ~= "string" or guid == "" then return end

    local report = self:Collect("automatic logout/reload export", self:SnapshotOptions("full"), atLogout)
    local capturedAt = self:Val(report.startedAt)
    if not self:IsValidEpoch(capturedAt) then return end
    local account = self.accountDB
    local snapshots, attempts = account.characterSnapshots, account.characterSnapshotAttempts
    -- Preserve malformed roots (including other characters) rather than silently replacing them.
    if snapshots ~= nil and type(snapshots) ~= "table" or attempts ~= nil and type(attempts) ~= "table" then return end
    if newer(self, snapshots and snapshots[guid], capturedAt) or newer(self, attempts and attempts[guid], capturedAt)
        then return end
    local stored = atLogout and snapshots and snapshots[guid]
    local requested = type(stored) == "table" and stored.capturedAt == self.logoutSavedAt
        and self:IsValidEpoch(stored.capturedAt) and capturedAt - stored.capturedAt <= REQUEST_WINDOW
    if requested and report.cleared then return end
    local function failed()
        if requested then return end
        attempts = attempts or {}
        attempts[guid] = { capturedAt = capturedAt, status = "error" }
        account.characterSnapshotAttempts = attempts
    end

    local character, equipment = report.sections.character, report.sections.equipment
    if hardFailure(character) or hardFailure(equipment) or type(character.id) ~= "table" then return failed() end
    if invalidLevelingXP(self, character) then return failed() end
    local identity = character.id
    local name = self:Val(identity.name)
    if type(name) ~= "string" or name == "" then return failed() end
    local realm = self:Val(identity.realm) or self:Val(identity.realmNormalized) or self:Val(identity.name, 2)
    local failures = {}
    local formatted, text = pcall(self.Report, self, report, false, failures)
    if not formatted or failures.character or failures.equipment then return failed() end
    local ok, snapshot = self:Sanitize({ name = name, realm = realm, capturedAt = capturedAt, report = text })
    if not ok then return failed() end
    snapshots = snapshots or {}
    snapshots[guid] = snapshot
    account.characterSnapshots = snapshots
    if attempts then attempts[guid] = nil end
    return capturedAt
end

Addon:On("PLAYER_LOGOUT", function(self) save(self, true) end)

-- A normal logout can drop the character before PLAYER_LOGOUT, so save as soon as one is requested, while every
-- section still reads live. PLAYER_LOGOUT keeps that report unless the character is still readable (/reload).
local function saveRequested(self)
    if self.outOfWorld or self:InCombat() then return end -- the client refuses to log out in combat
    local now = self:Now()
    local age = self.logoutSavedAt and self:IsValidEpoch(now) and now - self.logoutSavedAt
    if age and age >= 0 and age < REQUEST_REPEAT then return end
    self.logoutSavedAt = save(self) or self.logoutSavedAt
end

-- Rest areas log out without a countdown, so hook the request itself (ConnectionDocumentation.lua, 71619).
for _, name in ipairs({ "Logout", "Quit" }) do
    if type(hooksecurefunc) == "function" and type(_G[name]) == "function" then
        hooksecurefunc(name, function() Addon.Dispatch(nil, "FCE_LOGOUT_REQUESTED") end)
    end
end
Addon.handlers.FCE_LOGOUT_REQUESTED = { saveRequested }
for _, event in ipairs({ "PLAYER_CAMPING", "PLAYER_QUITING" }) do Addon:On(event, saveRequested) end
