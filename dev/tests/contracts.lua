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
        assert(report.uiSourceCommit == "eac30af597e5aaa43a60f6675ef5fdcea100375f")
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
