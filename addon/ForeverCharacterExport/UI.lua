local _, Addon = ...
-- luacheck: read globals Minimap GameTooltip GetCursorPosition GameFontHighlight GameFontHighlightSmall
-- luacheck: globals SLASH_FOREVERCHARACTEREXPORT1 SLASH_FOREVERCHARACTEREXPORT2

-- Widget evidence in references/upstream/Interface/AddOns:
--  * Blizzard_APIDocumentationGenerated/SimpleFrameAPIDocumentation.lua: movement, sizing and user placement.
--    StartMoving/StartSizing/StopMovingOrSizing are protected APIs used only on our ordinary frame.
--    SimpleEditBoxAPIDocumentation.lua: multiline, unrestricted text length, focus and selection.
--  * Blizzard_SharedXML/SecureScrollTemplates.xml:44 defines UIPanelScrollFrameTemplate, loaded by SharedXML.toc
--    and used by this addon's 0.3.0 UI. Its wheel-only fallback uses EnableMouseWheel (fallback only, UNVERIFIED).
--    Blizzard_UIPanels_Game/Mainline/QuestMapFrame.lua:1034,1379,1896 shows scroll offsets and measured wrapped text.
--  * Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:1642 shows the native resize handle and mouse scripts.
--    Shared/Button/CheckButtonTemplates.xml:42 defines the checkbox art, including active and highlight textures.
--  * Blizzard_MainMenuBarBagButtons/Shared/MainMenuBarBagButtons.lua:187 uses solid native textures, and
--    Blizzard_FrameXMLUtil/Mainline/QuestUtils.lua:292–300 sets button state textures. Stock font objects follow
--    the client's locale, including koKR.

local WINDOW = { width = 748, height = 562, minWidth = 610, minHeight = 420, maxWidth = 1700, maxHeight = 1300 }
local PAD, ROW_HEIGHT, STATUS_X = 18, 40, 185
local COLOR = {
    window = { 0.088, 0.093, 0.102, 1 },
    header = { 0.118, 0.123, 0.132, 1 },
    border = { 0.24, 0.25, 0.27, 1 },
    line = { 0.18, 0.19, 0.21, 1 },
    panel = { 0.058, 0.063, 0.072, 1 },
    stripe = { 0.106, 0.111, 0.121, 1 },
    notice = { 0.14, 0.123, 0.097, 1 },
    accent = { 0.76, 0.65, 0.47, 1 },
    text = { 0.92, 0.91, 0.88, 1 },
    muted = { 0.66, 0.68, 0.71, 1 },
    button = { 0.157, 0.164, 0.177, 1 },
    primary = { 0.34, 0.27, 0.17, 1 },
    hover = { 1, 0.92, 0.74, 0.09 },
    pressed = { 0, 0, 0, 0.27 },
}
local LEVELS = {
    ok = { 0.65, 0.79, 0.67 }, off = COLOR.muted, info = { 0.67, 0.76, 0.86 },
    warn = { 0.91, 0.75, 0.46 }, error = { 0.94, 0.59, 0.56 }, unsupported = { 0.81, 0.69, 0.78 },
    stale = { 0.82, 0.73, 0.58 }, action = { 0.97, 0.8, 0.49 },
}
local TITLES = {
    report = "내보내기 결과",
    diag = "원본 진단 (Raw)",
    last = "직전 보고서 (이전 수집본)",
    help = "도움말",
}
local ANCHORS = {
    TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
    BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}

local function texture(parent, color, layer, inset, sublevel)
    local region = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel)
    if inset then
        region:SetPoint("TOPLEFT", inset, -inset)
        region:SetPoint("BOTTOMRIGHT", -inset, inset)
    else
        region:SetAllPoints()
    end
    region:SetColorTexture(unpack(color))
    return region
end

local function surface(frame, color, edge)
    texture(frame, edge or COLOR.line)
    return texture(frame, color, "BACKGROUND", 1, 1)
end

local function makeButton(parent, label, width, height, onClick, primary)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    button.fill = surface(button, primary and COLOR.primary or COLOR.button, primary and COLOR.accent or nil)
    button:SetHighlightTexture(texture(button, COLOR.hover, "HIGHLIGHT", 1))
    button:SetPushedTexture(texture(button, COLOR.pressed, "ARTWORK", 1))
    button:SetNormalFontObject(height >= 27 and GameFontHighlight or GameFontHighlightSmall)
    button:SetText(label)
    button:SetScript("OnClick", onClick)
    return button
end

local function makeLabel(parent, text, color, font)
    local label = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    label:SetText(text)
    label:SetTextColor(unpack(color or COLOR.text))
    label:SetJustifyH("LEFT")
    return label
end

local function separator(parent, y)
    local line = texture(parent, COLOR.line, "BORDER")
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", PAD, y)
    line:SetPoint("TOPRIGHT", -PAD, y)
    line:SetHeight(1)
end

local function makeScroll(name, parent)
    local ok, scroll = pcall(CreateFrame, "ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
    if ok and scroll then return scroll end
    scroll = CreateFrame("ScrollFrame", nil, parent)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(source, delta)
        local target = source:GetVerticalScroll() - delta * 40
        source:SetVerticalScroll(math.max(0, math.min(source:GetVerticalScrollRange(), target)))
    end)
    return scroll
end

local function validNumber(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function Addon:SaveWindow()
    local frame, db = self.window, self.db
    if not frame or type(db) ~= "table" then return end
    local point, _, relPoint, x, y = frame:GetPoint()
    if ANCHORS[point] and validNumber(x) and validNumber(y) then
        db.window = { point = point, relPoint = relPoint or point, x = x, y = y,
            width = frame:GetWidth(), height = frame:GetHeight() }
    end
end

local function screenLimit(size, limit)
    return size > 0 and math.min(size, limit) or limit
end

local function clampSize(frame, width, height)
    -- The window inherits UIParent's scale, so these dimensions and the bounds share one coordinate space.
    local maxWidth = screenLimit(UIParent:GetWidth(), WINDOW.maxWidth)
    local maxHeight = screenLimit(UIParent:GetHeight(), WINDOW.maxHeight)
    local minWidth = math.min(WINDOW.minWidth, maxWidth)
    local minHeight = math.min(WINDOW.minHeight, maxHeight)
    frame:SetResizeBounds(minWidth, minHeight, maxWidth, maxHeight)
    frame:SetSize(math.max(minWidth, math.min(maxWidth, width)), math.max(minHeight, math.min(maxHeight, height)))
end

local function applyGeometry(self, frame)
    local saved = self.db and self.db.window
    if type(saved) ~= "table" then saved = {} end
    clampSize(frame, validNumber(saved.width) and saved.width or WINDOW.width,
        validNumber(saved.height) and saved.height or WINDOW.height)
    if ANCHORS[saved.point] and validNumber(saved.x) and validNumber(saved.y) then
        local relative = ANCHORS[saved.relPoint] and saved.relPoint or saved.point
        frame:SetPoint(saved.point, UIParent, relative, saved.x, saved.y)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

local function selectResult(edit)
    edit:SetFocus()
    edit:HighlightText()
end

local function showView(ui, view)
    if view == "settings" then
        ui.edit:ClearFocus()
        ui.main:Hide()
        ui.settings:Show()
    else
        ui.settings:Hide()
        ui.main:Show()
    end
    ui.resultTab.fill:SetColorTexture(unpack(view == "settings" and COLOR.button or COLOR.primary))
    ui.settingsTab.fill:SetColorTexture(unpack(view == "settings" and COLOR.primary or COLOR.button))
end

local function buildHeader(self, frame, ui)
    local header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(51)
    texture(header, COLOR.header)
    local rule = texture(header, COLOR.accent, "BORDER")
    rule:ClearAllPoints()
    rule:SetPoint("TOPLEFT")
    rule:SetPoint("TOPRIGHT")
    rule:SetHeight(2)

    local title = makeLabel(header, "포에버 캐릭터 내보내기", COLOR.text, "GameFontHighlightLarge")
    title:SetPoint("LEFT", PAD, 0)
    local close = makeButton(header, "×", 28, 28, function() frame:Hide() end)
    close:SetPoint("RIGHT", -12, 0)
    ui.settingsTab = makeButton(header, "설정", 64, 28, function()
        showView(ui, "settings")
        self:RefreshSettingsUI()
    end)
    ui.settingsTab:SetPoint("RIGHT", close, "LEFT", -10, 0)
    ui.resultTab = makeButton(header, "결과", 64, 28, function() showView(ui, "result") end)
    ui.resultTab:SetPoint("RIGHT", ui.settingsTab, "LEFT", -4, 0)

    local gesture
    local function stop()
        if not gesture then return end
        gesture = nil
        frame:StopMovingOrSizing()
        frame:SetUserPlaced(false)
        self:SaveWindow()
    end
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        gesture = "move"
        frame:StartMoving()
    end)
    header:SetScript("OnDragStop", stop)

    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    local art = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"
    grip:SetNormalTexture(art .. "Up")
    grip:SetHighlightTexture(art .. "Highlight")
    grip:SetPushedTexture(art .. "Down")
    grip:SetScript("OnMouseDown", function(_, mouse)
        if mouse ~= "LeftButton" then return end
        gesture = "size"
        frame:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function(_, mouse)
        if mouse == "LeftButton" and gesture == "size" then stop() end
    end)
    frame:SetScript("OnHide", function()
        stop()
        ui.edit:ClearFocus()
    end)
end

local function buildMain(self, frame, ui)
    local main = CreateFrame("Frame", nil, frame)
    main:SetPoint("TOPLEFT", 0, -52)
    main:SetPoint("BOTTOMRIGHT")
    ui.main = main

    local export = makeButton(main, "내보내기", 112, 32, function() self:Run("report") end, true)
    export:SetPoint("TOPLEFT", PAD, -14)
    ui.select = makeButton(main, "결과 선택", 100, 32, function() selectResult(ui.edit) end)
    ui.select:SetPoint("LEFT", export, "RIGHT", 8, 0)
    ui.updated = makeLabel(main, "", COLOR.muted)
    ui.updated:SetPoint("RIGHT", main, "TOPRIGHT", -PAD, -30)
    ui.updated:SetPoint("LEFT", ui.select, "RIGHT", 14, 0)
    ui.updated:SetJustifyH("RIGHT")

    local panel = CreateFrame("Frame", nil, main)
    panel:SetPoint("TOPLEFT", PAD, -60)
    ui.resultPanel = panel
    surface(panel, COLOR.panel)
    ui.title = makeLabel(panel, TITLES.report, COLOR.accent, "GameFontHighlight")
    ui.title:SetPoint("TOPLEFT", 12, -10)
    local copy = makeLabel(panel, "복사  Ctrl+C", COLOR.muted)
    copy:SetPoint("TOPRIGHT", -12, -12)

    local scroll = makeScroll("ForeverCharacterExportResultScroll", panel)
    scroll:SetPoint("TOPLEFT", 12, -36)
    scroll:SetPoint("BOTTOMRIGHT", -30, 10)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetSize(1, 1)
    edit:SetFontObject("ChatFontNormal")
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    edit:SetScript("OnEscapePressed", function() frame:Hide() end)
    scroll:SetScrollChild(edit)
    ui.scroll, ui.edit = scroll, edit
    frame.edit = edit

    ui.empty = makeLabel(panel, "내보내기를 눌러 캐릭터 보고서를 만드세요.", COLOR.muted, "GameFontHighlight")
    ui.empty:SetPoint("TOPLEFT", 14, -46)

    local notice = CreateFrame("Frame", nil, main)
    notice:SetPoint("BOTTOMLEFT", PAD, 16)
    notice:SetPoint("BOTTOMRIGHT", -PAD, 16)
    ui.notice = notice
    surface(notice, COLOR.notice, COLOR.primary)
    ui.noticeTitle = makeLabel(notice, "", COLOR.accent)
    ui.noticeTitle:SetPoint("TOPLEFT", 12, -8)
    local noticeScroll = makeScroll("ForeverCharacterExportNoticeScroll", notice)
    noticeScroll:SetPoint("TOPLEFT", 12, -27)
    noticeScroll:SetPoint("BOTTOMRIGHT", -30, 8)
    local noticeBody = CreateFrame("Frame", nil, noticeScroll)
    noticeBody:SetSize(1, 1)
    noticeScroll:SetScrollChild(noticeBody)
    ui.actions = makeLabel(noticeBody, "", COLOR.text)
    ui.actions:SetJustifyV("TOP")
    ui.actions:SetPoint("TOPLEFT")
    ui.actions:SetPoint("TOPRIGHT")
    ui.noticeScroll, ui.noticeBody = noticeScroll, noticeBody
end

local function buildRows(self, settings, ui)
    local heading = makeLabel(settings, "수집 구역", COLOR.accent, "GameFontHighlight")
    heading:SetPoint("TOPLEFT", PAD, -19)
    local function setAll(enabled)
        self:SetAllSections(enabled)
        self:RefreshSettingsUI()
    end
    local allOff = makeButton(settings, "모두 끄기", 78, 25, function() setAll(false) end)
    allOff:SetPoint("TOPRIGHT", -PAD, -12)
    local allOn = makeButton(settings, "모두 켜기", 78, 25, function() setAll(true) end)
    allOn:SetPoint("RIGHT", allOff, "LEFT", -6, 0)
    local statusHeading = makeLabel(settings, "최근 수집 상태", COLOR.muted)
    statusHeading:SetPoint("TOPLEFT", PAD + STATUS_X, -48)
    local detailHeading = makeLabel(settings, "상세 수준", COLOR.muted)
    detailHeading:SetPoint("TOPRIGHT", -PAD - 101, -48)

    local panel = CreateFrame("Frame", nil, settings)
    panel:SetPoint("TOPLEFT", PAD, -66)
    panel:SetPoint("BOTTOMRIGHT", -PAD, 99)
    surface(panel, COLOR.panel)
    local scroll = makeScroll("ForeverCharacterExportSettingsScroll", panel)
    scroll:SetPoint("TOPLEFT", 1, -1)
    scroll:SetPoint("BOTTOMRIGHT", -28, 1)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(1, #self.order * ROW_HEIGHT)
    scroll:SetScrollChild(list)
    ui.rows, ui.settingsScroll, ui.sectionList = {}, scroll, list

    local detailSet = {}
    for _, name in ipairs(self.detailSections) do detailSet[name] = true end
    for index, name in ipairs(self.order) do
        local row = { label = self.sectionLabels[name] or name }
        local line = CreateFrame("Frame", nil, list)
        line:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
        line:SetPoint("TOPRIGHT", 0, -(index - 1) * ROW_HEIGHT)
        line:SetHeight(ROW_HEIGHT)
        if index % 2 == 0 then texture(line, COLOR.stripe) end

        row.toggle = CreateFrame("CheckButton", nil, line, "UICheckButtonArtTemplate")
        row.toggle:SetSize(24, 24)
        row.toggle:SetPoint("LEFT", 8, 0)
        row.toggle:SetScript("OnClick", function(source)
            self:SetSectionEnabled(name, source:GetChecked() and true or false)
            self:RefreshSettingsUI()
        end)
        local label = makeLabel(line, row.label, COLOR.text, "GameFontHighlight")
        label:SetPoint("LEFT", row.toggle, "RIGHT", 7, 0)
        label:SetPoint("RIGHT", line, "LEFT", STATUS_X - 8, 0)

        local statusArea = CreateFrame("Frame", nil, line)
        statusArea:SetPoint("TOPLEFT", STATUS_X - 1, -3)
        statusArea:SetPoint("BOTTOMRIGHT", -148, 3)
        statusArea:EnableMouse(true)
        row.status = makeLabel(statusArea, "", COLOR.muted)
        row.status:SetAllPoints()
        statusArea:SetScript("OnEnter", function(source)
            if not row.statusText then return end
            GameTooltip:SetOwner(source, "ANCHOR_RIGHT")
            GameTooltip:AddLine(row.label)
            GameTooltip:AddLine(row.statusText, 0.92, 0.91, 0.88, true)
            if row.reason then GameTooltip:AddLine(row.reason, 0.82, 0.81, 0.76, true) end
            GameTooltip:Show()
        end)
        statusArea:SetScript("OnLeave", function() GameTooltip:Hide() end)
        statusArea:SetScript("OnHide", function()
            if GameTooltip:IsOwned(statusArea) then GameTooltip:Hide() end
        end)

        if detailSet[name] or name == "professions" then
            row.detail = makeButton(line, "", 62, 26, function()
                if name == "professions" then
                    local _, current = self:ProfessionSettings()
                    self:SetProfessionDetail(current == "reagents" and "summary" or "reagents")
                else
                    self:SetDetailFull(name, not self:IsDetailFull(name))
                end
                self:RefreshSettingsUI()
            end)
            row.detail:SetPoint("RIGHT", -77, 0)
        end
        if name == "professions" then
            row.count = makeButton(line, "", 61, 26, function()
                self:CycleProfessionMax()
                self:RefreshSettingsUI()
            end)
            row.count:SetPoint("LEFT", row.detail, "RIGHT", 6, 0)
        end
        ui.rows[name] = row
    end
end

local function buildSettings(self, frame, ui)
    local settings = CreateFrame("Frame", nil, frame)
    settings:SetPoint("TOPLEFT", 0, -52)
    settings:SetPoint("BOTTOMRIGHT")
    ui.settings = settings
    buildRows(self, settings, ui)

    local tools = makeLabel(settings, "보고서 도구", COLOR.muted)
    tools:SetPoint("BOTTOMLEFT", PAD, 68)
    local raw = makeButton(settings, "원본 진단", 92, 26, function() self:Run("diag") end)
    raw:SetPoint("BOTTOMLEFT", PAD + 96, 61)
    local last = makeButton(settings, "직전 보고서", 100, 26, function() self:Run("last") end)
    last:SetPoint("LEFT", raw, "RIGHT", 6, 0)

    local minimap = makeLabel(settings, "미니맵", COLOR.muted)
    minimap:SetPoint("BOTTOMLEFT", PAD, 29)
    ui.clickMode = makeButton(settings, "", 178, 26, function()
        self:ToggleLeftClickAction()
        self:RefreshSettingsUI()
    end)
    ui.clickMode:SetPoint("BOTTOMLEFT", PAD + 96, 22)
    ui.launcherVisibility = makeButton(settings, "", 104, 26, function()
        local db = self.db
        if not db or not db.minimap then return end
        db.minimap.hide = not db.minimap.hide
        if db.minimap.hide then
            if self.launcher then self.launcher:Hide() end
        elseif self.launcher then
            self.launcher:Show()
        else
            self:CreateLauncher()
        end
        self:RefreshSettingsUI()
    end)
    ui.launcherVisibility:SetPoint("LEFT", ui.clickMode, "RIGHT", 6, 0)
end

local function layoutResult(frame, ui)
    local width = frame:GetWidth()
    ui.edit:SetWidth(math.max(1, width - 2 * PAD - 42))
    ui.noticeBody:SetWidth(math.max(1, width - 2 * PAD - 42))
    ui.sectionList:SetWidth(math.max(1, width - 2 * PAD - 29))
    local noticeHeight = 0
    if ui.notice:IsShown() then
        local textHeight = math.max(16, math.ceil(ui.actions:GetStringHeight()))
        ui.noticeBody:SetHeight(textHeight)
        noticeHeight = math.min(84, textHeight) + 35
        ui.notice:SetHeight(noticeHeight)
    end
    ui.resultPanel:SetPoint("BOTTOMRIGHT", -PAD, noticeHeight > 0 and noticeHeight + 24 or 16)
end

function Addon:BuildWindow()
    if self.window then return self.window end
    local frame = CreateFrame("Frame", "ForeverCharacterExportWindow", UIParent)
    frame:SetFrameStrata("DIALOG")
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:SetClampedToScreen(true)
    surface(frame, COLOR.window, COLOR.border)
    separator(frame, -52)
    local ui = {}
    self.window, self.ui = frame, ui
    applyGeometry(self, frame)
    buildMain(self, frame, ui)
    buildSettings(self, frame, ui)
    buildHeader(self, frame, ui)
    frame:SetScript("OnSizeChanged", function() layoutResult(frame, ui) end)
    showView(ui, "result")
    ui.select:SetEnabled(false)
    self:RefreshSettingsUI()
    return frame
end

local function statusText(entry, enabled, hasReport)
    if not enabled then
        if hasReport and (not entry or entry.level ~= "off") then
            return "off", "꺼짐 (다음 내보내기부터)", entry and entry.reason
        end
        return "off", "꺼짐", entry and entry.reason
    end
    if not hasReport then return "none", "수집 전" end
    if not entry then return "none", "상태 없음" end
    if entry.level == "off" then return "stale", "켜짐 (다음 내보내기부터)", entry.reason end
    return entry.level, entry.text or "상태 없음", entry.reason
end

function Addon:RefreshSettingsUI()
    local ui = self.ui
    if not ui then return end
    local report, summary, enabledCount = self.lastReport, {}, 0
    if report then
        for _, entry in ipairs(self:SectionSummary(report)) do summary[entry.name] = entry end
    end
    local count, detail = self:ProfessionSettings()
    for _, name in ipairs(self.order) do
        local row = ui.rows[name]
        local enabled = self:IsSectionEnabled(name)
        if enabled then enabledCount = enabledCount + 1 end
        row.toggle:SetChecked(enabled)
        local level, status, reason = statusText(summary[name], enabled, report ~= nil)
        row.statusText = status
        row.reason = type(reason) == "string" and reason ~= "" and reason ~= status and reason or nil
        row.status:SetText(row.reason and (status .. "  …") or status)
        row.status:SetTextColor(unpack(LEVELS[level] or COLOR.muted))
        if row.count then
            row.detail:SetText(detail == "reagents" and "재료" or "요약")
            row.count:SetText(count .. "개")
        elseif row.detail then
            row.detail:SetText(self:IsDetailFull(name) and "전체" or "요약")
        end
    end
    ui.clickMode:SetText("좌클릭 · " .. (self:LeftClickAction() == "export" and "바로 내보내기" or "창 열기"))
    local minimap = self.db and self.db.minimap
    ui.launcherVisibility:SetText(minimap and minimap.hide and "버튼 표시" or "버튼 숨기기")
    ui.launcherVisibility:SetEnabled(type(minimap) == "table")
    local at = self:Val(report and report.startedAt)
    local collected = at and self:Date(at) or "수집 전"
    ui.updated:SetText(collected .. "   ·   켜진 구역 " .. enabledCount .. "/" .. #self.order)

    local notices = {}
    if report and (ui.kind == "report" or ui.kind == "diag") then
        for _, line in ipairs(self:NeedsAction(report)) do
            if type(line) == "string" and line ~= "" then notices[#notices + 1] = "• " .. line end
        end
    end
    local actions = table.concat(notices, "\n")
    if actions ~= ui.actionText then
        ui.actionText = actions
        ui.actions:SetText(actions)
        ui.noticeScroll:SetVerticalScroll(0)
    end
    if #notices > 0 then
        ui.noticeTitle:SetText("수집 안내 · " .. #notices .. "건")
        ui.notice:Show()
    else
        ui.notice:Hide()
    end
    layoutResult(self.window, ui)
end

local function openWindow(self, view)
    local frame = self:BuildWindow()
    clampSize(frame, frame:GetWidth(), frame:GetHeight())
    showView(self.ui, view or "result")
    frame:Show()
    return frame
end

function Addon:ShowWindow(view)
    local frame = openWindow(self, view)
    self:RefreshSettingsUI()
    return frame
end

function Addon:ToggleWindow()
    if self.window and self.window:IsShown() then
        self.window:Hide()
    else
        self:ShowWindow()
    end
end

function Addon:ShowText(text, kind, select)
    local frame = openWindow(self)
    local ui = self.ui
    ui.kind = kind or "report"
    ui.title:SetText(TITLES[ui.kind] or TITLES.report)
    ui.empty:Hide()
    ui.select:SetEnabled(text ~= "")
    frame.edit:ClearFocus()
    frame.edit:SetText(text)
    frame.edit:SetCursorPosition(0)
    self:RefreshSettingsUI()
    if select then selectResult(frame.edit) end
    ui.scroll:SetVerticalScroll(0)
end

-- Run("last") reuses the last in-session snapshot. Report and diagnostic exports collect current data.
function Addon:Run(mode)
    if mode == "last" then
        self.lastMode = "report"
        if self.lastReport then
            self:ShowText(self:Report(self.lastReport, true), "last", true)
        else
            self:ShowText("이번 접속에서 수집한 스냅샷이 없습니다. 먼저 내보내기를 눌러 주세요.", "last")
        end
    else
        local report = self:Collect()
        self.lastMode = mode == "diag" and "diag" or "report"
        if mode == "diag" then
            self:ShowText(self:Export(report, false), "diag", true)
        else
            self:ShowText(self:Report(report, false), "report", true)
        end
    end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Minimap launcher. Left click: open the window or export at once (setting). Right click: open the window
-- (sections, detail levels). Drag: move around the minimap, saved per character.

local function placeButton(button)
    local db = Addon.db
    local angle = db and db.minimap and db.minimap.angle or 215
    local radius = Minimap:GetWidth() / 2 + 5
    local rad = math.rad(angle)
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
end

function Addon:LauncherClick(which)
    if which == "RightButton" then
        self:ShowWindow("settings")
    elseif self:LeftClickAction() == "export" then
        self:Run("report")
    else
        self:ToggleWindow()
    end
end

function Addon:CreateLauncher()
    if self.launcher or type(Minimap) ~= "table" then return end
    local db = self.db
    if db and db.minimap and db.minimap.hide then return end
    local button = CreateFrame("Button", "ForeverCharacterExportLauncher", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\AddOns\\ForeverCharacterExport\\icon")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 0)
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", 0, 0)
    button:SetScript("OnClick", function(_, which) Addon:LauncherClick(which) end)
    button:SetScript("OnDragStart", function(source)
        source:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            local angle = math.deg((math.atan2 or math.atan)(py / scale - my, px / scale - mx))
            if Addon.db and Addon.db.minimap then Addon.db.minimap.angle = angle end
            placeButton(source)
        end)
    end)
    button:SetScript("OnDragStop", function(source) source:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function(source)
        GameTooltip:SetOwner(source, "ANCHOR_LEFT")
        GameTooltip:AddLine("포에버 캐릭터 내보내기")
        if Addon:LeftClickAction() == "export" then
            GameTooltip:AddLine("왼쪽 클릭: 바로 내보내기 (Ctrl+C로 복사)", 1, 1, 1)
        else
            GameTooltip:AddLine("왼쪽 클릭: 창 열기/닫기", 1, 1, 1)
        end
        GameTooltip:AddLine("오른쪽 클릭: 설정 열기", 1, 1, 1)
        GameTooltip:AddLine("드래그: 버튼 위치 옮기기", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    placeButton(button)
    self.launcher = button
end

Addon:On("PLAYER_LOGIN", function(self) self:CreateLauncher() end)

-- ---------------------------------------------------------------------------------------------------------------
-- Slash command. Keep export immediate for macros.

local HELP = [[
/fce - 창 열기/닫기
/fce export - 바로 내보내기 (Ctrl+C로 복사)
/fce help - 명령어 도움말

추가 명령어
/fce played - 플레이 시간 요청 (채팅에 표시, 다음 내보내기에 반영)
/fce diag - 원본(Raw) 진단
/fce last - 이번 접속에서 마지막으로 수집한 스냅샷
/fce button - 미니맵 버튼 표시/숨김
/fce hide - 창 닫기

별칭: /charexport, /fce all (export), /fce window, /fce toggle]]

function Addon:HandleSlash(message)
    local command = string.lower(string.match(message or "", "^%s*(%S*)") or "")
    if command == "" or command == "window" or command == "toggle" then
        self:ToggleWindow()
    elseif command == "hide" then
        if self.window then self.window:Hide() end
    elseif command == "button" then
        local db = self.db
        if db and db.minimap then
            db.minimap.hide = not db.minimap.hide
            if db.minimap.hide and self.launcher then
                self.launcher:Hide()
            elseif self.launcher then
                self.launcher:Show()
            else
                self:CreateLauncher()
            end
        end
    elseif command == "last" or command == "diag" then
        self:Run(command)
    elseif command == "export" or command == "all" then
        self:Run("report")
    elseif command == "help" then
        self:ShowText(HELP, "help")
    elseif command == "played" then
        if not self:RequestPlayedTime() then
            self:ShowText("플레이 시간을 요청할 수 없습니다. /played를 사용해 보세요.", "help")
        end
    else
        self:ShowText("알 수 없는 명령어입니다. /fce help로 명령어를 확인하세요.", "help")
    end
end

SLASH_FOREVERCHARACTEREXPORT1 = "/fce"
SLASH_FOREVERCHARACTEREXPORT2 = "/charexport"
SlashCmdList.FOREVERCHARACTEREXPORT = function(message) Addon:HandleSlash(message) end
