# Architecture and Contracts

## Target and UI Reference Policy

- **Target:** WoW Forever 1.60.1 (`## Interface: 16001`).
- **Local reference:** `references/upstream-71619/` (`1.60.1.71619`), pinned to the [upstream `forever` commit](https://github.com/Gethe/wow-ui-source/commit/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac). The local manifest is `references/sources.json`, and new diagnostics record the commit in `uiSourceCommit`.
- **No guessed APIs:** Only call WoW APIs verified against `Blizzard_APIDocumentationGenerated/` or actual Camelot/Shared UI call sites under the current reference's `Interface/AddOns/`.
- **Historical citations:** Source comments retain the builds used for their original checks. Look up `references/upstream-71139/` in [build 71139](https://github.com/Gethe/wow-ui-source/tree/d9c22e32cb240afb82bb2ecefbb78ef935333f59) and older `references/upstream/` citations in [build 70790](https://github.com/Gethe/wow-ui-source/tree/eac30af597e5aaa43a60f6675ef5fdcea100375f).
- **Graceful degradation:** Retail-derived API declarations can still be absent at runtime in Forever; every collector reads through guarded probes so missing functions report `unsupported` rather than throwing Lua errors.

## Module Layout

`addon/ForeverCharacterExport/ForeverCharacterExport.toc` loads modules in order:

1. `Core.lua` — Registers collectors (`RegisterCollector`), guarded event dispatch (`On` under `pcall`), `ADDON_LOADED` version/DB initialization, `Addon.order` (22 sections), and `Collect()`.
2. `Locale.lua` + `Locales/*.lua` — Runtime UI localization (10 non-English locales + English fallback). Reports always use English headings and status labels while preserving game-supplied names as returned by the client.
3. `Compat.lua` — Guarded API invocation and deep-copy helpers (`Probe`, `ProbeFields`, `ProbeListField`, `Read`, `Val`, `Persist`, `Persisted`).
4. `Format.lua` — Plain-text report formatting, status tags (`Describe`), and API result tallies (`Tally`). `Clean` removes UI escapes (colors, links, textures, atlases) and resolves plural and particle grammar escapes. `ItemDetails.lua` uses the shared tooltip reader to collect item-specific detail for Bags and Bank.
5. `LogoutCapture.lua` — Session-only captures for the logout export (`RegisterLogoutCapture`, `QueueCapture`), detection of a character the client has already dropped (`InventoryCleared`), and withdrawal of unproven emptiness (`WithdrawEmpty`).
6. `Collectors/*.lua` — 22 independent section collectors and formatters (`character`, `equipment`, `bags`, `bank`, `quests`, `talents`, `spells`, `pet`, `actionbars`, `skills`, `reputation`, `currency`, `auras`, `flightpaths`, `addons`, `legacy`, `bosskills`, `classstate`, `combatdetails`, `professions`, `spelldetails`, `planning`).
7. `Settings.lua` — Pure settings logic (account defaults, per-character overrides, presets, migration, section summaries, required user actions). Contains no UI widgets so it is directly unit-testable.
8. `Export.lua` — Builds readable plain-text reports (`Report`) and raw Lua diagnostic dumps (`Export` / `/fce diag`), plus session-only `lastReport`.
9. `UI.lua` — Main Results/Settings window, shared custom scrollbar, minimap button, AddOn Compartment callbacks, Blizzard Settings canvas launcher, and `/fce` (`/charexport`) slash commands.

`Bindings.xml` sits at the add-on root and is discovered by the client separately from the TOC file list.

## Boss Kills

Compact omits this section. Standard counts distinct bosses with positive statistics and sums their kills. Full also reads localized names. Custom can change both settings. No event tracker or separate history is stored.

The Camelot Statistics frame supplies the enumeration contract. Category 14821 comes from [Achievement_Category](https://wago.tools/db2/Achievement_Category/csv?build=1.60.1.71619). Check the [Achievement rows](https://wago.tools/db2/Achievement/csv?build=1.60.1.71619) for that category on build updates. Builds 71139 and 71619 share the same IDs. Ignore hidden non-kill achievements and flag unknown visible IDs as incomplete. Count Rivendare IDs 1097 and 15031 once using the larger visible value, since their overlap is unknown. Totals cover reported statistics only and do not measure dungeon runs or loot.

## API Safety and Probe Rules

- **Access guards:** Values are checked with `issecretvalue` / `canaccessvalue`, and tables also with `canaccesstable` when it exists, before inspection. Restricted values are never leaked into output or saved variables.
- **Projected reads:** `Compat.lua` refuses to copy function or userdata members (depth limit `16`, total value budget `100,000`). Use `ProbeFields` for structs containing mixin methods (e.g., color mixins) and `ProbeListField` for list fields whose rows carry mixin/function fields (e.g., `C_TooltipInfo` lines).
- **Report-scoped caches:** Collectors receive a shared, transient third argument for item facts. Spell-book slot probes use a separate per-collection cache. Neither is part of the raw report or SavedVariables, and nested collects restore the outer context.
- **Isolated failures:** Errors in one API call or event handler never abort the rest of the report; handler errors are recorded in raw diagnostics (capped at 20).

## Report Status Tags and Scope Flags

Every reported value is either concrete data or an explicit status tag:

- `<empty: ...>` — Confirmed empty by API contract (explicit zero, empty table, or valid empty slot).
- `<not_collected: ...>` — Unread or unavailable (e.g., closed bank/crafting UI, collapsed header, nil return). Never implies confirmed absence.
- `<unsupported: ...>` — Function, namespace, or enum missing at runtime.
- `<restricted: ...>` — Secret or inaccessible value; raw content withheld.
- `<error: ...>` — Exception, unexpected shape, or copy limit exceeded.
- `[stale snapshot captured ...]` — Persisted snapshot from an earlier capture rather than a live read.

Disabled collectors do not run. The readable report lists switched-off section names once, without empty headings; raw and section diagnostics retain the explicit disabled status. Informational states are separate from missing/invalid reads.

Scope flags (`disabled`, `summary`, `filtered`, `trimmed`) are tracked independently in `report.scope` so reduced detail or caps are never conflated with read failures.

## SavedVariables and Snapshot Rules

- `ForeverCharacterExportAccountDB` (`schema = 1`): account preset (`compact`, `standard`, `full`), account-level section overrides, UI locale preference (`nil` follows client locale), the opt-in `autoSave` setting, and `characterSnapshots` keyed by player GUID. Each entry contains the character name and realm when available, server capture epoch, and the complete formatted Full report.
- `ForeverCharacterExportDB` (`schema = 2`): per-character overrides, migration state, window/minimap/UI preferences, and character snapshots.
- A Custom configuration is kept independently at account and per-character scope when switching to a built-in preset. The Results quick preset previews a report without changing saved settings. The displayed and exported preset choice belongs to that capture, so subsequent edits do not rewrite what `/fce last` reports.

Snapshot persistence rules:

1. The per-character collector cache persists UI-gated or event-only data (bank, flight paths, professions, played time). Bank captures include item tooltips even when the current report uses Summary mode.
2. Always label restored snapshots as stale with capture timestamp and age.
3. Never silently substitute a saved snapshot when a live read fails; when a UI (such as the bank) is open, report the live read explicitly. Worn equipment and bags in the logout export are the labelled exceptions (rule 8).
4. Sanitize snapshots through the access guard before writing; if sanitization fails, the clock is invalid (not a positive finite integer), the new capture predates the previous one, or the character is leaving the world (`PLAYER_LEAVING_WORLD` until `PLAYER_ENTERING_WORLD`), preserve the previous snapshot.
5. `/fce last` (`Addon.lastReport`) lives in session memory only and clears on `/reload` or relog.
6. Opt-in account exports collect a fresh Full report on `PLAYER_LOGOUT`, which also runs on `/reload`. WoW writes the account SavedVariables file. The background collection uses the Full preset independent of section overrides and preserves the session report used by `/fce last`.
7. A whole critical character/equipment collection or formatter failure does not replace the last good account report. With a readable player GUID and valid server epoch, `characterSnapshotAttempts[guid] = {capturedAt = epoch, status = "error"}` records the latest failure without a second report. A successful save clears that character’s failure. Individual restricted values, confirmed empty slots, and closed UIs do not disqualify a report. Without a trustworthy GUID/time no attempt or snapshot is written.
8. A normal logout can clear the inventory before `PLAYER_LOGOUT`, which is indistinguishable from wearing nothing; `/reload` still returns it. While account exports are on, `Equipment.lua` and `Bags.lua` keep session-only captures (`Addon.equipmentCapture`, `Addon.bagCapture`), refreshed from a timer after entering the world, after equipment/durability/bag changes (less often in combat), and at the start of a logout or quit countdown. An empty read replaces captured gear only after `PLAYER_EQUIPMENT_CHANGED`. When the logout read finds no equipped item or no bag contents, the export uses the capture with a stale label and its own capture time, and Combat Details and Planning resolve worn items from it. Without a capture the section is `not_collected`; for equipment, rule 7 then keeps the last good report. Manual exports never use the captures.
9. A logout read counts as cleared when the Backpack has no slots or previously captured gear no longer has a single item ID. The report then carries a header note, `empty` states of live sections become `not_collected`, the bank section prints its stored snapshot even if the bank was open, and the profession slot check is `unavailable`. These sections are not captured during play: which of them a real client clears is unverified (see `docs/game-validation.md`).
10. Account exports are also saved when a logout is requested, while every section still reads live: `Export.lua` hooks `Logout()` and `Quit()` (rest areas skip the countdown) and handles `PLAYER_CAMPING` and `PLAYER_QUITING`. It skips combat and loading screens, and ignores repeats within 5 seconds of a successful save. For 60 seconds after that save, a cleared (rule 9) or failed read at `PLAYER_LOGOUT` keeps the requested report and records no failure; any other read replaces it. `capturedAt` is then the request time. Disconnects and `ForceLogout()`/`ForceQuit()` without an earlier request only get the `PLAYER_LOGOUT` save.
