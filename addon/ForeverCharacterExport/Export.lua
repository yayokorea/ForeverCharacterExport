local _, Addon = ...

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
        counts[name] = self:Tally(report.sections[name])
    end
    return "ForeverCharacterExport diagnostic\n" .. serialize({
        status = cached and "stale" or "snapshot",
        reason = cached and "earlier snapshot in this session; freshness not established" or "manual collection",
        viewedAt = self:Timestamp(),
        report = report,
        diagnostics = { apiCounts = counts, eventStatus = self.eventStatus, handlerErrors = self.handlerErrors },
    }, 0)
end

function Addon:DiagnosticSummary(report)
    if type(report) ~= "table" then return "No report collected yet." end
    local out = self:NewWriter()
    local build = report.build and report.build.values or {}
    out:Add("=== Diagnostic Summary (Fast & Safe) ===")
    out:Add("Addon: ForeverCharacterExport " .. tostring(report.addonVersion or self.version)
        .. " | WoW " .. tostring(build[1]) .. " (build " .. tostring(build[2])
        .. ", interface " .. tostring(build[4]) .. ")")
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
        .. " Error=" .. tallies.error .. " Off=" .. tallies.off)
    if #notable > 0 then
        out:Add("Non-OK sections:")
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
    local counts = section and self:Tally(section) or {}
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

function Addon:Report(report, cached)
    local out = self:NewWriter()
    local build = report.build and report.build.values or {}
    out:Add("# ForeverCharacterExport " .. (report.addonVersion or self.version)
        .. " | WoW " .. tostring(build[1]) .. " (build "
        .. tostring(build[2]) .. ", interface " .. tostring(build[4]) .. ")")
    local startedAt = self:Val(report.startedAt)
    out:Add("# captured " .. self:Date(startedAt) .. " | epoch " .. tostring(startedAt)
        .. (cached and " | STALE: earlier snapshot of this session, viewed " .. self:Date(self:Now()) or ""))
    out:Add("# tags: <empty> = the API answered with a real empty value | <not_collected: why> = could not be read, "
        .. "NOT proof of none | <unsupported>/<restricted>/<error> = see reason | "
        .. "[stale ...] = saved earlier, not live")
    if report.options then
        out:Add("# collection preset: " .. report.options.preset)
        if report.options.characterPreset then
            out:Add("# character preset: " .. report.options.characterPreset)
        end
    end
    if type(report.disabled) == "table" and #report.disabled > 0 then
        out:Add("# switched off in the settings window (NOT a statement that the data is absent): "
            .. table.concat(report.disabled, ", "))
    end
    for _, entry in ipairs(self:SectionSummary(report)) do
        local name = entry.name
        local section = report.sections[name]
        if entry.level == "off" then
            out:Section(name, "[off]")
            out:Add("<not_collected: switched off in the settings window; this is NOT proof that there is no data>")
        else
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
                out:Add("<not_collected: no formatter registered>")
            else
                if entry.reportReason then out:Add(entry.reportReason) end
                local previousOptions = self.collectionOptions
                self.collectionOptions = report.options
                local ok, err = pcall(formatter, self, section, out, report)
                self.collectionOptions = previousOptions
                if not ok then
                    out:Add("<error: formatter failed: " .. tostring(err) .. ">")
                end
            end
        end
    end
    out:Section("coverage")
    out:Add("Outside this export:")
    for _, line in ipairs(LIMITS) do out:Add("- " .. line) end
    local actions = self:NeedsAction(report, true)
    if #actions > 0 then
        out:Add("Needs a player action first:")
        for _, line in ipairs(actions) do out:Add("- " .. line) end
    end
    out:Add("# end")
    return out:Output()
end

-- PLAYER_LOGOUT fires before WoW writes account SavedVariables, including on UI reload.
-- SystemDocumentation.lua declares the event and UnitDocumentation.lua declares UnitGUID.
Addon:On("PLAYER_LOGOUT", function(self)
    if not self:IsAutoSaveEnabled() then return end

    local guid = self:Val(self:Probe("UnitGUID", "player"))
    if type(guid) ~= "string" or guid == "" then return end

    local report = self:Collect("automatic logout/reload export", self:SnapshotOptions("full"))
    local identity = report.sections.character.id or {}
    local name = self:Val(identity.name)
    local realm = self:Val(identity.realm) or self:Val(identity.realmNormalized) or self:Val(identity.name, 2)
    local capturedAt = self:Val(report.startedAt)
    if type(name) ~= "string" or name == "" or type(capturedAt) ~= "number"
        or capturedAt <= 0 or capturedAt >= math.huge or capturedAt ~= math.floor(capturedAt) then return end

    local snapshots = self.accountDB.characterSnapshots
    if type(snapshots) ~= "table" then snapshots = {} end
    local previous = snapshots[guid]
    if type(previous) == "table" and type(previous.capturedAt) == "number"
        and previous.capturedAt > capturedAt then return end
    local ok, snapshot = self:Sanitize({
        name = name, realm = realm, capturedAt = capturedAt, report = self:Report(report),
    })
    if ok then
        snapshots[guid] = snapshot
        self.accountDB.characterSnapshots = snapshots
    end
end)
