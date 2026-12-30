local _, Addon = ...
-- luacheck: read globals Minimap GameTooltip GetCursorPosition GameFontHighlight GameFontHighlightSmall
-- luacheck: read globals GameFontDisable GameFontDisableSmall GameFontHighlightLarge UISpecialFrames
-- luacheck: read globals Settings IsMouseButtonDown InCombatLockdown C_Timer Constants
-- luacheck: read globals ToggleLegacyChallenges LegacySystemFrame
-- luacheck: read globals OpenProfessionUIToSkillLine ToggleProfessionsBook
-- luacheck: read globals C_TradeSkillUI
-- luacheck: globals SLASH_FOREVERCHARACTEREXPORT1 SLASH_FOREVERCHARACTEREXPORT2
-- luacheck: globals BINDING_HEADER_FOREVERCHARACTEREXPORT BINDING_NAME_FCE_TOGGLE_WINDOW BINDING_NAME_FCE_EXPORT_NOW
-- luacheck: globals ForeverCharacterExport_ToggleWindow ForeverCharacterExport_ExportNow
-- luacheck: globals ForeverCharacterExport_CompartmentClick ForeverCharacterExport_CompartmentEnter
-- luacheck: globals ForeverCharacterExport_CompartmentLeave

-- Widget evidence in references/upstream-71139/Interface/AddOns:
--  * SimpleFrameAPIDocumentation.lua: movement, sizing, SetToplevel, user placement.
--  * SimpleEditBoxAPIDocumentation.lua: multiline, SetMaxLetters(0), HasFocus, HighlightText.
--  * Blizzard_SharedXML/SharedUIPanelTemplates.xml:2185: OnEditFocusGained / OnEditFocusLost on EditBox.
--  * Blizzard_SharedXML/SecureScrollTemplates.xml: ScrollFrame range, offset, and mouse wheel scripts.
--  * Blizzard_LegacySystem/Blizzard_LegacySystem_Bootstrap.lua:23: ToggleLegacyChallenges().
--  * Blizzard_LegacySystem/Blizzard_LegacyChallenges.lua:23,42: search widget and ACHIEVEMENT_SEARCH_UPDATED.
--  * Blizzard_Professions/Blizzard_Professions_Bootstrap.lua:13: OpenProfessionUIToSkillLine(skillLineID).
--  * Blizzard_ProfessionsBook/Blizzard_ProfessionsBook_Bootstrap.lua:7: ToggleProfessionsBook().
--  * Blizzard_APIDocumentationGenerated/OsDocumentation.lua:10: CopyToClipboard has HasRestrictions = true.

local WINDOW = { width = 920, height = 600, minWidth = 560, minHeight = 420, maxWidth = 1280, maxHeight = 960 }
local BP_NARROW, BP_WIDE = 720, 1000
local HEADER_WIDE, HEADER_NARROW, FOOTER_HEIGHT = 48, 78, 48
local ROW_HEIGHT, ROW_HEIGHT_NARROW, GROUP_HEIGHT = 36, 54, 26
local NAME_COL_WIDTH, STATUS_X = 180, 188
local MAX_PROF_ROWS = 6
local UI_PRESETS = { "compact", "standard", "full", "custom" }
local WINDOW_NAME = "ForeverCharacterExportWindow"

local SECTION_GROUPS = {
    { id = "core", sections = { "character", "equipment", "bags", "bank" } },
    { id = "prog", sections = { "quests", "talents", "skills", "reputation", "currency", "legacy", "bosskills" } },
    { id = "combat", sections = { "spells", "spelldetails", "pet", "actionbars", "auras",
        "classstate", "combatdetails" } },
    { id = "other", sections = { "flightpaths", "professions", "planning", "addons" } },
}
Addon.sectionGroups = SECTION_GROUPS

-- Theme B: WoW Obsidian (exact tokens from dev/redesign-preview.html)
local COLOR = {
    window = { 0.078, 0.086, 0.098, 1 },       -- #141619
    toolbar = { 0.110, 0.122, 0.141, 1 },      -- #1C1F24
    panel = { 0.051, 0.059, 0.071, 1 },        -- #0D0F12
    card = { 0.094, 0.106, 0.125, 1 },         -- #181B20
    stripe = { 0.082, 0.094, 0.110, 1 },       -- #15181C
    hover = { 0.145, 0.161, 0.196, 1 },        -- #252932
    hoverTint = { 1, 0.94, 0.80, 0.07 },
    rowHover = { 0.145, 0.161, 0.196, 0.75 },
    active = { 0.071, 0.078, 0.094, 1 },       -- #121418
    borderOuter = { 0.235, 0.259, 0.302, 1 },  -- #3C424D
    borderInner = { 0.161, 0.176, 0.212, 1 },  -- #292D36
    divider = { 0.141, 0.157, 0.188, 1 },      -- #242830

    text = { 0.937, 0.929, 0.910, 1 },         -- #EFEDE8
    secondary = { 0.706, 0.729, 0.769, 1 },    -- #B4BAC4
    muted = { 0.494, 0.522, 0.569, 1 },        -- #7E8591

    accent = { 0.839, 0.706, 0.463, 1 },       -- #D6B476
    accentSoft = { 0.200, 0.176, 0.137, 1 },   -- subtle gold fill on dark
    accentBorder = { 0.722, 0.584, 0.345, 1 }, -- #B89558
    primaryBg = { 0.369, 0.286, 0.149, 1 },    -- #5E4926
    primaryHover = { 0.451, 0.353, 0.188, 1 }, -- #735A30
    primaryText = { 0.992, 0.969, 0.922, 1 },  -- #FDF7EB

    btnBg = { 0.141, 0.157, 0.188, 1 },        -- #242830
    btnHover = { 0.184, 0.204, 0.247, 1 },     -- #2F343F
    btnBorder = { 0.239, 0.263, 0.314, 1 },    -- #3D4350
    segBg = { 0.051, 0.059, 0.071, 1 },
    miniActive = { 0.145, 0.161, 0.196, 1 },
    miniExpanded = { 0.235, 0.188, 0.118, 1 },
    syncBg = { 0.235, 0.188, 0.118, 1 },
    syncDisabled = { 0.094, 0.106, 0.125, 1 },

    ok = { 0.486, 0.831, 0.604, 1 },           -- #7CD49A
    okBg = { 0.098, 0.165, 0.125, 1 },
    info = { 0.498, 0.718, 0.910, 1 },         -- #7FB7E8
    infoBg = { 0.102, 0.145, 0.192, 1 },
    action = { 0.949, 0.600, 0.290, 1 },       -- #F2994A (coral)
    actionBg = { 0.204, 0.141, 0.090, 1 },
    error = { 0.941, 0.443, 0.471, 1 },        -- #F07178
    errorBg = { 0.220, 0.106, 0.118, 1 },

    closeHover = { 0.55, 0.20, 0.22, 0.65 },
    pressed = { 0, 0, 0, 0.28 },
    track = { 0.075, 0.082, 0.098, 1 },
    thumb = { 0.212, 0.235, 0.282, 1 },
    thumbHover = { 0.298, 0.333, 0.400, 1 },
    transparent = { 0, 0, 0, 0 },
}

local LEVELS = {
    ok = COLOR.ok,
    off = COLOR.muted,
    info = COLOR.info,
    warn = COLOR.action,
    error = COLOR.error,
    unsupported = { 0.780, 0.651, 0.851, 1 },
    stale = COLOR.info,
    action = COLOR.action,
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

-- ---------------------------------------------------------------------------------------------------------------
-- Low-level widget helpers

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
    local border = texture(frame, edge or COLOR.borderInner)
    local fill = texture(frame, color, "BACKGROUND", 1, 1)
    return fill, border
end

local function divider(parent, color)
    local line = texture(parent, color or COLOR.divider, "BORDER")
    line:ClearAllPoints()
    line:SetHeight(1)
    return line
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
    button.fill, button.border = surface(button,
        primary and COLOR.primaryBg or COLOR.btnBg,
        primary and COLOR.accent or COLOR.btnBorder)
    button:SetHighlightTexture(texture(button,
        primary and COLOR.primaryHover or COLOR.hoverTint, "HIGHLIGHT", 1))
    button:SetPushedTexture(texture(button, COLOR.pressed, "ARTWORK", 1))
    button:SetNormalFontObject(height >= 28 and GameFontHighlight or GameFontHighlightSmall)
    local disabledFont = height >= 28 and GameFontDisable or GameFontDisableSmall
    if disabledFont then button:SetDisabledFontObject(disabledFont) end
    button:SetText(label)
    if primary then setButtonLabelColor(button, COLOR.primaryText) end
    button:SetScript("OnClick", onClick)
    return button
end

local function makeGhostButton(parent, label, width, height, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    button.fill, button.border = surface(button, COLOR.transparent, COLOR.transparent)
    button:SetHighlightTexture(texture(button, COLOR.hoverTint, "HIGHLIGHT", 1))
    button:SetPushedTexture(texture(button, COLOR.pressed, "ARTWORK", 1))
    button:SetNormalFontObject(GameFontHighlightSmall)
    if GameFontDisableSmall then button:SetDisabledFontObject(GameFontDisableSmall) end
    button:SetText(label)
    setButtonLabelColor(button, COLOR.secondary)
    button:SetScript("OnClick", onClick)
    return button
end

local function makeSegButton(parent, label, width, height, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    button.fill, button.border = surface(button, COLOR.transparent, COLOR.transparent)
    button:SetHighlightTexture(texture(button, COLOR.hoverTint, "HIGHLIGHT", 1))
    button:SetPushedTexture(texture(button, COLOR.pressed, "ARTWORK", 1))
    button:SetNormalFontObject(GameFontHighlightSmall)
    if GameFontDisableSmall then button:SetDisabledFontObject(GameFontDisableSmall) end
    button:SetText(label)
    button:SetScript("OnClick", onClick)
    return button
end

local function styleSegButton(button, active, expanded)
    if active then
        button.fill:SetColorTexture(unpack(expanded and COLOR.miniExpanded or COLOR.accentSoft))
        button.border:SetColorTexture(unpack(COLOR.accentBorder))
        setButtonLabelColor(button, COLOR.accent)
    else
        button.fill:SetColorTexture(unpack(COLOR.transparent))
        button.border:SetColorTexture(unpack(COLOR.transparent))
        setButtonLabelColor(button, COLOR.secondary)
    end
end

local function styleMiniSegButton(button, active, expanded)
    if active then
        if expanded then
            button.fill:SetColorTexture(unpack(COLOR.miniExpanded))
            button.border:SetColorTexture(unpack(COLOR.accentBorder))
            setButtonLabelColor(button, COLOR.accent)
        else
            button.fill:SetColorTexture(unpack(COLOR.miniActive))
            button.border:SetColorTexture(unpack(COLOR.btnBorder))
            setButtonLabelColor(button, COLOR.text)
        end
    else
        button.fill:SetColorTexture(unpack(COLOR.transparent))
        button.border:SetColorTexture(unpack(COLOR.transparent))
        setButtonLabelColor(button, COLOR.muted)
    end
end

local function setButtonEnabled(button, enabled)
    button:SetEnabled(enabled)
    button.fill:SetAlpha(enabled and 1 or 0.45)
    if button.border then button.border:SetAlpha(enabled and 1 or 0.45) end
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
    GameTooltip:AddLine(title, 0.84, 0.71, 0.46)
    local c1 = secondSelected and COLOR.muted or COLOR.primaryText
    local c2 = secondSelected and COLOR.primaryText or COLOR.muted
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
    widget:SetText(Addon:L(unpack(ui.localeStrings[widget])))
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
    track:SetWidth(12)
    track:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 4, 0)
    track:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 4, 0)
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
        local thumbHeight = math.min(height - 1, math.max(24, height * height / (height + range)))
        travel = height - thumbHeight
        thumbTop = travel * math.max(0, math.min(1, scroll:GetVerticalScroll() / range))
        thumb:SetHeight(thumbHeight)
        thumb:SetPoint("TOPLEFT", track, "TOPLEFT", 2, -thumbTop)
        thumb:SetPoint("TOPRIGHT", track, "TOPRIGHT", -2, -thumbTop)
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

-- ---------------------------------------------------------------------------------------------------------------
-- Geometry & breakpoint helpers

local function validNumber(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function breakpointFor(width)
    if width < BP_NARROW then return "narrow" end
    if width >= BP_WIDE then return "wide" end
    return "standard"
end

local function padFor(bp)
    if bp == "narrow" then return 12 end
    if bp == "wide" then return 20 end
    return 16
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

local buildMain, buildSections, buildPreferences
local layoutWindow
local refreshFooter
local refreshSideRail
local refreshDiagnosticsCard

function Addon:ResetWindow()
    if type(self.db) == "table" then self.db.window = {} end
    local frame = self.window
    if not frame then return end
    frame:ClearAllPoints()
    clampSize(frame, WINDOW.width, WINDOW.height)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    self:SaveWindow()
    if self.ui then layoutWindow(self, frame, self.ui) end
end

local function selectResult(edit, ui)
    edit:SetFocus()
    edit:HighlightText()
    if ui then
        ui.isSelected = true
        ui.hasEditFocus = true
        refreshFooter(Addon, ui)
    end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Quick Capture live probes & Blizzard panel triggers (verified against references/upstream-71139/)

local function legacyPageOpen()
    if type(LegacySystemFrame) ~= "table" or type(LegacySystemFrame.IsShown) ~= "function" then return false end
    local ok, shown = pcall(LegacySystemFrame.IsShown, LegacySystemFrame)
    -- See LegacySystemFrameMixin:ToggleChallenges, CHALLENGES_PAGE_IDX (Blizzard_LegacySystem.lua).
    return ok and shown and LegacySystemFrame.currentPage == 2
end

local function probeLegacyState(self, ui)
    local factionID = type(Constants) == "table" and type(Constants.LegacyConsts) == "table"
        and Constants.LegacyConsts.LEGACY_REWARD_TRACK_FACTION_ID
    if type(factionID) == "number" then
        local renown = self:Val(self:Probe("C_MajorFactions.GetCurrentRenownLevel", factionID))
        if type(renown) == "number" and renown <= 0 then return "locked" end
    end
    local page = type(LegacySystemFrame) == "table" and LegacySystemFrame.ChallengesPage
    local list = type(page) == "table" and page.CategoryList
    local box = type(list) == "table" and list.SearchBox
    if type(box) == "table" and type(box.HasText) == "function" then
        local ok, value = pcall(box.HasText, box)
        if ok then
            local safe, active = self:Sanitize(value)
            if safe and active == true then return "filtered" end -- including zero matching rows
        end
    end
    local count = self:Val(self:Probe("GetNumFilteredAchievements"))
    if type(count) == "number" and count > 0 then return "captured" end
    if ui and ui.capturePending and ui.capturePending.legacy then return "loading" end
    return "missing"
end

-- A panel that already shows the requested content may send no event at all, so never wait without a limit.
local function waitForCapture(self, ui, key)
    local token = {}
    ui.capturePending[key] = token
    -- UITimerDocumentation.lua: C_Timer.After(seconds, callback).
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(10, function()
            if ui.capturePending[key] ~= token then return end
            ui.capturePending[key] = nil
            if self.window:IsShown() then self:RefreshSettingsUI() end
        end)
    end
    refreshSideRail(self, ui)
end

local function openLegacyChallenges(self, ui)
    if self:InCombat() then return false end
    if probeLegacyState(self, ui) == "locked" then return false end
    local opened = false
    if type(LegacySystemFrame) == "table" and type(LegacySystemFrame.IsShown) == "function" then
        if legacyPageOpen() then
            -- Already open. Blizzard owns the query and its async result set; never clear it or
            -- toggle the window closed. A filtered search must be cleared by its owner.
            refreshSideRail(self, ui)
            return true
        elseif type(LegacySystemFrame.ShowChallenges) == "function" then
            opened = pcall(LegacySystemFrame.ShowChallenges, LegacySystemFrame)
        end
    end
    if not opened and type(ToggleLegacyChallenges) == "function" then
        opened = pcall(ToggleLegacyChallenges)
    end
    if opened then
        waitForCapture(self, ui, "legacy")
    end
    return opened
end

local function openProfession(self, ui, skillLineID)
    if self:InCombat() then return false end
    local opened = false
    if type(skillLineID) == "number" and skillLineID > 0 then
        if type(OpenProfessionUIToSkillLine) == "function" then
            opened = pcall(OpenProfessionUIToSkillLine, skillLineID)
        elseif type(C_TradeSkillUI) == "table" and type(C_TradeSkillUI.OpenTradeSkill) == "function" then
            local ok, res = pcall(C_TradeSkillUI.OpenTradeSkill, skillLineID)
            opened = ok and res ~= false
        end
    end
    if not opened and type(ToggleProfessionsBook) == "function" then
        opened = pcall(ToggleProfessionsBook)
    end
    if opened then
        waitForCapture(self, ui, "prof:" .. tostring(skillLineID or "book"))
    end
    return opened
end

local function formatShortPlayed(seconds)
    if type(seconds) ~= "number" or seconds < 0 then return nil end
    local s = math.floor(seconds)
    local d = math.floor(s / 86400)
    local h = math.floor((s % 86400) / 3600)
    local m = math.floor((s % 3600) / 60)
    if d > 0 then return string.format("%dd %dh", d, h) end
    if h > 0 then return string.format("%dh %dm", h, m) end
    return string.format("%dm", m)
end

local function showMessage(self, key, kind)
    self:ShowText(self:L(key), kind, false, key)
end

local function requestPlayedTime(self, inlineOnly)
    if self.RequestPlayedTime and self:RequestPlayedTime() then
        local token = {}
        self.playedRequestToken = token
        self.playedError = nil
        -- UITimerDocumentation.lua: C_Timer.After(seconds, callback). If absent, do not lock out retry.
        self.playedPending = type(C_Timer) == "table" and type(C_Timer.After) == "function" or nil
        if self.playedPending then
            C_Timer.After(10, function()
                if self.playedRequestToken ~= token then return end
                self.playedRequestToken, self.playedPending = nil, nil
                if self.ui and self.window:IsShown() then refreshSideRail(self, self.ui) end
            end)
        end
        if self.ui and self.window:IsShown() then refreshSideRail(self, self.ui) end
        return true
    end
    self.playedRequestToken, self.playedPending = nil, nil
    self.playedError = true
    if inlineOnly and self.ui then
        refreshSideRail(self, self.ui)
    else
        showMessage(self, "slash.played_unavailable", "help")
    end
    return false
end

-- ---------------------------------------------------------------------------------------------------------------
-- View switching & auto-report preparation

local function normalizeView(view)
    if view == "settings" or view == "sections" then return "sections" end
    if view == "prefs" then return "prefs" end
    return "result"
end

-- Explicit preview options are isolated from SavedVariables. Unlike an automatic account
-- export, a user-requested preview becomes the in-session /last report.
local function collectResult(self, ui, trigger, preset, mode, selectText)
    local options = preset and self:SnapshotOptions(preset)
    local report = self:Collect(trigger, options)
    self.lastReport, self.lastMode = report, mode == "diag" and "diag" or "report"
    ui.previewPreset, ui.settingsDirty, self.captureDirty = preset, nil, nil
    local text = mode == "diag" and self:Export(report, false) or self:Report(report, false)
    self:ShowText(text, self.lastMode, selectText)
end

local function showView(self, ui, view, skipAutoCollect, fresh)
    local active = normalizeView(view)
    if ui.activeView ~= active then ui.confirmReset = nil end
    ui.activeView = active
    if active == "result" and not ui.edit then buildMain(self, self.window, ui) end
    if active == "sections" and not ui.rows then buildSections(self, self.window, ui) end
    if active == "prefs" and not ui.diagEdit then buildPreferences(self, self.window, ui) end
    if active ~= "result" and ui.edit then ui.edit:ClearFocus() end
    if active == "result" then ui.main:Show() else ui.main:Hide() end
    if active == "sections" then ui.sections:Show() else ui.sections:Hide() end
    if active == "prefs" then ui.prefs:Show() else ui.prefs:Hide() end
    if ui.railToggleBtn then
        if active == "result" then ui.railToggleBtn:Show() else ui.railToggleBtn:Hide() end
    end

    for key, tab in pairs(ui.tabs) do
        local isCurrent = key == active
        if isCurrent then
            tab.underline:Show()
            setButtonLabelColor(tab, COLOR.accent)
        else
            tab.underline:Hide()
            setButtonLabelColor(tab, COLOR.secondary)
        end
    end

    if active == "result" and not skipAutoCollect then
        if fresh or not ui.rawText or ui.settingsDirty or (self.captureDirty and ui.kind == "report") then
            local preset = not fresh and not ui.settingsDirty and ui.previewPreset or nil
            collectResult(self, ui, "window open", preset)
            return true -- ShowText has refreshed the visible controls.
        end
    end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Header

local function makeHeaderTab(ui, parent, key, onClick)
    local tab = CreateFrame("Button", nil, parent)
    tab:SetSize(80, 36)
    tab:SetHighlightTexture(texture(tab, COLOR.hoverTint, "HIGHLIGHT"))
    tab:SetNormalFontObject(GameFontHighlight)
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
    header:SetHeight(HEADER_WIDE - 2)
    texture(header, COLOR.toolbar)
    local bottomLine = divider(header, COLOR.borderInner)
    bottomLine:SetPoint("BOTTOMLEFT")
    bottomLine:SetPoint("BOTTOMRIGHT")
    ui.header = header

    local title = localizedLabel(ui, header, "addon.title", COLOR.text, "GameFontHighlight")
    ui.brandTitle = title
    local version = localizedLabel(ui, header, "addon.version", COLOR.muted, "GameFontHighlightSmall", self.version)
    ui.brandVersion = version

    local tabBar = CreateFrame("Frame", nil, header)
    tabBar:SetHeight(34)
    local tabDivider = divider(tabBar, COLOR.divider)
    tabDivider:SetPoint("TOPLEFT")
    tabDivider:SetPoint("TOPRIGHT")
    tabDivider:Hide()
    ui.tabBar, ui.tabDivider = tabBar, tabDivider

    local function tab(view)
        return makeHeaderTab(ui, tabBar, "tab." .. view, function()
            if not showView(self, ui, view) then self:RefreshSettingsUI() end
        end)
    end
    ui.resultTab, ui.sectionsTab, ui.prefsTab = tab("result"), tab("sections"), tab("prefs")
    ui.settingsTab = ui.sectionsTab
    ui.resultTab:SetPoint("LEFT", 0, 0)
    ui.sectionsTab:SetPoint("LEFT", ui.resultTab, "RIGHT", 4, 0)
    ui.prefsTab:SetPoint("LEFT", ui.sectionsTab, "RIGHT", 4, 0)
    ui.tabs = { result = ui.resultTab, sections = ui.sectionsTab, prefs = ui.prefsTab }

    local close = localizedButton(ui, header, "btn.close", 28, 28, function() frame:Hide() end)
    close:SetHighlightTexture(texture(close, COLOR.closeHover, "HIGHLIGHT", 1))
    setTooltip(close, "tooltip.close")
    ui.closeBtn = close

    local railBtn = localizedButton(ui, header, "btn.side_rail", 92, 28, function()
        self:ToggleSideRail()
        self:RefreshSettingsUI()
    end)
    setTooltip(railBtn, "tooltip.side_rail")
    ui.railToggleBtn = railBtn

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
    grip:SetFrameLevel(frame:GetFrameLevel() + 10)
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
    ui.grip = grip
    frame:SetScript("OnHide", function()
        stop()
        ui.confirmReset = nil
        if ui.edit then ui.edit:ClearFocus() end
        if ui.diagEdit then ui.diagEdit:ClearFocus() end
    end)
end

-- ---------------------------------------------------------------------------------------------------------------
-- Results View: Proposal 4 (2-Column Studio Workspace + Sticky Footer)

local function makeRailRow(parent, onClick)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(40)
    local line = divider(row, COLOR.divider)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    row.line = line

    local btn = makeButton(row, "", 62, 24, onClick)
    btn:SetPoint("RIGHT", 0, 2)
    row.btn = btn

    local name = makeLabel(row, "", COLOR.text, "GameFontHighlightSmall")
    name:SetPoint("TOPLEFT", 0, -4)
    name:SetPoint("RIGHT", btn, "LEFT", -6, 0)
    name:SetWordWrap(false)
    name:SetMaxLines(1)
    row.name = name

    local sub = makeLabel(row, "", COLOR.muted, "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
    sub:SetPoint("RIGHT", btn, "LEFT", -6, 0)
    sub:SetWordWrap(false)
    sub:SetMaxLines(1)
    row.sub = sub
    return row
end

buildMain = function(self, frame, ui)
    local main = ui.main

    -- Sticky bottom footer
    local footer = CreateFrame("Frame", nil, main)
    footer:SetHeight(FOOTER_HEIGHT)
    footer:SetPoint("BOTTOMLEFT", 1, 1)
    footer:SetPoint("BOTTOMRIGHT", -1, 1)
    texture(footer, COLOR.toolbar)
    local footLine = divider(footer, COLOR.borderInner)
    footLine:SetPoint("TOPLEFT")
    footLine:SetPoint("TOPRIGHT")
    ui.footer = footer

    ui.select = localizedButton(ui, footer, "btn.select", 156, 34, function()
        selectResult(ui.edit, ui)
    end, true)
    ui.select:SetPoint("RIGHT", -24, 0)
    setTooltip(ui.select, "tooltip.select")

    ui.refreshBtn = localizedButton(ui, footer, "btn.refresh", 88, 30, function()
        -- Refresh what is on screen: diagnostics stay diagnostics.
        local diag = ui.kind == "diag" or ui.kind == "last_diag"
        collectResult(self, ui, "manual refresh", ui.previewPreset, diag and "diag" or nil)
    end)
    ui.refreshBtn:SetPoint("RIGHT", ui.select, "LEFT", -8, 0)
    setTooltip(ui.refreshBtn, "tooltip.refresh")

    ui.footerStatus = makeLabel(footer, "", COLOR.secondary, "GameFontHighlightSmall")
    ui.footerStatus:SetWordWrap(true)
    ui.footerStatus:SetMaxLines(2)

    ui.applyUpdateBtn = localizedButton(ui, footer, "btn.apply_update", 104, 26, function()
        collectResult(self, ui, "apply live capture", ui.previewPreset)
    end)
    ui.applyUpdateBtn.fill:SetColorTexture(unpack(COLOR.infoBg))
    ui.applyUpdateBtn.border:SetColorTexture(unpack(COLOR.info))
    setButtonLabelColor(ui.applyUpdateBtn, COLOR.info)
    ui.applyUpdateBtn:Hide()

    -- Left Main Pane: Pure Character Report Viewport
    local panel = CreateFrame("Frame", nil, main)
    ui.resultPanel = panel
    surface(panel, COLOR.panel, COLOR.borderInner)

    local panelHead = CreateFrame("Frame", nil, panel)
    panelHead:SetPoint("TOPLEFT", 1, -1)
    panelHead:SetPoint("TOPRIGHT", -1, -1)
    panelHead:SetHeight(30)
    texture(panelHead, COLOR.card)
    local headLine = divider(panelHead, COLOR.divider)
    headLine:SetPoint("BOTTOMLEFT")
    headLine:SetPoint("BOTTOMRIGHT")

    ui.title = makeLabel(panelHead, "", COLOR.text, "GameFontHighlight")
    ui.title:SetPoint("LEFT", 12, 0)
    ui.title:SetWordWrap(false)
    ui.title:SetMaxLines(1)

    ui.resultSize = makeLabel(panelHead, "", COLOR.secondary, "GameFontHighlightSmall")
    ui.resultSize:SetPoint("RIGHT", -12, 0)
    ui.resultSize:SetJustifyH("RIGHT")
    ui.resultSize:SetWordWrap(false)
    ui.resultSize:SetMaxLines(1)

    ui.updated = makeLabel(panelHead, "", COLOR.secondary, "GameFontHighlightSmall")
    ui.updated:SetPoint("LEFT", ui.title, "RIGHT", 10, 0)
    ui.updated:SetWordWrap(false)
    ui.updated:SetMaxLines(1)

    ui.resultTime = makeLabel(panelHead, "", COLOR.muted, "GameFontHighlightSmall")
    ui.resultTime:SetPoint("LEFT", ui.updated, "RIGHT", 8, 0)
    ui.resultTime:SetPoint("RIGHT", ui.resultSize, "LEFT", -8, 0)
    ui.resultTime:SetWordWrap(false)
    ui.resultTime:SetMaxLines(1)

    local scroll = makeScroll(panel)
    scroll:SetPoint("TOPLEFT", 12, -38)
    scroll:SetPoint("BOTTOMRIGHT", -24, 10)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetSize(1, 1)
    edit:SetFontObject("ChatFontNormal")
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    edit:EnableMouseWheel(true)
    edit:SetScript("OnMouseWheel", scroll:GetScript("OnMouseWheel"))
    edit:SetScript("OnEscapePressed", function() frame:Hide() end)
    edit:SetScript("OnEditFocusGained", function()
        ui.hasEditFocus = true
    end)
    edit:SetScript("OnEditFocusLost", function()
        ui.hasEditFocus = false
        ui.isSelected = false
        refreshFooter(self, ui)
    end)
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

    -- Right Side Rail: Quick Capture + World-Only + Export Scope
    local rail = CreateFrame("Frame", nil, main)
    ui.railPanel = rail
    surface(rail, COLOR.card, COLOR.borderInner)

    local railScroll = makeScroll(rail)
    railScroll:SetPoint("TOPLEFT", 10, -10)
    railScroll:SetPoint("BOTTOMRIGHT", -20, 10)
    local railBody = CreateFrame("Frame", nil, railScroll)
    railBody:SetSize(1, 320)
    railScroll:SetScrollChild(railBody)
    ui.railScroll, ui.railBody = railScroll, railBody

    -- Rail Block 1: Quick Capture
    ui.qcHeading = localizedLabel(ui, railBody, "rail.quick_capture", COLOR.accent, "GameFontHighlightSmall")

    local combatBanner = CreateFrame("Frame", nil, railBody)
    combatBanner:SetHeight(24)
    surface(combatBanner, COLOR.errorBg, COLOR.error)
    local combatText = localizedLabel(ui, combatBanner, "rail.combat_lock", COLOR.error, "GameFontHighlightSmall")
    combatText:SetPoint("LEFT", 8, 0)
    combatText:SetPoint("RIGHT", -8, 0)
    combatBanner:Hide()
    ui.combatBanner = combatBanner

    ui.qcLegacy = makeRailRow(railBody, function() openLegacyChallenges(self, ui) end)
    localized(ui, ui.qcLegacy.name, "rail.legacy")
    setTooltip(ui.qcLegacy.btn, "tooltip.qc_legacy")

    ui.qcProfRows = {}
    for index = 1, MAX_PROF_ROWS do
        local row = makeRailRow(railBody, function(source)
            openProfession(self, ui, source.professionID)
        end)
        row:Hide()
        setTooltip(row.btn, "tooltip.qc_prof")
        ui.qcProfRows[index] = row
    end

    ui.qcPlayed = makeRailRow(railBody, function() requestPlayedTime(self, true) end)
    localized(ui, ui.qcPlayed.name, "rail.played")
    ui.playedBtn = ui.qcPlayed.btn
    bindTooltip(ui.qcPlayed.btn, "ANCHOR_LEFT", function()
        GameTooltip:AddLine(self:L("tooltip.played"), 1, 1, 1, true)
        if type(self.playedInfo) == "table" then
            GameTooltip:AddLine(self:L("tooltip.played_ready"), COLOR.ok[1], COLOR.ok[2], COLOR.ok[3], true)
        end
    end)

    -- Rail Block 2: World-Only (Passive)
    ui.worldDiv = divider(railBody, COLOR.divider)
    ui.worldHeading = localizedLabel(ui, railBody, "rail.world_only", COLOR.muted, "GameFontHighlightSmall")
    ui.worldBank = makeLabel(railBody, "", COLOR.secondary, "GameFontHighlightSmall")
    ui.worldBank:SetWordWrap(true)
    ui.worldFlight = makeLabel(railBody, "", COLOR.secondary, "GameFontHighlightSmall")
    ui.worldFlight:SetWordWrap(true)

    -- Rail Block 3: Export Scope (Live Preset Switcher)
    ui.scopeDiv = divider(railBody, COLOR.divider)
    ui.scopeHeading = localizedLabel(ui, railBody, "rail.export_scope", COLOR.muted, "GameFontHighlightSmall")
    local railPresetGroup = CreateFrame("Frame", nil, railBody)
    railPresetGroup:SetHeight(26)
    surface(railPresetGroup, COLOR.segBg, COLOR.borderInner)
    ui.railPresetGroup = railPresetGroup
    ui.railPresetButtons = {}
    for _, preset in ipairs(UI_PRESETS) do
        local btn = makeSegButton(railPresetGroup, "", 64, 22, function()
            if preset ~= "custom" or self:HasCustomPreset("account") or self:HasCustomPreset("character") then
                collectResult(self, ui, "result preview", preset)
            end
        end)
        localized(ui, btn, "preset." .. preset)
        bindTooltip(btn, "ANCHOR_LEFT", function()
            GameTooltip:AddLine(self:L("tooltip.preview_preset"), 1, 1, 1, true)
            GameTooltip:AddLine(self:L("ui.preset_tip_title", self:L("preset." .. preset)), 0.84, 0.71, 0.46)
            GameTooltip:AddLine(self:L("tooltip.preset_" .. preset), 0.94, 0.93, 0.91, true)
        end)
        ui.railPresetButtons[preset] = btn
    end

    ui.railScopeCount = makeLabel(railBody, "", COLOR.muted, "GameFontHighlightSmall")
    ui.railSectionsLink = makeGhostButton(railBody, "", 96, 22, function()
        showView(self, ui, "sections")
        self:RefreshSettingsUI()
    end)
    localized(ui, ui.railSectionsLink, "rail.manage_sections")
end

-- ---------------------------------------------------------------------------------------------------------------
-- Sections View (Redesigned with timeline clarity & narrow 2-line responsive rows)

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

buildSections = function(self, _, ui)
    local sections = ui.sections

    -- Top control card
    local ctrlCard = CreateFrame("Frame", nil, sections)
    surface(ctrlCard, COLOR.card, COLOR.borderInner)
    ui.sectionsCard = ctrlCard

    ui.settingsScope = "account"
    local scopeGroup = CreateFrame("Frame", nil, ctrlCard)
    scopeGroup:SetHeight(26)
    surface(scopeGroup, COLOR.segBg, COLOR.borderInner)
    ui.scopeGroup = scopeGroup
    ui.scopeButtons = {}
    local accBtn = makeSegButton(scopeGroup, "", 98, 22, function()
        ui.confirmReset, ui.settingsScope = nil, "account"
        self:RefreshSettingsUI()
    end)
    accBtn:SetPoint("LEFT", 2, 0)
    localized(ui, accBtn, "settings_scope.account")
    setTooltip(accBtn, "tooltip.settings_scope_account")
    local charBtn = makeSegButton(scopeGroup, "", 96, 22, function()
        ui.confirmReset, ui.settingsScope = nil, "character"
        self:RefreshSettingsUI()
    end)
    charBtn:SetPoint("LEFT", accBtn, "RIGHT", 2, 0)
    setTooltip(charBtn, "tooltip.settings_scope_character")
    ui.scopeButtons.account, ui.scopeButtons.character = accBtn, charBtn

    ui.syncBtn = makeButton(ctrlCard, "", 130, 26, function()
        if ui.confirmReset ~= ui.settingsScope then
            ui.confirmReset = ui.settingsScope
            self:RefreshSettingsUI()
            return
        end
        self:ResetAllSectionOptions(ui.settingsScope)
        ui.confirmReset, ui.settingsDirty = nil, true
        self:RefreshSettingsUI()
    end)
    bindTooltip(ui.syncBtn, "ANCHOR_RIGHT", function()
        local key = ui.settingsScope == "character" and "tooltip.sync_char" or "tooltip.reset_acc"
        GameTooltip:AddLine(self:L(key), 1, 1, 1, true)
    end)

    local presetGroup = CreateFrame("Frame", nil, ctrlCard)
    presetGroup:SetHeight(26)
    surface(presetGroup, COLOR.segBg, COLOR.borderInner)
    ui.presetGroup = presetGroup
    ui.presetButtons = {}
    local prevPreset
    for _, preset in ipairs(UI_PRESETS) do
        local button = makeSegButton(presetGroup, "", 62, 22, function()
            if preset == "custom" then
                if not self:SetCustomPreset(ui.settingsScope) then return end
            elseif ui.settingsScope == "character" then
                self:SetCharacterPreset(preset)
            else
                self:SetPreset(preset)
            end
            ui.confirmReset, ui.settingsDirty = nil, true
            self:RefreshSettingsUI()
        end)
        if prevPreset then
            button:SetPoint("LEFT", prevPreset, "RIGHT", 2, 0)
        else
            button:SetPoint("LEFT", 2, 0)
        end
        localized(ui, button, "preset." .. preset)
        bindTooltip(button, "ANCHOR_BOTTOM", function()
            GameTooltip:AddLine(self:L("ui.preset_tip_title", self:L("preset." .. preset)), 0.84, 0.71, 0.46)
            GameTooltip:AddLine(self:L("tooltip.preset_" .. preset), 0.94, 0.93, 0.91, true)
        end)
        ui.presetButtons[preset], prevPreset = button, button
    end
    ui.presetLabel = localizedLabel(ui, ctrlCard, "ui.preset_label", COLOR.muted)

    ui.sectionsTimeline = localizedLabel(ui, ctrlCard, "sections.timeline", COLOR.muted, "GameFontHighlightSmall")
    ui.sectionsTimeline:SetWordWrap(true)

    -- Column headers bar with integrated master checkbox
    local colBar = CreateFrame("Frame", nil, sections)
    colBar:SetHeight(24)
    ui.colBar = colBar

    local function toggleAllSections()
        local allOn = true
        for _, name in ipairs(self.order) do
            if not optionsForScope(self, ui, name).enabled then
                allOn = false
                break
            end
        end
        self:SetAllSections(not allOn, ui.settingsScope)
        ui.confirmReset, ui.settingsDirty = nil, true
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
    ui.statusHeading = statusHeading
    local detailHeading = localizedLabel(ui, colBar, "ui.detail_heading", COLOR.muted)
    detailHeading:SetPoint("RIGHT", -24, 0)
    ui.detailHeading = detailHeading

    -- Scrollable grouped section list
    local panel = CreateFrame("Frame", nil, sections)
    ui.sectionsPanel = panel
    surface(panel, COLOR.panel, COLOR.borderInner)

    local scroll = makeScroll(panel)
    scroll:SetPoint("TOPLEFT", 1, -1)
    scroll:SetPoint("BOTTOMRIGHT", -20, 1)

    local totalHeight = #SECTION_GROUPS * GROUP_HEIGHT + #self.order * ROW_HEIGHT
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(1, totalHeight)
    scroll:SetScrollChild(list)
    ui.rows, ui.groupHeaders, ui.settingsScroll, ui.sectionList = {}, {}, scroll, list

    local detailSet = {}
    for _, name in ipairs(self.detailSections) do detailSet[name] = true end

    for groupIndex, group in ipairs(SECTION_GROUPS) do
        local hdr = CreateFrame("Frame", nil, list)
        hdr:SetHeight(GROUP_HEIGHT)
        texture(hdr, COLOR.card)
        if groupIndex > 1 then
            local topLine = divider(hdr, COLOR.divider)
            topLine:SetPoint("TOPLEFT")
            topLine:SetPoint("TOPRIGHT")
        end
        local bLine = divider(hdr, COLOR.divider)
        bLine:SetPoint("BOTTOMLEFT")
        bLine:SetPoint("BOTTOMRIGHT")
        local gTitle = localizedLabel(ui, hdr, "group." .. group.id, COLOR.accent)
        gTitle:SetPoint("LEFT", 12, 0)
        local gCount = makeLabel(hdr, "", COLOR.muted)
        gCount:SetPoint("RIGHT", -12, 0)
        gCount:SetJustifyH("RIGHT")
        ui.groupHeaders[group.id] = { frame = hdr, title = gTitle, count = gCount, sections = group.sections }

        for rowIdx, name in ipairs(group.sections) do
            local row = {}
            local line = CreateFrame("Frame", nil, list)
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
                ui.confirmReset, ui.settingsDirty = nil, true
                self:RefreshSettingsUI()
            end

            row.toggle = CreateFrame("CheckButton", nil, line, "UICheckButtonArtTemplate")
            row.toggle:SetSize(22, 22)
            row.toggle:SetScript("OnClick", function(source)
                self:SetSectionOption(name, "enabled", source:GetChecked() and true or false, ui.settingsScope)
                ui.confirmReset, ui.settingsDirty = nil, true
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
            inherit.fill, inherit.border = surface(inherit, COLOR.syncBg, COLOR.accentBorder)
            inherit:SetHighlightTexture(texture(inherit, COLOR.hoverTint, "HIGHLIGHT", 1))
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
                ui.confirmReset, ui.settingsDirty = nil, true
                self:RefreshSettingsUI()
            end)
            setRowHover(inherit, hoverBg, function(source)
                hoveredTooltip = source
                GameTooltip:SetOwner(source, "ANCHOR_LEFT")
                GameTooltip:AddLine(self:L("tooltip.reset_one_title"), 0.84, 0.71, 0.46)
                local key = ui.settingsScope == "character" and "tooltip.reset_one_char" or "tooltip.reset_one_acc"
                GameTooltip:AddLine(self:L(key), 0.94, 0.93, 0.91, true)
                GameTooltip:Show()
            end, hideTooltip)
            inherit:SetScript("OnHide", hideTooltip)
            inherit:Hide()
            row.inherit = inherit

            local leftMostRight = inherit

            if name == "professions" then
                row.count = makeButton(line, "", 48, 22, function()
                    self:CycleProfessionMax(ui.settingsScope)
                    ui.confirmReset, ui.settingsDirty = nil, true
                    self:RefreshSettingsUI()
                end)
                row.count:SetPoint("RIGHT", inherit, "LEFT", -6, 0)
                setRowHover(row.count, hoverBg, function(source)
                    hoveredTooltip = source
                    GameTooltip:SetOwner(source, "ANCHOR_LEFT")
                    GameTooltip:AddLine(self:L("tooltip.recipe_count_title"), 0.84, 0.71, 0.46)
                    GameTooltip:AddLine(self:L("tooltip.recipe_count"), 0.94, 0.93, 0.91, true)
                    GameTooltip:Show()
                end, hideTooltip)
                row.count:SetScript("OnHide", hideTooltip)
                leftMostRight = row.count
            elseif name == "legacy" then
                local fseg = CreateFrame("Frame", nil, line)
                fseg:SetHeight(22)
                fseg:SetPoint("RIGHT", inherit, "LEFT", -6, 0)
                surface(fseg, COLOR.segBg, COLOR.borderInner)
                local bRel = makeSegButton(fseg, "", 54, 20, function()
                    self:SetSectionOption(name, "legacyFilter", "relevant", ui.settingsScope)
                    ui.confirmReset, ui.settingsDirty = nil, true
                    self:RefreshSettingsUI()
                end)
                bRel:SetPoint("LEFT", 1, 0)
                localized(ui, bRel, "filter.relevant")
                local bAll = makeSegButton(fseg, "", 44, 20, function()
                    self:SetSectionOption(name, "legacyFilter", "all", ui.settingsScope)
                    ui.confirmReset, ui.settingsDirty = nil, true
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
                seg:SetPoint("RIGHT", leftMostRight, "LEFT", -6, 0)
                surface(seg, COLOR.segBg, COLOR.borderInner)
                local bSum = makeSegButton(seg, "", 54, 20, function()
                    self:SetSectionOption(name, "detail", "summary", ui.settingsScope)
                    ui.confirmReset, ui.settingsDirty = nil, true
                    self:RefreshSettingsUI()
                end)
                bSum:SetPoint("LEFT", 1, 0)
                localized(ui, bSum, "btn.summary")
                local bFull = makeSegButton(seg, "", name == "professions" and 76 or 52, 20, function()
                    self:SetSectionOption(name, "detail", rightVal, ui.settingsScope)
                    ui.confirmReset, ui.settingsDirty = nil, true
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
                    addDiffTooltip(self:L("detail_tip.title", self:SectionLabel(name), rightLabel),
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
            row.leftMostRight = leftMostRight

            local statusArea = CreateFrame("Frame", nil, line)
            statusArea:EnableMouse(true)
            row.statusArea = statusArea
            row.status = makeLabel(statusArea, "", COLOR.muted)
            row.status:SetPoint("LEFT", 0, 0)
            row.status:SetPoint("RIGHT", -18, 0)
            row.status:SetWordWrap(false)
            row.status:SetMaxLines(1)

            local infoHint = CreateFrame("Frame", nil, statusArea)
            infoHint:SetSize(13, 13)
            surface(infoHint, COLOR.panel, COLOR.muted)
            local infoChar = makeLabel(infoHint, "i", COLOR.muted)
            infoChar:SetPoint("CENTER", 0, 0)
            infoChar:SetJustifyH("CENTER")
            infoHint.label = infoChar
            infoHint:Hide()
            row.infoHint = infoHint

            setRowHover(statusArea, hoverBg, function(source)
                local hasOv = self:HasSectionOverride(name, ui.settingsScope)
                hoveredTooltip = source
                GameTooltip:SetOwner(source, "ANCHOR_RIGHT")
                GameTooltip:AddLine(self:SectionLabel(name), 0.84, 0.71, 0.46)
                GameTooltip:AddLine(row.statusText or "", 0.94, 0.93, 0.91, true)
                if row.reason then GameTooltip:AddLine(row.reason, 0.76, 0.78, 0.82, true) end
                if hasOv then
                    local ovKey = ui.settingsScope == "character" and "ui.override_char" or "ui.override_acc"
                    GameTooltip:AddLine(self:L(ovKey), 0.84, 0.71, 0.46, true)
                end
                GameTooltip:Show()
            end, hideTooltip)
            statusArea:SetScript("OnHide", hideTooltip)
            line:EnableMouse(true)
            line:SetScript("OnEnter", function() hoverBg:Show() end)
            line:SetScript("OnLeave", function() hoverBg:Hide() end)
            ui.rows[name] = row
        end
    end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Preferences View (Responsive Language Grid + Row Settings + Support & Diagnostics Card)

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

local function makePrefRow(parent, titleKey, descKey, ui, button)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(48)
    local topDiv = divider(row, COLOR.divider)
    topDiv:SetPoint("TOPLEFT")
    topDiv:SetPoint("TOPRIGHT")
    row.topDiv = topDiv

    button:SetParent(row)
    button:ClearAllPoints()
    button:SetPoint("RIGHT", 0, 0)
    row.btn = button

    local title = localizedLabel(ui, row, titleKey, COLOR.text, "GameFontHighlightSmall")
    title:SetPoint("TOPLEFT", 0, -8)
    title:SetPoint("RIGHT", button, "LEFT", -12, 0)
    title:SetWordWrap(false)
    title:SetMaxLines(1)
    row.title = title

    local desc = localizedLabel(ui, row, descKey, COLOR.muted, "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    desc:SetPoint("RIGHT", button, "LEFT", -12, 0)
    desc:SetJustifyV("TOP")
    desc:SetWordWrap(true)
    row.desc = desc
    return row
end

buildPreferences = function(self, frame, ui)
    local prefs = ui.prefs

    local scroll = makeScroll(prefs)
    scroll:SetPoint("TOPLEFT", 16, -12)
    scroll:SetPoint("BOTTOMRIGHT", -28, 12)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(1, 560)
    scroll:SetScrollChild(body)
    ui.prefsScroll, ui.prefsBody = scroll, body

    -- Card 1: UI Language (responsive 2 / 3 / 4 columns)
    local langCard = CreateFrame("Frame", nil, body)
    langCard:SetPoint("TOPLEFT", 0, 0)
    langCard:SetPoint("TOPRIGHT", 0, 0)
    surface(langCard, COLOR.card, COLOR.borderInner)
    ui.langCard = langCard

    local langTitle = localizedLabel(ui, langCard, "prefs.lang_title", COLOR.accent, "GameFontHighlight")
    langTitle:SetPoint("TOPLEFT", 14, -12)
    local langSub = localizedLabel(ui, langCard, "prefs.lang_sub", COLOR.muted)
    langSub:SetPoint("TOPLEFT", langTitle, "BOTTOMLEFT", 0, -2)
    langSub:SetPoint("TOPRIGHT", -14, -30)
    ui.langSub = langSub

    ui.localeNames, ui.languageButtons, ui.languageOrder = {}, {}, {}
    local function addChoice(code, name)
        local key = code or "auto"
        local button = makeButton(langCard, name or "", 130, 28, function()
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

    -- Card 2: Minimap Button & Window (row-based)
    local miniCard = CreateFrame("Frame", nil, body)
    miniCard:SetPoint("TOPLEFT", langCard, "BOTTOMLEFT", 0, -12)
    miniCard:SetPoint("TOPRIGHT", langCard, "BOTTOMRIGHT", 0, -12)
    surface(miniCard, COLOR.card, COLOR.borderInner)
    ui.minimapCard = miniCard

    local miniTitle = localizedLabel(ui, miniCard, "prefs.minimap_title", COLOR.accent, "GameFontHighlight")
    miniTitle:SetPoint("TOPLEFT", 14, -12)

    ui.clickMode = makeButton(miniCard, "", 186, 28, function()
        self:ToggleLeftClickAction()
        self:RefreshSettingsUI()
    end)
    setTooltip(ui.clickMode, "tooltip.minimap_click")
    ui.prefClickRow = makePrefRow(miniCard, "prefs.minimap_click_row", "prefs.minimap_click_desc", ui, ui.clickMode)
    ui.prefClickRow.topDiv:Hide()

    ui.launcherVisibility = makeButton(miniCard, "", 148, 28, function() toggleLauncher(self) end)
    setTooltip(ui.launcherVisibility, "tooltip.minimap_visibility")
    ui.prefVisRow = makePrefRow(miniCard, "prefs.minimap_show_row", "prefs.minimap_desc", ui, ui.launcherVisibility)
    ui.minimapDesc = ui.prefVisRow.desc

    ui.resetWindowBtn = localizedButton(ui, miniCard, "btn.reset_window", 168, 28, function()
        self:ResetWindow()
    end)
    setTooltip(ui.resetWindowBtn, "tooltip.reset_window")
    ui.prefResetRow = makePrefRow(miniCard, "prefs.reset_window_row", "prefs.reset_window_desc", ui, ui.resetWindowBtn)

    local saveCard = CreateFrame("Frame", nil, body)
    saveCard:SetPoint("TOPLEFT", miniCard, "BOTTOMLEFT", 0, -12)
    saveCard:SetPoint("TOPRIGHT", miniCard, "BOTTOMRIGHT", 0, -12)
    surface(saveCard, COLOR.card, COLOR.borderInner)
    ui.saveCard = saveCard

    local saveTitle = localizedLabel(ui, saveCard, "prefs.autosave_title", COLOR.accent, "GameFontHighlight")
    saveTitle:SetPoint("TOPLEFT", 14, -12)
    ui.autoSave = makeButton(saveCard, "", 78, 28, function()
        self:SetAutoSaveEnabled(not self:IsAutoSaveEnabled())
        self:RefreshSettingsUI()
    end)
    ui.prefSaveRow = makePrefRow(saveCard, "prefs.autosave_row", "prefs.autosave_desc", ui, ui.autoSave)
    ui.prefSaveRow.topDiv:Hide()
    ui.saveStatus = makeLabel(saveCard, "", COLOR.text)
    ui.saveFile = localizedLabel(ui, saveCard, "prefs.autosave_file", COLOR.muted, nil,
        "WTF/Account/<account>/SavedVariables/ForeverCharacterExport.lua")
    ui.saveStatus:SetWordWrap(true)
    ui.saveFile:SetWordWrap(true)
    ui.saveFile:SetNonSpaceWrap(true) -- SimpleFontStringAPIDocumentation: long, unbroken file path

    -- Support & Diagnostics (Summary + Per-Section + Safe Chunks)
    local diagCard = CreateFrame("Frame", nil, body)
    diagCard:SetPoint("TOPLEFT", saveCard, "BOTTOMLEFT", 0, -12)
    diagCard:SetPoint("TOPRIGHT", saveCard, "BOTTOMRIGHT", 0, -12)
    surface(diagCard, COLOR.card, COLOR.borderInner)
    ui.diagCard = diagCard
    ui.diagMode = "summary"
    ui.diagSectionIndex = 1

    local diagTitle = localizedLabel(ui, diagCard, "prefs.diag_title", COLOR.accent, "GameFontHighlight")
    diagTitle:SetPoint("TOPLEFT", 14, -12)
    ui.diagErrorBadge = makeLabel(diagCard, "", COLOR.ok, "GameFontHighlightSmall")
    ui.diagErrorBadge:SetPoint("TOPRIGHT", -14, -14)
    ui.diagErrorBadge:SetJustifyH("RIGHT")

    local diagSub = localizedLabel(ui, diagCard, "prefs.diag_sub", COLOR.muted, "GameFontHighlightSmall")
    diagSub:SetPoint("TOPLEFT", diagTitle, "BOTTOMLEFT", 0, -2)
    diagSub:SetPoint("TOPRIGHT", -14, -30)
    diagSub:SetJustifyV("TOP")
    ui.diagSub = diagSub

    local diagBar = CreateFrame("Frame", nil, diagCard)
    diagBar:SetHeight(28)
    ui.diagBar = diagBar

    local diagSeg = CreateFrame("Frame", nil, diagBar)
    diagSeg:SetHeight(26)
    diagSeg:SetPoint("LEFT", 0, 0)
    surface(diagSeg, COLOR.segBg, COLOR.borderInner)
    ui.diagSeg = diagSeg
    ui.diagModeBtns = {}
    local prevDiag
    for _, mode in ipairs({ "summary", "section", "full" }) do
        local btn = makeSegButton(diagSeg, "", 74, 22, function()
            ui.diagMode = mode
            refreshDiagnosticsCard(self, ui)
        end)
        if prevDiag then
            btn:SetPoint("LEFT", prevDiag, "RIGHT", 2, 0)
        else
            btn:SetPoint("LEFT", 2, 0)
        end
        localized(ui, btn, "diag.mode_" .. mode)
        ui.diagModeBtns[mode], prevDiag = btn, btn
    end

    ui.diagCycleBtn = makeButton(diagBar, "", 124, 26, function()
        if ui.diagMode == "section" then
            ui.diagSectionIndex = (ui.diagSectionIndex % #self.order) + 1
            refreshDiagnosticsCard(self, ui)
        end
    end)
    ui.diagCycleBtn:SetPoint("LEFT", diagSeg, "RIGHT", 8, 0)
    ui.diagCycleBtn:Hide()

    ui.diagSelectBtn = localizedButton(ui, diagBar, "btn.select_diag", 96, 26, function()
        if ui.diagEdit then
            ui.diagEdit:SetFocus()
            ui.diagEdit:HighlightText()
            if ui.diagHint then
                ui.diagHint:SetText(self:L("ui.copied_hint"))
                ui.diagHint:SetTextColor(unpack(COLOR.ok))
            end
        end
    end)
    ui.diagSelectBtn:SetPoint("RIGHT", 0, 0)

    local diagBox = CreateFrame("Frame", nil, diagCard)
    surface(diagBox, COLOR.panel, COLOR.borderInner)
    ui.diagBox = diagBox

    local diagScroll = makeScroll(diagBox)
    diagScroll:SetPoint("TOPLEFT", 10, -8)
    diagScroll:SetPoint("BOTTOMRIGHT", -22, 8)
    local diagEdit = CreateFrame("EditBox", nil, diagScroll)
    diagEdit:SetSize(1, 1)
    diagEdit:SetFontObject("ChatFontNormal")
    diagEdit:SetMultiLine(true)
    diagEdit:SetAutoFocus(false)
    diagEdit:SetMaxLetters(0)
    diagEdit:EnableMouseWheel(true)
    diagEdit:SetScript("OnMouseWheel", diagScroll:GetScript("OnMouseWheel"))
    diagEdit:SetScript("OnEscapePressed", function() frame:Hide() end)
    diagEdit:SetScript("OnEditFocusLost", function()
        if ui.diagHint then
            ui.diagHint:SetText(self:L("ui.copy"))
            ui.diagHint:SetTextColor(unpack(COLOR.muted))
        end
    end)
    diagEdit:SetScript("OnTextChanged", function(source, userInput)
        if userInput and ui.diagRawText ~= nil then
            source:SetText(ui.diagRawText)
            source:HighlightText()
        end
        if type(diagScroll.UpdateScrollChildRect) == "function" then diagScroll:UpdateScrollChildRect() end
    end)
    diagScroll:SetScrollChild(diagEdit)
    ui.diagScroll, ui.diagEdit = diagScroll, diagEdit

    ui.diagHint = localizedLabel(ui, diagCard, "ui.copy", COLOR.muted, "GameFontHighlightSmall")
    ui.diagHint:SetJustifyH("RIGHT")
end

-- ---------------------------------------------------------------------------------------------------------------
-- Refresh & Responsive Layout Engine

local function layoutSegContainer(container, buttons, gap)
    local total = 2
    for index, btn in ipairs(buttons) do
        if index > 1 then total = total + gap end
        total = total + btn:GetWidth()
    end
    container:SetWidth(total + 2)
end

-- Result labels describe the same captured options as the text, never the current Settings tab.
local function displayedScope(self)
    local options = self.lastReport and self.lastReport.options
    if not options or not options.sections then options = self:SnapshotOptions() end
    local count = 0
    for _, name in ipairs(self.order) do
        if options.sections[name] and options.sections[name].enabled then count = count + 1 end
    end
    return options.choice or options.characterPreset or options.preset, count, options.sections
end

refreshFooter = function(self, ui)
    if not ui or not ui.footerStatus then return end
    local preset, enabledCount = displayedScope(self)
    local presetName = self:L("preset." .. preset)
    if ui.pendingRefresh then
        ui.footerStatus:SetText(self:L("footer.new_data"))
        ui.footerStatus:SetTextColor(unpack(COLOR.info))
        ui.applyUpdateBtn:Show()
        fitButtonWidth(ui.applyUpdateBtn, 84, 18, 108)
        ui.applyUpdateBtn:ClearAllPoints()
        ui.applyUpdateBtn:SetPoint("RIGHT", ui.select, "LEFT", -8, 0)
        ui.refreshBtn:Hide()
        if self.window:GetWidth() >= BP_NARROW then
            ui.footerStatus:SetPoint("RIGHT", ui.applyUpdateBtn, "LEFT", -8, 0)
        end
    else
        ui.refreshBtn:Show()
        ui.applyUpdateBtn:Hide()
        if self.window:GetWidth() >= BP_NARROW then
            ui.footerStatus:SetPoint("RIGHT", ui.refreshBtn, "LEFT", -8, 0)
        end
        if ui.isSelected then
            ui.footerStatus:SetText(self:L("ui.copied_hint"))
            ui.footerStatus:SetTextColor(unpack(COLOR.ok))
        elseif ui.messageKey then -- a message, not a report: nothing here is ready or earlier
            ui.footerStatus:SetText(self:L(TITLES[ui.kind] or TITLES.report))
            ui.footerStatus:SetTextColor(unpack(COLOR.muted))
        elseif ui.kind == "last" or ui.kind == "last_diag" then
            ui.footerStatus:SetText(self:L("footer.last_snapshot"))
            ui.footerStatus:SetTextColor(unpack(COLOR.info))
        else
            ui.footerStatus:SetText(self:L("footer.ready", presetName, enabledCount, #self.order))
            ui.footerStatus:SetTextColor(unpack(COLOR.secondary))
        end
    end
end

local function styleRailActionButton(btn, isCaptured, disabled)
    if isCaptured then
        btn.fill:SetColorTexture(unpack(COLOR.okBg))
        btn.border:SetColorTexture(unpack(COLOR.ok))
        setButtonLabelColor(btn, COLOR.ok)
    else
        btn.fill:SetColorTexture(unpack(COLOR.btnBg))
        btn.border:SetColorTexture(unpack(COLOR.btnBorder))
        setButtonLabelColor(btn, COLOR.text)
    end
    setButtonEnabled(btn, not disabled)
end

local function refreshLegacyRow(self, ui, combat)
    local legacyState = probeLegacyState(self, ui)
    local legacyBtnText = self:L("btn.open")
    if legacyState == "captured" then
        ui.qcLegacy.sub:SetText(self:L("rail.captured"))
        ui.qcLegacy.sub:SetTextColor(unpack(COLOR.ok))
        legacyBtnText = self:L("rail.done_mark")
    elseif legacyState == "filtered" then
        ui.qcLegacy.sub:SetText(self:L("rail.legacy_filtered"))
        ui.qcLegacy.sub:SetTextColor(unpack(COLOR.action))
    elseif legacyState == "loading" then
        ui.qcLegacy.sub:SetText(self:L("rail.waiting"))
        ui.qcLegacy.sub:SetTextColor(unpack(COLOR.info))
    elseif legacyState == "locked" then
        ui.qcLegacy.sub:SetText(self:L("rail.legacy_locked"))
        ui.qcLegacy.sub:SetTextColor(unpack(COLOR.muted))
    else
        ui.qcLegacy.sub:SetText(self:L("rail.not_captured"))
        ui.qcLegacy.sub:SetTextColor(unpack(COLOR.action))
    end
    ui.qcLegacy.btn:SetText(legacyBtnText)
    fitButtonWidth(ui.qcLegacy.btn, 48, 16, 56)
    styleRailActionButton(ui.qcLegacy.btn, legacyState == "captured", combat or legacyState == "locked")
end

local function refreshProfessionRows(self, ui, combat)
    local profs, coverage = {}, "unavailable"
    if type(self.GetCraftableProfessions) == "function" then
        profs, coverage = self:GetCraftableProfessions()
    end
    local visibleProfs = 0
    if #profs > 0 then
        for index = 1, math.min(#profs, MAX_PROF_ROWS) do
            local entry = profs[index]
            local row = ui.qcProfRows[index]
            row.name:SetText(entry.name)
            row.btn.professionID = entry.professionID
            local pending = ui.capturePending["prof:" .. tostring(entry.professionID)]
            local isCaptured = false
            if entry.scanResult == "active_filter" then
                row.sub:SetText(self:L("rail.clear_filter"))
                row.sub:SetTextColor(unpack(COLOR.action))
            elseif pending then
                row.sub:SetText(self:L("rail.waiting"))
                row.sub:SetTextColor(unpack(COLOR.info))
            elseif entry.sessionCaptured then
                isCaptured = true
                row.sub:SetText(self:L("rail.captured"))
                row.sub:SetTextColor(unpack(COLOR.ok))
            elseif entry.captured then
                row.sub:SetText(self:L("rail.saved_age", self:FormatAge(entry.capturedAt)))
                row.sub:SetTextColor(unpack(COLOR.info))
            else
                row.sub:SetText(self:L("rail.not_captured"))
                row.sub:SetTextColor(unpack(COLOR.action))
            end
            row.btn:SetText(isCaptured and self:L("rail.done_mark") or self:L("btn.open"))
            fitButtonWidth(row.btn, 48, 16, 56)
            styleRailActionButton(row.btn, isCaptured, combat)
            row.btn:Show()
            row:Show()
            visibleProfs = visibleProfs + 1
        end
    else
        local row = ui.qcProfRows[1]
        row.name:SetText(self:L("section.professions"))
        row.btn.professionID = nil
        if coverage == "confirmed" then
            row.sub:SetText(self:L("status.recipe_no_professions"))
            row.sub:SetTextColor(unpack(COLOR.muted))
            row.btn:Hide()
        else
            row.sub:SetText(self:L("rail.not_captured"))
            row.sub:SetTextColor(unpack(COLOR.muted))
            row.btn:SetText(self:L("btn.open"))
            fitButtonWidth(row.btn, 48, 16, 56)
            styleRailActionButton(row.btn, false, combat)
            row.btn:Show()
        end
        row:Show()
        visibleProfs = 1
    end
    return visibleProfs
end

local function refreshPlayedRow(self, ui)
    local playedDone = false
    if self.playedError then
        ui.qcPlayed.sub:SetText(self:L("rail.played_unavailable"))
        ui.qcPlayed.sub:SetTextColor(unpack(COLOR.error))
    elseif self.playedPending then
        ui.qcPlayed.sub:SetText(self:L("rail.waiting"))
        ui.qcPlayed.sub:SetTextColor(unpack(COLOR.info))
    elseif type(self.playedInfo) == "table" then
        playedDone = true
        local short = formatShortPlayed(self.playedInfo.total)
        ui.qcPlayed.sub:SetText(short and self:L("rail.captured_val", short) or self:L("rail.captured"))
        ui.qcPlayed.sub:SetTextColor(unpack(COLOR.ok))
    else
        local savedPlayed = self:Persisted("played")
        if savedPlayed then
            ui.qcPlayed.sub:SetText(self:L("rail.saved_age", self:FormatAge(savedPlayed.capturedAt)))
            ui.qcPlayed.sub:SetTextColor(unpack(COLOR.info))
        else
            ui.qcPlayed.sub:SetText(self:L("rail.optional"))
            ui.qcPlayed.sub:SetTextColor(unpack(COLOR.muted))
        end
    end
    ui.qcPlayed.btn:SetText(playedDone and self:L("rail.done_mark") or self:L("btn.request"))
    fitButtonWidth(ui.qcPlayed.btn, 56, 16, 64)
    styleRailActionButton(ui.qcPlayed.btn, playedDone, self.playedPending == true)
end

local function refreshBankHint(self, ui)
    local bankSnap = self:Persisted("bank")
    if self.bankOpen then
        ui.worldBank:SetText(self:L("rail.bank_open"))
        ui.worldBank:SetTextColor(unpack(COLOR.ok))
    elseif bankSnap then
        ui.worldBank:SetText(self:L("rail.bank_saved", self:FormatAge(bankSnap.capturedAt)))
        ui.worldBank:SetTextColor(unpack(COLOR.info))
    else
        ui.worldBank:SetText(self:L("rail.bank_missing"))
        ui.worldBank:SetTextColor(unpack(COLOR.muted))
    end
end

local function refreshFlightHint(self, ui)
    local flightSnap = self:Persisted("flightpaths")
    if flightSnap then
        ui.worldFlight:SetText(self:L("rail.flight_saved", self:FormatAge(flightSnap.capturedAt)))
        ui.worldFlight:SetTextColor(unpack(COLOR.info))
    else
        ui.worldFlight:SetText(self:L("rail.flight_missing"))
        ui.worldFlight:SetTextColor(unpack(COLOR.muted))
    end
end

local function showIf(widget, visible)
    if visible then widget:Show() else widget:Hide() end
end

refreshSideRail = function(self, ui)
    if not ui or not ui.railBody or ui.activeView ~= "result" or not self:IsSideRailOpen() then return end
    -- Report actions (and the reads behind them) are relevant only to the displayed capture,
    -- not to whatever preset is currently selected in Sections.
    local effPreset, enabledCount, section = displayedScope(self)
    local function includes(name)
        return not ui.messageKey and section[name] and section[name].enabled
    end
    local legacy, professions, played = includes("legacy"), includes("professions"), includes("character")
    local bank, flight = includes("bank"), includes("flightpaths")
    local combat = (legacy or professions) and self:InCombat()
    showIf(ui.qcHeading, legacy or professions or played)
    showIf(ui.combatBanner, combat)
    showIf(ui.qcLegacy, legacy)
    showIf(ui.qcPlayed, played)
    showIf(ui.worldDiv, bank or flight)
    showIf(ui.worldHeading, bank or flight)
    showIf(ui.worldBank, bank)
    showIf(ui.worldFlight, flight)
    if legacy then refreshLegacyRow(self, ui, combat) end
    if played then refreshPlayedRow(self, ui) end
    if bank then refreshBankHint(self, ui) end
    if flight then refreshFlightHint(self, ui) end
    local n = professions and refreshProfessionRows(self, ui, combat) or 0
    for index = n + 1, MAX_PROF_ROWS do ui.qcProfRows[index]:Hide() end
    ui.visibleProfRows = n

    -- Preset and Settings controls remain available even with one section or an empty report.
    for name, btn in pairs(ui.railPresetButtons) do
        styleSegButton(btn, name == effPreset, false)
        if name == "custom" then
            setButtonEnabled(btn, self:HasCustomPreset("character") or self:HasCustomPreset("account"))
        end
    end
    ui.railScopeCount:SetText(self:L("ui.sections_count", enabledCount, #self.order))
end

local function layoutRail(ui, railW)
    local body = ui.railBody
    local innerW = math.max(160, railW - 32)
    body:SetWidth(innerW)

    local y = 0
    local function place(widget, height, gap)
        if not widget:IsShown() then return end
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT", 0, -y)
        widget:SetPoint("TOPRIGHT", 0, -y)
        y = y + (height or math.max(16, math.ceil(widget:GetStringHeight()))) + (gap or 0)
    end
    place(ui.qcHeading, 18)
    place(ui.combatBanner, 28)
    place(ui.qcLegacy, 40)
    for index = 1, ui.visibleProfRows or 0 do place(ui.qcProfRows[index], 40) end
    place(ui.qcPlayed, 40)
    ui.qcPlayed.line:Hide()
    if y > 0 then y = y + 6 end

    place(ui.worldDiv, 10)
    place(ui.worldHeading, 18)
    place(ui.worldBank, nil, 4)
    place(ui.worldFlight, nil, 4)
    showIf(ui.scopeDiv, y > 0)
    place(ui.scopeDiv, 10)

    ui.scopeHeading:ClearAllPoints()
    ui.scopeHeading:SetPoint("TOPLEFT", 0, -y)
    ui.scopeHeading:SetPoint("TOPRIGHT", 0, -y)
    y = y + 18

    ui.railPresetGroup:ClearAllPoints()
    ui.railPresetGroup:SetPoint("TOPLEFT", 0, -y)
    ui.railPresetGroup:SetPoint("TOPRIGHT", 0, -y)
    -- Two columns leave enough room for translated preset names in the narrow right rail.
    local cols = innerW < 360 and 2 or 4
    local rows = math.ceil(#UI_PRESETS / cols)
    local segW = math.floor((innerW - 2 * cols - 2) / cols)
    ui.railPresetGroup:SetHeight(rows * 24 + 2)
    for index, preset in ipairs(UI_PRESETS) do
        local btn = ui.railPresetButtons[preset]
        btn:SetWidth(segW)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", 2 + ((index - 1) % cols) * (segW + 2), -2 - math.floor((index - 1) / cols) * 24)
    end
    y = y + rows * 24 + 8

    ui.railScopeCount:ClearAllPoints()
    ui.railScopeCount:SetPoint("TOPLEFT", 0, -y - 3)
    fitButtonWidth(ui.railSectionsLink, 64, 14, 88)
    ui.railSectionsLink:ClearAllPoints()
    ui.railSectionsLink:SetPoint("TOPRIGHT", 0, -y)
    y = y + 26

    body:SetHeight(y)
end

refreshDiagnosticsCard = function(self, ui)
    if not ui or not ui.diagEdit then return end
    local report = self.lastReport
    local errorCount = 0
    if report then
        for _, entry in ipairs(self:SectionSummary(report)) do
            if entry.level == "error" then errorCount = errorCount + 1 end
        end
    end
    if type(self.handlerErrors) == "table" then errorCount = errorCount + #self.handlerErrors end
    ui.diagErrorBadge:SetText(self:L("sum.error", errorCount))
    ui.diagErrorBadge:SetTextColor(unpack(errorCount > 0 and COLOR.error or COLOR.ok))

    for mode, btn in pairs(ui.diagModeBtns) do
        styleSegButton(btn, mode == ui.diagMode, false)
        fitButtonWidth(btn, 58, 16, 76)
    end
    layoutSegContainer(ui.diagSeg, { ui.diagModeBtns.summary, ui.diagModeBtns.section, ui.diagModeBtns.full }, 2)

    local text
    if not report then
        text = self:L("diag.no_report")
        ui.diagCycleBtn:Hide()
    elseif ui.diagMode == "section" then
        local secName = self.order[ui.diagSectionIndex] or self.order[1]
        ui.diagCycleBtn:SetText(self:L("diag.section_pick", self:SectionLabel(secName)))
        fitButtonWidth(ui.diagCycleBtn, 96, 18, 128)
        ui.diagCycleBtn:Show()
        text = self:DiagnosticSection(report, secName)
    elseif ui.diagMode == "full" then
        ui.diagCycleBtn:Hide()
        text = self:Export(report, false)
    else
        ui.diagCycleBtn:Hide()
        text = self:DiagnosticSummary(report)
    end

    if ui.diagRawText ~= text then
        ui.diagRawText = text
        ui.diagEdit:SetText(text)
        ui.diagEdit:SetCursorPosition(0)
        ui.diagScroll:SetVerticalScroll(0)
    end
    fitButtonWidth(ui.diagSelectBtn, 78, 18, 96)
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

local function layoutSections(_, ui, width, pad, isNarrow)
    local ctrlCard = ui.sectionsCard
    ctrlCard:ClearAllPoints()
    ctrlCard:SetPoint("TOPLEFT", pad, -10)
    ctrlCard:SetPoint("TOPRIGHT", -pad, -10)

    local cardH
    ui.scopeGroup:ClearAllPoints()
    ui.scopeGroup:SetPoint("TOPLEFT", 12, -10)
    ui.syncBtn:ClearAllPoints()
    ui.syncBtn:SetPoint("LEFT", ui.scopeGroup, "RIGHT", 8, 0)

    ui.presetGroup:ClearAllPoints()
    ui.presetLabel:ClearAllPoints()
    local labelW = ui.presetLabel:GetStringWidth() or 60
    if isNarrow or ui.scopeGroup:GetWidth() + ui.syncBtn:GetWidth() + ui.presetGroup:GetWidth() + labelW + 64
        > width - 2 * pad then
        ui.presetLabel:SetPoint("TOPLEFT", 12, -48)
        ui.presetGroup:SetPoint("LEFT", ui.presetLabel, "RIGHT", 8, 0)
        ui.sectionsTimeline:ClearAllPoints()
        ui.sectionsTimeline:SetPoint("TOPLEFT", 12, -76)
        ui.sectionsTimeline:SetPoint("TOPRIGHT", -12, -76)
        cardH = 82 + math.max(16, math.ceil(ui.sectionsTimeline:GetStringHeight()))
    else
        ui.presetGroup:SetPoint("TOPRIGHT", -12, -10)
        ui.presetLabel:SetPoint("RIGHT", ui.presetGroup, "LEFT", -8, 0)
        ui.sectionsTimeline:ClearAllPoints()
        ui.sectionsTimeline:SetPoint("TOPLEFT", 12, -44)
        ui.sectionsTimeline:SetPoint("TOPRIGHT", -12, -44)
        cardH = 50 + math.max(16, math.ceil(ui.sectionsTimeline:GetStringHeight()))
    end
    ctrlCard:SetHeight(cardH)

    local colTop = 10 + cardH + 8
    ui.colBar:ClearAllPoints()
    ui.colBar:SetPoint("TOPLEFT", pad, -colTop)
    ui.colBar:SetPoint("TOPRIGHT", -pad, -colTop)
    if isNarrow then
        ui.statusHeading:Hide()
    else
        ui.statusHeading:Show()
    end

    local panelTop = colTop + 26
    ui.sectionsPanel:ClearAllPoints()
    ui.sectionsPanel:SetPoint("TOPLEFT", pad, -panelTop)
    ui.sectionsPanel:SetPoint("BOTTOMRIGHT", -pad, 12)

    local listW = math.max(200, width - 2 * pad - 22)
    ui.sectionList:SetWidth(listW)

    local rowH = isNarrow and ROW_HEIGHT_NARROW or ROW_HEIGHT
    local yOffset = 0
    for _, group in ipairs(SECTION_GROUPS) do
        local hdr = ui.groupHeaders[group.id].frame
        hdr:ClearAllPoints()
        hdr:SetPoint("TOPLEFT", 0, -yOffset)
        hdr:SetPoint("TOPRIGHT", 0, -yOffset)
        yOffset = yOffset + GROUP_HEIGHT

        for _, name in ipairs(group.sections) do
            local row = ui.rows[name]
            local line = row.line
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", 0, -yOffset)
            line:SetPoint("TOPRIGHT", 0, -yOffset)
            line:SetHeight(rowH)

            row.toggle:ClearAllPoints()
            row.nameButton:ClearAllPoints()
            row.inherit:ClearAllPoints()
            row.statusArea:ClearAllPoints()

            if isNarrow then
                row.toggle:SetPoint("TOPLEFT", 8, -5)
                row.inherit:SetPoint("TOPRIGHT", -6, -5)
                row.nameButton:SetPoint("TOPLEFT", row.toggle, "TOPRIGHT", 2, 0)
                row.nameButton:SetPoint("BOTTOMLEFT", row.toggle, "BOTTOMRIGHT", 2, 0)
                row.nameButton:SetPoint("RIGHT", row.leftMostRight, "LEFT", -6, 0)
                row.statusArea:SetPoint("TOPLEFT", 34, -29)
                row.statusArea:SetPoint("BOTTOMRIGHT", -10, 4)
            else
                row.toggle:SetPoint("LEFT", 8, 0)
                row.inherit:SetPoint("RIGHT", -6, 0)
                row.nameButton:SetPoint("TOPLEFT", row.toggle, "TOPRIGHT", 2, 4)
                row.nameButton:SetPoint("BOTTOMLEFT", row.toggle, "BOTTOMRIGHT", 2, -4)
                row.nameButton:SetPoint("RIGHT", line, "LEFT", NAME_COL_WIDTH, 0)
                row.statusArea:SetPoint("TOPLEFT", line, "TOPLEFT", STATUS_X, 0)
                row.statusArea:SetPoint("BOTTOMRIGHT", row.leftMostRight, "BOTTOMLEFT", -8, 0)
            end
            yOffset = yOffset + rowH
        end
    end
    ui.sectionList:SetHeight(yOffset)
end

local function layoutPreferences(ui, width, pad, bp)
    ui.prefsScroll:ClearAllPoints()
    ui.prefsScroll:SetPoint("TOPLEFT", pad, -12)
    ui.prefsScroll:SetPoint("BOTTOMRIGHT", -pad - 16, 12)

    local prefsW = math.max(200, width - 2 * pad - 18)
    ui.prefsBody:SetWidth(prefsW)

    -- Card 1: Responsive 2 / 3 / 4 column language grid
    local cols = bp == "narrow" and 2 or (bp == "wide" and 4 or 3)
    local gap, padX, topY, btnH = 6, 14, 52, 28
    local cellW = math.max(80, math.floor((prefsW - 2 * padX - (cols - 1) * gap) / cols))
    for index, key in ipairs(ui.languageOrder) do
        local idx0 = index - 1
        local col = idx0 % cols
        local row = math.floor(idx0 / cols)
        local btn = ui.languageButtons[key]
        btn:SetWidth(cellW)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", padX + col * (cellW + gap), -topY - row * (btnH + gap))
    end
    local langRows = math.ceil(#ui.languageOrder / cols)
    local langH = topY + langRows * btnH + (langRows - 1) * gap + 14
    ui.langCard:SetHeight(langH)

    -- Card 2: Row-based Minimap & Window settings
    local function layoutRow(row, rowY)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 14, -rowY)
        row:SetPoint("TOPRIGHT", -14, -rowY)
        -- Width must resolve before measuring a wrapped translation, especially the sharing notice.
        local descH = math.max(16, math.ceil(row.desc:GetStringHeight()))
        local rowH = math.max(46, 26 + descH + 8)
        row:SetHeight(rowH)
        return rowY + rowH
    end
    local rowY = 38
    for _, row in ipairs({ ui.prefClickRow, ui.prefVisRow, ui.prefResetRow }) do
        rowY = layoutRow(row, rowY)
    end
    local miniH = rowY + 8
    ui.minimapCard:SetHeight(miniH)
    local saveH = layoutRow(ui.prefSaveRow, 38)
    for _, line in ipairs({ ui.saveStatus, ui.saveFile }) do
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", 14, -saveH)
        line:SetWidth(math.max(1, prefsW - 28))
        saveH = saveH + math.max(16, math.ceil(line:GetStringHeight())) + 8
    end
    ui.saveCard:SetHeight(saveH)

    -- Card 3: Support & Diagnostics
    local subH = math.max(16, math.ceil(ui.diagSub:GetStringHeight()))
    local barY = 36 + subH + 8
    ui.diagBar:ClearAllPoints()
    ui.diagBar:SetPoint("TOPLEFT", 14, -barY)
    ui.diagBar:SetPoint("TOPRIGHT", -14, -barY)

    local boxY = barY + 34
    local boxH = 152
    ui.diagBox:ClearAllPoints()
    ui.diagBox:SetPoint("TOPLEFT", 14, -boxY)
    ui.diagBox:SetPoint("TOPRIGHT", -14, -boxY)
    ui.diagBox:SetHeight(boxH)
    ui.diagEdit:SetWidth(math.max(120, prefsW - 64))

    local hintY = boxY + boxH + 6
    ui.diagHint:ClearAllPoints()
    ui.diagHint:SetPoint("TOPRIGHT", -14, -hintY)
    local diagH = hintY + 20
    ui.diagCard:SetHeight(diagH)

    ui.prefsBody:SetHeight(langH + 12 + miniH + 12 + saveH + 12 + diagH)
end

layoutWindow = function(self, frame, ui)
    local width, height = frame:GetWidth(), frame:GetHeight()
    local bp = breakpointFor(width)
    local isNarrow = bp == "narrow"
    local pad = padFor(bp)
    local headerH = isNarrow and HEADER_NARROW or HEADER_WIDE

    -- Header responsive placement
    ui.header:SetHeight(headerH - 2)
    ui.brandTitle:ClearAllPoints()
    ui.brandVersion:ClearAllPoints()
    ui.closeBtn:ClearAllPoints()
    ui.railToggleBtn:ClearAllPoints()
    ui.tabBar:ClearAllPoints()

    if isNarrow then
        ui.brandTitle:SetPoint("TOPLEFT", pad, -12)
        ui.brandVersion:SetPoint("LEFT", ui.brandTitle, "RIGHT", 6, -1)
        ui.closeBtn:SetPoint("TOPRIGHT", -pad, -7)
        ui.railToggleBtn:SetPoint("RIGHT", ui.closeBtn, "LEFT", -6, 0)
        ui.tabBar:SetPoint("BOTTOMLEFT", pad, 1)
        ui.tabBar:SetPoint("BOTTOMRIGHT", -pad, 1)
        ui.tabDivider:Show()
    else
        ui.brandTitle:SetPoint("LEFT", pad, 0)
        ui.brandVersion:SetPoint("LEFT", ui.brandTitle, "RIGHT", 6, -1)
        ui.closeBtn:SetPoint("RIGHT", -pad, 0)
        ui.railToggleBtn:SetPoint("RIGHT", ui.closeBtn, "LEFT", -8, 0)
        ui.tabBar:SetPoint("LEFT", ui.brandVersion, "RIGHT", 16, 0)
        ui.tabBar:SetPoint("RIGHT", ui.railToggleBtn, "LEFT", -8, 0)
        ui.tabDivider:Hide()
    end

    for _, pane in ipairs({ ui.main, ui.sections, ui.prefs }) do
        pane:ClearAllPoints()
        pane:SetPoint("TOPLEFT", 0, -headerH - 1)
        pane:SetPoint("BOTTOMRIGHT")
    end

    if ui.activeView == "sections" then
        layoutSections(self, ui, width, pad, isNarrow)
        return
    elseif ui.activeView == "prefs" then
        layoutPreferences(ui, width, pad, bp)
        return
    end
    if not ui.edit then return end

    -- At narrow widths the status has its own row; at all sizes actions own a separate region.
    local action = ui.pendingRefresh and ui.applyUpdateBtn or ui.refreshBtn
    local footerH = isNarrow and 76 or FOOTER_HEIGHT
    ui.footer:SetHeight(footerH)
    ui.select:ClearAllPoints()
    ui.footerStatus:ClearAllPoints()
    if isNarrow then
        ui.select:SetPoint("BOTTOMRIGHT", -24, 6)
        ui.footerStatus:SetPoint("TOPLEFT", 16, -4)
        ui.footerStatus:SetPoint("TOPRIGHT", -24, -4)
    else
        ui.select:SetPoint("RIGHT", -24, 0)
        ui.footerStatus:SetPoint("LEFT", 16, 0)
        ui.footerStatus:SetPoint("RIGHT", action, "LEFT", -8, 0)
    end
    local railOpen = self:IsSideRailOpen()
    local bodyTop = 12
    local bodyBottom = footerH + 12
    local gutter = bp == "wide" and 14 or 12

    ui.resultPanel:ClearAllPoints()
    ui.railPanel:ClearAllPoints()
    if railOpen then
        ui.railPanel:Show()
        if isNarrow then
            local availH = math.max(180, height - headerH - footerH - 36)
            local railH = math.min(200, math.max(120, math.floor(availH * 0.42)))
            ui.railPanel:SetPoint("TOPLEFT", pad, -bodyTop)
            ui.railPanel:SetPoint("TOPRIGHT", -pad, -bodyTop)
            ui.railPanel:SetHeight(railH)
            ui.resultPanel:SetPoint("TOPLEFT", pad, -(bodyTop + railH + 10))
            ui.resultPanel:SetPoint("BOTTOMRIGHT", -pad, bodyBottom)
            layoutRail(ui, width - 2 * pad)
            ui.edit:SetWidth(math.max(120, width - 2 * pad - 40))
        else
            local railW = bp == "wide" and 276 or 260
            ui.railPanel:SetWidth(railW)
            ui.railPanel:SetPoint("TOPRIGHT", -pad, -bodyTop)
            ui.railPanel:SetPoint("BOTTOMRIGHT", -pad, bodyBottom)
            ui.resultPanel:SetPoint("TOPLEFT", pad, -bodyTop)
            ui.resultPanel:SetPoint("BOTTOMRIGHT", ui.railPanel, "BOTTOMLEFT", -gutter, 0)
            layoutRail(ui, railW)
            local panelW = math.max(160, width - 2 * pad - railW - gutter)
            ui.edit:SetWidth(math.max(120, panelW - 40))
        end
    else
        ui.railPanel:Hide()
        ui.resultPanel:SetPoint("TOPLEFT", pad, -bodyTop)
        ui.resultPanel:SetPoint("BOTTOMRIGHT", -pad, bodyBottom)
        ui.edit:SetWidth(math.max(120, width - 2 * pad - 40))
    end

    refreshFooter(self, ui)
end

-- ---------------------------------------------------------------------------------------------------------------
-- Window build & state refresh

function Addon:BuildWindow(view, deferRefresh)
    if self.window then return self.window end
    local frame = CreateFrame("Frame", WINDOW_NAME, UIParent)
    if type(UISpecialFrames) == "table" then
        local found
        for _, name in pairs(UISpecialFrames) do
            if name == WINDOW_NAME then found = true break end
        end
        if not found then table.insert(UISpecialFrames, WINDOW_NAME) end
    end
    frame:SetFrameStrata("HIGH")
    if frame.SetToplevel then frame:SetToplevel(true) end
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:SetClampedToScreen(true)
    surface(frame, COLOR.window, COLOR.borderOuter)
    local ui = { localeStrings = {}, capturePending = {} }
    self.window, self.ui = frame, ui
    applyGeometry(self, frame)
    -- Keep three cheap anchors. Construct the hundreds of controls for each tab only on first visit.
    ui.main, ui.sections, ui.prefs = CreateFrame("Frame", nil, frame), CreateFrame("Frame", nil, frame),
        CreateFrame("Frame", nil, frame)
    ui.settings = ui.sections
    buildHeader(self, frame, ui)
    showView(self, ui, view or "result", true)
    if ui.select then setButtonEnabled(ui.select, false) end
    frame:SetScript("OnSizeChanged", function() layoutWindow(self, frame, ui) end)
    if not deferRefresh then self:RefreshSettingsUI() end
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

local function refreshDynamicButtonWidths(ui)
    fitButtonWidth(ui.resultTab, 54, 24, 72)
    fitButtonWidth(ui.sectionsTab, 64, 24, 86)
    fitButtonWidth(ui.prefsTab, 68, 24, 92)
    fitButtonWidth(ui.railToggleBtn, 76, 20, 96)

    if ui.activeView == "result" then
        fitButtonWidth(ui.select, 128, 28, 162)
        fitButtonWidth(ui.refreshBtn, 72, 20, 88)
        return
    elseif ui.activeView == "prefs" then
        fitButtonWidth(ui.clickMode, 150, 22, 190)
        fitButtonWidth(ui.launcherVisibility, 116, 22, 148)
        fitButtonWidth(ui.resetWindowBtn, 140, 22, 174)
        return
    end

    fitButtonWidth(ui.scopeButtons.account, 84, 18, 102)
    fitButtonWidth(ui.scopeButtons.character, 82, 18, 102)
    layoutSegContainer(ui.scopeGroup, { ui.scopeButtons.account, ui.scopeButtons.character }, 2)
    fitButtonWidth(ui.syncBtn, 112, 20, 136)

    local presetList = {}
    for _, preset in ipairs(UI_PRESETS) do
        local b = ui.presetButtons[preset]
        fitButtonWidth(b, 44, 16, 60)
        presetList[#presetList + 1] = b
    end
    layoutSegContainer(ui.presetGroup, presetList, 2)

end

local function refreshSections(self, ui, report)
    local summary = {}
    if report then
        for _, entry in ipairs(self:SectionSummary(report)) do summary[entry.name] = entry end
    end

    -- Sections scope & preset buttons
    local scope = ui.settingsScope
    local activePreset = self:GetPresetChoice(scope) or self:GetPresetChoice("account")
    for name, button in pairs(ui.presetButtons) do
        styleSegButton(button, name == activePreset, false)
        if name == "custom" then setButtonEnabled(button, self:HasCustomPreset(scope)) end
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
        local hasOv = charOvCount > 0 or self:HasCustomPreset(scope)
        ui.syncBtn:SetText(hasOv and self:L("btn.sync_char", charOvCount) or self:L("btn.synced_char"))
        setButtonEnabled(ui.syncBtn, hasOv)
        ui.syncBtn.fill:SetColorTexture(unpack(hasOv and COLOR.syncBg or COLOR.syncDisabled))
        ui.syncBtn.border:SetColorTexture(unpack(hasOv and COLOR.accent or COLOR.borderInner))
    else
        local hasOv = accOvCount > 0 or self:HasCustomPreset(scope)
        ui.syncBtn:SetText(hasOv and self:L("btn.reset_acc", accOvCount) or self:L("btn.using_preset"))
        setButtonEnabled(ui.syncBtn, hasOv)
        ui.syncBtn.fill:SetColorTexture(unpack(hasOv and COLOR.syncBg or COLOR.syncDisabled))
        ui.syncBtn.border:SetColorTexture(unpack(hasOv and COLOR.accent or COLOR.borderInner))
    end

    if self:HasCustomPreset(scope) and (scope == "character" and charOvCount or accOvCount) == 0 then
        ui.syncBtn:SetText(self:L("btn.clear_custom"))
    end
    if ui.confirmReset == scope then ui.syncBtn:SetText(self:L("btn.confirm_reset")) end

    local scopeEnabled = 0
    for _, name in ipairs(self.order) do
        local row = ui.rows[name]
        local enabled = self:IsSectionEnabled(name)
        local options = optionsForScope(self, ui, name)
        if options.enabled then scopeEnabled = scopeEnabled + 1 end

        row.toggle:SetChecked(options.enabled)
        row.labelWidget:SetTextColor(unpack(options.enabled and COLOR.text or COLOR.muted))

        local level, status, reason = statusText(self, summary[name], enabled, report ~= nil)
        row.statusText = status
        row.reason = type(reason) == "string" and self:Clean(reason) or nil
        if row.reason == "" or row.reason == status then row.reason = nil end
        local scopeText = summary[name] and summary[name].scopeText
        if scopeText then row.reason = row.reason and (row.reason .. "\n" .. scopeText) or scopeText end
        row.status:SetText(status)
        row.status:SetTextColor(unpack(LEVELS[level] or COLOR.muted))
        positionInfoHint(row)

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

end

local function refreshResult(self, ui, report)
    local effPreset, enabledCount = displayedScope(self)
    local presetName = self:L("preset." .. effPreset)
    ui.updated:SetText(self:L("ui.meta_pill", presetName, enabledCount, #self.order))

    local at = self:Val(report and report.startedAt)
    if report and ui.kind ~= "help" and not ui.messageKey then
        ui.resultTime:SetText("(" .. self:UIDate(at) .. ")")
        ui.resultTime:Show()
    else
        ui.resultTime:SetText("")
        ui.resultTime:Hide()
    end

end

local function refreshPreferences(self, ui)
    local preference = self:GetLocalePreference()
    local selected = (preference and ui.localeNames[preference]) and preference or "auto"
    for code, button in pairs(ui.languageButtons) do
        local isSel = code == selected
        button.fill:SetColorTexture(unpack(isSel and COLOR.primaryBg or COLOR.btnBg))
        button.border:SetColorTexture(unpack(isSel and COLOR.accent or COLOR.btnBorder))
        setButtonLabelColor(button, isSel and COLOR.primaryText or COLOR.text)
    end

    -- Preferences controls
    local clickMode = self:LeftClickAction() == "export" and "minimap.click_export" or "minimap.click_window"
    ui.clickMode:SetText(self:L(clickMode))
    local minimap = self.db and self.db.minimap
    ui.launcherVisibility:SetText(self:L(type(minimap) == "table" and minimap.hide
        and "btn.show_launcher" or "btn.hide_launcher"))
    setButtonEnabled(ui.launcherVisibility, type(minimap) == "table")
    ui.autoSave:SetText(self:L(self:IsAutoSaveEnabled() and "prefs.autosave_on" or "prefs.autosave_off"))
    setButtonEnabled(ui.autoSave, self.accountDB ~= nil)
    local count, latest, unreadable, failedAt = self:GetAccountExportSummary()
    local savedStatus
    if count and count > 0 then
        savedStatus = self:L("prefs.autosave_status", count, self:UIDate(latest))
    elseif not unreadable then
        savedStatus = self:L("prefs.autosave_empty")
    end
    if unreadable then
        savedStatus = (savedStatus and savedStatus .. "\n" or "") .. self:L("prefs.autosave_unreadable")
    end
    if failedAt then
        local failed = self:L("prefs.autosave_failed", self:UIDate(failedAt))
        savedStatus = (savedStatus and savedStatus .. "\n" or "") .. failed
    end
    ui.saveStatus:SetText(savedStatus)

    refreshDiagnosticsCard(self, ui)
end

function Addon:RefreshSettingsUI()
    local ui = self.ui
    if not ui then return end
    -- Rail toggle button active highlight
    local railOpen = self:IsSideRailOpen()
    ui.railToggleBtn.fill:SetColorTexture(unpack(railOpen and COLOR.accentSoft or COLOR.btnBg))
    ui.railToggleBtn.border:SetColorTexture(unpack(railOpen and COLOR.accentBorder or COLOR.btnBorder))
    setButtonLabelColor(ui.railToggleBtn, railOpen and COLOR.accent or COLOR.secondary)

    if ui.activeView == "result" then
        refreshResult(self, ui, self.lastReport)
        refreshSideRail(self, ui)
    elseif ui.activeView == "sections" then
        refreshSections(self, ui, self.lastReport)
    elseif ui.activeView == "prefs" then
        refreshPreferences(self, ui)
    end
    refreshDynamicButtonWidths(ui)
    layoutWindow(self, self.window, ui)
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
        if ui.title then refreshResultHeader(self, ui) end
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

local function openWindow(self, view, skipAutoCollect)
    local fresh = not self.window or not self.window:IsShown()
    local frame = self:BuildWindow(view, true)
    clampSize(frame, frame:GetWidth(), frame:GetHeight())
    local rendered = showView(self, self.ui, view or "result", skipAutoCollect, fresh)
    frame:Show()
    return frame, rendered
end

function Addon:ShowWindow(view)
    local frame, rendered = openWindow(self, view, false)
    if not rendered then self:RefreshSettingsUI() end
    return frame
end

function Addon:ToggleWindow()
    if self.window and self.window:IsShown() then
        self.window:Hide()
    else
        self:ShowWindow("result")
    end
end

local function resultSize(text)
    local _, continuation = text:gsub("[\128-\191]", "") -- UTF-8 bytes that do not start a character
    local _, lines = text:gsub("\n", "\n")
    if text ~= "" and text:sub(-1) ~= "\n" then lines = lines + 1 end
    return lines, #text - continuation
end

function Addon:ShowText(text, kind, autoSelect, messageKey)
    local frame = openWindow(self, "result", true)
    local ui = self.ui
    ui.kind = kind or "report"
    ui.messageKey = messageKey
    ui.rawText = text
    ui.isSelected = false
    ui.pendingRefresh = nil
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
    if autoSelect then selectResult(frame.edit, ui) end
    ui.scroll:SetVerticalScroll(0)
end

-- Run("last") reuses the last in-session snapshot. Report and diagnostic exports collect current data.
function Addon:Run(mode, autoSelect)
    local shouldSelect = autoSelect ~= false
    if mode == "last" then
        if not self.lastReport then
            showMessage(self, "ui.no_snapshot", "last")
        elseif self.lastMode == "diag" then
            self:ShowText(self:Export(self.lastReport, true), "last_diag", shouldSelect)
        else
            self:ShowText(self:Report(self.lastReport, true), "last", shouldSelect)
        end
    else
        self:BuildWindow("result", true)
        collectResult(self, self.ui, "manual command", nil, mode, shouldSelect)
    end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Real-time event synchronization (protects active user text selection!)

local function queueRailRefresh(self)
    local ui = self.ui
    if not ui or not self.window:IsShown() or ui.activeView ~= "result" then return end
    if not self:IsSideRailOpen() or ui.railUpdateQueued then return end
    local function updateRail()
        ui.railUpdateQueued = nil
        if self.window:IsShown() and ui.activeView == "result" and self:IsSideRailOpen() then
            refreshSideRail(self, ui)
            layoutWindow(self, self.window, ui)
        end
    end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        ui.railUpdateQueued = true
        C_Timer.After(0.15, updateRail)
    else
        updateRail()
    end
end

local function onLiveCaptureEvent(self, section)
    local ui = self.ui
    -- A capture is not permission to replace a report or diagnostic, even when the
    -- edit box has lost focus. Hidden windows collect again on the next normal open.
    local options = self.lastReport and self.lastReport.options
    local relevant = not options or not options.sections or
        (options.sections[section] and options.sections[section].enabled)
    if relevant then self.captureDirty = true end
    if not ui or not self.window:IsShown() or ui.activeView ~= "result" then return end
    if relevant and ui.kind == "report" and not ui.messageKey then
        ui.pendingRefresh = true
        refreshFooter(self, ui)
    end
    queueRailRefresh(self)
end

-- Bank.lua already filters the interaction kind, snapshot outcomes and late slot updates.
function Addon:OnBankCaptureChanged()
    onLiveCaptureEvent(self, "bank")
end

local function clearPendingPrefix(ui, prefix)
    if not ui or not ui.capturePending then return end
    for key in pairs(ui.capturePending) do
        if key:sub(1, #prefix) == prefix then ui.capturePending[key] = nil end
    end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Minimap launcher & AddOn Compartment

local function placeButton(button)
    local db = Addon.db
    local angle = db and type(db.minimap) == "table" and db.minimap.angle
    if type(angle) ~= "number" or angle ~= angle then angle = 215 end -- a damaged save must not hide the button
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
            local desc = makeLabel(canvas, "", COLOR.secondary, "GameFontHighlight")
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

-- ---------------------------------------------------------------------------------------------------------------
-- Events

refreshBindingLabels(Addon)
Addon:On("ADDON_LOADED", function(self, _, loaded)
    if loaded == self.name then refreshBindingLabels(self) end
end)

Addon:On("PLAYER_LOGIN", function(self)
    registerNativeSettings(self)
    self:CreateLauncher()
end)

Addon:On("TIME_PLAYED_MSG", function(self)
    self.playedRequestToken, self.playedPending, self.playedError = nil, nil, nil
    onLiveCaptureEvent(self, "character")
    if not self.ui then return end
    local source = hoveredTooltip
    if source and source == self.ui.playedBtn and GameTooltip:IsOwned(source) and GameTooltip:IsShown() then
        GameTooltip:Hide()
        source:GetScript("OnEnter")(source)
    end
end)

Addon:On("ACHIEVEMENT_SEARCH_UPDATED", function(self)
    local pending = self.ui and self.ui.capturePending
    -- The achievement search event is shared by Blizzard UI. Do not flag an unrelated search.
    if not (pending and pending.legacy) and not legacyPageOpen() then return end
    if pending then pending.legacy = nil end
    onLiveCaptureEvent(self, "legacy")
end)

for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED" }) do
    Addon:On(event, function(self)
        if not (self.tradeSkillWindow and self.tradeSkillWindow.open) then return end
        clearPendingPrefix(self.ui, "prof:")
        onLiveCaptureEvent(self, "professions")
    end)
end

-- Closing the window brings no new data, so the report on screen is not out of date.
Addon:On("TRADE_SKILL_CLOSE", function(self)
    clearPendingPrefix(self.ui, "prof:")
    queueRailRefresh(self)
end)

Addon:On("TAXIMAP_OPENED", function(self)
    onLiveCaptureEvent(self, "flightpaths")
end)

Addon:On("SKILL_LINES_CHANGED", function(self)
    if self.ui and self.ui.activeView == "result" and self:IsSideRailOpen() and self.window:IsShown() then
        refreshSideRail(self, self.ui)
        layoutWindow(self, self.window, self.ui)
    end
end)

for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    Addon:On(event, function(self)
        if self.ui and self.ui.activeView == "result" and self:IsSideRailOpen() and self.window:IsShown() then
            refreshSideRail(self, self.ui)
            layoutWindow(self, self.window, self.ui)
        end
    end)
end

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
        requestPlayedTime(self, false)
    else
        showMessage(self, "slash.unknown", "help")
    end
end

SLASH_FOREVERCHARACTEREXPORT1 = "/fce"
SLASH_FOREVERCHARACTEREXPORT2 = "/charexport"
SlashCmdList.FOREVERCHARACTEREXPORT = function(message) Addon:HandleSlash(message) end
