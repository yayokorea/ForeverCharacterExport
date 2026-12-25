-- Mocked contract tests for Settings.lua and the Core/Export parts it drives (not a WoW runtime).
-- luacheck: read globals WithGlobals
-- luacheck: globals AddonUnderTest Tests ForeverCharacterExportDB ForeverCharacterExportAccountDB
local Addon = AddonUnderTest

local function withDb(db, fn)
    local savedDb, savedAccount, savedReport = Addon.db, Addon.accountDB, Addon.lastReport
    Addon.db, Addon.accountDB = db, nil
    if db then Addon:InitializeSettings(db, {}, false) end
    local ok, err = pcall(fn)
    Addon.db, Addon.accountDB, Addon.lastReport = savedDb, savedAccount, savedReport
    if not ok then error(err, 0) end
end

local function freshDb()
    return { snapshots = {}, minimap = {}, window = {}, ui = {} }
end

local function has(text, needle)
    assert(string.find(text, needle, 1, true), "missing '" .. needle .. "' in:\n" .. text)
end

Tests["settings.logout_saves_full_reports_for_distinct_characters"] = function()
    withDb(freshDb(), function()
        local account = Addon.accountDB
        local guid, name, realm, now = "Player-1-01", "Hunter", "Realm A", 100
        WithGlobals({
            UnitGUID = function(unit) assert(unit == "player") return guid end,
            UnitName = function() return name, realm end,
            GetRealmName = function() return "" end,
            GetServerTime = function() return now end,
        }, function()
            assert(Addon:SetPreset("compact"))
            assert(Addon:SetCharacterSectionOption("bags", "enabled", false))
            local manual = Addon:Collect()
            Addon.Dispatch(nil, "PLAYER_LOGOUT")
            assert(account.characterSnapshots == nil, "autosave is opt-in")
            assert(Addon:SetAutoSaveEnabled(true))
            Addon.Dispatch(nil, "PLAYER_LOGOUT")
            local first = account.characterSnapshots[guid]
            assert(first.name == name and first.realm == realm and first.capturedAt == now)
            has(first.report, "# collection preset: full")
            has(first.report, "## bags")
            assert(not first.report:find("# excluded from this report", 1, true))
            assert(Addon.lastReport == manual and Addon:GetPreset() == "compact")

            -- The account table lives across character changes, even when the name is the same.
            guid, realm, now = "Player-2-01", "Realm B", 200
            Addon:InitializeSettings(freshDb(), account, false)
            Addon.Dispatch(nil, "PLAYER_LOGOUT")
            assert(account.characterSnapshots[guid].realm == realm)
            assert(account.characterSnapshots["Player-1-01"] == first)

            -- A later logout/reload updates one record. An older timestamp cannot replace it.
            guid, realm, now = "Player-1-01", "Realm A", 300
            Addon.Dispatch(nil, "PLAYER_LOGOUT")
            local latest = account.characterSnapshots[guid]
            assert(latest ~= first and latest.capturedAt == now)
            now = 299
            Addon.Dispatch(nil, "PLAYER_LOGOUT")
            assert(account.characterSnapshots[guid] == latest)
            assert(Addon:SetAutoSaveEnabled(false))
            now = 400
            Addon.Dispatch(nil, "PLAYER_LOGOUT")
            assert(account.characterSnapshots[guid] == latest)
        end)
    end)
end

Tests["settings.logout_preserves_equipment_until_the_player_actually_unequips_it"] = function()
    withDb(freshDb(), function()
        local account = Addon.accountDB
        local guid, now, helm = "Player-1-Gear", 100, 123
        local slots, nextSlot = { HeadSlot = 1 }, 2
        WithGlobals({
            UnitGUID = function() return guid end,
            UnitName = function() return "Hunter" end,
            GetServerTime = function() return now end,
            C_PaperDollInfo = { GetInventorySlotInfo = function(name)
                if not slots[name] then slots[name], nextSlot = nextSlot, nextSlot + 1 end
                return slots[name]
            end },
            GetInventoryItemID = function(_, slot) return slot == 1 and helm or nil end,
        }, function()
            Addon.Dispatch(nil, "PLAYER_ENTERING_WORLD")
            assert(nextSlot == 2, "do not scan equipment while Account Export is disabled")
            Addon:SetAutoSaveEnabled(true)
            Addon.Dispatch(nil, "PLAYER_LOGOUT") -- /reload with readable gear
            local saved = account.characterSnapshots[guid]
            has(saved.report, "Equipped 1/19")
            Addon.Dispatch(nil, "PLAYER_ENTERING_WORLD")
            now, helm = 101, nil -- client clears the slots without an equipment change
            Addon.Dispatch(nil, "PLAYER_LEAVING_WORLD")
            Addon.Dispatch(nil, "PLAYER_EQUIPMENT_CHANGED", 1, false) -- late notification during teardown
            Addon.Dispatch(nil, "PLAYER_LOGOUT")
            assert(account.characterSnapshots[guid] == saved, "logout overwrote equipped gear with empty slots")
            assert(account.characterSnapshotAttempts[guid].capturedAt == now)

            now, helm = 102, 123
            Addon.Dispatch(nil, "PLAYER_ENTERING_WORLD")
            helm = nil
            Addon.Dispatch(nil, "PLAYER_EQUIPMENT_CHANGED", 1, false)
            Addon.Dispatch(nil, "PLAYER_LOGOUT")
            assert(account.characterSnapshots[guid].capturedAt == now and not account.characterSnapshotAttempts[guid])
            has(account.characterSnapshots[guid].report, "Equipped 0/19")

            -- A first login with no readable gear history can still return a fully zeroed player.
            now, guid = 103, "Player-2-Gear"
            WithGlobals({
                UnitXPMax = function() return 0 end,
                UnitStat = function() return 0, 0, 0, 0 end,
            }, function()
                Addon.Dispatch(nil, "PLAYER_LOGOUT")
                assert(not account.characterSnapshots[guid])
                assert(account.characterSnapshotAttempts[guid].capturedAt == now)
            end)
        end)
    end)
end

Tests["settings.logout_rejects_zero_xp_max_below_cap_but_allows_zero_xp_and_max_level"] = function()
    withDb(freshDb(), function()
        local account = Addon.accountDB
        local guid, now, level, xpMax = "Player-1-XP", 100, 24, 20000
        WithGlobals({
            UnitGUID = function() return guid end,
            UnitName = function() return "Hunter" end,
            GetServerTime = function() return now end,
            UnitLevel = function() return level end,
            UnitXP = function() return 0 end,
            UnitXPMax = function() return xpMax end,
            GetMaxPlayerLevel = function() return 60 end,
        }, function()
            Addon:SetAutoSaveEnabled(true)
            Addon.Dispatch(nil, "PLAYER_LOGOUT")
            local saved = account.characterSnapshots[guid]
            has(saved.report, "level: 24")
            now, level, xpMax = 101, 23, 0
            Addon.Dispatch(nil, "PLAYER_LOGOUT")
            assert(account.characterSnapshots[guid] == saved, "logout overwrote leveling progress with 0/0 XP")
            assert(account.characterSnapshotAttempts[guid].capturedAt == now)

            now, level = 102, 60
            Addon.Dispatch(nil, "PLAYER_LOGOUT")
            assert(account.characterSnapshots[guid].capturedAt == now and not account.characterSnapshotAttempts[guid])
            has(account.characterSnapshots[guid].report, "level: 60")
        end)
    end)
end

Tests["settings.account_export_summary_handles_empty_and_unreadable_records_without_mutation"] = function()
    withDb(nil, function()
        local count, _, unreadable = Addon:GetAccountExportSummary()
        assert(count == nil and unreadable)
    end)
    withDb(freshDb(), function()
        local account = Addon.accountDB
        local count, latest, unreadable = Addon:GetAccountExportSummary()
        assert(count == 0 and not latest and not unreadable and account.characterSnapshots == nil)
        account.characterSnapshots = "corrupt"
        count, latest, unreadable = Addon:GetAccountExportSummary()
        assert(count == nil and not latest and unreadable and account.characterSnapshots == "corrupt")
        local first = { name = "Hunter", realm = "A", capturedAt = 101, report = "account report A" }
        local other = { name = "Hunter", realm = "B", capturedAt = 202, report = "account report B" }
        account.characterSnapshots = { ["Player-1-AB"] = first, ["Player-2-CD"] = other }
        count, latest, unreadable = Addon:GetAccountExportSummary()
        assert(count == 2 and latest == 202 and not unreadable)
        account.characterSnapshots["Player-3-EF"] = { name = "Missing report", capturedAt = 303 }
        count, latest, unreadable = Addon:GetAccountExportSummary()
        assert(count == 2 and latest == 202 and unreadable)
        for _, invalid in ipairs({ false, 0, -1, "999", 3.5, math.huge, 0 / 0 }) do
            other.capturedAt = invalid
            count, latest = Addon:GetAccountExportSummary()
            assert(count == 2 and not latest)
        end
        other.capturedAt = nil
        count, latest = Addon:GetAccountExportSummary()
        assert(count == 2 and not latest and other.report == "account report B")
    end)
end

Tests["settings.sections_default_on_and_persist_in_account_db"] = function()
    withDb(freshDb(), function()
        for _, name in ipairs(Addon.order) do assert(Addon:IsSectionEnabled(name), name) end
        assert(Addon:SetSectionEnabled("legacy", false))
        assert(Addon.accountDB.overrides.legacy.enabled == false and not Addon:IsSectionEnabled("legacy"))
        assert(Addon:IsSectionEnabled("planning"))
        assert(Addon:SetSectionEnabled("legacy", true) and Addon:IsSectionEnabled("legacy"))
        Addon:SetAllSections(false)
        for _, name in ipairs(Addon.order) do assert(not Addon:IsSectionEnabled(name)) end
        Addon:SetAllSections(true)
        for _, name in ipairs(Addon.order) do assert(Addon:IsSectionEnabled(name)) end
        assert(Addon.db.sections == nil)
    end)
end

Tests["settings.without_db_everything_is_on_and_setters_report_failure"] = function()
    withDb(nil, function()
        assert(Addon:IsSectionEnabled("legacy"))
        assert(Addon:SetSectionEnabled("legacy", false) == false)
        assert(Addon:SetDetailFull("legacy", true) == false)
        assert(Addon:LeftClickAction() == "window")
    end)
end

Tests["settings.detail_toggle_updates_legacy_collectors_without_leaking_state"] = function()
    withDb(freshDb(), function()
        local detail = Addon.detail
        assert(not Addon:IsDetailFull("spelldetails"))
        Addon:SetDetailFull("spelldetails", true)
        assert(Addon.accountDB.overrides.spelldetails.detail == "full")
        local report = Addon:Collect()
        assert(report.sections.spelldetails.detail == "full")
        assert(Addon.detail == detail and Addon.db.detail == nil)
        Addon:SetDetailFull("spelldetails", false)
        assert(Addon.accountDB.overrides.spelldetails.detail == "summary" and not Addon:IsDetailFull("spelldetails"))
    end)
end

Tests["settings.professions_values_match_what_the_collector_reads"] = function()
    withDb(freshDb(), function()
        local max, detail = Addon:ProfessionSettings()
        assert(max == 15 and detail == "reagents")
        Addon:SetProfessionDetail("summary")
        assert(Addon.accountDB.overrides.professions.detail == "summary")
        assert(Addon:CycleProfessionMax() == 50 and Addon:CycleProfessionMax() == 100
            and Addon:CycleProfessionMax() == 200 and Addon:CycleProfessionMax() == 15)
        local section = Addon:Collect().sections.professions
        assert(section.limits.detail == "summary" and section.limits.maxRecipes == 15)
        Addon:CycleProfessionMax()
        assert(Addon:Collect().sections.professions.limits.maxRecipes == 50)
        assert(Addon.db.professions == nil)
    end)
end

Tests["settings.left_click_action_toggles"] = function()
    withDb(freshDb(), function()
        assert(Addon:LeftClickAction() == "window")
        assert(Addon:ToggleLeftClickAction() == "export" and Addon:LeftClickAction() == "export")
        assert(Addon:ToggleLeftClickAction() == "window")
    end)
end

Tests["settings.migrates_existing_characters_and_gives_new_characters_account_defaults"] = function()
    withDb(nil, function()
        local old = {
            schema = 1, sections = { legacy = false }, detail = { planning = true, legacy = "full",
                spelldetails = "summary" }, professions = { maxRecipes = 500, detail = "summary" },
            snapshots = { bank = { capturedAt = 42 } }, window = { width = 640 }, minimap = { hide = true },
            ui = { leftClick = "export" },
        }
        local shared = { preset = "full", locale = "koKR", overrides = { pet = { enabled = false } } }
        WithGlobals({ ForeverCharacterExportDB = old, ForeverCharacterExportAccountDB = shared }, function()
            Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
            assert(Addon.db == old and Addon.accountDB == shared)
            assert(not Addon:IsSectionEnabled("legacy") and Addon:IsDetailFull("legacy"))
            assert(Addon:GetLegacyFilter() == "all")
            assert(Addon:IsDetailFull("planning") and not Addon:IsDetailFull("spelldetails"))
            assert(Addon:IsSectionEnabled("pet"), "old implicit enabled choice survives a shared override")
            assert(Addon:GetSectionOptions("professions").maxRecipes == 200)
            assert(Addon:GetSectionOptions("professions").detail == "summary")
            assert(old.sections == nil and old.detail == nil and old.professions == nil)
            assert(old.snapshots.bank.capturedAt == 42 and old.window.width == 640 and old.minimap.hide)
            assert(Addon:LeftClickAction() == "export" and Addon:GetLocalePreference() == "koKR")
            local migrated = old.overrides
            Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
            assert(migrated == old.overrides and not Addon:IsSectionEnabled("legacy"))

            ForeverCharacterExportDB = { schema = 1, sections = "bad", detail = 5 }
            Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
            assert(not Addon:IsDetailFull("planning"), "old implicit summary survives the Full preset")
            assert(Addon:GetSectionOptions("professions").maxRecipes == 15)
            assert(type(Addon.db.window) == "table" and type(Addon.db.snapshots) == "table")

            ForeverCharacterExportDB = nil
            Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
            assert(Addon.db ~= old and next(Addon.db.overrides) == nil)
            assert(next(Addon.db.snapshots) == nil and not Addon.db.minimap.hide)
            assert(Addon:GetLocalePreference() == "koKR" and Addon:LeftClickAction() == "window")
            assert(Addon:IsSectionEnabled("legacy") and Addon:IsDetailFull("spelldetails"))
            assert(not Addon:IsSectionEnabled("pet"))
            Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
            assert(next(Addon.db.overrides) == nil)
        end)
    end)
end

Tests["settings.presets_custom_overrides_and_inherit"] = function()
    withDb(freshDb(), function()
        local function profession(maxRecipes, detail)
            local options = Addon:GetSectionOptions("professions")
            assert(options.maxRecipes == maxRecipes and options.detail == detail)
        end
        assert(Addon:GetPreset() == "standard")
        for _, name in ipairs({ "quests", "bags", "bank", "skills", "equipment" }) do
            assert(not Addon:IsDetailFull(name))
            assert(Addon:SetDetailFull(name, true) and Addon:IsDetailFull(name), name)
        end
        profession(15, "reagents")
        assert(Addon:SetPreset("compact"))
        profession(15, "summary")
        assert(Addon:GetLegacyFilter() == "relevant")
        assert(Addon:SetSectionOption("legacy", "legacyFilter", "all"))
        assert(Addon:GetLegacyFilter() == "all" and not Addon:IsDetailFull("legacy"))
        assert(not Addon:SetSectionOption("professions", "maxRecipes", 201))
        assert(not Addon:SetSectionOption("legacy", "maxRecipes", 50))
        assert(not Addon:SetSectionOption("unknown", "enabled", false))
        assert(Addon:SetSectionOption("legacy", "legacyFilter", nil))
        assert(Addon:GetLegacyFilter() == "relevant" and not Addon:HasSectionOverride("legacy"))
        assert(Addon:SetSectionEnabled("legacy", false))
        assert(Addon:SetPreset("full"))
        profession(200, "reagents")
        assert(Addon:IsDetailFull("planning") and Addon:IsSectionEnabled("legacy"))
        for _, name in ipairs({ "quests", "bags", "bank", "skills", "equipment" }) do
            assert(Addon:IsDetailFull(name), name)
        end
        assert(Addon:GetLegacyFilter() == "all" and not Addon:HasSectionOverride("legacy"))
        assert(Addon:SetDetailFull("legacy", false) and Addon:HasSectionOverride("legacy"))
        assert(Addon:ResetSectionOptions("legacy") and Addon:IsDetailFull("legacy"))
        assert(not Addon:HasSectionOverride("legacy"))
        assert(Addon:SetLocalePreference("frFR") and Addon:SetPreset("standard"))
        assert(Addon:GetLocalePreference() == "frFR")
        assert(Addon:SetLocalePreference(nil) and Addon:GetLocalePreference() == nil)
    end)
end

Tests["settings.character_overrides_inherit_per_key_and_reset_only_the_selected_scope"] = function()
    withDb(nil, function()
        local account, first, second = {}, freshDb(), freshDb()
        Addon:InitializeSettings(first, account, false)
        assert(Addon:SetSectionOption("bags", "detail", "full"))
        assert(Addon:SetSectionOption("bags", "enabled", false))
        assert(Addon:SetCharacterSectionOption("bags", "detail", "summary"))
        assert(Addon:SetCharacterSectionOption("bags", "enabled", true))
        assert(not Addon:IsDetailFull("bags") and Addon:IsSectionEnabled("bags"))
        assert(Addon:GetAccountSectionOptions("bags").detail == "full")

        Addon:InitializeSettings(second, account, false)
        assert(Addon:IsDetailFull("bags") and not Addon:IsSectionEnabled("bags"))
        assert(not Addon:HasSectionOverride("bags", "character"))
        assert(Addon:SetCharacterSectionOption("bags", "enabled", false))
        assert(Addon:ResetSectionOptions("bags", "account"))
        assert(not Addon:IsSectionEnabled("bags"), "explicit false survives account reset")
        assert(Addon:GetAccountSectionOptions("bags").enabled)
        assert(Addon:SetSectionOption("bags", "detail", "full"))

        Addon:InitializeSettings(first, account, false)
        assert(not Addon:IsDetailFull("bags") and Addon:IsSectionEnabled("bags"))
        assert(Addon:SetCharacterSectionOption("bags", "detail", nil))
        assert(Addon:IsDetailFull("bags") and Addon:HasSectionOverride("bags", "character"))
        assert(Addon:ResetSectionOptions("bags", "character"))
        assert(Addon:IsDetailFull("bags") and Addon:HasSectionOverride("bags", "account"))

        assert(Addon:SetCharacterPreset("full"))
        assert(Addon:GetPreset() == "standard" and Addon:GetCharacterPreset() == "full")
        assert(Addon:SetPreset("compact"))
        assert(Addon:IsDetailFull("bags"), "account preset preserves character options")
        local snapshot = Addon:SnapshotOptions()
        assert(snapshot.preset == "compact" and snapshot.characterPreset == "full" and snapshot.sections.bags.enabled)
        Addon:InitializeSettings(second, account, false)
        assert(Addon:GetCharacterPreset() == nil and not Addon:IsDetailFull("bags"))
        assert(not Addon:IsSectionEnabled("bags"))
    end)
end

Tests["settings.compact_enables_core_sections_with_manual_overrides"] = function()
    withDb(freshDb(), function()
        local compact = {
            character = true, equipment = true, bags = true, quests = true,
            talents = true, spells = true, pet = true, skills = true,
        }
        assert(Addon:SetPreset("compact"))
        for _, name in ipairs(Addon.order) do
            assert(Addon:IsSectionEnabled(name) == (compact[name] == true), name)
        end
        assert(not Addon:IsDetailFull("bags"))
        assert(Addon:SetSectionEnabled("bank", true) and Addon:IsSectionEnabled("bank"))
        assert(Addon:SetCharacterSectionOption("quests", "enabled", false))
        assert(not Addon:IsSectionEnabled("quests"))
        local account = Addon.accountDB
        Addon:InitializeSettings(freshDb(), account, false)
        assert(Addon:IsSectionEnabled("bank") and Addon:IsSectionEnabled("quests"))
        assert(not Addon:IsSectionEnabled("legacy"))
        assert(Addon:SetSectionOption("bank", "enabled", nil) and not Addon:IsSectionEnabled("bank"))
        assert(Addon:SetCharacterSectionOption("bank", "enabled", true) and Addon:IsSectionEnabled("bank"))
        assert(Addon:ResetSectionOptions("bank", "character") and not Addon:IsSectionEnabled("bank"))

        local old = { sections = { spells = false }, detail = { legacy = "full" } }
        Addon:InitializeSettings(old, account, true)
        assert(not Addon:IsSectionEnabled("spells"))
        assert(Addon:IsSectionEnabled("legacy") and Addon:IsDetailFull("legacy"))
        assert(Addon:ResetSectionOptions("legacy", "character") and not Addon:IsSectionEnabled("legacy"))

        Addon:InitializeSettings(freshDb(), account, false)
        assert(Addon:SetPreset("standard") and not Addon:IsDetailFull("bags"))
        for _, name in ipairs(Addon.order) do assert(Addon:IsSectionEnabled(name), name) end
        assert(Addon:SetPreset("full") and Addon:IsDetailFull("bags"))
        for _, name in ipairs(Addon.order) do assert(Addon:IsSectionEnabled(name), name) end
    end)
end

Tests["settings.previous_grandfathered_options_become_editable_character_overrides"] = function()
    withDb(nil, function()
        local character = { settingsMigrated = true, migratedOptions = { quests = { enabled = false },
            legacy = { detail = "summary" } }, overrides = { legacy = { enabled = false } } }
        local account = { preset = "full" }
        Addon:InitializeSettings(character, account, true)
        assert(character.migratedOptions == nil)
        assert(not Addon:IsSectionEnabled("quests") and not Addon:IsSectionEnabled("legacy"))
        assert(not Addon:IsDetailFull("legacy"))
        assert(Addon:SetCharacterSectionOption("legacy", "detail", nil))
        Addon:InitializeSettings(character, account, true)
        assert(Addon:IsDetailFull("legacy") and not Addon:IsSectionEnabled("legacy"))
    end)
end

Tests["settings.disabled_section_is_never_silently_skipped"] = function()
    withDb(freshDb(), function()
        Addon:SetSectionEnabled("legacy", false)
        local called = false
        local original = Addon.collectors.legacy
        Addon.collectors.legacy = function() called = true return {} end
        local ok, report = pcall(function() return Addon:Collect() end)
        Addon.collectors.legacy = original
        assert(ok, report)
        assert(not called, "a disabled collector must not run")
        local section = report.sections.legacy
        assert(section.disabled == true and section.info == true and section.status == "not_collected")
        assert(report.disabled[1] == "legacy")
        assert(report.scope.legacy.disabled and not report.scope.legacy.summary and not report.scope.legacy.trimmed)
        local text = Addon:Report(report, false)
        has(text, "# excluded from this report (not collected): legacy")
        assert(not text:find("## legacy", 1, true), "normal report must omit disabled section bodies")
        has(text, "legacy")
        -- not counted as an unread value
        local counts = Addon:Tally(section)
        assert(counts.not_collected == 0)
        assert(not string.find(text, "- legacy: not_collected", 1, true))
    end)
end

Tests["settings.previous_snapshot_keeps_options_scope_and_failures"] = function()
    withDb(freshDb(), function()
        Addon:SetPreset("compact")
        Addon:SetSectionEnabled("legacy", true)
        Addon:SetSectionEnabled("pet", false)
        local collect = Addon.collectors.legacy
        local format = Addon.formatters.legacy
        Addon.collectors.legacy = function(self)
            -- A collection-time lookup sees exactly what was recorded on the report.
            assert(self:GetLegacyFilter() == "relevant")
            return { scope = { trimmed = true }, result = self:State("restricted", "mock restricted reading") }
        end
        Addon.formatters.legacy = function(self, _, out)
            out:Add("Filter at collection: " .. self:GetLegacyFilter())
        end
        local ok, err = pcall(function()
            local report = Addon:Collect()
            assert(report.options.preset == "compact" and report.options.sections.legacy.detail == "summary")
            assert(report.options.sections.pet.enabled == false and report.scope.pet.disabled)
            assert(report.scope.legacy.summary and report.scope.legacy.filtered and report.scope.legacy.trimmed)
            assert(Addon:Tally(report.sections.legacy).restricted == 1)
            assert(Addon:Tally(report.sections.pet).not_collected == 0)
            Addon:SetPreset("full")
            assert(Addon:GetLegacyFilter() == "all" and Addon:IsSectionEnabled("pet"))
            assert(Addon.lastReport == report)
            local last = Addon:Report(report, true)
            has(last, "# collection preset: custom (base: compact)")
            has(last, "Scope: Summary detail, Relevant Legacy categories, Trimmed at a limit")
            has(last, "Filter at collection: relevant")
            has(last, "[Game read restrictions]")
            assert(not last:find("## pet", 1, true))
            local diag = Addon:Export(report, true)
            has(diag, '["preset"] = "compact"')
            has(diag, '["legacyFilter"] = "relevant"')
            has(diag, '["trimmed"] = true')
            assert(Addon:GetLegacyFilter() == "all")
        end)
        Addon.collectors.legacy, Addon.formatters.legacy = collect, format
        assert(ok, err)
    end)
end

local function summary(report)
    local by = {}
    local entries = Addon:SectionSummary(report)
    assert(#entries == #Addon.order)
    for index, entry in ipairs(entries) do
        assert(entry.name == Addon.order[index])
        by[entry.name] = entry
    end
    return by
end

local function result(status, api, value)
    if status == "ok" then return { status = status, api = api, values = { n = 1, value } } end
    return { status = status, api = api, reason = "mocked " .. status }
end

Tests["settings.locale_lookup_merge_fallback_and_formatting"] = function()
    local locales = Addon.locales
    local savedAccount = Addon.accountDB
    Addon.locales = { enUS = locales.enUS }
    Addon.accountDB = {}
    local ok, err = pcall(function()
        WithGlobals({ GetLocale = function() return "esMX" end }, function()
            Addon:RegisterLocale("esES", { ["btn.close"] = "Cerrar", ["btn.recipe_count"] = "%d recetas" })
            Addon:RegisterLocale("esES", { ["btn.export"] = "Exportar" })
            Addon:RegisterLocale("esMX", { ["btn.export"] = "Exportar ahora" })
            assert(Addon:GetActiveLocale() == "esMX")
            assert(Addon:L("btn.export") == "Exportar ahora" and Addon:L("btn.close") == "Cerrar")
            assert(Addon:L("btn.recipe_count", 50) == "50 recetas")
            assert(Addon:L("btn.recipe_count") == "%d recetas")
            assert(Addon:L("btn.recipe_count", {}) == "%d recetas")
            assert(Addon:L("tab.result") == "Result")
            assert(Addon:L("missing.key") == "missing.key")
            assert(Addon:LDefault("btn.recipe_count", 50) == "50")
            assert(Addon:LDefault("btn.export") == "Export")
            assert(Addon:SetLocaleOverride("enGB"))
            assert(Addon:GetActiveLocale() == "enGB" and Addon:L("btn.export") == "Export")
            assert(not Addon:SetLocaleOverride("unknown") and Addon:GetLocalePreference() == "enGB")
            assert(Addon:L("btn.close") == "X")
            assert(Addon:SetLocaleOverride(nil))
            assert(Addon:GetActiveLocale() == "esMX")
        end)
        WithGlobals({ GetLocale = false }, function()
            assert(Addon:GetActiveLocale() == "enUS")
        end)
        local keys = Addon:GetLocaleKeys()
        for i = 2, #keys do assert(keys[i - 1] < keys[i]) end
        for _, name in ipairs(Addon.order) do
            assert(locales.enUS["section." .. name] == Addon.sectionLabels[name])
        end
    end)
    Addon.locales, Addon.accountDB = locales, savedAccount
    assert(ok, err)
end

Tests["settings.localized_summary_and_actions_keep_reports_in_english"] = function()
    withDb(freshDb(), function()
        local locales, override = Addon.locales, Addon:GetLocalePreference()
        Addon.locales = { enUS = locales.enUS }
        Addon:RegisterLocale("esES", {
            ["section.bank"] = "Banco",
            ["status.ok"] = "Bien",
            ["status.bank_missing"] = "Falta el banco",
            ["status.flight_snapshot"] = "Mapa guardado (%s)",
            ["age.minutes"] = "hace %d minutos",
            ["reason.flight_snapshot"] = "Las horas pueden variar.",
            ["action.bank"] = "Abre el banco.",
        })
        assert(Addon:SetLocaleOverride("esMX"))
        local ok, err = pcall(function()
            local report = {
                startedAt = result("ok", "GetServerTime", 100000),
                sections = {
                    character = {},
                    bank = { open = false, snapshotState = { status = "not_collected" } },
                    flightpaths = { snapshot = { capturedAt = 98800, data = { maps = {
                        { mapID = 1, capturedAt = 98800, nodes = {} },
                    } } } },
                },
            }
            local by = summary(report)
            assert(Addon:SectionLabel("bank") == "Banco" and Addon.sectionLabels.bank == "Bank")
            assert(by.character.text == "Bien" and by.character.reportText == "OK" and by.character.isNormal)
            assert(by.bank.text == "Falta el banco" and by.bank.reportText == "Bank not collected")
            assert(by.flightpaths.text == "Mapa guardado (hace 20 minutos)")
            assert(by.flightpaths.reason == "Las horas pueden variar.")
            assert(by.flightpaths.reportReason == "Using saved flight path snapshots. Capture times may differ by map.")
            assert(Addon:NeedsAction(report)[1] == "Abre el banco.")
            assert(Addon:NeedsAction(report, true)[1] == "Open the bank and export again.")
            local text = Addon:Report(report, false)
            has(text, "## character\n")
            has(text, "## bank  [Bank not collected]")
            has(text, "## flightpaths  [Saved (20m)]")
            has(text, by.flightpaths.reportReason)
            has(text, "Open the bank and export again.")
            assert(not text:find("Abre el banco.", 1, true))
        end)
        Addon.locales = locales
        assert(Addon:SetLocaleOverride(override))
        assert(ok, err)
    end)
end

Tests["settings.summary_distinguishes_unread_unsupported_error_and_empty"] = function()
    local report = { sections = {} }
    local ok = { status = "ok", api = "A", values = { n = 1, 1 } }
    local missing = { status = "unsupported", api = "B", reason = "x" }
    local failed = { status = "error", api = "C", reason = "x" }
    local unread = { status = "not_collected", api = "D", reason = "x" }
    report.sections = {
        character = { a = ok },
        equipment = { a = ok, b = unread },
        bags = { a = missing },
        bank = { a = failed },
        quests = { status = "unsupported", reason = "x" },
        talents = { status = "error", reason = "x" },
        spells = { status = "not_collected", reason = "x" },
        pet = { status = "not_collected", reason = "off", info = true, disabled = true },
        actionbars = { a = ok, b = missing, c = failed },
        currency = { status = "empty", reason = "empty list" },
    }
    local by = summary(report)
    assert(by.character.level == "ok" and by.character.text == "OK" and by.character.isNormal)
    assert(by.equipment.level == "warn" and by.equipment.text == "Partially collected")
    assert(by.bags.level == "unsupported")
    assert(by.bank.level == "error")
    assert(by.quests.level == "unsupported" and by.talents.level == "error" and by.spells.level == "warn")
    assert(by.pet.level == "off")
    assert(by.actionbars.level == "error" and by.actionbars.text == "Partial collection error")
    assert(by.currency.level == "ok" and by.currency.text == "Empty" and by.currency.isNormal == false)
    assert(by.reputation.level == "warn" and by.reputation.text == "Not yet collected", "missing section")
end

Tests["settings.expected_client_limits_and_optional_data_have_no_main_action"] = function()
    local blank = Addon:State("not_collected", "description not loaded yet (API returned an empty string)")
    blank.api = "C_Spell.GetSpellDescription"
    local report = { sections = {
        character = { vitals = {
            health = result("restricted", "UnitHealth"), power = result("restricted", "UnitPower"),
            healthMax = result("ok", "UnitHealthMax", 150), powerMax = result("ok", "UnitPowerMax", 500),
        }, played = result("not_collected", "event TIME_PLAYED_MSG") },
        pet = { health = result("restricted", "UnitHealth"), power = result("restricted", "UnitPower") },
        classstate = { power = {
            manaType = 0, primary = result("ok", "UnitPowerType", 0), mana = result("restricted", "UnitPower"),
        } },
        planning = { trainer = { open = false, state = Addon:State("not_collected", "no TRAINER_SHOW") } },
        spelldetails = { spells = { { description = blank } } },
    } }
    local by = summary(report)
    assert(by.character.level == "ok" and by.character.text == "OK")
    has(by.character.reason, "Current health and power restricted")
    has(by.character.reason, "/fce played or /played")
    assert(by.pet.level == "ok" and by.pet.text == "OK")
    has(by.pet.reason, "Current health and power restricted")
    assert(by.classstate.level == "ok" and by.classstate.text == "OK")
    has(by.classstate.reason, "primary power shown in the character section")
    assert(by.planning.level == "ok" and by.planning.text == "OK")
    has(by.planning.reason, "Trainer list not collected (optional)")
    assert(by.spelldetails.level == "ok" and by.spelldetails.text == "OK")
    has(by.spelldetails.reason, "may stay blank")
    assert(#Addon:NeedsAction(report) == 0)

    report.sections.character.vitals.healthMax = result("error", "UnitHealthMax")
    report.sections.classstate.power.primary = result("ok", "UnitPowerType", 1)
    report.sections.spelldetails.items = { { spellDescription = result("error", blank.api) } }
    by = summary(report)
    assert(by.character.level == "error" and by.spelldetails.level == "error")
    assert(by.classstate.level == "ok")
    has(by.classstate.reason, "Current mana restricted")
    has(by.spelldetails.reason, "Some spell descriptions unavailable")
    assert(Addon:Tally(report.sections.spelldetails).not_collected == 1, "raw status stays intact")
end

Tests["settings.saved_bank_and_flight_paths_are_report_scoped"] = function()
    withDb(freshDb(), function()
        local report = {
            startedAt = result("ok", "GetServerTime", 100000),
            build = { status = "ok", values = { n = 4, "1.60.1", "71139", "", 16001 } },
            sections = {
                bank = { open = false, snapshotState = Addon:State("not_collected", "no snapshot stored yet") },
                flightpaths = { snapshot = Addon:State("not_collected", "no snapshot stored yet") },
            },
        }
        local bank = { types = { { key = "Character", tabs = {} } }, readableBags = 1 }
        local taxi = { maps = { { mapID = 1, nodes = {}, capturedAt = 96400 } } }
        Addon:Persist("bank", bank)
        Addon:Persist("flightpaths", taxi)
        local actions = Addon:NeedsAction(report)
        assert(#actions == 2, "new saved variables must not change an earlier report's status")
        has(actions[1], "Open the bank")
        has(actions[2], "Open a flight master's map")
        local text = Addon:Report(report, false)
        has(text, "build 71139, interface 16001")
        has(text, "Needs a player action first:")
        has(text, actions[1])
        has(text, actions[2])
        local by = summary(report)
        assert(by.bank.level == "action" and by.flightpaths.level == "action")
        Addon:SetSectionEnabled("bank", false)
        assert(#Addon:NeedsAction(report) == 2, "current settings cannot alter an earlier report")
        Addon:SetSectionEnabled("bank", true)

        report.sections.bank = { open = false, snapshot = { capturedAt = 98800, data = bank } }
        report.sections.flightpaths = { snapshot = { capturedAt = 96400, data = taxi } }
        by = summary(report)
        assert(by.bank.level == "stale" and by.bank.text == "Saved (20m)")
        assert(by.bank.reason and by.bank.reason:find("Bank window is closed", 1, true))
        assert(by.flightpaths.level == "stale" and by.flightpaths.text == "Saved (1h)")
        Addon.db.snapshots = {}
        assert(#Addon:NeedsAction(report) == 0, "the saved data is in the report")
        text = Addon:Report(report, true)
        has(text, "STALE: earlier snapshot of this session")
        has(text, "## bank  [Saved (20m)]")
        has(text, "## flightpaths  [Saved (1h)]")
        assert(not text:find("Needs a player action first:", 1, true))

        report.sections.bank.open, report.sections.bank.live = true, bank
        report.sections.bank.snapshot = nil
        report.sections.bank.snapshotState = Addon:State("not_collected", "no snapshot stored yet")
        report.sections.flightpaths = {
            snapshot = Addon:State("not_collected", "no snapshot stored yet"),
            lastAttempt = result("unsupported", "C_TaxiMap.GetAllTaxiNodes"),
        }
        by = summary(report)
        assert(by.bank.level == "ok" and by.bank.text == "Collected live")
        assert(by.flightpaths.level == "unsupported" and #Addon:NeedsAction(report) == 0)

        report.sections.bank.live = { readableBags = 0, apiState = result("error", "C_Bank.CanViewBank") }
        report.sections.bank.snapshot = { capturedAt = 98800, data = bank }
        report.sections.bank.snapshotState = nil
        by = summary(report)
        assert(by.bank.level == "stale")
        has(by.bank.text, "Collection error")
        assert(#Addon:NeedsAction(report) == 0)
    end)
end

Tests["settings.learned_recipe_status_respects_structured_snapshots_and_legacy_reports"] = function()
    withDb(freshDb(), function()
        local section = {
            window = { verdict = "closed" },
            state = Addon:State("not_collected", "profession window not open"),
        }
        local report = { startedAt = result("ok", "GetServerTime", 100000), sections = { professions = section } }
        assert(summary(report).professions.text == "Crafting window closed")
        assert(#Addon:NeedsAction(report) == 0, "legacy reports have no learned recipe snapshot state")

        local cooking = { professionID = 185, name = "Cooking", capture = "missing" }
        local firstAid = { professionID = 129, name = "First Aid", capture = "missing" }
        section.learnedRecipes = { entries = {}, expected = { cooking }, expectedCoverage = "unavailable" }
        assert(summary(report).professions.text == "No recipe snapshot")
        assert(#Addon:NeedsAction(report) == 0, "unverified craft lines produce no action")
        section.learnedRecipes.expectedCoverage = "partial"
        assert(summary(report).professions.level == "action")
        has(table.concat(Addon:NeedsAction(report)), "Open the crafting window for Cooking")

        cooking.capture = "captured"
        section.learnedRecipes.entries = {
            { professionID = 185, name = "Cooking", capturedAt = 92600, recipes = { { id = 1, name = "Recipe" } } },
            { professionID = 164, name = "Blacksmithing", capturedAt = 99400,
                recipes = { { id = 2, name = "Pattern" } } },
        }
        local saved = summary(report).professions
        assert(saved.level == "stale" and saved.text == "Saved (10m)")
        assert(saved.reason and saved.reason:find("Crafting window is closed", 1, true))
        assert(#Addon:NeedsAction(report) == 0, "a closed window does not invalidate captured entries")

        section.learnedRecipes.expected[2] = firstAid
        has(table.concat(Addon:NeedsAction(report)), "Open the crafting window for First Aid")
        section.learnedRecipes.lastScan = { professionID = 129, result = "active_filter", filter = "searchBox" }
        has(table.concat(Addon:NeedsAction(report)), "Clear the crafting filters for First Aid")
        section.learnedRecipes.lastScan.result = "save_failed"
        assert(#Addon:NeedsAction(report) == 0)
        has(summary(report).professions.text, "Recipe save error")
        section.learnedRecipes = { entries = {}, expected = {}, expectedCoverage = "confirmed" }
        assert(summary(report).professions.text == "No crafting professions")
        assert(#Addon:NeedsAction(report) == 0)

        section.learnedRecipes, section.state = nil, nil
        section.window.verdict = "open"
        section.list = { shown = 3, eligible = 3 }
        assert(summary(report).professions.level == "ok")
        assert(#Addon:NeedsAction(report) == 0)
        section.list.shown = 0
        local filtered = summary(report).professions
        assert(filtered.level == "info" and filtered.text == "No recipes shown")
        has(filtered.reason, "filters")
    end)
end

Tests["settings.played_time_distinguishes_uncollected_saved_and_live"] = function()
    local section = { played = result("not_collected", "event TIME_PLAYED_MSG") }
    local report = { sections = { character = section } }
    assert(summary(report).character.level == "ok" and summary(report).character.text == "OK")
    has(summary(report).character.reason, "Played time not collected (optional)")
    section.playedStale = { capturedAt = 90000, data = { total = 1000, level = 100 } }
    assert(summary(report).character.level == "ok" and summary(report).character.text == "OK")
    has(summary(report).character.reason, "Played time snapshot")
    section.played = result("ok", "event TIME_PLAYED_MSG", 1100)
    assert(summary(report).character.level == "ok" and summary(report).character.reason == nil)
    assert(#Addon:NeedsAction(report) == 0)
end

Tests["settings.reset_all_and_count_overrides_work_per_scope"] = function()
    withDb(freshDb(), function()
        assert(Addon:CountSectionOverrides("account") == 0 and Addon:CountSectionOverrides("character") == 0)
        assert(Addon:SetSectionOption("bags", "detail", "full", "account"))
        assert(Addon:SetSectionOption("quests", "detail", "full", "account"))
        assert(Addon:CountSectionOverrides("account") == 2 and Addon:CountSectionOverrides("character") == 0)

        assert(Addon:SetCharacterPreset("full"))
        assert(Addon:CountSectionOverrides("character") == #Addon.order and Addon:GetCharacterPreset() == "full")
        assert(Addon:ResetAllSectionOptions("character"))
        assert(Addon:CountSectionOverrides("character") == 0 and Addon:GetCharacterPreset() == nil)
        assert(Addon:CountSectionOverrides("account") == 2, "account overrides preserved")

        assert(Addon:ResetAllSectionOptions("account"))
        assert(Addon:CountSectionOverrides("account") == 0 and not Addon:IsDetailFull("bags"))
    end)
end

Tests["settings.suppresses_benign_equipment_and_spell_nils_without_guessing_legacy_visibility"] = function()
    local noSpell = { status = "not_collected", api = "C_Item.GetItemSpell",
        reason = "item spell unavailable", values = { n = 0 } }
    local ammoStats = { status = "not_collected", reason = "item link unavailable" }
    local noCost = { status = "not_collected", api = "C_Spell.GetSpellPowerCost",
        reason = "API returned no value; readiness/availability unresolved", values = { n = 0 } }
    local blankDesc = { status = "not_collected", api = "C_Spell.GetSpellDescription",
        reason = "description not loaded (API returned an empty string)", values = { n = 1, "" } }
    local legacyVis = { status = "not_collected", reason = "Blizzard challenge search has no results" }
    local report = { sections = {
        equipment = {
            slots = { { occupied = true, spell = noSpell, tooltip = result("ok", "C_TooltipInfo.GetInventoryItem", {}) } },
            ammo = { occupied = true, isAmmo = true, stats = ammoStats, spell = noSpell },
        },
        spelldetails = {
            spells = { { info = result("ok", "C_Spell.GetSpellInfo", {}), cost = noCost, description = blankDesc } },
        },
        legacy = {
            challenges = { visibility = { state = legacyVis } },
        },
    } }
    local by = summary(report)
    assert(by.equipment.level == "ok" and by.equipment.text == "OK")
    assert(by.spelldetails.level == "ok" and by.spelldetails.text == "OK")
    has(by.spelldetails.reason, "may stay blank")
    assert(by.legacy.level == "action" and by.legacy.text == "No search results")
    has(by.legacy.reason, "filtered or still loading")
    assert(not by.legacy.reason:find("closed", 1, true))
    local actions = Addon:NeedsAction(report)
    assert(#actions == 1 and actions[1]:find("Open Legacy Challenges", 1, true), actions[1])
    assert(Addon:Tally(report.sections.equipment).not_collected == 2, "raw equipment counts stay intact")
    assert(Addon:Tally(report.sections.spelldetails).not_collected == 2, "raw spelldetails counts stay intact")

    -- Locked Legacy (renown 0) must not demand opening a locked window.
    report.sections.legacy.challenges.legacyLocked = true
    by = summary(report)
    assert(by.legacy.level == "ok" and by.legacy.text == "OK")
    has(by.legacy.reason, "Legacy is locked at renown level 0")
    assert(#Addon:NeedsAction(report) == 0)

    -- Mixed-age flightpath maps show an age range rather than only the newest map's age.
    local mixedReport = {
        startedAt = result("ok", "GetServerTime", 2651200),
        sections = {
            flightpaths = {
                snapshot = {
                    capturedAt = 2500000,
                    data = {
                        maps = {
                            { mapID = 1414, capturedAt = 1000000 },
                            { mapID = 1463, capturedAt = 2500000 },
                        },
                    },
                },
            },
        },
    }
    by = summary(mixedReport)
    assert(by.flightpaths.level == "stale" and by.flightpaths.text == "Saved (1d-19d)", by.flightpaths.text)
end


Tests["settings.custom_preserves_two_scopes_base_sparse_edits_and_inheritance"] = function()
    withDb(freshDb(), function()
        local account, character = Addon.accountDB, Addon.db
        assert(not Addon:HasCustomPreset("account") and not Addon:SetCustomPreset("character"))
        assert(Addon:SetPreset("standard"))
        assert(Addon:SetSectionOption("bank", "enabled", false))
        assert(Addon:SetSectionOption("professions", "maxRecipes", 50))
        assert(Addon:GetPresetChoice("account") == "custom" and Addon:GetPresetChoice("character") == nil)
        assert(Addon:SetCharacterPreset("full") and next(character.overrides) == nil)
        assert(Addon:SetCharacterSectionOption("bank", "enabled", nil))
        assert(Addon:SetCharacterSectionOption("talents", "includeUninvested", nil))
        assert(Addon:SetCharacterSectionOption("professions", "maxRecipes", 100))
        assert(Addon:GetPresetChoice("character") == "custom")
        assert(not Addon:IsSectionEnabled("bank") and Addon:IsDetailFull("bags"))
        assert(not Addon:GetSectionOptions("talents").includeUninvested)

        assert(Addon:SetPreset("compact") and Addon:SetCharacterPreset("standard"))
        local accountSlot, characterSlot = account.custom, character.custom
        assert(accountSlot.preset == "standard" and characterSlot.preset == "full")
        assert(characterSlot.overrides.bags == nil, "character built-in defaults are not materialized")
        assert(Addon:GetPresetChoice("account") == "compact" and Addon:GetPresetChoice("character") == "standard")
        local custom = Addon:SnapshotOptions("custom")
        assert(custom.choice == "custom" and custom.preset == "standard" and custom.characterPreset == "full")
        assert(not custom.sections.bank.enabled and custom.sections.professions.maxRecipes == 100)
        assert(not custom.sections.talents.includeUninvested)
        custom.sections.bank.enabled = true
        local full = Addon:SnapshotOptions("full")
        assert(full.choice == "full" and full.sections.bank.enabled and full.sections.talents.includeUninvested)
        assert(account.custom == accountSlot and character.custom == characterSlot)
        assert(Addon:IsSectionEnabled("bank") and not Addon:IsDetailFull("bags"))
        Addon:InitializeSettings(character, account, false)
        assert(Addon:SetCustomPreset("account") and Addon:SetCustomPreset("character"))
        assert(not Addon:IsSectionEnabled("bank") and Addon:IsDetailFull("bags"))
        assert(Addon:SetSectionOption("bank", "enabled", true))
        assert(Addon:IsSectionEnabled("bank"), "restored character must still inherit this account key")
        assert(Addon:SetSectionOption("talents", "includeUninvested", true))
        assert(Addon:GetSectionOptions("talents").includeUninvested)
        assert(Addon:SetPreset("compact") and Addon:SetCharacterPreset("compact"))
        assert(Addon:ResetAllSectionOptions("character"))
        assert(not Addon:HasCustomPreset("character") and Addon:HasCustomPreset("account"))
        assert(Addon:SnapshotOptions("custom").sections.professions.maxRecipes == 50)
        assert(Addon:SetCustomPreset("account"))
        assert(Addon:GetSectionOptions("professions").maxRecipes == 50)
        assert(Addon:ResetAllSectionOptions("account") and not Addon:HasCustomPreset("account"))
    end)
end

Tests["settings.migration_reconstructs_old_character_preset_and_explicit_inherit"] = function()
    withDb(freshDb(), function()
        local legacy = Addon:SnapshotOptions("full").sections
        legacy.talents.includeUninvested = nil -- new key; used to follow the character preset
        legacy.bank.enabled = nil             -- old explicit inherit
        legacy.professions.maxRecipes = 50
        local char = { settingsMigrated = true, preset = "full", overrides = legacy }
        local account = { preset = "standard", overrides = { bank = { enabled = false } } }
        Addon:InitializeSettings(char, account, false)
        assert(Addon:GetPresetChoice("account") == "custom" and Addon:GetPresetChoice("character") == "custom")
        assert(not Addon:IsSectionEnabled("bank") and Addon:GetSectionOptions("talents").includeUninvested)
        assert(Addon:ProfessionSettings() == 50 and not char.overrides.bags and not char.overrides.talents)
        assert(Addon:SetCharacterPreset("compact") and Addon:SetCustomPreset("character"))
        assert(Addon:GetCharacterPreset() == "full" and Addon:IsDetailFull("bags"))
        assert(Addon:SetSectionOption("bank", "enabled", true) and Addon:IsSectionEnabled("bank"))
        local pure = Addon:SnapshotOptions("standard").sections
        pure.talents.includeUninvested = nil
        Addon:InitializeSettings({ settingsMigrated = true, preset = "standard", overrides = pure }, account, false)
        assert(Addon:GetPresetChoice("character") == "standard" and not Addon:HasCustomPreset("character"))
    end)
end

Tests["settings.account_failure_survives_older_or_no_success_and_never_mutates_records"] = function()
    withDb(freshDb(), function()
        local account = Addon.accountDB
        account.characterSnapshotAttempts = { a = { status = "error", capturedAt = 120 } }
        local count, latest, broken, failedAt = Addon:GetAccountExportSummary()
        assert(count == 0 and not latest and not broken and failedAt == 120)
        account.characterSnapshots = {
            a = { name = "A", capturedAt = 100, report = "A" },
            b = { name = "B", capturedAt = 500, report = "B" },
        }
        count, latest, broken, failedAt = Addon:GetAccountExportSummary()
        assert(count == 2 and latest == 500 and not broken and failedAt == 120)
        account.characterSnapshots.a.capturedAt = 125
        local _, _, _, staleFailure = Addon:GetAccountExportSummary()
        assert(not staleFailure and account.characterSnapshotAttempts.a.capturedAt == 120)
        account.characterSnapshotAttempts.a.capturedAt = math.huge
        local _, _, unreadable, invalid = Addon:GetAccountExportSummary()
        assert(unreadable and not invalid)
    end)
end

Tests["settings.flight_snapshot_with_partial_evidence_is_not_plain_saved"] = function()
    local flight = { snapshot = { capturedAt = 100, data = { maps = {
        { mapID = 1, capturedAt = 100, taxi = result("ok", "C_TaxiMap.GetAllTaxiNodes", {}) },
    } } }, partialCoverage = true }
    local report = { startedAt = result("ok", "GetServerTime", 160), sections = { flightpaths = flight } }
    local row = summary(report).flightpaths
    assert(row.level == "warn" and row.text == "Saved (1m) - Partially collected", row.text)
    flight.partialCoverage = nil
    flight.snapshot.data.maps[1].sourceIssues = { forMap = result("error", "C_TaxiMap.GetTaxiNodesForMap") }
    row = summary(report).flightpaths
    assert(row.level == "warn" and row.text:find("error", 1, true), row.text)
    local map = flight.snapshot.data.maps[1]
    map.taxi.capturedAt = 40
    map.forMap = { status = "ok", capturedAt = 100 }
    row = summary(report).flightpaths
    assert(row.text:find("Saved (1m-2m)", 1, true), row.text)
    map.taxi.capturedAt = 0 / 0
    assert(summary(report).flightpaths.text:find("age unknown", 1, true))
    map.mapID = nil
    assert(summary(report).flightpaths.level == "error")
end
