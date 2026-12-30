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
    ["addon.title"] = "Forever Character Export",
    ["addon.version"] = "v%s",
    ["binding.toggle_window"] = "Toggle Export Window",
    ["binding.export_now"] = "Export Now",

    ["tab.result"] = "Result",
    ["tab.sections"] = "Sections",
    ["tab.prefs"] = "Preferences",
    ["btn.close"] = "X",
    ["btn.export"] = "Export",
    ["btn.select"] = "Select Text (Ctrl+C)",
    ["btn.side_rail"] = "Side Rail",
    ["btn.refresh"] = "Refresh",
    ["btn.apply_update"] = "Update Report",
    ["btn.open"] = "Open",
    ["btn.request"] = "Request",
    ["btn.select_diag"] = "Select Text",
    ["btn.kind_report"] = "Report",
    ["btn.kind_diag"] = "Raw Diagnostics",
    ["btn.last"] = "Last Snapshot",
    ["btn.played"] = "Refresh /played",
    ["btn.summary"] = "Summary",
    ["btn.full"] = "Full",
    ["btn.reagents"] = "+Reagents",
    ["btn.recipe_count"] = "%d",
    ["btn.sync_char"] = "Sync to Account (%d)",
    ["btn.synced_char"] = "Synced with Account",
    ["btn.reset_acc"] = "Reset to Preset (%d)",
    ["btn.using_preset"] = "Using Preset Defaults",
    ["btn.hide_launcher"] = "Hide Minimap Button",
    ["btn.show_launcher"] = "Show Minimap Button",
    ["btn.reset_window"] = "Reset Window Position & Size",
    ["btn.open_window"] = "Open Window",
    ["btn.open_sections"] = "Open Sections",

    ["settings_scope.account"] = "Account Defaults",
    ["settings_scope.character"] = "This Character",
    ["settings_scope.character_count"] = "This Character (%d)",
    ["preset.compact"] = "Compact",
    ["preset.standard"] = "Standard",
    ["preset.full"] = "Full",
    ["filter.relevant"] = "Relevant",
    ["filter.all"] = "All",

    ["group.core"] = "Core & Storage",
    ["group.prog"] = "Progression & Legacy",
    ["group.combat"] = "Spells & Combat",
    ["group.other"] = "Travel, Professions & Misc",

    ["scope.summary"] = "Summary detail",
    ["scope.filtered"] = "Relevant Legacy categories",
    ["scope.trimmed"] = "Trimmed at a limit",
    ["scope.label"] = "Scope: %s",

    ["title.report"] = "Character Report",
    ["title.diag"] = "Raw Diagnostics",
    ["title.last"] = "Last Snapshot (Earlier)",
    ["title.last_diag"] = "Raw Diagnostics (Earlier Snapshot)",
    ["title.help"] = "Help",

    ["sum.ok"] = "OK %d",
    ["sum.stale"] = "Saved %d",
    ["sum.action"] = "Window needed %d",
    ["sum.warn"] = "Partial %d",
    ["sum.error"] = "Errors %d",

    ["prefs.lang_title"] = "UI Language",
    ["prefs.lang_sub"] = "Applies immediately (exported report stays in English)",
    ["prefs.minimap_title"] = "Minimap Button & Window",
    ["prefs.minimap_click_row"] = "Minimap Left-Click",
    ["prefs.minimap_click_desc"] = "Choose whether left-clicking opens the window or exports immediately.",
    ["prefs.minimap_show_row"] = "Minimap Button Visibility",
    ["prefs.minimap_desc"] = "Even if the minimap button is hidden, you can open the window via the AddOn"
        .. " Compartment, Keybindings (Esc -> Keybindings), or /fce.",
    ["prefs.reset_window_row"] = "Window Position & Size",
    ["prefs.reset_window_desc"] = "Restore the default window size (920x600) centered on screen.",
    ["prefs.autosave_title"] = "Account Export",
    ["prefs.autosave_row"] = "Save on Logout or Reload",
    ["prefs.autosave_desc"] = "Before sharing: the account file contains each saved character's GUID, name, realm "
        .. "and Full report, even sections switched off. Turning this off keeps existing reports.",
    ["prefs.autosave_status"] = "Saved characters: %d / Latest capture (local time): %s",
    ["prefs.autosave_empty"] = "Saved characters: 0. No reports yet.",
    ["prefs.autosave_unreadable"] = "Some account report data could not be read.",
    ["prefs.autosave_file"] = "Account file (relative to your WoW Forever folder):\n%s",
    ["prefs.autosave_on"] = "On",
    ["prefs.autosave_off"] = "Off",
    ["prefs.diag_title"] = "Support & Diagnostics (Raw Diagnostics)",
    ["prefs.diag_sub"] = "Debug dump for bug reports (summary, per-section, or full raw data).",
    ["diag.mode_summary"] = "Summary",
    ["diag.mode_section"] = "Section",
    ["diag.mode_full"] = "Full Raw",
    ["diag.section_pick"] = "Section: %s",
    ["diag.no_report"] = "Open Results first to build a report before viewing diagnostics.",
    ["native.desc"] = "Export your character's gear, bags, quests, talents, spells, and more as readable text."
        .. " Open the main window or manage collection sections below.",

    ["locale.auto"] = "Use Game Language",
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
    ["section.bosskills"] = "Boss Kills",
    ["section.legacy"] = "Legacy",
    ["section.classstate"] = "Class State",
    ["section.combatdetails"] = "Combat Details",
    ["section.professions"] = "Professions",
    ["section.spelldetails"] = "Spell Details",
    ["section.planning"] = "Planning (Trainer/CD/PvP)",

    ["detail_tip.title"] = "%s - Summary / %s",
    ["detail_tip.legacy_filter_title"] = "Legacy Challenge Filter",
    ["detail_tip.equipment.summary"] = "Item basics (ilvl, durability), stats, enchants, gems & use/equip effects",
    ["detail_tip.equipment.full"] = "Summary + all plain tooltip lines (armor, weapon damage, sets) & raw item strings",
    ["detail_tip.bags.summary"] = "Total slot counts and aggregated item list by name",
    ["detail_tip.bags.full"] = "Per-bag, per-slot item breakdown including empty slot indices",
    ["detail_tip.bank.summary"] = "Total bank slots and aggregated item list by name",
    ["detail_tip.bank.full"] = "Per-tab, per-slot item breakdown including empty slot indices",
    ["detail_tip.quests.summary"] = "Active quests and completed quest count only",
    ["detail_tip.quests.full"] = "Summary + full list of completed quest IDs & titles",
    ["detail_tip.skills.summary"] = "Top-level skill rows only",
    ["detail_tip.skills.full"] = "Summary + nested profession child skill rows",
    ["detail_tip.bosskills.summary"] = "Distinct bosses defeated and total recorded kills",
    ["detail_tip.bosskills.full"] = "Includes recorded kills for each boss",
    ["detail_tip.legacy.summary"] = "Reward track, trees & up to 80 challenges without descriptions",
    ["detail_tip.legacy.full"] = "Up to 400 challenges including full challenge descriptions",
    ["detail_tip.legacy.relevant"] = "Hides confirmed unstarted challenges; keeps entries whose progress is unknown"
        .. ".",
    ["detail_tip.legacy.all"] = "Includes unstarted challenges as well",
    ["detail_tip.spelldetails.summary"] = "Up to 10 spells (active first), 1-line specs without descriptions",
    ["detail_tip.spelldetails.full"] = "Up to 250 spells with full spell descriptions",
    ["detail_tip.planning.summary"] = "Trainer, cooldowns, PvP cap & learned flyout spells only",
    ["detail_tip.planning.full"] = "Summary + unlearned spell slots inside flyouts",
    ["detail_tip.professions.summary"] = "Saved recipes + open window names, craftable counts & cooldowns",
    ["detail_tip.professions.full"] = "Summary + required reagents, shortages & crafting requirements",

    ["status.ok"] = "OK",
    ["status.off"] = "Off",
    ["status.off_next"] = "Off (next)",
    ["status.on_next"] = "On (next)",
    ["status.missing"] = "No status",
    ["status.pending"] = "Not yet collected",
    ["status.error"] = "Collection error",
    ["status.unsupported"] = "Unsupported",
    ["status.restricted"] = "Game read restrictions",
    ["status.not_collected"] = "Not collected",
    ["status.empty"] = "Empty",
    ["status.open_window"] = "Open Window",
    ["status.partial.error"] = "Partial collection error",
    ["status.partial.unsupported"] = "Partially unsupported",
    ["status.partial.restricted"] = "Partial game read restrictions",
    ["status.partial.not_collected"] = "Partially collected",
    ["status.with_issue"] = "%s - %s",
    ["status.bank_live"] = "Collected live",
    ["status.bank_bad_snapshot"] = "Invalid bank snapshot",
    ["status.bank_snapshot"] = "Saved (%s)",
    ["status.bank_no_tabs"] = "No readable bank tabs",
    ["status.bank_tabs_unread"] = "Bank tabs unread",
    ["status.bank_save_incomplete"] = "Bank save incomplete",
    ["status.bank_missing"] = "Bank not collected",
    ["status.flight_bad_snapshot"] = "Invalid flight path snapshot",
    ["status.flight_snapshot"] = "Saved (%s)",
    ["status.flight_missing"] = "Flight paths not collected",
    ["status.recipe_save_error"] = "Recipe save error",
    ["status.recipe_snapshot"] = "Saved (%s)",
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
    ["age.seconds"] = "%ds",
    ["age.minutes"] = "%dm",
    ["age.hours"] = "%dh",
    ["age.days"] = "%dd",
    ["age.range"] = "%s-%s",

    ["action.bank"] = "Open the bank and export again.",
    ["action.flight"] = "Open a flight master's map and export again.",
    ["action.legacy"] = "Open Legacy Challenges if needed, check the search filter and export again when results "
        .. "appear.",
    ["action.recipe_open"] = "Open the crafting window for %s and export again.",
    ["action.recipe_filter"] = "Clear the crafting filters for %s and export again.",
    ["action.combined"] = "%s %s",

    ["reason.bank_snapshot"] = "Bank window is closed; using a saved snapshot."
        .. " Open your bank and export again to refresh.",
    ["reason.bank_snapshot_unread"] = "The current read could not retrieve any bank bags; using a saved snapshot.",
    ["reason.flight_snapshot"] = "Using saved flight path snapshots. Capture times may differ by map.",
    ["reason.legacy_open_window"] = "Blizzard returned no challenge results. The list may be filtered or still "
        .. "loading.",
    ["reason.legacy_locked"] = "Legacy is locked at renown level 0; challenge search results"
        .. " are unavailable until unlocked.",
    ["reason.recipe_snapshot"] = "Crafting window is closed; using saved learned recipes."
        .. " Open a profession window to include live reagents and craftable counts.",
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

    ["tooltip.header"] = "Drag to move - Double-click to reset size & position",
    ["tooltip.close"] = "Close (Esc)",
    ["tooltip.resize"] = "Drag to resize",
    ["tooltip.side_rail"] = "Show or hide the Quick Capture and Export Scope side rail.",
    ["tooltip.select"] = "Select all report text so you can press Ctrl+C to copy it.",
    ["tooltip.refresh"] = "Collect fresh character data and rebuild the report.",
    ["tooltip.qc_legacy"] = "Open Legacy Challenges. Your search filter stays unchanged.",
    ["tooltip.qc_prof"] = "Open this profession's crafting window to capture recipes.",
    ["tooltip.summary_strip"] = "Click to inspect per-section status in Sections",
    ["tooltip.settings_scope_account"] = "Edit shared defaults for characters that inherit them.",
    ["tooltip.settings_scope_character"] = "Edit settings for this character. Sync clears character overrides.",
    ["tooltip.sync_char"] = "After confirmation, discard this character's Custom and follow Account Defaults.",
    ["tooltip.reset_acc"] = "After confirmation, discard this account's Custom and return to its base preset.",
    ["tooltip.preset_compact"] = "Core 8 sections only, all in Summary (shortest output).",
    ["tooltip.preset_standard"] = "All 22 sections, mostly Summary; up to 15 recipes with reagents; Relevant Legacy"
        .. ".",
    ["tooltip.preset_full"] = "All 22 sections in Full; all completed quests; 250 spell descriptions; 200 recipes.",
    ["tooltip.master_check"] = "Enable or disable all sections in the current scope.",
    ["tooltip.section_toggle"] = "Include or exclude this section in the next export.",
    ["tooltip.reset_one_title"] = "Reset this section",
    ["tooltip.reset_one_char"] = "Clear this character override and inherit Account Defaults.",
    ["tooltip.reset_one_acc"] = "Clear this account override and inherit the preset default.",
    ["tooltip.recipe_count_title"] = "Open Crafting Window Limit",
    ["tooltip.recipe_count"] = "Click to cycle maximum recipes shown per open crafting window"
        .. " (15 -> 50 -> 100 -> 200).",
    ["tooltip.raw"] = "Dump large amounts of raw Lua data. This may briefly freeze the client.",
    ["tooltip.last"] = "Reuse the last snapshot from this session without collecting again.",
    ["tooltip.played"] = "Request /played in chat so the next export can include your played time.",
    ["tooltip.played_ready"] = "Live /played time received for the next export.",
    ["tooltip.minimap_click"] = "Choose whether left-clicking the minimap or compartment opens the window"
        .. " or exports directly.",
    ["tooltip.minimap_visibility"] = "Reopen anytime with /fce or toggle the minimap button with /fce button.",
    ["tooltip.reset_window"] = "Restore the window position and size to defaults.",

    ["notice.title"] = "Actions to complete capture (%d)",
    ["notice.item"] = "- %s",
    ["slash.help"] = [[/fce - Toggle the window
/fce export - Export now (Ctrl+C to copy)
/fce help - Show command help
/fce played - Request played time (shows in chat and is included in the next export)
/fce diag - Export raw diagnostics
/fce last - Show the last snapshot from this session
/fce button - Toggle the minimap button
/fce hide - Close the window
/fce locale - Open the UI language settings
/fce locale auto - Follow the client language
/fce locale <code> - Set the UI language (for example, koKR)

Aliases: /charexport, /fce all (export), /fce window, /fce toggle]],
    ["slash.played_unavailable"] = "Could not request played time. Try /played.",
    ["slash.unknown"] = "Unknown command. Use /fce help for available commands.",

    ["minimap.click_window"] = "Left-click: Toggle Window",
    ["minimap.click_export"] = "Left-click: Export Now",
    ["minimap.left_window"] = "Left-click: Open or close the window",
    ["minimap.left_export"] = "Left-click: Export now (Ctrl+C to copy)",
    ["minimap.right_settings"] = "Right-click: Open sections",
    ["minimap.drag"] = "Drag: Move the button",

    ["rail.quick_capture"] = "Quick Capture",
    ["rail.combat_lock"] = "Blocked during combat",
    ["rail.legacy"] = "Legacy Challenges",
    ["rail.played"] = "/played",
    ["rail.captured"] = "Captured",
    ["rail.captured_val"] = "Captured (%s)",
    ["rail.done_mark"] = "Done",
    ["rail.waiting"] = "Waiting...",
    ["rail.not_captured"] = "Not captured",
    ["rail.optional"] = "Optional",
    ["rail.saved_age"] = "Saved (%s)",
    ["rail.clear_filter"] = "Clear crafting filters",
    ["rail.legacy_locked"] = "Locked (Renown 0)",
    ["rail.legacy_filtered"] = "Clear search filter",
    ["rail.played_unavailable"] = "Try /played in chat",
    ["rail.world_only"] = "World-Only (Passive)",
    ["rail.bank_open"] = "Bank: Open now (live)",
    ["rail.bank_saved"] = "Bank: Saved (%s)",
    ["rail.bank_missing"] = "Bank: Visit a Banker",
    ["rail.flight_saved"] = "Flight paths: last snapshot (%s)",
    ["rail.flight_missing"] = "Flight Paths: Visit a Flight Master",
    ["rail.export_scope"] = "Export Scope",
    ["rail.manage_sections"] = "Sections ->",
    ["footer.ready"] = "Ready - %s (%d/%d)",
    ["footer.new_data"] = "New capture available",
    ["footer.last_snapshot"] = "Earlier snapshot from this session",
    ["sections.timeline"] = "Status reflects last report - Setting changes apply to next report",

    ["ui.copy"] = "Ctrl+C to copy",
    ["ui.copied_hint"] = "Selected - press Ctrl+C to copy",
    ["ui.result_size"] = "%d lines   %d chars",
    ["ui.empty"] = "Preparing character report...",
    ["ui.sections_count"] = "Sections (%d/%d)",
    ["ui.recent_status"] = "Recent Status",
    ["ui.detail_heading"] = "Detail / Options",
    ["ui.preset_label"] = "Preset",
    ["ui.preset_tip_title"] = "Preset: %s",
    ["ui.meta_pill"] = "Preset: %s - %d/%d",
    ["ui.char_override_tag"] = " (Char Override)",
    ["ui.manage_sections"] = "Manage sections ->",
    ["ui.override_char"] = "Overridden for this character",
    ["ui.override_acc"] = "Customized from account preset",
    ["ui.unknown_time"] = "Unknown time",
    ["ui.no_snapshot"] = "No snapshot from this session. Click Refresh to collect one.",
    ["preset.custom"] = "Custom",
    ["tooltip.preset_custom"] = "Use the saved custom sections and their base preset.",
    ["tooltip.preview_preset"] = "On Results, this changes only the manual report, not your settings.",
    ["btn.confirm_reset"] = "Confirm reset",
    ["prefs.autosave_failed"] = "Latest failed capture (local time): %s. Earlier reports are retained.",
    ["status.legacy_no_results"] = "No search results",
    ["btn.clear_custom"] = "Clear saved custom",
})
