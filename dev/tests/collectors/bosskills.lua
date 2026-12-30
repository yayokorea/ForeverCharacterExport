local Addon = AddonUnderTest

local function run(preset, rows, options)
    local section, text
    local api = {
        GetStatisticsCategoryList = function() return { [5] = 14821, [1] = 128 } end,
        GetCategoryNumAchievements = function(category)
            assert(category == 14821)
            return #rows
        end,
        GetStatistic = function(category, i)
            assert(category == 14821)
            return unpack(rows[i])
        end,
        GetAchievementInfo = function(id) return id, "보스 " .. id end,
    }
    for k, v in pairs(options or {}) do api[k] = v end
    WithGlobals(api, function()
        local previous = Addon.collectionOptions
        Addon.collectionOptions = Addon:SnapshotOptions(preset)
        section = Addon.collectors.bosskills(Addon)
        if section.rows then
            local out = Addon:NewWriter()
            Addon.formatters.bosskills(Addon, section, out)
            text = out:Output()
        end
        Addon.collectionOptions = previous
    end)
    return section, text
end

Tests["collector.bosskills.presets_and_duplicate_rivendare"] = function()
    assert(not Addon:SnapshotOptions("compact").sections.bosskills.enabled)
    local rows = {
        { "7", false, 1097 }, { 12, false, 15031 }, { 12, false, 15031 }, { 4, false, 1098 },
        { 10, true, 1092 }, { 0, false, 1093 }, { "--", false, 1095 }, { 3, false, 15329 },
    }
    local calls = 0
    local section, summary = run("standard", rows, { GetAchievementInfo = function() calls = calls + 1 end })
    assert(calls == 0 and #section.issues == 0)
    assert(summary:find("Unique bosses defeated: 2", 1, true), summary)
    assert(summary:find("Total recorded kills: 16", 1, true), summary)
    local _, full = run("full", rows)
    assert(full:find("보스 15031: 12", 1, true) and full:find("보스 1098: 4", 1, true), full)
    assert(not full:find("보스 1097", 1, true))
end

Tests["collector.bosskills.missing_category_and_empty_statistics"] = function()
    assert(run("full", {}, { GetStatisticsCategoryList = function() return {} end }).status == "not_collected")
    assert(run("full", {}, { GetCategoryNumAchievements = function() return -1 end }).status == "error")
    assert(run("full", {}).status == "empty")
    assert(run("full", { { 0, false, 1097 }, { 8, true, 1098 } }).status == "empty")
end

Tests["collector.bosskills.partial_data_and_name_fallback"] = function()
    local section, text = run("full", { { 3, false, 1097 }, { "?", false, 1098 }, { 5, false, 99999 } },
        { GetAchievementInfo = function() return nil end })
    assert(#section.issues == 2 and section.total == 3)
    assert(text:find("Incomplete statistics", 1, true) and text:find("Statistic 1097: 3", 1, true), text)
    local _, failed = run("standard", { {} }, { GetStatistic = function() error("unavailable") end })
    assert(failed:find("Incomplete statistics", 1, true) and not failed:find("Total recorded kills", 1, true))
end
