-- Core framework contracts only. Per-collector tests live in tests/collectors/<name>.lua.
local Addon = AddonUnderTest

Tests["core.collector_can_reuse_an_earlier_section_from_the_current_report"] = function()
    local originalOrder, collectors, oldReport = Addon.order, Addon.collectors, Addon.lastReport
    Addon.order = { "equipment", "spelldetails" }
    local gear = { id = 42 }
    Addon.collectors = {
        equipment = function() return gear end,
        spelldetails = function(_, report)
            assert(report.sections.equipment == gear and report.sections.spelldetails == nil)
            return { itemID = report.sections.equipment.id }
        end,
    }
    local ok, report = pcall(Addon.Collect, Addon)
    Addon.order, Addon.collectors, Addon.lastReport = originalOrder, collectors, oldReport
    assert(ok and report.sections.spelldetails.itemID == 42)
end

local function withTestCollector(collect, format, fn)
    local order, savedCollector, savedFormatter = Addon.order, Addon.collectors.zz_test, Addon.formatters.zz_test
    Addon.order = { "zz_test" }
    Addon:RegisterCollector("zz_test", collect, format)
    local ok, err = pcall(fn)
    Addon.order, Addon.collectors.zz_test, Addon.formatters.zz_test = order, savedCollector, savedFormatter
    if not ok then error(err, 0) end
end

Tests["core.probe_preserves_nil_and_false"] = function()
    WithGlobals({ ProbeApi = function() return false, nil, "x" end }, function()
        local r = Addon:Probe("ProbeApi")
        assert(r.status == "ok" and r.values.n == 3 and r.values[1] == false and r.values[2] == nil)
        assert(Addon:Val(r, 1) == false and Addon:Val(r, 3) == "x")
    end)
end

Tests["core.probe_states"] = function()
    assert(Addon:Probe("NoSuchApi.Nope").status == "unsupported")
    WithGlobals({ ProbeNothing = function() end }, function()
        assert(Addon:Probe("ProbeNothing").status == "not_collected")
    end)
    WithGlobals({ ProbeDenied = function() return FCE_DENIED end }, function()
        assert(Addon:Probe("ProbeDenied").status == "restricted")
    end)
    WithGlobals({ ProbeNested = function() return { name = FCE_SECRET } end }, function()
        assert(Addon:Probe("ProbeNested").status == "restricted")
    end)
    WithGlobals({ ProbeThrows = function() error("boom") end }, function()
        assert(Addon:Probe("ProbeThrows").status == "error")
    end)
    WithGlobals({ ProbeThrowsSecret = function() error(FCE_SECRET) end }, function()
        assert(Addon:Probe("ProbeThrowsSecret").status == "restricted")
    end)
    WithGlobals({ issecretvalue = false, ProbeAny = function() return 1 end }, function()
        assert(Addon:Probe("ProbeAny").status == "not_collected")
    end)
end

Tests["core.collect_isolates_failures"] = function()
    withTestCollector(function() error("collector exploded") end, function() end, function()
        local report = Addon:Collect()
        assert(report.sections.zz_test.status == "error")
    end)
end

Tests["core.collects_on_any_build"] = function()
    local other = function() return "1.60.1", "99999", "other", 16001 end
    withTestCollector(function() return { marker = true } end, function() end, function()
        WithGlobals({ GetBuildInfo = other }, function()
            assert(Addon:Collect().sections.zz_test.marker == true)
        end)
        WithGlobals({ GetBuildInfo = false }, function()
            -- an unsupported build probe must not crash or block the collection
            assert(Addon:Collect().sections.zz_test.marker == true)
        end)
    end)
end

Tests["core.missing_collector_is_reported"] = function()
    local order = Addon.order
    Addon.order = { "zz_missing" }
    local ok, text = pcall(function() return Addon:Report(Addon:Collect(), false) end)
    Addon.order = order
    assert(ok, text)
    assert(text:find("collector not registered", 1, true) and text:find("## coverage", 1, true))
end

Tests["core.report_format"] = function()
    WithGlobals({ ProbeBad = function() end, ProbeGood = function() return "|cff112233Name|r", 5 end }, function()
        withTestCollector(function(self)
            local section = {}
            self:Read(section, "good", "ProbeGood")
            self:Read(section, "bad", "ProbeBad")
            section.none = self:State("empty", "nothing here")
            return section
        end, function(self, section, out, report)
            assert(report == self.lastReport and report.sections.zz_test == section)
            out:Result("good", section.good)
            out:Result("bad", section.bad)
            out:State("none", section.none)
            out:KV("missing", nil)
        end, function()
            local report = Addon:Collect()
            report.addonVersion, report.runtimeVerified = "recorded-version", false -- older saved report
            local text = Addon:Report(report, false)
            assert(text:find("# ForeverCharacterExport recorded-version | WoW 1.60.1 (build ", 1, true))
            assert(text:find("good: Name", 1, true) and not text:find("|c", 1, true), text)
            assert(text:find("bad: <not_collected: API returned no value", 1, true), text)
            assert(text:find("none: <empty: nothing here>", 1, true) and text:find("missing: <nil>", 1, true))
            assert(text:find("## coverage", 1, true) and text:find("Outside this export", 1, true)
                and text:find("# end", 1, true))
            for _, debugLine in ipairs({ "runtime-verified", "[api ok=", "Per-section API results", "Unread values" }) do
                assert(not text:find(debugLine, 1, true), debugLine)
            end
            assert(not text:find("Needs a player action first", 1, true))
            assert(not text:find("played time: arrives by event after login", 1, true))
            assert(text == Addon:Report(Addon.lastReport, false), "report must be deterministic")
            assert(Addon:Report(Addon.lastReport, true):find("STALE", 1, true))
        end)
    end)
end

Tests["core.formatter_error_is_contained"] = function()
    withTestCollector(function() return {} end, function() error("bad format") end, function()
        local text = Addon:Report(Addon:Collect(), false)
        assert(text:find("formatter failed", 1, true))
    end)
end

Tests["core.report_passes_snapshot_context_for_equipment_spell_dedup"] = function()
    local order, db, account, last = Addon.order, Addon.db, Addon.accountDB, Addon.lastReport
    Addon.order = { "equipment", "spelldetails" }
    Addon:InitializeSettings({}, {})
    local ok, err = pcall(function()
        WithGlobals({
            C_PaperDollInfo = { GetInventorySlotInfo = function(name) if name == "HeadSlot" then return 1 end end },
            GetInventoryItemID = function(_, slot) if slot == 1 then return 100 end end,
            GetInventoryItemLink = function(_, slot) if slot == 1 then return "|Hitem:100|h[Helm]|h" end end,
            C_Item = {
                GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 7 } end,
                GetItemSpell = function() return "Helm Benefit", 883 end,
            },
            C_Spell = { GetSpellDescription = function() return "Helm bonus." end },
        }, function()
            local both = Addon:Collect()
            local text = Addon:Report(both)
            assert(not text:find("formatter failed", 1, true), text)
            assert(text:find("Stats: +7 AGI", 1, true), text)
            assert(not text:find("### Equipped item details", 1, true), text)
            assert(Addon:Export(both):find('["spelldetails"]', 1, true))

            assert(Addon:SetSectionEnabled("equipment", false))
            local alone = Addon:Report(Addon:Collect())
            assert(alone:find("### Equipped item details", 1, true), alone)
            assert(alone:find("Stats: +7 AGI", 1, true), alone)
            assert(alone:find("Item spell: Helm Benefit", 1, true), alone)
            assert(Addon:Report(both) == text, "the earlier report keeps its captured options")
        end)
    end)
    Addon.order, Addon.db, Addon.accountDB, Addon.lastReport = order, db, account, last
    assert(ok, err)
end

Tests["core.raw_export_is_stable"] = function()
    withTestCollector(function() return { value = Addon:Probe("GetServerTime") } end, function() end, function()
        local report = Addon:Collect()
        local text = Addon:Export(report, true)
        assert(text:find('"stale"', 1, true) and text == Addon:Export(report, true))
        assert(report.runtimeVerified == nil and not text:find("in-game verification pending", 1, true))
        assert(text:find('["apiCounts"]', 1, true) and text:find('["ok"] = 1', 1, true))
        assert(text:find('["eventStatus"]', 1, true) and text:find('["handlerErrors"]', 1, true))
        assert(report.uiSourceCommit == "2b3f09328bec9bc7ccc08aa3a15090d0307d86ac")
        assert(text:find('["uiSourceCommit"]', 1, true) and text:find('["conditions"]', 1, true))
        assert(not text:find('["sourceCommit"]', 1, true))
    end)
end

Tests["core.persist_roundtrip_and_guard"] = function()
    local saved = Addon.db
    Addon.db = { snapshots = {}, minimap = {} }
    assert(Addon:Persist("k", { items = { 1, 2 } }) == true)
    local entry = Addon:Persisted("k")
    assert(entry.capturedAt == 123456 and entry.data.items[2] == 2)
    assert(select(1, Addon:Persist("k", { bad = FCE_SECRET })) == false)
    assert(Addon:Persisted("k").data.items[2] == 2, "failed persist must not clobber the previous snapshot")
    Addon.db = nil
    assert(select(1, Addon:Persist("k", {})) == false)
    Addon.db = saved
end

Tests["core.events_are_contained"] = function()
    local before = #Addon.handlerErrors
    Addon:On("FCE_TEST_EVENT", function() error("handler failed") end)
    Addon.Dispatch(nil, "FCE_TEST_EVENT")
    assert(#Addon.handlerErrors == before + 1)
    Addon.handlerErrors[#Addon.handlerErrors] = nil
    Addon.handlers.FCE_TEST_EVENT = nil
    Addon.eventStatus.FCE_TEST_EVENT = nil
end

Tests["core.addon_loaded_creates_db"] = function()
    WithGlobals({ ForeverCharacterExportDB = false, ForeverCharacterExportAccountDB = false }, function()
        local saved, savedAccount = Addon.db, Addon.accountDB
        Addon.Dispatch(nil, "ADDON_LOADED", "SomeOtherAddon")
        assert(Addon.db == saved)
        Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
        assert(type(ForeverCharacterExportDB.snapshots) == "table" and Addon.db == ForeverCharacterExportDB)
        assert(Addon.accountDB == ForeverCharacterExportAccountDB and Addon:GetPreset() == "standard")
        Addon.db, Addon.accountDB = saved, savedAccount
    end)
end

Tests["core.addon_loaded_reads_guarded_toc_version"] = function()
    local db, account, last, version = Addon.db, Addon.accountDB, Addon.lastReport, Addon.version
    local ok, err = pcall(function()
        local metadata, calls = "  0.6.7-test  ", 0
        WithGlobals({
            ForeverCharacterExportDB = false,
            ForeverCharacterExportAccountDB = false,
            C_AddOns = { GetAddOnMetadata = function(name, key)
                if name == Addon.name and key == "Version" then
                    calls = calls + 1
                    return metadata
                end
            end },
        }, function()
            Addon.Dispatch(nil, "ADDON_LOADED", "SomeOtherAddon")
            assert(calls == 0 and Addon.version == version)
            Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
            assert(calls == 1 and Addon.version == "0.6.7-test")
            local report = Addon:Collect()
            assert(report.addonVersion == "0.6.7-test")
            assert(Addon:Report(report):find("# ForeverCharacterExport 0.6.7-test |", 1, true))
            assert(Addon:Export(report):find('["addonVersion"] = "0.6.7-test"', 1, true))

            for _, value in ipairs({ FCE_SECRET, FCE_DENIED, "", "  ", 6 }) do
                metadata = value
                Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
                assert(Addon.version == "unknown")
            end
            metadata = nil
            Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
            assert(Addon.version == "unknown")
            WithGlobals({ C_AddOns = false }, function()
                Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
                assert(Addon.version == "unknown")
            end)
            assert(Addon:Collect().addonVersion == "unknown")
            assert(Addon:Report(report):find("# ForeverCharacterExport 0.6.7-test |", 1, true))
        end)
    end)
    Addon.db, Addon.accountDB, Addon.lastReport, Addon.version = db, account, last, version
    assert(ok, err)
end

Tests["core.probe_list_field_ignores_unread_mixin_and_guards_selected_values"] = function()
    local colorMixin = { r = 1, g = 1, b = 1, GetRGB = function() return 1, 1, 1 end }
    WithGlobals({
        ProbeTooltipLike = function()
            return {
                lines = {
                    { type = 22, leftText = "Helm", leftColor = colorMixin, args = { { colorVal = colorMixin } } },
                    { type = 0, leftText = "25 Mana", rightText = "Instant", rightColor = colorMixin },
                },
                ignoredFn = function() end,
            }
        end,
        ProbeTooltipSecretLine = function()
            return { lines = { { type = 0, leftText = FCE_SECRET, leftColor = colorMixin } } }
        end,
        ProbeTooltipSecretList = function()
            return { lines = FCE_SECRET }
        end,
    }, function()
        local r = Addon:ProbeListField("ProbeTooltipLike", "lines", { "type", "leftText", "rightText" })
        assert(r.status == "ok")
        local data = Addon:Val(r)
        assert(#data.lines == 2 and data.lines[1].type == 22 and data.lines[1].leftText == "Helm")
        assert(data.lines[1].leftColor == nil and data.lines[1].args == nil)
        assert(data.lines[2].rightText == "Instant" and data.lines[2].rightColor == nil)

        assert(Addon:ProbeListField("ProbeTooltipSecretLine", "lines", { "type", "leftText" }).status == "restricted")
        assert(Addon:ProbeListField("ProbeTooltipSecretList", "lines", { "type", "leftText" }).status == "restricted")
    end)
end

Tests["core.registration_confirms_boolean_and_never_stringifies_unknown_errors"] = function()
    local frame, errors = Addon.eventFrame, Addon.handlerErrors
    local register = frame.RegisterEvent
    local event = "FCE_TEST_STATUS"
    local opaque = setmetatable({}, { __tostring = function() error("must not stringify error objects") end })
    local ok, err = pcall(function()
        Addon.handlerErrors = {}
        local function try(fn, handler)
            frame.RegisterEvent = fn
            Addon.handlers[event] = nil
            Addon:On(event, handler or function() end)
            return Addon.eventStatus[event]
        end
        assert(try(function() return true end) == "registered")
        for _, value in ipairs({ false, FCE_SECRET, FCE_DENIED, 1 }) do
            assert(try(function() return value end):find("unavailable:", 1, true))
        end
        assert(try(function() end):find("unavailable:", 1, true))
        assert(try(function() error(opaque, 0) end):find("non-string error", 1, true))
        assert(try(function() error(FCE_SECRET, 0) end):find("inaccessible error", 1, true))
        try(function() return true end, function() error(opaque, 0) end)
        local ran = 0
        Addon:On(event, function() error(FCE_DENIED, 0) end)
        Addon:On(event, function() ran = ran + 1 end)
        Addon.Dispatch(nil, event)
        assert(ran == 1 and #Addon.handlerErrors == 2)
        assert(Addon.handlerErrors[1]:find("non-string error", 1, true))
        assert(Addon.handlerErrors[2]:find("inaccessible error", 1, true))
        WithGlobals({ issecretvalue = function() error(opaque, 0) end }, function()
            assert(Addon:Failure(opaque).status == "restricted")
        end)
    end)
    frame.RegisterEvent, Addon.handlerErrors = register, errors
    Addon.handlers[event], Addon.eventStatus[event] = nil, nil
    assert(ok, err)
end

Tests["core.unreadable_formatter_exception_is_safe_and_section_diagnostics_survive"] = function()
    withTestCollector(function() return { value = "kept" } end, function() error(FCE_SECRET, 0) end, function()
        local report = Addon:Collect()
        assert(Addon:Report(report):find("<restricted: formatter failed: inaccessible error value>", 1, true))
        assert(Addon:DiagnosticSection(report, "zz_test"):find("kept", 1, true))
    end)
end

Tests["core.bad_epochs_and_clock_reversal_preserve_the_last_cache"] = function()
    local db = Addon.db
    local ok, err = pcall(function()
        Addon.db = { snapshots = {} }
        local saved = { data = { useful = true }, capturedAt = 12 }
        Addon.db.snapshots.bank = saved
        for _, epoch in ipairs({ false, 0, -1, 1.5, math.huge, 0/0, "12", FCE_DENIED }) do
            WithGlobals({ GetServerTime = function() return epoch end }, function()
                assert(not Addon:Persist("bank", {}))
                assert(Addon.db.snapshots.bank == saved)
                assert(Addon:Age(epoch) == "age unknown")
            end)
        end
        WithGlobals({ GetServerTime = false }, function() assert(not Addon:Persist("bank", {})) end)
        WithGlobals({ GetServerTime = function() return 11 end }, function()
            assert(not Addon:Persist("bank", {}) and Addon:Persisted("bank") == saved)
        end)
        WithGlobals({ GetServerTime = function() return 13 end }, function()
            assert(Addon:Persist("bank", { new = true }) and Addon:Persisted("bank").capturedAt == 13)
        end)
    end)
    Addon.db = db
    assert(ok, err)
end

Tests["core.capture_caches_are_shared_only_within_the_same_collect"] = function()
    local order, collectors, cache, opts = Addon.order, Addon.collectors, Addon.spellBookProbeCache,
        Addon.collectionOptions
    local last, sentinel = Addon.lastReport, {}
    local ok, err = pcall(function()
        Addon.spellBookProbeCache = sentinel
        local previousCapture, previousSpells
        Addon.order = { "equipment", "spelldetails" }
        Addon.collectors = {
            equipment = function(self, _, capture)
                assert(type(capture.itemFacts) == "table" and next(capture.itemFacts) == nil)
                assert(type(self.spellBookProbeCache) == "table" and self.spellBookProbeCache ~= sentinel)
                assert(capture ~= previousCapture and self.spellBookProbeCache ~= previousSpells)
                previousCapture, previousSpells = capture, self.spellBookProbeCache
                capture.itemFacts.test, self.spellBookProbeCache.test = "memo123", 7
                return {}
            end,
            spelldetails = function(self, _, capture)
                assert(capture.itemFacts.test == "memo123" and self.spellBookProbeCache.test == 7)
                return { ok = true }
            end,
        }
        local options = Addon:SnapshotOptions("full")
        for _ = 1, 2 do
            local report = Addon:Collect("cache test", options)
            assert(report.sections.spelldetails.ok and Addon.spellBookProbeCache == sentinel)
            assert(not Addon:Export(report):find("memo123", 1, true) and Addon.lastReport == last)
        end
        local success = pcall(Addon.Collect, Addon, "bad options", {})
        assert(not success and Addon.spellBookProbeCache == sentinel and Addon.collectionOptions == opts)
    end)
    Addon.order, Addon.collectors, Addon.spellBookProbeCache, Addon.collectionOptions = order, collectors, cache, opts
    Addon.lastReport = last
    assert(ok, err)
end

Tests["core.diagnostics_explain_off_info_missing_build_and_tally_contract"] = function()
    local order, summary = Addon.order, Addon.SectionSummary
    local ok, err = pcall(function()
        Addon.order = { "equipment" }
        local opts = Addon:SnapshotOptions("full")
        opts.sections.equipment.enabled = false
        WithGlobals({ GetBuildInfo = false }, function()
            local report = Addon:Collect("fixture", opts)
            local normal, diag = Addon:Report(report), Addon:DiagnosticSummary(report)
            assert(not normal:find("## equipment", 1, true) and normal:find("not collected): equipment", 1, true))
            for _, text in ipairs({ normal, diag }) do
                assert(text:find("WoW <unsupported:", 1, true) and not text:find("WoW nil", 1, true))
            end
            assert(diag:find("No sections enabled", 1, true) and diag:find("Off=1", 1, true))
            assert(Addon:DiagnosticSection(report, "equipment"):find('["disabled"] = true', 1, true))
            Addon.SectionSummary = function() return { { name = "equipment", level = "info", reportText = "Note" } } end
            diag = Addon:DiagnosticSummary(report)
            assert(diag:find("Info=1", 1, true) and diag:find("[info]: Note", 1, true))
        end)
        local example = { bad = Addon:State("error", "fixture") }
        local counts, problems = Addon:Tally(example)
        local cheap, details = Addon:Tally(example, false)
        assert(cheap.error == 1 and counts.error == 1 and #problems == 1 and details == nil)
    end)
    Addon.order, Addon.SectionSummary = order, summary
    assert(ok, err)
end

Tests["core.account_autosave_keeps_latest_good_tracks_failure_and_recovers_per_character"] = function()
    local oldDB, oldAccount, order, collectors = Addon.db, Addon.accountDB, Addon.order, Addon.collectors
    local formatters, last, origErrors = Addon.formatters, Addon.lastReport, Addon.handlerErrors
    local ok, err = pcall(function()
        local account = {}
        Addon:InitializeSettings({ snapshots = {} }, account)
        Addon:SetAutoSaveEnabled(true)
        Addon.handlerErrors = {}
        Addon.order = { "character", "equipment" }
        local state, name, now, guid = "partial", "Hunter", 100, "Player-1-A"
        local function logout() Addon.Dispatch(nil, "PLAYER_LOGOUT") end
        Addon.collectors = {
            character = function(self)
                if state == "identity" then error(FCE_SECRET, 0) end
                return { id = { name = self:Probe("UnitName", "player") } }
            end,
            equipment = function(self)
                if state == "equipment" then error("entire equipment collector failed") end
                return { slots = {}, partial = self:State("restricted", "an individual field was restricted") }
            end,
        }
        Addon.formatters = {
            character = function(_, _, out) out:Add("Identity OK") end,
            equipment = function(_, _, out)
                if state == "formatter" then error(FCE_SECRET, 0) end
                out:Add("Equipment OK")
            end,
        }
        WithGlobals({
            UnitName = function() return name end,
            UnitGUID = function() return guid end,
            GetServerTime = function() return now end,
        }, function()
            logout()
            local prior = account.characterSnapshots[guid]
            assert(prior.capturedAt == 100 and prior.report:find("Equipment OK", 1, true))
            for _, failure in ipairs({ "identity", "equipment", "formatter" }) do
                state, now = failure, now + 1
                logout()
                local attempt = account.characterSnapshotAttempts[guid]
                assert(account.characterSnapshots[guid] == prior)
                assert(attempt.status == "error" and attempt.capturedAt == now and not attempt.report)
                local fields = 0
                for _ in pairs(attempt) do fields = fields + 1 end
                assert(fields == 2)
            end
            local attempt, firstGuid = account.characterSnapshotAttempts[guid], guid
            Addon:InitializeSettings({ snapshots = {} }, account) -- previous failed attempt survives a reload
            state, now = "partial", 102
            logout()
            assert(account.characterSnapshots[guid] == prior and account.characterSnapshotAttempts[guid] == attempt)
            state, now, guid = "equipment", 105, FCE_DENIED
            logout()
            state, now, guid = "identity", nil, firstGuid
            logout()
            assert(account.characterSnapshotAttempts[guid] == attempt and account.characterSnapshots[guid] == prior)
            state, now, guid = "partial", 106, "Player-2-B"
            logout()
            assert(account.characterSnapshots[guid].capturedAt == 106 and account.characterSnapshotAttempts[firstGuid])
            guid, now = firstGuid, 107
            logout()
            assert(account.characterSnapshots[guid].capturedAt == 107 and account.characterSnapshotAttempts[guid] == nil)
            assert(Addon.lastReport == last and #Addon.handlerErrors == 0)
        end)
    end)
    Addon.db, Addon.accountDB, Addon.order, Addon.collectors = oldDB, oldAccount, order, collectors
    Addon.formatters, Addon.lastReport, Addon.handlerErrors = formatters, last, origErrors
    assert(ok, err)
end

Tests["core.table_with_denied_contents_is_restricted"] = function()
    local sealed = { name = "x" }
    WithGlobals({
        canaccesstable = function(value) return value ~= sealed end,
        ProbeSealed = function() return sealed end,
        ProbeNestedSealed = function() return { inner = sealed } end,
        ProbeOpen = function() return { inner = { 1 } } end,
    }, function()
        assert(Addon:Probe("ProbeSealed").status == "restricted")
        assert(Addon:Probe("ProbeNestedSealed").status == "restricted")
        assert(Addon:Probe("ProbeOpen").status == "ok")
        assert(Addon:Sanitize(sealed) == false)
    end)
end

Tests["core.clean_removes_every_ui_escape"] = function()
    for _, case in ipairs({
        { "plain", "plain" },
        { "|cff1eff00|Hitem:1:2|h[Blade]|h|r x2", "[Blade] x2" },
        { "|cnRED_FONT_COLOR:Requires Level 10|r", "Requires Level 10" },
        { "|cnGREEN_FONT_COLOR:|Hspell:5|h[Rank 1: Bolt]|h|r", "[Rank 1: Bolt]" },
        { "|TInterface\\Icons\\x:0|t5 |A:coin-gold:12:12|agold", "5 gold" },
        { "one|ntwo\r\nthree", "one two three" },
        { "a||b|zc", "a/b/zc" }, -- a literal pipe, then an unknown escape
        { "||cffffffffraw", "/cffffffffraw" }, -- an escaped pipe does not start a color
        { "|Wno wrap|w", "no wrap" },
    }) do
        local text = Addon:Clean(case[1])
        assert(text == case[2], case[1] .. " -> " .. text)
    end
    assert(tostring(Addon:Clean(12)) == "12", "numbers pass through")
end

Tests["core.clean_resolves_grammar_escapes"] = function()
    for _, case in ipairs({
        { "Lasts 1 |4hour:hours;.", "Lasts 1 hour." },
        { "Lasts 2 |4hour:hours;.", "Lasts 2 hours." },
        { "1.5 |4sec:sec;, 1 |4min:mins;", "1.5 sec, 1 min" }, -- each uses its own number
        { "21 |4день:дня:дней;", "21 день" }, { "22 |4день:дня:дней;", "22 дня" },
        { "11 |4день:дня:дней;", "11 дней" }, { "5 |4день:дня:дней;", "5 дней" },
        -- Korean particles follow the final consonant, also through a closing bracket or a number.
        { "검|1을;를; 듭니다", "검을 듭니다" }, { "도끼|1을;를; 듭니다", "도끼를 듭니다" },
        { "[서리검]|1이;가;", "[서리검]이" }, { "숲|1으로;로;", "숲으로" }, { "마을|1으로;로;", "마을로" },
        { "10|1을;를;", "10을" }, { "2|1을;를;", "2를" }, { "7|1으로;로;", "7로" },
        { "|cffffffff검|r|1은;는;", "검은" }, -- colors do not separate the noun from its particle
        { "le chef |2 Orgrimmar, |2 Durotar", "le chef d'Orgrimmar, de Durotar" },
        { "|3-6(Огриммар)", "Огриммар" },
    }) do
        local text = Addon:Clean(case[1])
        assert(text == case[2], case[1] .. " -> " .. text)
    end
end
