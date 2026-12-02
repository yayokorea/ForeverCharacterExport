local _, Addon = ...
-- luacheck: read globals Minimap GameTooltip GetCursorPosition GameFontHighlight GameFontHighlightSmall
-- luacheck: read globals GameFontDisable GameFontDisableSmall GameFontHighlightLarge UISpecialFrames
-- luacheck: read globals Settings IsMouseButtonDown
-- luacheck: globals SLASH_FOREVERCHARACTEREXPORT1 SLASH_FOREVERCHARACTEREXPORT2
-- luacheck: globals BINDING_HEADER_FOREVERCHARACTEREXPORT BINDING_NAME_FCE_TOGGLE_WINDOW BINDING_NAME_FCE_EXPORT_NOW
-- luacheck: globals ForeverCharacterExport_ToggleWindow ForeverCharacterExport_ExportNow
-- luacheck: globals ForeverCharacterExport_CompartmentClick ForeverCharacterExport_CompartmentEnter
-- luacheck: globals ForeverCharacterExport_CompartmentLeave

-- Widget evidence in references/upstream-71139/Interface/AddOns:
--  * Blizzard_APIDocumentationGenerated/SimpleFrameAPIDocumentation.lua: movement, sizing and user placement.
--    StartMoving/StartSizing/StopMovingOrSizing are protected APIs used only on our ordinary frame.
--    SimpleEditBoxAPIDocumentation.lua: multiline, unrestricted text length, focus and selection.
--    SimpleButtonAPIDocumentation.lua & Blizzard_EventTrace/Blizzard_EventTrace.lua:328: OnDoubleClick on Button.
--  * Blizzard_SharedXML/SecureScrollTemplates.xml: native ScrollFrame range, offset and wheel scripts.
--    Blizzard_UIPanels_Game/Mainline/QuestMapFrame.lua: native scroll offsets and child rect updates.
--    Blizzard_SharedTalentUI/Blizzard_SharedTalentFrame.lua: scaled cursor coordinates and mouse state.
--  * Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:1642: native resize handle and mouse scripts.
--    Shared/Button/CheckButtonTemplates.xml:42: UICheckButtonArtTemplate checkbox textures.
--    Shared/Button/IconButtonTemplate.xml:14: Interface\Buttons\UI-RefreshButton native reset icon texture.
--  * Blizzard_MainMenuBarBagButtons/Shared/MainMenuBarBagButtons.lua:187: solid native textures via SetColorTexture.
--    Stock font objects follow the client's locale, including koKR.

local WINDOW = { width = 780, height = 600, minWidth = 610, minHeight = 440, maxWidth = 1700, maxHeight = 1300 }
local PAD, HEADER_HEIGHT, ROW_HEIGHT, GROUP_HEIGHT = 16, 50, 34, 24
local NAME_COL_WIDTH, STATUS_X = 182, 186
local WINDOW_NAME = "ForeverCharacterExportWindow"

local SECTION_GROUPS = {
    { id = "core", sections = { "character", "equipment", "bags", "bank" } },
    { id = "prog", sections = { "quests", "talents", "skills", "reputation", "currency", "legacy" } },
    { id = "combat", sections = { "spells", "spelldetails", "pet", "actionbars", "auras",
        "classstate", "combatdetails" } },
    { id = "other", sections = { "flightpaths", "professions", "planning", "addons" } },
}
Addon.sectionGroups = SECTION_GROUPS

local COLOR = {
    window = { 0.086, 0.094, 0.102, 1 },
    header = { 0.118, 0.122, 0.133, 1 },
    border = { 0.239, 0.251, 0.271, 1 },
    line = { 0.180, 0.188, 0.212, 1 },
    panel = { 0.059, 0.063, 0.071, 1 },
    stripe = { 0.102, 0.110, 0.122, 1 },
    groupHeader = { 0.078, 0.086, 0.102, 1 },
    groupLine = { 0.137, 0.149, 0.173, 1 },
    strip = { 0.071, 0.078, 0.090, 1 },
    stripHover = { 0.090, 0.098, 0.114, 1 },
    notice = { 0.141, 0.122, 0.098, 1 },
    noticeBorder = { 0.56, 0.47, 0.32, 1 },
    accent = { 0.761, 0.651, 0.471, 1 },
    accentText = { 0.965, 0.906, 0.784, 1 },
    text = { 0.922, 0.910, 0.878, 1 },
    muted = { 0.659, 0.678, 0.710, 1 },
    dim = { 0.451, 0.471, 0.510, 1 },
    button = { 0.157, 0.165, 0.176, 1 },
    primary = { 0.341, 0.271, 0.169, 1 },
    segBg = { 0.063, 0.071, 0.082, 1 },
    segActive = { 0.169, 0.153, 0.133, 1 },
    segActiveBorder = { 0.58, 0.49, 0.35, 1 },
    miniActive = { 0.153, 0.165, 0.188, 1 },
    miniActiveBorder = { 0.294, 0.310, 0.353, 1 },
    miniExpanded = { 0.26, 0.21, 0.14, 1 },
    syncBg = { 0.24, 0.19, 0.13, 1 },
    syncDisabled = { 0.102, 0.110, 0.125, 1 },
    hover = { 1, 0.92, 0.74, 0.08 },
    rowHover = { 1, 0.92, 0.74, 0.06 },
    closeHover = { 0.55, 0.20, 0.20, 0.5 },
    pressed = { 0, 0, 0, 0.27 },
    track = { 0.090, 0.098, 0.114, 1 },
    thumb = { 0.333, 0.353, 0.388, 1 },
    thumbHover = { 0.529, 0.557, 0.608, 1 },
    transparent = { 0, 0, 0, 0 },
}

local LEVELS = {
    ok = { 0.65, 0.79, 0.67 },
    off = COLOR.muted,
    info = { 0.67, 0.76, 0.86 },
    warn = { 0.91, 0.75, 0.46 },
    error = { 0.94, 0.59, 0.56 },
    unsupported = { 0.81, 0.69, 0.78 },
    stale = { 0.82, 0.73, 0.58 },
    action = { 0.97, 0.80, 0.49 },
}

local TITLES = {
    report = "title.report",
    diag = "title.diag",
    last = "title.last",
    last_diag = "title.last_diag",
    help = "title.help",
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
    local border = texture(frame, edge or COLOR.line)
    local fill = texture(frame, color, "BACKGROUND", 1, 1)
    return fill, border
end

local function setButtonLabelColor(button, color)
    local fs = button.GetFontString and button:GetFontString()
    if fs and fs.SetTextColor then fs:SetTextColor(unpack(color)) end
end

local function fitButtonWidth(button, minWidth, pad, fallback)
    local fs = button.GetFontString and button:GetFontString()
    local textWidth = fs and fs.GetStringWidth and fs:GetStringWidth() or 0
    if type(textWidth) == "number" and textWidth > 0 then
        button:SetWidth(math.max(minWidth, math.ceil(textWidth) + pad))
    elseif fallback then
        button:SetWidth(fallback)
    end
end

local function makeButton(parent, label, width, height, onClick, primary)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    button.fill, button.border = surface(button, primary and COLOR.primary or COLOR.button,
        primary and COLOR.accent or nil)
    button:SetHighlightTexture(texture(button, COLOR.hover, "HIGHLIGHT", 1))
    button:SetPushedTexture(texture(button, COLOR.pressed, "ARTWORK", 1))
    button:SetNormalFontObject(height >= 27 and GameFontHighlight or GameFontHighlightSmall)
    local disabledFont = height >= 27 and GameFontDisable or GameFontDisableSmall
    if disabledFont then button:SetDisabledFontObject(disabledFont) end
    button:SetText(label)
    button:SetScript("OnClick", onClick)
    return button
end

local function makeSegButton(parent, label, width, height, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    button.fill, button.border = surface(button, COLOR.transparent, COLOR.transparent)
    button:SetHighlightTexture(texture(button, COLOR.hover, "HIGHLIGHT", 1))
    button:SetPushedTexture(texture(button, COLOR.pressed, "ARTWORK", 1))
    button:SetNormalFontObject(GameFontHighlightSmall)
    if GameFontDisableSmall then button:SetDisabledFontObject(GameFontDisableSmall) end
    button:SetText(label)
    button:SetScript("OnClick", onClick)
    return button
end

local function styleSegButton(button, active, expanded)
    if active then
        if expanded then
            button.fill:SetColorTexture(unpack(COLOR.miniExpanded))
            button.border:SetColorTexture(unpack(COLOR.segActiveBorder))
            setButtonLabelColor(button, COLOR.accentText)
        else
            button.fill:SetColorTexture(unpack(COLOR.segActive))
            button.border:SetColorTexture(unpack(COLOR.segActiveBorder))
            setButtonLabelColor(button, COLOR.accentText)
        end
    else
        button.fill:SetColorTexture(unpack(COLOR.transparent))
        button.border:SetColorTexture(unpack(COLOR.transparent))
        setButtonLabelColor(button, COLOR.muted)
    end
end

local function styleMiniSegButton(button, active, expanded)
    if active then
        if expanded then
            button.fill:SetColorTexture(unpack(COLOR.miniExpanded))
            button.border:SetColorTexture(unpack(COLOR.segActiveBorder))
            setButtonLabelColor(button, COLOR.accentText)
        else
            button.fill:SetColorTexture(unpack(COLOR.miniActive))
            button.border:SetColorTexture(unpack(COLOR.miniActiveBorder))
            setButtonLabelColor(button, COLOR.text)
        end
    else
        button.fill:SetColorTexture(unpack(COLOR.transparent))
        button.border:SetColorTexture(unpack(COLOR.transparent))
        setButtonLabelColor(button, COLOR.dim)
    end
end

local function setButtonEnabled(button, enabled)
    button:SetEnabled(enabled)
    button.fill:SetAlpha(enabled and 1 or 0.4)
end

local hoveredTooltip

local function hideTooltip(source)
    if hoveredTooltip == source then hoveredTooltip = nil end
    if GameTooltip:IsOwned(source) then GameTooltip:Hide() end
end

local function bindTooltip(widget, anchor, addLines)
    widget:SetScript("OnEnter", function(source)
        hoveredTooltip = source
        GameTooltip:SetOwner(source, anchor)
        addLines(source)
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", hideTooltip)
    widget:SetScript("OnHide", hideTooltip)
end

local function setTooltip(widget, key)
    bindTooltip(widget, "ANCHOR_RIGHT", function()
        GameTooltip:AddLine(Addon:L(key), 1, 1, 1, true)
    end)
end

local function addDiffTooltip(title, firstLabel, firstText, secondLabel, secondText, secondSelected)
    GameTooltip:AddLine(title, 1, 0.85, 0.40)
    local c1 = secondSelected and COLOR.muted or COLOR.accentText
    local c2 = secondSelected and COLOR.accentText or COLOR.muted
    local p1 = secondSelected and "  " or "> "
    local p2 = secondSelected and "> " or "  "
    GameTooltip:AddLine(p1 .. firstLabel .. ": " .. firstText, c1[1], c1[2], c1[3], true)
    GameTooltip:AddLine(p2 .. secondLabel .. ": " .. secondText, c2[1], c2[2], c2[3], true)
end

local function makeLabel(parent, text, color, font)
    local label = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    label:SetText(text)
    label:SetTextColor(unpack(color or COLOR.text))
    label:SetJustifyH("LEFT")
    return label
end

local function localized(ui, widget, key, value)
    ui.localeStrings[widget] = { key, value }
    return widget
end

local function localizedButton(ui, parent, key, ...)
    return localized(ui, makeButton(parent, "", ...), key)
end

local function localizedLabel(ui, parent, key, color, font, value)
    return localized(ui, makeLabel(parent, "", color, font), key, value)
end

local function makeScroll(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    local track = CreateFrame("Frame", nil, parent)
    track:SetWidth(10)
    track:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 6, 0)
    track:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 6, 0)
    texture(track, COLOR.track)
    track:EnableMouse(true)
    track:Hide()

    local thumb = CreateFrame("Frame", nil, track)
    local thumbFill = texture(thumb, COLOR.thumb)
    thumb:EnableMouse(true)
    thumb:SetScript("OnEnter", function() thumbFill:SetColorTexture(unpack(COLOR.thumbHover)) end)
    thumb:SetScript("OnLeave", function() thumbFill:SetColorTexture(unpack(COLOR.thumb)) end)

    local function setOffset(offset)
        scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange(), offset)))
    end

    local function wheel(_, delta)
        setOffset(scroll:GetVerticalScroll() - delta * 40)
    end
    for _, widget in ipairs({ scroll, track, thumb }) do
        widget:EnableMouseWheel(true)
        widget:SetScript("OnMouseWheel", wheel)
    end

    local travel, thumbTop = 0, 0
    local function updateThumb()
        local range, height = scroll:GetVerticalScrollRange(), scroll:GetHeight()
        if range <= 0 or height <= 1 then
            track:Hide()
            return
        end
        local thumbHeight = math.min(height - 1, math.max(18, height * height / (height + range)))
        travel = height - thumbHeight
        thumbTop = travel * math.max(0, math.min(1, scroll:GetVerticalScroll() / range))
        thumb:SetHeight(thumbHeight)
        thumb:SetPoint("TOPLEFT", track, "TOPLEFT", 1, -thumbTop)
        thumb:SetPoint("TOPRIGHT", track, "TOPRIGHT", -1, -thumbTop)
        track:Show()
    end
    local function updateRange()
        local offset = scroll:GetVerticalScroll()
        if offset < 0 or offset > scroll:GetVerticalScrollRange() then setOffset(offset) end
        updateThumb()
    end
    scroll:SetScript("OnScrollRangeChanged", updateRange)
    scroll:SetScript("OnSizeChanged", updateRange)
    scroll:SetScript("OnShow", updateRange)
    scroll:SetScript("OnVerticalScroll", updateThumb)

    local function cursorFromTop()
        local _, y = GetCursorPosition()
        return track:GetTop() - y / track:GetEffectiveScale()
    end
    local function stopDrag()
        thumb:SetScript("OnUpdate", nil)
    end
    thumb:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        local grab = cursorFromTop() - thumbTop
        thumb:SetScript("OnUpdate", function()
            if not IsMouseButtonDown("LeftButton") then
                stopDrag()
                return
            end
            if travel <= 0 then return end
            setOffset((cursorFromTop() - grab) / travel * scroll:GetVerticalScrollRange())
        end)
    end)
    thumb:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then stopDrag() end
    end)
    track:SetScript("OnHide", stopDrag)
    track:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        local page = scroll:GetHeight()
        if cursorFromTop() < thumbTop then page = -page end
        setOffset(scroll:GetVerticalScroll() + page)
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

local layoutResult

function Addon:ResetWindow()
    if type(self.db) == "table" then self.db.window = {} end
    local frame = self.window
    if not frame then return end
    frame:ClearAllPoints()
    clampSize(frame, WINDOW.width, WINDOW.height)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    self:SaveWindow()
    if self.ui then layoutResult(frame, self.ui) end
end

local function selectResult(edit, ui)
    edit:SetFocus()
    edit:HighlightText()
    if ui and ui.copyHint then
        ui.copyHint:SetText(Addon:L("ui.copied_hint"))
        ui.copyHint:SetTextColor(unpack(LEVELS.ok))
    end
end

local function normalizeView(view)
    if view == "settings" or view == "sections" then return "sections" end
    if view == "prefs" then return "prefs" end
    return "result"
end

local function showView(ui, view)
    local active = normalizeView(view)
    ui.activeView = active
    if active ~= "result" then ui.edit:ClearFocus() end
    if active == "result" then ui.main:Show() else ui.main:Hide() end
    if active == "sections" then ui.sections:Show() else ui.sections:Hide() end
    if active == "prefs" then ui.prefs:Show() else ui.prefs:Hide() end

    for key, tab in pairs(ui.tabs) do
        local isCurrent = key == active
        if isCurrent then
            tab.underline:Show()
            setButtonLabelColor(tab, COLOR.accentText)
        else
            tab.underline:Hide()
            setButtonLabelColor(tab, COLOR.muted)
        end
    end
end

local function makeHeaderTab(ui, parent, key, onClick)
    local tab = CreateFrame("Button", nil, parent)
    tab:SetSize(80, 48)
    tab:SetHighlightTexture(texture(tab, COLOR.hover, "HIGHLIGHT"))
    tab:SetNormalFontObject(GameFontHighlightSmall)
    tab:SetScript("OnClick", onClick)
    tab.underline = texture(tab, COLOR.accent, "OVERLAY")
    tab.underline:ClearAllPoints()
    tab.underline:SetPoint("BOTTOMLEFT", 6, 0)
    tab.underline:SetPoint("BOTTOMRIGHT", -6, 0)
    tab.underline:SetHeight(2)
    tab.underline:Hide()
    localized(ui, tab, key)
    return tab
end

local function buildHeader(self, frame, ui)
    local rule = texture(frame, COLOR.accent, "BORDER")
    rule:ClearAllPoints()
    rule:SetPoint("TOPLEFT", 1, -1)
    rule:SetPoint("TOPRIGHT", -1, -1)
    rule:SetHeight(2)

    local header = CreateFrame("Button", nil, frame)
    header:SetPoint("TOPLEFT", 1, -3)
    header:SetPoint("TOPRIGHT", -1, -3)
    header:SetHeight(48)
    texture(header, COLOR.header)
    local bottomLine = texture(header, COLOR.line, "BORDER")
    bottomLine:ClearAllPoints()
    bottomLine:SetPoint("BOTTOMLEFT")
    bottomLine:SetPoint("BOTTOMRIGHT")
    bottomLine:SetHeight(1)
    ui.header = header

    local title = localizedLabel(ui, header, "addon.title", COLOR.text, "GameFontHighlight")
    title:SetPoint("LEFT", PAD, 0)
    local version = localizedLabel(ui, header, "addon.version", COLOR.dim, "GameFontHighlightSmall", self.version)
    version:SetPoint("LEFT", title, "RIGHT", 6, -1)

    ui.resultTab = makeHeaderTab(ui, header, "tab.result", function()
        showView(ui, "result")
    end)
    ui.resultTab:SetPoint("LEFT", version, "RIGHT", 14, 1)

    ui.sectionsTab = makeHeaderTab(ui, header, "tab.sections", function()
        showView(ui, "sections")
        self:RefreshSettingsUI()
    end)
    ui.sectionsTab:SetPoint("LEFT", ui.resultTab, "RIGHT", 2, 0)
    ui.settingsTab = ui.sectionsTab

    local dot = texture(ui.sectionsTab, LEVELS.action, "OVERLAY")
    dot:ClearAllPoints()
    dot:SetSize(6, 6)
    dot:SetPoint("RIGHT", -6, 0)
    dot:Hide()
    ui.sectionsDot = dot

    ui.prefsTab = makeHeaderTab(ui, header, "tab.prefs", function()
        showView(ui, "prefs")
        self:RefreshSettingsUI()
    end)
    ui.prefsTab:SetPoint("LEFT", ui.sectionsTab, "RIGHT", 2, 0)
    ui.tabs = { result = ui.resultTab, sections = ui.sectionsTab, prefs = ui.prefsTab }

    local close = localizedButton(ui, header, "btn.close", 28, 28, function() frame:Hide() end)
    close:SetPoint("RIGHT", -12, 0)
    close:SetHighlightTexture(texture(close, COLOR.closeHover, "HIGHLIGHT", 1))
    setTooltip(close, "tooltip.close")
    ui.closeBtn = close

    local export = localizedButton(ui, header, "btn.export", 88, 28, function() self:Run("report") end, true)
    export:SetPoint("RIGHT", close, "LEFT", -8, 0)
    ui.exportBtn = export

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
    header:SetScript("OnDoubleClick", function(_, mouse)
        if mouse == "LeftButton" then self:ResetWindow() end
    end)
    bindTooltip(header, "ANCHOR_BOTTOM", function()
        GameTooltip:AddLine(self:L("tooltip.header"), 1, 1, 1, true)
    end)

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
    setTooltip(grip, "tooltip.resize")
    frame:SetScript("OnHide", function()
        stop()
        ui.edit:ClearFocus()
    end)
end

local function showMessage(self, key, kind)
    self:ShowText(self:L(key), kind, false, key)
end

local function requestPlayedTime(self)
    if not self:RequestPlayedTime() then showMessage(self, "slash.played_unavailable", "help") end
end

local function switchOutputKind(self, ui, targetKind)
    if not self.lastReport then
        self:Run(targetKind)
        return
    end
    local cached = ui.kind == "last" or ui.kind == "last_diag"
    self.lastMode = targetKind == "diag" and "diag" or "report"
    if targetKind == "diag" then
        self:ShowText(self:Export(self.lastReport, cached), cached and "last_diag" or "diag", true)
    else
        self:ShowText(self:Report(self.lastReport, cached), cached and "last" or "report", true)
    end
end

local function buildMain(self, frame, ui)
    local main = CreateFrame("Frame", nil, frame)
    main:SetPoint("TOPLEFT", 0, -HEADER_HEIGHT - 1)
    main:SetPoint("BOTTOMRIGHT")
    ui.main = main

    ui.select = localizedButton(ui, main, "btn.select", 116, 26, function() selectResult(ui.edit, ui) end, true)
    ui.select:SetPoint("TOPLEFT", PAD, -12)

    local kindGroup = CreateFrame("Frame", nil, main)
    kindGroup:SetHeight(26)
    kindGroup:SetPoint("LEFT", ui.select, "RIGHT", 8, 0)
    surface(kindGroup, COLOR.segBg, COLOR.line)
    ui.outputKindGroup = kindGroup
    ui.kindButtons = {}
    local reportBtn = makeSegButton(kindGroup, "", 68, 22, function() switchOutputKind(self, ui, "report") end)
    reportBtn:SetPoint("LEFT", 2, 0)
    localized(ui, reportBtn, "btn.kind_report")
    local diagBtn = makeSegButton(kindGroup, "", 96, 22, function() switchOutputKind(self, ui, "diag") end)
    diagBtn:SetPoint("LEFT", reportBtn, "RIGHT", 2, 0)
    localized(ui, diagBtn, "btn.kind_diag")
    setTooltip(diagBtn, "tooltip.raw")
    ui.kindButtons.report, ui.kindButtons.diag = reportBtn, diagBtn

    ui.lastBtn = localizedButton(ui, main, "btn.last", 84, 26, function() self:Run("last") end)
    ui.lastBtn:SetPoint("LEFT", kindGroup, "RIGHT", 8, 0)
    setTooltip(ui.lastBtn, "tooltip.last")

    ui.playedBtn = localizedButton(ui, main, "btn.played", 104, 26, function() requestPlayedTime(self) end)
    ui.playedBtn:SetPoint("LEFT", ui.lastBtn, "RIGHT", 6, 0)
    bindTooltip(ui.playedBtn, "ANCHOR_RIGHT", function()
        GameTooltip:AddLine(self:L("tooltip.played"), 1, 1, 1, true)
        if type(self.playedInfo) == "table" then
            GameTooltip:AddLine(self:L("tooltip.played_ready"), LEVELS.ok[1], LEVELS.ok[2], LEVELS.ok[3], true)
        end
    end)

    local metaPill = CreateFrame("Frame", nil, main)
    metaPill:SetHeight(24)
    metaPill:SetPoint("RIGHT", main, "TOPRIGHT", -PAD, -25)
    metaPill:SetPoint("LEFT", ui.playedBtn, "RIGHT", 10, 0)
    ui.updated = makeLabel(metaPill, "", COLOR.muted)
    ui.updated:SetAllPoints()
    ui.updated:SetJustifyH("RIGHT")
    ui.updated:SetWordWrap(false)
    ui.updated:SetMaxLines(1)
    ui.metaPill = metaPill

    local strip = CreateFrame("Button", nil, main)
    strip:SetHeight(26)
    strip:SetPoint("TOPLEFT", PAD, -46)
    strip:SetPoint("TOPRIGHT", -PAD, -46)
    strip.fill, strip.border = surface(strip, COLOR.strip, COLOR.line)
    strip:SetScript("OnClick", function()
        showView(ui, "sections")
        self:RefreshSettingsUI()
    end)
    strip:SetScript("OnEnter", function(source)
        strip.fill:SetColorTexture(unpack(COLOR.stripHover))
        ui.summaryLink:SetTextColor(unpack(COLOR.accent))
        hoveredTooltip = source
        GameTooltip:SetOwner(source, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(self:L("tooltip.summary_strip"), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    strip:SetScript("OnLeave", function(source)
        strip.fill:SetColorTexture(unpack(COLOR.strip))
        ui.summaryLink:SetTextColor(unpack(COLOR.dim))
        hideTooltip(source)
    end)
    strip:SetScript("OnHide", hideTooltip)
    ui.summaryStrip = strip

    ui.summaryPending = localizedLabel(ui, strip, "status.pending", COLOR.muted)
    ui.summaryPending:SetPoint("LEFT", 10, 0)

    ui.summaryItems = {}
    local stripDefs = {
        { key = "ok", color = LEVELS.ok, textColor = COLOR.text },
        { key = "stale", color = LEVELS.stale, textColor = COLOR.text },
        { key = "action", color = LEVELS.action, textColor = LEVELS.action },
        { key = "warn", color = LEVELS.warn, textColor = LEVELS.warn },
        { key = "error", color = LEVELS.error, textColor = LEVELS.error },
    }
    for _, def in ipairs(stripDefs) do
        local item = CreateFrame("Frame", nil, strip)
        item:SetHeight(22)
        local dot = texture(item, def.color, "OVERLAY")
        dot:ClearAllPoints()
        dot:SetSize(7, 7)
        dot:SetPoint("LEFT", 0, 0)
        local label = makeLabel(item, "", def.textColor)
        label:SetPoint("LEFT", dot, "RIGHT", 5, 0)
        item.dot, item.label, item.defaultTextColor = dot, label, def.textColor
        item:Hide()
        ui.summaryItems[def.key] = item
    end
    ui.summaryOrder = { "ok", "stale", "action", "warn", "error" }

    ui.summaryLink = localizedLabel(ui, strip, "ui.manage_sections", COLOR.dim)
    ui.summaryLink:SetPoint("RIGHT", -10, 0)
    ui.summaryLink:SetJustifyH("RIGHT")

    local panel = CreateFrame("Frame", nil, main)
    panel:SetPoint("TOPLEFT", PAD, -80)
    ui.resultPanel = panel
    surface(panel, COLOR.panel, COLOR.line)

    local headLine = texture(panel, COLOR.line, "BORDER")
    headLine:ClearAllPoints()
    headLine:SetPoint("TOPLEFT", 1, -28)
    headLine:SetPoint("TOPRIGHT", -1, -28)
    headLine:SetHeight(1)

    ui.title = makeLabel(panel, "", COLOR.accent, "GameFontHighlight")
    ui.title:SetPoint("TOPLEFT", 12, -7)
    ui.title:SetWordWrap(false)
    ui.title:SetMaxLines(1)

    ui.copyHint = localizedLabel(ui, panel, "ui.copy", COLOR.muted)
    ui.copyHint:SetPoint("TOPRIGHT", -12, -8)
    ui.copyHint:SetJustifyH("RIGHT")

    ui.resultSize = makeLabel(panel, "", COLOR.muted)
    ui.resultSize:SetPoint("LEFT", ui.title, "RIGHT", 10, -1)
    ui.resultSize:SetWordWrap(false)
    ui.resultSize:SetMaxLines(1)

    ui.resultTime = makeLabel(panel, "", COLOR.dim)
    ui.resultTime:SetPoint("LEFT", ui.resultSize, "RIGHT", 8, 0)
    ui.resultTime:SetPoint("RIGHT", ui.copyHint, "LEFT", -8, 0)
    ui.resultTime:SetWordWrap(false)
    ui.resultTime:SetMaxLines(1)

    local scroll = makeScroll(panel)
    scroll:SetPoint("TOPLEFT", 12, -36)
    scroll:SetPoint("BOTTOMRIGHT", -28, 10)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetSize(1, 1)
    edit:SetFontObject("ChatFontNormal")
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    edit:EnableMouseWheel(true)
    edit:SetScript("OnMouseWheel", scroll:GetScript("OnMouseWheel"))
    edit:SetScript("OnEscapePressed", function() frame:Hide() end)
    edit:SetScript("OnTextChanged", function(source, userInput)
        if userInput and ui.rawText ~= nil then
            source:SetText(ui.rawText)
            source:HighlightText()
        end
        if type(scroll.UpdateScrollChildRect) == "function" then scroll:UpdateScrollChildRect() end
    end)
    scroll:SetScrollChild(edit)
    ui.scroll, ui.edit = scroll, edit
    frame.edit = edit

    ui.empty = localizedLabel(ui, panel, "ui.empty", COLOR.muted, "GameFontHighlight")
    ui.empty:SetPoint("TOPLEFT", 14, -44)
    ui.empty:SetPoint("TOPRIGHT", -14, -44)

    local notice = CreateFrame("Frame", nil, main)
    notice:SetPoint("BOTTOMLEFT", PAD, 14)
    notice:SetPoint("BOTTOMRIGHT", -PAD, 14)
    ui.notice = notice
    surface(notice, COLOR.notice, COLOR.noticeBorder)
    ui.noticeTitle = makeLabel(notice, "", COLOR.accent)
    ui.noticeTitle:SetPoint("TOPLEFT", 12, -8)
    local noticeScroll = makeScroll(notice)
    noticeScroll:SetPoint("TOPLEFT", 12, -26)
    noticeScroll:SetPoint("BOTTOMRIGHT", -28, 8)
    local noticeBody = CreateFrame("Frame", nil, noticeScroll)
    noticeBody:SetSize(1, 1)
    noticeScroll:SetScrollChild(noticeBody)
    ui.actions = makeLabel(noticeBody, "", COLOR.text)
    ui.actions:SetJustifyV("TOP")
    ui.actions:SetPoint("TOPLEFT")
    ui.actions:SetPoint("TOPRIGHT")
    ui.noticeScroll, ui.noticeBody = noticeScroll, noticeBody
end

local function optionsForScope(self, ui, name)
    if ui.settingsScope == "account" then return self:GetAccountSectionOptions(name) end
    return self:GetSectionOptions(name)
end

local function setRowHover(widget, hoverBg, onEnter, onLeave)
    widget:SetScript("OnEnter", function(source)
        hoverBg:Show()
        if onEnter then onEnter(source) end
    end)
    widget:SetScript("OnLeave", function(source)
        hoverBg:Hide()
        if onLeave then onLeave(source) end
    end)
end

local function buildSections(self, frame, ui)
    local sections = CreateFrame("Frame", nil, frame)
    sections:SetPoint("TOPLEFT", 0, -HEADER_HEIGHT - 1)
    sections:SetPoint("BOTTOMRIGHT")
    ui.sections = sections
    ui.settings = sections

    -- Top control bar (1 row): Scope segment + Sync/Reset button | right: Preset label + Preset segment
    ui.settingsScope = "account"
    local scopeGroup = CreateFrame("Frame", nil, sections)
    scopeGroup:SetHeight(26)
    scopeGroup:SetPoint("TOPLEFT", PAD, -12)
    surface(scopeGroup, COLOR.segBg, COLOR.line)
    ui.scopeGroup = scopeGroup
    ui.scopeButtons = {}
    local accBtn = makeSegButton(scopeGroup, "", 98, 22, function()
        ui.settingsScope = "account"
        self:RefreshSettingsUI()
    end)
    accBtn:SetPoint("LEFT", 2, 0)
    localized(ui, accBtn, "settings_scope.account")
    setTooltip(accBtn, "tooltip.settings_scope_account")
    local charBtn = makeSegButton(scopeGroup, "", 96, 22, function()
        ui.settingsScope = "character"
        self:RefreshSettingsUI()
    end)
    charBtn:SetPoint("LEFT", accBtn, "RIGHT", 2, 0)
    setTooltip(charBtn, "tooltip.settings_scope_character")
    ui.scopeButtons.account, ui.scopeButtons.character = accBtn, charBtn

    ui.syncBtn = makeButton(sections, "", 130, 26, function()
        self:ResetAllSectionOptions(ui.settingsScope)
        self:RefreshSettingsUI()
    end)
    ui.syncBtn:SetPoint("LEFT", scopeGroup, "RIGHT", 8, 0)
    bindTooltip(ui.syncBtn, "ANCHOR_RIGHT", function()
        local key = ui.settingsScope == "character" and "tooltip.sync_char" or "tooltip.reset_acc"
        GameTooltip:AddLine(self:L(key), 1, 1, 1, true)
    end)

    local presetGroup = CreateFrame("Frame", nil, sections)
    presetGroup:SetHeight(26)
    presetGroup:SetPoint("TOPRIGHT", -PAD, -12)
    surface(presetGroup, COLOR.segBg, COLOR.line)
    ui.presetGroup = presetGroup
    ui.presetButtons = {}
    local prevPreset
    for _, preset in ipairs(self.presetChoices) do
        local button = makeSegButton(presetGroup, "", 62, 22, function()
            if ui.settingsScope == "character" then
                self:SetCharacterPreset(preset)
            else
                self:SetPreset(preset)
            end
            self:RefreshSettingsUI()
        end)
        if prevPreset then
            button:SetPoint("LEFT", prevPreset, "RIGHT", 2, 0)
        else
            button:SetPoint("LEFT", 2, 0)
        end
        localized(ui, button, "preset." .. preset)
        bindTooltip(button, "ANCHOR_BOTTOM", function()
            GameTooltip:AddLine(self:L("ui.preset_tip_title", self:L("preset." .. preset)), 1, 0.85, 0.40)
            GameTooltip:AddLine(self:L("tooltip.preset_" .. preset), 0.92, 0.91, 0.88, true)
        end)
        ui.presetButtons[preset], prevPreset = button, button
    end
    ui.presetLabel = localizedLabel(ui, sections, "ui.preset_label", COLOR.dim)
    ui.presetLabel:SetPoint("RIGHT", presetGroup, "LEFT", -8, 0)

    -- Column headers row with integrated master checkbox
    local colBar = CreateFrame("Frame", nil, sections)
    colBar:SetHeight(22)
    colBar:SetPoint("TOPLEFT", PAD, -46)
    colBar:SetPoint("TOPRIGHT", -PAD, -46)

    local function toggleAllSections()
        local allOn = true
        for _, name in ipairs(self.order) do
            if not optionsForScope(self, ui, name).enabled then
                allOn = false
                break
            end
        end
        self:SetAllSections(not allOn, ui.settingsScope)
        self:RefreshSettingsUI()
    end

    local masterToggle = CreateFrame("Button", nil, colBar)
    masterToggle:SetHeight(22)
    masterToggle:SetPoint("LEFT", 2, 0)
    masterToggle:SetWidth(NAME_COL_WIDTH)
    masterToggle:SetScript("OnClick", toggleAllSections)
    setTooltip(masterToggle, "tooltip.master_check")
    ui.masterToggle = masterToggle

    local masterCheck = CreateFrame("CheckButton", nil, masterToggle, "UICheckButtonArtTemplate")
    masterCheck:SetSize(20, 20)
    masterCheck:SetPoint("LEFT", 6, 0)
    masterCheck:SetScript("OnClick", toggleAllSections)
    setTooltip(masterCheck, "tooltip.master_check")
    ui.masterCheck = masterCheck

    local masterPartial = texture(masterCheck, COLOR.accent, "OVERLAY")
    masterPartial:ClearAllPoints()
    masterPartial:SetSize(8, 2)
    masterPartial:SetPoint("CENTER", 0, 0)
    masterPartial:Hide()
    ui.masterPartial = masterPartial

    ui.masterLabel = makeLabel(masterToggle, "", COLOR.accent)
    ui.masterLabel:SetPoint("LEFT", masterCheck, "RIGHT", 6, 0)

    local statusHeading = localizedLabel(ui, colBar, "ui.recent_status", COLOR.muted)
    statusHeading:SetPoint("LEFT", STATUS_X, 0)
    local detailHeading = localizedLabel(ui, colBar, "ui.detail_heading", COLOR.muted)
    detailHeading:SetPoint("RIGHT", -28, 0)

    -- Scrollable grouped section list
    local panel = CreateFrame("Frame", nil, sections)
    panel:SetPoint("TOPLEFT", PAD, -70)
    panel:SetPoint("BOTTOMRIGHT", -PAD, 14)
    surface(panel, COLOR.panel, COLOR.line)

    local scroll = makeScroll(panel)
    scroll:SetPoint("TOPLEFT", 1, -1)
    scroll:SetPoint("BOTTOMRIGHT", -24, 1)

    local totalHeight = #SECTION_GROUPS * GROUP_HEIGHT + #self.order * ROW_HEIGHT
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(1, totalHeight)
    scroll:SetScrollChild(list)
    ui.rows, ui.groupHeaders, ui.settingsScroll, ui.sectionList = {}, {}, scroll, list

    local detailSet = {}
    for _, name in ipairs(self.detailSections) do detailSet[name] = true end

    local yOffset = 0
    for groupIndex, group in ipairs(SECTION_GROUPS) do
        local hdr = CreateFrame("Frame", nil, list)
        hdr:SetPoint("TOPLEFT", 0, -yOffset)
        hdr:SetPoint("TOPRIGHT", 0, -yOffset)
        hdr:SetHeight(GROUP_HEIGHT)
        texture(hdr, COLOR.groupHeader)
        if groupIndex > 1 then
            local topLine = texture(hdr, COLOR.groupLine, "BORDER")
            topLine:ClearAllPoints()
            topLine:SetPoint("TOPLEFT")
            topLine:SetPoint("TOPRIGHT")
            topLine:SetHeight(1)
        end
        local bLine = texture(hdr, COLOR.groupLine, "BORDER")
        bLine:ClearAllPoints()
        bLine:SetPoint("BOTTOMLEFT")
        bLine:SetPoint("BOTTOMRIGHT")
        bLine:SetHeight(1)
        local gTitle = localizedLabel(ui, hdr, "group." .. group.id, COLOR.accent)
        gTitle:SetPoint("LEFT", 10, 0)
        local gCount = makeLabel(hdr, "", COLOR.dim)
        gCount:SetPoint("RIGHT", -10, 0)
        gCount:SetJustifyH("RIGHT")
        ui.groupHeaders[group.id] = { frame = hdr, title = gTitle, count = gCount, sections = group.sections }
        yOffset = yOffset + GROUP_HEIGHT

        for rowIdx, name in ipairs(group.sections) do
            local row = {}
            local line = CreateFrame("Frame", nil, list)
            line:SetPoint("TOPLEFT", 0, -yOffset)
            line:SetPoint("TOPRIGHT", 0, -yOffset)
            line:SetHeight(ROW_HEIGHT)
            row.line = line
            if rowIdx % 2 == 0 then texture(line, COLOR.stripe) end

            local hoverBg = texture(line, COLOR.rowHover, "BACKGROUND", nil, 2)
            hoverBg:Hide()
            row.hoverBg = hoverBg

            local overrideBar = texture(line, COLOR.accent, "OVERLAY")
            overrideBar:ClearAllPoints()
            overrideBar:SetPoint("TOPLEFT", 0, -3)
            overrideBar:SetPoint("BOTTOMLEFT", 0, 3)
            overrideBar:SetWidth(2)
            overrideBar:Hide()
            row.overrideBar = overrideBar

            local function flipSection()
                local cur = optionsForScope(self, ui, name).enabled
                self:SetSectionOption(name, "enabled", not cur, ui.settingsScope)
                self:RefreshSettingsUI()
            end

            row.toggle = CreateFrame("CheckButton", nil, line, "UICheckButtonArtTemplate")
            row.toggle:SetSize(22, 22)
            row.toggle:SetPoint("LEFT", 8, 0)
            row.toggle:SetScript("OnClick", function(source)
                self:SetSectionOption(name, "enabled", source:GetChecked() and true or false, ui.settingsScope)
                self:RefreshSettingsUI()
            end)
            setRowHover(row.toggle, hoverBg, function(source)
                hoveredTooltip = source
                GameTooltip:SetOwner(source, "ANCHOR_RIGHT")
                GameTooltip:AddLine(self:L("tooltip.section_toggle"), 1, 1, 1, true)
                GameTooltip:Show()
            end, hideTooltip)
            row.toggle:SetScript("OnHide", hideTooltip)

            local nameBtn = CreateFrame("Button", nil, line)
            nameBtn:SetPoint("TOPLEFT", row.toggle, "TOPRIGHT", 2, 4)
            nameBtn:SetPoint("BOTTOMLEFT", row.toggle, "BOTTOMRIGHT", 2, -4)
            nameBtn:SetPoint("RIGHT", line, "LEFT", NAME_COL_WIDTH, 0)
            nameBtn:SetScript("OnClick", flipSection)
            setRowHover(nameBtn, hoverBg, function(source)
                hoveredTooltip = source
                GameTooltip:SetOwner(source, "ANCHOR_RIGHT")
                GameTooltip:AddLine(self:L("tooltip.section_toggle"), 1, 1, 1, true)
                GameTooltip:Show()
            end, hideTooltip)
            nameBtn:SetScript("OnHide", hideTooltip)
            row.nameButton = nameBtn

            local label = localizedLabel(ui, nameBtn, "section." .. name, COLOR.text, "GameFontHighlightSmall")
            label:SetPoint("LEFT", 4, 0)
            label:SetPoint("RIGHT", -4, 0)
            label:SetWordWrap(false)
            label:SetMaxLines(1)
            row.labelWidget = label

            -- Per-row reset button (shown only when overridden in current scope)
            local inherit = CreateFrame("Button", nil, line)
            inherit:SetSize(22, 22)
            inherit:SetPoint("RIGHT", -6, 0)
            inherit.fill, inherit.border = surface(inherit, COLOR.syncBg, COLOR.segActiveBorder)
            inherit:SetHighlightTexture(texture(inherit, COLOR.hover, "HIGHLIGHT", 1))
            inherit:SetPushedTexture(texture(inherit, COLOR.pressed, "ARTWORK", 1))
            local icon = inherit:CreateTexture(nil, "OVERLAY")
            icon:SetTexture("Interface\\Buttons\\UI-RefreshButton")
            icon:SetSize(12, 12)
            icon:SetPoint("CENTER", 0, 0)
            icon:SetVertexColor(0.95, 0.87, 0.72)
            inherit.icon = icon
            inherit:SetScript("OnClick", function(source)
                hideTooltip(source)
                self:ResetSectionOptions(name, ui.settingsScope)
                self:RefreshSettingsUI()
            end)
            setRowHover(inherit, hoverBg, function(source)
                hoveredTooltip = source
                GameTooltip:SetOwner(source, "ANCHOR_LEFT")
                GameTooltip:AddLine(self:L("tooltip.reset_one_title"), 1, 0.85, 0.40)
                local key = ui.settingsScope == "character" and "tooltip.reset_one_char" or "tooltip.reset_one_acc"
                GameTooltip:AddLine(self:L(key), 0.92, 0.91, 0.88, true)
                GameTooltip:Show()
            end, hideTooltip)
            inherit:SetScript("OnHide", hideTooltip)
            inherit:Hide()
            row.inherit = inherit

            local leftMostRight = inherit
            local rightGap = -6

            if name == "professions" then
                row.count = makeButton(line, "", 48, 22, function()
                    self:CycleProfessionMax(ui.settingsScope)
                    self:RefreshSettingsUI()
                end)
                row.count:SetPoint("RIGHT", inherit, "LEFT", -6, 0)
                setRowHover(row.count, hoverBg, function(source)
                    hoveredTooltip = source
                    GameTooltip:SetOwner(source, "ANCHOR_LEFT")
                    GameTooltip:AddLine(self:L("tooltip.recipe_count_title"), 1, 0.85, 0.40)
                    GameTooltip:AddLine(self:L("tooltip.recipe_count"), 0.92, 0.91, 0.88, true)
                    GameTooltip:Show()
                end, hideTooltip)
                row.count:SetScript("OnHide", hideTooltip)
                leftMostRight = row.count
            elseif name == "legacy" then
                local fseg = CreateFrame("Frame", nil, line)
                fseg:SetHeight(22)
                fseg:SetPoint("RIGHT", inherit, "LEFT", -6, 0)
                surface(fseg, COLOR.segBg, COLOR.line)
                local bRel = makeSegButton(fseg, "", 54, 20, function()
                    self:SetSectionOption(name, "legacyFilter", "relevant", ui.settingsScope)
                    self:RefreshSettingsUI()
                end)
                bRel:SetPoint("LEFT", 1, 0)
                localized(ui, bRel, "filter.relevant")
                local bAll = makeSegButton(fseg, "", 44, 20, function()
                    self:SetSectionOption(name, "legacyFilter", "all", ui.settingsScope)
                    self:RefreshSettingsUI()
                end)
                bAll:SetPoint("LEFT", bRel, "RIGHT", 1, 0)
                localized(ui, bAll, "filter.all")
                local function showFilterTip(source)
                    hoveredTooltip = source
                    GameTooltip:SetOwner(source, "ANCHOR_LEFT")
                    local opt = optionsForScope(self, ui, name)
                    addDiffTooltip(self:L("detail_tip.legacy_filter_title"),
                        self:L("filter.relevant"), self:L("detail_tip.legacy.relevant"),
                        self:L("filter.all"), self:L("detail_tip.legacy.all"),
                        opt.legacyFilter == "all")
                    GameTooltip:Show()
                end
                for _, b in ipairs({ bRel, bAll }) do
                    setRowHover(b, hoverBg, showFilterTip, hideTooltip)
                    b:SetScript("OnHide", hideTooltip)
                end
                row.filterSeg, row.filterRelevantBtn, row.filterAllBtn = fseg, bRel, bAll
                leftMostRight = fseg
            end

            if detailSet[name] or name == "professions" then
                local rightVal = name == "professions" and "reagents" or "full"
                local rightKey = name == "professions" and "btn.reagents" or "btn.full"
                local seg = CreateFrame("Frame", nil, line)
                seg:SetHeight(22)
                seg:SetPoint("RIGHT", leftMostRight, "LEFT", rightGap, 0)
                surface(seg, COLOR.segBg, COLOR.line)
                local bSum = makeSegButton(seg, "", 54, 20, function()
                    self:SetSectionOption(name, "detail", "summary", ui.settingsScope)
                    self:RefreshSettingsUI()
                end)
                bSum:SetPoint("LEFT", 1, 0)
                localized(ui, bSum, "btn.summary")
                local bFull = makeSegButton(seg, "", name == "professions" and 76 or 52, 20, function()
                    self:SetSectionOption(name, "detail", rightVal, ui.settingsScope)
                    self:RefreshSettingsUI()
                end)
                bFull:SetPoint("LEFT", bSum, "RIGHT", 1, 0)
                localized(ui, bFull, rightKey)
                local function showDetailTip(source)
                    hoveredTooltip = source
                    GameTooltip:SetOwner(source, "ANCHOR_LEFT")
                    local opt = optionsForScope(self, ui, name)
                    local isExpanded = opt.detail == rightVal
                    local rightLabel = self:L(rightKey)
                    addDiffTooltip(self:L("detail_tip.title", row.label or self:SectionLabel(name), rightLabel),
                        self:L("btn.summary"), self:L("detail_tip." .. name .. ".summary"),
                        rightLabel, self:L("detail_tip." .. name .. ".full"),
                        isExpanded)
                    GameTooltip:Show()
                end
                for _, b in ipairs({ bSum, bFull }) do
                    setRowHover(b, hoverBg, showDetailTip, hideTooltip)
                    b:SetScript("OnHide", hideTooltip)
                end
                row.detailSeg, row.detailSummaryBtn, row.detailFullBtn = seg, bSum, bFull
                leftMostRight = seg
            end

            local statusArea = CreateFrame("Frame", nil, line)
            statusArea:SetPoint("TOPLEFT", line, "TOPLEFT", STATUS_X, 0)
            statusArea:SetPoint("BOTTOMRIGHT", leftMostRight, "BOTTOMLEFT", -8, 0)
            statusArea:EnableMouse(true)
            row.statusArea = statusArea
            row.status = makeLabel(statusArea, "", COLOR.muted)
            row.status:SetPoint("LEFT", 0, 0)
            row.status:SetPoint("RIGHT", -18, 0)
            row.status:SetWordWrap(false)
            row.status:SetMaxLines(1)

            local infoHint = CreateFrame("Frame", nil, statusArea)
            infoHint:SetSize(13, 13)
            surface(infoHint, COLOR.panel, COLOR.dim)
            local infoChar = makeLabel(infoHint, "i", COLOR.dim)
            infoChar:SetPoint("CENTER", 0, 0)
            infoChar:SetJustifyH("CENTER")
            infoHint.label = infoChar
            infoHint:Hide()
            row.infoHint = infoHint

            setRowHover(statusArea, hoverBg, function(source)
                local hasOv = self:HasSectionOverride(name, ui.settingsScope)
                hoveredTooltip = source
                GameTooltip:SetOwner(source, "ANCHOR_RIGHT")
                GameTooltip:AddLine(row.label or self:SectionLabel(name), 1, 0.85, 0.40)
                GameTooltip:AddLine(row.statusText or "", 0.92, 0.91, 0.88, true)
                if row.reason then GameTooltip:AddLine(row.reason, 0.80, 0.79, 0.75, true) end
                if hasOv then
                    local ovKey = ui.settingsScope == "character" and "ui.override_char" or "ui.override_acc"
                    GameTooltip:AddLine(self:L(ovKey), 0.76, 0.65, 0.47, true)
                end
                GameTooltip:Show()
            end, hideTooltip)
            statusArea:SetScript("OnHide", hideTooltip)
            line:EnableMouse(true)
            line:SetScript("OnEnter", function() hoverBg:Show() end)
            line:SetScript("OnLeave", function() hoverBg:Hide() end)
            ui.rows[name] = row
            yOffset = yOffset + ROW_HEIGHT
        end
    end
end

local function toggleLauncher(self)
    local minimap = self.db and self.db.minimap
    if type(minimap) ~= "table" then return end
    minimap.hide = not minimap.hide
    if minimap.hide then
        if self.launcher then self.launcher:Hide() end
    elseif self.launcher then
        self.launcher:Show()
    else
        self:CreateLauncher()
    end
    self:RefreshSettingsUI()
end

local function buildPreferences(self, frame, ui)
    local prefs = CreateFrame("Frame", nil, frame)
    prefs:SetPoint("TOPLEFT", 0, -HEADER_HEIGHT - 1)
    prefs:SetPoint("BOTTOMRIGHT")
    ui.prefs = prefs

    local scroll = makeScroll(prefs)
    scroll:SetPoint("TOPLEFT", PAD, -12)
    scroll:SetPoint("BOTTOMRIGHT", -PAD - 16, 14)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(1, 340)
    scroll:SetScrollChild(body)
    ui.prefsScroll, ui.prefsBody = scroll, body

    -- Card 1: UI Language (inline 4-column grid: auto + 12 locales)
    local langCard = CreateFrame("Frame", nil, body)
    langCard:SetPoint("TOPLEFT", 0, 0)
    langCard:SetPoint("TOPRIGHT", 0, 0)
    surface(langCard, COLOR.panel, COLOR.line)
    ui.langCard = langCard

    local langTitle = localizedLabel(ui, langCard, "prefs.lang_title", COLOR.accent, "GameFontHighlight")
    langTitle:SetPoint("TOPLEFT", 14, -12)
    local langSub = localizedLabel(ui, langCard, "prefs.lang_sub", COLOR.dim)
    langSub:SetPoint("TOPRIGHT", -14, -14)
    langSub:SetJustifyH("RIGHT")

    ui.localeNames, ui.languageButtons, ui.languageOrder = {}, {}, {}
    local function addChoice(code, name)
        local key = code or "auto"
        local button = makeButton(langCard, name or "", 130, 26, function()
            self:SetLocaleOverride(code)
        end)
        setTooltip(button, "tooltip.locale")
        ui.languageButtons[key] = button
        ui.languageOrder[#ui.languageOrder + 1] = key
        if code then ui.localeNames[code] = name end
        return button
    end
    localized(ui, addChoice(nil, ""), "locale.auto")
    for _, choice in ipairs(self.localeChoices) do
        addChoice(choice[1], choice[2])
    end

    -- Card 2: Minimap Button & Window
    local miniCard = CreateFrame("Frame", nil, body)
    miniCard:SetPoint("TOPLEFT", langCard, "BOTTOMLEFT", 0, -12)
    miniCard:SetPoint("TOPRIGHT", langCard, "BOTTOMRIGHT", 0, -12)
    miniCard:SetHeight(112)
    surface(miniCard, COLOR.panel, COLOR.line)
    ui.minimapCard = miniCard

    local miniTitle = localizedLabel(ui, miniCard, "prefs.minimap_title", COLOR.accent, "GameFontHighlight")
    miniTitle:SetPoint("TOPLEFT", 14, -12)

    ui.clickMode = makeButton(miniCard, "", 190, 26, function()
        self:ToggleLeftClickAction()
        self:RefreshSettingsUI()
    end)
    ui.clickMode:SetPoint("TOPLEFT", 14, -38)
    setTooltip(ui.clickMode, "tooltip.minimap_click")

    ui.launcherVisibility = makeButton(miniCard, "", 140, 26, function() toggleLauncher(self) end)
    ui.launcherVisibility:SetPoint("LEFT", ui.clickMode, "RIGHT", 8, 0)
    setTooltip(ui.launcherVisibility, "tooltip.minimap_visibility")

    ui.resetWindowBtn = localizedButton(ui, miniCard, "btn.reset_window", 168, 26, function()
        self:ResetWindow()
    end)
    ui.resetWindowBtn:SetPoint("LEFT", ui.launcherVisibility, "RIGHT", 8, 0)
    setTooltip(ui.resetWindowBtn, "tooltip.reset_window")

    ui.minimapDesc = localizedLabel(ui, miniCard, "prefs.minimap_desc", COLOR.muted)
    ui.minimapDesc:SetPoint("TOPLEFT", 14, -74)
    ui.minimapDesc:SetPoint("TOPRIGHT", -14, -74)
    ui.minimapDesc:SetJustifyV("TOP")
end

local function layoutSegContainer(container, buttons, gap)
    local total = 2
    for index, btn in ipairs(buttons) do
        if index > 1 then total = total + gap end
        total = total + btn:GetWidth()
    end
    container:SetWidth(total + 2)
end

layoutResult = function(frame, ui)
    local width = frame:GetWidth()
    ui.edit:SetWidth(math.max(1, width - 2 * PAD - 40))
    ui.noticeBody:SetWidth(math.max(1, width - 2 * PAD - 40))
    ui.sectionList:SetWidth(math.max(1, width - 2 * PAD - 26))

    local prefsWidth = math.max(200, width - 2 * PAD - 18)
    ui.prefsBody:SetWidth(prefsWidth)
    local cols, gap, padX, topY, btnH = 4, 6, 14, 38, 26
    local cellW = math.max(80, math.floor((prefsWidth - 2 * padX - (cols - 1) * gap) / cols))
    local totalLangs = #ui.languageOrder
    for index, key in ipairs(ui.languageOrder) do
        local idx0 = index - 1
        local col = idx0 % cols
        local row = math.floor(idx0 / cols)
        local btn = ui.languageButtons[key]
        btn:SetWidth(cellW)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", padX + col * (cellW + gap), -topY - row * (btnH + gap))
    end
    local langRows = math.ceil(totalLangs / cols)
    local langHeight = topY + langRows * btnH + (langRows - 1) * gap + 14
    ui.langCard:SetHeight(langHeight)
    local descHeight = math.max(26, math.ceil(ui.minimapDesc:GetStringHeight()))
    local miniHeight = 76 + descHeight + 12
    ui.minimapCard:SetHeight(miniHeight)
    ui.prefsBody:SetHeight(langHeight + 12 + miniHeight)

    local noticeHeight = 0
    if ui.notice:IsShown() then
        local textHeight = math.max(16, math.ceil(ui.actions:GetStringHeight()))
        ui.noticeBody:SetHeight(textHeight)
        noticeHeight = math.min(84, textHeight) + 34
        ui.notice:SetHeight(noticeHeight)
    end
    ui.resultPanel:SetPoint("BOTTOMRIGHT", -PAD, noticeHeight > 0 and noticeHeight + 22 or 14)
end

function Addon:BuildWindow()
    if self.window then return self.window end
    local frame = CreateFrame("Frame", WINDOW_NAME, UIParent)
    if type(UISpecialFrames) == "table" then
        local found
        for _, name in pairs(UISpecialFrames) do
            if name == WINDOW_NAME then found = true break end
        end
        if not found then table.insert(UISpecialFrames, WINDOW_NAME) end
    end
    frame:SetFrameStrata("DIALOG")
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:SetClampedToScreen(true)
    surface(frame, COLOR.window, COLOR.border)
    local ui = { localeStrings = {} }
    self.window, self.ui = frame, ui
    applyGeometry(self, frame)
    buildMain(self, frame, ui)
    buildSections(self, frame, ui)
    buildPreferences(self, frame, ui)
    buildHeader(self, frame, ui)
    frame:SetScript("OnSizeChanged", function() layoutResult(frame, ui) end)
    showView(ui, "result")
    setButtonEnabled(ui.select, false)
    self:RefreshLocaleUI()
    return frame
end

local function statusText(self, entry, enabled, hasReport)
    if not enabled then
        if hasReport and (not entry or entry.level ~= "off") then
            return "off", self:L("status.off_next"), entry and entry.reason
        end
        return "off", self:L("status.off"), entry and entry.reason
    end
    if not hasReport then return "none", self:L("status.pending") end
    if not entry then return "none", self:L("status.missing") end
    if entry.level == "off" then return "stale", self:L("status.on_next"), entry.reason end
    return entry.level, entry.text or self:L("status.missing"), entry.reason
end

local function refreshSummaryStrip(self, ui, counts, hasReport)
    if not hasReport then
        ui.summaryPending:Show()
        for _, key in ipairs(ui.summaryOrder) do ui.summaryItems[key]:Hide() end
        return
    end
    ui.summaryPending:Hide()
    local labelKeys = {
        ok = "sum.ok",
        stale = "sum.stale",
        action = "sum.action",
        warn = "sum.warn",
        error = "sum.error",
    }
    local x = 10
    for _, key in ipairs(ui.summaryOrder) do
        local count = counts[key] or 0
        local item = ui.summaryItems[key]
        local showItem = key == "ok" or key == "error" or count > 0
        if showItem then
            item.label:SetText(self:L(labelKeys[key], count))
            if key == "error" and count == 0 then
                item.label:SetTextColor(unpack(COLOR.dim))
                item.dot:SetColorTexture(unpack(COLOR.dim))
            else
                item.label:SetTextColor(unpack(item.defaultTextColor))
                item.dot:SetColorTexture(unpack(LEVELS[key] or COLOR.muted))
            end
            local sw = item.label.GetStringWidth and item.label:GetStringWidth() or 0
            local itemW = (type(sw) == "number" and sw > 0) and (math.ceil(sw) + 16) or 76
            item:SetWidth(itemW)
            item:ClearAllPoints()
            item:SetPoint("LEFT", x, 0)
            item:Show()
            x = x + itemW + 10
        else
            item:Hide()
        end
    end
end

local function refreshDynamicButtonWidths(ui)
    fitButtonWidth(ui.resultTab, 54, 24, 72)
    fitButtonWidth(ui.sectionsTab, 72, 34, 92)
    fitButtonWidth(ui.prefsTab, 68, 24, 90)
    fitButtonWidth(ui.exportBtn, 74, 24, 88)

    fitButtonWidth(ui.select, 96, 22, 118)
    fitButtonWidth(ui.kindButtons.report, 52, 18, 66)
    fitButtonWidth(ui.kindButtons.diag, 74, 18, 96)
    layoutSegContainer(ui.outputKindGroup, { ui.kindButtons.report, ui.kindButtons.diag }, 2)
    fitButtonWidth(ui.lastBtn, 70, 20, 86)
    fitButtonWidth(ui.playedBtn, 86, 20, 108)

    fitButtonWidth(ui.scopeButtons.account, 84, 18, 102)
    fitButtonWidth(ui.scopeButtons.character, 82, 18, 102)
    layoutSegContainer(ui.scopeGroup, { ui.scopeButtons.account, ui.scopeButtons.character }, 2)
    fitButtonWidth(ui.syncBtn, 112, 20, 136)

    local presetList = {}
    for _, preset in ipairs(Addon.presetChoices) do
        local b = ui.presetButtons[preset]
        fitButtonWidth(b, 44, 16, 60)
        presetList[#presetList + 1] = b
    end
    layoutSegContainer(ui.presetGroup, presetList, 2)

    fitButtonWidth(ui.clickMode, 150, 22, 190)
    fitButtonWidth(ui.launcherVisibility, 116, 22, 144)
    fitButtonWidth(ui.resetWindowBtn, 140, 22, 174)
end

local function positionInfoHint(row)
    if not row.reason then
        row.infoHint:Hide()
        return
    end
    local sw = row.status.GetStringWidth and row.status:GetStringWidth() or 0
    local x = (type(sw) == "number" and sw > 0) and (math.ceil(sw) + 6) or 0
    row.infoHint:ClearAllPoints()
    if x > 0 then
        row.infoHint:SetPoint("LEFT", row.status, "LEFT", x, 0)
    else
        row.infoHint:SetPoint("RIGHT", row.statusArea, "RIGHT", -2, 0)
    end
    row.infoHint:Show()
end

function Addon:RefreshSettingsUI()
    local ui = self.ui
    if not ui then return end
    local report, summary = self.lastReport, {}
    if report then
        for _, entry in ipairs(self:SectionSummary(report)) do summary[entry.name] = entry end
    end

    local scope = ui.settingsScope
    local activePreset = scope == "character" and self:GetCharacterPreset() or self:GetPreset()
    for name, button in pairs(ui.presetButtons) do
        styleSegButton(button, name == activePreset, false)
    end

    local charOvCount = self:CountSectionOverrides("character")
    local accOvCount = self:CountSectionOverrides("account")
    if charOvCount > 0 then
        ui.scopeButtons.character:SetText(self:L("settings_scope.character_count", charOvCount))
    else
        ui.scopeButtons.character:SetText(self:L("settings_scope.character"))
    end
    for name, button in pairs(ui.scopeButtons) do
        styleSegButton(button, name == scope, false)
    end

    if scope == "character" then
        local hasOv = charOvCount > 0
        ui.syncBtn:SetText(hasOv and self:L("btn.sync_char", charOvCount) or self:L("btn.synced_char"))
        setButtonEnabled(ui.syncBtn, hasOv)
        ui.syncBtn.fill:SetColorTexture(unpack(hasOv and COLOR.syncBg or COLOR.syncDisabled))
        ui.syncBtn.border:SetColorTexture(unpack(hasOv and COLOR.accent or COLOR.line))
    else
        local hasOv = accOvCount > 0
        ui.syncBtn:SetText(hasOv and self:L("btn.reset_acc", accOvCount) or self:L("btn.using_preset"))
        setButtonEnabled(ui.syncBtn, hasOv)
        ui.syncBtn.fill:SetColorTexture(unpack(hasOv and COLOR.syncBg or COLOR.syncDisabled))
        ui.syncBtn.border:SetColorTexture(unpack(hasOv and COLOR.accent or COLOR.line))
    end

    local activeKind = (ui.kind == "diag" or ui.kind == "last_diag") and "diag" or "report"
    for kind, button in pairs(ui.kindButtons) do
        styleSegButton(button, kind == activeKind, false)
    end

    local enabledCount, scopeEnabled = 0, 0
    local stripCounts = { ok = 0, stale = 0, action = 0, warn = 0, error = 0 }
    for _, name in ipairs(self.order) do
        local row = ui.rows[name]
        local enabled = self:IsSectionEnabled(name)
        if enabled then enabledCount = enabledCount + 1 end
        local options = optionsForScope(self, ui, name)
        if options.enabled then scopeEnabled = scopeEnabled + 1 end

        row.toggle:SetChecked(options.enabled)
        row.labelWidget:SetTextColor(unpack(options.enabled and COLOR.text or COLOR.dim))

        local level, status, reason = statusText(self, summary[name], enabled, report ~= nil)
        row.statusText = status
        row.reason = type(reason) == "string" and self:Clean(reason) or nil
        if row.reason == "" or row.reason == status then row.reason = nil end
        local scopeText = summary[name] and summary[name].scopeText
        if scopeText then row.reason = row.reason and (row.reason .. "\n" .. scopeText) or scopeText end
        row.status:SetText(status)
        row.status:SetTextColor(unpack(LEVELS[level] or COLOR.muted))
        positionInfoHint(row)

        if enabled and report then
            if level == "error" then
                stripCounts.error = stripCounts.error + 1
            elseif level == "action" then
                stripCounts.action = stripCounts.action + 1
            elseif level == "warn" or level == "unsupported" then
                stripCounts.warn = stripCounts.warn + 1
            elseif level == "stale" then
                stripCounts.stale = stripCounts.stale + 1
            else
                stripCounts.ok = stripCounts.ok + 1
            end
        end

        local hasOv = self:HasSectionOverride(name, scope)
        if hasOv then
            row.overrideBar:Show()
            row.inherit:Show()
        else
            row.overrideBar:Hide()
            row.inherit:Hide()
        end

        if row.detailSeg then
            local rightVal = name == "professions" and "reagents" or "full"
            local isExpanded = options.detail == rightVal
            styleMiniSegButton(row.detailSummaryBtn, not isExpanded, false)
            styleMiniSegButton(row.detailFullBtn, isExpanded, true)
            fitButtonWidth(row.detailSummaryBtn, 44, 14, 52)
            local isProf = name == "professions"
            fitButtonWidth(row.detailFullBtn, isProf and 62 or 44, 14, isProf and 76 or 50)
            layoutSegContainer(row.detailSeg, { row.detailSummaryBtn, row.detailFullBtn }, 1)
        end
        if row.count then
            row.count:SetText(self:L("btn.recipe_count", options.maxRecipes))
            fitButtonWidth(row.count, 36, 14, 46)
        end
        if row.filterSeg then
            local isAll = options.legacyFilter == "all"
            styleMiniSegButton(row.filterRelevantBtn, not isAll, false)
            styleMiniSegButton(row.filterAllBtn, isAll, true)
            fitButtonWidth(row.filterRelevantBtn, 44, 14, 54)
            fitButtonWidth(row.filterAllBtn, 36, 14, 44)
            layoutSegContainer(row.filterSeg, { row.filterRelevantBtn, row.filterAllBtn }, 1)
        end
    end

    -- Master checkbox & group counts
    local totalSections = #self.order
    ui.masterCheck:SetChecked(scopeEnabled == totalSections)
    if scopeEnabled > 0 and scopeEnabled < totalSections then
        ui.masterPartial:Show()
    else
        ui.masterPartial:Hide()
    end
    ui.masterLabel:SetText(self:L("ui.sections_count", scopeEnabled, totalSections))

    for _, grp in pairs(ui.groupHeaders) do
        local onInGroup = 0
        for _, secName in ipairs(grp.sections) do
            if optionsForScope(self, ui, secName).enabled then onInGroup = onInGroup + 1 end
        end
        grp.count:SetText(onInGroup .. "/" .. #grp.sections)
    end

    -- Sections tab status dot
    if report and stripCounts.error > 0 then
        ui.sectionsDot:SetColorTexture(unpack(LEVELS.error))
        ui.sectionsDot:Show()
    elseif report and (stripCounts.action + stripCounts.warn) > 0 then
        ui.sectionsDot:SetColorTexture(unpack(LEVELS.action))
        ui.sectionsDot:Show()
    else
        ui.sectionsDot:Hide()
    end

    -- Summary strip & Result meta pill
    refreshSummaryStrip(self, ui, stripCounts, report ~= nil)
    local effPreset = self:GetCharacterPreset() or self:GetPreset()
    local presetName = self:L("preset." .. effPreset)
    if charOvCount > 0 then presetName = presetName .. self:L("ui.char_override_tag") end
    ui.updated:SetText(self:L("ui.meta_pill", presetName, enabledCount, totalSections))

    local at = self:Val(report and report.startedAt)
    if report and ui.kind ~= "help" and not ui.messageKey then
        ui.resultTime:SetText("(" .. self:UIDate(at) .. ")")
        ui.resultTime:Show()
    else
        ui.resultTime:SetText("")
        ui.resultTime:Hide()
    end

    -- Preferences controls
    local clickMode = self:LeftClickAction() == "export" and "minimap.click_export" or "minimap.click_window"
    ui.clickMode:SetText(self:L(clickMode))
    local minimap = self.db and self.db.minimap
    ui.launcherVisibility:SetText(self:L(type(minimap) == "table" and minimap.hide
        and "btn.show_launcher" or "btn.hide_launcher"))
    setButtonEnabled(ui.launcherVisibility, type(minimap) == "table")

    -- Action notice box
    local notices = {}
    if report and (ui.kind == "report" or ui.kind == "diag" or ui.kind == "last" or ui.kind == "last_diag") then
        for _, line in ipairs(self:NeedsAction(report)) do
            if type(line) == "string" and line ~= "" then
                notices[#notices + 1] = self:L("notice.item", line)
            end
        end
    end
    local actions = table.concat(notices, "\n")
    if actions ~= ui.actionText then
        ui.actionText = actions
        ui.actions:SetText(actions)
        ui.noticeScroll:SetVerticalScroll(0)
    end
    if #notices > 0 then
        ui.noticeTitle:SetText(self:L("notice.title", #notices))
        ui.notice:Show()
    else
        ui.notice:Hide()
    end

    refreshDynamicButtonWidths(ui)
    layoutResult(self.window, ui)
end

local function refreshResultHeader(self, ui)
    ui.title:SetText(self:L(TITLES[ui.kind] or TITLES.report))
    if ui.resultLines then
        ui.resultSize:SetText(self:L("ui.result_size", ui.resultLines, ui.resultCharacters))
        ui.resultSize:Show()
    else
        ui.resultSize:SetText("")
        ui.resultSize:Hide()
    end
    ui.copyHint:SetText(self:L("ui.copy"))
    ui.copyHint:SetTextColor(unpack(COLOR.muted))
end

local function refreshBindingLabels(self)
    BINDING_HEADER_FOREVERCHARACTEREXPORT = self:L("addon.title")
    BINDING_NAME_FCE_TOGGLE_WINDOW = self:L("binding.toggle_window")
    BINDING_NAME_FCE_EXPORT_NOW = self:L("binding.export_now")
end

local function refreshNativeSettings(self)
    local panel = self.nativeSettingsPanel
    if not panel or not panel.openButton then return end
    panel.title:SetText(self:L("addon.title"))
    panel.desc:SetText(self:L("native.desc"))
    panel.openButton:SetText(self:L("btn.open_window"))
    panel.sectionsButton:SetText(self:L("btn.open_sections"))
end

function Addon:RefreshLocaleUI()
    refreshBindingLabels(self)
    refreshNativeSettings(self)
    local ui = self.ui
    if ui then
        for widget, translation in pairs(ui.localeStrings) do
            widget:SetText(self:L(unpack(translation)))
        end
        for _, row in pairs(ui.rows) do row.label = row.labelWidget:GetText() end
        local preference = self:GetLocalePreference()
        local selected = (preference and ui.localeNames[preference]) and preference or "auto"
        for code, button in pairs(ui.languageButtons) do
            local isSel = code == selected
            button.fill:SetColorTexture(unpack(isSel and COLOR.primary or COLOR.button))
            button.border:SetColorTexture(unpack(isSel and COLOR.accent or COLOR.line))
            setButtonLabelColor(button, isSel and COLOR.accentText or COLOR.text)
        end
        refreshResultHeader(self, ui)
        if ui.messageKey then
            ui.rawText = self:L(ui.messageKey)
            ui.edit:SetText(ui.rawText)
        end
        self:RefreshSettingsUI()
    end
    local source = hoveredTooltip
    if source and GameTooltip:IsOwned(source) and GameTooltip:IsShown() then
        GameTooltip:Hide()
        source:GetScript("OnEnter")(source)
    end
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

local function resultSize(text)
    local characters, lines = 0, 0
    -- Each valid UTF-8 code point has one byte outside the continuation-byte range.
    for byte in text:gmatch("[^\128-\191]") do
        characters = characters + 1
        if byte == "\n" then lines = lines + 1 end
    end
    if text ~= "" and text:sub(-1) ~= "\n" then lines = lines + 1 end
    return lines, characters
end

function Addon:ShowText(text, kind, autoSelect, messageKey)
    local frame = openWindow(self, "result")
    local ui = self.ui
    ui.kind = kind or "report"
    ui.messageKey = messageKey
    ui.rawText = text
    ui.resultLines, ui.resultCharacters = nil, nil
    if not messageKey and ui.kind ~= "help" then
        ui.resultLines, ui.resultCharacters = resultSize(text)
    end
    refreshResultHeader(self, ui)
    ui.empty:Hide()
    setButtonEnabled(ui.select, text ~= "")
    frame.edit:ClearFocus()
    frame.edit:SetText(text)
    frame.edit:SetCursorPosition(0)
    self:RefreshSettingsUI()
    if autoSelect then selectResult(frame.edit) end
    ui.scroll:SetVerticalScroll(0)
end

-- Run("last") reuses the last in-session snapshot. Report and diagnostic exports collect current data.
function Addon:Run(mode)
    if mode == "last" then
        if not self.lastReport then
            showMessage(self, "ui.no_snapshot", "last")
        elseif self.lastMode == "diag" then
            self:ShowText(self:Export(self.lastReport, true), "last_diag", true)
        else
            self:ShowText(self:Report(self.lastReport, true), "last", true)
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
-- Minimap launcher & AddOn Compartment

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
        self:ShowWindow("sections")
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
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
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
    bindTooltip(button, "ANCHOR_LEFT", function()
        GameTooltip:AddLine(self:L("addon.title"))
        local leftClick = self:LeftClickAction() == "export" and "minimap.left_export" or "minimap.left_window"
        GameTooltip:AddLine(self:L(leftClick), 1, 1, 1)
        GameTooltip:AddLine(self:L("minimap.right_settings"), 1, 1, 1)
        GameTooltip:AddLine(self:L("minimap.drag"), 0.7, 0.7, 0.7)
    end)
    placeButton(button)
    self.launcher = button
end

-- Compartment left-click follows LeftClickAction() just like the minimap button.
function ForeverCharacterExport_CompartmentClick(_, buttonName)
    if buttonName == "RightButton" then
        Addon:ShowWindow("sections")
    elseif buttonName == "LeftButton" or buttonName == nil then
        if Addon:LeftClickAction() == "export" then
            Addon:Run("report")
        else
            Addon:ToggleWindow()
        end
    end
end

function ForeverCharacterExport_CompartmentEnter(_, button)
    if not button then return end
    GameTooltip:SetOwner(button, "ANCHOR_LEFT")
    GameTooltip:AddLine(Addon:L("addon.title"))
    local leftClick = Addon:LeftClickAction() == "export" and "minimap.left_export" or "minimap.left_window"
    GameTooltip:AddLine(Addon:L(leftClick), 1, 1, 1)
    GameTooltip:AddLine(Addon:L("minimap.right_settings"), 1, 1, 1)
    GameTooltip:Show()
end

function ForeverCharacterExport_CompartmentLeave(_, button)
    if button then hideTooltip(button) end
end

-- Register one lazy canvas at login. Contents are built only when first shown.
local function registerNativeSettings(self)
    if self.nativeSettingsPanel or type(Settings) ~= "table"
        or type(Settings.RegisterCanvasLayoutCategory) ~= "function"
        or type(Settings.RegisterAddOnCategory) ~= "function" then return end

    local panel = CreateFrame("Frame")
    panel:Hide()
    panel:SetScript("OnShow", function(canvas)
        if not canvas.openButton then
            local title = makeLabel(canvas, "", COLOR.accent, "GameFontHighlightLarge")
            title:SetPoint("TOPLEFT", 16, -16)
            local desc = makeLabel(canvas, "", COLOR.muted, "GameFontHighlight")
            desc:SetPoint("TOPLEFT", 16, -46)
            desc:SetPoint("TOPRIGHT", -16, -46)
            desc:SetJustifyV("TOP")
            local openBtn = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
            openBtn:SetSize(200, 30)
            openBtn:SetPoint("TOPLEFT", 16, -96)
            openBtn:SetScript("OnClick", function() self:ShowWindow("result") end)
            local secBtn = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
            secBtn:SetSize(200, 30)
            secBtn:SetPoint("LEFT", openBtn, "RIGHT", 10, 0)
            secBtn:SetScript("OnClick", function() self:ShowWindow("sections") end)
            canvas.title, canvas.desc = title, desc
            canvas.openButton, canvas.sectionsButton = openBtn, secBtn
        end
        refreshNativeSettings(self)
    end)
    local category = Settings.RegisterCanvasLayoutCategory(panel, self:L("addon.title"))
    Settings.RegisterAddOnCategory(category)
    self.nativeSettingsPanel = panel
end

function ForeverCharacterExport_ToggleWindow()
    Addon:ToggleWindow()
end

function ForeverCharacterExport_ExportNow()
    Addon:Run("report")
end

-- Native Keybindings can rebuild its categories as soon as it sees ADDON_LOADED.
refreshBindingLabels(Addon)
Addon:On("ADDON_LOADED", function(self, _, loaded)
    if loaded == self.name then refreshBindingLabels(self) end
end)

Addon:On("PLAYER_LOGIN", function(self)
    registerNativeSettings(self)
    self:CreateLauncher()
end)

Addon:On("TIME_PLAYED_MSG", function(self)
    if not self.ui then return end
    self:RefreshSettingsUI()
    local source = hoveredTooltip
    if source and source == self.ui.playedBtn and GameTooltip:IsOwned(source) and GameTooltip:IsShown() then
        GameTooltip:Hide()
        source:GetScript("OnEnter")(source)
    end
end)

-- ---------------------------------------------------------------------------------------------------------------
-- Slash command. Keep export immediate for macros.

local function handleLocaleCommand(self, argument)
    if argument == "" then
        self:ShowWindow("prefs")
        return
    end
    local requested = argument:lower()
    if requested == "auto" then
        self:SetLocaleOverride(nil)
        return
    end
    for _, choice in ipairs(self.localeChoices) do
        local code = choice[1]
        if requested == code:lower() and self:SetLocaleOverride(code) then return end
    end
    print(self:L("slash.locale_invalid"))
end

function Addon:HandleSlash(message)
    local command, argument = (message or ""):match("^%s*(%S*)%s*(.-)%s*$")
    command = command:lower()
    if command == "" or command == "window" or command == "toggle" then
        self:ToggleWindow()
    elseif command == "hide" then
        if self.window then self.window:Hide() end
    elseif command == "button" then
        toggleLauncher(self)
    elseif command == "last" or command == "diag" then
        self:Run(command)
    elseif command == "export" or command == "all" then
        self:Run("report")
    elseif command == "locale" then
        handleLocaleCommand(self, argument)
    elseif command == "help" then
        showMessage(self, "slash.help", "help")
    elseif command == "played" then
        requestPlayedTime(self)
    else
        showMessage(self, "slash.unknown", "help")
    end
end

SLASH_FOREVERCHARACTEREXPORT1 = "/fce"
SLASH_FOREVERCHARACTEREXPORT2 = "/charexport"
SlashCmdList.FOREVERCHARACTEREXPORT = function(message) Addon:HandleSlash(message) end
