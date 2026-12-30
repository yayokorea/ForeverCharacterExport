-- Mocked contract tests for the account export written on PLAYER_LOGOUT (GitHub issue 1; not a WoW runtime).
-- Whether a real client drops the data below is unverified: these tests fix what the report may claim if it does.
-- Worn equipment has its own logout tests in equipment.lua.
local Addon = AddonUnderTest

local GUID = "Player-1-A"
local SAVED = { "db", "accountDB", "lastReport", "handlerErrors", "equipmentCapture", "equipmentChanged", "bagCapture",
    "outOfWorld", "logoutSavedAt", "bankOpen", "bankSnapshotNote", "bankSession", "bankDirty", "tradeSkillWindow" }

local function link(id, name)
    return "|cffffffff|Hitem:" .. id .. "::::::::80:::::|h[" .. name .. "]|h|r"
end

-- state.live = false models a client that has dropped the character: sizes and counts are 0, lookups are nil.
-- state.containers = true keeps the containers readable even then.
local function world(fn)
    local state = { now = 100, live = true, timers = {}, combat = false }
    local function containers() return state.live or state.containers end
    state.bags = {
        [0] = { size = 16, items = { [1] = { id = 159, name = "Spring Water", count = 5 } } },
        [1] = { size = 0 }, [2] = { size = 0 }, [3] = { size = 0 }, [4] = { size = 0 }, [5] = { size = 0 },
        [-1] = { size = 0 },
        [6] = { size = 28, items = { [1] = { id = 2589, name = "Linen Cloth", count = 60 } } }, -- bank tab
    }
    local function item(bagID, slot)
        local bag = containers() and state.bags[bagID]
        return bag and bag.items and bag.items[slot]
    end
    local env = {
        Enum = {
            BagIndex = { Keyring = -1, Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5 },
            ItemClass = { Consumable = 0, Projectile = 6 },
            BankType = { Character = 0, Guild = 1, Account = 2 },
            PlayerInteractionType = { Banker = 8, GuildBanker = 10, CharacterBanker = 67, AccountBanker = 68 },
            SpellBookSpellBank = { Player = 0, Pet = 1 },
        },
        C_Container = {
            GetContainerNumSlots = function(id)
                if not containers() then return 0 end
                return state.bags[id] and state.bags[id].size
            end,
            GetContainerNumFreeSlots = function(id)
                local bag = containers() and state.bags[id]
                if not bag then return 0, 0 end
                local used = 0
                for _ in pairs(bag.items or {}) do used = used + 1 end
                return bag.size - used, 0
            end,
            GetBagName = function() end,
            HasContainerItem = function(id, slot) return item(id, slot) ~= nil end,
            GetContainerItemInfo = function(id, slot)
                local found = item(id, slot)
                if not found then return end
                return { iconFileID = 1, stackCount = found.count, isLocked = false, quality = 1, isReadable = false,
                    hasLoot = false, hyperlink = link(found.id, found.name), isFiltered = false, hasNoValue = false,
                    itemID = found.id, isBound = false, itemName = found.name }
            end,
        },
        C_Item = {
            GetItemInfoInstant = function(id) return id, "Consumable", "Drink", "", 1, 0, 0 end,
            GetItemInfo = function() return "Item", nil, 1, 1, 1, "", "", 20, "", 1, 0, 0, 0, 0 end,
            GetItemStats = function() return {} end,
        },
        C_TooltipInfo = { GetBagItem = function(id, slot)
            local found = item(id, slot)
            if found and not state.tooltipsLoading then return { lines = { { type = 0, leftText = found.name }, { type = 0, leftText = "Sip" } } } end
        end },
        C_Bank = {
            CanViewBank = function(kind) return kind == 0 end,
            FetchPurchasedBankTabData = function(kind)
                return state.live and kind == 0 and { { ID = 6, bankType = 0, name = "Bank" } } or {}
            end,
        },
        C_UnitAuras = { GetAuraDataByIndex = function(unit, index, filter)
            if state.live and unit == "player" and filter == "HELPFUL" and index == 1 then
                return { name = "Arcane Intellect", spellId = 1459, duration = 0, expirationTime = 0 }
            end
        end },
        C_QuestLog = {
            GetNumQuestLogEntries = function() return 0, 0 end,
            GetAllCompletedQuestIDs = function() return {} end,
        },
        C_CurrencyInfo = { GetCurrencyListSize = function() return 0 end },
        C_PaperDollInfo = {
            GetInventorySlotInfo = function(name) return name == "HeadSlot" and 1 or #name, 134400, false end,
        },
        GetInventoryItemID = function(_, slot) return state.live and slot == 1 and not state.naked and 100 or nil end,
        GetInventoryItemLink = function(_, slot)
            return state.live and slot == 1 and not state.naked and link(100, "Cloth Hat") or nil
        end,
        GetInventoryItemTexture = function(_, slot) return state.live and slot == 1 and not state.naked and 7 or nil end,
        GetProfessions = function() return 1 end,
        GetProfessionInfo = function() return "Cooking", nil, 10, 75, 1, 0, 185 end,
        C_SpellBook = { GetSpellBookItemInfo = function() return { spellID = 2550 } end },
        C_TradeSkillUI = { CanTradeSkillShowCraftingUI = function() return true end },
        GetServerTime = function() return state.now end,
        GetTime = function() return 1000 end,
        InCombatLockdown = function() return state.combat end,
        UnitExists = function() return false end,
        UnitGUID = function() return GUID end,
        UnitName = function() return "Mage" end,
        C_Timer = { After = function(delay, callback)
            state.timers[#state.timers + 1] = { delay = delay, callback = callback }
        end },
    }
    function state.frames()
        local rounds = 0
        while #state.timers > 0 do
            rounds = rounds + 1
            assert(rounds < 20, "capture retries must be bounded")
            local due = state.timers
            state.timers = {}
            for _, timer in ipairs(due) do timer.callback() end
        end
    end
    -- /reload keeps the data readable; a normal logout may not. No frame runs after either.
    function state.logout(live)
        Addon.Dispatch(nil, "PLAYER_LEAVING_WORLD")
        state.live, state.now = live, 160
        Addon.Dispatch(nil, "PLAYER_LOGOUT")
        assert(not Addon.accountDB.characterSnapshotAttempts, "the export itself must not fail")
        return Addon.accountDB.characterSnapshots[GUID].report
    end
    local kept = {}
    for _, key in ipairs(SAVED) do kept[key], Addon[key] = Addon[key], nil end
    Addon.handlerErrors = {}
    local ok, err = pcall(WithGlobals, env, function()
        Addon:InitializeSettings({ snapshots = {}, minimap = {}, window = {}, ui = {} }, {}, false)
        Addon:SetAutoSaveEnabled(true)
        fn(state)
        assert(#Addon.handlerErrors == 0, Addon.handlerErrors[1])
        state.live = true
        state.frames() -- never leave a pending flag behind for the next test
    end)
    for _, key in ipairs(SAVED) do Addon[key] = kept[key] end
    if not ok then error(err, 0) end
end

local function has(text, needle)
    assert(string.find(text, needle, 1, true), "missing '" .. needle .. "' in:\n" .. text)
end
local function hasNot(text, needle)
    assert(not string.find(text, needle, 1, true), "unexpected '" .. needle .. "' in:\n" .. text)
end
-- The body of one report section, so a match cannot come from elsewhere.
local function part(text, name)
    local start = assert(string.find(text, "\n## " .. name .. "[\n ]"), "no section " .. name)
    return text:sub(start, (string.find(text, "\n## ", start + 4, true) or 0) - 1)
end

local NOTE = "# NOTE: written while logging out, after the game had already dropped this character's data."
local WITHDRAWN = "read while logging out, after the client dropped character data; not proof of none"

Tests["logout.bags_keep_the_last_capture_from_play"] = function()
    world(function(state)
        state.frames()
        local text = state.logout(false)
        has(text, NOTE)
        local bags = part(text, "bags")
        has(bags, "## bags  [Saved (1m)]")
        has(bags, "Bags: [stale snapshot captured " .. Addon:Date(100) .. ", 60s ago; not a live read]")
        has(bags, "slots: 15 free / 16 total")
        has(bags, "[1] Spring Water (159) x5")
        has(bags, "      Sip") -- Full detail survives as well
    end)
end

Tests["logout.reload_reads_live_data_and_keeps_confirmed_emptiness"] = function()
    world(function(state)
        state.frames()
        state.bags[0].items[1].count = 4 -- changed after the capture
        local text = state.logout(true)
        hasNot(text, NOTE)
        hasNot(text, WITHDRAWN)
        has(part(text, "bags"), "[1] Spring Water (159) x4")
        hasNot(part(text, "bags"), "[stale")
        has(part(text, "auras"), "Arcane Intellect (1459)")
        has(part(text, "auras"), "### Player debuffs (HARMFUL): <empty: ")
        has(part(text, "currency"), "currency list: <empty: ")
        has(part(text, "professions"), "Craftable profession slot check: confirmed")
    end)
end

Tests["logout.cleared_character_is_not_reported_as_confirmed_empty"] = function()
    world(function(state)
        state.frames()
        local text = state.logout(false)
        for _, name in ipairs({ "auras", "quests", "currency", "pet", "actionbars" }) do
            has(part(text, name), WITHDRAWN)
            hasNot(part(text, name), "<empty")
        end
        has(part(text, "professions"), "Craftable profession slot check: unavailable")
    end)
end

Tests["logout.bags_without_a_capture_are_not_collected"] = function()
    world(function(state)
        state.frames()
        Addon.bagCapture = nil
        local bags = part(state.logout(false), "bags")
        has(bags, "<not_collected: no bag contents readable at logout and no capture from this session>")
        hasNot(bags, "free /")
    end)
end

Tests["logout.empty_bags_stay_empty"] = function()
    for _, live in ipairs({ true, false }) do
        world(function(state)
            state.bags[0].items = {}
            state.frames()
            local bags = part(state.logout(live), "bags")
            has(bags, "slots: 16 free / 16 total")
            hasNot(bags, "Spring Water")
            assert((string.find(bags, "[stale", 1, true) == nil) == live)
        end)
    end
end

Tests["logout.either_missing_gear_or_missing_bags_reveals_a_cleared_character"] = function()
    -- Gear gone, bags still readable: the live bags are used, everything else is marked.
    world(function(state)
        state.containers = true
        state.frames()
        state.bags[0].items[1].count = 4
        local text = state.logout(false)
        has(text, NOTE)
        has(part(text, "bags"), "Spring Water (159) x4")
        hasNot(part(text, "bags"), "[stale")
        has(part(text, "auras"), WITHDRAWN)
    end)
    -- Wearing nothing is no evidence of a cleared character while the bags still answer.
    world(function(state)
        state.containers, state.naked = true, true
        Addon.Dispatch(nil, "PLAYER_EQUIPMENT_CHANGED", 1, true)
        state.frames()
        local text = state.logout(false)
        hasNot(text, NOTE)
        has(part(text, "currency"), "<empty: ")
    end)
end

Tests["logout.open_bank_snapshot_survives_the_teardown"] = function()
    world(function(state)
        Addon.Dispatch(nil, "BANKFRAME_OPENED")
        state.frames()
        Addon.Dispatch(nil, "PLAYER_LEAVING_WORLD")
        state.live = false
        for _, event in ipairs({ "BANK_TABS_CHANGED", "BAG_UPDATE", "BAG_UPDATE_DELAYED" }) do
            Addon.Dispatch(nil, event, 6)
        end
        state.frames()
        local entry = Addon:Persisted("bank")
        assert(entry.capturedAt == 100, "teardown reads must not replace the stored bank")
        local bank = part(state.logout(false), "bank")
        has(bank, "bank: [stale snapshot captured " .. Addon:Date(100))
        has(bank, "Linen Cloth (2589) x60")
        hasNot(bank, "bank is OPEN now")
    end)
end

Tests["logout.snapshots_are_frozen_while_out_of_the_world"] = function()
    world(function()
        assert(Addon:Persist("k", { 1 }))
        Addon.Dispatch(nil, "PLAYER_LEAVING_WORLD")
        local saved, reason = Addon:Persist("k", { 2 })
        assert(saved == false and reason == "character is leaving the world")
        assert(Addon:Persisted("k").data[1] == 1)
        Addon.Dispatch(nil, "PLAYER_ENTERING_WORLD", false, false) -- a loading screen ends the same way
        assert(Addon:Persist("k", { 2 }) and Addon:Persisted("k").data[1] == 2)
    end)
end

Tests["logout.bag_captures_are_throttled_and_only_run_with_account_export"] = function()
    world(function(state)
        state.frames()
        for _ = 1, 5 do Addon.Dispatch(nil, "BAG_UPDATE_DELAYED") end
        assert(#state.timers == 1 and state.timers[1].delay == 2, "looting shares one capture")
        state.now = 110
        state.frames()
        assert(Addon.bagCapture.savedAt == 110)
        state.combat = true
        Addon.Dispatch(nil, "BAG_UPDATE_DELAYED")
        assert(#state.timers == 1 and state.timers[1].delay == 10, "combat defers the scan")
        state.frames()
        state.combat, state.now = false, 120
        Addon.Dispatch(nil, "PLAYER_CAMPING")
        assert(#state.timers == 1 and state.timers[1].delay == 0, "the countdown refreshes everything at once")
        state.frames()
        assert(Addon.bagCapture.savedAt == 120 and Addon.equipmentCapture.savedAt == 120)
        Addon:SetAutoSaveEnabled(false)
        Addon.Dispatch(nil, "BAG_UPDATE_DELAYED")
        Addon.Dispatch(nil, "PLAYER_ENTERING_WORLD", false, false)
        assert(#state.timers == 0)
    end)
end

Tests["logout.bag_capture_waits_for_loading_tooltips_a_bounded_number_of_times"] = function()
    world(function(state)
        state.tooltipsLoading = true
        local delays = {}
        for _ = 1, 10 do
            if #state.timers == 0 then break end
            local due = state.timers
            state.timers = {}
            for _, timer in ipairs(due) do
                delays[#delays + 1] = timer.delay
                timer.callback()
            end
        end
        assert(table.concat(delays, ",") == "0.5,2,5,15", table.concat(delays, ","))
        state.tooltipsLoading = nil
        has(part(state.logout(false), "bags"), "Spring Water (159) x5") -- contents are kept even without tooltips
    end)
end

Tests["logout.withdrawal_keeps_snapshots_information_and_non_empty_values"] = function()
    local function section()
        local node = { state = { status = "empty", reason = "none" }, note = { status = "empty", info = true },
            gold = { status = "ok", values = { 5, n = 1 } } }
        node.loop = node
        return node
    end
    local live = section()
    Addon:WithdrawEmpty("auras", live)
    assert(live.state.status == "not_collected" and live.state.reason == "none; " .. WITHDRAWN)
    assert(live.note.status == "empty" and live.gold.status == "ok" and live.gold.values[1] == 5)
    for _, name in ipairs({ "bank", "flightpaths", "professions" }) do
        local kept = section()
        Addon:WithdrawEmpty(name, kept)
        assert(kept.state.status == "empty", name)
    end
    local captured = section()
    captured.savedAt = 100
    Addon:WithdrawEmpty("bags", captured)
    assert(captured.state.status == "empty")
end

-- A leveling character whose XP is dropped with the rest of the character on a normal logout.
local function leveling(fn)
    world(function(state)
        state.level = 24
        WithGlobals({
            UnitLevel = function() return state.level end,
            UnitXP = function() return state.live and 500 or 0 end,
            UnitXPMax = function() return state.live and state.level < 60 and 20000 or 0 end,
            GetMaxPlayerLevel = function() return 60 end,
        }, function()
            function state.leave(live, now)
                Addon.Dispatch(nil, "PLAYER_LEAVING_WORLD")
                state.live, state.now = live, now
                Addon.Dispatch(nil, "PLAYER_LOGOUT")
                local attempts = Addon.accountDB.characterSnapshotAttempts
                return (Addon.accountDB.characterSnapshots or {})[GUID], attempts and attempts[GUID]
            end
            state.frames()
            state.now = 150
            fn(state)
        end)
    end)
end

local REQUESTS = {
    Logout = function() Logout() end,
    Quit = function() Quit() end,
    PLAYER_CAMPING = function() Addon.Dispatch(nil, "PLAYER_CAMPING") end,
    PLAYER_QUITING = function() Addon.Dispatch(nil, "PLAYER_QUITING") end,
}

Tests["logout.request_saves_the_live_character_before_the_client_drops_it"] = function()
    for request, run in pairs(REQUESTS) do
        for _, level in ipairs({ 24, 60 }) do
            leveling(function(state)
                state.level = level
                run()
                local saved, attempt = state.leave(false, 170)
                assert(saved and saved.capturedAt == 150 and not attempt, request .. " did not save at level " .. level)
                hasNot(saved.report, NOTE)
                hasNot(saved.report, WITHDRAWN)
                has(part(saved.report, "character"), level < 60 and "xp: 500 / 20000" or "xp: 500 / 0")
                has(part(saved.report, "auras"), "Arcane Intellect (1459)")
                has(part(saved.report, "bags"), "Spring Water (159) x5")
            end)
        end
    end
end

Tests["logout.readable_data_still_replaces_the_requested_save"] = function()
    leveling(function(state)
        Logout()
        local saved, attempt = state.leave(true, 170)
        assert(saved.capturedAt == 170 and not attempt)
    end)
end

Tests["logout.cancelled_request_does_not_hide_a_later_failure"] = function()
    leveling(function(state)
        Logout()
        local saved, attempt = state.leave(false, 400)
        assert(saved.capturedAt == 150, "the last good report stays")
        assert(attempt.capturedAt == 400 and attempt.status == "error")
    end)
end

Tests["logout.request_is_saved_once_and_only_when_allowed"] = function()
    leveling(function(state)
        local snapshots = function() return Addon.accountDB.characterSnapshots end
        state.combat = true
        Logout() -- the client refuses to log out in combat
        assert(not snapshots())
        state.combat = false
        Addon:SetAutoSaveEnabled(false)
        Logout()
        assert(not snapshots(), "account export is opt-in")
        Addon:SetAutoSaveEnabled(true)
        Logout()
        local saved = snapshots()[GUID]
        state.now = 151
        Addon.Dispatch(nil, "PLAYER_CAMPING")
        assert(snapshots()[GUID] == saved, "the countdown follows the same request")
        state.now = 180
        Logout()
        assert(snapshots()[GUID].capturedAt == 180, "a new request saves again")
    end)
end
