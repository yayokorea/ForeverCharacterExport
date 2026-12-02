local _, Addon = ...

-- Settings logic (no widgets; UI.lua only calls these). Everything is stored in SavedVariablesPerCharacter
-- (ForeverCharacterExportDB, created in Core.lua):
--   db.sections[name] = false      section switched off (a missing entry means on, so new sections default on)
--   db.detail[name]   = "full"     long text for legacy / spelldetails / planning (anything else = summary)
--   db.professions    = { maxRecipes = n, detail = "summary"|"reagents" }  read by Collectors/Professions.lua
--   db.window         = { point, relPoint, x, y, width, height }
--   db.ui             = { leftClick = "window"|"export" }
--   db.minimap        = { angle, hide }

Addon.sectionLabels = {
    character = "캐릭터", equipment = "장비", bags = "가방", bank = "은행", quests = "퀘스트", talents = "특성",
    spells = "주문서", pet = "소환수", actionbars = "행동 단축바", skills = "기술", reputation = "평판",
    currency = "화폐/명예", auras = "버프/디버프", flightpaths = "비행 경로", addons = "애드온",
    legacy = "유산(Legacy)", classstate = "직업 상태", combatdetails = "전투 상세", professions = "전문기술 제작",
    spelldetails = "주문 상세", planning = "계획(상급자/쿨다운/PvP)",
}

-- Sections with a summary/full switch. Each collector or formatter reads Addon.detail[name] (true or "full" = full).
Addon.detailSections = { "legacy", "spelldetails", "planning" }

-- Choices cycled by the UI; same limits as Collectors/Professions.lua (DEFAULT_MAX_RECIPES 15, HARD_MAX_RECIPES 200).
Addon.professionRecipeChoices = { 15, 50, 100, 200 }

local function db(self)
    return type(self.db) == "table" and self.db or nil
end

function Addon:IsSectionEnabled(name)
    local d = db(self)
    return not (d and type(d.sections) == "table" and d.sections[name] == false)
end

function Addon:SetSectionEnabled(name, enabled)
    local d = db(self)
    if not d then return false end
    if type(d.sections) ~= "table" then d.sections = {} end
    if enabled then d.sections[name] = nil else d.sections[name] = false end
    return true
end

function Addon:SetAllSections(enabled)
    for _, name in ipairs(self.order) do self:SetSectionEnabled(name, enabled) end
end

function Addon:IsDetailFull(name)
    local d = db(self)
    local value = d and type(d.detail) == "table" and d.detail[name]
    return value == true or value == "full"
end

function Addon:SetDetailFull(name, full)
    local d = db(self)
    if not d then return false end
    if type(d.detail) ~= "table" then d.detail = {} end
    d.detail[name] = full and "full" or nil
    self.detail = d.detail
    return true
end

-- Professions: the effective values are the collector defaults until the player changes something.
function Addon:ProfessionSettings()
    local d = db(self)
    local saved = d and type(d.professions) == "table" and d.professions or {}
    local maxRecipes = type(saved.maxRecipes) == "number" and saved.maxRecipes or 15
    local detail = saved.detail == "summary" and "summary" or "reagents"
    return maxRecipes, detail
end

function Addon:SetProfessionDetail(detail)
    local d = db(self)
    if not d then return false end
    if type(d.professions) ~= "table" then d.professions = {} end
    d.professions.detail = detail == "summary" and "summary" or "reagents"
    return true
end

function Addon:CycleProfessionMax()
    local d = db(self)
    if not d then return nil end
    if type(d.professions) ~= "table" then d.professions = {} end
    local current = self:ProfessionSettings()
    local choices, nextValue = self.professionRecipeChoices, nil
    for _, value in ipairs(choices) do
        if value > current then
            nextValue = value
            break
        end
    end
    d.professions.maxRecipes = nextValue or choices[1]
    return d.professions.maxRecipes
end

function Addon:LeftClickAction()
    local d = db(self)
    if d and type(d.ui) == "table" and d.ui.leftClick == "export" then return "export" end
    return "window"
end

function Addon:ToggleLeftClickAction()
    local d = db(self)
    if not d then return nil end
    if type(d.ui) ~= "table" then d.ui = {} end
    d.ui.leftClick = self:LeftClickAction() == "export" and "window" or "export"
    return d.ui.leftClick
end

-- ---------------------------------------------------------------------------------------------------------------
-- Status describes the exported report, including the saved data it actually carried.
local STATUS = {
    error = { "error", "수집 오류" },
    unsupported = { "unsupported", "미지원" },
    restricted = { "warn", "게임 읽기 제한" },
    not_collected = { "warn", "미수집" },
    empty = { "ok", "비어 있음" },
}
local UNREAD = { "error", "unsupported", "restricted", "not_collected" }

local function unreadStatus(counts)
    for _, status in ipairs(UNREAD) do
        if counts[status] > 0 then
            local partial = counts.ok + counts.empty > 0
            local level, text = unpack(STATUS[status])
            if partial and status == "unsupported" then level = "warn" end
            return level, (partial and "일부 " or "") .. text
        end
    end
end

local function age(capturedAt, reportTime)
    if type(capturedAt) ~= "number" or type(reportTime) ~= "number" or capturedAt > reportTime then
        return "시각 미상"
    end
    local seconds = math.floor(reportTime - capturedAt)
    if seconds < 60 then return seconds .. "초 전" end
    if seconds < 3600 then return math.floor(seconds / 60) .. "분 전" end
    if seconds < 86400 then return math.floor(seconds / 3600) .. "시간 전" end
    return math.floor(seconds / 86400) .. "일 전"
end

local function snapshotData(snapshot)
    return type(snapshot) == "table" and type(snapshot.data) == "table" and snapshot.data
end

-- Exclude a recognized state only from the summary counts. The collector result remains in the diagnostics.
local function explainState(counts, seen, result, status)
    if type(result) ~= "table" or result.status ~= status or seen[result] then return false end
    seen[result] = true
    if not result.info and (result.api or result.reason or result.values) then
        counts[status] = counts[status] - 1
    end
    return true
end

local function bankStatus(self, section, reportTime)
    local live = section.open and section.live
    if type(live) == "table" and type(live.readableBags) == "number" and live.readableBags > 0 then
        local level, text = unreadStatus(self:Tally(live))
        return level or "ok", text or "실시간 수집"
    end
    local snapshot = section.snapshot
    local data = snapshotData(snapshot)
    if data then
        if type(data.types) ~= "table" or #data.types == 0 then return "error", "은행 저장본 오류" end
        local _, issue = unreadStatus(self:Tally(section))
        local text = "은행 저장본 (" .. age(snapshot.capturedAt, reportTime) .. ")"
        if issue then text = text .. " · " .. issue end
        return "stale", text, live and "현재 읽기에서 은행 가방을 가져오지 못했습니다." or nil
    end
    if type(live) == "table" then
        local level, text = unreadStatus(self:Tally(live))
        if level then return level, text end
        if live.tabListOk then return "ok", "읽은 은행 탭 없음" end
        return "warn", "은행 탭 미수집"
    end
    if section.snapshotNote then return "warn", "은행 저장 미완료", section.snapshotNote end
    if section.open == false and section.snapshotState and section.snapshotState.status == "not_collected" then
        return "action", "은행 미수집", nil, "은행을 열고 다시 내보내세요."
    end
end

local function flightStatus(self, section, reportTime)
    local snapshot = section.snapshot
    local data = snapshotData(snapshot)
    if data then
        if type(data.maps) ~= "table" or #data.maps == 0 then return "error", "비행 경로 저장본 오류" end
        local _, issue = unreadStatus(self:Tally(section.lastAttempt))
        local text = "비행 경로 저장본 (" .. age(snapshot.capturedAt, reportTime) .. ")"
        if issue then text = text .. " · " .. issue end
        return "stale", text, "지도마다 저장 시각이 다를 수 있습니다."
    end
    if section.lastAttempt then
        local level, text = unreadStatus(self:Tally(section.lastAttempt))
        if level then return level, text, section.lastAttempt.reason end
    elseif type(snapshot) == "table" and snapshot.status == "not_collected" then
        return "action", "비행 경로 미수집", nil, "비행 조련사 지도를 열고 다시 내보내세요."
    end
end

local function recipeAction(self, learned, captured)
    if (learned.expectedCoverage ~= "confirmed" and learned.expectedCoverage ~= "partial")
        or type(learned.expected) ~= "table" then return end
    local open, filtered = {}, {}
    local scan = learned.lastScan
    for _, line in ipairs(learned.expected) do
        if line.capture == "missing" and not captured[line.professionID]
            and type(line.name) == "string" and line.name ~= "" then
            local name = self:Clean(line.name)
            local attempt = scan and scan.professionID == line.professionID and scan.result
            if not attempt or attempt == "external_source" or attempt == "source_not_ready" then
                open[#open + 1] = name
            elseif attempt == "active_filter" then
                filtered[#filtered + 1] = name
            end
        end
    end
    local actions = {}
    if #open > 0 then actions[#actions + 1] = table.concat(open, ", ") .. " 제작 목록을 열고 다시 내보내세요." end
    if #filtered > 0 then
        actions[#actions + 1] = table.concat(filtered, ", ") .. " 제작 목록의 필터를 해제하고 다시 내보내세요."
    end
    if #actions > 0 then return table.concat(actions, " ") end
end

local function professionStatus(self, section, reportTime)
    local learned = section.learnedRecipes
    local entries = type(learned) == "table" and learned.entries
    local captured, latest = {}, nil
    if type(entries) == "table" then
        for _, entry in ipairs(entries) do
            if type(entry) == "table" and type(entry.professionID) == "number" and type(entry.recipes) == "table" then
                captured[entry.professionID] = true
                local capturedAt = entry.capturedAt
                if type(capturedAt) == "number" and (not latest or capturedAt > latest) then latest = capturedAt end
            end
        end
    end
    local verdict = section.window and section.window.verdict
    local list = section.list
    local hasLiveList = type(list) == "table" and type(list.shown) == "number"
    local counts = self:Tally(section)
    local closed = verdict == "closed" and not hasLiveList
    if closed then
        explainState(counts, {}, section.state, "not_collected")
    end
    local level, issue = unreadStatus(counts)
    local action = closed and type(entries) == "table" and not level and recipeAction(self, learned, captured) or nil
    if type(learned) == "table" and learned.lastScan and learned.lastScan.result == "save_failed" then
        level, issue = "error", "제작법 저장 오류"
    end
    if next(captured) then
        local text = "제작법 저장본 (" .. age(latest, reportTime) .. ")"
        return "stale", issue and (text .. " · " .. issue) or text, nil, action
    end
    if closed then
        if level then return level, issue, nil, action end
        if action then return "action", "제작법 미수집", nil, action end
        if type(entries) == "table" then
            if learned.expectedCoverage == "confirmed" and type(learned.expected) == "table"
                and #learned.expected == 0 then
                return "info", "제작 가능 전문기술 없음"
            end
            return "info", "제작법 저장본 없음"
        end
        return "info", "제작 목록 닫힘", "이 보고서에는 배운 제작법 저장 상태가 없습니다."
    end
    if verdict == "conflict" then return "warn", "제작 창 상태 충돌", section.state and section.state.reason end
    if level then return level, issue end
    if hasLiveList and list.shown == 0 then
        return "info", "표시된 제작법 없음", "선택한 전문기술 창의 필터가 적용된 결과입니다."
    end
end

local function knownGaps(self, name, section, counts)
    local seen = {}
    local vitals = name == "character" and section.vitals or name == "pet" and section
    local note, detail
    if type(vitals) == "table" then
        local health = explainState(counts, seen, vitals.health, "restricted")
        local power = explainState(counts, seen, vitals.power, "restricted")
        if health or power then
            local field = health and power and "현재 생명력·자원" or health and "현재 생명력" or "현재 자원"
            note, detail = field .. " 제한", "게임이 이 현재값을 애드온에 공개하지 않았습니다."
        end
    end
    if name == "character" and type(section.played) == "table" and section.played.api == "event TIME_PLAYED_MSG"
        and explainState(counts, seen, section.played, "not_collected") then
        if snapshotData(section.playedStale) then
            return note or "플레이 시간 저장본", (detail and (detail .. " ") or "")
                .. "플레이 시간은 이전에 저장한 값입니다."
        end
        return note or "플레이 시간 미수집 (선택)", (detail and (detail .. " ") or "")
            .. "플레이 시간은 /fce played 또는 /played로 요청할 수 있습니다."
    elseif name == "classstate" and type(section.power) == "table" then
        local power = section.power
        if explainState(counts, seen, power.mana, "restricted") then
            if type(power.manaType) == "number" and self:Val(power.primary) == power.manaType then
                return "현재 마나 제한 (주 자원)", "마나는 캐릭터 구역의 주 자원과 같은 값입니다."
            end
            return "현재 마나 제한", "게임이 이 현재값을 애드온에 공개하지 않았습니다."
        end
    elseif name == "planning" and type(section.trainer) == "table" and section.trainer.open == false then
        explainState(counts, seen, section.trainer.state, "not_collected")
        return "교관 목록 미수집 (선택)", "교관 목록은 창을 연 상태에서만 관측하는 선택 데이터입니다."
    elseif name == "spelldetails" then
        local missing, blank
        local function check(description)
            if type(description) ~= "table" or description.api ~= "C_Spell.GetSpellDescription" then return end
            local reason = description.reason or ""
            local wasBlank = reason:find("API returned an empty string", 1, true)
            if (wasBlank or reason:find("documented: spell not found", 1, true))
                and explainState(counts, seen, description, "not_collected") then
                missing, blank = true, blank or wasBlank
            end
        end
        for _, spell in ipairs(section.spells or {}) do check(spell.description) end
        for _, item in ipairs(section.items or {}) do check(item.spellDescription) end
        if missing then
            return "일부 주문 설명 없음", blank and "API가 빈 설명을 반환했습니다. 이후에도 비어 있을 수 있습니다."
                or "API가 해당 주문 설명을 반환하지 않았습니다."
        end
    end
    return note, detail
end

local WINDOW_STATUS = { bank = bankStatus, flightpaths = flightStatus, professions = professionStatus }

local function sectionStatus(self, name, section, reportTime)
    if type(section) ~= "table" then return "warn", "아직 수집 안 함" end
    if section.disabled then return "off", "꺼짐" end
    local bareStatus = STATUS[section.status]
    if bareStatus then return bareStatus[1], bareStatus[2], section.reason end
    local windowStatus = WINDOW_STATUS[name]
    if windowStatus then
        local level, text, reason, action = windowStatus(self, section, reportTime)
        if level then return level, text, reason, action end
    end
    local counts = self:Tally(section)
    local note, reason = knownGaps(self, name, section, counts)
    local level, text = unreadStatus(counts)
    if level then
        -- Keep a real failure visible even when the same section has an expected gap.
        return level, text, note and (note .. ". " .. reason) or nil
    end
    if note then return "info", note, reason end
    if counts.ok == 0 and counts.empty > 0 then return "ok", "비어 있음" end
    return "ok", "정상"
end

-- One entry per section in Addon.order, with an optional explanation for the report.
function Addon:SectionSummary(report)
    local result = {}
    local sections = report and report.sections or {}
    local reportTime = report and (self:Val(report.finishedAt) or self:Val(report.startedAt))
    for _, name in ipairs(self.order) do
        local level, text, reason = sectionStatus(self, name, sections[name], reportTime)
        result[#result + 1] = { name = name, level = level, text = text, reason = reason }
    end
    return result
end

function Addon:NeedsAction(report)
    local result = {}
    local sections = report and report.sections or {}
    for _, name in ipairs(self.order) do
        if WINDOW_STATUS[name] and self:IsSectionEnabled(name) then
            local _, _, _, action = sectionStatus(self, name, sections[name])
            if action then result[#result + 1] = action end
        end
    end
    return result
end
