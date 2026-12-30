local _, Addon = ...

-- Blizzard_Statistics/Camelot/StatisticsFrame.lua:112-140 (71139 and 71619).
-- Achievement_Category and Achievement DB2, both builds (see docs/architecture.md).
-- This category also contains unrelated hidden achievements, including Has Died.
local CATEGORY = 14821
local bosses = {}
for _, id in ipairs({
    1092, 1093, 1094, 1095, 1096, 1097, 1098, 6137, 6139, 6140, 6141, 6142, 6143, 6144, 6145, 6146,
    6786, 15027, 15028, 15029, 15030, 15031, 63570, 63571, 63572, 63573, 63574, 63575, 63580, 63581,
    63589, 63590, 63592, 63593,
}) do bosses[id] = id end
bosses[15031] = 1097 -- Both records describe Baron Rivendare in Stratholme.

local unrelated = {
    [15329] = true, [15330] = true, [15332] = true, [15333] = true, [15334] = true, [15335] = true,
    [15578] = true, [19563] = true,
}

local function containsCategory(list)
    if type(list) ~= "table" then return false end
    for key, id in pairs(list) do
        if type(key) == "number" and id == CATEGORY then return true end
    end
    return false
end

local function collect(self)
    local categories = self:Probe("GetStatisticsCategoryList")
    if categories.status ~= "ok" then return categories end
    if not containsCategory(self:Val(categories)) then
        return self:State("not_collected", "Boss Kills category unavailable")
    end
    local count = self:Probe("GetCategoryNumAchievements", CATEGORY)
    if count.status ~= "ok" then return count end
    local n = self:Val(count)
    if type(n) ~= "number" or n < 0 or n > 1000 or n ~= math.floor(n) then
        return self:State("error", "unexpected Boss Kills statistic count")
    end
    if n == 0 then return self:State("empty", "no Boss Kills statistics returned") end

    local section = { rows = {}, total = 0, issues = {} }
    local byBoss = {}
    local function issue(result)
        section.issues[#section.issues + 1] = result
    end
    for i = 1, n do
        local stat = self:Probe("GetStatistic", CATEGORY, i)
        local skip, id = self:Val(stat, 2), self:Val(stat, 3)
        if stat.status ~= "ok" then
            issue(stat)
            if stat.status == "unsupported" then break end
        elseif not skip then
            local key = bosses[id]
            local raw = self:Val(stat)
            local value = tonumber(raw)
            if type(id) ~= "number" then
                issue(self:State("error", "missing statistic ID"))
            elseif not key and not unrelated[id] then
                issue(self:State("not_collected", "unverified statistic ID " .. id))
            elseif key and raw ~= "--" then
                if not value or value < 0 or value == math.huge or value ~= math.floor(value) then
                    issue(self:State("not_collected", "unreadable boss kill count"))
                elseif value > 0 then
                    local row = byBoss[key]
                    if not row then
                        row = { id = id, kills = 0 }
                        byBoss[key] = row
                        section.rows[#section.rows + 1] = row
                    end
                    -- Duplicate statistics can overlap. Never add them together.
                    if value > row.kills then
                        section.total = section.total + value - row.kills
                        row.id, row.kills = id, value
                    end
                end
            end
        end
    end
    if #section.rows == 0 and #section.issues == 0 then
        return self:State("empty", "no positive boss kill statistics reported")
    end
    if self:IsDetailFull("bosskills") then
        for _, row in ipairs(section.rows) do
            local info = self:Probe("GetAchievementInfo", row.id)
            local name = self:Val(info, 2)
            if type(name) == "string" and name ~= "" then
                row.name = name
            else
                row.failure = info.status ~= "ok" and info or self:State("not_collected", "missing boss name")
            end
        end
    end
    return section
end

Addon:RegisterCollector("bosskills", collect, function(self, section, out)
    if #section.issues > 0 then
        out:State("Incomplete statistics (" .. #section.issues .. " unreadable)", section.issues[1])
        if #section.rows == 0 then return end
    end
    out:KV("Unique bosses defeated", #section.rows)
    out:KV("Total recorded kills", section.total)
    if self:IsDetailFull("bosskills") then
        for _, row in ipairs(section.rows) do
            local label = row.name and self:Clean(row.name) or ("Statistic " .. row.id)
            out:Add("- " .. label .. ": " .. row.kills .. (row.failure and " " .. self:Describe(row.failure) or ""))
        end
    end
end)
