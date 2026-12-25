-- Mocked contract tests for the legacy collector (not a WoW runtime). Every number below is a fixture, not game data.
-- luacheck: read globals Constants EVALUATION_TREE_FLAG_PROGRESS_BAR LEGACY_TREE_PROFESSIONS LEGACY_TREE_ADVENTURE
-- luacheck: read globals LEGACY_TREE_PROGRESSION
local function run(section)
    local addon = AddonUnderTest
    section = section or addon.collectors.legacy(addon)
    local out = addon:NewWriter()
    addon.formatters.legacy(addon, section, out)
    return out:Output(), section
end

local function has(text, needle)
    assert(string.find(text, needle, 1, true), "missing '" .. needle .. "' in:\n" .. text)
end

local function lacks(text, needle)
    assert(not string.find(text, needle, 1, true), "unexpected '" .. needle .. "' in:\n" .. text)
end

local CONSTS = {
    LEGACY_REWARD_TRACK_FACTION_ID = 900, LEGACY_POINTS_TRAIT_CURRENCY_ID = 700,
    LEGACY_TREE_PROFESSIONS_ID = 11, LEGACY_TREE_ADVENTURE_ID = 12, LEGACY_TREE_PROGRESSION_ID = 13,
    LEGACY_DEFAULT_CATEGORY_HUNTER = 502,
}

-- Categories: 500 (top, no challenges), 502 (Hunter default, child of 500), 503 (other, top level).
-- Achievements (id, name, points, completed, month, day, year, description, flags, icon, rewardText, isGuild, earnedByMe)
local function fixture(options)
    options = options or {}
    local categories = options.categories or { 500, 502, 503 }
    local info = options.categoryInfo or {
        [500] = { "Legacy", -1 }, [502] = { "Hunter", 500 }, [503] = { "General", -1 },
    }
    local counts = options.categoryCounts or { [500] = { 0, 0, 0 }, [502] = { 3, 1, 2 }, [503] = { 1, 0, 1 } }
    local achievements = options.achievements or {
        [502] = {
            { 7001, "Mine", 5, true, 1, 2, 3, "Done here", 0, 0, "", false, true },
            { 7002, "Alt did it", 5, true, 1, 2, 3, "Done elsewhere", 0, 0, "", false, false },
            { 7003, "Kill things", 5, false, 0, 0, 0, "Do |cff00ff00stuff|r", 0, 0, "", false, false },
        },
        [503] = { { 7100, "General one", 1, false, 0, 0, 0, "x", 0, 0, "", false, false } },
    }
    local criteria = options.criteria or {
        [7001] = {},
        [7002] = { { "Alt part", 1, true, 1, 1, "", 0 } },
        [7003] = { { "Slay 10", 0, false, 4, 10, "", 1 }, { "Visit", 0, false, 0, 0, "", 0 } },
        [7100] = {},
    }
    local searchIDs = options.searchIDs or { 7001, 7002, 7003, 7100 }
    local mocks = {
        Constants = { LegacyConsts = options.consts or CONSTS },
        LEGACY_TREE_PROFESSIONS = "Professions Name", LEGACY_TREE_ADVENTURE = "Adventure Name",
        LEGACY_TREE_PROGRESSION = "Progression Name",
        EVALUATION_TREE_FLAG_PROGRESS_BAR = not options.noFlag and 1 or false,
        bit = { band = function(a, b) return (a % (2 * b)) >= b and b or 0 end },
        GetNumFilteredAchievements = function() return #searchIDs end,
        GetFilteredAchievementID = function(index) return searchIDs[index] end,
        GetCategoryList = options.categoryList or function() return categories end,
        GetCategoryInfo = function(id) return info[id][1], info[id][2] end,
        GetCategoryNumAchievements = function(id) return unpack(counts[id]) end,
        GetAchievementInfo = options.achievementInfo or function(category, index)
            local row = achievements[category] and achievements[category][index]
            if row then return unpack(row, 1, 13) end
        end,
        GetAchievementNumCriteria = function(id)
            return criteria[id] and #criteria[id] or nil
        end,
        GetAchievementCriteriaInfo = function(id, index) return unpack(criteria[id][index]) end,
        UnitClassBase = function() return options.classFile or "HUNTER", 3 end,
        C_AddOns = { IsAddOnLoaded = function() return false, false end },
        C_Traits = {
            GetTraitCurrencyForAchievement = function(currency, id)
                assert(currency == 700)
                if id == 7100 then return 0 end
                return id == 7003 and 3 or 1
            end,
            GetConfigIDByTreeID = options.configByTree or function(tree) return tree * 10 end,
            ConfigHasStagedChanges = function() return options.staged == true end,
            GetTreeCurrencyInfo = options.currency or function(config, tree, exclude)
                assert(config == tree * 10)
                if options.staged and exclude == false then
                    return { { traitCurrencyID = 700, quantity = 4, maxQuantity = 16, spent = 5, spentInTree = 1 } }
                end
                return { { traitCurrencyID = 700, quantity = 5, maxQuantity = 16, spent = 4, spentInTree = tree == 12 and 4 or 0 } }
            end,
            GetMaxAvailableTraitCurrency = function(currency, limit)
                assert(currency == 700 and limit == false)
                return 16
            end,
            GetTreeNodes = function(tree) return tree == 12 and { 1, 2 } or { 3 } end,
            GetNodeInfo = options.nodeInfo or function(_, node)
                if node == 1 then
                    return { currentRank = 2, ranksPurchased = 2, maxRanks = 3, activeEntry = { entryID = 50 } }
                end
                return { currentRank = 0, ranksPurchased = 0, maxRanks = 1, entryIDs = { 51 } }
            end,
            GetEntryInfo = function(_, entry) return { definitionID = entry + 10 } end,
            GetDefinitionInfo = function(def) return { spellID = def + 100 } end,
        },
        C_Spell = { GetSpellName = function(id) return "Perk " .. id end },
        C_MajorFactions = {
            GetCurrentRenownLevel = function(faction)
                assert(faction == 900)
                return options.renown or 2
            end,
            GetMajorFactionData = function()
                return { name = "Legacy", isUnlocked = true, renownLevel = options.renown or 2, maxLevel = 3,
                    renownReputationEarned = 10, renownLevelThreshold = 100 }
            end,
            GetRenownLevels = options.renownLevels or function()
                return {
                    { factionID = 900, level = 1, locked = false, isMilestone = false, isCapstone = false },
                    { factionID = 900, level = 2, locked = false, isMilestone = true, isCapstone = false },
                    { factionID = 900, level = 3, locked = true, isMilestone = false, isCapstone = true },
                }
            end,
            GetRenownRewardsForLevel = function(_, level)
                if level == 3 then return { { name = "Big Mount", mountID = 77, isAccountUnlock = true, isCollected = false } } end
                return {}
            end,
        },
    }
    return mocks
end

local function withOptions(detail, filter, fn)
    local addon = AddonUnderTest
    local saved = addon.collectionOptions
    addon.collectionOptions = { preset = "full", sections = {
        legacy = { enabled = true, detail = detail, legacyFilter = filter },
    } }
    local ok, err = pcall(fn)
    addon.collectionOptions = saved
    assert(ok, err)
end

local function withLimits(overrides, fn)
    local addon = AddonUnderTest
    local saved = addon.legacyLimits
    local limits = {}
    for key, value in pairs(saved) do limits[key] = value end
    for key, value in pairs(overrides) do limits[key] = value end
    addon.legacyLimits = limits
    local ok, err = pcall(fn)
    addon.legacyLimits = saved
    assert(ok, err)
end

Tests["collector.legacy.full_read"] = function()
    withOptions("full", "all", function() WithGlobals(fixture(), function()
        local text, section = run()
        has(text, "Faction ID: 900")
        has(text, "renown level: 2")
        has(text, "level 2 [milestone, current]")
        has(text, "level 3 [locked, capstone, next]: Big Mount (mount 77, account unlock)")
        has(text, "track levels: 3 total, 3 listed")
        has(text, "Point currency: 700")
        has(text, "Earned (reward-track level): 2")
        has(text, "Available: 5")
        has(text, "Spent: 4")
        has(text, "Seasonal cap: 16")
        has(text, "Points bar maximum: 16")
        has(text, "Adventure Name")
        assert(section.trees[2].sourceKey == "ADVENTURE")
        has(text, "Points spent: 4")
        has(text, "invested node 1 rank 2/3: Perk 160 (spellID 160)")
        has(text, "No invested nodes")
        lacks(text, "Points spent: 0")
        lacks(text, "isCollected")
        assert(section.reward.byLevel[3].rewards.values[1][1].isCollected == false)
    end) end)
end

Tests["collector.legacy.challenges_account_vs_character"] = function()
    withOptions("full", "all", function() WithGlobals(fixture(), function()
        local text = run()
        has(text, "#### Legacy [500]")
        has(text, "#### Hunter [502]")
        has(text, "[7001] Mine | Earned by this character | Legacy points 1")
        has(text, "[7002] Alt did it | Completed on account | Legacy points 1")
        has(text, "Completed criteria: 1/1 (Alt part)")
        has(text, "[7003] Kill things | Legacy points 3 | Do stuff")
        has(text, "Slay 10: 4/10")
        has(text, "[7100] General one")
        has(text, "Challenges shown: 4")
        lacks(text, "not done")
        lacks(text, "criteria: none")
        lacks(text, "Legacy points 0")
    end) end)
end

Tests["collector.legacy.blizzard_visibility_is_id_based_and_keeps_ancestors"] = function()
    local mocks = fixture({ searchIDs = { 7100 }, categoryInfo = {
        [500] = { "Parent", -1 }, [502] = { "Shared name", -1 }, [503] = { "Shared name", 500 },
    } })
    withOptions("full", "all", function() WithGlobals(mocks, function()
        local text, section = run()
        has(text, "#### Parent [500]")
        has(text, "#### Shared name [503]")
        has(text, "Read entries outside the observed Blizzard results: 3")
        lacks(text, "#### Shared name [502]")
        lacks(text, "[7001]")
        assert(section.challenges.categories[2].id == 502 and section.challenges.listed[1].id == 7001)
    end) end)
end

Tests["collector.legacy.class_default_first_and_collection_caps_are_snapshotted"] = function()
    withOptions("full", "all", function() WithGlobals(fixture(), function()
        local section, text
        withLimits({ challengesFull = 2, categories = 2, criteriaFull = 0, visibleIDs = 2 }, function()
            text, section = run()
        end)
        text = run(section)
        has(text, "Blizzard search-match cap: 2 ID reads")
        has(text, "Category reads: 2/3 (cap 2)")
        has(text, "Challenge reads: 2 (cap 2) (collection capped)")
        has(text, "criteria cap reached")
        has(text, "[7001]")
        lacks(text, "[7100]")
        assert(section.scope.trimmed)
    end) end)
end

Tests["collector.legacy.progress_flag_unverified_prints_raw"] = function()
    WithGlobals(fixture({ noFlag = true }), function()
        local text = run()
        has(text, "Slay 10: raw count 4/10 (progress unverified)")
    end)
end

Tests["collector.legacy.locked_does_not_report_zero_points"] = function()
    WithGlobals(fixture({ configByTree = function() end, currency = function() end, renownLevels = function() return {} end }),
        function()
            local text = run()
            has(text, "Professions Name: <not_collected")
            has(text, "points: <not_collected: Legacy point balance unavailable>")
            has(text, "track levels: <not_collected: reward levels unavailable>")
            lacks(text, "Available:")
            lacks(text, "No invested nodes")
        end)
end

Tests["collector.legacy.renown_zero_is_reported_as_locked_hint"] = function()
    WithGlobals(fixture({ renown = 0 }), function()
        local text = run()
        has(text, "renown level: 0 (Legacy locked)")
    end)
end

Tests["collector.legacy.missing_apis_are_unsupported"] = function()
    WithGlobals({ Constants = false, C_Traits = false, C_MajorFactions = false, GetCategoryList = false,
        C_AddOns = false }, function()
        local text, section = run()
        has(text, "Legacy constants: <unsupported")
        has(text, "reward track: <unsupported")
        has(text, "<unsupported: Constants.LegacyConsts.LEGACY_TREE_PROFESSIONS_ID unavailable")
        has(text, "points: <not_collected")
        has(text, "Challenges: <unsupported: function unavailable at runtime [GetCategoryList]>")
        assert(section.challenges.categoryList.status == "unsupported")
        lacks(text, "Available:")
    end)
end

Tests["collector.legacy.staged_changes_are_separate"] = function()
    WithGlobals(fixture({ staged = true }), function()
        local text = run()
        has(text, "Staged changes: true")
        has(text, "Available: 5")
        has(text, "staged (unapplied) view differs: available=4 spent=5")
        has(text, "Node ranks may include staged changes.")
    end)
end

Tests["collector.legacy.partial_failures_keep_other_reads"] = function()
    local mocks = fixture({ nodeInfo = function(_, node)
        if node == 1 then error("node gone", 0) end
        return { currentRank = FCE_SECRET, ranksPurchased = 0 }
    end })
    local read = mocks.GetAchievementInfo
    mocks.GetAchievementInfo = function(category, index)
        if category == 502 and index == 2 then error("achievement boom", 0) end
        return read(category, index)
    end
    WithGlobals(mocks, function()
        local text = run()
        has(text, "unreadable node 1: <error: node gone [C_Traits.GetNodeInfo]>")
        lacks(text, "No invested nodes")
        has(text, "Row 2: <error: achievement boom [GetAchievementInfo]>")
        has(text, "[7001] Mine | Earned by this character")
        has(text, "[7003] Kill things")
    end)
end

Tests["collector.legacy.secret_values_are_restricted"] = function()
    WithGlobals(fixture({ currency = function() return FCE_SECRET end }), function()
        local text = run()
        has(text, "currency: <restricted")
        has(text, "points: <not_collected: Legacy point balance unavailable>")
    end)
end

Tests["collector.legacy.completed_flag_missing_is_unknown"] = function()
    local mocks = fixture({ achievementInfo = function(category, index)
        if category == 502 and index == 1 then return 7001, "Odd", 5, nil, 1, 2, 3, "d", 0, 0, "", false, nil end
    end })
    WithGlobals(mocks, function()
        local text = run()
        has(text, "[7001] Odd | <not_collected: completion flag>")
        has(text, "Unreadable challenge rows: 3")
    end)
end

Tests["collector.legacy.never_calls_state_changing_apis"] = function()
    local mocks = fixture()
    local forbidden = { "LoadAddOn", "C_AddOns.LoadAddOn", "SetAchievementSearchString", "SetAchievementFilter",
        "ToggleLegacySystemUI", "ToggleLegacyChallenges", "ShowLegacyChallenge" }
    local called = {}
    for _, name in ipairs(forbidden) do
        if not string.find(name, ".", 1, true) then
            mocks[name] = function() called[#called + 1] = name end
        end
    end
    mocks.C_AddOns.LoadAddOn = function() called[#called + 1] = "C_AddOns.LoadAddOn" end
    WithGlobals(mocks, function() run() end)
    assert(#called == 0, "state-changing API called: " .. table.concat(called, ","))
end

Tests["collector.legacy.relevant_filter_is_independent_of_detail"] = function()
    WithGlobals(fixture(), function()
        for _, detail in ipairs({ "summary", "full" }) do
            local section
            withOptions(detail, "relevant", function()
                local text
                text, section = run()
                has(text, "Detail level: " .. detail)
                has(text, "Filter: Relevant.")
                has(text, "[7001] Mine")
                has(text, "[7002] Alt did it")
                has(text, "[7003] Kill things")
                lacks(text, "[7100]")
                has(text, "Confirmed unstarted entries omitted: 1")
                local last = section.challenges.listed[4]
                assert(last.id == 7100 and last.criteria.total == 0 and last.relevanceOmitted)
            end)
            withOptions(detail, "all", function()
                has((run()), "[7100]")
                lacks((run(section)), "[7100]")
            end)
        end
    end)
end

Tests["collector.legacy.full_preset_defaults_to_all_and_can_override_filter"] = function()
    local addon = AddonUnderTest
    local oldDB, oldAccount = addon.db, addon.accountDB
    addon:InitializeSettings({}, {}, false)
    local ok, err = pcall(function()
        WithGlobals(fixture(), function()
            assert(addon:SetPreset("full"))
            local text, section = run()
            assert(section.challenges.cap == 400)
            has(text, "Detail level: full")
            has(text, "Filter: All.")
            has(text, "[7100]")
            assert(addon:SetSectionOption("legacy", "legacyFilter", "relevant"))
            text = run()
            has(text, "Detail level: full")
            has(text, "Filter: Relevant.")
            lacks(text, "[7100]")
        end)
    end)
    addon.db, addon.accountDB = oldDB, oldAccount
    assert(ok, err)
end

Tests["collector.legacy.completed_locations_are_grouped_with_exact_counts"] = function()
    local mocks = fixture({ criteria = {
        [7001] = { { "Punta Verde", 42, true, 1, 1, "", 0 }, { "Mares", 42, false, 0, 1, "", 0 },
            { "Colina roja", 42, true, 1, 1, "", 0 } },
    } })
    WithGlobals(mocks, function()
        local text = run()
        has(text, "Completed criteria: 2/3 (Punta Verde, Colina roja)")
        lacks(text, "Mares")
    end)
end

Tests["collector.legacy.partial_criteria_remain_visible_in_relevant_scope"] = function()
    local mocks = fixture({ criteria = {
        [7003] = { { "First location", 42, false, 0, 1, "", 0 }, { "Restricted", 42, FCE_SECRET, 0, 1, "", 0 } },
    } })
    withOptions("full", "relevant", function() WithGlobals(mocks, function()
        local text = run()
        has(text, "[7003] Kill things")
        has(text, "Criteria coverage: 1/2 completion flags read")
        has(text, "Criterion 2: <restricted")
        lacks(text, "Completed criteria: 0")
        lacks(text, "Completed criteria observed: 0")
    end) end)
end

Tests["collector.legacy.unavailable_visibility_keeps_raw_without_claiming_hidden"] = function()
    local mocks = fixture({ searchIDs = {} })
    WithGlobals(mocks, function()
        local text, section = run()
        has(text, "Blizzard search matches: <not_collected: Blizzard challenge search has no results>")
        lacks(text, "#### Hunter")
        lacks(text, "hidden")
        assert(section.challenges.listed[1].id == 7001)
    end)
    mocks = fixture({ searchIDs = { FCE_SECRET, 7100 } })
    withOptions("full", "all", function() WithGlobals(mocks, function()
        local text, section = run()
        has(text, "Blizzard search matches: 1 ID reads unavailable")
        has(text, "[7100] General one")
        lacks(text, "#### Hunter")
        assert(section.challenges.visibility.rows[1].status == "restricted")
    end) end)
end

Tests["collector.legacy.major_faction_struct_with_function_member_is_read_by_field"] = function()
    local mocks = fixture()
    mocks.C_MajorFactions.GetMajorFactionData = function()
        return { name = "Legacy", isUnlocked = true, renownLevel = 2, maxLevel = 3, renownReputationEarned = 10,
            renownLevelThreshold = 100, factionFontColor = { GetRGB = function() end }, highlights = { { title = "x" } } }
    end
    WithGlobals(mocks, function()
        local text, section = run()
        assert(section.reward.data.status == "ok", text)
        has(text, "faction data: name=Legacy isUnlocked=true renownLevel=2 maxLevel=3 progress=10/100")
    end)
end

Tests["collector.legacy.major_faction_secret_field_is_restricted"] = function()
    local mocks = fixture()
    mocks.C_MajorFactions.GetMajorFactionData = function() return { name = FCE_SECRET } end
    WithGlobals(mocks, function()
        local _, section = run()
        assert(section.reward.data.status == "restricted")
    end)
end

Tests["collector.legacy.forever_locked_renown_zero_skips_detailed_enumeration"] = function()
    local criteriaCalls = 0
    local mocks = fixture({ renown = 0, searchIDs = {} })
    mocks.GetAchievementNumCriteria = function()
        criteriaCalls = criteriaCalls + 1
        return 20
    end
    local detailCalls = 0
    local function dormant() detailCalls = detailCalls + 1 end
    mocks.C_MajorFactions.GetRenownRewardsForLevel = dormant
    mocks.C_MajorFactions.GetRenownLevels = dormant
    mocks.C_Traits.GetConfigIDByTreeID = dormant
    mocks.GetCategoryList = dormant
    mocks.GetNumFilteredAchievements = dormant
    withOptions("full", "all", function() WithGlobals(mocks, function()
        local text, section = run()
        has(text, "renown level: 0 (Legacy locked)")
        has(text, "MajorFactionData.isUnlocked is true, but Legacy UI stays locked while renownLevel <= 0")
        assert(detailCalls == 0, "locked collections should not enumerate rewards, trees or achievements")
        has(text, "Legacy UI is locked at renown level 0")
        lacks(text, "Open Legacy Challenges with an empty search")
        assert(criteriaCalls == 0, "invisible challenges must not read criteria")
        assert(not section.scope.trimmed, "unshown challenges must not trigger Scope: Trimmed")
        assert(section.challenges.legacyLocked == true)
    end) end)
end


Tests["collector.legacy.unlocked_catalog_preserves_reward_fallback_and_search_scope"] = function()
    local mocks = fixture()
    mocks.C_MajorFactions.GetRenownRewardsForLevel = function(_, level)
        if level == 3 then return {{ itemID = 276236, toastDescription = "Season reward" }} end
        return {}
    end
    withOptions("full", "all", function() WithGlobals(mocks, function()
        local text = run()
        has(text, "Season reward (item 276236, from toastDescription)")
        has(text, "completed/incomplete display filters are not applied")
    end) end)
end

Tests["collector.legacy.full_detail_reads_more_criteria_than_summary"] = function()
    local list = {}
    for index = 1, 12 do list[index] = { "Step " .. index, 0, false, index, 20, "", 1 } end
    local criteria = { [7001] = {}, [7002] = {}, [7003] = list, [7100] = {} }
    withOptions("full", "all", function() WithGlobals(fixture({ criteria = criteria }), function()
        local text = run()
        has(text, "Step 12: 12/20")
        lacks(text, "criteria cap reached")
    end) end)
    withOptions("summary", "all", function() WithGlobals(fixture({ criteria = criteria }), function()
        local text = run()
        lacks(text, "Step 12")
        has(text, "criteria cap reached")
    end) end)
end

Tests["collector.legacy.unreadable_nodes_are_listed_up_to_a_count"] = function()
    -- Readable nodes come first: the limit counts unreadable nodes, not their position in the tree.
    local mocks = fixture({ nodeInfo = function(_, node)
        if node > 15 then return nil end
        return { currentRank = 0, ranksPurchased = 0, maxRanks = 1, entryIDs = { 51 } }
    end })
    mocks.C_Traits.GetTreeNodes = function(tree)
        local nodes = {}
        for index = 1, tree == 12 and 28 or 1 do nodes[index] = index end
        return nodes
    end
    withOptions("full", "all", function() WithGlobals(mocks, function()
        local text = run()
        has(text, "unreadable node 16:")
        has(text, "unreadable node 25:")
        lacks(text, "unreadable node 26:")
        has(text, "... 3 more unreadable nodes")
    end) end)
end
