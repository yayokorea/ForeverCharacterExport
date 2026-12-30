local addonName, Addon = ...
-- luacheck: globals ForeverCharacterExportAccountDB
local UNKNOWN_VERSION = "unknown"
Addon.name = addonName
Addon.version = UNKNOWN_VERSION
Addon.collectors = {}
Addon.formatters = {}
Addon.handlers = {}
Addon.eventStatus = {}
Addon.handlerErrors = {}
-- Report order. A name without a registered collector is reported as not_collected, never skipped.
Addon.order = {
    "character", "equipment", "bags", "bank", "quests", "talents", "spells", "pet", "actionbars",
    "skills", "reputation", "currency", "auras", "flightpaths", "addons",
    "legacy", "bosskills", "classstate", "combatdetails", "professions", "spelldetails", "planning",
}

-- collector(self, report, capture) -> raw section table; capture holds transient caches, never exported.
-- formatter(self, section, out, report) writes the readable text. Direct callers may omit report.
function Addon:RegisterCollector(name, collector, formatter)
    self.collectors[name] = collector
    self.formatters[name] = formatter
end

-- Loaded before Compat.lua: even the first RegisterEvent can fail. Never format an opaque error object.
local function readable(value)
    if type(issecretvalue) ~= "function" or type(canaccessvalue) ~= "function" then return false end
    local ok, secret = pcall(issecretvalue, value)
    if not ok or secret then return false end
    local checked, allowed = pcall(canaccessvalue, value)
    return checked and allowed
end

function Addon:Failure(value)
    if type(issecretvalue) ~= "function" or type(canaccessvalue) ~= "function" then
        return { status = "error", reason = "error detail unavailable: access guards missing" }
    end
    if not readable(value) then return { status = "restricted", reason = "inaccessible error value" } end
    if type(value) == "string" and value == "FCE_RESTRICTED" then
        return { status = "restricted", reason = "API returned a secret or inaccessible value" }
    end
    return { status = "error", reason = type(value) == "string" and value or "non-string error" }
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
            -- SimpleFrameAPIDocumentation.lua (71139): the non-nil boolean return is the registration result.
            local ok, result = pcall(frame.RegisterEvent, frame, event)
            if not ok then
                self.eventStatus[event] = "unavailable: " .. self:Failure(result).reason
            elseif readable(result) and result == true then
                self.eventStatus[event] = "registered"
            else
                self.eventStatus[event] = "unavailable: registration not confirmed"
            end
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
            Addon.handlerErrors[#Addon.handlerErrors + 1] = event .. ": " .. Addon:Failure(err).reason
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
    local version = self:Val(self:Probe("C_AddOns.GetAddOnMetadata", addonName, "Version"))
    local trimmed = type(version) == "string" and version:match("^%s*(.-)%s*$")
    self.version = trimmed and trimmed ~= "" and trimmed or UNKNOWN_VERSION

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

local function collect(self, trigger, options, atLogout)
    local source = type(trigger) == "string" and trigger ~= "" and trigger or "manual command"
    local report = {
        schema = 2,
        addonVersion = self.version,
        uiSourceCommit = "2b3f09328bec9bc7ccc08aa3a15090d0307d86ac",
        mode = "snapshot",
        startedAt = self:Timestamp(),
        conditions = source .. "; player only; no UI expansion or data requests",
        sections = {},
        disabled = {},
        options = options,
        scope = {},
    }
    local capture = { itemFacts = {}, atLogout = atLogout, cleared = atLogout and self:InventoryCleared() or nil }
    report.cleared = capture.cleared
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
            local ok, section = pcall(collector, self, report, capture)
            if not ok then
                section = self:Failure(section)
            elseif type(section) ~= "table" then
                section = self:State("error", "collector returned no section table")
            elseif capture.cleared then
                self:WithdrawEmpty(name, section)
            end
            report.sections[name] = section
        end
        report.scope[name] = self:SectionScope(sectionOptions, report.sections[name])
    end
    report.finishedAt = self:Timestamp()
    return report
end

-- Explicit options leave /fce last alone. Nested/failed collections cannot leak their spell-book cache.
-- atLogout: the client may already have dropped character data, so an empty read is not evidence of absence.
function Addon:Collect(trigger, exportOptions, atLogout)
    local options = exportOptions or self:SnapshotOptions()
    local previousOptions, previousCache = self.collectionOptions, self.spellBookProbeCache
    self.collectionOptions, self.spellBookProbeCache = options, {}
    local ok, report = pcall(collect, self, trigger, options, atLogout)
    self.collectionOptions, self.spellBookProbeCache = previousOptions, previousCache
    if not ok then error(self:Failure(report).reason, 0) end
    if not exportOptions then self.lastReport = report end
    return report
end
