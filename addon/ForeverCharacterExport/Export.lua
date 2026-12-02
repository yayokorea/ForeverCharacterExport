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

local LIMITS = {
    "the client cannot list quests you have not accepted or that are available from NPCs (needs a quest database)",
    "auction/vendor prices and item market value are outside this export",
    "other characters and server-side data unavailable to the current client",
    "talent/quest/item meaning beyond what the client returns (no guide data bundled)",
    "keybinds, macro bodies and UI settings are not collected by this addon (action slot contents are)",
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
                local ok, err = pcall(formatter, self, section, out)
                self.collectionOptions = previousOptions
                if not ok then
                    out:Add("<error: formatter failed: " .. tostring(err) .. ">")
                end
            end
        end
    end
    out:Section("coverage")
    out:Add("Coverage limits:")
    for _, line in ipairs(LIMITS) do out:Add("- " .. line) end
    local actions = self:NeedsAction(report, true)
    if #actions > 0 then
        out:Add("Needs a player action first:")
        for _, line in ipairs(actions) do out:Add("- " .. line) end
    end
    out:Add("# end")
    return out:Output()
end
