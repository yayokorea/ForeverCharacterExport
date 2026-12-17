-- Mocked contract tests for the quests collector (not a WoW runtime).
local Addon = AddonUnderTest

local function header(title, collapsed)
    return { isHeader = true, isCollapsed = collapsed ~= false, questID = 0, title = title, level = 0 }
end

local function quest(id, title, level, extra)
    local info = { isHeader = false, isCollapsed = true, questID = id, title = title, level = level, frequency = 0,
        isTask = false, suggestedGroup = 0 }
    for key, value in pairs(extra or {}) do info[key] = value end
    return info
end

-- 3 headers + 3 quests, headers collapsed like the real game output; 3 quest rows == API total 3.
local function logApi(rows, overrides)
    local api = {
        GetNumQuestLogEntries = function()
            local quests = 0
            for _, row in ipairs(rows) do
                if not row.isHeader then quests = quests + 1 end
            end
            return #rows, quests
        end,
        GetMaxNumQuestsCanAccept = function() return 25 end,
        GetInfo = function(index) return rows[index] end,
        IsFailed = function() return false end,
        IsComplete = function(id) return id == 2002 end,
        ReadyForTurnIn = function(id) return id == 2002 end,
        GetQuestObjectives = function(id)
            if id == 2001 then
                return { { text = "Kill 3 boars: 1/3", type = "monster", finished = false, numFulfilled = 1, numRequired = 3 } }
            elseif id == 2002 then
                return { { text = "Find the key", type = "item", finished = true, numFulfilled = 1, numRequired = 1 } }
            end
            return {}
        end,
        GetAllCompletedQuestIDs = function() return { 99582, 456, 457, 3117 } end,
        GetTitleForQuestID = function(id)
            if id == 456 then return "|cff00ff00Old Quest|r" end
            return nil
        end,
    }
    for key, value in pairs(overrides or {}) do api[key] = value end
    return api
end

local function collect(api, fn, summary)
    WithGlobals({ C_QuestLog = api }, function()
        local detail = Addon.IsDetailFull
        Addon.IsDetailFull = function(_, name) return name == "quests" and not summary end
        local ok, section = pcall(Addon.collectors.quests, Addon)
        Addon.IsDetailFull = detail
        assert(ok, section)
        local out = Addon:NewWriter()
        Addon.formatters.quests(Addon, section, out)
        fn(section, out:Output())
    end)
end

local function sampleRows()
    return {
        header("Darnassus"),
        quest(2001, "Boar Hunt", 10),
        quest(2002, "Lost Key", 11, { frequency = 1 }),
        header("Teldrassil"),
        quest(2003, "Plain Talk", 11),
        header("Empty Zone"),
    }
end

Tests["collector.quests.normal_collapsed_headers_still_ok"] = function()
    collect(logApi(sampleRows()), function(section, text)
        assert(section.logCoverage.status == "ok", section.logCoverage.reason)
        assert(section.collapsedHeaders == 3 and section.visibleQuestCount == 3)
        assert(text:find("log coverage: ok - ", 1, true))
        assert(text:find("quest slots: 3 used / 25 max (6 log entries", 1, true), text)
        assert(text:find("#### Darnassus (2 quests, header collapsed in UI)", 1, true))
        assert(text:find("#### Empty Zone (0 quests", 1, true))
        assert(text:find("- Boar Hunt (2001) | level 10 | in progress | IsComplete=no ReadyForTurnIn=no", 1, true), text)
        assert(text:find("- Lost Key (2002) | level 11 | READY TO TURN IN | IsComplete=yes ReadyForTurnIn=yes | daily", 1, true))
        assert(text:find("    - [ ] Kill 3 boars: 1/3\n", 1, true))
        assert(text:find("    - [x] Find the key (1/1)", 1, true))
        assert(text:find("objectives: <empty: API returned an empty objective list", 1, true))
    end)
end

Tests["collector.quests.only_matching_display_progress_is_deduplicated"] = function()
    local api = logApi({ quest(2001, "Boar Hunt", 10) }, { GetQuestObjectives = function()
        return {
            { text = "|cff00ff001 ／ 3|r 멧돼지 처치", numFulfilled = 1, numRequired = 3 },
            { text = "Récupérez les 3 objets (1 / 3)", numFulfilled = 1, numRequired = 3 },
            { text = "멧돼지 3마리 처치: 2/3", numFulfilled = 1, numRequired = 3 },
            { text = "Kill 3 boars: 11/3", numFulfilled = 1, numRequired = 3 },
            { text = "Kill 3 boars: 1/30", numFulfilled = 1, numRequired = 3 },
            { text = "Find route 0.1/3", numFulfilled = 1, numRequired = 3 },
            { text = "Stages 1/3 and 2/3", numFulfilled = 1, numRequired = 3 },
            { text = "Kill 3 boars", numFulfilled = 1, numRequired = 3 },
            { text = "Kill 3 boars: 1/3", numFulfilled = 1 },
        }
    end })
    collect(api, function(section, text)
        assert(text:find("1 ／ 3 멧돼지 처치\n", 1, true), text)
        assert(text:find("Récupérez les 3 objets (1 / 3)\n", 1, true), text)
        assert(text:find("멧돼지 3마리 처치: 2/3 (1/3)\n", 1, true), text)
        assert(text:find("Kill 3 boars: 11/3 (1/3)\n", 1, true), text)
        assert(text:find("Kill 3 boars: 1/30 (1/3)\n", 1, true), text)
        assert(text:find("Find route 0.1/3 (1/3)\n", 1, true), text)
        assert(text:find("Stages 1/3 and 2/3 (1/3)\n", 1, true), text)
        assert(text:find("Kill 3 boars (1/3)\n", 1, true), text)
        assert(text:find("Kill 3 boars: 1/3\n", 1, true), text)
        assert(section.rows[1].objectives.values[1][1].numFulfilled == 1)
    end)
end

Tests["collector.quests.count_mismatch_is_not_collected_but_prints_rows"] = function()
    local rows = sampleRows()
    local api = logApi(rows, { GetNumQuestLogEntries = function() return #rows, 4 end })
    collect(api, function(section, text)
        assert(section.logCoverage.status == "not_collected")
        assert(section.logCoverage.reason:find("differ from the API quest total", 1, true))
        assert(text:find("- Boar Hunt (2001)", 1, true))
    end)
end

Tests["collector.quests.missing_row_is_reported_not_dropped"] = function()
    local rows = sampleRows()
    local api = logApi(rows, { GetInfo = function(index)
        if index == 3 then return nil end
        return rows[index]
    end })
    collect(api, function(section, text)
        assert(section.logCoverage.status == "not_collected")
        assert(section.missingRows == 1)
        assert(text:find("- log row 3: <not_collected", 1, true), text)
        assert(text:find("- Boar Hunt (2001)", 1, true) and text:find("- Plain Talk (2003)", 1, true))
    end)
end

Tests["collector.quests.empty_log"] = function()
    collect(logApi({}, { GetAllCompletedQuestIDs = function() return {} end }), function(section, text)
        assert(section.logCoverage.status == "empty")
        assert(section.completedIDs.status == "empty" and section.completedCoverage.status == "unverified" and section.completedCoverage.info)
        assert(text:find("quest log is empty", 1, true))
        assert(text:find("completed quests: <empty: ", 1, true), text)
    end)
end

Tests["collector.quests.completed_ids_sorted_titles_only_when_returned"] = function()
    local lookups = {}
    local api = logApi({}, {
        GetAllCompletedQuestIDs = function() return { 99582, 456, 456, 457, 3117, "invalid", -1 } end,
        GetTitleForQuestID = function(id)
            lookups[#lookups + 1] = id
            if id == 456 then return "|cff00ff00Old Quest|r" end
            if id == 457 then return FCE_SECRET end
            if id == 3117 then error("title failed") end
        end,
    })
    collect(api, function(section, text)
        assert(section.completedCoverage.status == "unverified")
        assert(section.mode == "full" and section.completedCount == 4)
        assert(text:find("completed quests: 4 ids (+2 non-id entries ignored)", 1, true))
        local titled = assert(text:find("  456 Old Quest\n", 1, true))
        local restricted = assert(text:find("  457 <restricted:", 1, true))
        local failed = assert(text:find("  3117 <error:", 1, true))
        local untitled = assert(text:find("  99582 <not_collected: title unavailable>", 1, true))
        assert(titled < restricted and restricted < failed and failed < untitled)
        assert(not text:find("  456 ", titled + 1, true))
        assert(section.titleLookup.status == "partial" and section.titleLookup.info
            and section.titleLookup.reason:find("1 of 4", 1, true))
        assert(table.concat(lookups, ",") == "456,457,3117,99582")
        local counts = Addon:Tally(section)
        assert(counts.restricted == 1 and counts.error == 1)
    end)
end

Tests["collector.quests.summary_keeps_raw_history_and_active_objectives"] = function()
    local calls = 0
    local api = logApi(sampleRows(), { GetTitleForQuestID = function() calls = calls + 1 end })
    local objectives = api.GetQuestObjectives
    api.GetQuestObjectives = function(id)
        local list = objectives(id)
        if id == 2001 then
            for index = 2, 21 do list[index] = { text = "Target " .. index } end
        end
        return list
    end
    collect(api, function(section, text)
        assert(calls == 0 and section.titleLookup == nil and section.completedTitles == nil)
        assert(section.mode == "summary" and section.completedCount == 4)
        assert(text:find("completed quests: 4 ids", 1, true))
        assert(text:find("completed coverage: unverified", 1, true))
        assert(text:find("Kill 3 boars: 1/3", 1, true))
        assert(text:find("Target 21", 1, true))
        assert(not text:find("99582", 1, true))
        local report = { sections = { quests = section } }
        local raw = Addon:Export(report)
        assert(raw:find('["mode"] = "summary"', 1, true) and raw:find("99582", 1, true))
        assert(not raw:find("GetTitleForQuestID", 1, true))
        assert(not Addon:Report(report, true):find("99582", 1, true))
    end, true)
end

Tests["collector.quests.unsupported_apis"] = function()
    collect(logApi(sampleRows(), { GetAllCompletedQuestIDs = false, GetInfo = false }), function(section, text)
        assert(section.completedIDs.status == "unsupported")
        assert(text:find("completed quests: <unsupported", 1, true))
        assert(section.logCoverage.status == "not_collected")
        assert(text:find("log row 1: <unsupported", 1, true), text)
    end)
    collect(logApi({}, { GetTitleForQuestID = false }), function(section, text)
        assert(section.titleLookup.status == "unsupported")
        assert(text:find("GetTitleForQuestID): unsupported", 1, true))
        assert(text:find("  99582 <not_collected: title unavailable>", 1, true))
    end)
end

Tests["collector.quests.restricted_objectives_do_not_erase_other_quests"] = function()
    local api = logApi(sampleRows(), { GetQuestObjectives = function(id)
        if id == 2001 then return { { text = FCE_SECRET, finished = false } } end
        return { { text = "Fine", finished = false, numFulfilled = 0, numRequired = 2 } }
    end })
    collect(api, function(section, text)
        assert(section.logCoverage.status == "ok")
        assert(text:find("objectives: <restricted", 1, true), text)
        assert(text:find("    - [ ] Fine (0/2)", 1, true))
        assert(text:find("completed quests: 4 ids", 1, true))
    end)
end

Tests["collector.quests.nil_returns_stay_not_collected"] = function()
    local api = logApi(sampleRows(), {
        IsComplete = function() end,
        ReadyForTurnIn = function() end,
        GetQuestObjectives = function() end,
        GetMaxNumQuestsCanAccept = function() end,
    })
    collect(api, function(section, text)
        assert(section.logCoverage.status == "ok")
        local row = section.rows[2]
        assert(row.complete.status == "not_collected" and row.ready.status == "not_collected")
        assert(row.objectives.status == "not_collected")
        assert(text:find("state unclear", 1, true))
        assert(text:find("IsComplete=<not_collected", 1, true))
        assert(text:find("3 used / <not_collected", 1, true), text)
    end)
end

Tests["collector.quests.restricted_count_and_missing_counts"] = function()
    collect(logApi({}, { GetNumQuestLogEntries = function() return FCE_SECRET, 0 end }), function(section, text)
        assert(section.counts.status == "restricted" and section.logCoverage.status == "not_collected")
        assert(text:find("log coverage: <not_collected: quest log entry counts", 1, true))
    end)
    collect(logApi({}, { GetNumQuestLogEntries = function() end }), function(section)
        assert(section.counts.status == "not_collected" and section.logCoverage.status == "not_collected")
    end)
end

Tests["collector.quests.whole_api_missing"] = function()
    WithGlobals({ C_QuestLog = false }, function()
        local section = Addon.collectors.quests(Addon)
        local out = Addon:NewWriter()
        Addon.formatters.quests(Addon, section, out)
        local text = out:Output()
        assert(section.counts.status == "unsupported" and section.completedIDs.status == "unsupported")
        assert(text:find("completed quests: <unsupported", 1, true))
        local counts = Addon:Tally(section)
        assert(counts.unsupported >= 3)
    end)
end

Tests["collector.quests.failed_unknown_and_no_are_distinct"] = function()
    local rows = {quest(1, "Failed quest", 1), quest(2, "Unreadable status", 1), quest(3, "Ordinary", 1)}
    local api = logApi(rows, { IsFailed = function(id)
        if id == 1 then return true elseif id == 2 then return FCE_SECRET else return false end
    end })
    collect(api, function(_, text)
        assert(text:find("Failed quest (1) | level 1 | FAILED", 1, true))
        assert(text:find("Unreadable status (2) | level 1 | state unclear", 1, true))
        assert(text:find("IsFailed=<restricted", 1, true))
        assert(text:find("Ordinary (3) | level 1 | in progress", 1, true))
    end)
end
