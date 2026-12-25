-- Mocked contract tests for the professions collector (not a WoW runtime; the real API shapes are unverified).
-- luacheck: read globals C_TradeSkillUI C_Item
local Addon = AddonUnderTest

local function reset()
    Addon.tradeSkillWindow = nil
    Addon.db, Addon.accountDB = nil, nil
end

local function run()
    local section = Addon.collectors.professions(Addon)
    local out = Addon:NewWriter()
    Addon.formatters.professions(Addon, section, out)
    return out:Output(), section
end

local function has(text, needle)
    assert(string.find(text, needle, 1, true), "missing '" .. needle .. "' in:\n" .. text)
end

local function hasNot(text, needle)
    assert(not string.find(text, needle, 1, true), "unexpected '" .. needle .. "' in:\n" .. text)
end

local function count(calls, name)
    local n = 0
    for _, call in ipairs(calls) do
        if call.name == name then n = n + 1 end
    end
    return n
end

local function first(calls, name)
    for _, call in ipairs(calls) do
        if call.name == name then return call end
    end
end

local SLOT_PLATES = { reagents = { { itemID = 2772 } }, reagentType = 1, quantityRequired = 2, required = true,
    slotIndex = 1, dataSlotIndex = 1 }
local SLOT_BARS = { reagents = { { itemID = 3575 } }, reagentType = 1, quantityRequired = 1, required = true,
    slotIndex = 2, dataSlotIndex = 2 }

local function defaultInfo(id)
    return { name = "Recipe " .. id, recipeID = id, learned = true, canSkillUp = false, relativeDifficulty = 2,
        craftable = true, disabled = false }
end

-- Builds C_TradeSkillUI. o.fn replaces a function; every call is recorded in o.calls.
local function trade(o)
    o = o or {}
    o.calls = o.calls or {}
    local profession = o.profession or { professionID = 164, professionName = "Blacksmithing" }
    local function value(v) return function() return v end end
    local defaults = {
        GetChildProfessionInfo = value(profession),
        GetBaseProfessionInfo = value(profession),
        IsTradeSkillGuild = value(false),
        IsTradeSkillGuildMember = value(false),
        IsTradeSkillLinked = value(false),
        IsNPCCrafting = value(false),
        IsTradeSkillReady = value(true),
        IsDataSourceChanging = value(false),
        GetRecipeItemNameFilter = value(""),
        GetOnlyShowMakeableRecipes = value(false),
        GetOnlyShowSkillUpRecipes = value(false),
        GetOnlyShowFirstCraftRecipes = value(false),
        GetShowUnlearned = value(false),
        GetShowLearned = value(true),
        AnyRecipeCategoriesFiltered = value(false),
        AreAnyInventorySlotsFiltered = value(false),
        IsAnyRecipeFromSource = value(true),
        IsRecipeSourceTypeFiltered = value(false),
        GetFilteredRecipeIDs = value(o.ids or { 101, 102 }),
        IsRecipeInSkillLine = function(id) return not (o.outsideLine and o.outsideLine[id]) end,
        GetRecipeInfo = function(id)
            if o.info and o.info[id] ~= nil then return o.info[id] or nil end
            return defaultInfo(id)
        end,
        GetCraftableCount = function(id) return o.craftable and o.craftable[id] or 0 end,
        GetRecipeCooldown = function(id)
            if o.cooldown and o.cooldown[id] then return unpack(o.cooldown[id], 1, 4) end
            return nil, nil, nil, nil
        end,
        GetRecipeSchematic = function(id)
            if o.schematic and o.schematic[id] then return o.schematic[id] end
            return { recipeID = id, outputItemID = 5000 + id, quantityMin = 1, quantityMax = 1, recipeType = 1,
                reagentSlotSchematics = { SLOT_PLATES, SLOT_BARS } }
        end,
        GetRecipeRequirements = function(id) return o.requirements and o.requirements[id] or {} end,
    }
    local api = {}
    for name, fn in pairs(defaults) do
        local impl = o.fn and o.fn[name] or fn
        api[name] = function(...)
            o.calls[#o.calls + 1] = { name = name, args = { ... } }
            return impl(...)
        end
    end
    for name, impl in pairs(o.fn or {}) do
        if not api[name] then api[name] = impl end
    end
    return api
end

local function items(o)
    o = o or {}
    o.calls = o.calls or {}
    return {
        GetItemCount = function(id, ...)
            o.calls[#o.calls + 1] = { name = "GetItemCount", args = { id, ... } }
            return o.counts and o.counts[id] or 0
        end,
        GetItemNameByID = function(id)
            o.calls[#o.calls + 1] = { name = "GetItemNameByID", args = { id } }
            return o.names and o.names[id]
        end,
    }
end

local function openWindow()
    Addon.Dispatch(nil, "TRADE_SKILL_SHOW")
end

Tests["collector.professions.closed_window_observes_nothing"] = function()
    reset()
    local o = { profession = { professionID = 0 } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        local text, section = run()
        has(text, "Window status: closed")
        has(text, "Recipe data is unavailable while the crafting list is closed.")
        has(text, "profession window not open")
        hasNot(text, "Selected profession (child skill line)")
        hasNot(text, "Profession used:")
        hasNot(text, "(id 0)")
        assert(section.state.status == "not_collected")
        assert(section.window.verdict == "closed" and section.recipes == nil and section.list == nil)
        -- nothing beyond the two profession-info reads was asked of the client
        assert(count(o.calls, "GetFilteredRecipeIDs") == 0 and count(o.calls, "IsTradeSkillLinked") == 0)
        assert(count(o.calls, "GetRecipeInfo") == 0)
        hasNot(text, "<empty")
        local counts = Addon:Tally(section)
        assert(counts.not_collected >= 1)
    end)
end

Tests["collector.professions.closed_child_falls_back_to_base"] = function()
    reset()
    local o = { fn = {
        GetChildProfessionInfo = function() return { professionID = 0 } end,
        GetBaseProfessionInfo = function() return { professionID = 164, professionName = "Blacksmithing" } end,
    } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        local text, section = run()
        assert(section.profession.source == "base" and section.window.verdict == "open")
        has(text, "source=base")
    end)
end

Tests["collector.professions.parent_profession_is_the_effective_skill_line"] = function()
    reset()
    local o = { profession = { professionID = 2437, professionName = "Child", parentProfessionID = 164,
        parentProfessionName = "Blacksmithing" } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        local text, section = run()
        assert(section.profession.effectiveId == 164 and section.profession.skillLineId == 2437)
        -- IsRecipeInSkillLine uses the selected (child) professionID, as the window does
        assert(first(o.calls, "IsRecipeInSkillLine").args[2] == 2437)
        has(text, "skill line ID 2437, effective ID 164")
    end)
end

Tests["collector.professions.unsupported_api"] = function()
    reset()
    WithGlobals({ C_TradeSkillUI = false }, function()
        local text, section = run()
        assert(section.state.status == "unsupported" and section.window.verdict == "unknown")
        has(text, "C_TradeSkillUI profession info unavailable at runtime")
        hasNot(text, "closed")
    end)
end

Tests["collector.professions.unreadable_profession_is_unknown_not_closed"] = function()
    reset()
    local o = { fn = {
        GetChildProfessionInfo = function() return FCE_SECRET end,
        GetBaseProfessionInfo = function() end,
    } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        local text, section = run()
        assert(section.window.verdict == "unknown" and section.state.status == "not_collected")
        has(text, "selected profession could not be read; observed nothing")
        has(text, "Window status: unknown")
        hasNot(text, "Recipe data is unavailable while the crafting list is closed.")
    end)
end

Tests["collector.professions.events_toggle_the_flag"] = function()
    reset()
    local o = {}
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        local _, section = run()
        assert(section.window.events == "unseen" and section.window.verdict == "open")
        openWindow()
        _, section = run()
        assert(section.window.events == "open" and section.window.verdict == "open")
        Addon.Dispatch(nil, "TRADE_SKILL_CLOSE")
        assert(Addon.tradeSkillWindow.open == false and Addon.tradeSkillWindow.event == "TRADE_SKILL_CLOSE")
    end)
    -- window closed in the API and by event: closed
    WithGlobals({ C_TradeSkillUI = trade({ profession = { professionID = 0 } }), C_Item = items() }, function()
        local text, section = run()
        assert(section.window.events == "closed" and section.window.verdict == "closed")
        has(text, "event signal=closed")
    end)
end

Tests["collector.professions.signal_conflict_reads_nothing"] = function()
    reset()
    -- API says open, but the last event was a close
    local o = {}
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        Addon.Dispatch(nil, "TRADE_SKILL_CLOSE")
        local text, section = run()
        assert(section.window.verdict == "conflict" and section.list == nil)
        has(text, "Window status: conflicting signals | API signal=open | event signal=closed")
        has(text, "window signals disagree (API open, events closed); observed nothing")
        assert(count(o.calls, "GetFilteredRecipeIDs") == 0)
    end)
    -- API says closed, but the last event was a show
    reset()
    local closed = { profession = { professionID = 0 } }
    WithGlobals({ C_TradeSkillUI = trade(closed), C_Item = items() }, function()
        openWindow()
        local text, section = run()
        assert(section.window.verdict == "conflict")
        has(text, "API signal=closed | event signal=open")
        assert(count(closed.calls, "GetFilteredRecipeIDs") == 0)
    end)
end

Tests["collector.professions.open_own_list_full_detail"] = function()
    reset()
    local o = {
        info = { [101] = { name = "|cff1eff00Iron Buckle|r", recipeID = 101, learned = true, canSkillUp = true,
            relativeDifficulty = 1, craftable = true, disabled = false, previousRecipeID = 99, nextRecipeID = 103 } },
        craftable = { [101] = 3 },
        requirements = { [101] = { { name = "Anvil", met = false, type = 1 }, { name = "Forge", met = true, type = 0 } } },
    }
    o.calls = {}
    local counts = { calls = o.calls, counts = { [2772] = 5, [3575] = 1 }, names = { [2772] = "Iron Bar" } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items(counts) }, function()
        openWindow()
        local text, section = run()
        has(text, "Window status: open | API signal=open | event signal=open")
        has(text, "Data source: Appears to be this character's recipe list")
        has(text, "Recipes reflect the window's search, category, slot, learned status, and skill line filters.")
        has(text, "Shown: 2 / 2 (complete within current filters)")
        has(text, "- [recipeID 101] Iron Buckle | learned=yes | can grant skill-up=yes | difficulty (raw)=1")
        has(text, "previous/next rank IDs=99/103")
        has(text, "Craftable count: API 3 (bank inclusion unconfirmed) | bags estimate: 1")
        has(text, "Cooldown: no duration reported (at capture)")
        has(text, "output itemID 5101 x1")
        -- slot 1: need 2, have 5 -> enough; slot 2: need 1, have 1 -> enough, but unnamed
        has(text, "Reagent slot 1 [required, type (raw)=1] need 2 | enough | Iron Bar (itemID 2772) owned 5")
        has(text, "Reagent slot 2 [required, type (raw)=1] need 1 | enough | name unavailable (itemID 3575) owned 1")
        has(text, "Requirements: Anvil (met=no, type (raw)=1) / Forge (met=yes, type (raw)=0)")
        local derived = section.recipes[1].derived
        assert(derived.bagCrafts == 1, "min(floor(5/2), floor(1/1)) = 1, got " .. tostring(derived.bagCrafts))
    end)
end

Tests["collector.professions.read_only_call_surface"] = function()
    reset()
    local allowed = {
        GetChildProfessionInfo = true, GetBaseProfessionInfo = true, IsTradeSkillGuild = true,
        IsTradeSkillGuildMember = true, IsTradeSkillLinked = true, IsNPCCrafting = true, IsTradeSkillReady = true,
        IsDataSourceChanging = true, GetRecipeItemNameFilter = true, GetOnlyShowMakeableRecipes = true,
        GetOnlyShowSkillUpRecipes = true, GetOnlyShowFirstCraftRecipes = true, GetShowUnlearned = true,
        GetShowLearned = true, AnyRecipeCategoriesFiltered = true, AreAnyInventorySlotsFiltered = true,
        GetFilteredRecipeIDs = true, IsRecipeInSkillLine = true, GetRecipeInfo = true, GetCraftableCount = true,
        GetRecipeCooldown = true, GetRecipeSchematic = true, GetRecipeRequirements = true,
    }
    local base = trade({})
    local touched = {}
    local strict = setmetatable({}, { __index = function(_, key)
        touched[key] = true
        return base[key]
    end })
    local strictItem = setmetatable({}, { __index = function(_, key)
        touched["C_Item." .. key] = true
        return items()[key]
    end })
    WithGlobals({ C_TradeSkillUI = strict, C_Item = strictItem }, function()
        openWindow()
        run()
    end)
    for name in pairs(touched) do
        assert(allowed[name] or name == "C_Item.GetItemCount" or name == "C_Item.GetItemNameByID",
            "unexpected API touched: " .. name)
    end
    assert(touched.GetRecipeSchematic and touched["C_Item.GetItemCount"])
end

Tests["collector.professions.argument_shapes"] = function()
    reset()
    local o = {}
    o.calls = {}
    local counts = { calls = o.calls }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items(counts) }, function()
        openWindow()
        run()
        local schematic = first(o.calls, "GetRecipeSchematic")
        assert(schematic.args[1] == 101 and schematic.args[2] == false, "isRecraft must be an explicit false")
        local item = first(o.calls, "GetItemCount")
        assert(item.args[1] == 2772 and item.args[2] == false and item.args[3] == false and item.args[4] == false
            and item.args[5] == false, "bank, uses, reagent bank and account bank must be excluded")
        local infoArgs = first(o.calls, "GetRecipeInfo").args
        assert(infoArgs[1] == 101 and #infoArgs == 1, "no optional recipeLevel is passed")
    end)
end

local function sourceCase(overrides)
    reset()
    local o = { fn = overrides }
    local result
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local text, section = run()
        result = { text = text, section = section, calls = o.calls }
    end)
    return result
end

Tests["collector.professions.linked_list_is_not_own"] = function()
    local r = sourceCase({ IsTradeSkillLinked = function() return true, "SomeOtherPlayer" end })
    has(r.text, "Data source: Another character's linked recipe list")
    has(r.text, "linked name omitted")
    hasNot(r.text, "SomeOtherPlayer")
    assert(r.section.source.kind == "linked" and r.section.source.linkedNamePresent == true)
    -- the name must not reach the raw section (diag export) either
    assert(r.section.source.linked.values[2] == nil and r.section.source.linkedName == nil)
    assert(not string.find(Addon:Export({ sections = { professions = r.section } }, false), "SomeOtherPlayer", 1, true))
end

Tests["collector.professions.guild_and_npc_lists_are_not_own"] = function()
    local guild = sourceCase({ IsTradeSkillGuild = function() return true end })
    has(guild.text, "Guild recipe list")
    local member = sourceCase({ IsTradeSkillGuildMember = function() return true end })
    assert(member.section.source.kind == "guild")
    local npc = sourceCase({ IsNPCCrafting = function() return true end })
    has(npc.text, "NPC recipe list")
    -- NPC crafting shows every recipe: the skill line filter is not applied
    assert(npc.section.list.mode == "not_applied" and count(npc.calls, "IsRecipeInSkillLine") == 0)
    local both = sourceCase({ IsTradeSkillGuild = function() return true end, IsNPCCrafting = function() return true end })
    assert(both.section.source.kind == "mixed")
    has(both.text, "Multiple external source flags are active (guild,npc)")
end

Tests["collector.professions.scope_unknown_when_a_signal_is_unreadable"] = function()
    reset()
    local o = {}
    local api = trade(o)
    api.IsTradeSkillGuild = nil
    WithGlobals({ C_TradeSkillUI = api, C_Item = items() }, function()
        openWindow()
        local text, section = run()
        assert(section.source.kind == "unknown", "absent signal must not default to own")
        has(text, "Data source: Unknown")
        has(text, "<unsupported: function unavailable at runtime [C_TradeSkillUI.IsTradeSkillGuild]>")
        hasNot(text, "Appears to be this character's recipe list")
    end)
    -- a signal that returns no value is unresolved, not false
    local silent = sourceCase({ IsTradeSkillLinked = function() end })
    assert(silent.section.source.kind == "unknown")
    has(silent.text, "Linked list=<not_collected")
    -- restricted
    local secret = sourceCase({ IsNPCCrafting = function() return FCE_SECRET end })
    assert(secret.section.source.kind == "unknown")
end

Tests["collector.professions.data_source_changing_reads_nothing"] = function()
    local r = sourceCase({ IsDataSourceChanging = function() return true end })
    has(r.text, "trade skill data source is changing")
    assert(r.section.list == nil and count(r.calls, "GetFilteredRecipeIDs") == 0)
end

Tests["collector.professions.not_ready_is_flagged"] = function()
    local r = sourceCase({ IsTradeSkillReady = function() return false end })
    has(r.text, "The recipe list may still be loading.")
end

Tests["collector.professions.filters_are_reported"] = function()
    local r = sourceCase({
        GetRecipeItemNameFilter = function() return "buckle" end,
        GetOnlyShowMakeableRecipes = function() return true end,
        AnyRecipeCategoriesFiltered = function() end,
    })
    has(r.text, "textFilter=buckle")
    has(r.text, "onlyMakeable=true")
    has(r.text, "categoriesFiltered=<not_collected")
    has(r.text, "Active filters: textFilter, onlyMakeable, showUnlearned=false | unreadable filters: 1")
    -- searching shows every recipe, so the skill line filter is not applied
    assert(r.section.list.mode == "not_applied" and count(r.calls, "IsRecipeInSkillLine") == 0)
    -- the list is a filtered view even when every filter is at its default
    local plain = sourceCase({})
    assert(plain.section.list.completeness == "filtered")
    has(plain.text, "Recipes reflect the window's search, category, slot, learned status, and skill line filters.")
end

Tests["collector.professions.skill_line_filter_excludes_other_lines"] = function()
    reset()
    local o = { ids = { 101, 102, 103 }, outsideLine = { [102] = true } }
    local frame = { CraftingPage = { RecipeList = { SearchBox = { HasText = function() return false end } } } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items(), ProfessionsFrame = frame }, function()
        openWindow()
        local text, section = run()
        assert(section.list.mode == "applied" and section.list.excluded == 1 and section.list.eligible == 2)
        has(text, "Filtered recipe IDs: 3, excluded by skill line: 1, eligible to show: 2")
        has(text, "recipeID 101")
        has(text, "recipeID 103")
        hasNot(text, "recipeID 102")
    end)
end

Tests["collector.professions.skill_line_check_unavailable_or_unreadable_excludes_nothing"] = function()
    reset()
    local o = { ids = { 101, 102 } }
    local api = trade(o)
    api.IsRecipeInSkillLine = nil
    WithGlobals({ C_TradeSkillUI = api, C_Item = items() }, function()
        openWindow()
        local text, section = run()
        assert(section.list.mode == "unavailable" and section.list.eligible == 2)
        has(text, "unavailable. No skill line exclusions")
        has(text, "recipeID 102")
    end)
    -- unknown search state: annotate only
    local r = sourceCase({ GetRecipeItemNameFilter = function() return FCE_SECRET end })
    assert(r.section.list.mode == "unknown" and r.section.list.excluded == 0)
end

Tests["collector.professions.empty_filtered_list_is_not_zero_recipes"] = function()
    reset()
    local o = { ids = {} }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local text, section = run()
        has(text, "<empty: no recipes match the current window filters>")
        assert(section.list.eligible == 0 and #section.recipes == 0)
        assert(count(o.calls, "GetRecipeInfo") == 0)
    end)
end

Tests["collector.professions.filtered_list_failures"] = function()
    reset()
    local silent = { fn = { GetFilteredRecipeIDs = function() end } }
    WithGlobals({ C_TradeSkillUI = trade(silent), C_Item = items() }, function()
        openWindow()
        local text = run()
        has(text, "GetFilteredRecipeIDs: <not_collected")
        hasNot(text, "<empty")
    end)
    local absent = trade({})
    absent.GetFilteredRecipeIDs = nil
    WithGlobals({ C_TradeSkillUI = absent, C_Item = items() }, function()
        local text = run()
        has(text, "GetFilteredRecipeIDs: <unsupported")
    end)
    local wrong = { fn = { GetFilteredRecipeIDs = function() return 7 end } }
    WithGlobals({ C_TradeSkillUI = trade(wrong), C_Item = items() }, function()
        local text = run()
        has(text, "GetFilteredRecipeIDs returned a non-table value")
    end)
    local broken = { fn = { GetFilteredRecipeIDs = function() error("blocked") end } }
    WithGlobals({ C_TradeSkillUI = trade(broken), C_Item = items() }, function()
        local text = run()
        has(text, "GetFilteredRecipeIDs: <error")
    end)
end

Tests["collector.professions.invalid_and_duplicate_ids"] = function()
    reset()
    local o = { ids = { 101, "x", 101, -3, 102 } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local text, section = run()
        assert(section.list.total == 5 and section.list.invalid == 2 and section.list.duplicates == 1)
        assert(section.list.eligible == 2)
        has(text, "invalid IDs: 2, duplicates: 1")
        assert(count(o.calls, "GetRecipeInfo") == 2)
    end)
end

Tests["collector.professions.cap_truncates_visibly"] = function()
    reset()
    local ids = {}
    for index = 1, 60 do ids[index] = 1000 + index end
    local o = { ids = ids }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local text, section = run()
        assert(section.limits.maxRecipes == 15 and section.limits.detail == "reagents")
        assert(section.limits.source == "collection settings" and section.limits.hardMax == 200)
        assert(section.list.shown == 15 and section.list.eligible == 60 and section.list.truncated == true)
        assert(#section.recipes == 15 and count(o.calls, "GetRecipeInfo") == 15)
        assert(count(o.calls, "GetRecipeSchematic") == 15)
        has(text, "Shown: 15 / 60 (truncated, 45 later recipes unread)")
        has(text, "Detail level: reagents")
        hasNot(text, "complete within filter")
        has(text, "recipeID 1015")
        hasNot(text, "recipeID 1016")
    end)
end

Tests["collector.professions.cap_and_detail_override"] = function()
    reset()
    local ids = {}
    for index = 1, 30 do ids[index] = 2000 + index end
    local o = { ids = ids }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local account = { overrides = { professions = { maxRecipes = 10, detail = "reagents" } } }
        local character = { professions = { maxRecipes = 5, detail = "summary" } }
        Addon:InitializeSettings(character, account, true)
        assert(character.professions == nil)
        local text, section = run()
        assert(section.limits.maxRecipes == 5 and section.limits.detail == "summary")
        assert(section.limits.source == "collection settings")
        assert(#section.recipes == 5)
        -- summary detail never asks for reagents or requirements
        assert(count(o.calls, "GetRecipeSchematic") == 0 and count(o.calls, "GetRecipeRequirements") == 0)
        assert(count(o.calls, "GetItemCount") == 0)
        has(text, "Shown: 5 / 30 (truncated")
        has(text, "bags estimate: skipped in summary")
        hasNot(text, "Reagent slot 1")
        assert(Addon:SetCharacterSectionOption("professions", "maxRecipes", nil))
        assert(Addon:SetCharacterSectionOption("professions", "detail", nil))
        section = select(2, run())
        assert(section.limits.maxRecipes == 10 and section.limits.detail == "reagents")
        Addon:InitializeSettings({ professions = { maxRecipes = 5000 } }, {}, true)
        section = select(2, run())
        assert(section.limits.maxRecipes == 200 and section.limits.detail == "reagents")
        Addon:InitializeSettings({ professions = { maxRecipes = -1, detail = "everything" } }, {}, true)
        section = select(2, run())
        assert(section.limits.maxRecipes == 15 and section.limits.detail == "reagents")
    end)
    reset()
end

Tests["collector.professions.cooldown_variants"] = function()
    reset()
    local o = { ids = { 1, 2, 3, 4, 5 }, cooldown = {
        [2] = { 90061, false, nil, nil },
        [3] = { 43200, true, nil, nil },
        [4] = { nil, nil, 2, 3 },
        [5] = { 1800, false, 1, 3 },
    }, fn = {} }
    -- recipe 1 uses the default four nils (no cooldown); recipe 6 below returns no value at all
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local text = run()
        has(text, "Cooldown: no duration reported (at capture)")
        has(text, "Cooldown: remaining 25h 1m (at capture)")
        has(text, "Cooldown: remaining 12h 0m (daily reset at midnight) (at capture)")
        has(text, "Cooldown: no duration reported | charges 2/3")
        has(text, "Cooldown: remaining 30m 0s | charges 1/3 (at capture)")
    end)
    local silent = { ids = { 7 }, fn = { GetRecipeCooldown = function() end } }
    WithGlobals({ C_TradeSkillUI = trade(silent), C_Item = items() }, function()
        local text, section = run()
        has(text, "Cooldown: <not_collected: API returned no value")
        has(text, "Some cooldowns were unavailable. A missing value leaves cooldown status unknown.")
        assert(section.recipes[1].cooldown.status == "not_collected")
    end)
    local unsupported = trade({ ids = { 7 } })
    unsupported.GetRecipeCooldown = nil
    WithGlobals({ C_TradeSkillUI = unsupported, C_Item = items() }, function()
        local text = run()
        has(text, "Cooldown: <unsupported")
    end)
end

Tests["collector.professions.shortage_and_bag_crafts"] = function()
    reset()
    local altSlot = { reagents = { { itemID = 100 }, { itemID = 101 } }, reagentType = 1, quantityRequired = 4,
        required = true, slotIndex = 1 }
    local o = {
        ids = { 1, 2, 3, 4 },
        schematic = {
            [1] = { outputItemID = 9, quantityMin = 1, quantityMax = 3, reagentSlotSchematics = { altSlot,
                { reagents = { { itemID = 200 } }, quantityRequired = 2, required = true, reagentType = 1 },
                { reagents = { { itemID = 300 } }, quantityRequired = 1, required = false, reagentType = 2 } } },
            [2] = { reagentSlotSchematics = { { reagents = { { currencyID = 7 } }, quantityRequired = 5,
                required = true, reagentType = 1 } } },
            [3] = { reagentSlotSchematics = {} },
            [4] = { reagentSlotSchematics = { { reagents = { { itemID = 200 } }, quantityRequired = 2,
                reagentType = 1 } } },
        },
    }
    o.calls = {}
    local counts = { calls = o.calls, counts = { [100] = 1, [101] = 2, [200] = 9 }, names = { [100] = "Rough Stone",
        [101] = "Coarse Stone" } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items(counts) }, function()
        openWindow()
        local text, section = run()
        -- recipe 1: alternative reagents are summed (1+2=3 of 4 -> short 1); slot 2 has 9 of 2; optional slot has 0 of 1
        local d1 = section.recipes[1].derived
        assert(d1.slots[1].owned == 3 and d1.slots[1].shortage == 1)
        assert(d1.slots[2].owned == 9 and d1.slots[2].shortage == 0)
        assert(d1.slots[3].required == false and d1.slots[3].shortage == 1)
        assert(d1.bagCrafts == 0, "optional slot must not limit the count; floor(3/4)=0, floor(9/2)=4 -> 0")
        has(text, "need 4 | short by 1 | Rough Stone (itemID 100) owned 1 / Coarse Stone (itemID 101) owned 2")
        has(text, "Reagent slot 3 [optional, type (raw)=2] need 1 | short by 1")
        has(text, "output itemID 9 x1-3")
        -- recipe 2: a currency reagent cannot be counted
        local d2 = section.recipes[2].derived
        assert(d2.bagCrafts == nil and d2.slots[1].owned == nil and d2.slots[1].shortage == nil)
        has(text, "currency ID 7 (quantity not read)")
        has(text, "shortage <not_collected>")
        has(text, "bags estimate: <not_collected: a required slot has an unread owned count")
        -- recipe 3: no slots at all is not "craftable 0"
        assert(section.recipes[3].derived.bagCrafts == nil)
        assert(section.recipes[3].derived.bagCraftsReason == "no required reagent slot")
        -- recipe 4: the required flag is missing -> unknown
        assert(section.recipes[4].derived.bagCrafts == nil)
        assert(string.find(section.recipes[4].derived.bagCraftsReason, "required flag", 1, true))
        has(text, "[requirement unknown")
        -- each item is counted once per report
        assert(count(o.calls, "GetItemCount") == 4)
    end)
end

Tests["collector.professions.unread_owned_count_is_not_zero"] = function()
    reset()
    local o = { ids = { 1 } }
    local item = { GetItemCount = function() end, GetItemNameByID = function() end }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = item }, function()
        openWindow()
        local text, section = run()
        local d = section.recipes[1].derived
        assert(d.slots[1].owned == nil and d.slots[1].shortage == nil and d.bagCrafts == nil)
        has(text, "owned <not_collected>")
        hasNot(text, "owned 0")
    end)
    local absent = { ids = { 1 } }
    WithGlobals({ C_TradeSkillUI = trade(absent), C_Item = false }, function()
        local text, section = run()
        assert(section.recipes[1].derived.bagCrafts == nil)
        has(text, "shortage <not_collected>")
    end)
end

Tests["collector.professions.many_slots_and_alternatives_are_capped"] = function()
    reset()
    local slots = {}
    for index = 1, 20 do
        slots[index] = { reagents = { { itemID = 10 + index } }, quantityRequired = 1, required = true, reagentType = 1 }
    end
    local many = {}
    for index = 1, 12 do many[index] = { itemID = 500 + index } end
    local o = { ids = { 1, 2 }, schematic = {
        [1] = { reagentSlotSchematics = slots },
        [2] = { reagentSlotSchematics = { { reagents = many, quantityRequired = 1, required = true, reagentType = 1 } } },
    } }
    o.calls = {}
    local counts = { calls = o.calls, counts = {} }
    for index = 1, 20 do counts.counts[10 + index] = 5 end
    for index = 1, 12 do counts.counts[500 + index] = 5 end
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items(counts) }, function()
        openWindow()
        local text, section = run()
        assert(#section.recipes[1].derived.slots == 12 and section.recipes[1].derived.slotsTruncated == true)
        assert(section.recipes[1].derived.bagCrafts == nil, "unread slots must not produce a craft count")
        has(text, "Reagent slots truncated at 12")
        local slot = section.recipes[2].derived.slots[1]
        assert(#slot.reagents == 8 and slot.reagentsTruncated == true and slot.owned == nil)
        has(text, "alternative reagents truncated")
    end)
end

Tests["collector.professions.recipe_info_nil_keeps_the_rest"] = function()
    reset()
    local o = { ids = { 1, 2 }, info = { [1] = false }, craftable = { [1] = 4, [2] = 1 } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local text, section = run()
        assert(section.recipes[1].info.status == "not_collected")
        has(text, "- [recipeID 1] Recipe info: <not_collected")
        has(text, "Craftable count: API 4")
        has(text, "- [recipeID 2] Recipe 2 |")
    end)
end

Tests["collector.professions.restricted_fields_are_tagged_not_leaked"] = function()
    reset()
    local o = { ids = { 1, 2 },
        info = { [1] = { name = FCE_SECRET, recipeID = 1, learned = true } },
        schematic = { [2] = { outputItemID = 9, reagentSlotSchematics = { { reagents = { { itemID = 200 } },
            quantityRequired = FCE_SECRET, required = true } } } },
        fn = { GetCraftableCount = function(id) if id == 2 then return FCE_SECRET end return 2 end },
    }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local text, section = run()
        has(text, "- [recipeID 1] Recipe info: <restricted")
        assert(section.recipes[1].info.status == "restricted")
        has(text, "Craftable count: API 2")
        has(text, "Craftable count: API <restricted")
        -- the secret schematic is unreadable as a whole: no partial derivation
        assert(section.recipes[2].schematic.status == "restricted" and section.recipes[2].derived == nil)
    end)
end

Tests["collector.professions.a_failing_recipe_does_not_remove_the_others"] = function()
    reset()
    local o = { ids = { 1, 2 }, fn = { GetRecipeSchematic = function(id)
        if id == 1 then error("blocked: crafting data") end
        return { reagentSlotSchematics = {} }
    end } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local text, section = run()
        has(text, "- [recipeID 1] Recipe 1")
        has(text, "- [recipeID 2] Recipe 2")
        assert(section.recipes[1].schematic.status == "error" and section.recipes[1].derived == nil)
        assert(section.recipes[2].derived ~= nil)
    end)
end

Tests["collector.professions.malformed_schematic_does_not_throw"] = function()
    reset()
    local o = { ids = { 1, 2, 3 }, schematic = {
        [1] = { reagentSlotSchematics = 5 },
        [2] = { reagentSlotSchematics = { 7, { reagents = 3, quantityRequired = 1, required = true } } },
        [3] = { reagentSlotSchematics = { { reagents = { 4, {} }, quantityRequired = 1, required = true } } },
    } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local text, section = run()
        has(text, "schematic has no reagentSlotSchematics table")
        has(text, "<error: unexpected slot shape>")
        has(text, "<error: malformed reagent>")
        assert(section.recipes[2].derived.slots[2].reagentsMissing == true)
        assert(section.recipes[1].derived.bagCrafts == nil and section.recipes[3].derived.bagCrafts == nil)
    end)
end

Tests["collector.professions.requirements_variants"] = function()
    reset()
    local o = { ids = { 1, 2, 3 }, fn = { GetRecipeRequirements = function(id)
        if id == 1 then return {} end
        if id == 2 then return end
        return 5
    end } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local text = run()
        has(text, "no requirements reported")
        has(text, "Requirements: <not_collected")
        has(text, "Requirements: <error: unexpected return type number>")
    end)
end

Tests["collector.professions.recipe_names_are_cleaned"] = function()
    reset()
    local o = { ids = { 1 }, info = { [1] = { name = "|cffff0000Red|r\nName", recipeID = 1 } } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local text = run()
        has(text, "Red Name")
        hasNot(text, "|cff")
    end)
end

Tests["collector.professions.section_survives_diag_export_and_tally"] = function()
    reset()
    local o = { ids = { 1, 2 }, craftable = { [1] = 1 } }
    WithGlobals({ C_TradeSkillUI = trade(o), C_Item = items() }, function()
        openWindow()
        local _, section = run()
        local counts = Addon:Tally(section)
        assert(counts.ok > 5)
        local text = Addon:Export({ sections = { professions = section } }, false)
        assert(string.find(text, "professions", 1, true) and string.find(text, "completeness", 1, true))
        -- the full report path
        local report = { schema = 2, sections = {}, build = Addon:Probe("GetBuildInfo") }
        for _, name in ipairs(Addon.order) do report.sections[name] = Addon:State("not_collected", "test") end
        report.sections.professions = section
        report.startedAt = Addon:Timestamp()
        local full = Addon:Report(report, false)
        assert(string.find(full, "## professions", 1, true))
        assert(string.find(full, "recipeID 1", 1, true))
    end)
end

Tests["collector.professions.registered_in_order_and_events"] = function()
    assert(type(Addon.collectors.professions) == "function" and type(Addon.formatters.professions) == "function")
    local found = false
    for _, name in ipairs(Addon.order) do found = found or name == "professions" end
    assert(found)
    assert(type(Addon.handlers.TRADE_SKILL_SHOW) == "table" and type(Addon.handlers.TRADE_SKILL_CLOSE) == "table")
    assert(type(Addon.handlers.TRADE_SKILL_LIST_UPDATE) == "table")
end

local function recipeWindows(o, fn)
    reset()
    Addon:InitializeSettings({ snapshots = {} }, {}, false)
    Addon:SetSectionOption("professions", "maxRecipes", 1)
    Addon:SetProfessionDetail("summary")
    o.api = trade(o)
    local globals = {
        C_TradeSkillUI = o.api,
        C_PetJournal = { GetNumPetSources = function() return 1 end },
        ProfessionsFrame = { CraftingPage = { RecipeList = { SearchBox = {
            HasText = function() return o.searchActive or false end,
        } } } },
        GetServerTime = function() return o.now or 123456 end,
    }
    for key, value in pairs(o.globals or {}) do globals[key] = value end
    WithGlobals(globals, fn)
end

local function learned()
    return Addon.collectors.professions(Addon).learnedRecipes
end

local function updateList()
    Addon.Dispatch(nil, "TRADE_SKILL_LIST_UPDATE")
end

Tests["collector.professions.learned_recipes_wait_for_local_readiness_and_survive_close_and_reload"] = function()
    local ready, changing = false, true
    local ids, info = {}, {}
    for i = 1, 215 do ids[i] = i end
    ids[216], ids[217] = 1, 999
    info[2] = { recipeID = 2, learned = false, name = "Unlearned" }
    local o = { ids = ids, info = info, outsideLine = { [999] = true }, fn = {
        IsTradeSkillReady = function() return ready end,
        IsDataSourceChanging = function() return changing end,
        GetShowUnlearned = function() return true end,
    } }
    recipeWindows(o, function()
        updateList() -- list updates also occur outside of a shown window
        assert(#o.calls == 0)
        openWindow()
        assert(learned().lastScan.result == "source_not_ready")
        ready = true
        updateList()
        assert(not Addon:Persisted("learnedRecipes"))
        changing = false
        updateList()
        local saved = assert(Addon:Persisted("learnedRecipes"))
        local entry = saved.data[164]
        assert(entry.professionID == 164 and entry.name == "Blacksmithing" and entry.capturedAt == 123456)
        assert(#entry.recipes == 214 and entry.recipes[2].id == 3 and entry.recipes[214].id == 215)
        assert(count(o.calls, "GetRecipeSchematic") == 0 and count(o.calls, "GetRecipeRequirements") == 0)
        assert(count(o.calls, "GetCraftableCount") == 0 and count(o.calls, "GetAllRecipeIDs") == 0)
        local _, live = run()
        assert(#live.recipes == 1 and #live.learnedRecipes.entries[1].recipes == 214)

        Addon.Dispatch(nil, "TRADE_SKILL_CLOSE")
        o.api.GetChildProfessionInfo = function() return { professionID = 0 } end
        o.api.GetBaseProfessionInfo = o.api.GetChildProfessionInfo
        updateList()
        local text, closed = run()
        assert(closed.window.verdict == "closed" and closed.recipes == nil)
        has(text, "Learned recipes (saved for this character)")
        has(text, "[stale snapshot captured ")
        has(text, "- [recipeID 215] Recipe 215")
        hasNot(text, "- [recipeID 2] ")
        hasNot(text, "- [recipeID 999] ")
        assert(Addon:Persisted("learnedRecipes") == saved)

        local persistedDB = Addon.db
        Addon.Dispatch(nil, "PLAYER_LOGOUT")
        reset()
        WithGlobals({ ForeverCharacterExportDB = persistedDB, C_TradeSkillUI = false }, function()
            Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
            local _, reopened = run()
            assert(reopened.window.verdict == "unknown" and reopened.state.status == "unsupported")
            assert(reopened.learnedRecipes.entries[1].recipes[1].id == 1)
            assert(reopened.learnedRecipes.coverage == "observational" and reopened.learnedRecipes.lastScan == nil)
        end)
    end)
    reset()
end

Tests["collector.professions.unsafe_refreshes_keep_previous_snapshot"] = function()
    local o = {}
    recipeWindows(o, function()
        openWindow()
        local before = assert(Addon:Persisted("learnedRecipes"))
        local function blocked(api, replacement, reason)
            local original = o.api[api]
            o.api[api] = replacement
            updateList()
            assert(learned().lastScan.result == reason, api)
            assert(Addon:Persisted("learnedRecipes") == before, api)
            o.api[api] = original
        end
        local function always(value) return function() return value end end
        for _, api in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember",
            "IsNPCCrafting" }) do
            blocked(api, always(true), "external_source")
        end
        blocked("IsTradeSkillLinked", always(FCE_SECRET), "unreadable_source")
        blocked("GetRecipeItemNameFilter", always("recipe"), "active_filter")
        blocked("GetOnlyShowMakeableRecipes", always(true), "active_filter")
        blocked("GetOnlyShowSkillUpRecipes", always(true), "active_filter")
        blocked("AnyRecipeCategoriesFiltered", always(true), "active_filter")
        blocked("AreAnyInventorySlotsFiltered", always(true), "active_filter")
        blocked("IsRecipeSourceTypeFiltered", always(true), "active_filter")
        blocked("GetShowLearned", always(false), "active_filter")
        blocked("GetOnlyShowFirstCraftRecipes", always(nil), "unreadable_filter")
        o.searchActive = true -- item-level search can leave the API name filter empty
        updateList()
        local duringSearch = learned().lastScan
        assert(duringSearch.result == "active_filter" and duringSearch.filter == "searchBox")
        assert(Addon:Persisted("learnedRecipes") == before)
        o.searchActive = false
        blocked("GetFilteredRecipeIDs", always({}), "empty_list")
        blocked("GetFilteredRecipeIDs", always({ [1] = 101, [3] = 102 }), "unreadable_list")
        blocked("IsRecipeInSkillLine", always(false), "no_matching_recipes")
        blocked("IsRecipeInSkillLine", always(nil), "unreadable_skill_line")
        blocked("GetRecipeInfo", function(id)
            if id == 101 then return { recipeID = id, learned = true, name = "Changed" } end
        end, "unreadable_recipe")
        blocked("GetRecipeInfo", always({ recipeID = 777, name = "Wrong recipe", learned = true }), "unreadable_recipe")
        blocked("GetBaseProfessionInfo", always({ professionID = 185, professionName = "Cooking" }),
            "unresolved_profession")

        Addon:SetSectionEnabled("professions", false)
        o.api.GetFilteredRecipeIDs = function() return { 103 } end
        updateList()
        local saved = assert(Addon:Persisted("learnedRecipes"))
        assert(saved ~= before and #saved.data[164].recipes == 3)
    end)
    reset()
end

Tests["collector.professions.base_and_child_refresh_one_entry_and_keep_ids_missing_from_subset"] = function()
    local o = {}
    recipeWindows(o, function()
        openWindow()
        local child = { professionID = 2437, professionName = "Classic",
            parentProfessionID = 164, parentProfessionName = "Blacksmithing" }
        o.api.GetChildProfessionInfo = function() return child end
        o.api.GetFilteredRecipeIDs = function() return { 101, 103 } end
        o.api.GetRecipeInfo = function(id)
            return { recipeID = id, learned = true, name = "Updated " .. id }
        end
        o.now = 123500
        updateList()
        local summary = learned()
        assert(#summary.entries == 1 and summary.confirmation == "client_learned")
        local entry = summary.entries[1]
        assert(entry.professionID == 164 and entry.name == "Blacksmithing" and entry.skillLineID == 2437)
        assert(entry.capturedAt == 123500 and entry.observedCount == 2 and entry.retainedCount == 1)
        assert(#entry.recipes == 3 and entry.recipes[1].name == "Updated 101" and entry.recipes[2].name == "Recipe 102")

        o.api.GetRecipeInfo = function(id)
            return { recipeID = id, learned = id ~= 101, name = "Updated " .. id }
        end
        Addon.Dispatch(nil, "NEW_RECIPE_LEARNED")
        entry = learned().entries[1]
        assert(#entry.recipes == 2 and entry.recipes[1].id == 102 and entry.recipes[2].id == 103)
        o.api.GetFilteredRecipeIDs = function() return { 101 } end
        updateList()
        summary = learned()
        assert(summary.lastScan.result == "no_learned_observed" and summary.lastScan.observedCount == 0)
        assert(#summary.entries[1].recipes == 2)
    end)
    reset()
end

Tests["collector.professions.camelot_craft_tabs_identify_expected_secondary_professions"] = function()
    local selected = { professionID = 185, professionName = "Cooking" }
    local tabs = {
        [1] = { name = "First Aid", id = 129 },
        [2] = { name = "Fishing", id = 356 },
        [3] = { name = "Cooking", id = 185 },
    }
    local firstAid = 1
    local o = { fn = {
        GetChildProfessionInfo = function() return selected end,
        GetBaseProfessionInfo = function() return selected end,
        GetFilteredRecipeIDs = function() return { selected.professionID + 500 } end,
        CanTradeSkillShowCraftingUI = function(spellID) return spellID ~= 502 end,
    }, globals = {
        GetProfessions = function() return nil, nil, firstAid, 2, 3 end, -- Camelot secondary return positions
        GetProfessionInfo = function(index)
            return tabs[index].name, 1, 1, 75, 1, index - 1, tabs[index].id
        end,
        C_SpellBook = { GetSpellBookItemInfo = function(index, bank)
            assert(bank == 0 and tabs[index])
            return { spellID = 500 + index }
        end },
        Enum = { SpellBookSpellBank = { Player = 0 } },
    } }
    recipeWindows(o, function()
        openWindow()
        local text, section = run()
        local summary = section.learnedRecipes
        assert(summary.expectedCoverage == "confirmed" and #summary.expected == 2)
        assert(summary.expected[1].name == "First Aid" and summary.expected[1].capture == "missing")
        assert(summary.expected[2].name == "Cooking" and summary.expected[2].capture == "captured")
        has(text, "Craftable profession slot check: confirmed "
            .. "(checks which professions have crafting windows, not recipe completeness)")
        hasNot(text, "Crafting window coverage:")
        has(text, "First Aid (professionID 129): <not_collected")
        hasNot(text, "Fishing")

        selected = { professionID = 129, professionName = "First Aid" }
        openWindow() -- switching directly to a different profession
        summary = learned()
        assert(#summary.entries == 2 and summary.expected[1].capture == "captured")
        assert(summary.entries[1].recipes[1].id == 629 and summary.entries[2].recipes[1].id == 685)

        o.api.CanTradeSkillShowCraftingUI = function() return nil end
        local partialText, partialSection = run()
        summary = partialSection.learnedRecipes
        assert(summary.expectedCoverage == "partial" and #summary.expected == 0 and #summary.entries == 2)
        has(partialText, "Craftable profession slot check: partial "
            .. "(checks which professions have crafting windows, not recipe completeness)")

        -- Losing the crafting window is not losing the profession; losing its slot is.
        o.api.CanTradeSkillShowCraftingUI = function() return false end
        hasNot((run()), "NOT a current profession")
        firstAid = nil
        local dropped = run()
        has(dropped:match("[^\n]*First Aid %(professionID 129%)[^\n]*"), "| NOT a current profession of this character")
        hasNot(dropped:match("[^\n]*Cooking %(professionID 185%)[^\n]*"), "NOT a current profession")
        -- An unreadable slot could be the missing profession.
        tabs[2].id = nil
        hasNot((run()), "NOT a current profession")
    end)
    reset()
end

Tests["collector.professions.numeric_search_preserves_native_cross_profession_results"] = function()
    local o = { searchActive = true, outsideLine = { [102] = true } }
    recipeWindows(o, function()
        openWindow()
        assert(not Addon:Persisted("learnedRecipes"))
        local _, section = run()
        assert(section.list.mode == "not_applied" and section.list.eligible == 2 and section.list.excluded == 0)
        assert(section.learnedRecipes.lastScan.filter == "searchBox")
    end)
    reset()
end

Tests["collector.professions.false_only_removes_observed_id_and_retained_date_is_not_refreshed"] = function()
    local o = { now = 100 }
    recipeWindows(o, function()
        Addon:SetSectionEnabled("professions", false)
        openWindow()
        o.now = 200
        o.api.GetFilteredRecipeIDs = function() return { 101 } end
        o.api.GetRecipeInfo = function(id) return { recipeID = id, learned = false } end
        updateList()
        local entry = Addon:Persisted("learnedRecipes").data[164]
        assert(entry.capturedAt == 200 and entry.observedCount == 0 and #entry.recipes == 1)
        assert(entry.recipes[1].id == 102 and entry.recipes[1].retained and entry.recipes[1].observedAt == 100)
        local text = run()
        has(text, "Recipe 102 | earlier observation | last observed: " .. Addon:Date(100))
    end)
    reset()
end

Tests["collector.professions.burst_scans_latest_state_without_reading_closed_windows"] = function()
    local timers = {}
    local o = { now = 100, globals = { C_Timer = { After = function(_, f) timers[#timers + 1] = f end } } }
    recipeWindows(o, function()
        openWindow()
        local first = Addon:Persisted("learnedRecipes")
        for _ = 1, 40 do
            openWindow()
            updateList()
        end
        assert(#timers == 1 and count(o.calls, "GetFilteredRecipeIDs") == 1)
        assert(Addon:Persisted("learnedRecipes") == first)
        o.now = 101
        o.api.GetFilteredRecipeIDs = function() return { 103 } end
        table.remove(timers, 1)()
        local entry = Addon:Persisted("learnedRecipes").data[164]
        assert(entry.capturedAt == 101 and #entry.recipes == 3 and entry.recipes[3].observedAt == 101)
        updateList()
        Addon.Dispatch(nil, "TRADE_SKILL_CLOSE")
        local calls = #o.calls
        for _, cb in ipairs(timers) do cb() end
        updateList()
        assert(#o.calls == calls)
    end)
    reset()
end

Tests["collector.professions.direct_profession_switch_captures_before_close_despite_queued_old_updates"] = function()
    local timers, line = {}, { professionID = 164, professionName = "Blacksmithing" }
    local o = { fn = {
        GetChildProfessionInfo = function() return line end,
        GetBaseProfessionInfo = function() return line end,
        GetFilteredRecipeIDs = function() return { line.professionID + 1 } end,
    }, globals = { C_Timer = { After = function(_, f) timers[#timers + 1] = f end } } }
    recipeWindows(o, function()
        openWindow()
        updateList()
        line = { professionID = 185, professionName = "Cooking" }
        openWindow()
        Addon.Dispatch(nil, "TRADE_SKILL_CLOSE")
        for _, cb in ipairs(timers) do cb() end
        local saved = Addon:Persisted("learnedRecipes").data
        assert(saved[164].recipes[1].id == 165 and saved[185].recipes[1].id == 186)
    end)
    reset()
end
