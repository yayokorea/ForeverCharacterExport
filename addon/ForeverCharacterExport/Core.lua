local addonName, Addon = ...
-- luacheck: globals ForeverCharacterExportAccountDB
Addon.name = addonName
Addon.version = "0.5.0"
Addon.collectors = {}
Addon.formatters = {}
Addon.handlers = {}
Addon.eventStatus = {}
Addon.handlerErrors = {}
-- Report order. A name without a registered collector is reported as not_collected, never skipped.
Addon.order = {
    "character", "equipment", "bags", "bank", "quests", "talents", "spells", "pet", "actionbars",
    "skills", "reputation", "currency", "auras", "flightpaths", "addons",
    "legacy", "classstate", "combatdetails", "professions", "spelldetails", "planning",
}

-- collector(self, report) -> raw section table. report.sections holds completed sections from this collection.
-- formatter(self, section, out, report) writes the readable text. Direct callers may omit report.
function Addon:RegisterCollector(name, collector, formatter)
    self.collectors[name] = collector
    self.formatters[name] = formatter
end

-- Event registration. handler(self, event, ...) runs under pcall. Failures are kept in the raw diagnostics.
-- An unknown event name never breaks loading.
local frame = type(CreateFrame) == "function" and CreateFrame("Frame") or nil
Addon.eventFrame = frame

function Addon:On(event, handler)
    local list = self.handlers[event]
    if not list then
        list = {}
        self.handlers[event] = list
        if frame then
            local ok, err = pcall(frame.RegisterEvent, frame, event)
            self.eventStatus[event] = ok and "registered" or ("unavailable: " .. tostring(err))
        else
            self.eventStatus[event] = "unavailable: no frame"
        end
    end
    list[#list + 1] = handler
end

local function dispatch(_, event, ...)
    local list = Addon.handlers[event]
    if not list then return end
    for _, handler in ipairs(list) do
        local ok, err = pcall(handler, Addon, event, ...)
        if not ok and #Addon.handlerErrors < 20 then
            Addon.handlerErrors[#Addon.handlerErrors + 1] = event .. ": " .. tostring(err)
        end
    end
end
if frame then
    frame:SetScript("OnEvent", dispatch)
end
Addon.Dispatch = dispatch -- exposed for the mocked tests

-- Keep the old character variable name so existing snapshots and window/launcher state load in place.
Addon:On("ADDON_LOADED", function(self, _, loaded)
    if loaded ~= addonName then return end
    local character = type(ForeverCharacterExportDB) == "table" and ForeverCharacterExportDB or {}
    local legacyCharacter = next(character) ~= nil
    local account = type(ForeverCharacterExportAccountDB) == "table" and ForeverCharacterExportAccountDB or {}
    ForeverCharacterExportDB, ForeverCharacterExportAccountDB = character, account
    character.schema, account.schema = 2, 1
    for _, key in ipairs({ "snapshots", "minimap", "window", "ui" }) do
        if type(character[key]) ~= "table" then character[key] = {} end
    end
    self:InitializeSettings(character, account, legacyCharacter)
end)

-- Compatibility for collectors that still read the old detail field directly.
-- Install values only around the collector call so the legacy fields never become saved settings again.
local LEGACY_DETAIL = { legacy = true, planning = true, spelldetails = true }

local function collectSection(self, name, collector, report)
    local oldDetail = self.detail
    if LEGACY_DETAIL[name] then
        self.detail = { [name] = report.options.sections[name].detail }
    end
    local ok, result = pcall(collector, self, report)
    self.detail = oldDetail
    if ok then return result end
    return self:Failure(result)
end

function Addon:Collect()
    local options = self:SnapshotOptions()
    local previousOptions = self.collectionOptions
    self.collectionOptions = options
    local report = {
        schema = 2,
        addonVersion = self.version,
        uiSourceCommit = "eac30af597e5aaa43a60f6675ef5fdcea100375f",
        mode = "snapshot",
        startedAt = self:Timestamp(),
        conditions = "manual command; player only; no UI expansion or data requests",
        sections = {},
        disabled = {},
        options = options,
        scope = {},
    }
    report.build = self:Probe("GetBuildInfo")
    for _, name in ipairs(self.order) do
        local collector = self.collectors[name]
        local sectionOptions = options.sections[name]
        if not sectionOptions.enabled then
            -- Never silently skipped: a visible state, kept out of the unread counts (info = true).
            local state = self:State("not_collected", "disabled in settings (off is not evidence of no data)")
            state.info, state.disabled = true, true
            report.sections[name] = state
            report.disabled[#report.disabled + 1] = name
        elseif not collector then
            report.sections[name] = self:State("not_collected", "collector not registered")
        else
            report.sections[name] = collectSection(self, name, collector, report)
        end
        report.scope[name] = self:SectionScope(sectionOptions, report.sections[name])
    end
    report.finishedAt = self:Timestamp()
    self.collectionOptions = previousOptions
    self.lastReport = report -- Session only. Never silently replace a failed read with cached data.
    return report
end
