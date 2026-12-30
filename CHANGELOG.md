# Changelog

## Unreleased

### Fixed

- **Account Export** now saves your report as soon as you choose to log out or exit the game. Previously, a normal logout below the level cap could leave the old report in place because the game had already cleared your character's data. The time on the report is when you asked to log out. Thanks to tcconway for the report and the fix! ([#3](https://github.com/yayokorea/ForeverCharacterExport/issues/3))

## 0.10.0

### Added

- **Boss Kills** now appears under Progression. Standard shows how many different bosses you have defeated and your total recorded kills. Full adds each boss's name and kill count. Compact leaves this section off. You can change these settings in Sections.
- The report uses your character's existing in-game statistics, including kills recorded before you installed the add-on. Only bosses tracked by the game are included. Thanks to rosewood3323 for the suggestion!

## 0.9.0

### Fixed

- **Account Export** no longer replaces your equipment with empty slots when you log out normally. If the game has already cleared your gear, the report uses the last equipment read during that session and shows when it was captured. Weapon skills and equipped-item cooldowns follow the same gear. ([#1](https://github.com/yayokorea/ForeverCharacterExport/issues/1))
- **Account Export** keeps the last good report if the game returns a zero XP maximum during logout for a character below their level cap. ([#2](https://github.com/yayokorea/ForeverCharacterExport/pull/2))
- The same protection now covers your bags. If the game has already cleared your character at logout, the report says so at the top, and auras, quests, currency, and similar sections are marked as unread instead of empty.
- Logging out or passing a loading screen with the bank open no longer risks replacing the saved bank contents with an empty list.
- Text copied from tooltips and descriptions no longer contains leftover formatting codes, such as named colors, inline icons, plural forms, and Korean particles.
- **Refresh** on a diagnostics view now refreshes the diagnostics instead of switching to the normal report.
- **Quick Capture** no longer stays on "Waiting..." when the game window was already open. It returns to its previous state after 10 seconds.
- Closing a crafting window no longer marks the report as out of date.
- `/fce last` without a snapshot no longer calls the message an earlier snapshot, and its hint names the **Refresh** button that is actually on screen.
- A damaged saved minimap position no longer prevents the minimap button from appearing.
- Values above 2,147,483,647 no longer cause a section to fail.

### Improved

- Long spell descriptions are cut at 500 characters instead of 500 bytes, so Korean, Chinese, and Russian text is no longer shortened early.
- **Full** Legacy reports list up to 40 criteria per challenge instead of 5, and state how many tree nodes could not be read.
- Saved recipe lists of a profession you have since unlearned are labelled as such.
- Reports that hit a display limit for forms, weapon enchants, totems, or tracking now say so in **Sections**.
- Corrected missing accents and umlauts in the German, French, Spanish, and Portuguese interface, and unclear snapshot wording in Korean and English.

## 0.8.0

### Added

- **Account Export** can save the latest Full report for each character on logout or `/reload`. Turn it on in **Preferences** to keep those reports in one account-wide SavedVariables file.
- **Full** bag and bank reports include item stats, tooltip text, binding, and vendor prices when available. Cached Auctionator prices are shown separately from vendor prices.

### Improved

- Switching between **Compact**, **Standard**, and **Full** no longer erases your **Custom** settings. The quick preset buttons preview reports without changing saved settings.
- Closed-bank reports preserve the last captured personal and account bank tabs, including available item details and capture times. Flight paths and recipes are captured when you open their in-game windows, even with **Account Export** off.
- Reports skip disabled sections and better distinguish saved, unavailable, and restricted data. Quest, talent, spell, and reputation details are more accurate.

## 0.7.0

- Redesigned the export window into a two-column **WoW Obsidian** studio workspace (responsive single-column layout below `720px`) with automatic report generation on opening **Result**, a collapsible **Quick Capture** side rail, and a sticky bottom action bar.
- Simplified **Result** controls by removing the duplicate **Export** header button, redundant status summary strip, static bottom reminders, and top-level **Raw Diagnostics** / **Last Snapshot** buttons (`/fce diag` and `/fce last` remain available). Replaced **Select & Copy** with an honest **Select Text (Ctrl+C)** button and focus-aware copy hint, alongside a secondary **Refresh** action and an always-visible bottom-right resize handle.
- Added one-click **Quick Capture** actions in the side rail for **Legacy Challenges**, each craftable **Profession**, and **`/played`** with combat-lock guards, live event synchronization (`TIME_PLAYED_MSG`, `ACHIEVEMENT_SEARCH_UPDATED`, `TRADE_SKILL_*`, `BANKFRAME_*`, `TAXIMAP_OPENED`), active text-selection protection (**Update Report**), passive **World-Only** status for Bank and Flight Paths, instant **Compact / Standard / Full** preset switching, and automatic refresh when returning after closed-window or background-tab captures.
- Upgraded **Sections** and **Preferences**: added a clear status-vs-next-export timeline note and narrow-width two-line rows in **Sections**; redesigned **Preferences** with a responsive 2/3/4-column language grid, row-based minimap and window settings (`920x600` default), and a new **Support & Diagnostics** card offering **Summary**, **Section**, and **Full Raw** views.
- Expanded and refined collector reporting across **Character**, **Equipment**, **Combat Details**, **Pet**, **Action Bars**, **Talents**, **Spells**, **Spell Details**, **Class State**, **Planning**, **Professions**, **Flight Paths**, and **Legacy**:
  - **Character & Equipment**: added realm fallback provenance, stat/ranged haste/per-5s regeneration breakdowns, and richer equipment slot/tooltip details; **Pet & Action Bars**: reported training points, autocast flags, active bar actions, and last observed stable updates.
  - **Talents**: included uninvested rank-zero nodes (with available entries and edges) in the **Full** preset and annotated hidden/off-canvas nodes.
  - **Spells, Class State & Planning**: summarized spell ranks/flyouts, used tooltip evidence for cast labels, clarified stance/form vs. buff-based aspects, clarified cooldown/PvP reward labels, and tracked trainer window closure and trainer types.
  - **Flight Paths, Legacy & Professions**: preserved uncertainty in flight discovery with per-map snapshot ages, limited Legacy criteria reads to visible challenges with renown-0 lock explanations and fallback reward names, hid stale closed-window profession selections, and clarified crafting slot coverage.

## 0.6.0

- Reorganized the window into **Result**, **Sections**, and **Preferences** tabs with shared scroll controls, a clickable collection status summary strip, an inline **Report / Raw Diagnostics** switcher, report line and character counts, and window position/size reset (button or header double-click).
- Added **Compact**, **Standard**, and **Full** presets with separate **Account Defaults** and **This Character** overrides, grouped section controls with bulk and per-section reset, and automatic migration of existing character settings and saved snapshots.
- Made **Summary** reports more compact across gear, storage, quests, skills, spells, and Legacy, while keeping expanded detail in **Full**, full collector diagnostics in **Raw Diagnostics**, and in-session replay via **Last Snapshot** (`/fce last`).
- Improved collector accuracy and status reporting: flight paths separate discovered routes from trainer reachability, Legacy supports **Relevant / All** filtering and prompts when challenge data needs the Legacy window open, tooltip reads filter non-value fields cleanly, and expected unavailable fields no longer raise false warnings.
- Added immediate UI language switching (saved account-wide in **Preferences** or via `/fce locale`) across all supported locales.
- Added WoW **Options → AddOns** buttons (**Open Window** / **Open Sections**), **AddOn Compartment** integration, two optional **Keybindings** (Toggle Export Window, Export Now), and a refreshed add-on icon.

## 0.5.0

- Set English (`enUS`/`enGB`) as the default UI language and added automatic client-locale translations for `koKR`, `zhCN`, `zhTW`, `deDE`, `frFR`, `esES`, `esMX`, `ptBR`, `ruRU`, and `itIT`, including localized TOC metadata.
- Standardized exported report text across all 21 sections into clean, consistent English, removed internal development notes from report output, and improved multi-locale pet command/stance classification.
- Improved window usability: `Esc` now closes the window from either tab, the result box is read-only to prevent accidental edits while copying, disabled buttons are visually distinct, `/fce button` stays synced with the Settings tab, and narrow-window text wrapping is fixed.
- Added tooltips for all Settings controls, a **Played Time** button under Report Tools, a header version badge, minimap hover highlighting, and collection action notices when viewing **Last Report**.

## 0.4.0

- Added a per-character list of learned recipes with names and recipe IDs, including Cooking and First Aid. Open each profession's crafting window to capture its list for later exports.
- Redesigned the export window with a wider report area, a drag-to-resize corner, and a separate settings panel for section selection, detail levels, and diagnostics.
- Added class state, combat details, Legacy progress, spell and equipment details, and planning data to the export. Reports now identify saved snapshots and explain why some data is unavailable.
- `/fce` opens or closes the window, `/fce export` runs a fresh export, and `/fce help` lists commands. Use `/fce played` or `/played` to refresh play time on demand.

## 0.3.0

- Removed the build check and `/fce force`. The export now always runs, whatever the game build is, so a client update no longer blocks it. The real build number is still printed in the report header.
- Removed the fixed read limits (auras, addons, currencies, reputations, quest log, quest titles, skills, pet spells, stable slots, talent trees and nodes, spellbook, spell schools, bank tabs, bag slots) and the item-list truncation in the bag and bank output. Everything the game returns is now read and printed.
- Auras are read until the game reports the end of the list.

## 0.2.0

- Initial release.
