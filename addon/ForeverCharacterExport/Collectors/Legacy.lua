local _, Addon = ...
-- luacheck: read globals Constants EVALUATION_TREE_FLAG_PROGRESS_BAR
-- luacheck: read globals LEGACY_TREE_PROFESSIONS LEGACY_TREE_ADVENTURE LEGACY_TREE_PROGRESSION

-- Legacy section: Forever's challenge, point, perk-tree and reward-track system. Reads are passive.
--
-- Evidence. "F:" = dev/.tools/forever-research/Interface/AddOns/ (dev cache of the pinned commit
-- eac30af597e5aaa43a60f6675ef5fdcea100375f, not shipped), "U:" = references/upstream/Interface/AddOns/.
--  * Forever-only system: F:Blizzard_LegacySystem/Blizzard_LegacySystem.toc:3 (AllowLoadGameType: camelot) and :2
--    (LoadOnDemand).
--  * Constants.LegacyConsts.* (reward faction, points currency, tree IDs, default class categories):
--    F:Blizzard_APIDocumentationGenerated/LegacyConstantsDocumentation.lua:8-26. Read from the table at run time;
--    the numbers in this addon's tests are fixtures only.
--  * Source tree keys PROFESSIONS / ADVENTURE / PROGRESSION and display names LEGACY_TREE_*:
--    F:Blizzard_LegacySystem/Blizzard_LegacySystemConstants.lua:1-16.
--  * Default category per class (classFile -> LEGACY_DEFAULT_CATEGORY_*): Blizzard_LegacySystemConstants.lua:24-33;
--    the UI takes classFile from the 2nd return of UnitClass (Blizzard_LegacyChallenges.lua:97). This addon reads the
--    same classFilename through UnitClassBase (U:Blizzard_APIDocumentationGenerated/UnitDocumentation.lua:930-944,
--    first return).
--  * Challenge categories: GetCategoryList() (array of IDs) Blizzard_LegacyChallenges.lua:139; GetCategoryInfo(id) ->
--    name, parentID, top level parent is -1 (Blizzard_LegacyChallenges.lua:168,
--    Blizzard_LegacyChallengeTracker.lua:5,29); GetCategoryNumAchievements(id) -> total, complete, incomplete
--    (Blizzard_LegacyChallenges.lua:105, Blizzard_LegacySystemUtil.lua:20). These globals have NO generated
--    declaration in the mirror; the call sites are the only evidence, so each is read through Probe and reports
--    unsupported when absent.
--  * Visibility: Blizzard_LegacySystemUtil.lua:3-16 uses GetNumFilteredAchievements and GetFilteredAchievementID
--    as ID membership. Blizzard_LegacyChallenges.lua:124-153 shows matching categories and their ancestors.
--    Results reflect the current search and rebuild asynchronously (:39-43, :294-312). We only use positive
--    matches and leave unresolved visibility in diagnostics. 71139 matches this logic (comparison only).
--    In-game checks for 70790: compare All with the Legacy Challenges tab after its empty search settles,
--    then repeat with search text and immediately after a loading screen. Compare observed IDs and parent
--    categories, verify excluded rows in Raw Diagnostics, and compare completed exploration locations to the UI.
--  * GetAchievementInfo(categoryID, index): 1 id, 2 name, 3 points, 4 completed, 8 description
--    (Blizzard_LegacyChallengeButton.lua:284), 11 rewardText (Blizzard_LegacyAchievementOverrides.lua:44),
--    13 wasEarnedByMe (Blizzard_LegacyChallengeDetailPane.lua:44). Other positions are not used (unverified).
--    "completed and not wasEarnedByMe" = done on another character, shown as incomplete by the Legacy UI
--    (Blizzard_LegacySystemUtil.lua:7-8 comment "Achievements earned by other characters count as incomplete",
--    Blizzard_LegacyAchievementOverrides.lua:21-23).
--  * Criteria: GetAchievementNumCriteria(id) (may be nil, UI uses "or 0": Blizzard_LegacyChallengeButton.lua:162);
--    GetAchievementCriteriaInfo(id, i) -> 1 text, 2 type, 3 completed, 4 quantity, 5 reqQuantity, 6 charName,
--    7 flags (Blizzard_LegacyChallengeButton.lua:172). The UI shows quantity/reqQuantity only when
--    bit.band(flags, EVALUATION_TREE_FLAG_PROGRESS_BAR) == that flag and reqQuantity > 0 (:46-49). The flag's numeric
--    value is read from the global. The criteria type and category IDs for Exploration are not identified in
--    the pinned source, so the report applies the same completed-criteria summary to every challenge.
--  * Challenge points: C_Traits.GetTraitCurrencyForAchievement(currencyID, achievementID) -> amount
--    (U:SharedTraitsDocumentation.lua:454-466; shown as the challenge's points by
--    Blizzard_LegacyAchievementOverrides.lua:25-27).
--  * Trees / currency: C_Traits.GetConfigIDByTreeID (MayReturnNothing) U:SharedTraitsDocumentation.lua:185-198,
--    GetTreeCurrencyInfo(configID, treeID, excludeStagedChanges) :537-551 with TreeCurrencyInfo{traitCurrencyID,
--    quantity, maxQuantity?, spent, spentInTree?} :1188-1197, GetMaxAvailableTraitCurrency(currencyID,
--    limitBySourcedMax) :338-352, ConfigHasStagedChanges :107-118, GetTreeNodes :586-601, GetNodeInfo :370-385.
--    The UI reads tree currency with excludeStagedChanges=false and uses the first entry of the first tree
--    (Blizzard_LegacySystemUtil.lua:43-52); this collector reads committed state (true) like Collectors/Talents.lua
--    and only adds the staged view when a staged change exists or is unknown.
--  * Points as the UI shows them: "earned" = renown level of the reward-track faction (renownCurrency,
--    Blizzard_LegacySystemUtil.lua:56), "available" = currency.quantity (Blizzard_LegacyTree.lua:317), "spent in
--    tree" = spentInTree (:102), "seasonal cap" tooltip = maxQuantity (:307), points bar maximum =
--    GetMaxAvailableTraitCurrency(currencyID, false) (Blizzard_LegacyChallenges.lua:364-366). Nothing is hardcoded.
--  * Reward track: C_MajorFactions.GetMajorFactionData(factionID) -> MajorFactionData (nilable)
--    U:MajorFactionsDocumentation.lua:26-39, fields :259-284; GetCurrentRenownLevel :11-24; GetRenownLevels ->
--    MajorFactionRenownLevelInfo{factionID, level, locked, isMilestone, isCapstone} :86-99,:311-321;
--    GetRenownRewardsForLevel(factionID, level) -> MajorFactionRenownRewardInfo[] :110-124,:323-345. UI use:
--    F:Blizzard_LegacySystem/Blizzard_LegacyRewardTrack.lua:36-40,162,169.
--  * Locked state: ToggleLegacySystemUI refuses to open at renown level <= 0
--    (Blizzard_LegacySystem_Bootstrap.lua:7-9).
--  * C_AddOns.IsAddOnLoaded(name) -> loadedOrLoading, loaded U:AddOnsDocumentation.lua:322-335 (informational only).
--  * C_Traits.GetEntryInfo / GetDefinitionInfo / C_Spell.GetSpellName: same evidence as Collectors/Talents.lua.

-- Snapshot these limits so cached reports describe the reads that produced them.
Addon.legacyLimits = Addon.legacyLimits or {
    categories = 120, -- categories read
    challenges = 80, -- challenge reads in Summary
    challengesFull = 400, -- challenge reads in Full
    visibleIDs = 2000, -- reads from the client search results
    criteria = 5, -- criteria reads per challenge in Summary
    criteriaFull = 40, -- criteria reads per challenge in Full
    rewardLevels = 40,
    rewardsPerLevel = 4,
    nodes = 200,      -- tree nodes read per tree
}

local TREES = {
    { key = "PROFESSIONS", constant = "LEGACY_TREE_PROFESSIONS_ID" },
    { key = "ADVENTURE", constant = "LEGACY_TREE_ADVENTURE_ID" },
    { key = "PROGRESSION", constant = "LEGACY_TREE_PROGRESSION_ID" },
}

local DEFAULT_CATEGORY_CONSTANT = {
    WARRIOR = "LEGACY_DEFAULT_CATEGORY_WARRIOR", PALADIN = "LEGACY_DEFAULT_CATEGORY_PALADIN",
    HUNTER = "LEGACY_DEFAULT_CATEGORY_HUNTER", ROGUE = "LEGACY_DEFAULT_CATEGORY_ROGUE",
    PRIEST = "LEGACY_DEFAULT_CATEGORY_PRIEST", SHAMAN = "LEGACY_DEFAULT_CATEGORY_SHAMAN",
    MAGE = "LEGACY_DEFAULT_CATEGORY_MAGE", WARLOCK = "LEGACY_DEFAULT_CATEGORY_WARLOCK",
    DRUID = "LEGACY_DEFAULT_CATEGORY_DRUID",
}

local function isNumber(v)
    return type(v) == "number"
end

local function isCount(v)
    return isNumber(v) and v >= 0 and v < math.huge and v == math.floor(v)
end

local function legacyConstants()
    if type(Constants) == "table" and type(Constants.LegacyConsts) == "table" then
        return Constants.LegacyConsts
    end
end

local function constantNumber(name)
    local consts = legacyConstants()
    local value = consts and consts[name]
    if isNumber(value) then return value end
end

local function treeDisplayName(key)
    local name
    if key == "PROFESSIONS" then name = LEGACY_TREE_PROFESSIONS
    elseif key == "ADVENTURE" then name = LEGACY_TREE_ADVENTURE
    elseif key == "PROGRESSION" then name = LEGACY_TREE_PROGRESSION end
    if type(name) == "string" and name ~= "" then return name end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Tree nodes (same confirmed-state approach and node reading as Collectors/Talents.lua)

local function nodeRank(info)
    if type(info) ~= "table" then return nil end
    local current, bought = info.currentRank, info.ranksPurchased
    if isNumber(current) and isNumber(bought) then return math.max(current, bought) end
    if isNumber(current) then return current end
    if isNumber(bought) then return bought end
end

local function pickEntryID(info)
    if type(info.activeEntry) == "table" and isNumber(info.activeEntry.entryID) then
        return info.activeEntry.entryID
    end
    local committed = info.entryIDsWithCommittedRanks
    if type(committed) == "table" and isNumber(committed[1]) then return committed[1] end
    if type(info.entryIDs) == "table" and #info.entryIDs == 1 and isNumber(info.entryIDs[1]) then
        return info.entryIDs[1]
    end
end

local function resolveNode(self, configID, node, info)
    local entryID = pickEntryID(info)
    if not entryID then
        node.entry = self:State("not_collected", "node has no identifiable purchased entry")
        return
    end
    node.entryID = entryID
    node.entry = self:Probe("C_Traits.GetEntryInfo", configID, entryID)
    local entry = self:Val(node.entry)
    if type(entry) ~= "table" then return end
    if not isNumber(entry.definitionID) then
        node.definition = self:State("not_collected", "entry has no definitionID")
        return
    end
    node.definitionID = entry.definitionID
    node.definition = self:Probe("C_Traits.GetDefinitionInfo", entry.definitionID)
    local definition = self:Val(node.definition)
    if type(definition) ~= "table" then return end
    node.overrideName = type(definition.overrideName) == "string" and definition.overrideName ~= ""
        and definition.overrideName or nil
    if isNumber(definition.spellID) then
        node.spellID = definition.spellID
        node.spellName = self:Probe("C_Spell.GetSpellName", definition.spellID)
    end
end

local function collectTree(self, spec, limits)
    local treeID = constantNumber(spec.constant)
    local tree = { sourceKey = spec.key, displayName = treeDisplayName(spec.key), treeID = treeID, nodes = {} }
    if not treeID then
        tree.traversal = self:State("unsupported", "Constants.LegacyConsts." .. spec.constant .. " unavailable")
        return tree
    end
    tree.config = self:Probe("C_Traits.GetConfigIDByTreeID", treeID)
    local configID = self:Val(tree.config)
    if not isNumber(configID) then
        tree.traversal = tree.config.status ~= "ok" and tree.config or self:State("error", "invalid trait config ID")
        return tree
    end
    tree.configID = configID
    tree.staged = self:Probe("C_Traits.ConfigHasStagedChanges", configID)
    -- excludeStagedChanges = true: committed state, like the talents section.
    tree.currency = self:Probe("C_Traits.GetTreeCurrencyInfo", configID, treeID, true)
    if self:Val(tree.staged) ~= false then
        -- staged state unknown or present: also keep the view the Legacy UI itself shows (excludeStagedChanges=false).
        tree.currencyWithStaged = self:Probe("C_Traits.GetTreeCurrencyInfo", configID, treeID, false)
    end
    tree.nodeList = self:Probe("C_Traits.GetTreeNodes", treeID)
    local nodeIDs = self:Val(tree.nodeList)
    if tree.nodeList.status == "ok" and type(nodeIDs) ~= "table" then
        tree.nodeState = self:State("error", "invalid tree node list")
    end
    if type(nodeIDs) ~= "table" then return tree end
    tree.nodeTotal = #nodeIDs
    for index, nodeID in ipairs(nodeIDs) do
        if index > limits.nodes then
            tree.nodesTruncated = true
            break
        end
        local node = { nodeID = nodeID, info = self:Probe("C_Traits.GetNodeInfo", configID, nodeID) }
        tree.nodes[#tree.nodes + 1] = node
        local info = self:Val(node.info)
        local rank = nodeRank(info)
        if rank then
            node.rank = rank
            node.maxRanks = isNumber(info.maxRanks) and info.maxRanks or nil
            node.ranksPurchased = isNumber(info.ranksPurchased) and info.ranksPurchased or nil
            if rank > 0 then resolveNode(self, configID, node, info) end
        elseif node.info.status == "ok" then
            node.info = self:State("error", "node info lacks numeric currentRank/ranksPurchased")
            node.info.api = "C_Traits.GetNodeInfo"
        end
    end
    return tree
end

-- ---------------------------------------------------------------------------------------------------------------
-- Points: one shared currency; pick the entry by the points currency constant, else the UI's "first entry".

local function currencyEntries(self, probe)
    local list = self:Val(probe)
    local result = {}
    if type(list) == "table" then
        for _, entry in ipairs(list) do
            if type(entry) == "table" and isNumber(entry.traitCurrencyID) then result[#result + 1] = entry end
        end
    end
    return result
end

local function pickPointsEntry(self, trees, currencyID, field)
    for _, tree in ipairs(trees) do
        local entries = currencyEntries(self, tree[field])
        for _, entry in ipairs(entries) do
            if entry.traitCurrencyID == currencyID then return entry, tree.sourceKey, false end
        end
    end
    -- No entry matches the constant (or it is unavailable): fall back to the first entry, as the UI does.
    for _, tree in ipairs(trees) do
        local entries = currencyEntries(self, tree[field])
        if entries[1] then return entries[1], tree.sourceKey, true end
    end
end

local function collectPoints(self, section)
    local points = { currencyID = constantNumber("LEGACY_POINTS_TRAIT_CURRENCY_ID") }
    local entry, treeKey, viaFirst = pickPointsEntry(self, section.trees, points.currencyID, "currency")
    if entry then
        points.entry, points.fromTree, points.viaFirstEntry = entry, treeKey, viaFirst
        local staged = pickPointsEntry(self, section.trees, entry.traitCurrencyID, "currencyWithStaged")
        points.stagedEntry = staged
    else
        points.state = self:State("not_collected", "Legacy point balance unavailable")
    end
    local currencyID = entry and entry.traitCurrencyID or points.currencyID
    if currencyID then
        -- limitBySourcedMax=false as the UI passes it (Blizzard_LegacyChallenges.lua:364).
        points.maxAvailable = self:Probe("C_Traits.GetMaxAvailableTraitCurrency", currencyID, false)
    end
    return points
end

-- ---------------------------------------------------------------------------------------------------------------
-- Reward track

local function collectReward(self, limits)
    local factionID = constantNumber("LEGACY_REWARD_TRACK_FACTION_ID")
    local reward = { factionID = factionID, byLevel = {}, itemNames = {} }
    if not factionID then
        reward.state = self:State("unsupported", "Constants.LegacyConsts.LEGACY_REWARD_TRACK_FACTION_ID unavailable")
        return reward
    end
    reward.level = self:Probe("C_MajorFactions.GetCurrentRenownLevel", factionID)
    -- Only the scalar fields the report prints are read. MajorFactionData also carries `highlights` (nested) and
    -- `factionFontColor` (type DBColorExport, not defined in the mirror; most likely a mixin-style object with
    -- function members). A whole-struct copy failed in-game with FCE_UNSUPPORTED_VALUE_TYPE (build 70790 report),
    -- so the struct is never copied whole. Field list: MajorFactionsDocumentation.lua:259-284.
    reward.data = self:ProbeFields("C_MajorFactions.GetMajorFactionData", {
        "name", "factionID", "isUnlocked", "renownLevel", "maxLevel", "renownReputationEarned",
        "renownLevelThreshold",
    }, factionID)
    local knownLevel = self:Val(reward.level)
    if isNumber(knownLevel) and knownLevel <= 0 then return reward end
    reward.levels = self:Probe("C_MajorFactions.GetRenownLevels", factionID)
    local levels = self:Val(reward.levels)
    if type(levels) == "table" then
        reward.levelTotal = #levels
        for index, info in ipairs(levels) do
            if index > limits.rewardLevels then
                reward.truncated = true
                break
            end
            if type(info) == "table" and isNumber(info.level) then
                local item = {
                    level = info.level, locked = info.locked, isMilestone = info.isMilestone,
                    isCapstone = info.isCapstone,
                    rewards = self:Probe("C_MajorFactions.GetRenownRewardsForLevel", factionID, info.level),
                }
                local rewards = self:Val(item.rewards)
                if type(rewards) == "table" then
                    item.rewardsTruncated = #rewards > limits.rewardsPerLevel or nil
                    -- MajorFactionsDocumentation.lua:338-340: name and toastDescription are both nilable.
                    -- Only fall back to C_Item.GetItemNameByID when both are absent.
                    for rIndex = 1, math.min(#rewards, limits.rewardsPerLevel) do
                        local r = rewards[rIndex]
                        if type(r) == "table" and (type(r.name) ~= "string" or r.name == "")
                            and (type(r.toastDescription) ~= "string" or r.toastDescription == "")
                            and isNumber(r.itemID) and r.itemID > 0 and not reward.itemNames[r.itemID] then
                            reward.itemNames[r.itemID] = self:Probe("C_Item.GetItemNameByID", r.itemID)
                        end
                    end
                end
                reward.byLevel[#reward.byLevel + 1] = item
            end
        end
    end
    return reward
end

-- ---------------------------------------------------------------------------------------------------------------
-- Challenges

local function parseChallenge(info)
    local values = info.values
    local fields = {}
    if not isCount(values[1]) or values[1] == 0 then return nil end
    fields.id = values[1]
    fields.name = type(values[2]) == "string" and values[2] or nil
    -- Not "boolean and v or nil": that turns false into nil.
    if type(values[4]) == "boolean" then fields.completed = values[4] end
    if type(values[13]) == "boolean" then fields.earnedByMe = values[13] end
    fields.description = type(values[8]) == "string" and values[8] or nil
    fields.rewardText = type(values[11]) == "string" and values[11] ~= "" and values[11] or nil
    return fields
end

local function readCriteria(self, entry, limits, progressFlag)
    entry.numCriteria = self:Probe("GetAchievementNumCriteria", entry.id)
    local count = self:Val(entry.numCriteria)
    local criteria = { rows = {}, complete = 0, unknown = 0 }
    entry.criteria = criteria
    if not isCount(count) then
        criteria.state = entry.numCriteria.status ~= "ok" and entry.numCriteria
            or self:State("error", "invalid criteria count")
        return
    end
    criteria.total = count
    criteria.truncated = count > limits.criteria or nil
    for index = 1, math.min(count, limits.criteria) do
        local row = { read = self:Probe("GetAchievementCriteriaInfo", entry.id, index) }
        criteria.rows[index] = row
        local done = self:Val(row.read, 3)
        if done == true then
            criteria.complete = criteria.complete + 1
        elseif done ~= false then
            criteria.unknown = criteria.unknown + 1
            row.state = row.read.status ~= "ok" and row.read
                or self:State("not_collected", "criterion completion flag unavailable")
        end

        local quantity, required, flags = self:Val(row.read, 4), self:Val(row.read, 5), self:Val(row.read, 7)
        if done == false and isNumber(quantity) and quantity > 0 then
            if not isNumber(required) then
                criteria.progressUnknown = true
                row.progressState = self:State("not_collected", "criterion target unavailable")
            elseif required > 0 then
                if isNumber(progressFlag) and isNumber(flags) then
                    row.progressFlag = self:Probe("bit.band", flags, progressFlag)
                    local mask = self:Val(row.progressFlag)
                    if mask == progressFlag then
                        row.progress, criteria.inProgress = true, true
                    elseif not isNumber(mask) then
                        row.progressUnverified, criteria.progressUnknown = true, true
                    end
                else
                    row.progressUnverified, criteria.progressUnknown = true, true
                end
            end
        elseif done == false and isNumber(required) and required > 0 and not isNumber(quantity) then
            criteria.progressUnknown = true
            row.progressState = self:State("not_collected", "criterion quantity unavailable")
        end
    end
end

-- Blizzard builds this ID set from the current search. Presence is useful evidence even after a search;
-- absence could be a search, readiness, cap or access issue, so it never classifies a category as internal.
local function readVisibility(self, cap)
    local visibility = { rows = {}, cap = cap }
    local ids = {}
    visibility.count = self:Probe("GetNumFilteredAchievements")
    local count = self:Val(visibility.count)
    if visibility.count.status ~= "ok" then
        visibility.state = visibility.count
    elseif not isCount(count) then
        visibility.state = self:State("error", "invalid Blizzard visibility result count")
    elseif count == 0 then
        visibility.state = self:State("not_collected", "Blizzard challenge search has no results")
    else
        visibility.truncated = count > cap or nil
        visibility.unreadable = 0
        for index = 1, math.min(count, cap) do
            local result = self:Probe("GetFilteredAchievementID", index)
            local id = self:Val(result)
            visibility.rows[index] = result
            if isCount(id) and id > 0 then
                ids[id] = true
            else
                visibility.unreadable = visibility.unreadable + 1
            end
        end
    end
    return visibility, ids
end

local function unstarted(entry)
    local criteria = entry.criteria
    return entry.completed == false and entry.earnedByMe ~= true and criteria and criteria.total ~= nil
        and criteria.complete == 0 and criteria.unknown == 0 and not criteria.truncated
        and not criteria.inProgress and not criteria.progressUnknown
end

local function markVisibleCategory(byID, category)
    while category and not category.visible do
        category.visible = true
        category = byID[category.parent]
    end
end

local function categoryUnder(byID, category, rootID)
    local seen = {}
    while category and not seen[category.id] do
        if category.id == rootID then return true end
        seen[category.id] = true
        category = byID[category.parent]
    end
    return false
end

local function readCategory(self, id)
    local category = { id = id, listed = 0, visibleCount = 0 }
    category.info = self:Probe("GetCategoryInfo", id)
    category.counts = self:Probe("GetCategoryNumAchievements", id)
    category.name = self:Val(category.info, 1)
    category.parent = self:Val(category.info, 2)
    category.total = self:Val(category.counts, 1)
    category.complete = self:Val(category.counts, 2)
    category.incomplete = self:Val(category.counts, 3)
    if category.counts.status == "ok" and not isCount(category.total) then
        category.countState = self:State("error", "invalid challenge count")
    end
    return category
end

local function readChallenge(self, category, index, pointsCurrencyID)
    local entry = { category = category.id, index = index, read = self:Probe("GetAchievementInfo", category.id, index) }
    if entry.read.status ~= "ok" then return entry end
    local fields = parseChallenge(entry.read)
    if not fields then
        entry.state = self:State("error", "missing challenge ID")
        return entry
    end
    for key, value in pairs(fields) do entry[key] = value end
    if pointsCurrencyID then
        entry.legacyPoints = self:Probe("C_Traits.GetTraitCurrencyForAchievement", pointsCurrencyID, entry.id)
    end
    return entry
end

local function collectChallenges(self, limits, pointsCurrencyID, full, filter, legacyLocked)
    local ch = {
        categories = {}, listed = {}, full = full, filter = filter, relevantOmitted = 0, unreadable = 0,
        legacyLocked = legacyLocked or nil, criteriaTruncatedCount = 0,
    }
    ch.cap = full and limits.challengesFull or limits.challenges
    ch.categoryCap = limits.categories

    ch.categoryList = self:Probe("GetCategoryList")
    local ids = self:Val(ch.categoryList)
    if ch.categoryList.status ~= "ok" then
        ch.traversal = ch.categoryList
    elseif type(ids) ~= "table" then
        ch.traversal = self:State("error", "invalid Legacy category list")
    elseif #ids == 0 then
        ch.traversal = self:State("not_collected", "Legacy category list is empty. Challenge data may still be loading")
    end
    if ch.traversal then return ch end

    ch.class = self:Probe("UnitClassBase", "player")
    local defaultConstant = DEFAULT_CATEGORY_CONSTANT[self:Val(ch.class)]
    ch.defaultCategoryID = defaultConstant and constantNumber(defaultConstant) or nil

    local byID = {}
    ch.categoryTotal = #ids
    ch.categoriesTruncated = #ids > limits.categories or nil
    for index = 1, math.min(#ids, limits.categories) do
        local id = ids[index]
        if isCount(id) and not byID[id] then
            local category = readCategory(self, id)
            ch.categories[#ch.categories + 1] = category
            byID[id] = category
        end
    end
    local visibleIDs
    ch.visibility, visibleIDs = readVisibility(self, limits.visibleIDs)

    -- Both detail modes read across categories, prioritizing the player's Blizzard default branch.
    -- Criteria are read only for entries matched by Blizzard visibility to avoid dumping hundreds of
    -- unshown criteria rows (and falsely tripping Scope: Trimmed) when the Legacy UI is closed or locked.
    local ordered, rest = {}, {}
    for _, category in ipairs(ch.categories) do
        if ch.defaultCategoryID and categoryUnder(byID, category, ch.defaultCategoryID) then
            ordered[#ordered + 1] = category
        else
            rest[#rest + 1] = category
        end
    end
    for _, category in ipairs(rest) do ordered[#ordered + 1] = category end
    local flagOK, progressFlag = self:Sanitize(EVALUATION_TREE_FLAG_PROGRESS_BAR)
    if not flagOK or not isCount(progressFlag) or progressFlag == 0 then progressFlag = nil end
    for _, category in ipairs(ordered) do
        if isCount(category.total) then
            local remaining = math.min(category.total, ch.cap - #ch.listed)
            if remaining < category.total then ch.truncated = true end
            for index = 1, remaining do
                local entry = readChallenge(self, category, index, pointsCurrencyID)
                ch.listed[#ch.listed + 1] = entry
                category.listed = category.listed + 1
                if not entry.id then
                    ch.unreadable = ch.unreadable + 1
                elseif visibleIDs[entry.id] then
                    readCriteria(self, entry, limits, progressFlag)
                    if entry.criteria and entry.criteria.truncated then
                        ch.criteriaTruncatedCount = ch.criteriaTruncatedCount + 1
                    end
                    markVisibleCategory(byID, category)
                    entry.visible = true
                    category.visibleCount = category.visibleCount + 1
                    if filter == "relevant" and unstarted(entry) then
                        entry.relevanceOmitted = true
                        ch.relevantOmitted = ch.relevantOmitted + 1
                    end
                end
            end
        end
    end
    return ch
end

local function formatCriteria(self, out, criteria)
    if criteria.state then
        out:State("  Criteria", criteria.state)
        return
    end
    if criteria.total == 0 then return end

    local completedNames = {}
    for _, row in ipairs(criteria.rows) do
        if self:Val(row.read, 3) == true then
            local name = self:Val(row.read, 1)
            completedNames[#completedNames + 1] = type(name) == "string" and name ~= "" and self:Clean(name)
                or "<not_collected: criterion name unavailable>"
        end
    end
    if criteria.truncated or criteria.unknown > 0 then
        local text = "  Criteria coverage: " .. (#criteria.rows - criteria.unknown) .. "/" .. criteria.total
            .. " completion flags read"
        if criteria.truncated then text = text .. " (criteria cap reached)" end
        out:Add(text)
        if criteria.complete > 0 then
            out:Add("  Completed criteria observed: " .. criteria.complete .. " (" .. table.concat(completedNames, ", ")
                .. ")")
        end
    elseif criteria.complete > 0 or criteria.total > 1 then
        local text = "  Completed criteria: " .. criteria.complete .. "/" .. criteria.total
        if #completedNames > 0 then text = text .. " (" .. table.concat(completedNames, ", ") .. ")" end
        out:Add(text)
    end

    for index, row in ipairs(criteria.rows) do
        if row.state then out:State("  Criterion " .. index, row.state) end
        if row.progressState then out:State("  Criterion " .. index .. " progress", row.progressState) end
        if row.progress or row.progressUnverified or row.progressFlag then
            local name = self:Val(row.read, 1)
            local label = type(name) == "string" and self:Clean(name) or ("Criterion " .. index)
            local quantity = self:Val(row.read, 4) .. "/" .. self:Val(row.read, 5)
            local tag = row.progressFlag and self:Describe(row.progressFlag)
            if row.progress then
                out:Add("  " .. label .. ": " .. quantity)
            elseif row.progressUnverified or tag then
                out:Add("  " .. label .. ": raw count " .. quantity .. " (progress unverified)"
                    .. (tag and (" " .. tag) or ""))
            end
        end
    end
end

local function formatChallenge(self, out, entry, full)
    local text = "- [" .. entry.id .. "] " .. (entry.name and self:Clean(entry.name) or "<not_collected: name>")
    if entry.earnedByMe == true then
        text = text .. " | Earned by this character"
    elseif entry.completed == true then
        text = text .. " | Completed on account"
        if entry.earnedByMe == nil then text = text .. " | <not_collected: character completion flag>" end
    elseif entry.completed == nil then
        text = text .. " | <not_collected: completion flag>"
    end

    local points = self:Val(entry.legacyPoints)
    if not isNumber(points) then
        text = text .. " | Legacy points " .. (entry.legacyPoints and self:Describe(entry.legacyPoints)
            or "<not_collected>")
    elseif points ~= 0 then
        text = text .. " | Legacy points " .. points
    end
    if full and entry.description and entry.description ~= "" then
        text = text .. " | " .. self:Clean(entry.description)
    end
    out:Add(text)
    formatCriteria(self, out, entry.criteria)
end

local function formatChallenges(self, out, ch)
    out:Add("### Challenges")
    if ch.filter == "relevant" then
        out:Add("Filter: Relevant. Shows earned challenges, progress, and entries with uncertain progress.")
    else
        out:Add("Filter: All. Shows challenges matched by Blizzard's current results within the collection limits.")
    end
    if ch.traversal then
        out:State("Challenges", ch.traversal)
        return
    end
    local visibility = ch.visibility
    out:Add("Search matches only: Blizzard's completed/incomplete display filters are not applied. "
        .. "Results may be loading.")
    if visibility.state then
        out:State("Blizzard search matches", visibility.state)
        if visibility.state.status == "not_collected" then
            if ch.legacyLocked then
                out:Add("Legacy UI is locked at renown level 0 (Blizzard_LegacySystem_Bootstrap); "
                    .. "challenge search results are unavailable until Legacy is unlocked.")
            else
                out:Add("Open Legacy Challenges with an empty search and export again once results appear.")
            end
        end
    elseif visibility.unreadable > 0 then
        out:Add("Blizzard search matches: " .. visibility.unreadable .. " ID reads unavailable. See Raw Diagnostics.")
    end
    if visibility.truncated then out:Add("Blizzard search-match cap: " .. visibility.cap .. " ID reads") end
    out:Add("Category reads: " .. #ch.categories .. "/" .. ch.categoryTotal
        .. (ch.categoriesTruncated and (" (cap " .. ch.categoryCap .. ")") or ""))
    out:Add("Challenge reads: " .. #ch.listed .. " (cap " .. ch.cap .. ")"
        .. (ch.truncated and " (collection capped)" or ""))
    if (ch.criteriaTruncatedCount or 0) > 0 then
        out:Add("Criteria cap reached on " .. ch.criteriaTruncatedCount .. " visible challenge(s).")
    end
    if ch.unreadable > 0 then
        out:Add("Unreadable challenge rows: " .. ch.unreadable .. ". See Raw Diagnostics.")
    end

    local byCategory, unmatched = {}, 0
    for _, entry in ipairs(ch.listed) do
        if entry.visible or not entry.id then
            local list = byCategory[entry.category] or {}
            byCategory[entry.category] = list
            list[#list + 1] = entry
        else
            unmatched = unmatched + 1
        end
    end
    out:Add("Read entries outside the observed Blizzard results: " .. unmatched .. ". See Raw Diagnostics.")
    if ch.filter == "relevant" then
        out:Add("Confirmed unstarted entries omitted: " .. ch.relevantOmitted)
    end
    local shown = 0
    for _, category in ipairs(ch.categories) do
        if category.visible then
            local label = type(category.name) == "string" and self:Clean(category.name)
                or (self:Describe(category.info) or "<not_collected: category name>")
            out:Add("#### " .. label .. " [" .. category.id .. "]")
            for _, entry in ipairs(byCategory[category.id] or {}) do
                if not entry.id then
                    out:State("- Row " .. entry.index, entry.state or entry.read)
                elseif not entry.relevanceOmitted then
                    shown = shown + 1
                    formatChallenge(self, out, entry, ch.full)
                end
            end
        end
    end
    out:Add("Challenges shown: " .. shown)
end

Addon:RegisterCollector("legacy", function(self)
    local limits = {}
    for key, value in pairs(Addon.legacyLimits) do limits[key] = value end
    local section = {
        observedAt = self:Timestamp(),
        limits = limits,
        scope = {},
        detailFull = self:IsDetailFull("legacy"),
        legacyFilter = self:GetLegacyFilter(),
    }
    if section.detailFull then limits.criteria = limits.criteriaFull end
    if not legacyConstants() then
        section.constants = self:State("unsupported", "Constants.LegacyConsts unavailable at runtime")
    end
    section.uiLoaded = self:Probe("C_AddOns.IsAddOnLoaded", "Blizzard_LegacySystem")
    section.uiLoaded.info = true
    section.reward = collectReward(self, limits)
    local renownLevel = self:Val(section.reward.level)
    local legacyLocked = isNumber(renownLevel) and renownLevel <= 0
    if legacyLocked then
        -- Bootstrap refuses to open the system. Keep the observed level/progress and any read
        -- errors, but don't walk dormant trees, the reward catalog, or the achievement search.
        section.challenges = { legacyLocked = true }
        return section
    end
    section.trees = {}
    for _, spec in ipairs(TREES) do
        section.trees[#section.trees + 1] = collectTree(self, spec, limits)
    end
    section.points = collectPoints(self, section)
    section.challenges = collectChallenges(self, limits, constantNumber("LEGACY_POINTS_TRAIT_CURRENCY_ID"),
        section.detailFull, section.legacyFilter, legacyLocked)
    local ch = section.challenges
    section.scope.trimmed = ch.truncated or ch.categoriesTruncated
        or (ch.visibility and ch.visibility.truncated) or section.reward.truncated
    for _, entry in ipairs(ch.listed) do
        if entry.visible and entry.criteria and entry.criteria.truncated then section.scope.trimmed = true end
    end
    for _, tree in ipairs(section.trees) do
        if tree.nodesTruncated then section.scope.trimmed = true end
    end
    for _, item in ipairs(section.reward.byLevel) do
        if item.rewardsTruncated then section.scope.trimmed = true end
    end
    return section
end, function(self, section, out)
    local limits = section.limits
    local reward, points, ch = section.reward, section.points, section.challenges
    out:Result("observed at (server epoch)", section.observedAt)
    out:Add("Detail level: " .. (section.detailFull and "full" or "summary"))
    if section.constants then out:State("Legacy constants", section.constants) end

    -- Reward track -------------------------------------------------------------------------------------------
    out:Add("### Reward track (renown)")
    if reward.state then
        out:State("reward track", reward.state)
    else
        out:Add("Faction ID: " .. reward.factionID)
        out:Result("renown level", reward.level, function(level)
            local text = tostring(level)
            if isNumber(level) and level <= 0 then
                text = text .. " (Legacy locked)"
            end
            return text
        end)
        local current = self:Val(reward.level)
        local factionData = self:Val(reward.data)
        out:Result("faction data", reward.data, function(data)
            if type(data) ~= "table" then return self:Fmt(data) end
            return "name=" .. self:Fmt(data.name) .. " isUnlocked=" .. self:Fmt(data.isUnlocked)
                .. " renownLevel=" .. self:Fmt(data.renownLevel) .. " maxLevel=" .. self:Fmt(data.maxLevel)
                .. " progress=" .. self:Fmt(data.renownReputationEarned) .. "/" .. self:Fmt(data.renownLevelThreshold)
        end)
        if type(factionData) == "table" and factionData.isUnlocked == true
            and ((isNumber(current) and current <= 0)
                or (isNumber(factionData.renownLevel) and factionData.renownLevel <= 0)) then
            out:Add("note: MajorFactionData.isUnlocked is true, but Legacy UI stays locked while renownLevel <= 0")
        end
        if ch.legacyLocked then
            out:Add("Legacy UI is locked at renown level 0 or below. "
                .. "Detailed rewards, point balances, trees and challenges were not queried.")
            return
        end
        local levelsTag = self:Describe(reward.levels)
        if levelsTag then
            out:Add("track levels: " .. levelsTag)
        elseif #reward.byLevel == 0 then
            out:Add("track levels: <not_collected: reward levels unavailable>")
        else
            local nextLevel
            for _, item in ipairs(reward.byLevel) do
                if isNumber(current) and item.level > current and (not nextLevel or item.level < nextLevel) then
                    nextLevel = item.level
                end
            end
            out:Add("track levels: " .. reward.levelTotal .. " total, " .. #reward.byLevel .. " listed"
                .. (reward.truncated and " (cap " .. limits.rewardLevels .. ")" or ""))
            for _, item in ipairs(reward.byLevel) do
                local marks = {}
                if item.locked == true then marks[#marks + 1] = "locked" end
                if item.isMilestone == true then marks[#marks + 1] = "milestone" end
                if item.isCapstone == true then marks[#marks + 1] = "capstone" end
                if isNumber(current) and item.level == current then marks[#marks + 1] = "current" end
                if item.level == nextLevel then marks[#marks + 1] = "next" end
                local text = "  level " .. item.level
                if #marks > 0 then text = text .. " [" .. table.concat(marks, ", ") .. "]" end
                text = text .. ": "
                local rewardTag = self:Describe(item.rewards)
                if rewardTag then
                    text = text .. rewardTag
                else
                    local list = self:Val(item.rewards)
                    local names = {}
                    for index, r in ipairs(type(list) == "table" and list or {}) do
                        if index > (limits.rewardsPerLevel or 4) then
                            names[#names + 1] = "+" .. (#list - index + 1) .. " more"
                            break
                        end
                        -- name and toastDescription are nilable (MajorFactionsDocumentation.lua:338-340).
                        -- When name is absent, fall back to toastDescription or C_Item.GetItemNameByID.
                        local label = "<not_collected: reward name unavailable>"
                        local nameSource
                        if type(r) == "table" then
                            if type(r.name) == "string" and r.name ~= "" then
                                label = self:Clean(r.name)
                            elseif type(r.toastDescription) == "string" and r.toastDescription ~= "" then
                                label = self:Clean(r.toastDescription)
                                nameSource = "from toastDescription"
                            elseif isNumber(r.itemID) and reward.itemNames and reward.itemNames[r.itemID] then
                                local itemName = self:Val(reward.itemNames[r.itemID])
                                if type(itemName) == "string" and itemName ~= "" then
                                    label = self:Clean(itemName)
                                    nameSource = "from item name"
                                end
                            end
                            local ids = {}
                            if r.itemID then ids[#ids + 1] = "item " .. tostring(r.itemID) end
                            if r.spellID then ids[#ids + 1] = "spell " .. tostring(r.spellID) end
                            if r.mountID then ids[#ids + 1] = "mount " .. tostring(r.mountID) end
                            if r.isAccountUnlock == true then ids[#ids + 1] = "account unlock" end
                            if nameSource then ids[#ids + 1] = nameSource end
                            if #ids > 0 then label = label .. " (" .. table.concat(ids, ", ") .. ")" end
                        end
                        names[#names + 1] = label
                    end
                    text = text .. (#names > 0 and table.concat(names, "; ")
                        or "<empty: no rewards listed for this level>")
                end
                out:Add(text)
            end
        end
    end

    -- Points -------------------------------------------------------------------------------------------------
    out:Add("### Legacy points")
    if points.state then
        out:State("points", points.state)
    else
        local entry = points.entry
        out:Add("Point currency: " .. entry.traitCurrencyID
            .. (points.viaFirstEntry and " (first currency returned by the Legacy trees)" or ""))
        out:Result("Earned (reward-track level)", reward.level)
        out:Add("Available: " .. self:Fmt(entry.quantity))
        out:Add("Spent: " .. self:Fmt(entry.spent))
        local cap = entry.maxQuantity
        out:Add("Seasonal cap: " .. self:Fmt(cap)
            .. ((cap == nil or cap == 0) and " (meaning unresolved)" or ""))
        out:Result("Points bar maximum", points.maxAvailable)
        if points.stagedEntry and (points.stagedEntry.quantity ~= entry.quantity
            or points.stagedEntry.spent ~= entry.spent) then
            out:Add("staged (unapplied) view differs: available=" .. self:Fmt(points.stagedEntry.quantity) .. " spent="
                .. self:Fmt(points.stagedEntry.spent) .. " (the numbers above are committed state)")
        end
    end

    -- Trees --------------------------------------------------------------------------------------------------
    out:Add("### Legacy trees")
    local pools, poolOrder = {}, {}
    for _, tree in ipairs(section.trees) do
        local head = tree.displayName and self:Clean(tree.displayName) or tree.sourceKey
        if tree.traversal then
            out:Add(head .. ": " .. self:Describe(tree.traversal))
        else
            out:Add(head)
            if self:Val(tree.staged) ~= false then out:Result("  Staged changes", tree.staged) end
            local currencyTag = self:Describe(tree.currency)
            if currencyTag then
                out:Add("  currency: " .. currencyTag)
            else
                local entries = currencyEntries(self, tree.currency)
                if #entries == 0 then
                    out:Add("  currency: <not_collected: no usable currency entry returned>")
                end
                for _, e in ipairs(entries) do
                    if e.spentInTree ~= 0 then out:Add("  Points spent: " .. self:Fmt(e.spentInTree)) end
                    local pool = pools[e.traitCurrencyID]
                    if not pool then
                        pool = { id = e.traitCurrencyID, first = e }
                        pools[e.traitCurrencyID] = pool
                        poolOrder[#poolOrder + 1] = pool
                    elseif e.quantity ~= pool.first.quantity or e.spent ~= pool.first.spent
                        or e.maxQuantity ~= pool.first.maxQuantity then
                        pool.differs = true
                    end
                end
            end
            local nodeTag = self:Describe(tree.nodeState or tree.nodeList)
            if nodeTag then
                out:Add("  nodes: " .. nodeTag)
            else
                local unreadable, purchased = 0, {}
                for _, node in ipairs(tree.nodes) do
                    if not isNumber(node.rank) then unreadable = unreadable + 1
                    elseif node.rank > 0 then purchased[#purchased + 1] = node end
                end
                out:Add("  nodes: " .. tree.nodeTotal .. " in tree, " .. #tree.nodes .. " read"
                    .. (unreadable > 0 and (", " .. unreadable .. " unreadable") or "")
                    .. (tree.nodesTruncated and (" (cap " .. limits.nodes .. ")") or ""))
                if self:Val(tree.staged) ~= false then
                    out:Add("  Node ranks may include staged changes.")
                end
                if #purchased > 0 then
                    for _, node in ipairs(purchased) do
                        local text = "  invested node " .. node.nodeID .. " rank " .. node.rank .. "/"
                            .. tostring(node.maxRanks or "?")
                        local name = node.overrideName
                        if not name then
                            local resolved = self:Val(node.spellName)
                            if type(resolved) == "string" and resolved ~= "" then name = resolved end
                        end
                        if name then
                            text = text .. ": " .. self:Clean(name)
                        else
                            text = text .. ": " .. (self:Describe(node.definition) or self:Describe(node.entry)
                                or self:Describe(node.spellName) or "<not_collected: name unresolved>")
                        end
                        if node.spellID then text = text .. " (spellID " .. node.spellID .. ")" end
                        out:Add(text)
                    end
                elseif unreadable == 0 and #tree.nodes > 0 and not tree.nodesTruncated
                    and self:Val(tree.staged) == false then
                    out:Add("  No invested nodes")
                end
                local listed = 0
                for _, node in ipairs(tree.nodes) do
                    if not isNumber(node.rank) then
                        listed = listed + 1
                        if listed > 10 then
                            out:Add("  ... " .. (unreadable - 10) .. " more unreadable nodes")
                            break
                        end
                        out:Add("  unreadable node " .. node.nodeID .. ": " .. (self:Describe(node.info) or "<error>"))
                    end
                end
            end
        end
    end
    for _, pool in ipairs(poolOrder) do
        if pool.differs then
            out:Add("Currency " .. pool.id .. " differs between trees. See Raw Diagnostics.")
        end
    end

    formatChallenges(self, out, ch)
end)
