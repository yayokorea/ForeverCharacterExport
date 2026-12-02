# Changelog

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
