# Forever Character Export

One-click export of your character as readable plain text, for **WoW Forever 1.60.1**.

Open the window with `/fce` or the minimap button and select Export to get a snapshot of your character.

## What gets exported

Character info, equipped gear, bags and bank, quests, talents and spells, professions and skills, pet and pet action bar, action bars, reputations, currencies, active auras, known flight paths, and installed addons.

## Usage

- Use `/fce` or left-click the minimap button to toggle the window. Right-click the minimap button to open it. You can configure left-click to export immediately.
- Use `/fce export` to collect and show a fresh report immediately, including from a macro. Press Ctrl+C to copy it.
- Use `/fce help` to see the command list, including raw diagnostics, the last snapshot from this session, and minimap controls.

To refresh played time, run `/fce played` or WoW's `/played`, wait for the chat response, and export again. Until the first response of the session, exports show the last saved played-time snapshot as stale when one is available.

Some data (for example the bank) can only be read while the relevant window is open.

## Install

Copy the `addon/ForeverCharacterExport` folder to `Interface/AddOns/`.

## Development

`python dev/check.py` runs Lua 5.1 syntax checks, luacheck and mocked tests. It is not an in-game test.

## License

MIT. See [LICENSE](LICENSE).
