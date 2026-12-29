-- Mocked tests for UI.lua. The stub records widgets and handlers; it is NOT the WoW widget system, so these only
-- prove the wiring (clicks change saved settings, text/colour calls happen, geometry is saved), never rendering.
-- luacheck: read globals WithGlobals UIParent GameFontDisable
-- luacheck: read globals SlashCmdList SLASH_FOREVERCHARACTEREXPORT1 SLASH_FOREVERCHARACTEREXPORT2
-- luacheck: read globals CompartmentCallbacks BindingCallbacks
-- luacheck: read globals FCE_SECRET
-- luacheck: read globals BINDING_HEADER_FOREVERCHARACTEREXPORT BINDING_NAME_FCE_TOGGLE_WINDOW BINDING_NAME_FCE_EXPORT_NOW
-- luacheck: globals AddonUnderTest Tests UISpecialFrames GameTooltip WithMockUI
local Addon = AddonUnderTest

local created -- every stub of the current test, in creation order

local function stub(kind, name, parent, template)
    local widget = { kind = kind, name = name, parent = parent, template = template, scripts = {}, texts = {},
        shown = false, points = {}, children = {}, width = 100, height = 20, checked = false, focused = false,
        highlighted = false }
    local methods = {}
    function methods.SetScript(self, event, fn) self.scripts[event] = fn end
    function methods.GetScript(self, event) return self.scripts[event] end
    function methods.SetText(self, text)
        self.text = text
        self.texts[#self.texts + 1] = text
        if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self, false) end
    end
    function methods.GetText(self) return self.text end
    function methods.Show(self)
        if self.shown then return end
        self.shown = true
        if self.scripts.OnShow then self.scripts.OnShow(self) end
    end
    function methods.Hide(self)
        if not self.shown then return end
        self.shown = false
        if self.scripts.OnHide then self.scripts.OnHide(self) end
    end
    function methods.IsShown(self) return self.shown end
    function methods.SetChecked(self, value) self.checked = value and true or false end
    function methods.GetChecked(self) return self.checked end
    function methods.SetSize(self, w, h) self.width, self.height = w, h end
    function methods.SetWidth(self, w) self.width = w end
    function methods.SetHeight(self, h) self.height = h end
    function methods.GetWidth(self) return self.width end
    function methods.GetHeight(self) return self.height end
    function methods.GetTop(self) return self.top or 0 end
    function methods.GetEffectiveScale(self) return self.scale or 1 end
    function methods.GetFrameLevel(self) return self.frameLevel or 1 end
    function methods.SetFrameLevel(self, level) self.frameLevel = level end
    function methods.SetPoint(self, point, ...)
        for index, anchor in ipairs(self.points) do
            if anchor[1] == point then
                self.points[index] = { point, ... }
                return
            end
        end
        self.points[#self.points + 1] = { point, ... }
    end
    function methods.ClearAllPoints(self) self.points = {} end
    function methods.GetPoint(self)
        local p = self.points[#self.points]
        if p then return p[1], UIParent, p[3] or p[1], p[4] or 0, p[5] or 0 end
        return "CENTER", UIParent, "CENTER", 0, 0
    end
    function methods.SetFocus(self)
        self.focused = true
        if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end
    end
    function methods.ClearFocus(self)
        local wasFocused = self.focused
        self.focused, self.highlighted = false, false
        if wasFocused and self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end
    end
    function methods.HasFocus(self) return self.focused == true end
    function methods.HighlightText(self) self.highlighted = true end
    function methods.SetEnabled(self, enabled) self.enabled = enabled end
    function methods.SetDisabledFontObject(self, font) self.disabledFont = font end
    function methods.SetAlpha(self, alpha) self.alpha = alpha end
    function methods.SetWordWrap(self, wrap) self.wordWrap = wrap end
    function methods.SetNonSpaceWrap(self, wrap) self.nonSpaceWrap = wrap end
    function methods.SetMaxLines(self, lines) self.maxLines = lines end
    function methods.SetHighlightTexture(self, asset, blend) self.highlight = { asset, blend } end
    function methods.SetTexture(self, asset) self.texture = asset end
    function methods.SetColorTexture(self, ...) self.colorTexture = { ... } end
    function methods.SetOwner(self, owner) self.owner, self.lines = owner, {} end
    function methods.IsOwned(self, owner) return self.owner == owner end
    function methods.AddLine(self, line) self.lines[#self.lines + 1] = line end
    function methods.UpdateScrollChildRect(self) self.rectUpdates = (self.rectUpdates or 0) + 1 end
    function methods.SetTextColor(self, ...) self.color = { ... } end
    function methods.GetStringHeight(self)
        local _, newlines = (self.text or ""):gsub("\n", "")
        return 16 * (1 + newlines)
    end
    function methods.SetScrollChild(self, child) self.scrollChild = child end
    function methods.CreateFontString(self, ...) return stub("FontString", nil, self, ...) end
    function methods.CreateTexture(self, ...) return stub("Texture", nil, self, ...) end
    function methods.GetVerticalScrollRange(self) return self.range or 0 end
    function methods.GetVerticalScroll(self) return self.offset or 0 end
    function methods.SetVerticalScroll(self, offset)
        if self:GetVerticalScroll() == offset then return end
        self.offset = offset
        if self.scripts.OnVerticalScroll then self.scripts.OnVerticalScroll(self, offset) end
    end
    function methods.StartMoving(self) self.moving = true end
    function methods.StartSizing(self, point) self.sizing = point end
    function methods.StopMovingOrSizing(self) self.moving, self.sizing = nil, nil end
    function methods.GetCenter() return 0, 0 end
    setmetatable(widget, { __index = function(_, key)
        if methods[key] then return methods[key] end
        -- Widget methods start with a capital letter; fields (template, text, edit, ...) are lowercase.
        if key == "Text" or not string.find(key, "^%u") then return nil end
        return function() end -- every other widget method is a no-op
    end })
    created[#created + 1] = widget
    return widget
end

local function withUI(options, fn)
    options = options or {}
    local saved = { window = Addon.window, ui = Addon.ui, launcher = Addon.launcher, db = Addon.db,
        detail = Addon.detail, account = Addon.accountDB, lastReport = Addon.lastReport, lastMode = Addon.lastMode,
        captureDirty = Addon.captureDirty,
        sectionSummary = Addon.SectionSummary, needsAction = Addon.NeedsAction, nativeSettings = Addon.nativeSettingsPanel }
    created = {}
    Addon.window, Addon.ui, Addon.launcher, Addon.lastReport, Addon.lastMode = nil, nil, nil, nil, nil
    Addon.captureDirty = nil
    Addon.nativeSettingsPanel = nil
    local db = options.db or { snapshots = {}, minimap = {}, window = {}, ui = {} }
    Addon:InitializeSettings(db, options.account or {}, options.db ~= nil)
    Addon.detail = nil
    Addon.SectionSummary = options.sectionSummary or saved.sectionSummary
    Addon.NeedsAction = options.needsAction or saved.needsAction
    local screen = stub("Frame", "UIParent")
    screen:SetSize(options.screenWidth or 1920, options.screenHeight or 1080)
    local globals = { CreateFrame = function(kind, name, parent, template)
        local widget = stub(kind, name, parent, template)
        -- The launcher is visible immediately when created under the visible minimap.
        if parent and parent.name == "Minimap" then widget.shown = true end
        return widget
    end, UIParent = screen, Minimap = stub("Frame", "Minimap"), GameTooltip = stub("Frame"),
        GameFontHighlight = {}, GameFontHighlightSmall = {}, GameFontDisable = {}, GameFontDisableSmall = {},
        UISpecialFrames = {} }
    local ok, err = pcall(function() WithGlobals(globals, fn) end)
    Addon.window, Addon.ui, Addon.launcher, Addon.db, Addon.detail = saved.window, saved.ui, saved.launcher,
        saved.db, saved.detail
    Addon.accountDB = saved.account
    Addon.lastReport, Addon.lastMode, Addon.captureDirty = saved.lastReport, saved.lastMode, saved.captureDirty
    Addon.SectionSummary, Addon.NeedsAction = saved.sectionSummary, saved.needsAction
    Addon.nativeSettingsPanel = saved.nativeSettings
    created = nil
    if not ok then error(err, 0) end
end

WithMockUI = withUI

local function findButton(label)
    for index = #created, 1, -1 do -- newest first (tests may build the window twice)
        local widget = created[index]
        if widget.kind == "Button" and widget.text == label then return widget end
    end
    error("no button with text '" .. label .. "'")
end

local function click(widget, which)
    assert(widget.scripts.OnClick, "no OnClick on " .. tostring(widget.text))
    widget.scripts.OnClick(widget, which or "LeftButton")
end

local function changeRange(scroll, range)
    scroll.range = range
    scroll.scripts.OnScrollRangeChanged(scroll, 0, range)
end

local function scrollBar(scroll)
    for _, track in ipairs(created) do
        if track.parent == scroll.parent and track.scripts.OnMouseDown and track.points[1]
            and track.points[1][2] == scroll then
            for _, thumb in ipairs(created) do
                if thumb.parent == track and thumb.scripts.OnMouseDown then return track, thumb end
            end
        end
    end
    error("missing scrollbar for " .. scroll.kind)
end

Tests["ui.load_time_creates_no_frames_and_registers_slash"] = function()
    -- dev/check.py counts real calls to the frame stub before any tests run.
    assert(type(SlashCmdList.FOREVERCHARACTEREXPORT) == "function")
    assert(SLASH_FOREVERCHARACTEREXPORT1 == "/fce")
    assert(Addon.handlers.PLAYER_LOGIN ~= nil)
end

Tests["ui.native_settings_registers_one_lazy_canvas_and_opens_existing_options"] = function()
    withUI({ db = { minimap = { hide = true } } }, function()
        local category, canvas = {}, nil
        local registrations = 0
        WithGlobals({ Settings = {
            RegisterCanvasLayoutCategory = function(panel, title)
                assert(panel.kind == "Frame" and not panel:IsShown())
                assert(title == Addon:L("addon.title"))
                canvas = panel
                return category
            end,
            RegisterAddOnCategory = function(actual)
                assert(actual == category)
                registrations = registrations + 1
            end,
        } }, function()
            local count = #created
            Addon.Dispatch(nil, "PLAYER_LOGIN")
            Addon.Dispatch(nil, "PLAYER_LOGIN")
            assert(registrations == 1 and #created == count + 1)
            assert(canvas == Addon.nativeSettingsPanel and canvas.openButton == nil)
            assert(Addon.launcher == nil and Addon.window == nil and Addon.lastReport == nil)
            canvas:Show()
            assert(canvas.openButton.text == "Open Window")
            assert(canvas.sectionsButton.text == "Open Sections")
            assert(canvas.desc.text == Addon:L("native.desc"))
            assert(#created == count + 5 and Addon.window == nil)
            canvas:Hide()
            canvas:Show()
            assert(#created == count + 5)
            click(canvas.openButton)
            local window, account = Addon.window, Addon.accountDB
            assert(window:IsShown() and Addon.ui.main:IsShown() and Addon.lastReport ~= nil)
            click(canvas.sectionsButton)
            assert(window:IsShown() and Addon.ui.sections:IsShown())
            assert(Addon:SetLocaleOverride("koKR"))
            assert(canvas.openButton.text == Addon:L("btn.open_window"))
            assert(canvas.sectionsButton.text == Addon:L("btn.open_sections"))
            click(canvas.sectionsButton)
            assert(Addon.window == window and Addon.accountDB == account)
        end)
    end)
end

Tests["ui.missing_settings_registration_apis_do_not_allocate_a_panel"] = function()
    withUI({ db = { minimap = { hide = true } } }, function()
        local count = #created
        WithGlobals({ Settings = { RegisterCanvasLayoutCategory = function() error("should not run") end } }, function()
            Addon.Dispatch(nil, "PLAYER_LOGIN")
        end)
        assert(#created == count and Addon.nativeSettingsPanel == nil and Addon.window == nil)
    end)
end

Tests["ui.compartment_uses_real_callback_arguments_and_works_with_hidden_minimap"] = function()
    withUI({ db = { minimap = { hide = true }, ui = { leftClick = "export" } } }, function()
        assert(Addon:LeftClickAction() == "export" and Addon.launcher == nil)
        local callback = CompartmentCallbacks
        callback.Click(Addon.name, "MiddleButton")
        assert(Addon.window == nil)
        -- Left-click follows LeftClickAction() == "export"
        callback.Click(Addon.name, "LeftButton")
        assert(Addon.window:IsShown() and Addon.ui.main:IsShown() and Addon.lastReport ~= nil)
        callback.Click(Addon.name, "RightButton")
        assert(Addon.window:IsShown() and Addon.ui.sections:IsShown())
        -- Switch leftClick back to "window" and verify toggle behavior
        Addon:ToggleLeftClickAction()
        assert(Addon:LeftClickAction() == "window")
        callback.Click(Addon.name, "LeftButton")
        assert(not Addon.window:IsShown())
        callback.Click(Addon.name)
        assert(Addon.window:IsShown() and Addon.ui.main:IsShown() and Addon.launcher == nil)

        WithGlobals({ GetLocale = function() return "koKR" end }, function()
            local menuButton = stub("Button")
            callback.OnEnter(Addon.name, menuButton)
            assert(GameTooltip:IsShown() and GameTooltip:IsOwned(menuButton))
            assert(#GameTooltip.lines == 3)
            assert(GameTooltip.lines[1] == Addon.locales.koKR["addon.title"])
            assert(GameTooltip.lines[2] == Addon.locales.koKR["minimap.left_window"])
            assert(GameTooltip.lines[3] == Addon.locales.koKR["minimap.right_settings"])
            Addon:ToggleLeftClickAction()
            callback.OnEnter(Addon.name, menuButton)
            assert(GameTooltip.lines[2] == Addon.locales.koKR["minimap.left_export"])
            callback.OnLeave(Addon.name, stub("Button"))
            assert(GameTooltip:IsShown())
            callback.OnLeave(Addon.name, menuButton)
            assert(not GameTooltip:IsShown())
        end)
    end)
end

Tests["ui.bindings_share_window_and_export_handlers_and_follow_ui_locale"] = function()
    withUI({ db = { minimap = { hide = true } } }, function()
        assert(Addon:SetLocaleOverride("frFR"))
        local locale = Addon.locales.frFR
        assert(BINDING_HEADER_FOREVERCHARACTEREXPORT == locale["addon.title"])
        assert(BINDING_NAME_FCE_TOGGLE_WINDOW == locale["binding.toggle_window"])
        assert(BINDING_NAME_FCE_EXPORT_NOW == locale["binding.export_now"])
        assert(Addon.window == nil and Addon.launcher == nil)

        BindingCallbacks.FCE_TOGGLE_WINDOW()
        assert(Addon.window:IsShown() and Addon.ui.main:IsShown() and Addon.lastReport ~= nil)
        assert(not Addon.window.edit.focused and not Addon.window.edit.highlighted)
        BindingCallbacks.FCE_TOGGLE_WINDOW()
        assert(not Addon.window:IsShown())
        BindingCallbacks.FCE_EXPORT_NOW()
        assert(Addon.lastReport and Addon.lastMode == "report" and Addon.window:IsShown())
        assert(Addon.window.edit.focused and Addon.window.edit.highlighted and Addon.ui.main:IsShown())
        assert(Addon.window.edit.text:find("# ForeverCharacterExport", 1, true))
    end)
end

Tests["ui.window_opens_on_results_and_settings_own_the_scrollable_rows"] = function()
    withUI(nil, function()
        local frame = Addon:ShowWindow()
        local ui = Addon.ui
        assert(frame.name == "ForeverCharacterExportWindow" and frame.kind == "Frame")
        assert(ui.main:IsShown() and not ui.sections:IsShown() and not ui.prefs:IsShown())
        assert(ui.resultTab.underline:IsShown() and not ui.sectionsTab.underline:IsShown())
        assert(not ui.settingsScroll and not ui.diagEdit, "unused tabs should allocate no controls")
        assert(ui.scroll.scrollChild == frame.edit)
        assert(ui.railPanel:IsShown() and ui.edit.width > frame.width * 0.55)
        -- Collapsing the side rail expands the report viewport to full width
        click(ui.railToggleBtn)
        assert(not ui.railPanel:IsShown() and ui.edit.width > frame.width * 0.85)
        click(ui.railToggleBtn)
        assert(ui.railPanel:IsShown())
        local resultWidgets = #created
        click(findButton("Sections"))
        assert(ui.settingsScroll.scrollChild == ui.sectionList and ui.sectionList.height > frame.height)
        assert(#created > resultWidgets and not ui.diagEdit)
        for _, name in ipairs(Addon.order) do
            assert(ui.rows[name].toggle.parent.parent == ui.sectionList, name)
        end
        for _, grp in ipairs(Addon.sectionGroups) do
            assert(ui.groupHeaders[grp.id], grp.id)
        end
        for _, widget in ipairs(created) do
            local t = widget.template
            assert(t == nil or t == "UICheckButtonArtTemplate"
                or widget.kind == "FontString" or widget.kind == "Texture", tostring(t))
            assert(widget.text ~= "Resize" and widget.text ~= "Select & Copy" and widget.text ~= "Raw Diagnostics")
        end
        local available = { professions = true }
        for _, name in ipairs(Addon.detailSections) do available[name] = true end
        for _, name in ipairs(Addon.order) do
            assert((ui.rows[name].detailSeg ~= nil) == (available[name] == true), name)
        end
        click(findButton("Sections"))
        assert(ui.sections:IsShown() and not ui.main:IsShown() and not ui.prefs:IsShown())
        assert(ui.sectionsTab.underline:IsShown() and not ui.resultTab.underline:IsShown())
        click(findButton("Preferences"))
        assert(ui.prefs:IsShown() and not ui.sections:IsShown() and not ui.main:IsShown())
        assert(ui.prefsTab.underline:IsShown())
        click(findButton("Result"))
        assert(ui.main:IsShown() and not ui.sections:IsShown() and not frame.edit.focused)
    end)
end

Tests["ui.checkbox_click_saves_section_state"] = function()
    withUI(nil, function()
        Addon:BuildWindow()
        local ui = Addon.ui
        click(ui.sectionsTab)
        local row = ui.rows.pet
        row.toggle.checked = false
        click(row.toggle)
        assert(Addon.accountDB.overrides.pet.enabled == false and not Addon:IsSectionEnabled("pet"))
        assert(ui.masterPartial:IsShown() and not ui.masterCheck.checked)
        -- Clicking the section name button also toggles enabled
        click(row.nameButton)
        assert(Addon.accountDB.overrides.pet.enabled == true and Addon:IsSectionEnabled("pet"))
        assert(not ui.masterPartial:IsShown() and ui.masterCheck.checked)
        -- Master checkbox toggles all off, then all on
        click(ui.masterToggle)
        for _, name in ipairs(Addon.order) do assert(not Addon:IsSectionEnabled(name)) end
        assert(not ui.masterCheck.checked and not ui.masterPartial:IsShown())
        assert(ui.masterLabel.text == "Sections (0/21)")
        click(ui.masterCheck)
        for _, name in ipairs(Addon.order) do assert(Addon:IsSectionEnabled(name)) end
        assert(ui.masterCheck.checked and ui.masterLabel.text == "Sections (21/21)")
    end)
end

Tests["ui.detail_buttons_set_spelldetails_legacy_planning_and_professions"] = function()
    withUI(nil, function()
        Addon:ShowWindow("sections")
        for _, name in ipairs(Addon.detailSections) do
            local row = Addon.ui.rows[name]
            assert(row.detailSummaryBtn.text == "Summary" and row.detailFullBtn.text == "Full")
            assert(not Addon:IsDetailFull(name))
            click(row.detailFullBtn)
            assert(Addon:IsDetailFull(name), name)
            click(row.detailSummaryBtn)
            assert(not Addon:IsDetailFull(name), name)
        end
        local professions = Addon.ui.rows.professions
        assert(professions.detailSummaryBtn.text == "Summary" and professions.detailFullBtn.text == "+Reagents")
        assert(professions.count.text == "15")
        click(professions.detailSummaryBtn)
        assert(Addon.accountDB.overrides.professions.detail == "summary")
        click(professions.count)
        assert(Addon.accountDB.overrides.professions.maxRecipes == 50 and professions.count.text == "50")
        local limits = Addon:Collect().sections.professions.limits
        assert(limits.detail == "summary" and limits.maxRecipes == 50)
    end)
end

Tests["ui.auto_report_and_select_text_footer_workflow"] = function()
    withUI(nil, function()
        local frame = Addon:ShowWindow()
        local ui = Addon.ui
        -- Opening Results auto-collects a live report without hijacking keyboard focus
        assert(Addon.lastReport ~= nil and ui.main:IsShown())
        local text = frame.edit.text
        assert(text:find("# ForeverCharacterExport " .. Addon.version, 1, true), text:sub(1, 120))
        assert(not frame.edit.focused and not frame.edit.highlighted and ui.select.enabled)
        assert(ui.select.fill.alpha == 1)
        assert(ui.updated.text == "Preset: Standard - 21/21", ui.updated.text)
        local report = Addon.lastReport
        click(ui.sectionsTab)
        assert(not frame.edit.focused and not frame.edit.highlighted)
        click(ui.resultTab)
        click(findButton("Select Text (Ctrl+C)"))
        assert(frame.edit.focused and frame.edit.highlighted and frame.edit.text == text and Addon.lastReport == report)
        assert(ui.footerStatus.text == Addon:L("ui.copied_hint"))
        -- Losing focus clears the selected hint honestly
        frame.edit:ClearFocus()
        assert(not ui.isSelected and ui.footerStatus.text:find("Ready", 1, true))
        -- Refresh collects a new report
        click(ui.refreshBtn)
        assert(Addon.lastReport ~= report and not frame.edit.focused)
    end)
end

Tests["ui.preset_buttons_apply_and_clear_custom_options_by_section"] = function()
    withUI(nil, function()
        Addon:ShowWindow("sections")
        local ui = Addon.ui
        assert(not ui.rows.legacy.inherit:IsShown() and not ui.syncBtn.enabled)
        assert(ui.syncBtn.text == "Using Preset Defaults")
        click(ui.presetButtons.full)
        assert(Addon:GetPreset() == "full" and ui.rows.professions.count.text == "200")
        assert(Addon:IsDetailFull("legacy") and Addon:GetLegacyFilter() == "all")
        click(ui.rows.legacy.filterRelevantBtn)
        assert(Addon:GetLegacyFilter() == "relevant" and ui.rows.legacy.inherit:IsShown())
        assert(ui.rows.legacy.overrideBar:IsShown())
        assert(ui.syncBtn.enabled and ui.syncBtn.text == "Reset to Preset (1)")
        click(ui.rows.legacy.inherit)
        assert(Addon:GetLegacyFilter() == "all" and not ui.rows.legacy.inherit:IsShown())
        assert(not ui.syncBtn.enabled and ui.syncBtn.text == "Using Preset Defaults")
        click(ui.presetButtons.compact)
        assert(Addon:GetPreset() == "compact" and Addon:GetSectionOptions("professions").detail == "summary")
        assert(not Addon:IsDetailFull("legacy") and Addon:GetLegacyFilter() == "relevant")
        click(ui.presetButtons.standard)
        assert(Addon:GetPreset() == "standard" and Addon:GetSectionOptions("professions").detail == "reagents")
    end)
end

Tests["ui.settings_scope_switch_edits_and_resets_character_independently"] = function()
    withUI(nil, function()
        Addon:ShowWindow("sections")
        local ui = Addon.ui
        local quests = ui.rows.quests
        assert(ui.settingsScroll.scrollChild == ui.sectionList and quests.detailSeg.parent.parent == ui.sectionList)
        click(ui.presetButtons.full)
        assert(Addon:IsDetailFull("quests"))
        click(ui.scopeButtons.character)
        assert(Addon:IsDetailFull("quests") and not quests.inherit:IsShown())
        assert(not ui.syncBtn.enabled and ui.syncBtn.text == "Synced with Account")
        click(quests.detailSummaryBtn)
        assert(quests.inherit:IsShown() and quests.overrideBar:IsShown() and not Addon:IsDetailFull("quests"))
        assert(ui.scopeButtons.character.text == "This Character (1)")
        assert(ui.syncBtn.enabled and ui.syncBtn.text == "Sync to Account (1)")
        click(ui.scopeButtons.account)
        assert(not quests.inherit:IsShown() and not Addon:IsDetailFull("quests"))
        click(ui.scopeButtons.character)
        click(quests.inherit)
        assert(Addon:IsDetailFull("quests") and not quests.inherit:IsShown())
        click(ui.presetButtons.compact)
        assert(not Addon:IsDetailFull("quests") and Addon:GetCharacterPreset() == "compact")
        assert(Addon:GetPreset() == "full")
        assert(ui.syncBtn.enabled and ui.syncBtn.text == "Sync to Account (21)")
        -- Reset is destructive, so scope switch cancels it and a second click is required.
        click(ui.syncBtn)
        assert(Addon:GetCharacterPreset() == "compact" and ui.syncBtn.text == Addon:L("btn.confirm_reset"))
        click(ui.scopeButtons.account)
        click(ui.scopeButtons.character)
        assert(ui.syncBtn.text ~= Addon:L("btn.confirm_reset"))
        click(ui.syncBtn)
        click(ui.syncBtn)
        assert(Addon:CountSectionOverrides("character") == 0 and Addon:GetCharacterPreset() == nil)
        assert(Addon:IsDetailFull("quests") and not ui.syncBtn.enabled)
        assert(ui.syncBtn.text == "Synced with Account")
    end)
end

Tests["ui.preferences_diagnostics_summary_section_and_full_raw"] = function()
    withUI(nil, function()
        Addon:ShowWindow("result")
        local ui = Addon.ui
        -- Diagnostics and Last Snapshot are removed from the main Results toolbar
        assert(ui.kindButtons == nil and ui.lastBtn == nil)
        click(ui.prefsTab)
        assert(ui.prefs:IsShown())
        assert(ui.diagEdit.text:find("Diagnostic Summary", 1, true))
        assert(not ui.diagCycleBtn:IsShown())

        -- Per-section diagnostic mode cycles cleanly across sections
        click(ui.diagModeBtns.section)
        assert(ui.diagCycleBtn:IsShown() and ui.diagEdit.text:find("[section=character]", 1, true))
        click(ui.diagCycleBtn)
        assert(ui.diagEdit.text:find("[section=equipment]", 1, true))

        -- Full raw diagnostic mode displays the full raw dump directly
        click(ui.diagModeBtns.full)
        assert(not ui.diagCycleBtn:IsShown() and ui.diagEdit.text:find("ForeverCharacterExport diagnostic", 1, true))
        click(ui.diagSelectBtn)
        assert(ui.diagEdit.focused and ui.diagEdit.highlighted)
        assert(ui.diagHint.text == Addon:L("ui.copied_hint"))
    end)
end

Tests["ui.preferences_toggle_account_export"] = function()
    withUI(nil, function()
        Addon:ShowWindow("result")
        local ui = Addon.ui
        click(ui.prefsTab)
        assert(ui.autoSave.text == Addon:L("prefs.autosave_off"))
        click(ui.autoSave)
        assert(Addon.accountDB.autoSave == true and ui.autoSave.text == Addon:L("prefs.autosave_on"))
        click(ui.autoSave)
        assert(Addon.accountDB.autoSave == false and ui.autoSave.text == Addon:L("prefs.autosave_off"))
    end)
end

Tests["ui.account_export_status_survives_toggle_and_relocalizes"] = function()
    withUI(nil, function()
        WithGlobals({ date = function(_, epoch) assert(epoch == 202) return "2026-12-17 15:30:00" end }, function()
            Addon:ShowWindow("prefs")
            local ui = Addon.ui
            local path = "WTF/Account/<account>/SavedVariables/ForeverCharacterExport.lua"
            assert(ui.saveStatus.text == Addon:L("prefs.autosave_empty"))
            assert(ui.saveFile.text == Addon:L("prefs.autosave_file", path))
            local record = { name = "Hunter", capturedAt = 202, report = "Full report" }
            Addon.accountDB.characterSnapshots = { ["Player-1-A"] = record }
            click(ui.autoSave)
            click(ui.autoSave)
            assert(not Addon:IsAutoSaveEnabled() and Addon.accountDB.characterSnapshots["Player-1-A"] == record)
            assert(ui.saveStatus.text == Addon:L("prefs.autosave_status", 1, "2026-12-17 15:30:00"))
            Addon:SetLocaleOverride("koKR")
            assert(ui.saveStatus.text == Addon:L("prefs.autosave_status", 1, "2026-12-17 15:30:00"))
            assert(ui.saveFile.text:find(path, 1, true) and ui.saveFile.wordWrap and ui.saveFile.nonSpaceWrap)
            Addon.accountDB.characterSnapshotAttempts = { ["Player-1-B"] = { capturedAt = 202, status = "error" } }
            Addon:RefreshSettingsUI()
            assert(ui.saveStatus.text:find(Addon:L("prefs.autosave_failed", "2026-12-17 15:30:00"), 1, true))
            assert(ui.saveStatus.text:find(Addon:L("prefs.autosave_status", 1, "2026-12-17 15:30:00"), 1, true))
            Addon.accountDB.characterSnapshots.bad = false
            Addon:RefreshSettingsUI()
            assert(ui.saveStatus.text:find(Addon:L("prefs.autosave_unreadable"), 1, true))
            assert(ui.saveCard:GetHeight() > ui.prefSaveRow:GetHeight() + ui.saveFile:GetStringHeight())
        end)
    end)
end

Tests["ui.compact_reenable_and_equipment_only_export"] = function()
    withUI(nil, function()
        Addon:ShowWindow("sections")
        local ui = Addon.ui
        click(ui.scopeButtons.character)
        click(ui.presetButtons.compact)
        assert(ui.rows.equipment.toggle.checked and not ui.rows.bank.toggle.checked)
        ui.rows.bank.toggle.checked = true
        click(ui.rows.bank.toggle)
        assert(Addon:IsSectionEnabled("bank"))
        -- Master toggle turns all on first (since partially on), then turns all off
        click(ui.masterToggle)
        click(ui.masterToggle)
        ui.rows.equipment.toggle.checked = true
        click(ui.rows.equipment.toggle)
        -- Returning to Results auto-refreshes because settings changed
        click(ui.resultTab)
        local report = Addon.lastReport
        assert(#report.disabled == #Addon.order - 1)
        assert(report.options.sections.equipment.enabled and not report.sections.equipment.disabled)
        for _, name in ipairs(report.disabled) do assert(name ~= "equipment" and report.scope[name].disabled) end
        assert(Addon:GetPreset() == "standard" and Addon:GetAccountSectionOptions("bank").enabled)
    end)
end
Tests["ui.long_text_is_preserved_and_each_new_result_starts_at_the_top"] = function()
    withUI(nil, function()
        local text = string.rep("Character report\n", 3000)
        Addon:ShowText(text, "report", true)
        local ui = Addon.ui
        ui.scroll:SetHeight(200)
        changeRange(ui.scroll, 2000)
        local _, thumb = scrollBar(ui.scroll)
        for _, kind in ipairs({ "diag", "report" }) do
            ui.scroll:SetVerticalScroll(1000)
            assert(thumb.points[1][5] < 0)
            Addon:ShowText(text .. kind, kind, true)
            assert(ui.edit.text == text .. kind and ui.scroll:GetVerticalScroll() == 0)
            assert(thumb.points[1][5] == 0 and ui.edit.focused and ui.edit.highlighted)
        end
        click(findButton("Select Text (Ctrl+C)"))
        assert(ui.edit.focused and ui.edit.highlighted)
    end)
end

Tests["ui.user_input_restores_result_text_and_selection"] = function()
    withUI(nil, function()
        Addon:ShowText("Original report", "report")
        local ui = Addon.ui
        local edit, scroll = ui.edit, ui.scroll
        local updates = scroll.rectUpdates
        edit.text = "Accidental input"
        edit.scripts.OnTextChanged(edit, true)
        assert(edit.text == "Original report" and ui.rawText == edit.text and edit.highlighted)
        assert(scroll.rectUpdates > updates)
        edit:SetText("Programmatic change")
        assert(edit.text == "Programmatic change" and ui.rawText == "Original report")
        scroll.UpdateScrollChildRect = false
        edit.scripts.OnTextChanged(edit, true)
        assert(edit.text == ui.rawText)
    end)
end

Tests["ui.last_snapshot_without_a_report_says_so"] = function()
    withUI(nil, function()
        Addon:Run("last")
        assert(Addon.window.edit.text:find("No snapshot", 1, true))
        assert(Addon.ui.main:IsShown() and not Addon.window.edit.focused)
    end)
end

Tests["ui.disabled_section_stays_in_status_but_has_no_readable_body"] = function()
    withUI(nil, function()
        Addon:BuildWindow()
        Addon:SetSectionEnabled("legacy", false)
        click(Addon.ui.refreshBtn)
        assert(not Addon.window.edit.text:find("\n## legacy", 1, true))
        assert(Addon.lastReport.sections.legacy.disabled and Addon.lastReport.disabled[1] == "legacy")
        click(Addon.ui.sectionsTab)
        assert(Addon.ui.rows.legacy.status.text == "Off")
        assert(Addon.ui.updated.text:find("20/21", 1, true), Addon.ui.updated.text)
        -- switching it off after the export marks the stale status
        Addon:SetSectionEnabled("pet", false)
        Addon:RefreshSettingsUI()
        assert(Addon.ui.rows.pet.status.text:find("Off", 1, true))
    end)
end

Tests["ui.surfaces_reported_reasons_and_levels_without_redundant_strip_or_notice"] = function()
    local levels = { "ok", "off", "warn", "error", "unsupported", "info", "stale", "action", "unknown" }
    withUI({
        sectionSummary = function()
            local summary = {}
            for i, level in ipairs(levels) do
                summary[i] = {
                    name = Addon.order[i], level = level, text = "Status " .. level, reportText = level,
                    reason = "|cffffffffCollection reason|r",
                }
            end
            return summary
        end,
    }, function()
        Addon:SetSectionEnabled(Addon.order[2], false)
        Addon:Run("report")
        local ui = Addon.ui
        click(ui.sectionsTab)
        -- Redundant summary strip, sections tab dot, and bottom notice box are removed
        assert(ui.notice == nil and ui.summaryStrip == nil and ui.sectionsDot == nil)
        for i, level in ipairs(levels) do
            local row = ui.rows[Addon.order[i]]
            assert(row.status.text == (level == "off" and "Off" or ("Status " .. level)))
            assert(not row.status.text:find("...", 1, true), "no ellipsis appended to status")
            assert(row.infoHint:IsShown(), "info hint shown when reason exists")
            assert(row.status.color ~= nil, level)
        end
        assert(ui.rows[Addon.order[#levels + 1]].status.text == "No status")
        assert(not ui.rows[Addon.order[#levels + 1]].infoHint:IsShown())
        local target = ui.rows[Addon.order[8]].statusArea
        target.scripts.OnEnter(target)
        local lines = GameTooltip.lines
        assert(lines[2] == "Status action" and lines[3] == "Collection reason")
    end)
end

Tests["ui.window_geometry_is_saved_and_restored"] = function()
    withUI(nil, function()
        local frame = Addon:ShowWindow()
        assert(frame.points[1][1] == "CENTER", "default position")
        assert(frame.width == 920 and frame.height == 600)
        local header = Addon.ui.header
        header.scripts.OnDragStart(header)
        assert(frame.moving)
        frame.points = { { "TOPLEFT", UIParent, "TOPLEFT", 120, -80 } }
        frame.width, frame.height = 1000, 700
        header.scripts.OnDragStop(header)
        local saved = Addon.db.window
        assert(not frame.moving)
        assert(saved.point == "TOPLEFT" and saved.x == 120 and saved.y == -80 and saved.width == 1000
            and saved.height == 700, "saved geometry")
        -- Double-clicking header resets position and size to defaults
        header.scripts.OnDoubleClick(header, "LeftButton")
        assert(frame.width == 920 and frame.height == 600 and frame.points[1][1] == "CENTER")
        -- Restore custom size and rebuild from DB
        Addon.db.window = { point = "TOPLEFT", relPoint = "TOPLEFT", x = 120, y = -80, width = 1000, height = 700 }
        Addon.window, Addon.ui = nil, nil
        local again = Addon:ShowWindow()
        assert(again.width == 1000 and again.height == 700)
        assert(again.points[#again.points][1] == "TOPLEFT" and again.points[#again.points][4] == 120)
        local grip
        for _, widget in ipairs(created) do
            if widget.parent == again and widget.scripts.OnMouseDown then grip = widget end
        end
        assert(grip and grip.text == nil)
        assert(grip:GetFrameLevel() > Addon.ui.footer:GetFrameLevel(),
            "resize grip must stay above the Results footer")
        grip.scripts.OnMouseDown(grip, "RightButton")
        assert(not again.sizing)
        grip.scripts.OnMouseDown(grip, "LeftButton")
        assert(again.sizing == "BOTTOMRIGHT")
        again.width = 900
        again.scripts.OnSizeChanged(again)
        grip.scripts.OnMouseUp(grip, "LeftButton")
        assert(Addon.db.window.width == 900 and not again.sizing)
        assert(Addon.ui.edit.width == 556)
        click(Addon.ui.sectionsTab)
        assert(Addon.ui.sectionList.width == 846)
        click(Addon.ui.prefsTab)
        -- Preferences Reset Window Position & Size button also resets defaults
        click(Addon.ui.resetWindowBtn)
        assert(again.width == 920 and again.height == 600 and again.points[1][1] == "CENTER")
        grip.scripts.OnMouseDown(grip, "LeftButton")
        click(findButton("X"))
        assert(not again:IsShown() and not again.sizing)
    end)
end

Tests["ui.bad_saved_geometry_falls_back_to_defaults"] = function()
    withUI({ db = { snapshots = {}, minimap = {}, sections = {}, detail = {}, ui = {},
        window = { point = "INVALID", x = 20, y = 10, width = 5, height = math.huge } } }, function()
        local frame = Addon:BuildWindow()
        assert(frame.points[1][1] == "CENTER")
        assert(frame.width == 560 and frame.height == 600, "width clamped to the minimum, bad height ignored")
    end)
end

Tests["ui.restored_size_respects_scaled_ui_parent_dimensions"] = function()
    withUI({ screenWidth = 930, screenHeight = 675 }, function()
        Addon.db.window = { point = "TOPRIGHT", relPoint = "BOGUS", x = -10, y = -12, width = 1400, height = 1000 }
        local frame = Addon:ShowWindow()
        assert(frame.width == 930 and frame.height == 675)
        assert(frame.points[1][3] == "TOPRIGHT")
        UIParent:SetSize(800, 600)
        Addon:ShowWindow()
        assert(frame.width == 800 and frame.height == 600)
    end)
end

Tests["ui.custom_scrollbars_share_native_wheel_and_range_behavior"] = function()
    withUI(nil, function()
        Addon:BuildWindow()
        local ui = Addon.ui
        click(ui.sectionsTab)
        click(ui.prefsTab)
        assert(ui.scroll and ui.settingsScroll and ui.railScroll and ui.diagScroll)
        for _, scroll in ipairs({ ui.scroll, ui.settingsScroll, ui.railScroll, ui.diagScroll }) do
            assert(scroll.kind == "ScrollFrame" and scroll.template == nil)
            local track, thumb = scrollBar(scroll)
            assert(not track:IsShown())
            scroll:SetHeight(100)
            changeRange(scroll, 100)
            assert(track:IsShown() and thumb.height == 50 and thumb.points[1][5] == 0)

            local content = scroll == ui.scroll and ui.edit or scroll
            content.scripts.OnMouseWheel(content, -1)
            assert(scroll:GetVerticalScroll() == 40 and thumb.points[1][5] == -20)
            thumb.scripts.OnMouseWheel(thumb, -2)
            assert(scroll:GetVerticalScroll() == 100 and thumb.points[1][5] == -50)
            track.scripts.OnMouseWheel(track, 1)
            assert(scroll:GetVerticalScroll() == 60 and thumb.points[1][5] == -30)

            scroll:SetHeight(150)
            scroll.scripts.OnSizeChanged(scroll)
            assert(thumb.height == 90 and thumb.points[1][5] == -36)
            changeRange(scroll, 30)
            assert(scroll:GetVerticalScroll() == 30 and thumb.height == 125 and thumb.points[1][5] == -25)
            changeRange(scroll, 0)
            scroll.scripts.OnMouseWheel(scroll, -1)
            assert(scroll:GetVerticalScroll() == 0 and not track:IsShown())
        end
    end)
end

Tests["ui.custom_scrollbar_pages_and_drags_at_the_effective_scale"] = function()
    withUI(nil, function()
        Addon:ShowWindow("settings")
        local scroll = Addon.ui.settingsScroll
        local track, thumb = scrollBar(scroll)
        track.top, track.scale = 500, 0.8
        scroll:SetHeight(100)
        changeRange(scroll, 300)
        local cursor, pressed = 85, true
        WithGlobals({ GetCursorPosition = function() return 0, (track.top - cursor) * track.scale end,
            IsMouseButtonDown = function() return pressed end }, function()
            track.scripts.OnMouseDown(track, "RightButton")
            assert(scroll:GetVerticalScroll() == 0)
            track.scripts.OnMouseDown(track, "LeftButton")
            assert(scroll:GetVerticalScroll() == 100 and thumb.points[1][5] == -25)
            cursor = 5
            track.scripts.OnMouseDown(track, "LeftButton")
            assert(scroll:GetVerticalScroll() == 0)

            thumb.scripts.OnMouseDown(thumb, "LeftButton")
            cursor = 55
            thumb.scripts.OnUpdate(thumb)
            assert(math.abs(scroll:GetVerticalScroll() - 200) < 0.001)
            cursor = 160
            thumb.scripts.OnUpdate(thumb)
            assert(scroll:GetVerticalScroll() == 300)
            pressed = false
            thumb.scripts.OnUpdate(thumb)
            assert(not thumb.scripts.OnUpdate)

            pressed, cursor = true, 85
            thumb.scripts.OnMouseDown(thumb, "LeftButton")
            thumb.scripts.OnMouseUp(thumb, "LeftButton")
            assert(not thumb.scripts.OnUpdate)
            -- Thumb hover highlight & travel <= 0 division-by-zero guard
            assert(thumb.scripts.OnEnter and thumb.scripts.OnLeave)
            thumb.scripts.OnEnter(thumb)
            thumb.scripts.OnLeave(thumb)
            scroll:SetHeight(10)
            changeRange(scroll, 1)
            thumb.scripts.OnMouseDown(thumb, "LeftButton")
            thumb.scripts.OnUpdate(thumb)
            assert(scroll:GetVerticalScroll() == scroll:GetVerticalScroll(), "no NaN on zero travel")
            thumb.scripts.OnMouseUp(thumb, "LeftButton")
            scroll:SetHeight(100)
            changeRange(scroll, 300)
            thumb.scripts.OnMouseDown(thumb, "LeftButton")
            changeRange(scroll, 0)
            assert(not thumb.scripts.OnUpdate and not track:IsShown())
        end)
    end)
end

Tests["ui.minimap_clicks_follow_the_setting"] = function()
    withUI(nil, function()
        Addon:LauncherClick("LeftButton") -- default: window (auto-collects live report without focus)
        assert(Addon.window and Addon.window:IsShown() and Addon.lastReport ~= nil)
        assert(not Addon.window.edit.focused)
        Addon:LauncherClick("LeftButton") -- toggles closed
        assert(not Addon.window:IsShown())
        Addon:LauncherClick("RightButton") -- settings
        assert(Addon.window:IsShown() and Addon.ui.settings:IsShown())
        click(Addon.ui.prefsTab)
        click(findButton("Left-click: Toggle Window"))
        assert(Addon:LeftClickAction() == "export")
        assert(Addon.ui.clickMode.text == "Left-click: Export Now")
        Addon:LauncherClick("LeftButton")
        assert(Addon.lastReport ~= nil and Addon.window:IsShown() and Addon.ui.main:IsShown())
        assert(Addon.window.edit.focused and Addon.window.edit.highlighted)
        assert(Addon.window.edit.text:find("# ForeverCharacterExport", 1, true))
    end)
end

Tests["ui.launcher_is_created_with_a_current_tooltip"] = function()
    withUI(nil, function()
        Addon:CreateLauncher()
        local button = Addon.launcher
        assert(button and button.name == "ForeverCharacterExportLauncher")
        assert(button.highlight[1] == "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
        assert(button.highlight[2] == "ADD")
        local iconFound = false
        for _, widget in ipairs(created) do
            if widget.parent == button and widget.texture == "Interface\\AddOns\\ForeverCharacterExport\\icon" then
                iconFound = true
            end
        end
        assert(iconFound, "minimap uses the packaged TOC icon")
        local lines = {}
        local tooltip = GameTooltip
        tooltip.AddLine = function(_, text) lines[#lines + 1] = text end
        button.scripts.OnEnter(button)
        local text = table.concat(lines, "\n")
        assert(text:find("Left-click: Open or close the window", 1, true), text)
        assert(text:find("Right-click: Open sections", 1, true), text)
        Addon:ToggleLeftClickAction()
        lines = {}
        button.scripts.OnEnter(button)
        assert(table.concat(lines, "\n"):find("Left-click: Export now", 1, true))
        button.scripts.OnClick(button, "RightButton")
        assert(Addon.window and Addon.window:IsShown())
        click(Addon.ui.prefsTab)
        click(findButton("Hide Minimap Button"))
        assert(Addon.db.minimap.hide and not button:IsShown())
        click(findButton("Show Minimap Button"))
        assert(not Addon.db.minimap.hide and button:IsShown())
    end)
end

Tests["ui.slash_commands"] = function()
    withUI(nil, function()
        local slash = SlashCmdList.FOREVERCHARACTEREXPORT
        slash("")
        assert(Addon.window:IsShown())
        slash("")
        assert(not Addon.window:IsShown(), "/fce toggles")
        slash("export")
        assert(Addon.lastReport ~= nil and Addon.window:IsShown())
        slash("hide")
        assert(not Addon.window:IsShown())
        slash("last")
        assert(Addon.window.edit.text:find("STALE", 1, true))
        slash("diag")
        assert(Addon.lastMode == "diag")
        slash("nonsense")
        assert(Addon.window.edit.text:find("/fce help", 1, true))
        assert(not Addon.window.edit.text:find("\n", 1, true), "unknown commands should get a short hint")
        slash("button")
        assert(Addon.db.minimap.hide == true)
    end)
end

Tests["ui.language_picker_and_slash_persist_across_character_loads"] = function()
    local account = { locale = "koKR" }
    withUI({ account = account }, function()
        local messages = {}
        WithGlobals({
            GetLocale = function() return "deDE" end,
            ForeverCharacterExportAccountDB = account,
            ForeverCharacterExportDB = { settingsMigrated = true },
            print = function(message) messages[#messages + 1] = message end,
        }, function()
            Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
            local slash = SlashCmdList.FOREVERCHARACTEREXPORT
            assert(Addon.window == nil and Addon:GetActiveLocale() == "koKR")
            assert(BINDING_NAME_FCE_TOGGLE_WINDOW == Addon.locales.koKR["binding.toggle_window"])
            assert(BINDING_NAME_FCE_EXPORT_NOW == Addon.locales.koKR["binding.export_now"])
            slash("locale")
            local frame, ui = Addon.window, Addon.ui
            assert(ui.prefs:IsShown() and #ui.languageOrder == 13)
            assert(ui.languageButtons.auto and ui.languageButtons.koKR)

            for _, choice in ipairs(Addon.localeChoices) do
                local code = choice[1]
                click(ui.languageButtons[code])
                assert(account.locale == code and Addon:GetActiveLocale() == code)
                assert(Addon.window == frame and ui.prefs:IsShown())
            end
            slash("  LoCaLe   ENgb  ")
            assert(account.locale == "enGB" and ui.sectionsTab.text == "Sections")
            slash("locale xxXX")
            slash("locale koKR extra")
            assert(#messages == 2 and messages[1] == Addon:L("slash.locale_invalid") and account.locale == "enGB")
            slash("locale auto")
            assert(account.locale == nil and Addon:GetActiveLocale() == "deDE")
            click(ui.languageButtons.koKR)
            assert(Addon:GetActiveLocale() == "koKR")
            WithGlobals({ ForeverCharacterExportDB = { settingsMigrated = true } }, function()
                Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
                assert(Addon:GetActiveLocale() == "koKR")
                click(ui.languageButtons.auto)
                assert(account.locale == nil and Addon:GetActiveLocale() == "deDE")
            end)
            account.locale = "obsolete"
            assert(Addon:GetActiveLocale() == "deDE")
            WithGlobals({ GetLocale = function() return "xxXX" end }, function()
                assert(Addon:GetActiveLocale() == "enUS")
            end)
        end)
    end)
end

Tests["ui.locale_refreshes_owned_hover_tooltips_without_resetting_window_state"] = function()
    withUI(nil, function()
        Addon:CreateLauncher()
        local frame = Addon:ShowWindow("settings")
        local ui = Addon.ui
        local statusArea = ui.rows.pet.status.parent
        click(ui.scopeButtons.character)
        ui.settingsScroll:SetVerticalScroll(180)
        statusArea.scripts.OnEnter(statusArea)
        assert(GameTooltip.lines[1] == "Pet" and GameTooltip.lines[2] == "Not yet collected")
        assert(Addon:SetLocaleOverride("koKR"))
        assert(Addon.window == frame and ui.settings:IsShown() and ui.settingsScope == "character")
        assert(ui.settingsScroll:GetVerticalScroll() == 180)
        assert(GameTooltip:IsOwned(statusArea) and #GameTooltip.lines == 2)
        assert(GameTooltip.lines[1] == Addon:L("section.pet") and GameTooltip.lines[2] == Addon:L("status.pending"))

        click(ui.prefsTab)
        local langBtn = ui.languageButtons.koKR
        langBtn.scripts.OnEnter(langBtn)
        assert(GameTooltip.lines[1] == Addon:L("tooltip.locale"))
        assert(Addon:SetLocaleOverride("enUS"))
        assert(GameTooltip:IsOwned(langBtn) and GameTooltip.lines[1]:find("restart the game", 1, true))

        local launcher = Addon.launcher
        launcher.scripts.OnEnter(launcher)
        assert(Addon:SetLocaleOverride("koKR"))
        assert(GameTooltip:IsOwned(launcher) and #GameTooltip.lines == 4)
        assert(GameTooltip.lines[2] == Addon:L("minimap.left_window"))
        launcher.scripts.OnLeave(launcher)
        assert(Addon:SetLocaleOverride("enUS") and not GameTooltip:IsShown())

        local other = frame
        launcher.scripts.OnEnter(launcher)
        GameTooltip:SetOwner(other, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Another tooltip")
        GameTooltip:Show()
        assert(Addon:SetLocaleOverride("koKR"))
        assert(GameTooltip:IsOwned(other) and GameTooltip.lines[1] == "Another tooltip")
    end)
end

Tests["ui.last_preserves_source_mode_and_collection_settings"] = function()
    withUI(nil, function()
        local slash = SlashCmdList.FOREVERCHARACTEREXPORT
        slash("export")
        local frame, ui, report = Addon.window, Addon.ui, Addon.lastReport
        local lines, characters = ui.resultLines, ui.resultCharacters
        assert(lines > 0 and characters > lines and ui.resultSize:IsShown())
        assert(Addon:SetSectionEnabled("pet", false))
        slash("last")
        assert(Addon.lastReport == report and Addon.lastMode == "report")
        assert(ui.kind == "last" and ui.title.text == Addon:L("title.last"))
        assert(ui.updated.text == Addon:L("ui.meta_pill", Addon:L("preset.standard"), 21, 21))
        assert(ui.railScopeCount.text == Addon:L("ui.sections_count", 21, 21))
        assert(frame.edit.text:find("STALE", 1, true) and report.options.sections.pet.enabled)

        slash("diag")
        report = Addon.lastReport
        assert(not report.options.sections.pet.enabled)
        assert(Addon:SetSectionEnabled("pet", true))
        slash("last")
        assert(Addon.lastReport == report and Addon.lastMode == "diag" and ui.kind == "last_diag")
        assert(ui.title.text == Addon:L("title.last_diag"))
        assert(ui.updated.text == Addon:L("ui.meta_pill", Addon:L("preset.custom"), 20, 21))
        assert(frame.edit.text:find("diagnostic", 1, true) and frame.edit.text:find('"stale"', 1, true))
        assert(not report.options.sections.pet.enabled)

        local text = frame.edit.text
        ui.scroll:SetVerticalScroll(31)
        assert(Addon:SetLocaleOverride("koKR"))
        assert(ui.title.text == Addon:L("title.last_diag") and frame.edit.text == text)
        assert(frame.edit.highlighted and frame.edit.focused and ui.scroll:GetVerticalScroll() == 31)
        assert(ui.resultSize.text == Addon:L("ui.result_size", ui.resultLines, ui.resultCharacters))
    end)
end

Tests["ui.migrated_character_export_through_minimap_slash_and_bindings"] = function()
    local account = { preset = "compact" }
    local snapshots = { played = { capturedAt = 123000, data = { total = 4000, level = 300 } } }
    local old = { sections = { pet = false }, snapshots = snapshots, minimap = { hide = true },
        ui = { leftClick = "export" } }
    local idReads = 0
    withUI({ db = old, account = account }, function()
        WithGlobals({
            GetLocale = function() return "enUS" end,
            ForeverCharacterExportDB = old, ForeverCharacterExportAccountDB = account,
            C_PaperDollInfo = { GetInventorySlotInfo = function(name)
                if name == "HeadSlot" then return 1 end
                if name == "NeckSlot" then return 2 end
            end },
            GetInventoryItemTexture = function() return nil end,
            GetInventoryItemID = function(_, slot)
                idReads = idReads + 1
                if slot == 1 then return 4090 end
            end,
            GetInventoryItemLink = function(_, slot)
                if slot == 1 then return "|Hitem:4090:0|h[사냥꾼 모자]|h" end
            end,
            GetInventoryItemQuality = function() return FCE_SECRET end,
            C_Item = { GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 12 } end },
        }, function()
            Addon.Dispatch(nil, "ADDON_LOADED", Addon.name)
            local slash = SlashCmdList.FOREVERCHARACTEREXPORT
            assert(old.snapshots == snapshots and not Addon:IsSectionEnabled("pet"))
            assert(Addon:IsSectionEnabled("bank") and not Addon:GetAccountSectionOptions("bank").enabled)
            Addon:CreateLauncher()
            assert(Addon.launcher == nil and Addon:LeftClickAction() == "export")
            CompartmentCallbacks.Click(Addon.name, "RightButton")
            local frame, ui = Addon.window, Addon.ui
            click(ui.scopeButtons.character)
            click(ui.masterToggle)
            click(ui.masterToggle)
            ui.rows.equipment.toggle:SetChecked(true)
            click(ui.rows.equipment.toggle)
            slash("button")
            local launcher = Addon.launcher
            assert(launcher:IsShown() and not old.minimap.hide)
            launcher.scripts.OnClick(launcher, "LeftButton")
            local readable, text = Addon.lastReport, frame.edit.text
            assert(Addon.lastMode == "report" and ui.main:IsShown() and frame.edit.highlighted)
            assert(#readable.disabled == #Addon.order - 1 and readable.scope.equipment.summary)
            assert(text:find("Head: 사냥꾼 모자 (4090)", 1, true) and not text:find("\n## bank", 1, true))
            assert(idReads == 2)

            slash("locale kOkR")
            assert(account.locale == "koKR" and ui.sectionsTab.text ~= "Sections" and frame.edit.text == text)
            assert(BINDING_NAME_FCE_EXPORT_NOW == Addon:L("binding.export_now"))
            Addon:SetCharacterSectionOption("equipment", "detail", "full")
            slash("last")
            assert(Addon.lastReport == readable and ui.kind == "last" and idReads == 2)
            assert(frame.edit.text:find("STALE", 1, true) and readable.options.sections.equipment.detail == "summary")

            slash("diag")
            local raw = Addon.lastReport
            assert(idReads == 4 and raw ~= readable and raw.options.sections.equipment.detail == "full")
            assert(raw.schema == 2 and raw.uiSourceCommit == "2b3f09328bec9bc7ccc08aa3a15090d0307d86ac")
            assert(raw.sections.equipment.slots[1].quality.status == "restricted")
            assert(raw.sections.equipment.slots[1].quality.values == nil)
            assert(raw.sections.equipment.slots[2].itemIdRead.status == "empty")
            assert(raw.sections.bank.disabled and raw.scope.bank.disabled)
            assert(frame.edit.text:find('"apiCounts"', 1, true) and frame.edit.text:find('"ITEM_MOD_AGILITY_SHORT"', 1, true))
            slash("last")
            assert(Addon.lastReport == raw and ui.kind == "last_diag" and idReads == 4)
            assert(frame.edit.text:find('"stale"', 1, true) and frame.edit.text:find("사냥꾼 모자", 1, true))
            BindingCallbacks.FCE_EXPORT_NOW()
            assert(Addon.lastReport ~= raw and Addon.lastMode == "report" and idReads == 6)
        end)
    end)
    withUI({ account = account }, function()
        local slash = SlashCmdList.FOREVERCHARACTEREXPORT
        assert(Addon:GetActiveLocale() == "koKR" and Addon:IsSectionEnabled("pet"))
        assert(not Addon:IsSectionEnabled("bank") and Addon:Persisted("played") == nil)
        slash("last")
        assert(Addon.lastReport == nil and Addon.window.edit.text == Addon:L("ui.no_snapshot"))
    end)
end

Tests["ui.result_size_counts_code_points_and_reserves_a_row_at_narrow_width"] = function()
    withUI({ screenWidth = 610 }, function()
        local frame = Addon:ShowWindow("sections")
        local ui = Addon.ui
        assert(frame:GetWidth() == 610 and not ui.resultSize)
        Addon:ShowText("first\nsecond", "report")
        assert(ui.resultSize.text == "2 lines   12 chars", ui.resultSize.text)
        assert(Addon:SetLocaleOverride("koKR"))
        assert(ui.resultSize.text == "2줄   12자")
        Addon:ShowText("A한😀\né\n끝", "last")
        assert(ui.resultSize.text == "3줄   8자")
        Addon:ShowText("한😀\n", "diag")
        assert(ui.resultSize.text == "1줄   3자")
        Addon:ShowText("A\n\n", "last_diag")
        assert(ui.resultSize.text == "2줄   3자")
        Addon:ShowText("", "report")
        assert(ui.resultSize.text == "0줄   0자")
        Addon:HandleSlash("last")
        assert(not ui.resultSize:IsShown())
    end)
end

Tests["ui.escape_in_the_result_box_closes_the_window"] = function()
    withUI(nil, function()
        Addon:ShowWindow()
        Addon.window.edit.scripts.OnEscapePressed()
        assert(not Addon.window:IsShown())
    end)
end

Tests["ui.registers_the_window_for_escape_once"] = function()
    withUI(nil, function()
        local specialFrames = UISpecialFrames
        specialFrames[1] = "OtherWindow"
        local frame = Addon:ShowWindow("settings")
        assert(UISpecialFrames[1] == "OtherWindow" and UISpecialFrames[2] == frame.name)
        Addon.window, Addon.ui = nil, nil
        Addon:BuildWindow()
        assert(#UISpecialFrames == 2)
        WithGlobals({ UISpecialFrames = false }, function()
            Addon.window, Addon.ui = nil, nil
            assert(Addon:BuildWindow())
        end)
    end)
end

Tests["ui.slash_button_updates_open_settings_and_the_launcher"] = function()
    withUI(nil, function()
        Addon:ShowWindow("prefs")
        Addon:CreateLauncher()
        local ui = Addon.ui
        assert(ui.launcherVisibility.text == "Hide Minimap Button")
        Addon:HandleSlash("button")
        assert(Addon.db.minimap.hide and not Addon.launcher:IsShown())
        assert(ui.prefs:IsShown() and ui.launcherVisibility.text == "Show Minimap Button")
        Addon:HandleSlash("button")
        assert(not Addon.db.minimap.hide and Addon.launcher:IsShown())
        assert(ui.prefs:IsShown() and ui.launcherVisibility.text == "Hide Minimap Button")
    end)
end

Tests["ui.settings_tooltips_explain_actions_and_clear_on_leave_or_hide"] = function()
    withUI(nil, function()
        Addon:ShowWindow("sections")
        local ui = Addon.ui
        click(ui.prefsTab)
        click(ui.resultTab)
        click(ui.sectionsTab)
        local buttons = {
            { ui.masterToggle, "Enable or disable all sections" },
            { ui.rows.bank.toggle, "Include or exclude" },
            { ui.rows.legacy.detailFullBtn, "Legacy - Summary / Full" },
            { ui.rows.legacy.filterAllBtn, "Legacy Challenge Filter" },
            { ui.rows.professions.detailFullBtn, "Professions - Summary / +Reagents" },
            { ui.rows.professions.count, "Open Crafting Window Limit" },
            { ui.presetButtons.standard, "Preset: Standard" },
            { ui.railToggleBtn, "Quick Capture and Export Scope" },
            { ui.select, "Ctrl+C to copy" },
            { ui.refreshBtn, "Collect fresh character data" },
            { ui.playedBtn, "/played in chat" },
            { ui.clickMode, "opens the window or exports directly" },
            { ui.launcherVisibility, "/fce or toggle the minimap button with /fce button" },
            { ui.resetWindowBtn, "Restore the window position" },
        }
        for _, entry in ipairs(buttons) do
            local widget, expected = unpack(entry)
            widget.scripts.OnEnter(widget)
            assert(GameTooltip:IsShown() and GameTooltip:IsOwned(widget))
            assert(GameTooltip.lines[1]:find(expected, 1, true), expected .. " (got: " .. tostring(GameTooltip.lines[1]) .. ")")
            for _, line in ipairs(GameTooltip.lines) do
                assert(not line:find("~%d+"), "tooltips must not include estimated line counts: " .. line)
            end
            widget.scripts.OnLeave(widget)
            assert(not GameTooltip:IsShown())
            widget.scripts.OnEnter(widget)
            widget.scripts.OnHide(widget)
            assert(not GameTooltip:IsShown())
        end
    end)
end

Tests["ui.report_tools_request_played_time_and_share_the_slash_fallback"] = function()
    withUI(nil, function()
        local frame = Addon:ShowWindow("result")
        local played = Addon.ui.playedBtn
        assert(played.parent.parent == Addon.ui.railBody)
        local request, savedPlayed = Addon.playedRequest, Addon.playedInfo
        Addon.playedInfo = nil
        local calls = 0
        local ok, err = pcall(function()
            local timers = {}
            WithGlobals({ RequestTimePlayed = function() calls = calls + 1 end,
                C_Timer = { After = function(delay, fn) timers[delay] = fn end } }, function()
                click(played)
                assert(calls == 1 and Addon.ui.main:IsShown() and Addon.playedPending == true)
                assert(Addon.ui.qcPlayed.sub.text == Addon:L("rail.waiting"))
                played.scripts.OnEnter(played)
                assert(#GameTooltip.lines == 1)
                local firstTimeout = timers[10]
                firstTimeout()
                assert(not Addon.playedPending and played.enabled, "a lost reply must not disable retry forever")
                click(played)
                firstTimeout()
                assert(Addon.playedPending and not played.enabled, "old timeout cannot cancel newer request")
                -- Receiving TIME_PLAYED_MSG refreshes UI & active tooltip immediately
                Addon.Dispatch(nil, "TIME_PLAYED_MSG", 5000, 1200)
                assert(Addon.playedInfo and Addon.playedInfo.total == 5000 and not Addon.playedPending)
                assert(#GameTooltip.lines == 2 and GameTooltip.lines[2]:find("/played", 1, true))
                played.scripts.OnLeave(played)
            end)
            -- Inline failure keeps existing report intact and shows inline error in the rail
            local priorText = frame.edit.text
            WithGlobals({ RequestTimePlayed = false }, function()
                click(played)
                assert(Addon.ui.kind == "report" and frame.edit.text == priorText)
                assert(Addon.ui.qcPlayed.sub.text == Addon:L("rail.played_unavailable"))
                -- Slash /fce played still shows help fallback message
                Addon:HandleSlash("played")
                assert(Addon.ui.kind == "help" and frame.edit.text:find("/played", 1, true))
            end)
        end)
        Addon.playedRequest, Addon.playedInfo = request, savedPlayed
        Addon.playedPending, Addon.playedError = nil, nil
        assert(ok, err)
    end)
end

Tests["ui.quick_capture_legacy_professions_combat_lock_and_selection_protection"] = function()
    withUI(nil, function()
        local combat = false
        local legacyCalls, openSkillLine, bookCalls, filteredCount = 0, nil, 0, 0
        WithGlobals({
            InCombatLockdown = function() return combat end,
            ToggleLegacyChallenges = function() legacyCalls = legacyCalls + 1 end,
            GetNumFilteredAchievements = function() return filteredCount end,
            OpenProfessionUIToSkillLine = function(id) openSkillLine = id end,
            ToggleProfessionsBook = function() bookCalls = bookCalls + 1 end,
            GetProfessions = function() return 1, 2 end,
            GetProfessionInfo = function(idx)
                if idx == 1 then return "Alchemy", nil, 300, 300, 1, 0, 171 end
                if idx == 2 then return "Cooking", nil, 300, 300, 1, 1, 185 end
            end,
            Enum = { SpellBookSpellBank = { Player = 0 } },
            C_SpellBook = { GetSpellBookItemInfo = function(slot) return { spellID = 100 + slot } end },
            C_TradeSkillUI = { CanTradeSkillShowCraftingUI = function() return true end },
        }, function()
            local frame = Addon:ShowWindow("result")
            local ui = Addon.ui
            assert(ui.qcLegacy.sub.text == "Not captured")
            assert(ui.qcProfRows[1]:IsShown() and ui.qcProfRows[1].name.text == "Alchemy")
            assert(ui.qcProfRows[2]:IsShown() and ui.qcProfRows[2].name.text == "Cooking")

            -- Clicking Legacy and Profession buttons opens Blizzard UI and marks waiting
            click(ui.qcLegacy.btn)
            assert(legacyCalls == 1 and ui.qcLegacy.sub.text == "Waiting...")
            click(ui.qcProfRows[1].btn)
            assert(openSkillLine == 171 and ui.qcProfRows[1].sub.text == "Waiting...")

            -- While user is actively selecting text, live capture events protect selection!
            click(ui.select)
            assert(ui.isSelected and frame.edit.focused)
            local beforeReport = Addon.lastReport
            filteredCount = 42
            Addon.Dispatch(nil, "ACHIEVEMENT_SEARCH_UPDATED")
            assert(ui.qcLegacy.sub.text == "Captured")
            assert(Addon.lastReport == beforeReport, "selection must not be overwritten")
            assert(ui.pendingRefresh and ui.applyUpdateBtn:IsShown())

            -- Clicking Update Report applies the new capture
            click(ui.applyUpdateBtn)
            assert(Addon.lastReport ~= beforeReport and not ui.pendingRefresh and not ui.applyUpdateBtn:IsShown())

            -- Entering combat disables Blizzard panel buttons while keeping /played active
            combat = true
            Addon.Dispatch(nil, "PLAYER_REGEN_DISABLED")
            assert(ui.combatBanner:IsShown())
            assert(not ui.qcLegacy.btn.enabled and not ui.qcProfRows[1].btn.enabled and ui.qcPlayed.btn.enabled)
            click(ui.qcLegacy.btn)
            assert(legacyCalls == 1, "legacy button blocked in combat")

            -- Leaving combat re-enables panel buttons
            combat = false
            Addon.Dispatch(nil, "PLAYER_REGEN_ENABLED")
            assert(not ui.combatBanner:IsShown() and ui.qcLegacy.btn.enabled and ui.qcProfRows[1].btn.enabled)
            assert(bookCalls == 0)

            -- Instant preset switcher in Side Rail rebuilds report immediately
            local prevReport = Addon.lastReport
            click(ui.railPresetButtons.compact)
            assert(Addon:GetPreset() == "standard" and Addon.lastReport ~= prevReport)
            assert(Addon.lastReport.options.choice == "compact" and Addon.lastReport.options.previewPreset == "compact")
            assert(ui.updated.text:find("Compact", 1, true))
        end)
    end)
end

Tests["ui.narrow_breakpoint_stacks_rail_and_uses_two_row_header_and_sections"] = function()
    withUI({ screenWidth = 1200 }, function()
        Addon.db.window = { width = 620, height = 500 }
        local frame = Addon:ShowWindow("result")
        local ui = Addon.ui
        assert(frame:GetWidth() == 620)
        assert(ui.tabDivider:IsShown(), "narrow window uses 2-row header")
        assert(ui.railPanel:IsShown() and ui.railPanel.points[1][1] == "TOPLEFT")
        assert(ui.footerStatus.wordWrap and ui.footer:GetHeight() > 50)
        click(ui.sectionsTab)
        assert(not ui.statusHeading:IsShown(), "narrow Sections hides inline status column heading")
        assert(ui.rows.character.line:GetHeight() == 54, "narrow Sections uses 2-line rows")
        -- Resize to wide (>= 1000) restores single-row header and 2-column studio rail
        frame:SetSize(1060, 620)
        frame.scripts.OnSizeChanged(frame)
        assert(not ui.tabDivider:IsShown())
        assert(ui.statusHeading:IsShown() and ui.rows.character.line:GetHeight() == 36)
        click(ui.resultTab)
        assert(ui.railPanel.points[1][1] == "TOPRIGHT")
    end)
end

Tests["ui.closed_window_and_other_tab_captures_refresh_on_return_to_results"] = function()
    withUI(nil, function()
        local savedPlayed = Addon.playedInfo
        Addon.playedInfo = nil
        local ok, err = pcall(function()
            local frame = Addon:ShowWindow("result")
            local firstReport = Addon.lastReport
            assert(firstReport and not frame.edit.text:find("7200 seconds", 1, true))

            -- Close window, receive capture event while closed -> no wasted collect, marked dirty
            frame:Hide()
            Addon.Dispatch(nil, "TIME_PLAYED_MSG", 7200, 1800)
            assert(Addon.lastReport == firstReport and Addon.captureDirty == true)

            -- Reopening Results auto-refreshes with the newly captured data
            Addon:ShowWindow("result")
            local secondReport = Addon.lastReport
            assert(secondReport ~= firstReport and not Addon.captureDirty)
            assert(frame.edit.text:find("7200 seconds", 1, true), "reopen report includes played time")

            -- Switch to Sections tab, receive another capture event -> refreshes on returning to Results
            click(Addon.ui.sectionsTab)
            Addon.Dispatch(nil, "TIME_PLAYED_MSG", 9000, 2000)
            assert(Addon.lastReport == secondReport and Addon.captureDirty == true)
            click(Addon.ui.resultTab)
            assert(Addon.lastReport ~= secondReport and not Addon.captureDirty)
            assert(frame.edit.text:find("9000 seconds", 1, true))
        end)
        Addon.playedInfo = savedPlayed
        assert(ok, err)
    end)
end

Tests["ui.narrow_window_uses_compact_dates_and_single_line_statuses"] = function()
    withUI(nil, function()
        WithGlobals({ GetServerTime = function() return 123 end, date = function(format, epoch)
            assert(format == "%Y-%m-%d %H:%M:%S" and epoch == 123)
            return "2026-12-02 09:00:00"
        end }, function()
            Addon.db.window = { width = 610 }
            Addon.lastReport = { startedAt = { status = "ok", values = { n = 1, 123 } }, sections = {} }
            local frame = Addon:ShowWindow()
            local ui = Addon.ui
            assert(frame.width == 610 and ui.updated.wordWrap == false and ui.updated.maxLines == 1)
            assert(ui.updated.text == "Preset: Standard - 21/21", ui.updated.text)
            assert(ui.resultTime.text == "(2026-12-02 09:00:00)", ui.resultTime.text)
            assert(Addon:Date(123) == "2026-12-02 09:00:00 (client local)")
            assert(Addon:UIDate(nil) == "Unknown time")
            assert(Addon:UIDate(456) == "Unknown time")
            assert(ui.empty.points[1][1] == "TOPLEFT" and ui.empty.points[2][1] == "TOPRIGHT")
            click(ui.sectionsTab)
            assert(ui.rows.planning.labelWidget.wordWrap == false and ui.rows.planning.labelWidget.maxLines == 1)
            assert(ui.rows.planning.status.wordWrap == false and ui.rows.planning.status.maxLines == 1)
        end)
    end)
end

Tests["ui.slash_help_and_aliases"] = function()
    withUI(nil, function()
        local slash = SlashCmdList.FOREVERCHARACTEREXPORT
        assert(SLASH_FOREVERCHARACTEREXPORT2 == "/charexport")
        slash("  HeLp  ")
        local help = Addon.window.edit.text
        for _, command in ipairs({ "/fce export", "/fce help", "/fce played", "/fce diag", "/fce last",
            "/fce button", "/fce hide", "/charexport", "/fce all", "/fce window", "/fce toggle" }) do
            assert(help:find(command, 1, true), command)
        end
        assert(Addon.lastReport == nil and not Addon.window.edit.focused)
        slash("window")
        assert(not Addon.window:IsShown())
        slash("toggle")
        assert(Addon.window:IsShown() and Addon.lastReport and Addon.ui.kind == "report")
        assert(Addon.window.edit.text ~= help and not Addon.ui.messageKey)
        slash("all")
        assert(Addon.window:IsShown() and Addon.lastReport and Addon.lastMode == "report")
        assert(Addon.window.edit.focused and Addon.window.edit.highlighted)
    end)
end

Tests["ui.slash_played_requests_on_demand_without_opening_the_window"] = function()
    withUI(nil, function()
        local slash = SlashCmdList.FOREVERCHARACTEREXPORT
        local calls, previousRequest = 0, Addon.playedRequest
        local ok, err = pcall(function()
            WithGlobals({ print = function() error("addon should not print to chat") end,
                RequestTimePlayed = function(...)
                    assert(select("#", ...) == 0, "RequestTimePlayed takes no arguments")
                    calls = calls + 1
                end }, function()
                slash("played")
                slash("played")
                assert(calls == 2 and not Addon.window and not Addon.lastReport)
                assert(Addon.playedRequest == "requested via /fce played")
            end)
            WithGlobals({ RequestTimePlayed = false }, function()
                slash("played")
                assert(Addon.window:IsShown() and Addon.window.edit.text:find("/played", 1, true))
                assert(Addon.lastReport == nil)
            end)
        end)
        Addon.playedRequest = previousRequest
        if not ok then error(err, 0) end
    end)
end

Tests["ui.custom_workflow_previews_and_last_never_mutate_either_scope"] = function()
    withUI(nil, function()
        Addon:ShowWindow("sections")
        local ui = Addon.ui
        click(ui.rows.bags.detailFullBtn)
        ui.rows.bank.toggle:SetChecked(false)
        click(ui.rows.bank.toggle)
        local n = 0
        while Addon:GetAccountSectionOptions("professions").maxRecipes ~= 50 and n < 10 do
            click(ui.rows.professions.count)
            n = n + 1
        end
        assert(Addon:GetAccountSectionOptions("professions").maxRecipes == 50)
        click(ui.presetButtons.standard) -- keep, but do not activate, account Custom
        assert(ui.presetButtons.custom.enabled and ui.syncBtn.text == Addon:L("btn.clear_custom"))
        click(ui.scopeButtons.character)
        ui.rows.pet.toggle:SetChecked(false)
        click(ui.rows.pet.toggle)
        click(ui.presetButtons.full) -- separate saved character Custom
        local acc, char = Addon.accountDB, Addon.db
        local accOverrides, charOverrides, accCustom, charCustom = acc.overrides, char.overrides, acc.custom, char.custom
        click(ui.resultTab)
        for _, choice in ipairs({ "compact", "standard", "full", "custom" }) do
            click(ui.railPresetButtons[choice])
            local report = Addon.lastReport
            assert(report.options.choice == choice and report.options.previewPreset == choice)
            assert(acc.preset == "standard" and char.preset == "full")
            assert(acc.custom == accCustom and char.custom == charCustom)
            assert(acc.overrides == accOverrides and char.overrides == charOverrides)
            Addon:HandleSlash("last")
            assert(Addon.lastReport == report and ui.kind == "last")
        end
        local opts = Addon.lastReport.options.sections
        assert(opts.bags.detail == "full" and not opts.bank.enabled and opts.professions.maxRecipes == 50)
        assert(not opts.pet.enabled)
        click(ui.refreshBtn)
        assert(Addon.lastReport.options.choice == "custom" and not Addon.lastReport.options.sections.bank.enabled)
        click(ui.sectionsTab)
        click(ui.presetButtons.custom)
        assert(not Addon:GetSectionOptions("pet").enabled and Addon:GetPresetChoice("account") == "standard")
        click(ui.scopeButtons.account)
        click(ui.presetButtons.custom)
        assert(Addon:GetSectionOptions("bags").detail == "full" and not Addon:GetSectionOptions("bank").enabled)
        assert(Addon:GetSectionOptions("professions").maxRecipes == 50 and not Addon:GetSectionOptions("pet").enabled)
    end)
end

Tests["ui.async_events_leave_scrolled_reports_and_selected_diagnostics_untouched"] = function()
    withUI(nil, function()
        local timers = {}
        WithGlobals({ C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end } }, function()
            local frame = Addon:ShowWindow("result")
            local ui, report = Addon.ui, Addon.lastReport
            ui.scroll:SetVerticalScroll(123)
            local text = frame.edit.text
            -- Not every interaction or search is captured data.
            Addon.Dispatch(nil, "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 999999)
            Addon.Dispatch(nil, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 999999)
            Addon.Dispatch(nil, "ACHIEVEMENT_SEARCH_UPDATED")
            assert(not ui.pendingRefresh and not Addon.captureDirty and #timers == 0)
            Addon:OnBankCaptureChanged()
            Addon:OnBankCaptureChanged()
            assert(ui.pendingRefresh and ui.applyUpdateBtn:IsShown() and #timers == 1)
            timers[1]()
            assert(Addon.lastReport == report and frame.edit.text == text and ui.scroll:GetVerticalScroll() == 123)
            click(ui.railPresetButtons.compact)
            assert(not Addon.lastReport.options.sections.bank.enabled and not ui.pendingRefresh)
            Addon:OnBankCaptureChanged()
            assert(not ui.pendingRefresh and not Addon.captureDirty, "disabled sections do not invalidate preview")
            Addon:HandleSlash("diag")
            report, text = Addon.lastReport, frame.edit.text
            ui.scroll:SetVerticalScroll(75)
            for i = 2, #timers do timers[i]() end -- older rail refreshes may run after an explicit mode switch
            assert(ui.kind == "diag" and Addon.lastReport == report and frame.edit.text == text)
            assert(ui.edit.focused and ui.scroll:GetVerticalScroll() == 75)
            click(ui.prefsTab)
            click(ui.diagModeBtns.full)
            ui.diagScroll:SetVerticalScroll(39)
            click(ui.diagSelectBtn)
            local diag = ui.diagEdit.text
            Addon:OnBankCaptureChanged()
            assert(ui.diagEdit.focused and ui.diagEdit.highlighted and ui.diagEdit.text == diag)
            assert(ui.diagScroll:GetVerticalScroll() == 39)
            Addon:RefreshSettingsUI()
            assert(ui.diagEdit.text == diag and ui.diagScroll:GetVerticalScroll() == 39)
        end)
    end)
end

Tests["ui.already_open_filtered_legacy_zero_matches_never_changes_the_blizzard_query"] = function()
    withUI(nil, function()
        local toggles, writes = 0, 0
        WithGlobals({
            LegacySystemFrame = { IsShown = function() return true end, currentPage = 2,
                ChallengesPage = { CategoryList = { SearchBox = { HasText = function() return true end } } } },
            ToggleLegacyChallenges = function() toggles = toggles + 1 end,
            GetNumFilteredAchievements = function() return 0 end,
            SetAchievementSearchString = function() writes = writes + 1 end,
        }, function()
            Addon:ShowWindow("result")
            local ui = Addon.ui
            assert(ui.qcLegacy.sub.text == Addon:L("rail.legacy_filtered"))
            click(ui.qcLegacy.btn)
            assert(toggles == 0 and writes == 0 and not ui.capturePending.legacy)
            assert(ui.qcLegacy.sub.text == Addon:L("rail.legacy_filtered"))
        end)
    end)
end

Tests["ui.gear_only_preview_does_not_prompt_or_probe_unrelated_captures"] = function()
    withUI({ screenWidth = 600 }, function()
        local legacyCalls, profCalls = 0, 0
        WithGlobals({
            InCombatLockdown = function() return true end,
            GetNumFilteredAchievements = function() legacyCalls = legacyCalls + 1; return 0 end,
            GetProfessions = function() profCalls = profCalls + 1 end,
        }, function()
            Addon:ShowWindow("sections")
            local ui = Addon.ui
            click(ui.masterCheck)
            ui.rows.equipment.toggle:SetChecked(true)
            click(ui.rows.equipment.toggle)
            click(ui.presetButtons.standard) -- keep the gear-only Custom but current settings enable everything
            click(ui.resultTab)
            assert(ui.qcLegacy:IsShown() and ui.qcProfRows[1]:IsShown() and ui.qcPlayed:IsShown())
            assert(ui.worldBank:IsShown() and ui.worldFlight:IsShown() and ui.combatBanner:IsShown())
            local fullHeight, lastLegacy, lastProf = ui.railBody:GetHeight(), legacyCalls, profCalls
            click(ui.railPresetButtons.custom)
            assert(not ui.qcLegacy:IsShown() and not ui.qcProfRows[1]:IsShown() and not ui.qcPlayed:IsShown())
            assert(not ui.worldBank:IsShown() and not ui.worldFlight:IsShown() and not ui.combatBanner:IsShown())
            assert(not ui.qcHeading:IsShown() and not ui.worldHeading:IsShown())
            assert(ui.railBody:GetHeight() < fullHeight)
            assert(ui.scopeHeading.points[1][3] == 0, "the preview controls start at the top without empty groups")
            assert(ui.railScopeCount.text == Addon:L("ui.sections_count", 1, 21))
            assert(legacyCalls == lastLegacy and profCalls == lastProf)
            Addon:HandleSlash("last")
            assert(ui.kind == "last" and not ui.worldBank:IsShown() and not ui.qcLegacy:IsShown())
            assert(legacyCalls == lastLegacy and profCalls == lastProf)
            click(ui.railPresetButtons.standard)
            assert(ui.qcLegacy:IsShown() and ui.qcPlayed:IsShown() and ui.worldFlight:IsShown())
        end)
    end)
end

Tests["ui.refresh_keeps_showing_diagnostics"] = function()
    withUI(nil, function()
        Addon:HandleSlash("diag")
        local ui, first = Addon.ui, Addon.lastReport
        assert(ui.kind == "diag")
        local opening = ui.rawText:sub(1, 20)
        click(ui.refreshBtn)
        assert(ui.kind == "diag" and Addon.lastMode == "diag" and Addon.lastReport ~= first)
        assert(ui.rawText:sub(1, 20) == opening)
        Addon:HandleSlash("last")
        assert(ui.kind == "last_diag")
        click(ui.refreshBtn)
        assert(ui.kind == "diag")
        Addon:HandleSlash("export")
        click(ui.refreshBtn)
        assert(ui.kind == "report" and Addon.lastMode == "report")
    end)
end

Tests["ui.quick_capture_does_not_wait_forever"] = function()
    withUI(nil, function()
        local timers = {}
        WithGlobals({
            C_Timer = { After = function(delay, fn) timers[delay] = fn end },
            ToggleLegacyChallenges = function() end,
            GetNumFilteredAchievements = function() return 0 end,
            OpenProfessionUIToSkillLine = function() end, -- already selected: Blizzard sends no event
            GetProfessions = function() return 1 end,
            GetProfessionInfo = function() return "Alchemy", nil, 300, 300, 1, 0, 171 end,
            Enum = { SpellBookSpellBank = { Player = 0 } },
            C_SpellBook = { GetSpellBookItemInfo = function() return { spellID = 101 } end },
            C_TradeSkillUI = { CanTradeSkillShowCraftingUI = function() return true end },
        }, function()
            Addon:ShowWindow("result")
            local ui = Addon.ui
            for _, row in ipairs({ ui.qcLegacy, ui.qcProfRows[1] }) do
                click(row.btn)
                assert(row.sub.text == "Waiting...")
                local older = timers[10]
                click(row.btn)
                older()
                assert(row.sub.text == "Waiting...", "an older timeout cannot end a newer request")
                timers[10]()
                assert(row.sub.text == "Not captured", row.sub.text)
            end
            assert(next(ui.capturePending) == nil)
        end)
    end)
end

Tests["ui.messages_are_not_described_as_a_snapshot"] = function()
    withUI(nil, function()
        Addon:HandleSlash("last") -- nothing collected yet
        local footer = Addon.ui.footerStatus
        assert(footer.text == Addon:L("title.last") and footer.text ~= Addon:L("footer.last_snapshot"))
        assert(Addon.ui.rawText:find(Addon:L("btn.refresh"), 1, true), "the hint names a button that exists")
        Addon:HandleSlash("help")
        assert(footer.text == Addon:L("title.help"))
        Addon:HandleSlash("export")
        Addon:HandleSlash("last")
        Addon.ui.edit:ClearFocus()
        assert(footer.text == Addon:L("footer.last_snapshot"), footer.text)
    end)
end

Tests["ui.closing_the_crafting_window_does_not_flag_new_data"] = function()
    withUI(nil, function()
        local window = Addon.tradeSkillWindow
        Addon:ShowWindow("result")
        local ui = Addon.ui
        ui.capturePending["prof:171"] = true
        Addon.Dispatch(nil, "TRADE_SKILL_CLOSE")
        assert(not ui.pendingRefresh and not Addon.captureDirty and ui.capturePending["prof:171"] == nil)
        Addon.tradeSkillWindow = { open = true }
        Addon.Dispatch(nil, "TRADE_SKILL_LIST_UPDATE")
        Addon.tradeSkillWindow = window
        assert(ui.pendingRefresh, "an update while it is open does")
    end)
end

Tests["ui.launcher_survives_a_damaged_saved_angle"] = function()
    for _, angle in ipairs({ "left", false, 0 / 0, 90 }) do
        withUI({ db = { schema = 2, snapshots = {}, minimap = { angle = angle }, window = {}, ui = {} } }, function()
            Addon:CreateLauncher()
            local point = Addon.launcher.points[1]
            local expected = math.rad(angle == 90 and 90 or 215)
            local radius = Minimap:GetWidth() / 2 + 5
            assert(math.abs(point[4] - math.cos(expected) * radius) < 0.001)
        end)
    end
end
