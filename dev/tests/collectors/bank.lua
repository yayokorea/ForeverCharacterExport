-- Mocked contract tests for the bank collector and its event snapshots (not a WoW runtime).
local Addon = AddonUnderTest

local ARROW = 2515
local ARROW_NAME = "뾰족한 화살"

local function link(id, name)
    return "|cffffffff|Hitem:" .. id .. "::::::::80:::::|h[" .. name .. "]|h|r"
end

-- layout[containerID] = { size, items = { [slot] = {id, name, count, quality} } }
local function mockContainer(layout)
    local C = {}
    function C.GetContainerNumSlots(id)
        local bag = layout[id]
        if bag then return bag.size end
    end
    function C.GetContainerNumFreeSlots(id)
        local bag = layout[id]
        if not bag then return end
        local used = 0
        for _ in pairs(bag.items or {}) do used = used + 1 end
        return bag.size - used, 0
    end
    function C.GetBagName(id)
        return layout[id] and layout[id].name or nil
    end
    function C.HasContainerItem(id, slot)
        local bag = layout[id]
        return bag ~= nil and bag.items ~= nil and bag.items[slot] ~= nil
    end
    function C.GetContainerItemInfo(id, slot)
        local item = layout[id] and layout[id].items and layout[id].items[slot]
        if not item then return end
        return {
            iconFileID = 1, stackCount = item.count, isLocked = false, quality = item.quality, isReadable = false,
            hasLoot = false, hyperlink = item.hyperlink or link(item.id, item.name), isFiltered = false, hasNoValue = false,
            itemID = item.id, isBound = false, itemName = item.name,
        }
    end
    return C
end

local function bankLayout()
    return {
        [6] = { size = 28, name = "Bank", items = {
            [1] = { id = ARROW, name = ARROW_NAME, count = 1000, quality = 1 },
            [4] = { id = 2589, name = "Linen Cloth", count = 60, quality = 1 },
        } },
        [7] = { size = 14, name = "Bank Bag 2", items = {
            [3] = { id = 4306, name = "Silk Cloth", count = 20, quality = 1 },
        } },
        [15] = { size = 98, name = "Warband Tab 1", items = {
            [1] = { id = 6948, name = "Hearthstone", count = 1, quality = 1 },
        } },
    }
end

local function mockBank(overrides)
    local bank = {
        CanViewBank = function(bankType) return bankType == 0 or bankType == 2 end,
        FetchPurchasedBankTabData = function(bankType)
            if bankType == 0 then
                return { { ID = 6, bankType = 0, name = "Bank" }, { ID = 7, bankType = 0, name = "Bag 2" } }
            end
            return { { ID = 15, bankType = 2, name = "Warband 1" } }
        end,
    }
    for key, fn in pairs(overrides or {}) do bank[key] = fn end
    return bank
end

local function mockEnum()
    return {
        BankType = { Character = 0, Guild = 1, Account = 2 },
        PlayerInteractionType = { Banker = 8, GuildBanker = 10, CharacterBanker = 67, AccountBanker = 68 },
    }
end

-- Runs fn with a fresh SavedVariables table and bank state; restores the shared addon table afterwards.
local function withBank(layout, extra, fn)
    local saved = { Addon.db, Addon.bankOpen, Addon.bankSnapshotNote, Addon.bankSession, Addon.bankDirty }
    local detail, full = Addon.IsDetailFull, true
    Addon.IsDetailFull = function(self, name)
        if name == "bank" then return full end
        return detail(self, name)
    end
    Addon.db = { snapshots = {} }
    Addon.bankOpen, Addon.bankSnapshotNote, Addon.bankSession, Addon.bankDirty = nil, nil, nil, nil
    local globals = { Enum = mockEnum(), C_Container = mockContainer(layout), C_Bank = mockBank() }
    for key, value in pairs(extra or {}) do
        if value == false then globals[key] = nil else globals[key] = value end
    end
    local ok, err = pcall(WithGlobals, globals, function()
        fn(function(value) full = value end)
    end)
    Addon.db, Addon.bankOpen, Addon.bankSnapshotNote, Addon.bankSession = saved[1], saved[2], saved[3], saved[4]
    Addon.bankDirty = saved[5]
    Addon.IsDetailFull = detail
    if not ok then error(err, 0) end
end

local function report()
    local section = Addon.collectors.bank(Addon)
    local out = Addon:NewWriter()
    Addon.formatters.bank(Addon, section, out)
    return section, out:Output()
end

local function fire(event, ...)
    Addon.Dispatch(nil, event, ...)
end

local function has(text, needle)
    if not string.find(text, needle, 1, true) then
        error("missing: " .. needle .. "\n--- output ---\n" .. text, 0)
    end
end

local function hasNot(text, needle)
    if string.find(text, needle, 1, true) then
        error("unexpected: " .. needle .. "\n--- output ---\n" .. text, 0)
    end
end

Tests["collector.bank.no_snapshot_says_open_the_bank"] = function()
    withBank(bankLayout(), nil, function()
        local section, text = report()
        has(text, "bank: <not_collected: no snapshot stored yet; open the bank once>")
        assert(section.snapshotState.status == "not_collected")
        assert(section.open == false)
        local _, problems = Addon:Tally(section)
        assert(#problems == 1, "the missing snapshot must be counted as an unread value")
    end)
end

Tests["collector.bank.caches_tooltips_that_become_ready_after_opening"] = function()
    local ready, queued, calls = false, nil, 0
    local apis = {
        C_Timer = { After = function(_, callback) assert(not queued) queued = callback end },
        C_TooltipInfo = { GetBagItem = function(bag, slot)
            calls = calls + 1
            if bag == 6 and slot == 1 then
                return { dataInstanceID = 701, lines = { {
                    leftText = ready and "Cached bank tooltip" or "",
                    rightText = ready and "Right column" or "",
                } } }
            end
            return { lines = { { leftText = "Other tooltip" } } }
        end },
    }
    withBank(bankLayout(), apis, function(setFull)
        setFull(false)
        fire("BANKFRAME_OPENED")
        local item = Addon:Persisted("bank").data.types[1].tabs[1].items[1]
        assert(item.details.tooltip.status == "not_collected")
        fire("GET_ITEM_INFO_RECEIVED", ARROW + 1, true)
        assert(not queued)
        fire("GET_ITEM_INFO_RECEIVED", ARROW, true)
        fire("GET_ITEM_INFO_RECEIVED", ARROW, true)
        ready = true
        queued()
        fire("BANKFRAME_CLOSED")
        local before = calls
        setFull(true)
        local _, text = report()
        has(text, "bank: [stale snapshot captured")
        has(text, "Cached bank tooltip | Right column")
        assert(calls == before, "closed bank uses the saved tooltip")
    end)
end

Tests["collector.bank.pending_detail_keeps_fresh_inventory_and_separately_dates_history"] = function()
    local now, instance, queued, reads = 100, "Old instance detail", nil, 0
    local layout = bankLayout()
    withBank(layout, {
        GetServerTime = function() return now end,
        ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end },
        C_Item = { GetItemGUID = function(location)
            if location.bag == 6 and location.slot == 1 then return "Item-0-ABC" end
        end },
        C_TooltipInfo = {
            GetBagItem = function(bag, slot)
                reads = reads + 1
                if bag == 6 and slot == 1 then
                    return { dataInstanceID = 701, lines = { { leftText = instance or "" } } }
                end
                return { lines = { { leftText = "Other tooltip" } } }
            end,
            GetHyperlink = function() return { lines = { { leftText = "Generic link tooltip" } } } end,
        },
        C_Timer = { After = function(_, cb) queued = cb end },
    }, function()
        fire("BANKFRAME_OPENED")
        local old = Addon:Persisted("bank")
        assert(old.capturedAt == 100)
        fire("BANKFRAME_CLOSED")

        now, instance = 200, nil
        layout[6].items[4] = nil
        layout[7].items[3].count = 5
        fire("BANKFRAME_OPENED")
        local new = Addon:Persisted("bank")
        assert(new ~= old and new.capturedAt == 200)
        local _, live = report()
        has(live, "Generic link tooltip")
        has(live, "Silk Cloth (4306) x5")
        hasNot(live, "Old instance detail")
        fire("GET_ITEM_INFO_RECEIVED", ARROW, true)
        local pending = assert(queued)
        fire("BANKFRAME_CLOSED")

        now = 300
        fire("BANKFRAME_OPENED")
        local before = reads
        pending()
        assert(reads == before, "previous bank session callback must not read the reopened bank")
        fire("BANKFRAME_CLOSED")
        local _, stale = report()
        has(stale, "stale snapshot captured")
        has(stale, "Old instance detail")
        has(stale, "Earlier observation for bag 6 slot 1: [stale snapshot captured " .. Addon:Date(100))
        has(stale, "not current inventory")
        has(stale, "Silk Cloth (4306) x5")
        hasNot(stale, "Linen Cloth")

        now, instance = 400, "Fresh instance detail"
        fire("BANKFRAME_OPENED")
        fire("BANKFRAME_CLOSED")
        local updated, text = report()
        assert(updated.snapshot.capturedAt == 400)
        has(text, "Fresh instance detail")
        has(text, "Silk Cloth (4306) x5")
        hasNot(text, "Old instance detail")
    end)
end

Tests["collector.bank.pending_new_variant_and_removed_slots_do_not_inherit_old_details"] = function()
    local layout, ready = bankLayout(), true
    withBank(layout, { C_TooltipInfo = { GetBagItem = function(bag)
        if ready and bag == 6 then return { lines = { { leftText = "Old slot tooltip" } } } end
    end } }, function()
        fire("BANKFRAME_OPENED")
        local old = Addon:Persisted("bank")
        ready = false
        -- Same slot and numeric ID but a different exact link; the other previously known item is removed.
        layout[6].items[1].hyperlink = "|cffffffff|Hitem:" .. ARROW .. ":1:::::::80:::::|h[" .. ARROW_NAME .. "]|h|r"
        layout[6].items[4] = nil
        fire("BAG_UPDATE", 6)
        fire("BAG_UPDATE_DELAYED")
        fire("BANKFRAME_CLOSED")
        assert(Addon:Persisted("bank") ~= old)
        local section, text = report()
        local row = section.snapshot.data.types[1].tabs[1].items[1]
        assert(row.link == layout[6].items[1].hyperlink and row.details.tooltip.status == "not_collected")
        hasNot(text, "Old slot tooltip")
        hasNot(text, "Linen Cloth")
    end)
end

Tests["collector.bank.same_link_with_different_or_missing_guid_does_not_inherit_instance_tooltip"] = function()
    local layout = bankLayout()
    for _, changedGuid in ipairs({ "Item-0-OTHER", false }) do
        local guid, ready = "Item-0-ORIGINAL", true
        withBank(layout, {
            ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end },
            C_Item = { GetItemGUID = function(location)
                if location.bag == 6 and location.slot == 1 then return guid or nil end
            end },
            C_TooltipInfo = { GetBagItem = function(bag, slot)
                if bag == 6 and slot == 1 then
                    return { dataInstanceID = 701, lines = {{ leftText = ready and "Private original detail" or "" }} }
                end
                return { lines = {{ leftText = "Other tooltip" }} }
            end },
        }, function()
            fire("BANKFRAME_OPENED")
            local old = Addon:Persisted("bank")
            fire("BANKFRAME_CLOSED")
            guid, ready = changedGuid, false
            fire("BANKFRAME_OPENED")
            fire("BANKFRAME_CLOSED")
            local update, text = report()
            local previous = old.data.types[1].tabs[1].items[1]
            local current = update.snapshot.data.types[1].tabs[1].items[1]
            assert(current.link == previous.link and current.count == previous.count)
            assert(current.details.tooltip.status == "not_collected")
            hasNot(text, "Private original detail")
            hasNot(text, "Earlier observation for bag 6 slot 1")
        end)
    end
end

Tests["collector.bank.pending_vendor_binding_does_not_replace_fresh_inventory"] = function()
    local layout, ready, queued = bankLayout(), true, nil
    withBank(layout, {
        C_Timer = { After = function(_, cb) queued = cb end },
        C_Item = { GetItemInfo = function()
            if ready then return "Known", "link", 1, 1, 1, "Trade", "Cloth", 20, "", 1, 0, 1, 1, 0 end
        end },
        C_TooltipInfo = { GetBagItem = function() return { lines = {{ leftText = "Complete" }} } end },
    }, function()
        fire("BANKFRAME_OPENED")
        local old = Addon:Persisted("bank")
        local detail = old.data.types[1].tabs[1].items[1].details
        assert(detail.vendor == 0 and detail.bindType == 0)
        ready = false
        layout[6].items[1].count = 19
        fire("PLAYERBANKSLOTS_CHANGED", 1)
        fire("BAG_UPDATE_DELAYED")
        local pending = Addon:Persisted("bank")
        local item = pending.data.types[1].tabs[1].items[1]
        assert(pending ~= old and item.count == 19)
        assert(item.details.vendor == nil and item.details.bindType == nil)
        assert(item.details.infoState.status == "not_collected")
        ready = true
        fire("GET_ITEM_INFO_RECEIVED", ARROW, true)
        assert(queued, "vendor/bind API readiness still deserves a retry")
        queued()
        fire("BANKFRAME_CLOSED")
        local snapshot, text = report()
        detail = snapshot.snapshot.data.types[1].tabs[1].items[1].details
        assert(detail.vendor == 0 and detail.bindType == 0)
        has(text, "Vendor sell price: 0 copper each")
    end)
end

Tests["collector.bank.occupied_unreadable_slot_does_not_become_known_inventory_and_retries"] = function()
    local layout, unreadable, timers = bankLayout(), false, {}
    local container = mockContainer(layout)
    local get = container.GetContainerItemInfo
    container.GetContainerItemInfo = function(id, slot)
        if unreadable and id == 6 and slot == 1 then return end
        return get(id, slot)
    end
    withBank(layout, {
        C_Container = container,
        C_Timer = { After = function(_, cb) timers[#timers + 1] = cb end },
    }, function()
        fire("BANKFRAME_OPENED")
        local old = Addon:Persisted("bank")
        unreadable, layout[6].items[4], layout[7].items[3].count = true, nil, 5
        fire("PLAYERBANKSLOTS_CHANGED", 1)
        fire("BAG_UPDATE_DELAYED")
        local update = Addon:Persisted("bank")
        local tab = update.data.types[1].tabs[1]
        assert(update ~= old and #tab.items == 0 and tab.unreadableCount == 1)
        assert(tab.unreadable[1].slot == 1 and tab.unreadable[1].status == "not_collected")
        local _, live = report()
        has(live, "slot holds an item but item info was not returned")
        has(live, "Silk Cloth (4306) x5")
        hasNot(live, ARROW_NAME)
        hasNot(live, "Linen Cloth")
        unreadable = false
        layout[6].items[1] = nil
        for _ = 1, 3 do
            local callback = table.remove(timers, 1)
            if not callback then break end
            callback()
        end
        assert(#timers == 0, "retry queue must settle")
        fire("BANKFRAME_CLOSED")
        local section, text = report()
        tab = section.snapshot.data.types[1].tabs[1]
        assert(#tab.items == 0 and tab.unreadableCount == 0, "retry must persist a confirmed empty slot")
        hasNot(text, ARROW_NAME)
    end)
end

Tests["collector.bank.tooltip_updates_are_relevant_coalesced_and_do_not_requeue_themselves"] = function()
    local calls, queued, ready = 0, {}, false
    withBank(bankLayout(), {
        C_Timer = { After = function(_, cb) queued[#queued + 1] = cb end },
        C_TooltipInfo = { GetBagItem = function(bag, slot)
            calls = calls + 1
            if bag == 6 and slot == 1 then
                -- Another notification emitted during probing must not start a feedback loop.
                fire("TOOLTIP_DATA_UPDATE", 701)
                return { dataInstanceID = 701, lines = {{ leftText = ready and "Ready slot detail" or " " }} }
            end
            return { dataInstanceID = 702 + slot, lines = {{ leftText = "Already complete" }} }
        end },
    }, function()
        fire("BANKFRAME_OPENED")
        assert(#queued == 0)
        fire("TOOLTIP_DATA_UPDATE", 999)
        fire("TOOLTIP_DATA_UPDATE", 9999) -- unrelated ID, not an actual ready tooltip ID
        fire("TOOLTIP_DATA_UPDATE", FCE_SECRET)
        assert(#queued == 0)
        fire("TOOLTIP_DATA_UPDATE", 701)
        fire("TOOLTIP_DATA_UPDATE", 701)
        assert(#queued == 1)
        local before = calls
        table.remove(queued, 1)()
        assert(calls > before and #queued == 0, "retry must not requeue its own event")
        ready = true
        fire("TOOLTIP_DATA_UPDATE", 701)
        assert(#queued == 1, "a later readiness notification must still be considered")
        table.remove(queued, 1)()
        fire("BANKFRAME_CLOSED")
        local _, text = report()
        has(text, "Ready slot detail")
    end)
end

Tests["collector.bank.unkeyed_tooltip_fallback_is_bounded_and_can_pick_up_ready_text"] = function()
    for _, resolves in ipairs({ true, false }) do
        local ready, callbacks = false, {}
        withBank(bankLayout(), {
            C_Timer = { After = function(_, cb) callbacks[#callbacks + 1] = cb end },
            C_TooltipInfo = { GetBagItem = function(bag, slot)
                if bag == 6 and slot == 1 then
                    if not ready then return end
                    return { lines = {{ leftText = "Unkeyed tooltip ready" }} }
                end
                return { lines = {{ leftText = "Other tooltip" }} }
            end },
        }, function()
            fire("BANKFRAME_OPENED")
            assert(#callbacks == 1)
            local initial = Addon:Persisted("bank")
            assert(initial.data.types[1].tabs[1].items[1].details.tooltip.status == "not_collected")
            ready = resolves
            for _ = 1, 4 do
                local callback = table.remove(callbacks, 1)
                if not callback then break end
                callback()
            end
            assert(#callbacks == 0, "no indefinitely recurring timer when readiness never changes")
            fire("BANKFRAME_CLOSED")
            local section, text = report()
            if resolves then
                assert(section.snapshot ~= initial)
                has(text, "Unkeyed tooltip ready")
            else
                assert(section.snapshot == initial, "a no-progress retry must not refresh a snapshot timestamp")
                hasNot(text, "Unkeyed tooltip ready")
            end
        end)
    end
end

Tests["collector.bank.bag_container_update_coalesces_and_stores_changes_without_delayed_event"] = function()
    local layout, callbacks = bankLayout(), {}
    withBank(layout, {
        C_Timer = { After = function(_, cb) callbacks[#callbacks + 1] = cb end },
        C_TooltipInfo = { GetBagItem = function() return { lines = {{ leftText = "Other tooltip" }} } end },
    }, function()
        fire("BANKFRAME_OPENED")
        local before = Addon:Persisted("bank")
        layout[7].items[3].count = 13
        fire("BAG_CONTAINER_UPDATE")
        fire("BAG_CONTAINER_UPDATE")
        assert(#callbacks == 1 and Addon:Persisted("bank") == before)
        table.remove(callbacks, 1)()
        local after = Addon:Persisted("bank")
        assert(after ~= before and after.data.types[1].tabs[2].items[1].count == 13)
        assert(#callbacks == 0)
    end)
end

Tests["collector.bank.unrelated_bag_events_do_not_probe_bank_item_details"] = function()
    local layout, reads = bankLayout(), 0
    for _, container in ipairs({ 6, 7, 15 }) do
        local items = {}
        for slot = 1, 98 do items[slot] = { id = ARROW, name = ARROW_NAME, count = 1, quality = 1 } end
        layout[container].size, layout[container].items = 98, items
    end
    local function count(value)
        return function()
            reads = reads + 1
            return value
        end
    end
    withBank(layout, {
        C_TooltipInfo = { GetBagItem = count({ lines = {{ leftText = "Ready tooltip" }} }) },
        C_Item = { GetItemInfo = function()
            reads = reads + 1
            return "Ready", nil, 1, 1, 1, "", "", 1000, "", 1, 4, 0, 0, 1
        end, GetItemStats = count({}) },
        Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = count(5) } } },
    }, function()
        fire("BANKFRAME_OPENED")
        assert(reads == 294 + 3)
        local before = Addon:Persisted("bank")
        fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 67) -- duplicate signal for the same interaction
        fire("BAG_UPDATE", 0)
        fire("BAG_UPDATE_DELAYED")
        assert(reads == 294 + 3 and Addon:Persisted("bank") == before)
        layout[15].items[1].count = 8
        fire("BAG_UPDATE", 15)
        fire("BAG_UPDATE_DELAYED")
        local after = Addon:Persisted("bank")
        assert(after ~= before and after.data.types[2].tabs[1].items[1].count == 8)
    end)
end

Tests["collector.bank.open_event_snapshots_and_formats_stale"] = function()
    withBank(bankLayout(), nil, function()
        fire("BANKFRAME_OPENED")
        assert(Addon.bankOpen == true)
        local entry = Addon:Persisted("bank")
        assert(entry and entry.capturedAt == 123456, "snapshot stored with a capture time")
        assert(entry.data.trigger == "BANKFRAME_OPENED")
        assert(Addon.bankSnapshotNote == nil)
        -- open at export time: live read, labelled as such, stored snapshot only referenced
        local _, live = report()
        has(live, "bank is OPEN now: live read below (not a stored snapshot)")
        has(live, "### Character bank (BankType 0)")
        has(live, "slots: 39 free / 42 total (3 used)")
        has(live, "### Bag 6 Bank | size 28 | free 26")
        has(live, "[1] " .. ARROW_NAME .. " (" .. ARROW .. ") x1000 quality=1")
        has(live, "### Account bank (BankType 2)")
        has(live, "[1] Hearthstone (6948) x1")
        hasNot(live, "- Hearthstone (6948) x1")
        has(live, "bank last stored snapshot: [stale snapshot captured")
        -- closed: only the stale snapshot, even when the live API now returns nothing
        fire("BANKFRAME_CLOSED")
        assert(Addon.bankOpen == false)
        WithGlobals({ C_Container = mockContainer({}) }, function()
            local section, text = report()
            assert(section.live == nil)
            has(text, "bank: [stale snapshot captured")
            has(text, "not a live read]")
            has(text, "trigger: BANKFRAME_OPENED")
            has(text, "[3] Silk Cloth (4306) x20")
            has(text, "empty slots (26): 2-3,5-28")
            hasNot(text, "OPEN now")
            hasNot(text, "no snapshot stored yet")
        end)
    end)
end

Tests["collector.bank.summary_observation_supports_later_full_snapshot_report"] = function()
    withBank(bankLayout(), nil, function(setFull)
        setFull(false)
        fire("BANKFRAME_OPENED")
        local _, live = report()
        has(live, "- Silk Cloth (4306) x20")
        hasNot(live, "[3] Silk Cloth")
        fire("BANKFRAME_CLOSED")
        local stored = Addon:Persisted("bank")
        local summary, text = report()
        assert(summary.mode == "summary" and summary.snapshot.capturedAt == 123456)
        has(text, "- Silk Cloth (4306) x20")
        has(text, "### Bag 7 Bag 2 \"Bank Bag 2\" | size 14 | free 13 | unknown slots 0")
        hasNot(text, "empty slots (")

        setFull(true)
        WithGlobals({ C_Container = false }, function()
            local full, fullText = report()
            assert(full.mode == "full" and full.snapshot == stored and full.live == nil)
            has(fullText, "bank: [stale snapshot captured")
            has(fullText, "[3] Silk Cloth (4306) x20")
            has(fullText, "empty slots (13): 1-2,4-14")
            hasNot(fullText, "- Silk Cloth")
            local snapshot = { sections = { bank = summary } }
            local last = Addon:Report(snapshot, true)
            has(last, "- Silk Cloth (4306) x20")
            hasNot(last, "[3] Silk Cloth")
            local raw = Addon:Export(snapshot)
            has(raw, '["mode"] = "summary"')
            has(raw, '["capturedAt"] = 123456')
            has(raw, '["slot"] = 3')
            has(raw, '["link"] =')
        end)
    end)
end

Tests["collector.bank.legacy_snapshots_without_new_item_fields_render_in_both_modes"] = function()
    withBank({}, nil, function(setFull)
        Addon.db.snapshots.bank = { capturedAt = 120000, data = { trigger = "BANKFRAME_OPENED", types = {
            { label = "Character bank", bankType = 0, viewable = true, tabs = {
                { id = 6, size = 2, free = 1, tabName = "Old tab", unreadable = {}, unreadableCount = 0,
                    emptySlots = { 2 }, items = { { slot = 1, itemID = 4306, name = "Silk Cloth", count = 4 } } },
            } },
        } } }
        local _, full = report()
        has(full, "[1] Silk Cloth (4306) x4 quality=<not_collected>")
        has(full, "empty slots (1): 2")
        setFull(false)
        local _, summary = report()
        has(summary, "### Bag 6 Old tab | size 2 | free 1 | unknown slots 0")
        has(summary, "- Silk Cloth (4306) x4")
        has(summary, "bank: [stale snapshot captured")
        hasNot(summary, "[1] Silk Cloth")
    end)
end

Tests["collector.bank.interaction_manager_filters_bank_types"] = function()
    withBank(bankLayout(), nil, function()
        fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10) -- guild banker: not this bank
        fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW") -- missing payload must not throw or open
        assert(not Addon.bankOpen and not Addon:Persisted("bank"))
        fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 67)
        assert(Addon.bankOpen == true)
        assert(Addon:Persisted("bank").data.trigger == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
        fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 10)
        assert(Addon.bankOpen == true, "hiding another interaction must not close the bank state")
        fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 67)
        assert(Addon.bankOpen == false)
    end)
end

Tests["collector.bank.changes_are_stored_only_while_open"] = function()
    local layout = bankLayout()
    withBank(layout, nil, function()
        fire("BAG_UPDATE_DELAYED")
        fire("BANK_TABS_CHANGED", 0)
        assert(not Addon:Persisted("bank"), "no snapshot while the bank is closed")
        fire("BANKFRAME_OPENED")
        layout[7].items[5] = { id = 5500, name = "Mithril Bar", count = 3, quality = 1 }
        fire("PLAYERBANKSLOTS_CHANGED", 5)
        local before = Addon:Persisted("bank")
        assert(not before.data.types[1].tabs[2].items[2], "slot event must not rewrite the snapshot")
        fire("BAG_UPDATE_DELAYED")
        local after = Addon:Persisted("bank")
        assert(after.data.trigger == "BAG_UPDATE_DELAYED")
        assert(after.data.types[1].tabs[2].items[2].name == "Mithril Bar")
        fire("BANKFRAME_CLOSED")
        layout[7].items[6] = { id = 5501, name = "Never Seen", count = 1 }
        fire("BAG_UPDATE_DELAYED")
        assert(Addon:Persisted("bank").data.types[1].tabs[2].items[3] == nil, "closed bank is not re-read")
    end)
end

Tests["collector.bank.unsupported_bank_api_keeps_old_snapshot"] = function()
    withBank(bankLayout(), nil, function()
        fire("BANKFRAME_OPENED")
        local first = Addon:Persisted("bank")
        assert(first)
        WithGlobals({ C_Bank = {} }, function()
            fire("PLAYERBANKSLOTS_CHANGED", 1)
            fire("BAG_UPDATE_DELAYED")
            assert(Addon:Persisted("bank") == first, "a failed read must not replace a good snapshot")
            assert(string.find(Addon.bankSnapshotNote, "not stored", 1, true))
            local section, text = report()
            has(text, "bank is OPEN now: live read below")
            has(text, "tabs: <unsupported: function unavailable at runtime [C_Bank.FetchPurchasedBankTabData]>")
            has(text, "live read produced no readable container; falling back to the stored snapshot (stale):")
            has(text, "bank: [stale snapshot captured")
            has(text, "[3] Silk Cloth (4306) x20")
            has(text, "last snapshot attempt this session: BAG_UPDATE_DELAYED: not stored")
            assert(section.live.readableBags == 0)
        end)
    end)
end

Tests["collector.bank.no_c_bank_never_creates_snapshot"] = function()
    withBank(bankLayout(), { C_Bank = false }, function()
        fire("BANKFRAME_OPENED")
        assert(Addon.bankOpen == true and not Addon:Persisted("bank"))
        local _, text = report()
        has(text, "tabs: <unsupported")
        has(text, "bank: <not_collected: no snapshot stored yet; open the bank once>")
    end)
end

Tests["collector.bank.account_bank_not_viewable_is_stated"] = function()
    withBank(bankLayout(), { C_Bank = mockBank({
        CanViewBank = function(bankType) return bankType == 0 end,
    }) }, function()
        fire("BANKFRAME_OPENED")
        local _, text = report()
        has(text, "### Account bank (BankType 2)")
        has(text, "not viewable (C_Bank.CanViewBank returned false)")
        has(text, "### Character bank (BankType 0)")
        hasNot(text, "Hearthstone")
    end)
end

Tests["collector.bank.empty_and_nil_tab_lists_are_distinct"] = function()
    -- explicit empty list: no purchased tabs; nil: not collected (never "none")
    local bank = mockBank({
        FetchPurchasedBankTabData = function() end,
        CanViewBank = function(bankType) if bankType == 0 then return end return false end,
    })
    withBank(bankLayout(), { C_Bank = bank }, function()
        fire("BANKFRAME_OPENED")
        local _, text = report()
        has(text, "view check: <not_collected: API returned no value; readiness/availability unresolved "
            .. "[C_Bank.CanViewBank]>")
        has(text, "tabs: <not_collected: API returned no value; readiness/availability unresolved "
            .. "[C_Bank.FetchPurchasedBankTabData]>")
        hasNot(text, "none purchased")
    end)
    local emptyList = mockBank({ FetchPurchasedBankTabData = function() return {} end })
    withBank(bankLayout(), { C_Bank = emptyList }, function()
        fire("BANKFRAME_OPENED")
        local _, text = report()
        has(text, "tabs: none purchased (C_Bank.FetchPurchasedBankTabData returned an empty list)")
        local empty = assert(Addon:Persisted("bank"))
        assert(empty.data.observedKinds == 2 and empty.data.types[1].observed == "empty")
        fire("BANKFRAME_CLOSED")
        local _, stale = report()
        has(stale, "tabs: none purchased")
    end)
end

Tests["collector.bank.restricted_slot_and_bad_tab_do_not_erase_the_rest"] = function()
    local layout = bankLayout()
    local mock = mockContainer(layout)
    local original = mock.GetContainerItemInfo
    mock.GetContainerItemInfo = function(id, slot)
        if id == 6 and slot == 4 then return FCE_SECRET end
        return original(id, slot)
    end
    mock.GetContainerNumSlots = (function(inner)
        return function(id)
            if id == 7 then return end
            return inner(id)
        end
    end)(mock.GetContainerNumSlots)
    withBank(layout, { C_Container = mock }, function()
        fire("BANKFRAME_OPENED")
        fire("BANKFRAME_CLOSED")
        local entry = Addon:Persisted("bank")
        assert(entry, "partial data is still stored")
        local _, text = report()
        has(text, "[PARTIAL: 1 container(s) unreadable, see below]")
        has(text, "[PARTIAL: 1 slot(s) unreadable]")
        has(text, "[4] <restricted: API returned a secret or inaccessible value [C_Container.GetContainerItemInfo]>")
        has(text, "### Bag 7 Bag 2: <not_collected: API returned no value; readiness/availability unresolved "
            .. "[C_Container.GetContainerNumSlots]>")
        has(text, "[1] " .. ARROW_NAME .. " (" .. ARROW .. ") x1000")
        has(text, "[1] Hearthstone (6948) x1")
        local section = Addon.collectors.bank(Addon)
        local _, problems = Addon:Tally(section)
        assert(#problems >= 2, "stale unreadable values still show in the coverage footer")
    end)
end

Tests["collector.bank.snapshot_without_saved_variables_is_reported"] = function()
    withBank(bankLayout(), nil, function()
        Addon.db = nil
        fire("BANKFRAME_OPENED")
        assert(string.find(Addon.bankSnapshotNote, "saved variables not loaded", 1, true))
        local _, text = report()
        has(text, "bank is OPEN now")
        has(text, "### Character bank (BankType 0)")
    end)
end

Tests["collector.bank.history_keeps_original_slot_tooltip_and_latest_dated_prices"] = function()
    local now, guid, layout = 100, "Item-0-ABC", bankLayout()
    local function getInfo()
        if now <= 200 then
            return "Arrow", "", 1, 1, 1, "", "", 1000, "", 1, now + 7, 0, 0, 1
        end
    end
    withBank(layout, {
        GetServerTime = function() return now end,
        ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end },
        C_Item = { GetItemInfo = getInfo, GetItemGUID = function() return guid end },
        C_TooltipInfo = {
            GetBagItem = function()
                if now == 100 then return { lines = {{ leftText = "Actual slot tooltip at t100" }} } end
            end,
            GetHyperlink = function()
                if now == 200 then return { lines = {{ leftText = "Link fallback at t200" }} } end
            end,
        },
        Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function()
            if now <= 200 then return now + 9 end
        end } } },
    }, function()
        for _, timestamp in ipairs({ 100, 200, 300, 350 }) do
            now = timestamp
            fire("BANKFRAME_OPENED")
            if timestamp >= 300 then
                local _, live = report()
                hasNot(live, "Actual slot tooltip at t100")
                hasNot(live, "207 copper each")
                hasNot(live, "209 copper each")
            end
            fire("BANKFRAME_CLOSED")
            if timestamp >= 300 then
                local section, stale = report()
                local tab = section.snapshot.data.types[1].tabs[1]
                assert(#tab.earlier == #tab.items, "no growing list of observations across captures")
                local history = assert(tab.earlier[1].details)
                assert(history.tooltip.capturedAt == 100 and history.tooltip.data.value == "Actual slot tooltip at t100")
                assert(history.vendor.capturedAt == 200 and history.vendor.data.value == 207)
                assert(history.auction.capturedAt == 200 and history.auction.data.value == 209)
                assert(history.bindType.capturedAt == 200 and history.bindType.data.value == 1)
                assert(tab.items[1].details.vendor == nil and tab.items[1].details.tooltip.slotPending)
                has(stale, "Earlier observation for bag 6 slot 1: [stale snapshot captured " .. Addon:Date(100))
                has(stale, "Actual slot tooltip at t100")
                has(stale, "Earlier vendor sell price for bag 6 slot 1: [stale snapshot captured " .. Addon:Date(200))
                has(stale, "Vendor sell price: 207 copper each")
                has(stale, "Earlier Auctionator last scan for bag 6 slot 1: [stale snapshot captured " .. Addon:Date(200))
                has(stale, "Auctionator last scan: 209 copper each")
                hasNot(stale, "Link fallback at t200")
                hasNot(stale, "107 copper each")
                hasNot(stale, "109 copper each")
            end
        end
        now, guid = 400, "Item-0-Changed"
        fire("BANKFRAME_OPENED")
        fire("BANKFRAME_CLOSED")
        local _, changed = report()
        hasNot(changed, "Earlier observation")
        hasNot(changed, "Earlier vendor sell price")
        hasNot(changed, "Earlier Auctionator last scan")
    end)
end

Tests["collector.bank.legacy_dated_row_renders_and_can_supply_proven_slot_tooltip"] = function()
    local now, ready = 100, true
    withBank(bankLayout(), {
        GetServerTime = function() return now end,
        ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end },
        C_Item = { GetItemGUID = function() return "Item-0-Same" end },
        C_TooltipInfo = { GetBagItem = function()
            if ready then return { lines = {{ leftText = "Legacy actual slot tooltip" }} } end
        end },
    }, function()
        fire("BANKFRAME_OPENED")
        local old = Addon:Persisted("bank").data.types[1].tabs[1].items[1]
        fire("BANKFRAME_CLOSED")
        now, ready = 200, false
        fire("BANKFRAME_OPENED")
        local tab = Addon:Persisted("bank").data.types[1].tabs[1]
        tab.earlier = { { slot = 1, capturedAt = 100, data = old } }
        fire("BANKFRAME_CLOSED")
        local _, legacy = report()
        has(legacy, "Prior slot contents only")
        has(legacy, "Legacy actual slot tooltip")
        now = 300
        fire("BANKFRAME_OPENED")
        fire("BANKFRAME_CLOSED")
        local section, stale = report()
        assert(section.snapshot.data.types[1].tabs[1].earlier[1].details.tooltip.capturedAt == 100)
        has(stale, "Historical detail only")
        has(stale, "Legacy actual slot tooltip")
        hasNot(stale, "Prior slot contents only")
    end)
end

Tests["collector.bank.kind_observations_keep_dates_and_empty_supersedes_prior_stock"] = function()
    local now, access, pending, empty = 100, true, false, false
    local base = mockBank()
    local bank = mockBank({
        CanViewBank = function(t) return t == 0 or access end,
        FetchPurchasedBankTabData = function(t)
            if t ~= 0 then
                if pending then return end
                if empty then return {} end
            end
            return base.FetchPurchasedBankTabData(t)
        end,
    })
    withBank(bankLayout(), { GetServerTime = function() return now end, C_Bank = bank }, function()
        fire("BANKFRAME_OPENED")
        fire("BANKFRAME_CLOSED")
        for _, when in ipairs({200, 300}) do
            now, access, pending = when, when ~= 200, when == 300
            fire("BANKFRAME_OPENED")
            local section, text = report()
            assert(#section.live.types[2].tabs == 0 and not section.live.priorTypes)
            local prior = section.snapshot.data.priorTypes.Account
            assert(prior.capturedAt == 100 and prior.data.tabs[1].items[1].itemID == 6948)
            local at = assert(text:find("Earlier Account bank only (not current inventory)", 1, true))
            hasNot(text:sub(1, at - 1), "Hearthstone")
            has(text:sub(at), Addon:Date(100))
            has(text:sub(at), "Hearthstone")
            fire("BANKFRAME_CLOSED")
            local _, stale = report()
            has(stale, "Earlier Account bank only (not current inventory)")
        end
        now, access, pending, empty = 400, true, false, true
        fire("BANKFRAME_OPENED")
        fire("BANKFRAME_CLOSED")
        local section, text = report()
        assert(not section.snapshot.data.priorTypes)
        has(text, "tabs: none purchased")
        hasNot(text, "Hearthstone")
    end)
end

Tests["collector.bank.close_during_debounce_preserves_unresolved_final_update_without_live_read"] = function()
    local layout, calls, queued = bankLayout(), 0, {}
    local bag = mockContainer(layout)
    local old = bag.GetContainerNumSlots
    bag.GetContainerNumSlots = function(...) calls = calls + 1; return old(...) end
    withBank(layout, { C_Container = bag, C_Timer = { After = function(_, fn) queued[#queued + 1] = fn end } },
        function()
            fire("BANKFRAME_OPENED")
            fire("BAG_UPDATE", 6)
            local before = calls
            fire("BANKFRAME_CLOSED")
            for _, cb in ipairs(queued) do cb() end
            Addon.bankSnapshotNote = nil -- still visible after reload
            local _, text = report()
            assert(calls == before)
            has(text, "final bank update unresolved")
        end)
end

Tests["collector.bank.switching_banker_kinds_preserves_dated_account_or_character_independently"] = function()
    local now, visible = 10, 0
    withBank(bankLayout(), { GetServerTime = function() return now end,
        C_Bank = mockBank({ CanViewBank = function(t) return t == visible end }) }, function()
        fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 67)
        now, visible = 20, 2
        fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 68)
        fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 67)
        assert(Addon.bankOpen)
        local saved = Addon:Persisted("bank").data
        assert(saved.types[1].viewable == false and saved.types[2].tabs[1].items[1].itemID == 6948)
        assert(saved.priorTypes.Character.capturedAt == 10)
        fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 68)
        assert(not Addon.bankOpen)
    end)
end
