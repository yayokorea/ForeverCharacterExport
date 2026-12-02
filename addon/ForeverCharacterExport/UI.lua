local _, Addon = ...
-- luacheck: read globals Minimap GameTooltip GetCursorPosition GameFontHighlight GameFontHighlightSmall
-- luacheck: read globals GameFontDisable GameFontDisableSmall UISpecialFrames
-- luacheck: read globals Settings IsMouseButtonDown
-- luacheck: globals SLASH_FOREVERCHARACTEREXPORT1 SLASH_FOREVERCHARACTEREXPORT2
-- luacheck: globals BINDING_HEADER_FOREVERCHARACTEREXPORT BINDING_NAME_FCE_TOGGLE_WINDOW BINDING_NAME_FCE_EXPORT_NOW
-- luacheck: globals ForeverCharacterExport_ToggleWindow ForeverCharacterExport_ExportNow
-- luacheck: globals ForeverCharacterExport_CompartmentClick ForeverCharacterExport_CompartmentEnter
-- luacheck: globals ForeverCharacterExport_CompartmentLeave

-- Widget evidence in references/upstream/Interface/AddOns:
--  * Blizzard_APIDocumentationGenerated/SimpleFrameAPIDocumentation.lua: movement, sizing and user placement.
--    StartMoving/StartSizing/StopMovingOrSizing are protected APIs used only on our ordinary frame.
--    SimpleEditBoxAPIDocumentation.lua: multiline, unrestricted text length, focus and selection.
--  * Blizzard_SharedXML/SecureScrollTemplates.xml shows native ScrollFrame range, offset and wheel scripts.
--    Blizzard_UIPanels_Game/Mainline/QuestMapFrame.lua shows native scroll offsets and child rect updates.
--    Blizzard_SharedTalentUI/Blizzard_SharedTalentFrame.lua shows scaled cursor coordinates and mouse state.
--  * Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:1642 shows the native resize handle and mouse scripts.
--    Shared/Button/CheckButtonTemplates.xml:42 defines the checkbox art, including active and highlight textures.
--  * Blizzard_MainMenuBarBagButtons/Shared/MainMenuBarBagButtons.lua:187 uses solid native textures, and
--    Blizzard_FrameXMLUtil/Mainline/QuestUtils.lua:292-300 sets button state textures. Stock font objects follow
--    the client's locale, including koKR.
--  * Build 71139: SimpleButton, SimpleFontString and SimpleScrollFrame generated API docs cover disabled fonts,
--    highlight textures, text wrapping and scroll child updates. UIParentPanelManager handles UISpecialFrames.

local WINDOW = { width = 748, height = 562, minWidth = 610, minHeight = 420, maxWidth = 1700, maxHeight = 1300 }
local PAD, ROW_HEIGHT, STATUS_X = 18, 40, 200
local DETAIL_WIDTH, DETAIL_RIGHT, INHERIT_WIDTH = 76, 168, 82
local WINDOW_NAME = "ForeverCharacterExportWindow"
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
    report = "title.report", diag = "title.diag", last = "title.last", last_diag = "title.last_diag",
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
    local disabledFont = height >= 27 and GameFontDisable or GameFontDisableSmall
    if disabledFont then button:SetDisabledFontObject(disabledFont) end
    button:SetText(label)
    button:SetScript("OnClick", onClick)
    return button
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
        addLines()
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

local function separator(parent, y)
    local line = texture(parent, COLOR.line, "BORDER")
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", PAD, y)
    line:SetPoint("TOPRIGHT", -PAD, y)
    line:SetHeight(1)
end

local function makeScroll(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    local track = CreateFrame("Frame", nil, parent)
    track:SetWidth(10)
    track:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 6, 0)
    track:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 6, 0)
    texture(track, COLOR.line)
    track:EnableMouse(true)
    track:Hide()

    local thumb = CreateFrame("Frame", nil, track)
    texture(thumb, COLOR.muted)
    thumb:EnableMouse(true)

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

    local title = localizedLabel(ui, header, "addon.title", COLOR.text, "GameFontHighlightLarge")
    title:SetPoint("LEFT", PAD, 0)
    local version = localizedLabel(ui, header, "addon.version", COLOR.muted, nil, self.version)
    version:SetPoint("LEFT", title, "RIGHT", 8, 0)
    local close = localizedButton(ui, header, "btn.close", 28, 28, function() frame:Hide() end)
    close:SetPoint("RIGHT", -12, 0)
    ui.settingsTab = localizedButton(ui, header, "tab.settings", 82, 28, function()
        showView(ui, "settings")
        self:RefreshSettingsUI()
    end)
    ui.settingsTab:SetPoint("RIGHT", close, "LEFT", -10, 0)
    ui.resultTab = localizedButton(ui, header, "tab.result", 82, 28, function() showView(ui, "result") end)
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

    local export = localizedButton(ui, main, "btn.export", 112, 32, function() self:Run("report") end, true)
    export:SetPoint("TOPLEFT", PAD, -14)
    ui.select = localizedButton(ui, main, "btn.select", 114, 32, function() selectResult(ui.edit) end)
    ui.select:SetPoint("LEFT", export, "RIGHT", 8, 0)
    ui.updated = makeLabel(main, "", COLOR.muted)
    ui.updated:SetPoint("RIGHT", main, "TOPRIGHT", -PAD, -30)
    ui.updated:SetPoint("LEFT", ui.select, "RIGHT", 14, 0)
    ui.updated:SetJustifyH("RIGHT")
    ui.updated:SetWordWrap(false)
    ui.updated:SetMaxLines(1)

    local panel = CreateFrame("Frame", nil, main)
    panel:SetPoint("TOPLEFT", PAD, -60)
    ui.resultPanel = panel
    surface(panel, COLOR.panel)
    ui.title = makeLabel(panel, "", COLOR.accent, "GameFontHighlight")
    ui.title:SetPoint("TOPLEFT", 12, -10)
    local copy = localizedLabel(ui, panel, "ui.copy", COLOR.muted)
    copy:SetPoint("TOPRIGHT", -12, -12)
    ui.title:SetPoint("TOPRIGHT", copy, "TOPLEFT", -12, 2)
    ui.title:SetWordWrap(false)
    ui.title:SetMaxLines(1)
    ui.resultSize = makeLabel(panel, "", COLOR.muted)
    ui.resultSize:SetPoint("TOPLEFT", 12, -30)
    ui.resultSize:SetPoint("TOPRIGHT", -12, -30)

    local scroll = makeScroll(panel)
    scroll:SetPoint("TOPLEFT", 12, -36)
    scroll:SetPoint("BOTTOMRIGHT", -30, 10)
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
    ui.empty:SetPoint("TOPLEFT", 14, -46)
    ui.empty:SetPoint("TOPRIGHT", -14, -46)

    local notice = CreateFrame("Frame", nil, main)
    notice:SetPoint("BOTTOMLEFT", PAD, 16)
    notice:SetPoint("BOTTOMRIGHT", -PAD, 16)
    ui.notice = notice
    surface(notice, COLOR.notice, COLOR.primary)
    ui.noticeTitle = makeLabel(notice, "", COLOR.accent)
    ui.noticeTitle:SetPoint("TOPLEFT", 12, -8)
    local noticeScroll = makeScroll(notice)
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

local function optionsForScope(self, ui, name)
    if ui.settingsScope == "account" then return self:GetAccountSectionOptions(name) end
    return self:GetSectionOptions(name)
end

local function buildRows(self, settings, ui)
    local function setAll(enabled)
        self:SetAllSections(enabled, ui.settingsScope)
        self:RefreshSettingsUI()
    end
    local allOff = localizedButton(ui, settings, "btn.all_off", 130, 25, function() setAll(false) end)
    allOff:SetPoint("TOPRIGHT", -PAD, -12)
    setTooltip(allOff, "tooltip.all_off")
    local allOn = localizedButton(ui, settings, "btn.all_on", 130, 25, function() setAll(true) end)
    allOn:SetPoint("RIGHT", allOff, "LEFT", -6, 0)
    setTooltip(allOn, "tooltip.all_on")

    ui.presetButtons = {}
    local previous
    for _, preset in ipairs(self.presetChoices) do
        local button = localizedButton(ui, settings, "preset." .. preset, 92, 25, function()
            if ui.settingsScope == "character" then
                self:SetCharacterPreset(preset)
            else
                self:SetPreset(preset)
            end
            self:RefreshSettingsUI()
        end)
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", 4, 0)
        else
            button:SetPoint("TOPLEFT", PAD, -12)
        end
        setTooltip(button, preset == "compact" and "tooltip.preset_compact" or "tooltip.preset")
        ui.presetButtons[preset], previous = button, button
    end

    ui.settingsScope, ui.scopeButtons = "account", {}
    previous = nil
    for _, scope in ipairs({ "account", "character" }) do
        local button = localizedButton(ui, settings, "settings_scope." .. scope, 142, 25, function()
            ui.settingsScope = scope
            self:RefreshSettingsUI()
        end)
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", 4, 0)
        else
            button:SetPoint("TOPLEFT", PAD, -43)
        end
        setTooltip(button, "tooltip.settings_scope_" .. scope)
        ui.scopeButtons[scope], previous = button, button
    end

    local panel = CreateFrame("Frame", nil, settings)
    panel:SetPoint("TOPLEFT", PAD, -90)
    panel:SetPoint("BOTTOMRIGHT", -PAD, 99)
    surface(panel, COLOR.panel)
    local scroll = makeScroll(panel)
    scroll:SetPoint("TOPLEFT", 1, -1)
    scroll:SetPoint("BOTTOMRIGHT", -28, 1)
    local heading = localizedLabel(ui, settings, "ui.sections", COLOR.accent)
    heading:SetPoint("BOTTOMLEFT", scroll, "TOPLEFT", 7, 6)
    local statusHeading = localizedLabel(ui, settings, "ui.recent_status", COLOR.muted)
    statusHeading:SetPoint("BOTTOMLEFT", scroll, "TOPLEFT", STATUS_X - 1, 6)
    local detailHeading = localizedLabel(ui, settings, "ui.detail_heading", COLOR.muted)
    detailHeading:SetPoint("BOTTOMLEFT", scroll, "TOPRIGHT", -DETAIL_RIGHT - DETAIL_WIDTH, 6)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(1, #self.order * ROW_HEIGHT)
    scroll:SetScrollChild(list)
    ui.rows, ui.settingsScroll, ui.sectionList = {}, scroll, list

    local detailSet = {}
    for _, name in ipairs(self.detailSections) do detailSet[name] = true end
    for index, name in ipairs(self.order) do
        local row = {}
        local line = CreateFrame("Frame", nil, list)
        line:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
        line:SetPoint("TOPRIGHT", 0, -(index - 1) * ROW_HEIGHT)
        line:SetHeight(ROW_HEIGHT)
        if index % 2 == 0 then texture(line, COLOR.stripe) end

        row.toggle = CreateFrame("CheckButton", nil, line, "UICheckButtonArtTemplate")
        row.toggle:SetSize(24, 24)
        row.toggle:SetPoint("LEFT", 8, 0)
        row.toggle:SetScript("OnClick", function(source)
            self:SetSectionOption(name, "enabled", source:GetChecked() and true or false, ui.settingsScope)
            self:RefreshSettingsUI()
        end)
        setTooltip(row.toggle, "tooltip.section_toggle")
        local label = localizedLabel(ui, line, "section." .. name, COLOR.text, "GameFontHighlight")
        row.labelWidget = label
        label:SetPoint("LEFT", row.toggle, "RIGHT", 7, 0)
        label:SetPoint("RIGHT", line, "LEFT", STATUS_X - 8, 0)
        label:SetWordWrap(false)
        label:SetMaxLines(1)

        local statusArea = CreateFrame("Frame", nil, line)
        statusArea:SetPoint("TOPLEFT", row.toggle, "TOPRIGHT", 5, 5)
        statusArea:SetPoint("BOTTOMRIGHT", -DETAIL_RIGHT - DETAIL_WIDTH - 9, 3)
        statusArea:EnableMouse(true)
        row.status = makeLabel(statusArea, "", COLOR.muted)
        row.status:SetPoint("TOPLEFT", line, "TOPLEFT", STATUS_X - 1, -3)
        row.status:SetPoint("BOTTOMRIGHT", statusArea, "BOTTOMRIGHT")
        row.status:SetWordWrap(false)
        row.status:SetMaxLines(1)
        bindTooltip(statusArea, "ANCHOR_RIGHT", function()
            GameTooltip:AddLine(row.label)
            GameTooltip:AddLine(row.statusText, 0.92, 0.91, 0.88, true)
            if row.reason then GameTooltip:AddLine(row.reason, 0.82, 0.81, 0.76, true) end
        end)

        if detailSet[name] or name == "professions" then
            row.detail = makeButton(line, "", DETAIL_WIDTH, 26, function()
                local current = optionsForScope(self, ui, name).detail
                local expanded = name == "professions" and "reagents" or "full"
                self:SetSectionOption(name, "detail", current == expanded and "summary" or expanded, ui.settingsScope)
                self:RefreshSettingsUI()
            end)
            row.detail:SetPoint("RIGHT", -DETAIL_RIGHT, 0)
            setTooltip(row.detail, name == "professions" and "tooltip.profession_detail" or "tooltip.detail")
        end
        if name == "professions" then
            row.count = makeButton(line, "", 61, 26, function()
                self:CycleProfessionMax(ui.settingsScope)
                self:RefreshSettingsUI()
            end)
            row.count:SetPoint("LEFT", row.detail, "RIGHT", 6, 0)
            setTooltip(row.count, "tooltip.recipe_count")
        elseif name == "legacy" then
            row.filter = makeButton(line, "", 76, 26, function()
                local current = optionsForScope(self, ui, name).legacyFilter
                self:SetSectionOption(name, "legacyFilter", current == "all" and "relevant" or "all", ui.settingsScope)
                self:RefreshSettingsUI()
            end)
            row.filter:SetPoint("LEFT", row.detail, "RIGHT", 6, 0)
            setTooltip(row.filter, "tooltip.legacy_filter")
        end
        row.inherit = localizedButton(ui, line, "btn.inherit", INHERIT_WIDTH, 26, function()
            self:ResetSectionOptions(name, ui.settingsScope)
            self:RefreshSettingsUI()
        end)
        row.inherit:SetPoint("RIGHT", -4, 0)
        setTooltip(row.inherit, "tooltip.inherit")
        ui.rows[name] = row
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

local function showMessage(self, key, kind)
    self:ShowText(self:L(key), kind, false, key)
end

local function requestPlayedTime(self)
    if not self:RequestPlayedTime() then showMessage(self, "slash.played_unavailable", "help") end
end

local function buildLanguagePicker(self, settings, ui)
    local picker = CreateFrame("Frame", nil, settings)
    ui.languagePicker = picker
    ui.language = makeButton(settings, "", 264, 25, function()
        if picker:IsShown() then picker:Hide() else picker:Show() end
    end)
    ui.language:SetPoint("TOPRIGHT", -PAD, -43)
    setTooltip(ui.language, "tooltip.locale")

    local width, height, gap = 144, 24, 6
    local columns = 2
    local rows = math.ceil((#self.localeChoices + 1) / columns)
    picker:SetSize(columns * (width + gap) + gap, rows * (height + gap) + gap)
    picker:SetPoint("TOPRIGHT", ui.language, "BOTTOMRIGHT", 0, -2)
    picker:SetFrameLevel(settings:GetFrameLevel() + 8)
    picker:EnableMouse(true)
    surface(picker, COLOR.header, COLOR.border)

    ui.localeNames, ui.languageButtons = {}, {}
    local function addChoice(index, code, name)
        local button = makeButton(picker, name, width, height, function()
            self:SetLocaleOverride(code)
            picker:Hide()
        end)
        button:SetPoint("TOPLEFT", gap + index % columns * (width + gap),
            -gap - math.floor(index / columns) * (height + gap))
        ui.languageButtons[code or "auto"] = button
        if code then ui.localeNames[code] = name end
        return button
    end
    localized(ui, addChoice(0, nil, ""), "locale.auto")
    for index, choice in ipairs(self.localeChoices) do
        addChoice(index, choice[1], choice[2])
    end
    picker:Hide()
    settings:SetScript("OnHide", function() picker:Hide() end)
end

local function buildSettings(self, frame, ui)
    local settings = CreateFrame("Frame", nil, frame)
    settings:SetPoint("TOPLEFT", 0, -52)
    settings:SetPoint("BOTTOMRIGHT")
    ui.settings = settings
    buildRows(self, settings, ui)

    local tools = localizedLabel(ui, settings, "ui.report_tools", COLOR.muted)
    tools:SetPoint("BOTTOMLEFT", PAD, 68)
    local raw = localizedButton(ui, settings, "btn.raw", 155, 26, function() self:Run("diag") end)
    raw:SetPoint("BOTTOMLEFT", PAD + 140, 61)
    setTooltip(raw, "tooltip.raw")
    local last = localizedButton(ui, settings, "btn.last", 130, 26, function() self:Run("last") end)
    last:SetPoint("LEFT", raw, "RIGHT", 6, 0)
    setTooltip(last, "tooltip.last")
    local played = localizedButton(ui, settings, "btn.played", 125, 26, function() requestPlayedTime(self) end)
    played:SetPoint("LEFT", last, "RIGHT", 6, 0)
    setTooltip(played, "tooltip.played")

    local minimap = localizedLabel(ui, settings, "minimap.heading", COLOR.muted)
    minimap:SetPoint("BOTTOMLEFT", PAD, 29)
    ui.clickMode = makeButton(settings, "", 186, 26, function()
        self:ToggleLeftClickAction()
        self:RefreshSettingsUI()
    end)
    ui.clickMode:SetPoint("BOTTOMLEFT", PAD + 140, 22)
    setTooltip(ui.clickMode, "tooltip.minimap_click")
    ui.launcherVisibility = makeButton(settings, "", 104, 26, function() toggleLauncher(self) end)
    ui.launcherVisibility:SetPoint("LEFT", ui.clickMode, "RIGHT", 6, 0)
    setTooltip(ui.launcherVisibility, "tooltip.minimap_visibility")
    buildLanguagePicker(self, settings, ui)
end

local function layoutResult(frame, ui)
    local width = frame:GetWidth()
    ui.scroll:SetPoint("TOPLEFT", 12, ui.resultSize:IsShown() and -52 or -36)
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
    separator(frame, -52)
    local ui = { localeStrings = {} }
    self.window, self.ui = frame, ui
    applyGeometry(self, frame)
    buildMain(self, frame, ui)
    buildSettings(self, frame, ui)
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

function Addon:RefreshSettingsUI()
    local ui = self.ui
    if not ui then return end
    local report, summary, enabledCount = self.lastReport, {}, 0
    if report then
        for _, entry in ipairs(self:SectionSummary(report)) do summary[entry.name] = entry end
    end
    local preset, scope = self:GetPreset(), ui.settingsScope
    if scope == "character" then preset = self:GetCharacterPreset() end
    for name, button in pairs(ui.presetButtons) do
        button.fill:SetColorTexture(unpack(name == preset and COLOR.primary or COLOR.button))
    end
    for name, button in pairs(ui.scopeButtons) do
        button.fill:SetColorTexture(unpack(name == scope and COLOR.primary or COLOR.button))
    end
    for _, name in ipairs(self.order) do
        local row = ui.rows[name]
        local enabled = self:IsSectionEnabled(name)
        if enabled then enabledCount = enabledCount + 1 end
        local options = optionsForScope(self, ui, name)
        row.toggle:SetChecked(options.enabled)
        local level, status, reason = statusText(self, summary[name], enabled, report ~= nil)
        row.statusText = status
        row.reason = type(reason) == "string" and self:Clean(reason) or nil
        if row.reason == "" or row.reason == status then row.reason = nil end
        local scopeText = summary[name] and summary[name].scopeText
        if scopeText then row.reason = row.reason and (row.reason .. "\n" .. scopeText) or scopeText end
        row.status:SetText(row.reason and self:L("ui.status_more", status) or status)
        row.status:SetTextColor(unpack(LEVELS[level] or COLOR.muted))
        setButtonEnabled(row.inherit, self:HasSectionOverride(name, scope))
        if row.count then
            row.detail:SetText(self:L(options.detail == "reagents" and "btn.reagents" or "btn.summary"))
            row.count:SetText(self:L("btn.recipe_count", options.maxRecipes))
        elseif row.detail then
            row.detail:SetText(self:L(options.detail == "full" and "btn.full" or "btn.summary"))
        end
        if row.filter then row.filter:SetText(self:L("filter." .. options.legacyFilter)) end
    end
    local clickMode = self:LeftClickAction() == "export" and "minimap.click_export" or "minimap.click_window"
    ui.clickMode:SetText(self:L(clickMode))
    local minimap = self.db and self.db.minimap
    ui.launcherVisibility:SetText(self:L(type(minimap) == "table" and minimap.hide
        and "btn.show_launcher" or "btn.hide_launcher"))
    setButtonEnabled(ui.launcherVisibility, type(minimap) == "table")
    local at = self:Val(report and report.startedAt)
    local collected = report and self:UIDate(at) or self:L("status.pending")
    ui.updated:SetText(self:L("ui.updated", collected, enabledCount, #self.order))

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
end

local function refreshBindingLabels(self)
    BINDING_HEADER_FOREVERCHARACTEREXPORT = self:L("addon.title")
    BINDING_NAME_FCE_TOGGLE_WINDOW = self:L("binding.toggle_window")
    BINDING_NAME_FCE_EXPORT_NOW = self:L("binding.export_now")
end

function Addon:RefreshLocaleUI()
    refreshBindingLabels(self)
    local panel = self.nativeSettingsPanel
    if panel and panel.openButton then panel.openButton:SetText(self:L("btn.open_settings")) end
    local ui = self.ui
    if ui then
        for widget, translation in pairs(ui.localeStrings) do
            widget:SetText(self:L(unpack(translation)))
        end
        for _, row in pairs(ui.rows) do row.label = row.labelWidget:GetText() end
        local preference = self:GetLocalePreference()
        local name = ui.localeNames[preference]
        ui.language:SetText(self:L("locale.label", name or self:L("locale.auto")))
        local selected = name and preference or "auto"
        for code, button in pairs(ui.languageButtons) do
            button.fill:SetColorTexture(unpack(code == selected and COLOR.primary or COLOR.button))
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
    -- A newline at the end terminates the last line.
    if text ~= "" and text:sub(-1) ~= "\n" then lines = lines + 1 end
    return lines, characters
end

function Addon:ShowText(text, kind, autoSelect, messageKey)
    local frame = openWindow(self)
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

-- The 70790 compartment passes (addonName, buttonName) for activation and (addonName, button) for hover.
function ForeverCharacterExport_CompartmentClick(_, buttonName)
    if buttonName == "RightButton" then
        Addon:ShowWindow("settings")
    elseif buttonName == "LeftButton" or buttonName == nil then
        Addon:ToggleWindow()
    end
end

function ForeverCharacterExport_CompartmentEnter(_, button)
    if not button then return end
    GameTooltip:SetOwner(button, "ANCHOR_LEFT")
    GameTooltip:AddLine(Addon:L("addon.title"))
    GameTooltip:AddLine(Addon:L("minimap.left_window"), 1, 1, 1)
    GameTooltip:AddLine(Addon:L("minimap.right_settings"), 1, 1, 1)
    GameTooltip:Show()
end

function ForeverCharacterExport_CompartmentLeave(_, button)
    if button then hideTooltip(button) end
end

-- Register one canvas at login. Its contents and the main add-on window are built only when opened.
local function registerNativeSettings(self)
    if self.nativeSettingsPanel or type(Settings) ~= "table"
        or type(Settings.RegisterCanvasLayoutCategory) ~= "function"
        or type(Settings.RegisterAddOnCategory) ~= "function" then return end

    local panel = CreateFrame("Frame")
    panel:Hide()
    panel:SetScript("OnShow", function(canvas)
        if not canvas.openButton then
            local button = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
            button:SetSize(260, 30)
            button:SetPoint("TOPLEFT", 16, -16)
            button:SetScript("OnClick", function() self:ShowWindow("settings") end)
            canvas.openButton = button
        end
        canvas.openButton:SetText(self:L("btn.open_settings"))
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

-- ---------------------------------------------------------------------------------------------------------------
-- Slash command. Keep export immediate for macros.

local function handleLocaleCommand(self, argument)
    if argument == "" then
        self:ShowWindow("settings")
        self.ui.languagePicker:Show()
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
