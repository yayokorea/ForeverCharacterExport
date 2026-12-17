local _, Addon = ...
-- luacheck: read globals MAX_REPUTATION_REACTION

-- Reputation list as the Camelot reputation panel reads it (Camelot/ReputationFrame.lua:165-210):
-- C_Reputation.GetNumFactions() visible rows, C_Reputation.GetFactionDataByIndex(i) per row.
-- Collapsed headers hide their children; expanding them is a UI state change, so it is reported instead.
-- Declared ReputationSortType enum (ReputationInfoDocumentation.lua:328-338).
local SORT_NAMES = { [0] = "None", [1] = "Account", [2] = "Character" }

-- A nil return documented as "nothing" (Nilable = true) becomes a real empty state instead of unresolved.
local function nilMeansEmpty(result, reason)
    if type(result) == "table" and result.status == "not_collected" and type(result.values) == "table" then
        return { status = "empty", api = result.api, reason = reason }
    end
    return result
end

local function isCount(value)
    return type(value) == "number" and value >= 0 and value == math.floor(value)
end

-- Camelot/ReputationFrame.lua: GetReputationTypeFromElementData checks friendship first, then major.
-- Paragon is a separate reward overlay (ReputationUtil.AddParagonRewardsToTooltip).
local function readKind(self, row, id)
    if type(id) ~= "number" or id <= 0 then return end
    row.friend = nilMeansEmpty(self:ProbeFields("C_GossipInfo.GetFriendshipReputation",
        { "friendshipFactionID", "reaction", "reactionThreshold", "nextThreshold", "standing" }, id), "no friendship")
    local friend = self:Val(row.friend)
    if type(friend) == "table" and type(friend.friendshipFactionID) == "number" and friend.friendshipFactionID > 0 then
        row.kind = "friendship"
    elseif row.friend.status == "empty" or (type(friend) == "table" and friend.friendshipFactionID == 0) then
        row.major = self:Probe("C_Reputation.IsMajorFaction", id)
        local major = self:Val(row.major)
        if major == false then
            row.kind = "standard"
        elseif major == true then
            row.kind = "renown"
            row.renown = self:ProbeFields("C_MajorFactions.GetMajorFactionData",
                { "renownLevel", "renownLevelThreshold", "renownReputationEarned" }, id)
            row.maxRenown = self:Probe("C_MajorFactions.HasMaximumRenown", id)
        end
    end
    row.paragon = self:Probe("C_Reputation.IsFactionParagonForCurrentPlayer", id)
    if self:Val(row.paragon) == true then row.paragonInfo = self:Probe("C_Reputation.GetFactionParagonInfo", id) end
end

local function progress(parts, low, high, current)
    if type(low) == "number" and type(high) == "number" and type(current) == "number" and high > low then
        parts[#parts + 1] = "progress=" .. (current - low) .. "/" .. (high - low)
    else
        parts[#parts + 1] = "progress=unknown"
    end
end

local function standingParts(self, section, row, data)
    local parts = {}
    if row.kind == "standard" then
        local reaction = data.reaction
        local text = self:Val(section.standingText[reaction])
        local standing = "standing=" .. self:Fmt(reaction)
        if type(text) == "string" then standing = standing .. " (" .. self:Clean(text) .. ")" end
        local capped = type(MAX_REPUTATION_REACTION) == "number" and reaction == MAX_REPUTATION_REACTION
        parts[1] = standing .. (capped and " [max reaction]" or "")
        local low, high, current = data.currentReactionThreshold, data.nextReactionThreshold, data.currentStanding
        if not capped then progress(parts, low, high, current) end
        parts[#parts + 1] = "value=" .. self:Fmt(current) .. " range=" .. self:Fmt(low) .. ".." .. self:Fmt(high)
    elseif row.kind == "friendship" then
        local f = self:Val(row.friend)
        parts[1] = "friendship=" .. self:Fmt(f.reaction)
        if f.nextThreshold == nil then parts[#parts + 1] = "[max friendship rank]"
        else progress(parts, f.reactionThreshold, f.nextThreshold, f.standing) end
    elseif row.kind == "renown" then
        local f = self:Val(row.renown)
        parts[1] = "renown=" .. (type(f) == "table" and self:Fmt(f.renownLevel)
            or self:Describe(row.renown) or "unknown")
        if self:Val(row.maxRenown) == true then parts[#parts + 1] = "[max renown]"
        elseif type(f) == "table" then progress(parts, 0, f.renownLevelThreshold, f.renownReputationEarned) end
    else
        parts[1] = "reputation type unknown; raw reaction=" .. self:Fmt(data.reaction)
            .. " raw standing=" .. self:Fmt(data.currentStanding)
    end
    if row.paragonInfo then
        local v, threshold = self:Val(row.paragonInfo), self:Val(row.paragonInfo, 2)
        parts[#parts + 1] = "paragon total=" .. self:Fmt(v) .. " reward threshold=" .. self:Fmt(threshold)
            .. " reward pending=" .. self:Fmt(self:Val(row.paragonInfo, 4))
    end
    return parts
end

Addon:RegisterCollector("reputation", function(self)
    local section = {}
    local size = self:Probe("C_Reputation.GetNumFactions")
    section.count = size
    section.sortType = self:Probe("C_Reputation.GetReputationSortType")
    section.legacyShown = self:Probe("C_Reputation.AreLegacyReputationsShown")
    section.watched = nilMeansEmpty(self:Probe("C_Reputation.GetWatchedFactionData"),
        "no faction is watched (declared nilable return)")
    section.gender = self:Probe("UnitSex", "player")
    section.rows = {}
    section.standingText = {}
    section.collapsed = {}

    if size.status ~= "ok" then
        return section
    end
    local total = size.values[1]
    if not isCount(total) then
        section.count = self:State("error", "GetNumFactions returned an unexpected value")
        section.count.api = size.api
        return section
    end
    if total == 0 then
        section.count = self:State("empty", "GetNumFactions returned 0")
        section.count.api = size.api
        return section
    end

    local gender = self:Val(section.gender, 1)
    for index = 1, total do
        local row = { index = index }
        row.data = self:Probe("C_Reputation.GetFactionDataByIndex", index)
        local data = self:Val(row.data, 1)
        if type(data) == "table" and data.isHeader ~= true then
            row.active = self:Probe("C_Reputation.IsFactionActive", index)
        end
        if type(data) == "table" and data.isHeader == true and data.isCollapsed == true then
            section.collapsed[#section.collapsed + 1] = { index = index, factionID = data.factionID }
        end
        if type(data) == "table" and (not data.isHeader or data.isHeaderWithRep == true) then
            readKind(self, row, data.factionID)
        end
        -- Readable standing text: the Camelot UI looks up the global string FACTION_STANDING_LABEL<reaction>
        -- through GetText(token, gender) (Camelot/ReputationFrame.lua:524).
        if row.kind == "standard" and type(data.reaction) == "number"
            and (data.isHeader ~= true or data.isHeaderWithRep == true)
            and section.standingText[data.reaction] == nil then
            section.standingText[data.reaction] =
                self:Probe("GetText", "FACTION_STANDING_LABEL" .. data.reaction, gender)
        end
        section.rows[index] = row
    end
    return section
end, function(self, section, out)
    local function label(data)
        local name = type(data.name) == "string" and self:Clean(data.name) or "<name unreadable>"
        return name .. " (" .. (type(data.factionID) == "number" and data.factionID or "?") .. ")"
    end

    out:Result("rows", section.count)
    if section.count.status ~= "ok" then
        return
    end
    if self:Val(section.sortType) ~= 0 then
        out:Result("sort type", section.sortType, function(v)
            return tostring(v) .. (SORT_NAMES[v] and (" (" .. SORT_NAMES[v] .. ")") or "")
        end)
    end
    out:Result("legacy reputations shown", section.legacyShown)
    if section.watched.status ~= "empty" then
        out:Result("watched", section.watched, function(v)
            return type(v) == "table" and label(v) or self:Fmt(v)
        end)
    end

    local headers, factions, failedRows = 0, 0, 0
    local activeFailure, activeFailures = nil, 0
    local textFailure = {}
    for _, row in ipairs(section.rows) do
        local data = self:Val(row.data, 1)
        if type(data) ~= "table" then
            failedRows = failedRows + 1
        elseif data.isHeader == true then
            headers = headers + 1
        else
            factions = factions + 1
        end
        if row.active and row.active.status ~= "ok" then
            activeFailures = activeFailures + 1
            activeFailure = activeFailure or self:Describe(row.active)
        end
    end
    for reaction, result in pairs(section.standingText) do
        if result.status ~= "ok" or type(self:Val(result, 1)) ~= "string" then
            local tag = self:Describe(result) or "<not_collected: not a string>"
            textFailure[#textFailure + 1] = reaction .. " " .. tag
        end
    end
    table.sort(textFailure)
    out:Add("counts: " .. factions .. " factions, " .. headers .. " headers, " .. failedRows .. " unreadable rows")
    if #textFailure > 0 then
        out:Add("standing text unavailable for reaction: " .. table.concat(textFailure, "; "))
    end
    if activeFailure then
        out:Add("active flag unavailable on " .. activeFailures .. " rows: " .. activeFailure)
    end
    if #section.collapsed > 0 then
        out:Add("completeness: INCOMPLETE - " .. #section.collapsed
            .. " collapsed header(s) hide their children")
    end

    for _, row in ipairs(section.rows) do
        local data = self:Val(row.data, 1)
        if type(data) ~= "table" then
            out:Add("#" .. row.index .. ": " .. (self:Describe(row.data) or "<not_collected: row is not a table>"))
        else
            local isHeader = data.isHeader == true
            if isHeader then
                out:Add((data.isChild == true and "#### " or "### ") .. label(data))
                if data.isCollapsed == true then
                    out:Add("  <not_collected: header collapsed; children hidden, not expanded>")
                end
            end
            if not isHeader or data.isHeaderWithRep == true then
                local parts = standingParts(self, section, row, data)
                if data.isWatched == true then parts[#parts + 1] = "watched" end
                if data.atWarWith == true then parts[#parts + 1] = "at war" end
                if data.canToggleAtWar == true then parts[#parts + 1] = "can toggle war" end
                if self:Val(row.active) == false then parts[#parts + 1] = "inactive/hidden" end
                if data.isAccountWide == true then parts[#parts + 1] = "account-wide" end
                if data.hasBonusRepGain == true then parts[#parts + 1] = "bonus reputation gain" end
                out:Add((isHeader and "  header rep " or "- ") .. (isHeader and "" or label(data) .. ": ")
                    .. table.concat(parts, " "))
            end
        end
    end
end)
