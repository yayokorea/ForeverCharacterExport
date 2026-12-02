local _, Addon = ...
-- luacheck: read globals GetLocale

Addon.locales = Addon.locales or {}
local REGIONAL_FALLBACK = { enGB = "enUS", esMX = "esES" }
Addon.localeChoices = {
    { "enUS", "English (US)" }, { "enGB", "English (UK)" }, { "koKR", "한국어" },
    { "zhCN", "简体中文" }, { "zhTW", "繁體中文" }, { "deDE", "Deutsch" },
    { "frFR", "Français" }, { "esES", "Español (España)" }, { "esMX", "Español (México)" },
    { "ptBR", "Português (Brasil)" }, { "ruRU", "Русский" }, { "itIT", "Italiano" },
}

local function supported(self, code)
    return type(code) == "string" and (self.locales[code] or REGIONAL_FALLBACK[code])
end

function Addon:RegisterLocale(code, translations)
    local locale = self.locales[code] or {}
    for key, value in pairs(translations) do locale[key] = value end
    self.locales[code] = locale
end

function Addon:GetActiveLocale()
    local code = self:GetLocalePreference()
    if supported(self, code) then return code end
    local client = type(GetLocale) == "function" and GetLocale()
    return supported(self, client) and client or "enUS"
end

function Addon:SetLocaleOverride(code)
    if code ~= nil and not supported(self, code) then return false end
    if not self:SetLocalePreference(code) then return false end
    if self.RefreshLocaleUI then self:RefreshLocaleUI() end
    return true
end

local function lookup(self, code, key)
    local locale = self.locales[code]
    return locale and locale[key]
end

local function format(template, ...)
    if select("#", ...) > 0 then
        local ok, formatted = pcall(string.format, template, ...)
        if ok then return formatted end
    end
    return template
end

function Addon:L(key, ...)
    local active = self:GetActiveLocale()
    local template = lookup(self, active, key) or lookup(self, REGIONAL_FALLBACK[active], key)
        or lookup(self, "enUS", key) or key
    return format(template, ...)
end

function Addon:LDefault(key, ...)
    return format(lookup(self, "enUS", key) or key, ...)
end

function Addon:GetLocaleKeys()
    local keys = {}
    for key in pairs(self.locales.enUS) do keys[#keys + 1] = key end
    table.sort(keys)
    return keys
end

Addon:RegisterLocale("enUS", {
    ["tooltip.preset_compact"] = "Apply core character sections and a bag summary to the selected scope."
        .. " You can enable other sections.",
    ["settings_scope.account"] = "Account defaults",
    ["settings_scope.character"] = "This character",
    ["tooltip.settings_scope_account"] = "Edit shared defaults for characters that inherit them.",
    ["tooltip.settings_scope_character"] = "Edit settings for this character. Inherit uses the account defaults.",
    ["preset.compact"] = "Compact",
    ["preset.standard"] = "Standard",
    ["preset.full"] = "Full",
    ["btn.inherit"] = "Inherit",
    ["filter.relevant"] = "Relevant",
    ["filter.all"] = "All",
    ["scope.summary"] = "Summary detail",
    ["scope.filtered"] = "Relevant Legacy categories",
    ["scope.trimmed"] = "Trimmed at a limit",
    ["scope.label"] = "Scope: %s",
    ["tooltip.preset"] = "Apply this preset to the selected scope.",
    ["tooltip.inherit"] = "Clear this section’s overrides in the selected scope.",
    ["tooltip.legacy_filter"] = "Choose relevant or all Legacy challenge categories.",
    ["addon.title"] = "Forever Character Export",
    ["addon.version"] = "v%s",
    ["btn.open_settings"] = "Open Export Settings",
    ["binding.toggle_window"] = "Toggle Export Window",
    ["binding.export_now"] = "Export Now",

    ["tab.result"] = "Results",
    ["tab.settings"] = "Settings",
    ["btn.close"] = "X",
    ["btn.export"] = "Export",
    ["btn.select"] = "Select Text",
    ["btn.all_off"] = "Disable All",
    ["btn.all_on"] = "Enable All",
    ["btn.summary"] = "Summary",
    ["btn.full"] = "Full",
    ["btn.reagents"] = "Reagents",
    ["btn.recipe_count"] = "%d",
    ["btn.raw"] = "Raw Diagnostics",
    ["btn.last"] = "Last Report",
    ["btn.played"] = "Played Time",
    ["btn.hide_launcher"] = "Hide Button",
    ["btn.show_launcher"] = "Show Button",

    ["title.report"] = "Export Results",
    ["title.diag"] = "Raw Diagnostics",
    ["title.last"] = "Last Report (Earlier Snapshot)",
    ["title.last_diag"] = "Raw Diagnostics (Earlier Snapshot)",
    ["title.help"] = "Help",

    ["locale.label"] = "UI Language: %s",
    ["locale.auto"] = "Client Language",
    ["tooltip.locale"] = "The addon UI language changes immediately. To change WoW's own language, change its"
        .. " text language in Battle.net and restart the game. Reports use English wording and names from the client.",
    ["slash.locale_invalid"] = "Unknown language code. Use /fce locale to see the available languages.",

    ["section.character"] = "Character",
    ["section.equipment"] = "Equipment",
    ["section.bags"] = "Bags",
    ["section.bank"] = "Bank",
    ["section.quests"] = "Quests",
    ["section.talents"] = "Talents",
    ["section.spells"] = "Spellbook",
    ["section.pet"] = "Pet",
    ["section.actionbars"] = "Action Bars",
    ["section.skills"] = "Skills",
    ["section.reputation"] = "Reputation",
    ["section.currency"] = "Currency / Honor",
    ["section.auras"] = "Buffs / Debuffs",
    ["section.flightpaths"] = "Flight Paths",
    ["section.addons"] = "AddOns",
    ["section.legacy"] = "Legacy",
    ["section.classstate"] = "Class State",
    ["section.combatdetails"] = "Combat Details",
    ["section.professions"] = "Professions",
    ["section.spelldetails"] = "Spell Details",
    ["section.planning"] = "Planning (Trainer/CD/PvP)",

    ["status.ok"] = "OK",
    ["status.off"] = "Off",
    ["status.off_next"] = "Off (next export)",
    ["status.on_next"] = "On (next export)",
    ["status.missing"] = "No status",
    ["status.pending"] = "Not yet collected",
    ["status.error"] = "Collection error",
    ["status.unsupported"] = "Unsupported",
    ["status.restricted"] = "Game read restrictions",
    ["status.not_collected"] = "Not collected",
    ["status.empty"] = "Empty",
    ["status.partial.error"] = "Partial collection error",
    ["status.partial.unsupported"] = "Partially unsupported",
    ["status.partial.restricted"] = "Partial game read restrictions",
    ["status.partial.not_collected"] = "Partially collected",
    ["status.with_issue"] = "%s - %s",
    ["status.bank_live"] = "Collected live",
    ["status.bank_bad_snapshot"] = "Invalid bank snapshot",
    ["status.bank_snapshot"] = "Bank snapshot (%s)",
    ["status.bank_no_tabs"] = "No readable bank tabs",
    ["status.bank_tabs_unread"] = "Bank tabs unread",
    ["status.bank_save_incomplete"] = "Bank save incomplete",
    ["status.bank_missing"] = "Bank not collected",
    ["status.flight_bad_snapshot"] = "Invalid flight path snapshot",
    ["status.flight_snapshot"] = "Flight path snapshot (%s)",
    ["status.flight_missing"] = "Flight paths not collected",
    ["status.recipe_save_error"] = "Recipe save error",
    ["status.recipe_snapshot"] = "Recipe snapshot (%s)",
    ["status.recipe_missing"] = "Recipes not collected",
    ["status.recipe_no_professions"] = "No crafting professions",
    ["status.recipe_no_snapshot"] = "No recipe snapshot",
    ["status.recipe_closed"] = "Crafting window closed",
    ["status.recipe_conflict"] = "Conflicting crafting window state",
    ["status.recipe_none_shown"] = "No recipes shown",
    ["status.health_power_restricted"] = "Current health and power restricted",
    ["status.health_restricted"] = "Current health restricted",
    ["status.power_restricted"] = "Current power restricted",
    ["status.played_snapshot"] = "Played time snapshot",
    ["status.played_missing"] = "Played time not collected (optional)",
    ["status.mana_primary_restricted"] = "Current mana restricted (primary power)",
    ["status.mana_restricted"] = "Current mana restricted",
    ["status.trainer_missing"] = "Trainer list not collected (optional)",
    ["status.spell_description_missing"] = "Some spell descriptions unavailable",

    ["age.unknown"] = "age unknown",
    ["age.seconds"] = "%ds ago",
    ["age.minutes"] = "%dm ago",
    ["age.hours"] = "%dh ago",
    ["age.days"] = "%dd ago",

    ["action.bank"] = "Open the bank and export again.",
    ["action.flight"] = "Open a flight master's map and export again.",
    ["action.recipe_open"] = "Open the crafting window for %s and export again.",
    ["action.recipe_filter"] = "Clear the crafting filters for %s and export again.",
    ["action.combined"] = "%s %s",

    ["reason.bank_snapshot"] = "The current read could not retrieve any bank bags.",
    ["reason.flight_snapshot"] = "Capture times may differ by map.",
    ["reason.recipe_no_saved_state"] = "This report has no saved learned recipe state.",
    ["reason.recipe_filtered"] = "The selected crafting window's filters apply.",
    ["reason.current_value_restricted"] = "The game restricted addon access to this value.",
    ["reason.played_snapshot"] = "Played time comes from a saved snapshot.",
    ["reason.played_request"] = "Request played time with /fce played or /played.",
    ["reason.mana_primary"] = "Mana is the same primary power shown in the character section.",
    ["reason.trainer_closed"] = "The trainer list is optional and can only be read while its window is open.",
    ["reason.spell_description_blank"] = "The API returned a blank description, which may stay blank.",
    ["reason.spell_description_missing"] = "The API did not return a description for the spell.",
    ["reason.combined"] = "%s %s",
    ["reason.status_and_reason"] = "%s. %s",

    ["tooltip.all_on"] = "Include all sections in the next export.",
    ["tooltip.all_off"] = "Exclude all sections from the next export.",
    ["tooltip.section_toggle"] = "Include or exclude this section in the next export.",
    ["tooltip.detail"] = "Switch between a summary and full details in the next export.",
    ["tooltip.profession_detail"] = "Switch between a recipe summary and a list that includes reagents.",
    ["tooltip.recipe_count"] = "Set the maximum recipes shown per open crafting window (15, 50, 100, or 200).",
    ["tooltip.raw"] = "Dump large amounts of raw Lua data. This may briefly freeze the client.",
    ["tooltip.last"] = "Reuse the last snapshot from this session without collecting again.",
    ["tooltip.played"] = "Request /played in chat so the next export can include your played time.",
    ["tooltip.minimap_click"] = "Choose whether left-clicking the minimap button opens the window or exports directly.",
    ["tooltip.minimap_visibility"] = "Reopen anytime with /fce or toggle the minimap button with /fce button.",

    ["notice.title"] = "Collection Actions (%d)",
    ["notice.item"] = "- %s",
    ["slash.help"] = [[/fce - Toggle the window
/fce export - Export now (Ctrl+C to copy)
/fce help - Show command help
/fce played - Request played time (shows in chat and is included in the next export)
/fce diag - Export raw diagnostics
/fce last - Show the last snapshot from this session
/fce button - Toggle the minimap button
/fce hide - Close the window
/fce locale - Open the UI language picker
/fce locale auto - Follow the client language
/fce locale <code> - Set the UI language (for example, koKR)

Aliases: /charexport, /fce all (export), /fce window, /fce toggle]],
    ["slash.played_unavailable"] = "Could not request played time. Try /played.",
    ["slash.unknown"] = "Unknown command. Use /fce help for available commands.",

    ["minimap.heading"] = "Minimap",
    ["minimap.click_window"] = "Left-click: Toggle Window",
    ["minimap.click_export"] = "Left-click: Export Now",
    ["minimap.left_window"] = "Left-click: Open or close the window",
    ["minimap.left_export"] = "Left-click: Export now (Ctrl+C to copy)",
    ["minimap.right_settings"] = "Right-click: Open settings",
    ["minimap.drag"] = "Drag: Move the button",

    ["ui.copy"] = "Copy  Ctrl+C",
    ["ui.result_size"] = "Lines: %d   Characters: %d",
    ["ui.empty"] = "Click Export to create a character report.",
    ["ui.sections"] = "Collection Sections",
    ["ui.recent_status"] = "Last Collection",
    ["ui.detail_heading"] = "Detail / Recipes",
    ["ui.report_tools"] = "Report Tools",
    ["ui.updated"] = "%s - Sections %d/%d",
    ["ui.unknown_time"] = "Unknown time",
    ["ui.status_more"] = "%s ...",
    ["ui.no_snapshot"] = "No snapshot from this session. Click Export to collect one.",
})
