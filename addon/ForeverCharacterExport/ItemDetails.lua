local _, Addon = ...

-- Build 71139: TooltipInfoDocumentation.lua (GetBagItem, GetHyperlink), ItemDocumentation.lua
-- (GetItemInfo returns sellPrice at 11 and bindType at 14; GetItemStats takes the exact item link).
-- Camelot/BankFrame.lua uses SetBagItem for bank tabs too. Auctionator's v1 API takes caller ID and item link.
local function normalizeTooltip(self, result)
    local data = self:Val(result)
    if not data then return result end
    local lines, hasText = {}, false
    for _, row in ipairs(data.lines) do
        if type(row) ~= "table" then
            return { status = "error", api = result.api, reason = "unexpected tooltip row" }
        end
        local left = type(row.leftText) == "string" and self:Clean(row.leftText) or ""
        local right = type(row.rightText) == "string" and self:Clean(row.rightText) or ""
        if not left:find("%S") then left = "" end
        if right:find("%S") then left = left ~= "" and (left .. " | " .. right) or right end
        if left ~= "" then hasText = true end
        lines[#lines + 1] = left
    end
    if not hasText then
        return { status = "not_collected", api = result.api, reason = "tooltip returned without text" }
    end
    return { status = "ok", api = result.api, text = table.concat(lines, "\n") }
end

local function readTooltip(self, item, bagID)
    local raw = self:ReadTooltipLines("C_TooltipInfo.GetBagItem", bagID, item.slot)
    local slot = normalizeTooltip(self, raw)
    local result = slot
    if item.link and (slot.status == "unsupported" or slot.status == "not_collected") then
        local linked = normalizeTooltip(self, self:ReadTooltipLines("C_TooltipInfo.GetHyperlink", item.link))
        if linked.status == "ok" then result = linked end
    end
    local data = raw.values and raw.values[1]
    local id = type(data) == "table" and data.dataInstanceID
    -- The guarded slot request ID is only for event correlation, not item identity. Never take it from the link.
    if type(id) == "number" and id == id and id > -math.huge and id < math.huge then
        result.slotDataInstanceID = id
    end
    result.slotPending = slot.status == "not_collected" or nil
    return result
end

-- Only successful, exact-link facts are reusable. No row/slot identity, mutable tooltip,
-- failed read or report output goes into this capture-local table.
function Addon:ItemFact(memo, link, key, api, ...)
    local facts = memo and type(link) == "string" and link ~= "" and memo[link]
    if facts and facts[key] then return facts[key] end
    local result = self:Probe(api, ...)
    if memo and type(link) == "string" and link ~= "" and result.status == "ok" then
        local first = self:Val(result)
        local valid = (key == "stats" and type(first) == "table")
            or (key == "info" and type(self:Val(result, 11)) == "number" and type(self:Val(result, 14)) == "number")
            or (key == "auction" and type(first) == "number" and first >= 0 and first < math.huge and first % 1 == 0)
            or (key == "level" and type(first) == "number") or (key == "type" and type(first) == "number")
        if valid then
            facts = facts or {}
            memo[link], facts[key] = facts, result
        end
    end
    return result
end

function Addon:ReadContainerItemDetails(item, bagID, memo, correlate)
    local tooltip = readTooltip(self, item, bagID)
    if not correlate then tooltip.slotDataInstanceID = nil end
    local info = self:ItemFact(memo, item.link, "info", "C_Item.GetItemInfo", item.link or item.itemID)
    local vendor, bindType = self:Val(info, 11), self:Val(info, 14)
    local stats, auction
    if item.link then
        stats = self:ItemFact(memo, item.link, "stats", "C_Item.GetItemStats", item.link)
        auction = self:ItemFact(memo, item.link, "auction", "Auctionator.API.v1.GetAuctionPriceByItemLink", self.name,
            item.link)
        if auction.status == "unsupported" then
            auction = nil
        elseif auction.status == "not_collected" and auction.values then
            auction.reason = "no cached price for this item link"
            auction.info = true
        end
    end
    -- Keep the useful fields and the API failure state, without caching the rest of GetItemInfo's returns.
    return {
        tooltip = tooltip, stats = stats,
        vendor = vendor, bindType = bindType,
        infoState = info.status ~= "ok" and info or nil,
        auction = auction,
    }
end

local function writePrice(self, out, label, value, state)
    if type(value) == "number" and value >= 0 and value == math.floor(value) and value < math.huge then
        out:Add("    " .. label .. ": " .. value .. " copper each")
    else
        out:Add("    " .. label .. ": " .. (self:Describe(state) or "<error: unexpected price>"))
    end
end

local function bindTypeText(self, details)
    local value = details.bindType
    if type(value) ~= "number" then return self:Describe(details.infoState) or "<not_collected>" end
    local types = type(Enum) == "table" and Enum.ItemBind
    if type(types) == "table" then
        for name, id in pairs(types) do
            if value == id then return name .. " (" .. value .. ")" end
        end
    end
    return tostring(value)
end

function Addon:ContainerItemDetailText(item)
    local details = item.details
    if not details then return "    Item details: <not_collected: snapshot predates item details>" end
    local out = self:NewWriter()
    local bind = item.bound == nil and "<not_collected>" or tostring(item.bound)
    out:Add("    Bound (slot): " .. bind .. " | Bind type (item data): " .. bindTypeText(self, details))
    writePrice(self, out, "Vendor sell price", item.noValue and 0 or details.vendor, details.infoState)
    if details.auction then
        writePrice(self, out, "Auctionator last scan", self:Val(details.auction), details.auction)
    end
    local stats = self:Val(details.stats)
    if type(stats) == "table" then
        local entries = {}
        for label, value in pairs(stats) do
            if type(value) == "number" then entries[#entries + 1] = self:Clean(tostring(label)) .. "=" .. value end
        end
        table.sort(entries)
        out:Add("    Stats: " .. (#entries > 0 and table.concat(entries, ", ") or "<empty: no API stats>"))
    else
        out:Add("    Stats: " .. (self:Describe(details.stats) or "<error: unexpected stats data>"))
    end
    local tooltip = details.tooltip
    if tooltip.status == "ok" then
        local source = tooltip.api == "C_TooltipInfo.GetHyperlink" and " (item link)" or ""
        local at = tooltip.observedAt and (" (slot rechecked " .. self:Date(tooltip.observedAt) .. ")") or ""
        out:Add("    Tooltip" .. source .. at .. ":\n      " .. tooltip.text:gsub("\n", "\n      "))
    else
        out:Add("    Tooltip: " .. self:Describe(tooltip))
    end
    return out:Output()
end
