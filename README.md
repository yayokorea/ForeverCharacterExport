# Forever Character Export

Export your character as readable plain text in **WoW Forever 1.60.1** (Interface **16001**).

Open the window with `/fce` or the minimap button to generate a character report automatically, then click **Select Text (Ctrl+C)** and press `Ctrl+C`. You can also run `/fce export` directly to collect and highlight immediately.

## What gets exported

The 21 configurable sections cover character and combat stats, equipped gear, bags and bank, quests, talents and spells, professions and skills, pet and action bars, reputations, currencies, active auras, flight paths, installed add-ons, Legacy, class state, spell details, and planning data. The report reflects your selected sections, detail settings, and the data available from the game.

Open the bank, a flight master's map, or a profession window to capture bank contents, flight path data, or learned recipes for later exports. Saved records used in later exports are marked as stale and show when they were captured. Open the relevant profession window when exporting live crafting details such as reagents or cooldowns.

Choose **Full** for Bags or Bank to include each stack's item link, binding, vendor sell price, stats, and both columns of the game's tooltip text, including random bonuses and special effects where available. With Auctionator installed, Full also includes any price Auctionator has cached for that item link. Prices are shown in copper per item. Open the bank once after upgrading to refresh its cache with these details. Closed-bank reports use the saved tooltip and prices from that bank visit.

## Save one account file

In **Preferences → Account Export**, turn on **Save on Logout or Reload**. Then log out or run `/reload` on each character you want to include. The add-on captures a Full report with every section enabled at each logout or reload. Each character's latest report has its own capture timestamp and retains any stale-data labels for sections such as the bank.

After logging back in, Account Export shows the number of characters with reports, the latest capture in client local time, and which file to upload. These details come from the account data loaded by WoW, not a check of the file on disk.

Upload the account copy of `ForeverCharacterExport.lua` from `WTF/Account/<account>/SavedVariables/` inside your WoW Forever client folder. The file contains a `characterSnapshots` table with one entry per character. Turning the option off pauses future updates and keeps the saved reports.

## Usage

The window has three tabs. Drag the header to move the window or the bottom-right grip to resize it. Double-click the header to reset the position and size, or press `Esc` to close the window. Scroll with the wheel, click the track to move a page, or drag the thumb.

- **Result** automatically builds a read-only character report with line and character counts. The collapsible **Side Rail** provides one-click **Quick Capture** buttons for **Legacy Challenges**, craftable **Professions**, and **`/played`** (updating live when windows open or events arrive, while protecting active text selection), passive **World-Only** status for Bank and Flight Paths, and an instant **Compact / Standard / Full** preset switcher. Use **Refresh** to re-scan or **Select Text (Ctrl+C)** and press `Ctrl+C` to copy.
- **Sections** lets you choose a preset, enable or disable sections, and configure supported detail options. Status labels reflect the last report while setting changes apply to the next report. Hover over a section's status for details.
- **Preferences** lets you change the UI language, configure the minimap button and left-click action, reset the window position and size (`920x600`), toggle account export, and inspect **Support & Diagnostics** (**Summary**, **Section**, or **Full Raw**).

The **minimap button** and **AddOn Compartment** share the same left-click action. They toggle the window by default and can be set to **Export Now** in **Preferences**. Right-click either launcher to open **Sections**. Drag the minimap button to move it. The compartment remains available when the minimap button is hidden.

Under **Esc → Options → AddOns → Forever Character Export**, choose **Open Window** or **Open Sections**. Use **Esc → Options → Keybindings** to assign **Toggle Export Window** or **Export Now**. Both bindings are unassigned by default.

`/charexport` is an alias for `/fce`.

| Command | Action |
| --- | --- |
| `/fce`, `/fce window`, `/fce toggle` | Open or close the window |
| `/fce hide` | Close the window |
| `/fce export`, `/fce all` | Collect a fresh report with the current settings, including from a macro |
| `/fce diag` | Collect and show Raw Diagnostics |
| `/fce last` | Show the latest capture from this session |
| `/fce button` | Toggle the minimap button |
| `/fce played` | Request updated played time |
| `/fce locale`, `/fce locale <code>`, `/fce locale auto` | Open the language picker, choose a language, or follow WoW |
| `/fce help` | Show command help |

To refresh played time, click **Request** next to `/played` in the side rail or run `/fce played` or WoW's `/played`. Until the first response of the session, exports show the last saved played-time snapshot as stale when available.

## Report settings

In **Sections**, choose **Account Defaults** to set options for characters that inherit them, or **This Character** to set explicit choices for the current character. Use the section's inherit control to restore its defaults, **Sync to Account** to clear all character overrides, or **Reset to Preset** to clear account overrides. For an equipment-only export, use the header checkbox to turn off all sections in the selected scope, then enable **Equipment**. If some sections are already off, the first click enables all sections.

| Preset | Enabled sections and detail |
| --- | --- |
| **Compact** | Character, Equipment, Bags, Quests, Talents, Spells, Pet, and Skills. Configurable sections use Summary. |
| **Standard** | All sections. Configurable sections use Summary, with Professions set to +Reagents and a 15-recipe limit, and Legacy set to Relevant. |
| **Full** | All sections. Configurable sections use Full, with Professions set to +Reagents and a 200-recipe limit, and Legacy set to All. |

The **Relevant** Legacy filter shows earned challenges, challenges in progress, and entries whose progress is unknown. **All** includes confirmed unstarted challenges within the collection limits. Both views use Blizzard's current search results, which can be partial or affected by an active search. Raw Diagnostics retains the observed challenge rows before the Relevant filter is applied.

Reports distinguish confirmed empty results, unread data, unsupported APIs, restricted values, errors, saved snapshots, and disabled sections. Scope labels identify Summary, filters, and caps separately from read status. Raw Diagnostics includes the captured options and scope, API counts, event registration status, and handler errors.

## Localization

By default the add-on follows WoW for `enUS`, `enGB`, `koKR`, `zhCN`, `zhTW`, `deDE`, `frFR`, `esES`, `esMX`, `ptBR`, `ruRU`, and `itIT`, with English for other locales. Choose **UI Language** in **Preferences** or run `/fce locale <code>` with any capitalization. This updates the account-wide add-on UI immediately without `/reload`. Use `/fce locale auto` to follow the client again. To change WoW's own display language, change it in Battle.net and restart WoW. Reports use English headings and wording, and game-supplied names keep their original text.

## Install

Quit WoW completely, copy the `addon/ForeverCharacterExport` folder to the Forever client's `Interface/AddOns/`, and restart WoW so it reads the updated TOC and `Bindings.xml`. On upgrade, replace the add-on folder and retain the client's `WTF` folder. Existing per-character section choices, recipe settings, snapshots, window geometry, and minimap settings are carried forward. New characters inherit the account defaults.

## Development

`python dev/check.py` runs Lua 5.1 syntax checks, luacheck and mocked tests. `python dev/measure_reports.py` compares readable report sizes against the same synthetic inputs. See [architecture](docs/architecture.md), the [benchmark and game checklist](docs/game-validation.md), and [release metadata](docs/release-metadata.md).

## License

MIT. See [LICENSE](LICENSE).
