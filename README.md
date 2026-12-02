# Forever Character Export

Export your character as readable plain text in **WoW Forever 1.60.1**. The supported target is build **70790**, Interface **16001**.

Open the window with `/fce` or the minimap button, then click **Export** to capture a snapshot of your character.

## What gets exported

The 21 sections cover character and combat stats, equipped gear, bags and bank, quests, talents and spells, professions and skills, pet and action bars, reputations, currencies, active auras, flight paths, installed add-ons, Legacy, class state, spell details, and planning data.

## Usage

The header shows the add-on version and the **Results** and **Settings** tabs. Drag the header to move the window or the bottom-right grip to resize it. Press `Esc` to close the window. Scroll with the wheel, click the track to move a page, or drag the thumb.

- Click **Export** to collect a fresh report. The result shows its line and character counts. Use **Select Text** and `Ctrl+C` to copy the read-only text. The notice below it tells you when to open the bank, a flight map, or a crafting window for more data.
- In **Settings**, hover over a section's status for details. **Report Tools** includes **Raw Diagnostics** for a fresh Lua dump, **Last Report** for the latest in-session capture, and **Played Time** to request updated play time. Last Report reuses the captured options and shows a stale readable report after Export or stale raw diagnostics after Raw Diagnostics. Reloading the UI or restarting the client clears Last Report.
- The **minimap button** opens or closes the window on left-click by default. Change **Left-click** to **Export Now** for immediate collection. Right-click opens **Settings**, and left-drag moves the button. Use **Hide Button** or **Show Button** to change visibility.
- The **AddOn Compartment** toggles the window with left-click or primary activation and opens **Settings** on right-click. It works when the minimap button is hidden and uses its own click behavior.
- In WoW, open **Esc → Options → AddOns → Forever Character Export → Open Export Settings** for the same Settings tab. Under **Esc → Options → Keybindings**, you can assign the two initially unassigned actions for toggling the window and exporting immediately. See the [WoW entry point validation](docs/wow-entrypoints-validation.md).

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

To refresh played time, click **Played Time** or run `/fce played` or WoW's `/played`. Wait for the chat response, then export again. Until the first response of the session, exports show the last saved played-time snapshot as stale when available.

## Report settings

Choose **Account Defaults** to set options for characters that inherit them. Choose **This Character** to set explicit choices for the current character. Use the section's inherit control to return to the relevant defaults. For an equipment-only export, choose the scope you want, click **Disable All**, then enable **Equipment**.

| Preset | Enabled sections and detail |
| --- | --- |
| **Compact** | Character, Equipment, Bags, Quests, Talents, Spells, Pet, and Skills. Configurable sections use Summary. |
| **Standard** | All sections. Configurable sections use Summary, with Professions set to Reagents and 15 recipes, and Legacy set to Relevant. |
| **Full** | All sections. Configurable sections use Full, with Professions set to Reagents and 200 recipes, and Legacy set to All. |

**Relevant** Legacy challenges use the IDs Blizzard's current search results expose and include their ancestors. These results can be partial, unavailable, or affected by an active search. Raw Diagnostics retains all unfiltered Legacy rows the collector observed. Completed criteria are grouped generically because the verified source identifies no independent Exploration category IDs.

Reports distinguish confirmed empty results, unread data, unsupported APIs, restricted values, errors, saved snapshots, and disabled sections. Scope labels identify Summary, filters, and caps separately from read status. Raw Diagnostics includes the captured options and scope, API counts, event registration status, and handler errors.

## Localization

By default the add-on follows WoW for `enUS`, `enGB`, `koKR`, `zhCN`, `zhTW`, `deDE`, `frFR`, `esES`, `esMX`, `ptBR`, `ruRU`, and `itIT`, with English for other locales. Choose **UI Language** in Settings or run `/fce locale <code>` with any capitalization. This updates the account-wide add-on UI immediately without `/reload`. Use `/fce locale auto` to follow the client again. To change WoW's own display language, change it in Battle.net and restart WoW. Reports use English headings and wording, and game-supplied names keep their original text.

## Install

Quit WoW completely, copy the `addon/ForeverCharacterExport` folder to the Forever client's `Interface/AddOns/`, and restart WoW so it reads the updated TOC and `Bindings.xml`. On upgrade, replace the add-on folder and retain the client's `WTF` folder. Existing per-character section choices, recipe settings, snapshots, window geometry, and minimap settings are carried forward. New characters inherit the account defaults.

## Development

`python dev/check.py` runs Lua 5.1 syntax checks, luacheck and mocked tests. `python dev/measure_reports.py` compares readable report sizes against the same synthetic inputs. Live client validation remains pending for 0.6.0. See the [benchmark and game checklist](docs/game-validation.md) and [release metadata](docs/release-metadata.md).

## License

MIT. See [LICENSE](LICENSE).
