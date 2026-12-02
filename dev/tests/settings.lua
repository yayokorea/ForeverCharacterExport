-- Mocked contract tests for Settings.lua and the Core/Export parts it drives (not a WoW runtime).
local Addon = AddonUnderTest

local function withDb(db, fn)
    local savedDb, savedDetail = Addon.db, Addon.detail
    Addon.db = db
    local ok, err = pcall(fn)
    Addon.db, Addon.detail = savedDb, savedDetail
    if not ok then error(err, 0) end
end

local function freshDb()
    return { snapshots = {}, minimap = {}, sections = {}, detail = {}, window = {}, ui = {} }
end

local function has(text, needle)
    assert(string.find(text, needle, 1, true), "missing '" .. needle .. "' in:\n" .. text)
end

Tests["settings.sections_default_on_and_persist_in_db"] = function()
    withDb(freshDb(), function()
        for _, name in ipairs(Addon.order) do assert(Addon:IsSectionEnabled(name), name) end
        assert(Addon:SetSectionEnabled("legacy", false))
        assert(Addon.db.sections.legacy == false and not Addon:IsSectionEnabled("legacy"))
        assert(Addon:IsSectionEnabled("planning"), "other sections stay on")
        Addon:SetSectionEnabled("legacy", true)
        assert(Addon.db.sections.legacy == nil and Addon:IsSectionEnabled("legacy"))
        Addon:SetAllSections(false)
        for _, name in ipairs(Addon.order) do assert(not Addon:IsSectionEnabled(name)) end
        Addon:SetAllSections(true)
        for _, name in ipairs(Addon.order) do assert(Addon:IsSectionEnabled(name)) end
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

Tests["settings.detail_toggle_updates_the_table_collectors_read"] = function()
    withDb(freshDb(), function()
        Addon.detail = Addon.db.detail
        assert(not Addon:IsDetailFull("spelldetails"))
        Addon:SetDetailFull("spelldetails", true)
        assert(Addon.db.detail.spelldetails == "full" and Addon.detail == Addon.db.detail)
        -- the collector really switches mode without a reload
        local text = Addon:Report(Addon:Collect(), false)
        assert(Addon.lastReport.sections.spelldetails ~= nil and text ~= nil)
        Addon:SetDetailFull("spelldetails", false)
        assert(Addon.db.detail.spelldetails == nil and not Addon:IsDetailFull("spelldetails"))
    end)
end

Tests["settings.professions_values_match_what_the_collector_reads"] = function()
    withDb(freshDb(), function()
        local max, detail = Addon:ProfessionSettings()
        assert(max == 15 and detail == "reagents", "defaults equal the collector defaults")
        Addon:SetProfessionDetail("summary")
        assert(Addon.db.professions.detail == "summary")
        assert(Addon:CycleProfessionMax() == 50 and Addon:CycleProfessionMax() == 100
            and Addon:CycleProfessionMax() == 200 and Addon:CycleProfessionMax() == 15)
        -- the saved table is exactly the shape Collectors/Professions.lua reads
        local section = Addon.collectors.professions(Addon)
        assert(section.limits.detail == "summary" and section.limits.maxRecipes == 15)
        Addon:CycleProfessionMax()
        assert(Addon.collectors.professions(Addon).limits.maxRecipes == 50)
    end)
end

Tests["settings.left_click_action_toggles"] = function()
    withDb(freshDb(), function()
        assert(Addon:LeftClickAction() == "window")
        assert(Addon:ToggleLeftClickAction() == "export" and Addon:LeftClickAction() == "export")
        assert(Addon:ToggleLeftClickAction() == "window")
    end)
end

Tests["settings.addon_loaded_creates_missing_tables_and_shares_detail"] = function()
    local savedDb, savedGlobal, savedDetail = Addon.db, ForeverCharacterExportDB, Addon.detail
    local ok, err = pcall(function()
        ForeverCharacterExportDB = { sections = "bad", detail = 5, snapshots = {} }
        Addon.Dispatch(nil, "ADDON_LOADED", "ForeverCharacterExport")
        local db = ForeverCharacterExportDB
        assert(type(db.sections) == "table" and type(db.detail) == "table" and type(db.window) == "table"
            and type(db.ui) == "table" and type(db.minimap) == "table")
        assert(Addon.db == db and Addon.detail == db.detail, "Addon.detail must be the saved table itself")
        -- existing values survive
        ForeverCharacterExportDB = { sections = { legacy = false }, detail = { planning = "full" } }
        Addon.Dispatch(nil, "ADDON_LOADED", "ForeverCharacterExport")
        assert(not Addon:IsSectionEnabled("legacy") and Addon:IsDetailFull("planning"))
    end)
    Addon.db, ForeverCharacterExportDB, Addon.detail = savedDb, savedGlobal, savedDetail
    assert(ok, err)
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
        local text = Addon:Report(report, false)
        has(text, "# switched off in the settings window")
        has(text, "## legacy  [off]")
        has(text, "switched off in the settings window; this is NOT proof")
        -- not counted as an unread value
        local counts = Addon:Tally(section)
        assert(counts.not_collected == 0)
        assert(not string.find(text, "- legacy: not_collected", 1, true))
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
    assert(by.character.level == "ok" and by.character.text == "정상")
    assert(by.equipment.level == "warn" and by.equipment.text == "일부 미수집")
    assert(by.bags.level == "unsupported")
    assert(by.bank.level == "error")
    assert(by.quests.level == "unsupported" and by.talents.level == "error" and by.spells.level == "warn")
    assert(by.pet.level == "off")
    assert(by.actionbars.level == "error" and by.actionbars.text == "일부 수집 오류")
    assert(by.currency.level == "ok" and by.currency.text == "비어 있음")
    assert(by.reputation.level == "warn" and by.reputation.text == "아직 수집 안 함", "missing section")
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
    assert(by.character.level == "info" and by.character.text == "현재 생명력·자원 제한")
    has(by.character.reason, "/fce played 또는 /played")
    assert(by.pet.level == "info" and by.pet.text == by.character.text)
    assert(by.classstate.level == "info")
    has(by.classstate.reason, "캐릭터 구역의 주 자원")
    assert(by.planning.level == "info" and by.planning.text == "교관 목록 미수집 (선택)")
    assert(by.spelldetails.level == "info" and by.spelldetails.text == "일부 주문 설명 없음")
    has(by.spelldetails.reason, "이후에도 비어 있을 수 있습니다")
    assert(#Addon:NeedsAction(report) == 0)

    report.sections.character.vitals.healthMax = result("error", "UnitHealthMax")
    report.sections.classstate.power.primary = result("ok", "UnitPowerType", 1)
    report.sections.spelldetails.items = { { spellDescription = result("error", blank.api) } }
    by = summary(report)
    assert(by.character.level == "error" and by.spelldetails.level == "error")
    assert(by.classstate.text == "현재 마나 제한", "secondary mana is a separate pool")
    has(by.spelldetails.reason, "일부 주문 설명 없음")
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
        has(actions[1], "은행을 열고")
        has(actions[2], "비행 조련사 지도를 열고")
        local text = Addon:Report(report, false)
        has(text, "build 71139, interface 16001")
        has(text, "Needs a player action first:")
        has(text, actions[1])
        has(text, actions[2])
        local by = summary(report)
        assert(by.bank.level == "action" and by.flightpaths.level == "action")
        Addon:SetSectionEnabled("bank", false)
        assert(#Addon:NeedsAction(report) == 1)
        Addon:SetSectionEnabled("bank", true)

        report.sections.bank = { open = false, snapshot = { capturedAt = 98800, data = bank } }
        report.sections.flightpaths = { snapshot = { capturedAt = 96400, data = taxi } }
        by = summary(report)
        assert(by.bank.level == "stale" and by.bank.text == "은행 저장본 (20분 전)")
        assert(by.flightpaths.level == "stale" and by.flightpaths.text == "비행 경로 저장본 (1시간 전)")
        Addon.db.snapshots = {}
        assert(#Addon:NeedsAction(report) == 0, "the saved data is in the report")
        text = Addon:Report(report, true)
        has(text, "STALE: earlier snapshot of this session")
        has(text, "## bank  [은행 저장본 (20분 전)]")
        has(text, "## flightpaths  [비행 경로 저장본 (1시간 전)]")
        assert(not text:find("Needs a player action first:", 1, true))

        report.sections.bank.open, report.sections.bank.live = true, bank
        report.sections.bank.snapshot = nil
        report.sections.bank.snapshotState = Addon:State("not_collected", "no snapshot stored yet")
        report.sections.flightpaths = {
            snapshot = Addon:State("not_collected", "no snapshot stored yet"),
            lastAttempt = result("unsupported", "C_TaxiMap.GetAllTaxiNodes"),
        }
        by = summary(report)
        assert(by.bank.level == "ok" and by.bank.text == "실시간 수집")
        assert(by.flightpaths.level == "unsupported" and #Addon:NeedsAction(report) == 0)

        report.sections.bank.live = { readableBags = 0, apiState = result("error", "C_Bank.CanViewBank") }
        report.sections.bank.snapshot = { capturedAt = 98800, data = bank }
        report.sections.bank.snapshotState = nil
        by = summary(report)
        assert(by.bank.level == "stale")
        has(by.bank.text, "수집 오류")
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
        assert(summary(report).professions.text == "제작 목록 닫힘")
        assert(#Addon:NeedsAction(report) == 0, "legacy reports have no learned recipe snapshot state")

        local cooking = { professionID = 185, name = "요리", capture = "missing" }
        local firstAid = { professionID = 129, name = "응급치료", capture = "missing" }
        section.learnedRecipes = { entries = {}, expected = { cooking }, expectedCoverage = "unavailable" }
        assert(summary(report).professions.text == "제작법 저장본 없음")
        assert(#Addon:NeedsAction(report) == 0, "unverified craft lines produce no action")
        section.learnedRecipes.expectedCoverage = "partial"
        assert(summary(report).professions.level == "action")
        has(table.concat(Addon:NeedsAction(report)), "요리 제작 목록을 열고")

        cooking.capture = "captured"
        section.learnedRecipes.entries = {
            { professionID = 185, name = "요리", capturedAt = 92600, recipes = { { id = 1, name = "요리법" } } },
            { professionID = 164, name = "대장기술", capturedAt = 99400, recipes = { { id = 2, name = "도안" } } },
        }
        local saved = summary(report).professions
        assert(saved.level == "stale" and saved.text == "제작법 저장본 (10분 전)")
        assert(#Addon:NeedsAction(report) == 0, "a closed window does not invalidate captured entries")

        section.learnedRecipes.expected[2] = firstAid
        has(table.concat(Addon:NeedsAction(report)), "응급치료 제작 목록을 열고")
        section.learnedRecipes.lastScan = { professionID = 129, result = "active_filter", filter = "searchBox" }
        has(table.concat(Addon:NeedsAction(report)), "응급치료 제작 목록의 필터를 해제하고")
        section.learnedRecipes.lastScan.result = "save_failed"
        assert(#Addon:NeedsAction(report) == 0)
        has(summary(report).professions.text, "제작법 저장 오류")
        section.learnedRecipes = { entries = {}, expected = {}, expectedCoverage = "confirmed" }
        assert(summary(report).professions.text == "제작 가능 전문기술 없음")
        assert(#Addon:NeedsAction(report) == 0)

        section.learnedRecipes, section.state = nil, nil
        section.window.verdict = "open"
        section.list = { shown = 3, eligible = 3 }
        assert(summary(report).professions.level == "ok")
        assert(#Addon:NeedsAction(report) == 0)
        section.list.shown = 0
        local filtered = summary(report).professions
        assert(filtered.level == "info" and filtered.text == "표시된 제작법 없음")
        has(filtered.reason, "필터")
    end)
end

Tests["settings.played_time_distinguishes_uncollected_saved_and_live"] = function()
    local section = { played = result("not_collected", "event TIME_PLAYED_MSG") }
    local report = { sections = { character = section } }
    assert(summary(report).character.text == "플레이 시간 미수집 (선택)")
    section.playedStale = { capturedAt = 90000, data = { total = 1000, level = 100 } }
    assert(summary(report).character.text == "플레이 시간 저장본")
    section.played = result("ok", "event TIME_PLAYED_MSG", 1100)
    assert(summary(report).character.level == "ok")
    assert(#Addon:NeedsAction(report) == 0)
end
