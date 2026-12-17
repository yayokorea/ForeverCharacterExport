-- luacheck: read globals AddonUnderTest WithGlobals WithMockUI
-- luacheck: globals Tests
local Addon = AddonUnderTest
local locales = { "enUS", "koKR", "zhCN", "zhTW", "deDE", "frFR", "esES", "esMX", "ptBR", "ruRU", "itIT" }

local function translations(code)
    return assert(Addon.locales[code], "locale not registered: " .. code)
end

local function withLocale(code, fn)
    local saved = Addon:GetLocalePreference()
    assert(Addon:SetLocaleOverride(code))
    local ok, err = pcall(fn)
    assert(Addon:SetLocaleOverride(saved))
    if not ok then error(err, 0) end
end

Tests["locales.registered_with_british_english_fallback"] = function()
    for _, code in ipairs(locales) do translations(code) end
    WithMockUI(nil, function()
        WithGlobals({ GetLocale = function() return "enGB" end }, function()
            assert(Addon:GetActiveLocale() == "enGB")
            for _, key in ipairs(Addon:GetLocaleKeys()) do
                assert(Addon:L(key) == translations("enUS")[key], "enGB fallback differs for " .. key)
            end
            assert(Addon:L("ui.meta_pill", "Full", 1, 2) == "Preset: Full - 1/2")
        end)
    end)
end

Tests["locales.keys_and_nonempty_values_match_english"] = function()
    local keys = Addon:GetLocaleKeys()
    local expected = {}
    for _, key in ipairs(keys) do expected[key] = true end
    assert(next(expected), "no English locale keys")
    for _, code in ipairs(locales) do
        local locale = translations(code)
        for _, key in ipairs(keys) do
            local value = rawget(locale, key)
            assert(type(value) == "string" and value:find("%S"), code .. " missing or blank value for " .. key)
        end
        for key in pairs(locale) do
            assert(expected[key], code .. " has unexpected key " .. tostring(key))
        end
    end
end

local function formatSpecifiers(value, context)
    local specifiers = {}
    local start = 1
    while true do
        local percent = value:find("%", start, true)
        if not percent then return table.concat(specifiers, " ") end
        local specifier = value:match("^%%%%", percent)
            or value:match("^%%[%-+ #0]*%d*%.?%d*[cdiouxXeEfgGqs]", percent)
        assert(specifier, context .. " has an invalid format specifier at byte " .. percent)
        specifiers[#specifiers + 1] = specifier
        start = percent + #specifier
    end
end

Tests["locales.format_specifiers_match_english_in_order"] = function()
    local english = translations("enUS")
    for _, key in ipairs(Addon:GetLocaleKeys()) do
        local expected = formatSpecifiers(english[key], "enUS " .. key)
        for _, code in ipairs(locales) do
            local context = code .. " " .. key
            local actual = formatSpecifiers(translations(code)[key], context)
            assert(actual == expected, context .. " expected [" .. expected .. "], got [" .. actual .. "]")
        end
    end
end

Tests["locales.slash_help_preserves_commands"] = function()
    local commands = { "/fce", "/fce export", "/fce help", "/fce played", "/fce diag", "/fce last", "/fce button",
        "/fce hide", "/fce locale", "/fce locale auto", "/fce locale <code>" }
    for _, code in ipairs(locales) do
        local help = translations(code)["slash.help"]
        local documented = {}
        for command in ("\n" .. help):gmatch("\n(/fce[^\n]-)[ \t]+%- ") do documented[command] = true end
        for _, command in ipairs(commands) do
            assert(documented[command], code .. " slash help is missing " .. command)
        end
        assert(help:find("%f[%w/]/charexport%f[^%w_]"), code .. " slash help is missing /charexport")
    end
end

Tests["locales.strings_avoid_unsafe_glyphs"] = function()
    local unsafe = { "×", "·", "…", "•" }
    for _, code in ipairs(locales) do
        for key, value in pairs(translations(code)) do
            for _, glyph in ipairs(unsafe) do
                assert(not value:find(glyph, 1, true), code .. " " .. key .. " contains unsafe glyph " .. glyph)
            end
        end
    end
end

Tests["locales.localized_ui_and_collectors_keep_report_english"] = function()
    WithMockUI(nil, function()
        -- Seed a successful flight map read to clear any failed attempt from the collector tests.
        WithGlobals({
            GetTaxiMapID = function() return 1 end,
            C_TaxiMap = {
                GetAllTaxiNodes = function() return { { nodeID = 1, name = "Mock Flight Point" } } end,
                GetTaxiNodesForMap = function() return {} end,
            },
        }, function() Addon.Dispatch(nil, "TAXIMAP_OPENED", 1) end)
        assert(Addon:Persisted("flightpaths"), "mock flight map capture failed")
        Addon.db.snapshots.flightpaths = nil

        local baseline
        withLocale("enUS", function()
            baseline = Addon:Report(Addon:Collect(), false)
        end)
        local englishStructure = {
            "## bank  [Bank not collected]\n",
            "## flightpaths  [Flight paths not collected]\n",
            "Needs a player action first:\n- Open the bank and export again.\n"
                .. "- Open a flight master's map and export again.\n",
        }
        for _, line in ipairs(englishStructure) do
            assert(baseline:find(line, 1, true), "missing English report text: " .. line)
        end
        assert(not baseline:find("[\128-\255]"), "the default mock report should contain only ASCII")

        local frame = Addon:ShowWindow("settings")
        Addon:Run("report")
        local report = Addon.lastReport
        for _, code in ipairs({ "koKR", "deDE", "zhCN", "ruRU" }) do
            withLocale(code, function()
                local locale, english = translations(code), translations("enUS")
                for _, key in ipairs({ "tab.sections", "section.flightpaths", "status.bank_missing", "action.bank" }) do
                    assert(locale[key] ~= english[key], code .. " fixture needs a translated " .. key)
                end
                assert(Addon.window == frame and Addon.lastReport == report)
                assert(Addon.ui.sectionsTab.text == locale["tab.sections"], code .. " sections tab")
                Addon:ShowWindow("sections")
                assert(Addon.ui.rows.flightpaths.labelWidget:GetText() == locale["section.flightpaths"],
                    code .. " flight paths label")
                assert(Addon.ui.rows.bank.status.text == locale["status.bank_missing"], code .. " bank status")
                assert(Addon.ui.rows.bank.reason:find(string.format(locale["scope.label"], locale["scope.summary"]),
                    1, true), code .. " bank scope")
                assert(Addon.ui.rows.bank.infoHint:IsShown(), code .. " bank info hint")
                assert(Addon.ui.rows.flightpaths.status.text == locale["status.flight_missing"],
                    code .. " flight status")
                local actions = Addon:NeedsAction(report)
                assert(#actions == 2 and actions[1] == locale["action.bank"]
                    and actions[2] == locale["action.flight"], code .. " collection actions")
                Addon:ShowWindow("result")
                assert(Addon.ui.worldBank.text == locale["rail.bank_missing"], code .. " rail bank status")
                assert(Addon.ui.worldFlight.text == locale["rail.flight_missing"], code .. " rail flight status")
                assert(Addon:Report(report, false) == baseline, code .. " changed the default English report")
                assert(frame.edit.text == baseline, code .. " changed the report displayed in the window")
            end)
        end
    end)
end

Tests["locales.account_sharing_and_preset_copy_describe_actual_scope"] = function()
    local ko, en = translations("koKR"), translations("enUS")
    for _, code in ipairs(locales) do
        local t = translations(code)
        assert(t["prefs.autosave_desc"]:find("GUID", 1, true), code .. " should identify the shared identifiers")
        assert(t["prefs.autosave_file"]:find("%s", 1, true))
        for _, key in ipairs({ "prefs.autosave_failed", "btn.confirm_reset", "tooltip.preview_preset",
            "tooltip.preset_custom", "preset.custom", "status.legacy_no_results" }) do
            assert(t[key] and t[key] ~= "", code .. " " .. key)
        end
    end
    assert(ko["tooltip.preset_standard"]:find("도안 최대 15개", 1, true))
    assert(ko["tooltip.preset_full"]:find("도안 최대 200개", 1, true))
    assert(ko["detail_tip.legacy.relevant"]:find("알 수 없는", 1, true))
    assert(not en["reason.legacy_open_window"]:find("closed", 1, true))
end
