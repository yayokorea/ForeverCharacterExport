-- Mocked contract tests for the talents collector (not a WoW runtime).
local function run()
    local addon = AddonUnderTest
    local section = addon.collectors.talents(addon)
    local out = addon:NewWriter()
    addon.formatters.talents(addon, section, out)
    return out:Output(), section
end

local function has(text, needle)
    assert(string.find(text, needle, 1, true), "missing '" .. needle .. "' in:\n" .. text)
end

local function lacks(text, needle)
    assert(not string.find(text, needle, 1, true), "unexpected '" .. needle .. "' in:\n" .. text)
end

-- Fixture: tree 20 with nodes 30 (2/5 ranks), 31 (0 ranks), 32 (choice node, committed entry 52).
local function fixture(options)
    options = options or {}
    local nodes = options.nodes or {
        [30] = { ID = 30, currentRank = 2, ranksPurchased = 2, maxRanks = 5, activeEntry = { entryID = 50, rank = 2 },
            entryIDs = { 50 }, entryIDsWithCommittedRanks = { 50 } },
        [31] = { ID = 31, currentRank = 0, ranksPurchased = 0, maxRanks = 1, entryIDs = { 51 },
            entryIDsWithCommittedRanks = {} },
        [32] = { ID = 32, currentRank = 1, ranksPurchased = 1, maxRanks = 1, entryIDs = { 52, 53 },
            entryIDsWithCommittedRanks = { 52 } },
    }
    local order = options.order or { 30, 31, 32 }
    local entries = options.entries or {
        [50] = { definitionID = 60, maxRanks = 5 },
        [51] = { definitionID = 61, maxRanks = 1 },
        [52] = { definitionID = 62, maxRanks = 1 },
    }
    local definitions = options.definitions or {
        [60] = { spellID = 100 },
        [61] = { spellID = 101 },
        [62] = { spellID = 102, overrideName = "Override Name" },
    }
    local names = options.names or { [100] = "Bite", [101] = "Claw", [102] = "Spell 102" }
    return {
        C_SpecializationInfo = {
            GetActiveSpecGroup = options.group or function() return 1 end,
            GetCombatConfigIDForSpecGroup = function(group)
                assert(group == 1)
                return 10
            end,
        },
        C_Traits = {
            GetConfigInfo = function(id)
                assert(id == 10)
                return { ID = 10, name = "Hunter", type = 4, treeIDs = { 20 } }
            end,
            ConfigHasStagedChanges = function() return false end,
            GetTreeNodes = function(id)
                assert(id == 20)
                return order
            end,
            GetTreeCurrencyInfo = options.currency or function(config, tree, exclude)
                assert(config == 10 and tree == 20 and exclude == true)
                return { { traitCurrencyID = 1, quantity = 9, spent = 2 } }
            end,
            GetNodeInfo = options.nodeInfo or function(config, node)
                assert(config == 10)
                return nodes[node]
            end,
            GetEntryInfo = function(config, entry)
                assert(config == 10)
                return entries[entry]
            end,
            GetDefinitionInfo = function(def) return definitions[def] end,
        },
        C_Spell = { GetSpellName = function(id) return names[id] end },
    }
end

local function zeroNodes()
    local nodes = {}
    for id = 30, 34 do
        nodes[id] = { ID = id, currentRank = 0, ranksPurchased = 0, maxRanks = 1, entryIDs = { id + 100 },
            entryIDsWithCommittedRanks = {} }
    end
    return nodes, { 30, 31, 32, 33, 34 }
end

Tests["collector.talents.purchased_nodes_with_points"] = function()
    WithGlobals(fixture(), function()
        local text = run()
        has(text, "Hunter (config ID 10")
        has(text, "active spec group: 1")
        has(text, "points: 2 spent / 9 available")
        has(text, "tree 20: 3 nodes read (3 ok, 0 unreadable)")
        has(text, "purchased talents: 2 nodes")
        has(text, "node 30 rank 2/5: Bite (spellID 100) [entry 50]")
        has(text, "node 32 rank 1/1: Override Name (spellID 102) [entry 52]")
        lacks(text, "node 31 rank")
        lacks(text, "no talents purchased")
    end)
end

Tests["collector.talents.explicit_none_purchased"] = function()
    local nodes, order = zeroNodes()
    local mocks = fixture({ nodes = nodes, order = order, currency = function()
        return { { traitCurrencyID = 1, quantity = 11, spent = 0 } }
    end })
    WithGlobals(mocks, function()
        local text = run()
        has(text, "points: 0 spent / 11 available")
        has(text, "tree 20: 5 nodes read (5 ok, 0 unreadable)")
        has(text, "no talents purchased")
        lacks(text, "purchased talents:")
    end)
end

Tests["collector.talents.currency_failure_is_not_none"] = function()
    local nodes, order = zeroNodes()
    WithGlobals(fixture({ nodes = nodes, order = order, currency = function() end }), function()
        local text = run()
        has(text, "points: <not_collected")
        has(text, "talent verdict: <not_collected")
        lacks(text, "no talents purchased")
    end)
end

Tests["collector.talents.empty_currency_list_is_not_none"] = function()
    local nodes, order = zeroNodes()
    WithGlobals(fixture({ nodes = nodes, order = order, currency = function() return {} end }), function()
        local text = run()
        has(text, "points: <not_collected")
        lacks(text, "no talents purchased")
    end)
end

Tests["collector.talents.missing_api_is_unsupported"] = function()
    WithGlobals({ C_SpecializationInfo = fixture().C_SpecializationInfo, C_Traits = false }, function()
        local text, section = run()
        has(text, "unsupported")
        has(text, "C_Traits.GetConfigInfo")
        lacks(text, "no talents purchased")
        assert(section.config.status == "unsupported")
    end)
end

Tests["collector.talents.nil_group_stays_not_collected"] = function()
    WithGlobals(fixture({ group = function() end }), function()
        local text, section = run()
        assert(section.activeGroup.status == "not_collected")
        has(text, "not_collected")
        lacks(text, "no talents purchased")
        lacks(text, "points: 0")
    end)
end

Tests["collector.talents.partial_failure_keeps_other_nodes"] = function()
    local mocks = fixture({ order = { 30, 31, 32, 33, 34 }, nodeInfo = function(_, node)
        if node == 31 then error("node unavailable", 0) end
        if node == 32 then return { ID = 32, currentRank = FCE_SECRET, ranksPurchased = 1 } end
        if node == 33 then return nil end
        if node == 34 then return { ID = 34, maxRanks = 1 } end
        return { ID = 30, currentRank = 3, ranksPurchased = 3, maxRanks = 5, activeEntry = { entryID = 50, rank = 3 } }
    end })
    WithGlobals(mocks, function()
        local text = run()
        has(text, "node 30 rank 3/5: Bite (spellID 100)")
        has(text, "tree 20: 5 nodes read (1 ok, 4 unreadable)")
        has(text, "unreadable node 31: <error: node unavailable [C_Traits.GetNodeInfo]>")
        has(text, "unreadable node 32: <restricted")
        has(text, "unreadable node 33: <not_collected")
        has(text, "unreadable node 34: <error: node info lacks numeric")
    end)
end

Tests["collector.talents.unreadable_node_blocks_none_verdict"] = function()
    local nodes, order = zeroNodes()
    nodes[33] = nil
    local mocks = fixture({ nodes = nodes, order = order })
    WithGlobals(mocks, function()
        local text = run()
        has(text, "unreadable node 33")
        has(text, "talent verdict: <not_collected: 1 of 5 nodes unreadable")
        lacks(text, "no talents purchased")
    end)
end

Tests["collector.talents.uncached_names_keep_ids"] = function()
    local mocks = fixture({ names = {}, definitions = { [60] = { spellID = 100 }, [62] = { spellID = 102 } },
        entries = { [50] = { definitionID = 60 }, [52] = {} } })
    WithGlobals(mocks, function()
        local text = run()
        has(text, "node 30 rank 2/5: <not_collected")
        has(text, "(spellID 100) [entry 50]")
        has(text, "node 32 rank 1/1: <not_collected: entry has no definitionID")
        has(text, "[entry 52]")
    end)
end

Tests["collector.talents.currency_node_mismatch_is_flagged"] = function()
    WithGlobals(fixture({ currency = function()
        return { { traitCurrencyID = 1, quantity = 9, spent = 0 } }
    end }), function()
        local text = run()
        has(text, "nodes show purchased ranks but the currency reports 0 spent")
    end)
end

Tests["collector.talents.full_preset_resolves_uninvested_nodes_and_edges"] = function()
    local addon = AddonUnderTest
    local savedOptions = addon.collectionOptions
    addon.collectionOptions = { preset = "full", sections = { talents = { includeUninvested = true } } }
    local mocks = fixture({
        nodes = {
            [30] = { ID = 30, currentRank = 2, ranksPurchased = 2, maxRanks = 5,
                activeEntry = { entryID = 50, rank = 2 }, entryIDs = { 50 }, entryIDsWithCommittedRanks = { 50 } },
            [31] = { ID = 31, currentRank = 0, ranksPurchased = 0, maxRanks = 3, canPurchaseRank = true,
                entryIDs = { 51 }, entryIDsWithCommittedRanks = {},
                visibleEdges = { { targetNode = 32, type = 1, visualStyle = 1, isActive = true } } },
        },
        order = { 30, 31 },
    })
    local ok, err = pcall(function()
        WithGlobals(mocks, function()
            local text, section = run()
            assert(section.includeUninvested == true)
            has(text, "uninvested talents: 1 nodes")
            has(text, "uninvested node 31 (0/3): Claw (spellID 101) [canPurchaseRank=true; affordability not checked] [edges -> 32]")
        end)
    end)
    addon.collectionOptions = savedOptions
    if not ok then error(err, 0) end
end

Tests["collector.talents.resolved_section_option_controls_uninvested_nodes"] = function()
    local addon = AddonUnderTest
    local savedOptions = addon.collectionOptions
    local mocks = fixture({
        nodes = {
            [30] = { ID = 30, currentRank = 2, ranksPurchased = 2, maxRanks = 5,
                activeEntry = { entryID = 50, rank = 2 }, entryIDs = { 50 }, entryIDsWithCommittedRanks = { 50 } },
            [31] = { ID = 31, currentRank = 0, ranksPurchased = 0, maxRanks = 3, canPurchaseRank = true,
                entryIDs = { 51 }, entryIDsWithCommittedRanks = {} },
        },
        order = { 30, 31 },
    })
    local ok, err = pcall(function()
        addon.collectionOptions = { preset = "standard", sections = { talents = { includeUninvested = true } } }
        WithGlobals(mocks, function()
            local text, section = run()
            assert(section.includeUninvested == true)
            has(text, "uninvested talents: 1 nodes")
            has(text, "uninvested node 31 (0/3): Claw (spellID 101) [canPurchaseRank=true; affordability not checked]")
        end)
        addon.collectionOptions = { preset = "full", sections = { talents = { includeUninvested = false } } }
        WithGlobals(mocks, function()
            local text, section = run()
            assert(section.includeUninvested == nil)
            lacks(text, "uninvested talents:")
        end)
    end)
    addon.collectionOptions = savedOptions
    if not ok then error(err, 0) end
end

Tests["collector.talents.zero_available_points_labels_unlocked_not_purchasable"] = function()
    local addon = AddonUnderTest
    local savedOptions = addon.collectionOptions
    addon.collectionOptions = { preset = "full", sections = { talents = { includeUninvested = true } } }
    local mocks = fixture({
        nodes = {
            [30] = { ID = 30, currentRank = 2, ranksPurchased = 2, maxRanks = 5,
                activeEntry = { entryID = 50, rank = 2 }, entryIDs = { 50 }, entryIDsWithCommittedRanks = { 50 } },
            [31] = { ID = 31, currentRank = 0, ranksPurchased = 0, maxRanks = 3, canPurchaseRank = true,
                entryIDs = { 51 }, entryIDsWithCommittedRanks = {} },
        },
        order = { 30, 31 },
        currency = function() return { { traitCurrencyID = 1, quantity = 0, spent = 2 } } end,
    })
    local ok, err = pcall(function()
        WithGlobals(mocks, function()
            local text = run()
            has(text, "uninvested node 31 (0/3): Claw (spellID 101) [canPurchaseRank=true; affordability not checked]")
            lacks(text, "[purchasable]")
        end)
    end)
    addon.collectionOptions = savedOptions
    if not ok then error(err, 0) end
end

Tests["collector.talents.off_canvas_and_hidden_nodes_are_annotated_not_dropped"] = function()
    local addon = AddonUnderTest
    local savedOptions = addon.collectionOptions
    addon.collectionOptions = { preset = "full", sections = { talents = { includeUninvested = true } } }
    local nodes = {
        [30] = { ID = 30, currentRank = 2, ranksPurchased = 2, maxRanks = 5, posX = 1620, posY = 2130,
            isVisible = true, activeEntry = { entryID = 50, rank = 2 }, entryIDs = { 50 },
            entryIDsWithCommittedRanks = { 50 } },
        [31] = { ID = 31, currentRank = 0, ranksPurchased = 0, maxRanks = 5, posX = 10280, posY = 5130,
            isVisible = true, entryIDs = { 51 }, entryIDsWithCommittedRanks = {} },
        [32] = { ID = 32, currentRank = 0, ranksPurchased = 0, maxRanks = 3, posX = 5020, posY = 2730,
            isVisible = true, entryIDs = { 52 }, entryIDsWithCommittedRanks = {} },
        [33] = { ID = 33, currentRank = 0, ranksPurchased = 0, maxRanks = 1, posX = 5620, posY = 3330,
            isVisible = false, entryIDs = { 53 }, entryIDsWithCommittedRanks = {} },
        [104982] = { ID = 104982, currentRank = 0, ranksPurchased = 0, maxRanks = 5, posX = 102800, posY = 5740,
            isVisible = true, entryIDs = { 54 }, entryIDsWithCommittedRanks = {} },
        [105003] = { ID = 105003, currentRank = 0, ranksPurchased = 0, maxRanks = 5, posX = 6820, posY = 39300,
            isVisible = true, entryIDs = { 55 }, entryIDsWithCommittedRanks = {} },
    }
    local entries = {
        [50] = { definitionID = 60 }, [51] = { definitionID = 61 }, [52] = { definitionID = 62 },
        [53] = { definitionID = 63 }, [54] = { definitionID = 64 }, [55] = { definitionID = 65 },
    }
    local definitions = {
        [60] = { spellID = 100 }, [61] = { spellID = 101 }, [62] = { spellID = 102 },
        [63] = { spellID = 103 }, [64] = { spellID = 101 }, [65] = { spellID = 104 },
    }
    local names = { [100] = "Bite", [101] = "Lightning Reflexes", [102] = "Improved Stings",
        [103] = "Hidden Talent", [104] = "Deprecated Serpent" }
    local mocks = fixture({
        nodes = nodes,
        order = { 30, 31, 32, 33, 104982, 105003 },
        entries = entries,
        definitions = definitions,
        names = names,
    })
    local ok, err = pcall(function()
        WithGlobals(mocks, function()
            local text, section = run()
            assert(#section.trees[1].nodes == 6, "all nodes kept for auditability")
            has(text, "uninvested talents: 5 nodes")
            has(text, "uninvested node 31 (0/5): Lightning Reflexes (spellID 101)\n")
            has(text, "uninvested node 32 (0/3): Improved Stings (spellID 102)\n")
            has(text, "uninvested node 33 (0/1): Hidden Talent (spellID 103) [hidden]")
            lacks(text, "node 33 (0/1): Hidden Talent (spellID 103) [hidden] [off-canvas")
            has(text, "uninvested node 104982 (0/5): Lightning Reflexes (spellID 101) "
                .. "[off-canvas posX=102800 posY=5740; likely hidden/deprecated in UI]")
            has(text, "uninvested node 105003 (0/5): Deprecated Serpent (spellID 104) "
                .. "[off-canvas posX=6820 posY=39300; likely hidden/deprecated in UI]")
            lacks(text, "node 30 rank 2/5: Bite (spellID 100) [entry 50] [off-canvas")
        end)
    end)
    addon.collectionOptions = savedOptions
    if not ok then error(err, 0) end
end

Tests["collector.talents.failed_tree_blocks_none_and_separate_currencies"] = function()
    local nodes, order = zeroNodes()
    local api = fixture({ nodes = nodes, order = order })
    api.C_Traits.GetConfigInfo = function() return { treeIDs = { 20, 21 } } end
    api.C_Traits.GetTreeNodes = function(tree) if tree == 20 then return order end end
    api.C_Traits.GetTreeCurrencyInfo = function(_, tree)
        return { { traitCurrencyID = tree, spent = 0, quantity = tree == 20 and 0 or 10 } }
    end
    WithGlobals(api, function()
        local text = run()
        has(text, "tree node list was incomplete")
        lacks(text, "no talents purchased")
        lacks(text, "points: 0 spent / 10 available")
        has(text, "0 available (currency 20)")
        has(text, "10 available (currency 21)")
    end)
end

Tests["collector.talents.increased_or_unknown_is_not_a_purchase"] = function()
    local api = fixture({ order = { 30 }, nodes = {
        [30] = { currentRank = 2, ranksPurchased = 0, ranksIncreased = 2, maxRanks = 5, entryIDs = { 50 } }
    }, currency = function() return { { traitCurrencyID = 1, spent = 0, quantity = 1 } } end })
    WithGlobals(api, function()
        local text = run()
        has(text, "0 with verified purchases")
        has(text, "rank 2/5 (purchased 0) (increased 2)")
        lacks(text, "purchased talents: 1")
    end)
    api.C_Traits.GetNodeInfo = function() return { currentRank = 0 } end
    WithGlobals(api, function()
        local text = run()
        has(text, "purchased ranks unavailable")
        lacks(text, "no talents purchased")
    end)
end
