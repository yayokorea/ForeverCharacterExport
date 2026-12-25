local _, Addon = ...

-- Professions collector: live crafting detail and persisted observations of learned recipes. Both use the
-- crafting window's read-only APIs. The existing `skills` section owns skill levels.
--
-- Build 71139 evidence.
-- Paths below are relative to references/upstream-71139/Interface/AddOns/.
--   Doc = Blizzard_APIDocumentationGenerated/TradeSkillUIDocumentation.lua   (retail superset: not proof of Forever)
--   Types = Blizzard_APIDocumentationGenerated/TradeSkillUITypesDocumentation.lua
--   PRO = Blizzard_ProfessionsTemplates/Blizzard_Professions.lua
--   FORM = Blizzard_ProfessionsTemplates/Blizzard_ProfessionsRecipeSchematicForm.lua
--   FRAME = Blizzard_Professions/Blizzard_ProfessionsFrame.lua
--   CRAFT = Blizzard_Professions/Blizzard_ProfessionsCrafting.lua
--   CAM = Blizzard_ProfessionsTemplates/Camelot/Blizzard_Professions.lua
--   CAMFRAME = Blizzard_Professions/Camelot/Blizzard_ProfessionsFrame.lua
--
-- DECLARED (Doc has the function; shape from Doc/Types):
--   C_TradeSkillUI.GetRecipeInfo(recipeID) -> TradeSkillRecipeInfo|nil   Doc:639; Types:388-436 (learned, canSkillUp,
--     relativeDifficulty, craftable, disabled, disabledReason, previousRecipeID, nextRecipeID, name, recipeID)
--   C_TradeSkillUI.GetRecipeSchematic(recipeID, isRecraft:bool non-nilable) -> CraftingRecipeSchematic   Doc:753;
--     Types:281-296 (outputItemID, quantityMin/Max, reagentSlotSchematics); slot Types:243-259 (reagents[],
--     reagentType, quantityRequired, required, slotIndex); CraftingReagent Types:214-221 (itemID|currencyID,
--     both Nilable)
--   C_TradeSkillUI.GetRecipeRequirements(recipeID) -> CraftingRecipeRequirement[]   Doc:738; Types:271-278 (name, met,
--     type); RecipeRequirementType Types:17-28 (SpellFocus 0, Totem 1, Area 2) - the raw type is printed, not mapped
--   C_TradeSkillUI.GetCraftableCount(recipeID) -> number   Doc:172; UI call RecipeList.lua:337
--   C_TradeSkillUI.GetChildProfessionInfo() / GetBaseProfessionInfo() -> ProfessionInfo   Doc:130-145; Types:361-376
--     (professionID, professionName, parentProfessionID, parentProfessionName)
--   C_TradeSkillUI.IsNPCCrafting() -> bool   Doc:932
--   C_TradeSkillUI.GetShowLearned() / GetShowUnlearned() -> bool   Doc:840/849
--   C_TradeSkillUI.IsRecipeInSkillLine(recipeID, skillLineID) -> bool   Doc:1001
--   C_Item.GetItemCount(itemInfo, includeBank, includeUses, includeReagentBank, includeAccountBank) -> number
--     references/upstream/.../ItemDocumentation.lua:451-468 (all four flags default false)
--   C_Item.GetItemNameByID(itemInfo) -> string|nil   references/upstream/.../ItemDocumentation.lua:846 (nil = not read)
-- UI-CALL-ONLY (no declaration in Doc; return shape inferred from the call site, so treat as UNVERIFIED shape):
--   C_TradeSkillUI.GetFilteredRecipeIDs() -> array of recipeID, iterated with ipairs: PRO:847. It is the FILTERED
--     list the window builds from, never a full recipe list. No GetAllRecipeIDs is used or assumed.
--   C_TradeSkillUI.GetRecipeCooldown(recipeID) -> cooldown, isDayCooldown, charges, maxCharges: PRO:1571-1580
--     (nil cooldown = no cooldown there), FORM:563-585 (charges/maxCharges, isDayCooldown, cooldown in seconds)
--   C_TradeSkillUI.IsTradeSkillGuild() / IsTradeSkillGuildMember() / IsTradeSkillLinked() -> linked, linkedName:
--     PRO:377-379 (IsViewingExternalCraftingList), FRAME:264-267
--   C_TradeSkillUI.IsTradeSkillReady(): PRO:285.   C_TradeSkillUI.IsDataSourceChanging(): FRAME:152,180
--   Filter getters (read only): GetRecipeItemNameFilter, GetOnlyShowMakeableRecipes, GetOnlyShowSkillUpRecipes,
--     GetOnlyShowFirstCraftRecipes: PRO:1174-1177; AnyRecipeCategoriesFiltered, AreAnyInventorySlotsFiltered: PRO:1098
-- UI SEMANTICS used:
--   * Which profession is selected: GetChildProfessionInfo(), falling back to GetBaseProfessionInfo() when the child
--     professionID is 0 (PRO:1665-1675); effective skill line = parentProfessionID or professionID (PRO:1678-1681);
--     CAMFRAME:28,93,97 treats an effective skill line of 0 as "no trade skill open".
--   * Window events: TRADE_SKILL_SHOW / TRADE_SKILL_CLOSE / TRADE_SKILL_LIST_UPDATE (FRAME:3-11,148-172,210).
--     SHOW can precede readiness. LIST_UPDATE also fires for filters and can occur during a source change.
--   * Data source: external list = guild or guild member or linked (PRO:377-379); local = not NPC and not external
--     (PRO:381-383). The list is rebuilt per data source (CRAFT:304-306).
--   * The window list: GetFilteredRecipeIDs, kept only if searching, NPC crafting, or
--     IsRecipeInSkillLine(recipeID, professionInfo.professionID) (PRO:845-849; CRAFT:915). Forever additionally forces
--     SetShowUnlearned(false) whenever it rebuilds the list (CAM:15-21), so the default list is learned-only.
--   * Reagents: the UI sums owned counts over every reagent of a slot against quantityRequired (PRO:648-662) and its
--     own craft count is floor(owned / required) minimised over slots (CRAFT:507).
--   * Snapshot filters: PRO:1135-1143 checks recipe-source filters using C_PetJournal.GetNumPetSources,
--     IsAnyRecipeFromSource and IsRecipeSourceTypeFiltered. PRO:1360-1390 also supports item-level searches
--     that clear the API name filter. The window reads SearchBox:HasText() (CRAFT:914), checked here as well.
--   * Expected craft windows: CAMFRAME:3-22,42-62 uses GetProfessions(), GetProfessionInfo(index), and
--     CanTradeSkillShowCraftingUI on the player's first spell at spellOffset + 1. The Camelot professions
--     book (Blizzard_ProfessionsBook/Camelot/Blizzard_ProfessionsBook.lua:21-26) includes First Aid and Cooking.

local TS = "C_TradeSkillUI."
local HARD_MAX_RECIPES = 200
local MAX_SLOTS = 12 -- reagent slots read per recipe
local MAX_SLOT_REAGENTS = 8 -- alternative reagents read per slot
local MAX_REQUIREMENTS = 8
local DETAIL_REAGENTS = "reagents"

local function isCount(value)
    return type(value) == "number" and value >= 0 and value % 1 == 0
end

local function tableOf(self, result)
    local value = self:Val(result, 1)
    if type(value) == "table" then return value end
end

local function readLimits(self)
    local maxRecipes, detail = self:ProfessionSettings()
    return { maxRecipes = maxRecipes, hardMax = HARD_MAX_RECIPES, detail = detail, source = "collection settings" }
end

-- ---------------------------------------------------------------------------------------------------------------
-- Live window signals. A window that was open before the addon saw SHOW has no event signal.

local function eventSignal(self)
    local seen = self.tradeSkillWindow
    if type(seen) ~= "table" then return "unseen" end
    return seen.open == true and "open" or "closed"
end

-- ---------------------------------------------------------------------------------------------------------------
-- Which profession is selected (PRO:1665-1681)

local function infoTable(self, result)
    local info = tableOf(self, result)
    if info and type(info.professionID) == "number" then return info end
end

local function readProfession(self)
    local prof = {
        child = self:Probe(TS .. "GetChildProfessionInfo"),
        base = self:Probe(TS .. "GetBaseProfessionInfo"),
    }
    local child, base = infoTable(self, prof.child), infoTable(self, prof.base)
    local chosen
    if child and child.professionID ~= 0 then
        chosen, prof.source = child, "child"
    elseif base then
        -- The UI falls back to the base info when the child id is 0 (or the child info is not available).
        chosen, prof.source = base, "base"
    end
    if chosen then
        local parent = chosen.parentProfessionID
        prof.effectiveId = type(parent) == "number" and parent or chosen.professionID
        prof.skillLineId = chosen.professionID
        if type(chosen.professionName) == "string" then prof.name = chosen.professionName end
        if type(parent) == "number" then prof.parentId = parent end
        if type(chosen.parentProfessionName) == "string" then prof.parentName = chosen.parentProfessionName end
        prof.api = prof.effectiveId == 0 and "closed" or "open"
    else
        prof.api = "unknown"
    end
    return prof
end

-- "open" / "closed" / "conflict" / "unknown" from the two independent signals.
local function windowVerdict(apiSignal, events)
    if apiSignal == "unknown" then return "unknown" end
    if apiSignal == "open" then
        return events == "closed" and "conflict" or "open"
    end
    return events == "open" and "conflict" or "closed"
end

-- ---------------------------------------------------------------------------------------------------------------
-- Data source and filters

-- guild/guildMember/linked => external list; npc => NPC list; own only when every signal is a readable false.
local function readSource(self)
    local source = {
        guild = self:Probe(TS .. "IsTradeSkillGuild"),
        guildMember = self:Probe(TS .. "IsTradeSkillGuildMember"),
        linked = self:Probe(TS .. "IsTradeSkillLinked"),
        npc = self:Probe(TS .. "IsNPCCrafting"),
        ready = self:Probe(TS .. "IsTradeSkillReady"),
        changing = self:Probe(TS .. "IsDataSourceChanging"),
    }
    local active, allFalse = {}, true
    for _, key in ipairs({ "guild", "guildMember", "linked", "npc" }) do
        local value = self:Val(source[key], 1)
        if value == true then
            active[#active + 1] = key
        elseif value ~= false then
            allFalse = false
        end
    end
    source.active = active
    -- linkedName (second return, FRAME:267) is another player's name: only its presence is recorded.
    local linkedName = self:Val(source.linked, 2)
    source.linkedNamePresent = type(linkedName) == "string" and linkedName ~= ""
    if type(source.linked.values) == "table" then source.linked.values[2] = nil end
    if #active > 1 then
        source.kind = "mixed"
    elseif #active == 1 then
        source.kind = active[1] == "npc" and "npc" or (active[1] == "linked" and "linked" or "guild")
    elseif allFalse then
        source.kind = "own"
    else
        source.kind = "unknown"
    end
    return source
end

local FILTER_APIS = {
    { "textFilter", "GetRecipeItemNameFilter" },
    { "onlyMakeable", "GetOnlyShowMakeableRecipes" },
    { "onlySkillUps", "GetOnlyShowSkillUpRecipes" },
    { "onlyFirstCraft", "GetOnlyShowFirstCraftRecipes" },
    { "showUnlearned", "GetShowUnlearned" },
    { "showLearned", "GetShowLearned" },
    { "categoriesFiltered", "AnyRecipeCategoriesFiltered" },
    { "slotsFiltered", "AreAnyInventorySlotsFiltered" },
}

local function readFilters(self)
    local filters = {}
    local active, unreadable = {}, 0
    for _, spec in ipairs(FILTER_APIS) do
        local key = spec[1]
        local result = self:Probe(TS .. spec[2])
        filters[key] = result
        local value = self:Val(result, 1)
        if result.status ~= "ok" then
            unreadable = unreadable + 1
        elseif key == "textFilter" then
            if type(value) == "string" and value ~= "" then active[#active + 1] = key end
        elseif key == "showUnlearned" or key == "showLearned" then
            if value == false then active[#active + 1] = key .. "=false" end
        elseif value == true then
            active[#active + 1] = key
        end
    end
    filters.summary = { active = active, unreadable = unreadable }
    return filters
end

-- ---------------------------------------------------------------------------------------------------------------
-- Learned recipe snapshots. One entry per effective profession, with the latest selected line recorded separately.
-- The filtered API cannot prove absence. A successful scan refreshes observed IDs and carries forward IDs the
-- list stopped returning, including those from another child line. Explicitly unlearned rows can remove an ID.

local SNAPSHOT_KEY = "learnedRecipes"
local RECIPE_FIELDS = { "recipeID", "name", "learned" }
local SNAPSHOT_FILTER_DEFAULTS = {
    textFilter = "", onlyMakeable = false, onlySkillUps = false, onlyFirstCraft = false,
    showLearned = true, categoriesFiltered = false, slotsFiltered = false,
}

local function isID(value)
    return isCount(value) and value > 0
end

local function hasName(value)
    return type(value) == "string" and value ~= ""
end

-- luacheck: read globals ProfessionsFrame
local function recipeSearchActive()
    return ProfessionsFrame.CraftingPage.RecipeList.SearchBox:HasText()
end

local function searchBoxState(self)
    local ok, value = pcall(recipeSearchActive)
    if ok then ok, value = self:Sanitize(value) end
    if ok and type(value) == "boolean" then return value end
end

local function snapshotFilterBlock(self)
    local filters = readFilters(self)
    for _, spec in ipairs(FILTER_APIS) do
        local key = spec[1]
        local expected = SNAPSHOT_FILTER_DEFAULTS[key]
        if expected ~= nil then
            local value = self:Val(filters[key])
            if type(value) ~= type(expected) then return "unreadable_filter", key end
            if value ~= expected then return "active_filter", key end
        end
    end
    local active = searchBoxState(self)
    if active == nil then return "unreadable_filter", "searchBox" end
    if active then return "active_filter", "searchBox" end

    local count = self:Val(self:Probe("C_PetJournal.GetNumPetSources"))
    if not isCount(count) then return "unreadable_filter", "recipeSource" end
    for index = 1, count do
        local relevant = self:Val(self:Probe(TS .. "IsAnyRecipeFromSource", index))
        if relevant == true then
            local filtered = self:Val(self:Probe(TS .. "IsRecipeSourceTypeFiltered", index))
            if filtered == true then return "active_filter", "recipeSource" end
            if filtered ~= false then return "unreadable_filter", "recipeSource" end
        elseif relevant ~= false then
            return "unreadable_filter", "recipeSource"
        end
    end
end

local function scanLearnedRecipes(self, skillLineID)
    local ids = tableOf(self, self:Probe(TS .. "GetFilteredRecipeIDs"))
    if not ids then return nil, "unreadable_list" end
    local count = 0
    for index, id in pairs(ids) do
        if not isID(index) or not isID(id) then return nil, "unreadable_list" end
        count = count + 1
    end
    if count == 0 then return nil, "empty_list" end

    local seen, observations, learned = {}, {}, 0
    for index = 1, count do
        local id = ids[index]
        if not id then return nil, "unreadable_list" end -- sparse array
        if not seen[id] then
            seen[id] = true
            local inLine = self:Val(self:Probe(TS .. "IsRecipeInSkillLine", id, skillLineID))
            if inLine == true then
                local info = tableOf(self, self:ProbeFields(TS .. "GetRecipeInfo", RECIPE_FIELDS, id))
                if not info or info.recipeID ~= id or type(info.learned) ~= "boolean"
                    or (info.learned and not hasName(info.name)) then
                    return nil, "unreadable_recipe"
                end
                observations[id] = info.learned and { id = id, name = info.name } or false
                if info.learned then learned = learned + 1 end
            elseif inLine ~= false then
                return nil, "unreadable_skill_line"
            end
        end
    end
    if not next(observations) then return nil, "no_matching_recipes" end
    return observations, learned
end

local function byProfessionID(a, b)
    return a.professionID < b.professionID
end

local function saveLearnedRecipes(self, prof, name, observations, observedCount)
    local capturedAt = self:Now()
    if not isID(capturedAt) then return "unreadable_time" end

    local saved = self:Persisted(SNAPSHOT_KEY)
    local entries = {}
    for id, entry in pairs(saved and saved.data or {}) do entries[id] = entry end
    local previous = entries[prof.effectiveId]
    local recipes, retainedCount, removed = {}, 0, false
    local changed = not previous or previous.name ~= name or previous.skillLineID ~= prof.skillLineId
        or previous.observedCount ~= observedCount
    local prior = {}
    for _, recipe in ipairs(previous and previous.recipes or {}) do
        prior[recipe.id] = recipe
        if observations[recipe.id] == nil then
            -- Legacy entries with mixed retained/current rows have no reliable per-row date.
            recipes[#recipes + 1] = { id = recipe.id, name = recipe.name, retained = true,
                observedAt = recipe.observedAt or (previous.retainedCount == 0 and previous.capturedAt or nil) }
            retainedCount = retainedCount + 1
            if not recipe.retained then changed = true end
        elseif observations[recipe.id] == false then
            removed = true
        end
    end
    if observedCount == 0 and not removed then return "no_learned_observed" end
    for id, recipe in pairs(observations) do
        if recipe then
            local old = prior[id]
            if not old or old.name ~= recipe.name or old.retained or not old.observedAt then changed = true end
            recipe.observedAt = capturedAt
            recipes[#recipes + 1] = recipe
        end
    end
    -- A repeated notification in the same open window isn't a new observation worth saving.
    if not changed and not removed and self.tradeSkillWindow.savedProfession == prof.effectiveId then
        return "saved"
    end
    table.sort(recipes, function(a, b) return a.id < b.id end)
    entries[prof.effectiveId] = {
        professionID = prof.effectiveId, name = name, capturedAt = capturedAt, recipes = recipes,
        skillLineID = prof.skillLineId, observedCount = observedCount, retainedCount = retainedCount,
    }
    if not self:Persist(SNAPSHOT_KEY, entries) then return "save_failed" end
    self.tradeSkillWindow.savedProfession = prof.effectiveId
    return "saved"
end

local function captureLearnedRecipes(self, event)
    local window = self.tradeSkillWindow
    if not window or not window.open
        or type(self.db) ~= "table" or type(self.db.snapshots) ~= "table" then return end

    local prof = readProfession(self)
    local scan = { event = event, professionID = prof.effectiveId, skillLineID = prof.skillLineId }
    window.lastScan = scan
    local base = infoTable(self, prof.base)
    local child = infoTable(self, prof.child)
    local name = base and base.professionName
    if not child or not base or not isID(prof.effectiveId) or not isID(prof.skillLineId)
        or base.professionID ~= prof.effectiveId or not hasName(name) then
        scan.result = "unresolved_profession"
        return
    end
    local source = readSource(self)
    if source.kind ~= "own" then
        scan.result = source.kind == "unknown" and "unreadable_source" or "external_source"
        return
    end
    if self:Val(source.ready) ~= true or self:Val(source.changing) ~= false then
        scan.result = "source_not_ready"
        return
    end
    scan.result, scan.filter = snapshotFilterBlock(self)
    if scan.result then return end

    local observations, countOrReason = scanLearnedRecipes(self, prof.skillLineId)
    if observations then
        scan.result = saveLearnedRecipes(self, prof, name, observations, countOrReason)
        if countOrReason == 0 then scan.observedCount = 0 end
        if scan.result == "saved" then
            self.sessionProfessionsCaptured = self.sessionProfessionsCaptured or {}
            self.sessionProfessionsCaptured[prof.effectiveId] = self:Now() or true
        end
    else
        scan.result = countOrReason
        if scan.result == "no_learned_observed" then scan.observedCount = 0 end
    end
end

-- Capture the leading event immediately (even if the player closes right away), then collapse a
-- same-frame burst into one trailing read of the latest state. Never run a callback after close/reopen.
-- luacheck: read globals C_Timer
local function recipeUpdate(self, event)
    local window = self.tradeSkillWindow
    if not window or not window.open then return end
    if window.reading then return end
    if window.queued then window.trailing = event; return end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        window.queued = true
        C_Timer.After(0, function()
            if self.tradeSkillWindow ~= window or not window.open then return end
            local trailing = window.trailing
            window.queued, window.trailing = nil, nil
            if trailing then recipeUpdate(self, trailing) end
        end)
    end
    window.reading = true
    local ok, err = pcall(captureLearnedRecipes, self, event)
    window.reading = nil
    if not ok then window.lastScan = { event = event, result = "capture_failed", failure = self:Failure(err) } end
end

Addon:On("TRADE_SKILL_SHOW", function(self, event)
    local window = self.tradeSkillWindow
    if window and window.reading then return end
    local replace = not window or not window.open
    if not replace and window.queued and window.lastScan then
        -- SHOW also occurs when switching directly between professions. Don't postpone the new
        -- profession's first observation until a timer that could run after CLOSE.
        local prof = readProfession(self)
        replace = prof.effectiveId ~= window.lastScan.professionID or prof.skillLineId ~= window.lastScan.skillLineID
    end
    if replace then self.tradeSkillWindow = { open = true, event = event, at = self:Now() } end
    recipeUpdate(self, event)
end)
Addon:On("TRADE_SKILL_LIST_UPDATE", recipeUpdate)
Addon:On("NEW_RECIPE_LEARNED", recipeUpdate) -- also observed by the schematic form (FORM:81,216)
Addon:On("TRADE_SKILL_CLOSE", function(self, event)
    local prior = self.tradeSkillWindow
    self.tradeSkillWindow = { open = false, event = event, at = self:Now(), lastScan = prior and prior.lastScan,
        finalUpdate = prior and prior.trailing }
end)

-- Use the same spellbook test as Camelot's craft tabs. GetProfessions return slots can have nil gaps.
-- The third result holds every current profession ID, craftable or not; nil when any of them could not be read.
local function expectedCraftLines(self, cleared)
    if cleared then return {}, "unavailable" end -- no profession slots left is not the same as no professions
    local professions = self:Probe("GetProfessions")
    if professions.status ~= "ok" then return {}, "unavailable" end
    local bank = type(Enum) == "table" and Enum.SpellBookSpellBank
    bank = type(bank) == "table" and bank.Player
    -- "confirmed" refers to checking the client tab slots and their craftability, never to recipe completeness.
    local expected, seen, coverage, held = {}, {}, "confirmed", {}
    for index = 1, 7 do
        local skillIndex = self:Val(professions, index)
        if skillIndex ~= nil then
            local info = isID(skillIndex) and self:Probe("GetProfessionInfo", skillIndex)
            local name, offset, id = self:Val(info, 1), self:Val(info, 6), self:Val(info, 7)
            if not isID(id) then held = nil elseif held then held[id] = true end
            local canCraft
            if isID(id) and hasName(name) and isCount(offset) and type(bank) == "number" then
                local spell = tableOf(self,
                    self:ProbeFields("C_SpellBook.GetSpellBookItemInfo", { "spellID" }, offset + 1, bank))
                if spell and isID(spell.spellID) then
                    canCraft = self:Val(self:Probe(TS .. "CanTradeSkillShowCraftingUI", spell.spellID))
                end
            end
            if canCraft == true and not seen[id] then
                expected[#expected + 1] = { professionID = id, name = name }
                seen[id] = true
            elseif type(canCraft) ~= "boolean" then
                coverage = "partial"
            end
        end
    end
    table.sort(expected, byProfessionID)
    return expected, coverage, held
end

local function learnedRecipesSection(self, cleared)
    local entries = {}
    local saved = self:Persisted(SNAPSHOT_KEY)
    for _, entry in pairs(saved and saved.data or {}) do entries[#entries + 1] = entry end
    table.sort(entries, byProfessionID)

    local expected, expectedCoverage, held = expectedCraftLines(self, cleared)
    for _, line in ipairs(expected) do
        line.capture = saved and saved.data[line.professionID] and "captured" or "missing"
    end
    return {
        entries = entries, expected = expected, expectedCoverage = expectedCoverage, held = held,
        coverage = "observational", confirmation = "client_learned",
        lastScan = self.tradeSkillWindow and self.tradeSkillWindow.lastScan,
        finalUpdate = self.tradeSkillWindow and self.tradeSkillWindow.finalUpdate,
    }
end

function Addon:GetCraftableProfessions()
    local expected, coverage = expectedCraftLines(self)
    local saved = self:Persisted(SNAPSHOT_KEY)
    local savedData = saved and saved.data or {}
    local session = self.sessionProfessionsCaptured or {}
    local scan = self.tradeSkillWindow and self.tradeSkillWindow.lastScan
    local list = {}
    for _, line in ipairs(expected) do
        local entry = savedData[line.professionID]
        local scanResult = scan and scan.professionID == line.professionID and scan.result or nil
        list[#list + 1] = {
            professionID = line.professionID,
            name = self:Clean(line.name),
            captured = entry ~= nil,
            capturedAt = entry and entry.capturedAt or nil,
            sessionCaptured = session[line.professionID] ~= nil,
            scanResult = scanResult,
        }
    end
    return list, coverage
end

local function writeLearnedRecipes(self, learned, out)
    out:Add("### Learned recipes (saved for this character)")
    out:Add("Only recipes observed as learned are saved. The full recipe count is unknown.")
    if #learned.entries == 0 then out:Add("<not_collected: no saved recipe list>") end
    for _, entry in ipairs(learned.entries) do
        out:Add(self:Fmt(entry.name) .. " (professionID " .. entry.professionID .. ")"
            .. " [stale snapshot captured " .. self:Date(entry.capturedAt) .. ", " .. self:Age(entry.capturedAt) .. "]"
            .. " | skill line " .. entry.skillLineID .. " | observed this scan: " .. entry.observedCount
            .. " | retained from earlier scans: " .. entry.retainedCount
            .. (learned.held and not learned.held[entry.professionID]
                and " | NOT a current profession of this character (unlearned since the scan?)" or ""))
        for _, recipe in ipairs(entry.recipes) do
            local history = ""
            if recipe.retained then
                history = " | earlier observation | last observed: "
                    .. (recipe.observedAt and self:Date(recipe.observedAt) or "unknown (legacy snapshot)")
            elseif not recipe.observedAt and (entry.retainedCount or 0) > 0 then
                history = " | last observed: unknown (legacy snapshot)"
            end
            out:Add("- [recipeID " .. recipe.id .. "] " .. self:Fmt(recipe.name) .. history)
        end
    end
    out:Add("Craftable profession slot check: " .. learned.expectedCoverage
        .. " (checks which professions have crafting windows, not recipe completeness)")
    for _, line in ipairs(learned.expected) do
        if line.capture == "missing" then
            out:Add("- " .. self:Fmt(line.name) .. " (professionID " .. line.professionID
                .. "): <not_collected: no snapshot saved. Open the crafting window>")
        end
    end
    if learned.finalUpdate then
        out:Add("The crafting window closed before the final " .. learned.finalUpdate
            .. " could be verified. Earlier observations are not refreshed.")
    end
    if learned.lastScan then
        local scan = learned.lastScan
        out:Add("Last save attempt (" .. scan.event .. ", professionID " .. self:Fmt(scan.professionID) .. "): "
            .. scan.result .. (scan.filter and (" (" .. scan.filter .. ")") or "")
            .. (scan.observedCount and (" | observed this scan: " .. scan.observedCount) or ""))
    end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Recipe list

-- Whether the window would drop recipes outside the selected skill line (PRO:845-849).
local function skillLineMode(self, filters, source)
    local text = self:Val(filters.textFilter, 1)
    local npc = self:Val(source.npc, 1)
    local search = searchBoxState(self)
    if search == true or (type(text) == "string" and text ~= "") or npc == true then return "not_applied" end
    if search == false and npc == false and type(text) == "string" then return "applied" end
    return "unknown"
end

local function readList(self, prof, filters, source, limits)
    local list = { api = self:Probe(TS .. "GetFilteredRecipeIDs"), completeness = "filtered", ids = {} }
    -- Always a filtered view: Forever hides unlearned recipes by default and the window also applies search,
    -- category, slot, skill-line and source filters. This is NEVER the full recipe list of the profession.
    local ids = tableOf(self, list.api)
    if list.api.status == "ok" and not ids then
        list.state = self:State("error", "GetFilteredRecipeIDs returned a non-table value")
        list.state.api = TS .. "GetFilteredRecipeIDs"
    end
    if not ids then return list end
    list.mode = skillLineMode(self, filters, source)
    list.total, list.invalid, list.duplicates, list.excluded, list.unreadable = 0, 0, 0, 0, 0
    local seen, skillLine = {}, {}
    local checking = list.mode ~= "not_applied"
    for _, id in ipairs(ids) do
        list.total = list.total + 1
        if not isCount(id) then
            list.invalid = list.invalid + 1
        elseif seen[id] then
            list.duplicates = list.duplicates + 1
        else
            seen[id] = true
            local keep = true
            if checking then
                local result = self:Probe(TS .. "IsRecipeInSkillLine", id, prof.skillLineId)
                if result.status == "unsupported" then
                    checking, list.mode = false, "unavailable"
                    list.modeProbe = result
                else
                    skillLine[id] = result
                    local inLine = self:Val(result, 1)
                    if inLine == false and list.mode == "applied" then
                        keep = false
                        list.excluded = list.excluded + 1
                    elseif result.status ~= "ok" then
                        list.unreadable = list.unreadable + 1
                    end
                end
            end
            if keep then list.ids[#list.ids + 1] = id end
        end
    end
    list.eligible = #list.ids
    list.shown = math.min(list.eligible, limits.maxRecipes)
    list.truncated = list.eligible > list.shown
    list.skillLine = skillLine
    return list
end

-- ---------------------------------------------------------------------------------------------------------------
-- Reagents

local function itemFacts(self, section, itemID)
    local facts = section.items[itemID]
    if not facts then
        facts = {
            count = self:Probe("C_Item.GetItemCount", itemID, false, false, false, false),
            name = self:Probe("C_Item.GetItemNameByID", itemID),
        }
        section.items[itemID] = facts
    end
    return facts
end

local function deriveSlot(self, section, index, slot)
    local entry = { index = index, quantity = slot.quantityRequired, required = slot.required,
        reagentType = slot.reagentType, reagents = {} }
    local total, readable = 0, true
    if type(slot.reagents) ~= "table" then
        entry.reagentsMissing = true
        readable = false
    else
        for position, reagent in ipairs(slot.reagents) do
            if position > MAX_SLOT_REAGENTS then
                entry.reagentsTruncated = true
                readable = false -- unread alternatives could change the owned total
                break
            end
            local item = {}
            if type(reagent) ~= "table" then
                item.kind = "malformed"
                readable = false
            elseif type(reagent.itemID) == "number" then
                item.kind, item.id = "item", reagent.itemID
                local count = self:Val(itemFacts(self, section, reagent.itemID).count, 1)
                if isCount(count) then
                    item.owned = count
                    total = total + count
                else
                    readable = false
                end
            elseif type(reagent.currencyID) == "number" then
                item.kind, item.id = "currency", reagent.currencyID
                readable = false -- currency amounts are not read by this collector
            else
                item.kind = "malformed"
                readable = false
            end
            entry.reagents[#entry.reagents + 1] = item
        end
    end
    if #entry.reagents == 0 then readable = false end
    if readable then
        entry.owned = total
        if type(entry.quantity) == "number" then entry.shortage = math.max(0, entry.quantity - total) end
    end
    return entry
end

-- Bag-based craft count: floor(owned / required) minimised over required slots (the UI does the same, CRAFT:507).
-- It ignores tools/requirements/cooldown and is not the client's GetCraftableCount.
local function deriveReagents(self, section, recipe)
    local schematic = tableOf(self, recipe.schematic)
    if not schematic then return nil end
    local derived = { slots = {}, outputItemID = schematic.outputItemID, quantityMin = schematic.quantityMin,
        quantityMax = schematic.quantityMax, recipeType = schematic.recipeType }
    if type(schematic.reagentSlotSchematics) ~= "table" then
        derived.state = self:State("error", "schematic has no reagentSlotSchematics table")
        return derived
    end
    for index, slot in ipairs(schematic.reagentSlotSchematics) do
        if index > MAX_SLOTS then
            derived.slotsTruncated = true
            break
        end
        if type(slot) == "table" then
            derived.slots[#derived.slots + 1] = deriveSlot(self, section, index, slot)
        else
            derived.slots[#derived.slots + 1] = { index = index, malformed = true }
        end
    end
    local crafts, requiredSlots, reason = nil, 0, nil
    for _, entry in ipairs(derived.slots) do
        if entry.malformed then
            reason = "a reagent slot was malformed"
        elseif entry.required == true then
            requiredSlots = requiredSlots + 1
            if entry.owned == nil or type(entry.quantity) ~= "number" or entry.quantity <= 0 then
                reason = "a required slot has an unread owned count (currency, unreadable item, or no quantity)"
            else
                local slotCrafts = math.floor(entry.owned / entry.quantity)
                crafts = crafts and math.min(crafts, slotCrafts) or slotCrafts
            end
        elseif entry.required ~= false then
            reason = "a slot's required flag is not a boolean"
        end
    end
    if derived.slotsTruncated then reason = reason or "more reagent slots than were read" end
    if requiredSlots == 0 then reason = reason or "no required reagent slot" end
    if reason then
        derived.bagCraftsReason = reason
    else
        derived.bagCrafts = crafts
    end
    return derived
end

-- ---------------------------------------------------------------------------------------------------------------
-- One recipe

local function readRecipe(self, section, id, detail, skillLine)
    local recipe = {
        id = id,
        info = self:Probe(TS .. "GetRecipeInfo", id),
        craftable = self:Probe(TS .. "GetCraftableCount", id),
        cooldown = self:Probe(TS .. "GetRecipeCooldown", id),
        skillLine = skillLine,
    }
    if detail == DETAIL_REAGENTS then
        recipe.schematic = self:Probe(TS .. "GetRecipeSchematic", id, false)
        recipe.requirements = self:Probe(TS .. "GetRecipeRequirements", id)
        local ok, derived = pcall(deriveReagents, self, section, recipe)
        if ok then
            recipe.derived = derived
        else
            recipe.deriveState = self:Failure(derived)
        end
    end
    return recipe
end

-- ---------------------------------------------------------------------------------------------------------------

local function noteState(self, reason, kind)
    return self:State(kind or "not_collected", reason)
end

Addon:RegisterCollector("professions", function(self, _, capture)
    local section = {
        scope = "Saved learned recipes and details from the open profession window. See Skills for skill levels.",
        observedAt = self:Timestamp(),
        limits = readLimits(self),
        items = {},
        learnedRecipes = learnedRecipesSection(self, capture and capture.cleared),
    }
    local events = eventSignal(self)
    local prof = readProfession(self)
    section.profession = prof
    section.window = {
        verdict = windowVerdict(prof.api, events),
        api = prof.api,
        events = events,
        eventAt = type(self.tradeSkillWindow) == "table" and self.tradeSkillWindow.at or nil,
        eventRegistration = {
            TRADE_SKILL_SHOW = self.eventStatus.TRADE_SKILL_SHOW,
            TRADE_SKILL_CLOSE = self.eventStatus.TRADE_SKILL_CLOSE,
            TRADE_SKILL_LIST_UPDATE = self.eventStatus.TRADE_SKILL_LIST_UPDATE,
        },
    }
    local verdict = section.window.verdict
    if verdict == "closed" then
        section.state = noteState(self, "profession window not open: no trade skill selected; observed nothing "
            .. "(this is NOT a statement about the recipes the character knows)")
        return section
    elseif verdict == "conflict" then
        section.state = noteState(self, "window signals disagree (API " .. prof.api .. ", events " .. events
            .. "); observed nothing")
        return section
    elseif verdict == "unknown" then
        local unsupported = prof.child.status == "unsupported" and prof.base.status == "unsupported"
        section.state = noteState(self, unsupported and "C_TradeSkillUI profession info unavailable at runtime"
            or "selected profession could not be read; observed nothing", unsupported and "unsupported" or nil)
        return section
    end

    section.source = readSource(self)
    if self:Val(section.source.changing, 1) == true then
        section.state = noteState(self, "trade skill data source is changing (IsDataSourceChanging); observed nothing")
        return section
    end
    section.filters = readFilters(self)
    section.list = readList(self, prof, section.filters, section.source, section.limits)
    section.recipes = {}
    local list = section.list
    for position = 1, list.shown or 0 do
        local id = list.ids[position]
        section.recipes[position] = readRecipe(self, section, id, section.limits.detail, list.skillLine[id])
    end
    list.skillLine = nil -- only the entries of shown recipes are kept (recipe.skillLine)
    return section
end, function(self, section, out)
    local function yn(value)
        if value == true then return "yes" elseif value == false then return "no" end
        return self:Fmt(value)
    end
    local function flag(label, result)
        local tag = self:Describe(result)
        return label .. "=" .. (tag or yn(result.values[1]))
    end
    local function seconds(value)
        value = math.floor(value)
        if value >= 3600 then return math.floor(value / 3600) .. "h " .. math.floor((value % 3600) / 60) .. "m" end
        if value >= 60 then return math.floor(value / 60) .. "m " .. (value % 60) .. "s" end
        return value .. "s"
    end

    out:Add("Scope: " .. section.scope)
    writeLearnedRecipes(self, section.learnedRecipes, out)
    out:Add("### Profession window")
    local observed = self:Val(section.observedAt, 1)
    out:Add("Observed at: " .. self:Date(observed) .. " (" .. self:Age(observed) .. ") | live window snapshot")
    local limits = section.limits
    out:Add("Detail level: " .. limits.detail .. ". Summary covers recipe info, craftable count, and cooldowns. "
        .. "Reagent detail adds materials, shortages, and requirements. "
        .. "Display limit: " .. limits.maxRecipes .. " (maximum " .. limits.hardMax .. "), source=" .. limits.source)

    local window, prof = section.window, section.profession
    local verdictText = { open = "open", closed = "closed", conflict = "conflicting signals", unknown = "unknown" }
    out:Add("Window status: " .. verdictText[window.verdict] .. " | API signal=" .. window.api
        .. " | event signal=" .. window.events
        .. (window.eventAt and (" (" .. self:Date(window.eventAt) .. ")") or ""))
    local showSelected = window.verdict ~= "closed" or prof.child.status ~= "ok" or prof.base.status ~= "ok"
    if showSelected then
        out:Result("Selected profession (child skill line)", prof.child, function(value)
            if type(value) ~= "table" then return self:Fmt(value) end
            return self:Fmt(value.professionName) .. " (id " .. self:Fmt(value.professionID) .. ")"
        end)
        out:Result("Selected profession (base skill line)", prof.base, function(value)
            if type(value) ~= "table" then return self:Fmt(value) end
            return self:Fmt(value.professionName) .. " (id " .. self:Fmt(value.professionID) .. ")"
        end)
        if prof.source then
            local parentPart = ""
            if prof.parentId ~= nil or prof.parentName ~= nil then
                parentPart = ", parent " .. self:Fmt(prof.parentName) .. " " .. self:Fmt(prof.parentId)
            end
            out:Add("Profession used: " .. self:Fmt(prof.name) .. " (skill line ID " .. self:Fmt(prof.skillLineId)
                .. ", effective ID " .. self:Fmt(prof.effectiveId) .. parentPart
                .. ", source=" .. prof.source .. ")")
        end
    end
    if section.state then
        out:State("Recipe list", section.state)
        if section.window.verdict == "closed" then
            out:Add("Recipe data is unavailable while the crafting list is closed. "
                .. "Open the crafting list and export again.")
        end
        return
    end

    out:Add("### Data source")
    local source = section.source
    local kindText = {
        own = "Appears to be this character's recipe list (all external source flags are false)",
        linked = "Another character's linked recipe list",
        guild = "Guild recipe list",
        npc = "NPC recipe list",
        mixed = "Multiple external source flags are active (" .. table.concat(source.active, ",")
            .. "). Recipe ownership is unconfirmed.",
        unknown = "Unknown (source flags unreadable, recipe ownership unconfirmed)",
    }
    out:Add("Data source: " .. kindText[source.kind])
    out:Add("Source flags: " .. flag("Guild list", source.guild)
        .. " | " .. flag("Guild member list", source.guildMember)
        .. " | " .. flag("Linked list", source.linked) .. (source.linkedNamePresent and " (linked name omitted)" or "")
        .. " | " .. flag("NPC crafting", source.npc))
    out:Add("Readiness: " .. flag("IsTradeSkillReady", source.ready) .. " | "
        .. flag("IsDataSourceChanging", source.changing)
        .. (self:Val(source.ready, 1) == false and " | The recipe list may still be loading." or ""))

    out:Add("### Filters")
    local filters = section.filters
    local parts = {}
    for _, spec in ipairs(FILTER_APIS) do
        local result = filters[spec[1]]
        local tag = self:Describe(result)
        parts[#parts + 1] = spec[1] .. "=" .. (tag or self:Fmt(result.values[1]))
    end
    out:Add("Filters read: " .. table.concat(parts, " | "))
    local activeFilters = #filters.summary.active > 0 and table.concat(filters.summary.active, ", ") or "none observed"
    out:Add("Active filters: " .. activeFilters .. " | unreadable filters: " .. filters.summary.unreadable)
    -- Forever applies SetShowUnlearned(false) when building the list.
    out:Add("The game hides unlearned recipes by default when it builds the list.")

    out:Add("### Recipes")
    local list = section.list
    if list.state then
        out:State("Recipe list", list.state)
        return
    end
    local listTag = self:Describe(list.api)
    if listTag then
        out:Add("GetFilteredRecipeIDs: " .. listTag)
        return
    end
    out:Add("Recipes reflect the window's search, category, slot, learned status, and skill line filters.")
    local modeText = {
        applied = "applied (excludes other skill lines)",
        not_applied = "off during search or NPC crafting",
        unknown = "unknown (search or NPC flag unreadable, no skill line exclusions)",
        unavailable = "unavailable. No skill line exclusions",
    }
    out:Add("Filtered recipe IDs: " .. list.total .. ", excluded by skill line: " .. list.excluded
        .. ", eligible to show: " .. list.eligible
        .. " (skill line filter: " .. modeText[list.mode] .. ", unreadable skill line checks: " .. list.unreadable
        .. ", invalid IDs: " .. list.invalid .. ", duplicates: " .. list.duplicates .. ")")
    if list.eligible == 0 then
        out:Add("<empty: no recipes match the current window filters>")
        return
    end
    if list.truncated then
        out:Add("Shown: " .. list.shown .. " / " .. list.eligible .. " (truncated, "
            .. (list.eligible - list.shown) .. " later recipes unread)")
    else
        out:Add("Shown: " .. list.shown .. " / " .. list.eligible .. " (complete within current filters)")
    end

    local noCooldownValue = false
    for _, recipe in ipairs(section.recipes) do
        local head = "- [recipeID " .. recipe.id .. "] "
        local infoTag = self:Describe(recipe.info)
        if infoTag then
            out:Add(head .. "Recipe info: " .. infoTag)
        else
            local info = recipe.info.values[1]
            if type(info) ~= "table" then
                out:Add(head .. "<error: unexpected return type " .. type(info) .. " ["
                    .. tostring(recipe.info.api) .. "]>")
            else
                local line = head .. self:Fmt(info.name) .. " | learned=" .. yn(info.learned)
                    .. " | can grant skill-up=" .. yn(info.canSkillUp)
                    .. " | difficulty (raw)=" .. self:Fmt(info.relativeDifficulty)
                    .. " | craftable=" .. yn(info.craftable)
                if info.disabled == true then
                    line = line .. " | Disabled: " .. self:Fmt(info.disabledReason)
                end
                if info.previousRecipeID ~= nil or info.nextRecipeID ~= nil then
                    line = line .. " | previous/next rank IDs=" .. self:Fmt(info.previousRecipeID) .. "/"
                        .. self:Fmt(info.nextRecipeID)
                end
                out:Add(line)
            end
        end
        local craftTag = self:Describe(recipe.craftable)
        local derived = recipe.derived
        local bagText
        if derived == nil then
            local schematicTag = recipe.schematic and self:Describe(recipe.schematic)
            bagText = recipe.schematic and ("<not_collected: " .. (schematicTag or "schematic not derived") .. ">")
                or "skipped in summary"
        elseif derived.bagCrafts ~= nil then
            bagText = tostring(derived.bagCrafts)
        else
            bagText = "<not_collected: " .. tostring(derived.bagCraftsReason or "schematic unavailable") .. ">"
        end
        local cooldownText
        local cooldownTag = self:Describe(recipe.cooldown)
        if cooldownTag then
            noCooldownValue = noCooldownValue or (recipe.cooldown.status == "not_collected")
            cooldownText = cooldownTag
        else
            local v = recipe.cooldown.values
            local cooldown, isDay, charges, maxCharges = v[1], v[2], v[3], v[4]
            if type(cooldown) == "number" then
                cooldownText = "remaining " .. seconds(cooldown)
                    .. (isDay == true and " (daily reset at midnight)" or "")
            elseif cooldown == nil then
                cooldownText = "no duration reported"
            else
                cooldownText = "<error: cooldown " .. type(cooldown) .. ">"
            end
            if type(charges) == "number" and type(maxCharges) == "number" and maxCharges > 0 then
                cooldownText = cooldownText .. " | charges " .. charges .. "/" .. maxCharges
            end
            cooldownText = cooldownText .. " (at capture)"
        end
        local requirementText, requirementLine
        if recipe.requirements then
            local reqTag = self:Describe(recipe.requirements)
            local requirements = not reqTag and recipe.requirements.values[1]
            if reqTag then
                requirementLine = reqTag
            elseif type(requirements) ~= "table" then
                requirementLine = "<error: unexpected return type " .. type(requirements) .. ">"
            elseif #requirements == 0 then
                requirementText = "no requirements reported"
            else
                local items = {}
                for index, requirement in ipairs(requirements) do
                    if index > MAX_REQUIREMENTS then
                        items[#items + 1] = "..."
                        break
                    end
                    items[#items + 1] = type(requirement) == "table" and (self:Fmt(requirement.name) .. " (met="
                        .. yn(requirement.met) .. ", type (raw)=" .. self:Fmt(requirement.type) .. ")") or "<error>"
                end
                requirementLine = table.concat(items, " / ")
            end
        end
        local derivedOutput = derived and derived.outputItemID ~= nil and (" | output itemID "
            .. self:Fmt(derived.outputItemID) .. " x" .. self:Fmt(derived.quantityMin)
            .. (derived.quantityMax ~= derived.quantityMin and ("-" .. self:Fmt(derived.quantityMax)) or "")) or ""
        out:Add("    Craftable count: API " .. (craftTag or self:Fmt(recipe.craftable.values[1]))
            .. " (bank inclusion unconfirmed) | bags estimate: " .. bagText .. " | Cooldown: " .. cooldownText
            .. (requirementText and (" | " .. requirementText) or "") .. derivedOutput)
        if requirementLine then out:Add("    Requirements: " .. requirementLine) end

        if recipe.deriveState then
            out:State("    Reagent analysis", recipe.deriveState)
        elseif not derived and recipe.schematic then
            out:Add("    Reagents: " .. (self:Describe(recipe.schematic) or "<not_collected: schematic not derived>"))
        elseif derived then
            local schematicTag = nil
            if derived.state then schematicTag = self:Describe(derived.state) end
            if schematicTag then out:Add("    Reagents: " .. schematicTag) end
            for _, entry in ipairs(derived.slots) do
                if entry.malformed then
                    out:Add("    Reagent slot " .. entry.index .. ": <error: unexpected slot shape>")
                else
                    local names = {}
                    for _, item in ipairs(entry.reagents) do
                        if item.kind == "item" then
                            local facts = section.items[item.id]
                            local name = facts and self:Val(facts.name, 1)
                            local label = type(name) == "string" and self:Clean(name) or "name unavailable"
                            names[#names + 1] = label .. " (itemID "
                                .. item.id .. ") owned " .. (item.owned ~= nil and item.owned or "<not_collected>")
                        elseif item.kind == "currency" then
                            names[#names + 1] = "currency ID " .. item.id .. " (quantity not read)"
                        else
                            names[#names + 1] = "<error: malformed reagent>"
                        end
                    end
                    local need = type(entry.quantity) == "number" and entry.quantity or "?"
                    local kind = entry.required == true and "required"
                        or (entry.required == false and "optional" or "requirement unknown")
                    local shortage
                    if entry.shortage ~= nil then
                        shortage = entry.shortage > 0 and ("short by " .. entry.shortage) or "enough"
                    else
                        shortage = "shortage <not_collected>"
                    end
                    out:Add("    Reagent slot " .. entry.index .. " [" .. kind
                        .. ", type (raw)=" .. self:Fmt(entry.reagentType) .. "] need " .. need
                        .. " | " .. shortage .. " | " .. table.concat(names, " / ")
                        .. (entry.reagentsTruncated and " | alternative reagents truncated" or ""))
                end
            end
            if derived.slotsTruncated then
                out:Add("    Reagent slots truncated at " .. MAX_SLOTS)
            end
        end
    end
    if noCooldownValue then
        -- Missing cooldowns are shown as absent in Blizzard Professions.lua:1571-1574.
        out:Add("Some cooldowns were unavailable. A missing value leaves cooldown status unknown.")
    end
    out:Add("The bags estimate uses owned quantities without the bank. It excludes tools, requirements, "
        .. "and cooldowns. Inclusion of equipped items is unconfirmed.")
end)
