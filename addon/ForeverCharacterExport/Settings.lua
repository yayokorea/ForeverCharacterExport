local _, Addon = ...

-- Shared collector settings contract:
--   GetSectionOptions(name) -> { enabled, detail, maxRecipes?, legacyFilter? }
--   SetSectionOption(name, key, value [, scope]) defaults to account. Account nil inherits the account preset.
--   SetCharacterSectionOption(name, key, value) writes a character override. nil inherits the account options.
--   HasSectionOverride and ResetSectionOptions act on "account" (default) or "character".
--   detail = "summary"|"full" for detailSections, or "summary"|"reagents" for Professions.
--   maxRecipes is 1..200 for Professions. legacyFilter = "relevant"|"all" for Legacy.
--   IsSectionEnabled, IsDetailFull, ProfessionSettings (maxRecipes, detail), and GetLegacyFilter are shortcuts.
--   SnapshotOptions() records the account preset, optional characterPreset, and effective sections[name].
--   Collect stores the effective copy in report.options. Inspect report.options.sections for historical options.
--   Collectors may return section.scope = { trimmed = true } when collection or presentation hits a cap.
--   report.scope[name] records disabled, summary, filtered and trimmed as independent true-or-nil flags.
--   Off sections are informational and skipped. Reduced scope is independent of API and cache statuses.
--   Locale activation can use GetLocalePreference()/SetLocalePreference(value); nil means client language.

-- Account settings live in ForeverCharacterExportAccountDB. The character DB keeps snapshots, window and
-- launcher state, and its own section overrides, including settings carried over by migration.
Addon.sectionLabels = {}
for _, name in ipairs(Addon.order) do
    Addon.sectionLabels[name] = Addon:LDefault("section." .. name)
end

function Addon:SectionLabel(name)
    return self:L("section." .. name)
end

local LEGACY_DETAIL_SECTIONS = { legacy = true, spelldetails = true, planning = true }
Addon.detailSections = { "equipment", "bags", "bank", "quests", "skills", "legacy", "spelldetails", "planning" }
local DETAIL_SECTIONS = {}
for _, name in ipairs(Addon.detailSections) do DETAIL_SECTIONS[name] = true end
Addon.professionRecipeChoices = { 15, 50, 100, 200 }
Addon.presetChoices = { "compact", "standard", "full" }

-- Compact keeps the core character context for AI use. Bags are enabled at summary detail.
-- An omitted section stays off in Compact until explicitly enabled. Standard and Full enable every section.
local COMPACT_SECTIONS = {
    character = true, equipment = true, bags = true, quests = true,
    talents = true, spells = true, pet = true, skills = true,
}

local PRESETS = {
    compact = { enabledSections = COMPACT_SECTIONS, detail = "summary", professionDetail = "summary",
        maxRecipes = 15, legacyFilter = "relevant" },
    standard = { detail = "summary", professionDetail = "reagents", maxRecipes = 15, legacyFilter = "relevant" },
    full = { detail = "full", professionDetail = "reagents", maxRecipes = 200, legacyFilter = "all" },
}

local function db(self)
    return type(self.db) == "table" and self.db or nil
end

local function sectionOverrides(settings, name)
    local section = type(settings) == "table" and settings[name]
    return type(section) == "table" and section or nil
end

-- Old collectors only accepted positive whole recipe counts and capped them at 200.
local function validRecipeMax(value)
    return type(value) == "number" and value > 0 and value % 1 == 0
end

function Addon:InitializeSettings(character, account, legacyCharacter)
    self.db, self.accountDB = character, account
    if not PRESETS[account.preset] then account.preset = "standard" end
    if type(account.overrides) ~= "table" then account.overrides = {} end
    if type(character.overrides) ~= "table" then character.overrides = {} end
    if type(character.migratedOptions) == "table" then
        for name, migrated in pairs(character.migratedOptions) do
            if type(migrated) == "table" then
                local options = sectionOverrides(character.overrides, name) or {}
                for key, value in pairs(migrated) do
                    if options[key] == nil then options[key] = value end
                end
                character.overrides[name] = options
            end
        end
        character.migratedOptions = nil
    end
    if character.settingsMigrated then return end

    if legacyCharacter then
        local enabled = type(character.sections) == "table" and character.sections or {}
        local detail = type(character.detail) == "table" and character.detail or {}
        local professions = type(character.professions) == "table" and character.professions or {}
        local migrated = {}
        for _, name in ipairs(self.order) do
            local options = { enabled = enabled[name] ~= false }
            if LEGACY_DETAIL_SECTIONS[name] or (DETAIL_SECTIONS[name] and detail[name] ~= nil) then
                options.detail = (detail[name] == "full" or detail[name] == true) and "full" or "summary"
            end
            migrated[name] = options
        end
        migrated.legacy.legacyFilter = migrated.legacy.detail == "full" and "all" or "relevant"
        migrated.professions.detail = professions.detail == "summary" and "summary" or "reagents"
        migrated.professions.maxRecipes = validRecipeMax(professions.maxRecipes)
            and math.min(professions.maxRecipes, 200) or 15
        character.overrides = migrated
    end
    character.sections, character.detail, character.professions = nil, nil, nil
    character.settingsMigrated = true
end

function Addon:GetPreset()
    if self.collectionOptions then return self.collectionOptions.preset end
    local preset = self.accountDB and self.accountDB.preset
    return PRESETS[preset] and preset or "standard"
end

function Addon:SetPreset(preset)
    if not self.accountDB or not PRESETS[preset] then return false end
    self.accountDB.preset, self.accountDB.overrides = preset, {}
    return true
end

function Addon:GetLocalePreference()
    local code = self.accountDB and self.accountDB.locale
    return type(code) == "string" and code ~= "" and code or nil
end

function Addon:SetLocalePreference(code)
    if not self.accountDB or (code ~= nil and (type(code) ~= "string" or code == "")) then return false end
    self.accountDB.locale = code
    return true
end

function Addon:IsAutoSaveEnabled()
    return self.accountDB ~= nil and self.accountDB.autoSave == true
end

function Addon:SetAutoSaveEnabled(enabled)
    if not self.accountDB or type(enabled) ~= "boolean" then return false end
    self.accountDB.autoSave = enabled
    return true
end

-- Summarize the reports WoW loaded for this account without copying their full text.
-- A missing timestamp must not let an older, known capture masquerade as the latest.
function Addon:GetAccountExportSummary()
    if type(self.accountDB) ~= "table" then return nil, nil, true end
    local snapshots = self.accountDB.characterSnapshots
    if snapshots == nil then return 0 end
    if type(snapshots) ~= "table" then return nil, nil, true end

    local count, latest, missingTime, unreadable = 0, nil, false, false
    for guid, entry in pairs(snapshots) do
        if type(guid) == "string" and guid ~= "" and type(entry) == "table"
            and type(entry.name) == "string" and entry.name ~= ""
            and type(entry.report) == "string" and entry.report ~= "" then
            count = count + 1
            local at = entry.capturedAt
            if type(at) == "number" and at > 0 and at < math.huge and at == math.floor(at) then
                if not latest or at > latest then latest = at end
            else
                missingTime = true
            end
        else
            unreadable = true
        end
    end
    if missingTime then latest = nil end
    return count, latest, unreadable
end

local function validOption(name, key, value)
    if key == "enabled" then return value == nil or type(value) == "boolean" end
    if key == "detail" then
        if DETAIL_SECTIONS[name] then return value == nil or value == "summary" or value == "full" end
        if name == "professions" then return value == nil or value == "summary" or value == "reagents" end
    end
    if key == "legacyFilter" and name == "legacy" then
        return value == nil or value == "relevant" or value == "all"
    end
    if key == "maxRecipes" and name == "professions" then
        return value == nil or (validRecipeMax(value) and value <= 200)
    end
    return false
end

local function presetOptions(preset, name)
    local options = { enabled = preset.enabledSections == nil or preset.enabledSections[name] == true }
    if DETAIL_SECTIONS[name] then options.detail = preset.detail end
    if name == "legacy" then options.legacyFilter = preset.legacyFilter end
    if name == "professions" then
        options.detail, options.maxRecipes = preset.professionDetail, preset.maxRecipes
    end
    return options
end

function Addon:GetCharacterPreset()
    if self.collectionOptions then return self.collectionOptions.characterPreset end
    local preset = self.db and self.db.preset
    return PRESETS[preset] and preset or nil
end

function Addon:SetCharacterPreset(preset)
    if not self.db or not PRESETS[preset] then return false end
    local overrides = {}
    for _, name in ipairs(self.order) do overrides[name] = presetOptions(PRESETS[preset], name) end
    self.db.preset, self.db.overrides = preset, overrides
    return true
end

local function scopeDB(self, scope)
    if scope == "character" then return self.db end
    if scope == "account" or scope == nil then return self.accountDB end
end

local function applyOverrides(self, options, name, scope)
    local owner = scopeDB(self, scope)
    local overrides = sectionOverrides(owner and owner.overrides, name)
    if not overrides then return end
    for key in pairs(options) do
        local value = overrides[key]
        if value ~= nil and validOption(name, key, value) then options[key] = value end
    end
end

function Addon:GetAccountSectionOptions(name)
    local options = presetOptions(PRESETS[self:GetPreset()], name)
    applyOverrides(self, options, name, "account")
    return options
end

function Addon:GetSectionOptions(name)
    if self.collectionOptions then
        local options = self.collectionOptions.sections[name]
        if options then
            return { enabled = options.enabled, detail = options.detail, maxRecipes = options.maxRecipes,
                legacyFilter = options.legacyFilter }
        end
    end
    local options = self:GetAccountSectionOptions(name)
    applyOverrides(self, options, name, "character")
    return options
end

function Addon:HasSectionOverride(name, scope)
    local owner = scopeDB(self, scope)
    local overrides = sectionOverrides(owner and owner.overrides, name)
    return overrides ~= nil and next(overrides) ~= nil
end

function Addon:CountSectionOverrides(scope)
    local count = 0
    for _, name in ipairs(self.order) do
        if self:HasSectionOverride(name, scope) then count = count + 1 end
    end
    return count
end

function Addon:ResetSectionOptions(name, scope)
    local owner = scopeDB(self, scope)
    if not owner or not self.sectionLabels[name] then return false end
    if owner.overrides then owner.overrides[name] = nil end
    if scope == "character" and (not owner.overrides or next(owner.overrides) == nil) then owner.preset = nil end
    return true
end

function Addon:ResetAllSectionOptions(scope)
    local owner = scopeDB(self, scope)
    if not owner then return false end
    owner.overrides = {}
    if scope == "character" then owner.preset = nil end
    return true
end

function Addon:SetSectionOption(name, key, value, scope)
    local owner = scopeDB(self, scope)
    if not owner or not self.sectionLabels[name] or not validOption(name, key, value) then return false end
    if type(owner.overrides) ~= "table" then owner.overrides = {} end
    local options = sectionOverrides(owner.overrides, name) or {}
    options[key] = value
    owner.overrides[name] = next(options) and options or nil
    if scope == "character" and next(owner.overrides) == nil then owner.preset = nil end
    return true
end

function Addon:SetCharacterSectionOption(name, key, value)
    return self:SetSectionOption(name, key, value, "character")
end

-- Compatibility for existing collectors that expose caps in their result tables.
local TRIM_FLAGS = {
    trimmed = true, truncated = true, categoriesTruncated = true, entriesTruncated = true,
    itemsTruncated = true, nodesTruncated = true, reagentsTruncated = true, slotsTruncated = true,
    spellsTruncated = true, treesTruncated = true,
}

local function isTrimmed(node, depth, seen)
    if type(node) ~= "table" or depth > 10 or seen[node] then return false end
    seen[node] = true
    for key, value in pairs(node) do
        if TRIM_FLAGS[key] and (value == true or (type(value) == "number" and value > 0)) then return true end
        if key ~= "values" and isTrimmed(value, depth + 1, seen) then return true end
    end
    return false
end

function Addon:SectionScope(options, section)
    if options.enabled == false then return { disabled = true } end
    return {
        summary = options.detail == "summary" or nil,
        filtered = options.legacyFilter == "relevant" or nil,
        trimmed = isTrimmed(section, 0, {}) or nil,
    }
end

function Addon:ScopeText(scope, forReport)
    local translate = forReport and self.LDefault or self.L
    local labels = {}
    for _, name in ipairs({ "summary", "filtered", "trimmed" }) do
        if scope and scope[name] then labels[#labels + 1] = translate(self, "scope." .. name) end
    end
    if #labels > 0 then return translate(self, "scope.label", table.concat(labels, ", ")) end
end

function Addon:SnapshotOptions(exportPreset)
    local preset = PRESETS[exportPreset]
    local snapshot = { preset = preset and exportPreset or self:GetPreset(), sections = {} }
    if not preset then snapshot.characterPreset = self:GetCharacterPreset() end
    for _, name in ipairs(self.order) do
        snapshot.sections[name] = preset and presetOptions(preset, name) or self:GetSectionOptions(name)
    end
    return snapshot
end

function Addon:IsSectionEnabled(name)
    return self:GetSectionOptions(name).enabled
end

function Addon:SetSectionEnabled(name, enabled)
    return self:SetSectionOption(name, "enabled", enabled)
end

function Addon:SetAllSections(enabled, scope)
    for _, name in ipairs(self.order) do self:SetSectionOption(name, "enabled", enabled, scope) end
end

function Addon:IsDetailFull(name)
    return self:GetSectionOptions(name).detail == "full"
end

function Addon:SetDetailFull(name, full)
    local detail
    if full ~= nil then detail = full and "full" or "summary" end
    return self:SetSectionOption(name, "detail", detail)
end

function Addon:GetLegacyFilter()
    return self:GetSectionOptions("legacy").legacyFilter
end

function Addon:ProfessionSettings()
    local options = self:GetSectionOptions("professions")
    return options.maxRecipes, options.detail
end

function Addon:SetProfessionDetail(detail)
    return self:SetSectionOption("professions", "detail", detail)
end

function Addon:CycleProfessionMax(scope)
    local options = scope == "character" and self:GetSectionOptions("professions")
        or self:GetAccountSectionOptions("professions")
    local current = options.maxRecipes
    local choices, nextValue = self.professionRecipeChoices, nil
    for _, value in ipairs(choices) do
        if value > current then
            nextValue = value
            break
        end
    end
    nextValue = nextValue or choices[1]
    if self:SetSectionOption("professions", "maxRecipes", nextValue, scope) then return nextValue end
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

function Addon:IsSideRailOpen()
    local d = db(self)
    if d and type(d.ui) == "table" and d.ui.railCollapsed == true then return false end
    return true
end

function Addon:ToggleSideRail()
    local d = db(self)
    if not d then return true end
    if type(d.ui) ~= "table" then d.ui = {} end
    d.ui.railCollapsed = self:IsSideRailOpen()
    return not d.ui.railCollapsed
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

function Addon:FormatAge(capturedAt, now)
    return render(self, self.L, age(capturedAt, now or self:Now()))
end

local function snapshotData(snapshot)
    return type(snapshot) == "table" and type(snapshot.data) == "table" and snapshot.data
end

local function returnedNothing(result)
    if type(result) ~= "table" or type(result.values) ~= "table" then return false end
    for key in pairs(result.values) do
        if key ~= "n" then return false end
    end
    return true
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
        return "stale", text, message(live and "reason.bank_snapshot_unread" or "reason.bank_snapshot")
    end
    if type(live) == "table" then
        local level, text = unreadStatus(self:Tally(live))
        if level then return level, text end
        if live.tabListOk then return "ok", message("status.bank_no_tabs") end
        return "warn", message("status.bank_tabs_unread")
    end
    if section.snapshotNote then return "warn", message("status.bank_save_incomplete"), section.snapshotNote end
    if section.open == false and section.snapshotState and section.snapshotState.status == "not_collected" then
        return "action", message("status.bank_missing"), message("action.bank"), message("action.bank")
    end
end

local function flightStatus(self, section, reportTime)
    local snapshot = section.snapshot
    local data = snapshotData(snapshot)
    if data then
        if type(data.maps) ~= "table" or #data.maps == 0 then return "error", message("status.flight_bad_snapshot") end
        local _, issue = unreadStatus(self:Tally(section.lastAttempt))
        local oldest, newest
        for _, map in ipairs(data.maps) do
            local capturedAt = type(map) == "table" and map.capturedAt
            if type(capturedAt) == "number" then
                if not oldest or capturedAt < oldest then oldest = capturedAt end
                if not newest or capturedAt > newest then newest = capturedAt end
            end
        end
        local ageMessage = age(newest or snapshot.capturedAt, reportTime)
        if oldest and newest and oldest < newest then
            local oldestMessage = age(oldest, reportTime)
            if ageMessage[1] ~= oldestMessage[1] or ageMessage[2] ~= oldestMessage[2] then
                ageMessage = message("age.range", ageMessage, oldestMessage)
            end
        end
        local text = message("status.flight_snapshot", ageMessage)
        if issue then text = message("status.with_issue", text, issue) end
        return "stale", text, message("reason.flight_snapshot")
    end
    if section.lastAttempt then
        local level, text = unreadStatus(self:Tally(section.lastAttempt))
        if level then return level, text, section.lastAttempt.reason end
    elseif type(snapshot) == "table" and snapshot.status == "not_collected" then
        return "action", message("status.flight_missing"), message("action.flight"), message("action.flight")
    end
end

local function legacyStatus(self, section)
    local challenges = type(section.challenges) == "table" and section.challenges
    local visibility = challenges and type(challenges.visibility) == "table" and challenges.visibility
    local visState = visibility and type(visibility.state) == "table" and visibility.state
    if visState and visState.status == "not_collected"
        and type(visState.reason) == "string"
        and visState.reason:find("Blizzard challenge search has no results", 1, true) then
        local counts = self:Tally(section)
        explainState(counts, {}, visState, "not_collected")
        local level, issue = unreadStatus(counts)
        if challenges.legacyLocked then
            if level then return level, issue, message("reason.legacy_locked") end
            return "ok", message("status.ok"), message("reason.legacy_locked")
        end
        if level then
            return level, issue, message("reason.legacy_open_window"), message("action.legacy")
        end
        return "action", message("status.open_window"), message("reason.legacy_open_window"),
            message("action.legacy")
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
        local reason = closed and message("reason.recipe_snapshot") or nil
        return "stale", issue and message("status.with_issue", text, issue) or text, reason, action
    end
    if closed then
        if level then return level, issue, nil, action end
        if action then return "action", message("status.recipe_missing"), action, action end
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

local function explainEquipmentSlot(counts, seen, slot)
    if type(slot) ~= "table" then return end
    local spell = slot.spell
    if type(spell) == "table" and spell.api == "C_Item.GetItemSpell"
        and (returnedNothing(spell) or spell.reason == "item spell unavailable") then
        explainState(counts, seen, spell, "not_collected")
    end
    local stats = slot.stats
    if slot.isAmmo and type(stats) == "table" and stats.status == "not_collected"
        and stats.reason == "item link unavailable" then
        explainState(counts, seen, stats, "not_collected")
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
    elseif name == "equipment" then
        for _, slot in ipairs(section.slots or {}) do explainEquipmentSlot(counts, seen, slot) end
        explainEquipmentSlot(counts, seen, section.ammo)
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
        for _, spell in ipairs(section.spells or {}) do
            if type(spell) == "table" then
                if type(spell.cost) == "table" and spell.cost.api == "C_Spell.GetSpellPowerCost"
                    and returnedNothing(spell.cost) then
                    explainState(counts, seen, spell.cost, "not_collected")
                end
                check(spell.description)
            end
        end
        for _, item in ipairs(section.items or {}) do
            explainEquipmentSlot(counts, seen, item)
            if type(item) == "table" then check(item.spellDescription) end
        end
        if missing then
            return message("status.spell_description_missing"), blank and message("reason.spell_description_blank")
                or message("reason.spell_description_missing")
        end
    end
    return note, detail
end

local WINDOW_STATUS = {
    bank = bankStatus,
    flightpaths = flightStatus,
    legacy = legacyStatus,
    professions = professionStatus,
}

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
    local gapReason = note and (reason and message("reason.status_and_reason", note, reason) or note) or reason
    local level, text = unreadStatus(counts)
    if level then
        -- Keep a real failure visible even when the same section has an expected gap.
        return level, text, gapReason
    end
    if counts.ok == 0 and counts.empty > 0 then return "ok", message("status.empty"), gapReason end
    return "ok", message("status.ok"), gapReason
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
            scopeText = self:ScopeText(report and report.scope and report.scope[name]),
        }
    end
    return result
end

function Addon:NeedsAction(report, forReport)
    local translate = forReport == true and self.LDefault or self.L
    local result = {}
    local sections = report and report.sections or {}
    for _, name in ipairs(self.order) do
        local options = report and report.options and report.options.sections[name]
        if WINDOW_STATUS[name] and (not options or options.enabled) then
            local _, _, _, action = sectionStatus(self, name, sections[name])
            if action then result[#result + 1] = render(self, translate, action) end
        end
    end
    return result
end
