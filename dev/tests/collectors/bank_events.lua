-- Regression tests for recovery signals on a partially read bank. API returns are mocked, not in-game evidence.
local Addon = AddonUnderTest

local function fire(event, ...)
    Addon.Dispatch(nil, event, ...)
end

local function bankTest(state, body)
    local old = { Addon.db, Addon.bankOpen, Addon.bankDirty, Addon.bankSession, Addon.bankSnapshotNote }
    Addon.db = { snapshots = {} }
    Addon.bankOpen, Addon.bankDirty, Addon.bankSession, Addon.bankSnapshotNote = nil, nil, nil, nil
    local timers, elapsed, slotReads, tabReads = {}, 0, {}, 0
    local stock = state.stock or { [6] = 1, [15] = 1 }
    local ok, err = pcall(WithGlobals, {
        Enum = { BankType = { Character = 0, Account = 2 } },
        -- Reproduce the retry cap at the same server-clock second; timers have a separate clock.
        GetServerTime = function() return state.now or 100 end,
        C_Timer = { After = function(delay, cb)
            timers[#timers + 1] = { at = elapsed + delay, run = cb }
        end },
        C_Bank = {
            CanViewBank = function() return true end,
            FetchPurchasedBankTabData = function(t)
                tabReads = tabReads + 1
                if state.metadataReadHook then state.metadataReadHook(t) end
                if t == 0 and state.characterPending then return end
                return { { ID = t == 0 and 6 or 15 } }
            end,
        },
        C_Container = {
            GetContainerNumSlots = function(bag) return stock[bag] end,
            GetContainerNumFreeSlots = function() return 0, 0 end,
            HasContainerItem = function() return true end,
            GetContainerItemInfo = function(bag, slot)
                local id = bag * 1000 + slot
                slotReads[id] = (slotReads[id] or 0) + 1
                return { itemID = id, stackCount = 1, itemName = "Item " .. id,
                    hyperlink = "|cffffffff|Hitem:" .. id .. "|h[Item " .. id .. "]|h|r" }
            end,
        },
        C_Item = { GetItemInfo = function(link)
            local id = tonumber(link:match("item:(%d+)"))
            if state.pricePending and state.pricePending[id] then return end
            return "Item", link, 1, 1, 1, "Trade", "Cloth", 20, "", 1, 25, 1, 1, 0
        end },
        C_TooltipInfo = { GetBagItem = function(bag, slot)
            local id = bag * 1000 + slot
            local tip = state.tips and state.tips[id]
            if not tip then return { lines = {{ leftText = "Complete " .. id }} } end
            if tip.noisy then fire("TOOLTIP_DATA_UPDATE", tip.key) end
            if tip.ready or tip.key then
                return { dataInstanceID = tip.key, lines = {{ leftText = tip.ready or "" }} }
            end
        end },
    }, function()
        local function settle()
            local n = 0
            while #timers > 0 do
                n = n + 1
                assert(n <= 12, "callbacks failed to settle")
                table.sort(timers, function(a, b) return a.at < b.at end)
                local nextTimer = table.remove(timers, 1)
                elapsed = nextTimer.at
                nextTimer.run()
            end
            return n
        end
        body(settle, timers, slotReads, function() return tabReads end)
    end)
    Addon.db, Addon.bankOpen, Addon.bankDirty, Addon.bankSession, Addon.bankSnapshotNote =
        old[1], old[2], old[3], old[4], old[5]
    if not ok then error(err, 0) end
end

Tests["collector.bank.events.partial_scan_recovers_tabs_from_unknown_bag_batch"] = function()
    local state = { characterPending = true }
    bankTest(state, function(settle, _, _, tabReads)
        fire("BANKFRAME_OPENED")
        settle()
        local partial = assert(Addon:Persisted("bank"))
        assert(partial.data.types[1].tabsState.status == "not_collected")
        assert(partial.data.types[2].tabs[1].id == 15)
        state.characterPending, state.now = false, 101
        for _ = 1, 20 do fire("BAG_UPDATE", 6) end
        fire("BAG_UPDATE_DELAYED")
        assert(settle() <= 2, "one bag burst must not queue recovery for each event")
        local full = Addon:Persisted("bank")
        assert(full ~= partial and full.capturedAt == 101, "new bank bag must recover the first partial capture")
        assert(full.data.types[1].tabs[1].items[1].itemID == 6001 and full.data.types[2].tabs[1].id == 15)
        local before = tabReads()
        for _ = 1, 20 do
            fire("BAG_UPDATE", 0)
            fire("BAG_UPDATE", FCE_SECRET)
            fire("BAG_UPDATE_DELAYED")
        end
        assert(settle() == 0 and tabReads() == before and Addon:Persisted("bank") == full,
            "completed scans must still ignore held bags and restricted bag IDs")
    end)
end

Tests["collector.bank.events.pending_metadata_probe_cannot_feed_another_bag_batch"] = function()
    local state = { characterPending = true }
    bankTest(state, function(settle, _, _, tabReads)
        fire("BANKFRAME_OPENED")
        settle()
        local initial, before = Addon:Persisted("bank"), tabReads()
        state.metadataReadHook = function()
            -- Stop the mock itself from recursively broadcasting. The collector should not respond at all.
            state.metadataReadHook = nil
            fire("BAG_UPDATE", 6)
            fire("BAG_UPDATE_DELAYED")
        end
        for _ = 1, 20 do fire("BAG_UPDATE", 0) end
        fire("BAG_UPDATE_DELAYED")
        settle()
        assert(tabReads() - before == 1 and Addon:Persisted("bank") == initial,
            "an unresolved list should cost one metadata-only probe, even if it rebroadcasts bag events")
    end)
end

Tests["collector.bank.events.broad_nil_tooltip_only_rechecks_pending_candidates"] = function()
    local state = { stock = { [6] = 64, [15] = 1 }, tips = {}, pricePending = { [6064] = true } }
    for i = 1, 40 do
        state.tips[6000 + i] = { key = i % 2 == 0 and i or nil, noisy = true }
    end
    bankTest(state, function(settle, timers, reads, tabReads)
        fire("BANKFRAME_OPENED")
        settle() -- drain speculative unkeyed polls before relying on broad readiness
        local initial, before = Addon:Persisted("bank"), tabReads()
        local function reject(payload)
            fire("TOOLTIP_DATA_UPDATE", payload)
            assert(#timers == 0, "bad/key-mismatched tooltip payload requested a retry")
        end
        reject(FCE_SECRET)
        reject(FCE_DENIED)
        reject(false)
        reject("40")
        reject(0/0)
        reject(math.huge)
        reject(99999)
        local priceReads, completeReads = reads[6064], reads[6063]
        local pendingBefore = {}
        for i = 1, 40 do pendingBefore[i] = reads[6000 + i] end
        state.pricePending[6064] = nil
        for _ = 1, 64 do fire("TOOLTIP_DATA_UPDATE", nil) end
        assert(#timers == 1, "a documented nil payload must coalesce to one pending-tooltip retry")
        settle()
        assert(tabReads() == before and Addon:Persisted("bank") == initial, "no progress must not recapture")
        assert(reads[6064] == priceReads and reads[6063] == completeReads,
            "a broad tooltip retry must not read price-only or already complete rows")
        for i = 1, 40 do
            assert(reads[6000 + i] == pendingBefore[i] + 1, "coalesced retry must recheck each candidate only once")
        end
        state.tips[6039].ready, state.tips[6040].ready, state.now = "Unkeyed update", "Keyed update", 110
        fire("TOOLTIP_DATA_UPDATE")
        settle()
        local refreshed = Addon:Persisted("bank")
        local items = refreshed.data.types[1].tabs[1].items
        assert(refreshed ~= initial and refreshed.capturedAt == 110)
        assert(items[39].details.tooltip.text == "Unkeyed update" and items[40].details.tooltip.text == "Keyed update",
            "a nil signal must recover both keyed and unkeyed pending tooltip rows")
    end)
end

for _, event in ipairs({ "TOOLTIP_DATA_UPDATE", "GET_ITEM_INFO_RECEIVED" }) do
    Tests["collector.bank.events.real_readiness_survives_three_inconclusive_" .. event] = function()
        local tip = { key = 701, noisy = true }
        local state = { tips = { [6001] = tip }, pricePending = { [6001] = true } }
        bankTest(state, function(settle, _, reads)
            local function notify()
                if event == "TOOLTIP_DATA_UPDATE" then fire(event, 701) else fire(event, 6001, true) end
            end
            fire("BANKFRAME_OPENED")
            local initial = Addon:Persisted("bank")
            for _ = 1, 3 do
                local before = reads[6001]
                for _ = 1, 20 do notify() end
                assert(settle() >= 1 and reads[6001] > before and Addon:Persisted("bank") == initial,
                    "each burst may retry, but no progress must not store a new snapshot")
            end
            if event == "TOOLTIP_DATA_UPDATE" then tip.ready = "Ready after previous noise"
            else state.pricePending[6001] = nil end
            notify()
            settle()
            local improved = Addon:Persisted("bank")
            assert(improved ~= initial, "real readiness must not be dropped after earlier noise: " .. event)
            local details = improved.data.types[1].tabs[1].items[1].details
            if event == "TOOLTIP_DATA_UPDATE" then assert(details.tooltip.text == tip.ready)
            else assert(details.vendor == 25) end
        end)
    end
end

Tests["collector.bank.events.late_signal_during_chunked_retry_rechecks_already_processed_slot"] = function()
    local state = { stock = { [6] = 80, [15] = 1 }, tips = {} }
    for i = 1, 80 do state.tips[6000 + i] = { key = i } end
    bankTest(state, function(settle, timers, reads)
        fire("BANKFRAME_OPENED")
        assert(#timers == 0)
        fire("TOOLTIP_DATA_UPDATE", nil)
        table.remove(timers, 1).run()
        assert(#timers == 1, "large notification batch should continue on a later frame")
        local alreadyRead
        for i = 1, 80 do
            if reads[6000 + i] == 2 then alreadyRead = i; break end
        end
        assert(alreadyRead, "first scheduled chunk did not read any pending items")
        state.tips[6000 + alreadyRead].ready = "Later signal"
        fire("TOOLTIP_DATA_UPDATE", alreadyRead)
        settle()
        local row = Addon:Persisted("bank").data.types[1].tabs[1].items[alreadyRead]
        assert(row.details.tooltip.text == "Later signal", "signal during a batch must schedule a trailing check")
    end)
end

Tests["collector.bank.events.broad_callback_from_closed_bank_cannot_read_reopened_bank"] = function()
    local state = { tips = { [6001] = { key = 701 } } }
    bankTest(state, function(settle, timers, reads)
        fire("BANKFRAME_OPENED")
        fire("TOOLTIP_DATA_UPDATE", nil)
        assert(#timers == 1)
        fire("BANKFRAME_CLOSED")
        fire("BANKFRAME_OPENED")
        local before = reads[6001]
        settle()
        assert(reads[6001] == before, "stale broad callback read a different bank session")
    end)
end

Tests["collector.bank.events.numeric_update_rechecks_partial_text_even_after_success"] = function()
    local tip = { key = 777, ready = "Early name only" }
    local state = { tips = { [6001] = tip } }
    bankTest(state, function(settle, timers, reads, tabReads)
        fire("BANKFRAME_OPENED")
        local first = assert(Addon:Persisted("bank"))
        local before, account = tabReads(), reads[15001]
        fire("TOOLTIP_DATA_UPDATE")
        fire("TOOLTIP_DATA_UPDATE", 776)
        assert(#timers == 0)
        tip.ready, state.now = "Name and updated item detail", 200
        for _ = 1, 20 do fire("TOOLTIP_DATA_UPDATE", 777) end
        assert(#timers == 1)
        settle()
        local after = Addon:Persisted("bank")
        local detail = after.data.types[1].tabs[1].items[1].details.tooltip
        assert(after ~= first and after.capturedAt == first.capturedAt)
        assert(detail.observedAt == 200 and detail.text == tip.ready and not detail.slotDataInstanceID)
        assert(first.data.types[1].tabs[1].items[1].details.tooltip.text == "Early name only")
        assert(tabReads() == before and reads[15001] == account and reads[6001] == 2)
        fire("TOOLTIP_DATA_UPDATE", 777)
        fire("BANKFRAME_CLOSED")
        settle()
        assert(reads[6001] == 2)
    end)
end
