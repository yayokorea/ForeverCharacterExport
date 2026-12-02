local _, Addon = ...

-- Shared collector settings contract:
--   GetSectionOptions(name) -> { enabled, detail, maxRecipes?, legacyFilter? }
--   SetSectionOption(name, key, value) stores an account-wide override. nil inherits the preset.
--   detail = "summary"|"full" (Legacy, Spell Details, Planning), or "summary"|"reagents" (Professions).
--   maxRecipes is 1..200 for Professions. legacyFilter = "relevant"|"all" for Legacy.
--   IsSectionEnabled, IsDetailFull, ProfessionSettings (maxRecipes, detail), and GetLegacyFilter are shortcuts.
--   SnapshotOptions() -> { preset = "compact"|"standard"|"full", sections = { [name] = options } }.
--   Collect stores the effective copy in report.options. Inspect report.options.sections for historical options.
--   Collectors may return section.scope = { trimmed = true } when collection or presentation hits a cap.
--   Off sections are informational and skipped. Reduced scope is independent of API and cache statuses.
--   Locale activation can use GetLocalePreference()/SetLocalePreference(value); nil means client language.

-- Settings logic (no widgets; UI.lua only calls these). Everything is stored in SavedVariablesPerCharacter
-- (ForeverCharacterExportDB, created in Core.lua):
--   db.sections[name] = false      section switched off (a missing entry means on, so new sections default on)
--   db.detail[name]   = "full"     long text for legacy / spelldetails / planning (anything else = summary)
--   db.professions    = { maxRecipes = n, detail = "summary"|"reagents" }  read by Collectors/Professions.lua
--   db.window         = { point, relPoint, x, y, width, height }
--   db.ui             = { leftClick = "window"|"export" }
--   db.minimap        = { angle, hide }

Addon.sectionLabels = {}
for _, name in ipairs(Addon.order) do
    Addon.sectionLabels[name] = Addon:LDefault("section." .. name)
end

function Addon:SectionLabel(name)
    return self:L("section." .. name)
end

-- Sections with a summary/full switch. Each collector or formatter reads Addon.detail[name] (true or "full" = full).
Addon.detailSections = { "legacy", "spelldetails", "planning" }

-- Choices cycled by the UI; same limits as Collectors/Professions.lua (DEFAULT_MAX_RECIPES 15, HARD_MAX_RECIPES 200).
Addon.professionRecipeChoices = { 15, 50, 100, 200 }

local function db(self)
    return type(self.db) == "table" and self.db or nil
end

function Addon:IsSectionEnabled(name)
    local d = db(self)
    return not (d and type(d.sections) == "table" and d.sections[name] == false)
end

function Addon:SetSectionEnabled(name, enabled)
    local d = db(self)
    if not d then return false end
    if type(d.sections) ~= "table" then d.sections = {} end
    if enabled then d.sections[name] = nil else d.sections[name] = false end
    return true
end

function Addon:SetAllSections(enabled)
    for _, name in ipairs(self.order) do self:SetSectionEnabled(name, enabled) end
end

function Addon:IsDetailFull(name)
    local d = db(self)
    local value = d and type(d.detail) == "table" and d.detail[name]
    return value == true or value == "full"
end

function Addon:SetDetailFull(name, full)
    local d = db(self)
    if not d then return false end
    if type(d.detail) ~= "table" then d.detail = {} end
    d.detail[name] = full and "full" or nil
    self.detail = d.detail
    return true
end

-- Professions: the effective values are the collector defaults until the player changes something.
function Addon:ProfessionSettings()
    local d = db(self)
    local saved = d and type(d.professions) == "table" and d.professions or {}
    local maxRecipes = type(saved.maxRecipes) == "number" and saved.maxRecipes or 15
    local detail = saved.detail == "summary" and "summary" or "reagents"
    return maxRecipes, detail
end

function Addon:SetProfessionDetail(detail)
    local d = db(self)
    if not d then return false end
    if type(d.professions) ~= "table" then d.professions = {} end
    d.professions.detail = detail == "summary" and "summary" or "reagents"
    return true
end

function Addon:CycleProfessionMax()
    local d = db(self)
    if not d then return nil end
    if type(d.professions) ~= "table" then d.professions = {} end
    local current = self:ProfessionSettings()
    local choices, nextValue = self.professionRecipeChoices, nil
    for _, value in ipairs(choices) do
        if value > current then
            nextValue = value
            break
        end
    end
    d.professions.maxRecipes = nextValue or choices[1]
    return d.professions.maxRecipes
end

function Addon:LeftClickAction()
    local d = db(self)
    if d and type(d.ui) == "table" and d.ui.leftClick == "export" then return "export" end
    return "window"
end

function Addon:ToggleLeftClickAction()
    local d = db(self)
    if not d then return nil end
    if type(d.ui) ~= "table" then d.ui = {} end
    d.ui.leftClick = self:LeftClickAction() == "export" and "window" or "export"
    return d.ui.leftClick
end

-- ---------------------------------------------------------------------------------------------------------------
-- Status describes the exported report, including the saved data it actually carried.
-- Defer translation so one status evaluation can serve both the UI and the English report.
local function message(key, ...)
    return { key, ... }
end

local function render(self, translate, value)
    if type(value) ~= "table" then return value end
    local args = {}
    for index = 2, #value do args[index - 1] = render(self, translate, value[index]) end
    return translate(self, value[1], unpack(args))
end

local STATUS = {
    error = { "error", message("status.error") },
    unsupported = { "unsupported", message("status.unsupported") },
    restricted = { "warn", message("status.restricted") },
    not_collected = { "warn", message("status.not_collected") },
    empty = { "ok", message("status.empty") },
}
local UNREAD = { "error", "unsupported", "restricted", "not_collected" }

local function unreadStatus(counts)
    for _, status in ipairs(UNREAD) do
        if counts[status] > 0 then
            local partial = counts.ok + counts.empty > 0
            local level, text = unpack(STATUS[status])
            if partial and status == "unsupported" then level = "warn" end
            return level, partial and message("status.partial." .. status) or text
        end
    end
end

local function age(capturedAt, reportTime)
    if type(capturedAt) ~= "number" or type(reportTime) ~= "number" or capturedAt > reportTime then
        return message("age.unknown")
    end
    local seconds = math.floor(reportTime - capturedAt)
    if seconds < 60 then return message("age.seconds", seconds) end
    if seconds < 3600 then return message("age.minutes", math.floor(seconds / 60)) end
    if seconds < 86400 then return message("age.hours", math.floor(seconds / 3600)) end
    return message("age.days", math.floor(seconds / 86400))
end

local function snapshotData(snapshot)
    return type(snapshot) == "table" and type(snapshot.data) == "table" and snapshot.data
end

-- Exclude a recognized state only from the summary counts. The collector result remains in the diagnostics.
local function explainState(counts, seen, result, status)
    if type(result) ~= "table" or result.status ~= status or seen[result] then return false end
    seen[result] = true
    if not result.info and (result.api or result.reason or result.values) then
        counts[status] = counts[status] - 1
    end
    return true
end

local function bankStatus(self, section, reportTime)
    local live = section.open and section.live
    if type(live) == "table" and type(live.readableBags) == "number" and live.readableBags > 0 then
        local level, text = unreadStatus(self:Tally(live))
        return level or "ok", text or message("status.bank_live")
    end
    local snapshot = section.snapshot
    local data = snapshotData(snapshot)
    if data then
        if type(data.types) ~= "table" or #data.types == 0 then return "error", message("status.bank_bad_snapshot") end
        local _, issue = unreadStatus(self:Tally(section))
        local text = message("status.bank_snapshot", age(snapshot.capturedAt, reportTime))
        if issue then text = message("status.with_issue", text, issue) end
        return "stale", text, live and message("reason.bank_snapshot") or nil
    end
    if type(live) == "table" then
        local level, text = unreadStatus(self:Tally(live))
        if level then return level, text end
        if live.tabListOk then return "ok", message("status.bank_no_tabs") end
        return "warn", message("status.bank_tabs_unread")
    end
    if section.snapshotNote then return "warn", message("status.bank_save_incomplete"), section.snapshotNote end
    if section.open == false and section.snapshotState and section.snapshotState.status == "not_collected" then
        return "action", message("status.bank_missing"), nil, message("action.bank")
    end
end

local function flightStatus(self, section, reportTime)
    local snapshot = section.snapshot
    local data = snapshotData(snapshot)
    if data then
        if type(data.maps) ~= "table" or #data.maps == 0 then return "error", message("status.flight_bad_snapshot") end
        local _, issue = unreadStatus(self:Tally(section.lastAttempt))
        local text = message("status.flight_snapshot", age(snapshot.capturedAt, reportTime))
        if issue then text = message("status.with_issue", text, issue) end
        return "stale", text, message("reason.flight_snapshot")
    end
    if section.lastAttempt then
        local level, text = unreadStatus(self:Tally(section.lastAttempt))
        if level then return level, text, section.lastAttempt.reason end
    elseif type(snapshot) == "table" and snapshot.status == "not_collected" then
        return "action", message("status.flight_missing"), nil, message("action.flight")
    end
end

local function recipeAction(self, learned, captured)
    if (learned.expectedCoverage ~= "confirmed" and learned.expectedCoverage ~= "partial")
        or type(learned.expected) ~= "table" then return end
    local open, filtered = {}, {}
    local scan = learned.lastScan
    for _, line in ipairs(learned.expected) do
        if line.capture == "missing" and not captured[line.professionID]
            and type(line.name) == "string" and line.name ~= "" then
            local name = self:Clean(line.name)
            local attempt = scan and scan.professionID == line.professionID and scan.result
            if not attempt or attempt == "external_source" or attempt == "source_not_ready" then
                open[#open + 1] = name
            elseif attempt == "active_filter" then
                filtered[#filtered + 1] = name
            end
        end
    end
    local openAction = #open > 0 and message("action.recipe_open", table.concat(open, ", "))
    local filterAction = #filtered > 0 and message("action.recipe_filter", table.concat(filtered, ", "))
    if openAction and filterAction then return message("action.combined", openAction, filterAction) end
    return openAction or filterAction or nil
end

local function professionStatus(self, section, reportTime)
    local learned = section.learnedRecipes
    local entries = type(learned) == "table" and learned.entries
    local captured, latest = {}, nil
    if type(entries) == "table" then
        for _, entry in ipairs(entries) do
            if type(entry) == "table" and type(entry.professionID) == "number" and type(entry.recipes) == "table" then
                captured[entry.professionID] = true
                local capturedAt = entry.capturedAt
                if type(capturedAt) == "number" and (not latest or capturedAt > latest) then latest = capturedAt end
            end
        end
    end
    local verdict = section.window and section.window.verdict
    local list = section.list
    local hasLiveList = type(list) == "table" and type(list.shown) == "number"
    local counts = self:Tally(section)
    local closed = verdict == "closed" and not hasLiveList
    if closed then
        explainState(counts, {}, section.state, "not_collected")
    end
    local level, issue = unreadStatus(counts)
    local action = closed and type(entries) == "table" and not level and recipeAction(self, learned, captured) or nil
    if type(learned) == "table" and learned.lastScan and learned.lastScan.result == "save_failed" then
        level, issue = "error", message("status.recipe_save_error")
    end
    if next(captured) then
        local text = message("status.recipe_snapshot", age(latest, reportTime))
        return "stale", issue and message("status.with_issue", text, issue) or text, nil, action
    end
    if closed then
        if level then return level, issue, nil, action end
        if action then return "action", message("status.recipe_missing"), nil, action end
        if type(entries) == "table" then
            if learned.expectedCoverage == "confirmed" and type(learned.expected) == "table"
                and #learned.expected == 0 then
                return "info", message("status.recipe_no_professions")
            end
            return "info", message("status.recipe_no_snapshot")
        end
        return "info", message("status.recipe_closed"), message("reason.recipe_no_saved_state")
    end
    if verdict == "conflict" then
        return "warn", message("status.recipe_conflict"), section.state and section.state.reason
    end
    if level then return level, issue end
    if hasLiveList and list.shown == 0 then
        return "info", message("status.recipe_none_shown"), message("reason.recipe_filtered")
    end
end

local function knownGaps(self, name, section, counts)
    local seen = {}
    local vitals = name == "character" and section.vitals or name == "pet" and section
    local note, detail
    if type(vitals) == "table" then
        local health = explainState(counts, seen, vitals.health, "restricted")
        local power = explainState(counts, seen, vitals.power, "restricted")
        if health or power then
            local field = health and power and "health_power" or health and "health" or "power"
            note, detail = message("status." .. field .. "_restricted"), message("reason.current_value_restricted")
        end
    end
    if name == "character" and type(section.played) == "table" and section.played.api == "event TIME_PLAYED_MSG"
        and explainState(counts, seen, section.played, "not_collected") then
        local stale = snapshotData(section.playedStale)
        local playedStatus = message(stale and "status.played_snapshot" or "status.played_missing")
        local playedReason = message(stale and "reason.played_snapshot" or "reason.played_request")
        return note or playedStatus, detail and message("reason.combined", detail, playedReason) or playedReason
    elseif name == "classstate" and type(section.power) == "table" then
        local power = section.power
        if explainState(counts, seen, power.mana, "restricted") then
            if type(power.manaType) == "number" and self:Val(power.primary) == power.manaType then
                return message("status.mana_primary_restricted"), message("reason.mana_primary")
            end
            return message("status.mana_restricted"), message("reason.current_value_restricted")
        end
    elseif name == "planning" and type(section.trainer) == "table" and section.trainer.open == false then
        explainState(counts, seen, section.trainer.state, "not_collected")
        return message("status.trainer_missing"), message("reason.trainer_closed")
    elseif name == "spelldetails" then
        local missing, blank
        local function check(description)
            if type(description) ~= "table" or description.api ~= "C_Spell.GetSpellDescription" then return end
            local reason = description.reason or ""
            local wasBlank = reason:find("API returned an empty string", 1, true)
            if (wasBlank or reason:find("documented: spell not found", 1, true))
                and explainState(counts, seen, description, "not_collected") then
                missing, blank = true, blank or wasBlank
            end
        end
        for _, spell in ipairs(section.spells or {}) do check(spell.description) end
        for _, item in ipairs(section.items or {}) do check(item.spellDescription) end
        if missing then
            return message("status.spell_description_missing"), blank and message("reason.spell_description_blank")
                or message("reason.spell_description_missing")
        end
    end
    return note, detail
end

local WINDOW_STATUS = { bank = bankStatus, flightpaths = flightStatus, professions = professionStatus }

local function sectionStatus(self, name, section, reportTime)
    if type(section) ~= "table" then return "warn", message("status.pending") end
    if section.disabled then return "off", message("status.off") end
    local bareStatus = STATUS[section.status]
    if bareStatus then return bareStatus[1], bareStatus[2], section.reason end
    local windowStatus = WINDOW_STATUS[name]
    if windowStatus then
        local level, text, reason, action = windowStatus(self, section, reportTime)
        if level then return level, text, reason, action end
    end
    local counts = self:Tally(section)
    local note, reason = knownGaps(self, name, section, counts)
    local level, text = unreadStatus(counts)
    if level then
        -- Keep a real failure visible even when the same section has an expected gap.
        return level, text, note and message("reason.status_and_reason", note, reason) or nil
    end
    if note then return "info", note, reason end
    if counts.ok == 0 and counts.empty > 0 then return "ok", message("status.empty") end
    return "ok", message("status.ok")
end

-- One entry per section in Addon.order, with an optional explanation for the report.
function Addon:SectionSummary(report)
    local result = {}
    local sections = report and report.sections or {}
    local reportTime = report and (self:Val(report.finishedAt) or self:Val(report.startedAt))
    for _, name in ipairs(self.order) do
        local level, text, reason = sectionStatus(self, name, sections[name], reportTime)
        result[#result + 1] = {
            name = name,
            level = level,
            text = render(self, self.L, text),
            reason = render(self, self.L, reason),
            reportText = render(self, self.LDefault, text),
            reportReason = render(self, self.LDefault, reason),
            isNormal = level == "ok" and text[1] == "status.ok",
        }
    end
    return result
end

function Addon:NeedsAction(report, forReport)
    local translate = forReport == true and self.LDefault or self.L
    local result = {}
    local sections = report and report.sections or {}
    for _, name in ipairs(self.order) do
        if WINDOW_STATUS[name] and self:IsSectionEnabled(name) then
            local _, _, _, action = sectionStatus(self, name, sections[name])
            if action then result[#result + 1] = render(self, translate, action) end
        end
    end
    return result
end
