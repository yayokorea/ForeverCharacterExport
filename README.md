# Forever Character Export

One-click export of your character as readable plain text, for **WoW Forever 1.60.1**.

Open the window with `/fce` or the minimap button, then click **Export** to capture a snapshot of your character.

## What gets exported

Character info, equipped gear, bags and bank, quests, talents and spells, professions and skills, pet and pet action bar, action bars, reputations, currencies, active auras, known flight paths, and installed addons.

## Usage

The header shows the add-on version and the **Result** and **Settings** tabs. Drag the header to move the window or the bottom-right grip to resize it. Press `Esc` to close the window from either tab.

- Click **Export** on the **Result** tab to generate a fresh report. Use **Select All** and `Ctrl+C` to copy the read-only text. When collection needs your action, the notice below the result tells you which window to open.
- **Settings** has a scrollable list of section toggles and detail controls. Hover over a section's status for more information. Under **Report Tools**, **Raw Diagnostics** collects a fresh diagnostic dump, **Last Report** opens the latest snapshot from this session, and **Played Time** requests updated play time.
- **Minimap** settings let you switch **Left-click** between toggling the window and exporting immediately. Use **Hide Button** or **Show Button** to change visibility. Right-click the minimap button to open **Settings**, or drag it to move it around the minimap.

Use `/fce export` to collect and show a fresh report immediately, including from a macro. Use `/fce help` for the command list.

To refresh played time, click **Played Time** or run `/fce played` or WoW's `/played`. Wait for the chat response, then export again. Until the first response of the session, exports show the last saved played-time snapshot as stale when available.

## Localization

The UI defaults to English and automatically follows the WoW client locale for `enUS`, `enGB`, `koKR`, `zhCN`, `zhTW`, `deDE`, `frFR`, `esES`, `esMX`, `ptBR`, `ruRU`, and `itIT`. Exported reports use consistent English headings and wording for readers and AI tools. Names supplied by the game can still appear in the client language.

## Install

Copy the `addon/ForeverCharacterExport` folder to `Interface/AddOns/`.

## Development

`python dev/check.py` runs Lua 5.1 syntax checks, luacheck and mocked tests. It is not an in-game test.

## License

MIT. See [LICENSE](LICENSE).
