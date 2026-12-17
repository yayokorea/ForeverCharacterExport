local _, Addon = ...

-- Trait tree of the active spec group.
-- Evidence (references/upstream-71139/Interface/AddOns/):
--   C_SpecializationInfo.GetActiveSpecGroup / GetCombatConfigIDForSpecGroup  (Camelot ClassTalents frame :112,:120)
--   C_Traits.GetConfigInfo / GetTreeNodes / GetNodeInfo / GetEntryInfo / GetDefinitionInfo / GetTreeCurrencyInfo
--     (SharedTraitsDocumentation.lua:1093-1156 TraitNodeInfo/TraitOutEdgeInfo;
--      Blizzard_SharedTalentFrame.lua:1219,1210,1359)
--   C_Spell.GetSpellName(spellID) (SpellDocumentation.lua:518; Blizzard_SharedTalentUtil.lua:63)
-- "Points spent / available" come from the tree currency (TreeCurrencyInfo.spent / .quantity, as the UI reads them in
-- Blizzard_SharedTalentUtil.lua:148-155), never from counting nodes.


local function isNumber(v)
    return type(v) == "number"
end

-- Off-canvas outlier detection. Blizzard_SharedTalentUtil.lua:512-514 maps posX/10 and -posY/10 to UI pixels, and
-- Blizzard_SharedTalentFrame.lua:872 checks only isVisible, so Forever parks deprecated nodes far off-canvas
-- (10x normal coordinates) without flipping isVisible. Detect per-tree IQR outliers with a generous pixel floor.
local function axisBounds(values, fallbackLow, fallbackHigh)
    local n = #values
    if n < 4 then return fallbackLow, fallbackHigh end
    table.sort(values)
    local trim = math.floor(n / 4)
    local q1 = values[trim + 1]
    local q3 = values[n - trim]
    local margin = math.max((q3 - q1) * 3, 15000)
    return q1 - margin, q3 + margin
end

local function markOffCanvasNodes(nodes)
    local xs, ys = {}, {}
    for _, node in ipairs(nodes) do
        if isNumber(node.posX) then xs[#xs + 1] = node.posX end
        if isNumber(node.posY) then ys[#ys + 1] = node.posY end
    end
    if #xs == 0 and #ys == 0 then return end
    local lowX, highX = axisBounds(xs, -15000, 30000)
    local lowY, highY = axisBounds(ys, -15000, 25000)
    for _, node in ipairs(nodes) do
        if (isNumber(node.posX) and (node.posX < lowX or node.posX > highX))
            or (isNumber(node.posY) and (node.posY < lowY or node.posY > highY)) then
            node.offCanvas = true
        end
    end
end

-- Preserve the API current rank separately from the purchased/increased components.
local function nodeRank(info)
    if type(info) ~= "table" then return nil end
    local current, bought = info.currentRank, info.ranksPurchased
    if isNumber(current) then return current end
    if isNumber(bought) then return bought end
    return nil
end

-- Entry that represents the purchased state of a node: the active entry, else the first committed one.
local function pickEntryID(info)
    if type(info.activeEntry) == "table" and isNumber(info.activeEntry.entryID) then
        return info.activeEntry.entryID
    end
    local committed = info.entryIDsWithCommittedRanks
    if type(committed) == "table" and isNumber(committed[1]) then
        return committed[1]
    end
    if type(info.entryIDs) == "table" and #info.entryIDs == 1 and isNumber(info.entryIDs[1]) then
        return info.entryIDs[1]
    end
end

-- Resolves one entryID into definition -> spellID -> spell name.
local function resolveEntry(self, configID, entryID)
    local out = { entryID = entryID }
    out.entry = self:Probe("C_Traits.GetEntryInfo", configID, entryID)
    local entry = self:Val(out.entry)
    if type(entry) ~= "table" then return out end
    if isNumber(entry.subTreeID) then out.subTreeID = entry.subTreeID end
    if not isNumber(entry.definitionID) then
        if not out.subTreeID then
            out.definition = self:State("not_collected", "entry has no definitionID")
        end
        return out
    end
    out.definitionID = entry.definitionID
    out.definition = self:Probe("C_Traits.GetDefinitionInfo", entry.definitionID)
    local definition = self:Val(out.definition)
    if type(definition) ~= "table" then return out end
    out.overrideName = type(definition.overrideName) == "string" and definition.overrideName ~= ""
        and definition.overrideName or nil
    if isNumber(definition.spellID) then
        out.spellID = definition.spellID
        out.spellName = self:Probe("C_Spell.GetSpellName", definition.spellID)
    end
    return out
end

-- Resolves the talent of one purchased node: entry -> definition -> spellID -> spell name. Every step is its own
-- Probe so one failing lookup keeps the numeric IDs that were already found.
local function resolveNode(self, configID, node, info)
    local entryID = pickEntryID(info)
    if not entryID then
        node.entry = self:State("not_collected", "node has no identifiable purchased entry")
        return
    end
    local resolved = resolveEntry(self, configID, entryID)
    node.entryID = resolved.entryID
    node.entry = resolved.entry
    node.subTreeID = resolved.subTreeID
    node.definitionID = resolved.definitionID
    node.definition = resolved.definition
    node.overrideName = resolved.overrideName
    node.spellID = resolved.spellID
    node.spellName = resolved.spellName
end

-- In full preset, resolve uninvested nodes (rank == 0) using their entryIDs and visibleEdges.
local function resolveUninvestedNode(self, configID, node, info)
    if info.canPurchaseRank == true then node.canPurchaseRank = true end
    if type(info.visibleEdges) == "table" and #info.visibleEdges > 0 then
        local edges = {}
        for _, edge in ipairs(info.visibleEdges) do
            if type(edge) == "table" and isNumber(edge.targetNode) then
                edges[#edges + 1] = edge.targetNode
            end
        end
        if #edges > 0 then node.edgeTargets = edges end
    end
    local entryIDs = type(info.entryIDs) == "table" and info.entryIDs or {}
    if #entryIDs == 0 then return end
    node.entries = {}
    for _, entryID in ipairs(entryIDs) do
        if isNumber(entryID) then
            node.entries[#node.entries + 1] = resolveEntry(self, configID, entryID)
        end
    end
end

-- A partial or malformed API list cannot support a negative verdict.
local function idList(list)
    if type(list) ~= "table" then return false end
    local n, last = 0, 0
    for k, v in pairs(list) do
        if not isNumber(k) or k < 1 or k ~= math.floor(k) or not isNumber(v) then return false end
        n, last = n + 1, math.max(last, k)
    end
    return n == last
end

Addon:RegisterCollector("talents", function(self)
    local section = { includeUninvested = self:GetSectionOptions("talents").includeUninvested == true or nil }
    local group = self:Read(section, "activeGroup", "C_SpecializationInfo.GetActiveSpecGroup")
    if not isNumber(group) then
        section.traversal = self:State("not_collected", "active spec group unavailable; not evidence of zero talents")
        return section
    end
    local configID = self:Read(section, "configID", "C_SpecializationInfo.GetCombatConfigIDForSpecGroup", group)
    if not isNumber(configID) then
        section.traversal = self:State("not_collected", "no config ID for active group; not evidence of zero talents")
        return section
    end
    section.configIDValue = configID
    local config = self:Read(section, "config", "C_Traits.GetConfigInfo", configID)
    if type(config) ~= "table" or not idList(config.treeIDs) or #config.treeIDs == 0 then
        section.traversal = self:State("not_collected", "config/tree list unavailable; not evidence of zero talents")
        return section
    end
    section.staged = self:Probe("C_Traits.ConfigHasStagedChanges", configID)
    section.trees = {}
    for _, treeID in ipairs(config.treeIDs) do
        local tree = { treeID = treeID, nodes = {} }
        section.trees[#section.trees + 1] = tree
        -- excludeStagedChanges = true: committed state only.
        tree.currency = self:Probe("C_Traits.GetTreeCurrencyInfo", configID, treeID, true)
        local nodeIDs = self:Read(tree, "nodeIDs", "C_Traits.GetTreeNodes", treeID)
        if idList(nodeIDs) then
            for _, nodeID in ipairs(nodeIDs) do
                local node = { nodeID = nodeID, info = self:Probe("C_Traits.GetNodeInfo", configID, nodeID) }
                tree.nodes[#tree.nodes + 1] = node
                local info = self:Val(node.info)
                local rank = nodeRank(info)
                if rank then
                    node.rank = rank
                    node.maxRanks = isNumber(info.maxRanks) and info.maxRanks or nil
                    node.ranksIncreased = isNumber(info.ranksIncreased) and info.ranksIncreased or nil
                    node.ranksPurchased = isNumber(info.ranksPurchased) and info.ranksPurchased or nil
                    if isNumber(info.posX) then node.posX = info.posX end
                    if isNumber(info.posY) then node.posY = info.posY end
                    if info.isVisible == false then node.hidden = true end
                    if rank > 0 or (node.ranksPurchased or 0) > 0 then
                        resolveNode(self, configID, node, info)
                    elseif node.ranksPurchased == 0 and section.includeUninvested then
                        resolveUninvestedNode(self, configID, node, info)
                    end
                elseif node.info.status == "ok" then
                    node.info = self:State("error", "node info lacks numeric currentRank/ranksPurchased")
                    node.info.api = "C_Traits.GetNodeInfo"
                end
            end
            markOffCanvasNodes(tree.nodes)
        else
            tree.nodeListIncomplete = true
        end
    end
    return section
end, function(self, section, out)
    if section.traversal then
        out:Result("active spec group", section.activeGroup)
        out:Result("config ID", section.configID)
        if section.config then out:Result("config", section.config) end
        out:State("talents", section.traversal)
        return
    end
    out:Result("active spec group", section.activeGroup)
    out:Result("config", section.config, function(config)
        if type(config) ~= "table" then return self:Fmt(config) end
        return self:Fmt(config.name) .. " (config ID " .. self:Fmt(config.ID or section.configIDValue) .. ", type "
            .. self:Fmt(config.type) .. ", trees " .. self:Fmt(config.treeIDs) .. ")"
    end)
    out:Result("uncommitted staged changes", section.staged)

    -- Pass 1: node/currency totals.
    local spent, available, currencyOk = 0, 0, true
    local currencyProblem, listIncomplete, unknownPurchased
    local ranked, purchasedCount, currencyRows = {}, 0, 0
    local uninvested, unreadable, totalNodes, totalRead = {}, {}, 0, 0
    for _, tree in ipairs(section.trees or {}) do
        local currencies = self:Val(tree.currency)
        local counted = 0
        if type(currencies) == "table" then
            for _, currency in ipairs(currencies) do
                if type(currency) == "table" and isNumber(currency.spent) and isNumber(currency.quantity) then
                    spent = spent + currency.spent
                    available = available + currency.quantity
                    counted = counted + 1
                    currencyRows = currencyRows + 1
                else
                    currencyOk = false
                    currencyProblem = "<not_collected: incomplete tree currency entry>"
                end
            end
        end
        if counted == 0 then
            currencyOk = false
            currencyProblem = currencyProblem or (self:Describe(tree.currency)
                or "<not_collected: no usable currency entry returned for tree " .. tostring(tree.treeID) .. ">")
        end
        if tree.nodeListIncomplete then listIncomplete = true end
        for _, node in ipairs(tree.nodes) do
            totalNodes = totalNodes + 1
            if isNumber(node.rank) then
                totalRead = totalRead + 1
                if node.ranksPurchased == nil then unknownPurchased = true end
                if (node.ranksPurchased or 0) > 0 then purchasedCount = purchasedCount + 1 end
                if node.rank > 0 or (node.ranksPurchased or 0) > 0 then
                    ranked[#ranked + 1] = node
                elseif node.ranksPurchased == 0 then
                    uninvested[#uninvested + 1] = { tree = tree, node = node }
                end
            else
                unreadable[#unreadable + 1] = { tree = tree, node = node }
            end
        end
    end

    local simple = currencyOk and currencyRows == 1 and #section.trees == 1
    if simple then
        out:Add("points: " .. spent .. " spent / " .. available .. " available")
    elseif currencyOk then
        out:Add("points: see separate tree currencies below (not added together)")
    else
        out:Add("points: " .. (currencyProblem or "<not_collected: no tree read>"))
    end
    for _, tree in ipairs(section.trees or {}) do
        local currencies = self:Val(tree.currency)
        if simple and not section.includeUninvested then break end -- avoid repeating the single balance
        if type(currencies) == "table" then
            for _, currency in ipairs(currencies) do
                if type(currency) == "table" and isNumber(currency.spent) and isNumber(currency.quantity) then
                    out:Add("  tree " .. tostring(tree.treeID) .. ": " .. currency.spent .. " spent / "
                        .. currency.quantity .. " available (currency " .. self:Fmt(currency.traitCurrencyID) .. ")")
                else
                    out:Add("  tree " .. tostring(tree.treeID) .. ": <not_collected: incomplete currency entry>")
                end
            end
        else
            out:Add("  tree " .. tostring(tree.treeID) .. " currency: " .. (self:Describe(tree.currency) or "<error>"))
        end
    end

    for _, tree in ipairs(section.trees or {}) do
        local nodeTag = self:Describe(tree.nodeIDs)
        if nodeTag or tree.nodeListIncomplete then
            out:Add("tree " .. tostring(tree.treeID) .. ": node list "
                .. (nodeTag or "<error: malformed tree node list>"))
        else
            local failed = 0
            for _, node in ipairs(tree.nodes) do
                if not isNumber(node.rank) then failed = failed + 1 end
            end
            out:Add("tree " .. tostring(tree.treeID) .. ": " .. #tree.nodes .. " nodes read ("
                .. (#tree.nodes - failed) .. " ok, " .. failed .. " unreadable)")
        end
    end

    if #ranked > 0 then
        if #ranked == purchasedCount then
            out:Add("purchased talents: " .. purchasedCount .. " nodes")
        else
            out:Add("ranked talents: " .. #ranked .. " nodes (" .. purchasedCount .. " with verified purchases)")
        end
        for _, node in ipairs(ranked) do
            local text = "  node " .. tostring(node.nodeID) .. " rank " .. tostring(node.rank) .. "/"
                .. tostring(node.maxRanks or "?")
            if node.ranksPurchased == nil then
                text = text .. " (purchased ranks unknown)"
            elseif node.ranksPurchased ~= node.rank then
                text = text .. " (purchased " .. node.ranksPurchased .. ")"
            end
            if node.ranksIncreased and node.ranksIncreased > 0 then
                text = text .. " (increased " .. node.ranksIncreased .. ")"
            end
            local name = node.overrideName
            if not name then
                local resolved = self:Val(node.spellName)
                if type(resolved) == "string" and resolved ~= "" then name = resolved end
            end
            if name then
                text = text .. ": " .. self:Clean(name)
            elseif node.spellID then
                local resolvedTag = node.spellName and node.spellName.status ~= "not_collected"
                local tag = resolvedTag and self:Describe(node.spellName)
                text = text .. ": " .. (tag or "<not_collected: spell name not cached>")
            elseif node.subTreeID then
                text = text .. ": sub tree selection"
            else
                text = text .. ": " .. (self:Describe(node.definition) or self:Describe(node.entry)
                    or "<not_collected: name unresolved>")
            end
            if node.spellID then text = text .. " (spellID " .. node.spellID .. ")" end
            if node.subTreeID then text = text .. " (subTreeID " .. node.subTreeID .. ")" end
            if node.entryID then text = text .. " [entry " .. node.entryID .. "]" end
            if node.hidden then text = text .. " [hidden]" end
            if node.offCanvas then
                text = text .. " [off-canvas posX=" .. tostring(node.posX) .. " posY=" .. tostring(node.posY)
                    .. "; likely hidden/deprecated in UI]"
            end
            out:Add(text)
        end
    end
    if section.includeUninvested and #uninvested > 0 then
        local function formatEntryLabel(entry)
            local name = entry.overrideName
            if not name then
                local resolved = self:Val(entry.spellName)
                if type(resolved) == "string" and resolved ~= "" then name = resolved end
            end
            local label
            if name then
                label = self:Clean(name)
            elseif entry.spellID then
                local resolvedTag = entry.spellName and entry.spellName.status ~= "not_collected"
                local tag = resolvedTag and self:Describe(entry.spellName)
                label = tag or "<not_collected: spell name not cached>"
            elseif entry.subTreeID then
                label = "sub tree selection"
            else
                label = self:Describe(entry.definition) or self:Describe(entry.entry)
                    or "<not_collected: name unresolved>"
            end
            if entry.spellID then label = label .. " (spellID " .. entry.spellID .. ")" end
            return label
        end
        out:Add("uninvested talents: " .. #uninvested .. " nodes")
        for _, item in ipairs(uninvested) do
            local node = item.node
            local labels = {}
            for _, entry in ipairs(node.entries or {}) do
                labels[#labels + 1] = formatEntryLabel(entry)
            end
            local text = "  uninvested node " .. tostring(node.nodeID) .. " (0/"
                .. tostring(node.maxRanks or "?") .. ")"
            if #labels > 0 then text = text .. ": " .. table.concat(labels, " / ") end
            if node.canPurchaseRank then
                -- Blizzard_TalentButtonSpend.lua:36 checks nodeInfo.canPurchaseRank and CanAfford().
                text = text .. " [canPurchaseRank=true; affordability not checked]"
            end
            if type(node.edgeTargets) == "table" and #node.edgeTargets > 0 then
                local targets = {}
                for _, target in ipairs(node.edgeTargets) do targets[#targets + 1] = tostring(target) end
                text = text .. " [edges -> " .. table.concat(targets, ",") .. "]"
            end
            if node.hidden then text = text .. " [hidden]" end
            if node.offCanvas then
                text = text .. " [off-canvas posX=" .. tostring(node.posX) .. " posY=" .. tostring(node.posY)
                    .. "; likely hidden/deprecated in UI]"
            end
            out:Add(text)
        end
    end
    for index, item in ipairs(unreadable) do
        if index > 10 then
            out:Add("  ... " .. (#unreadable - 10) .. " more unreadable nodes")
            break
        end
        out:Add("unreadable node " .. tostring(item.node.nodeID) .. ": "
            .. (self:Describe(item.node.info) or "<error: no rank fields>"))
    end

    -- Verdict. "none purchased" requires every node read AND a successful currency lookup.
    if purchasedCount == 0 then
        if listIncomplete then
            out:Add("talent verdict: <not_collected: a tree node list was incomplete; purchases unknown>")
        elseif unknownPurchased then
            out:Add("talent verdict: <not_collected: purchased ranks unavailable for one or more nodes>")
        elseif totalNodes == 0 then
            out:Add("talent verdict: <not_collected: no nodes were read; cannot tell whether talents are purchased>")
        elseif #unreadable > 0 then
            out:Add("talent verdict: <not_collected: " .. #unreadable .. " of " .. totalNodes
                .. " nodes unreadable; cannot confirm that none are purchased>")
        elseif not currencyOk then
            out:Add("talent verdict: <not_collected: all " .. totalRead
                .. " nodes show 0 purchased ranks but the point currency was not read; cannot confirm>")
        else
            if spent == 0 then
                out:Add("no talents purchased")
            else
                out:Add("note: currency reports spending but no node shows purchased ranks (inconsistent)")
            end
        end
    elseif currencyOk and spent == 0 then
        out:Add("note: nodes show purchased ranks but the currency reports 0 spent (inconsistent)")
    end
end)
