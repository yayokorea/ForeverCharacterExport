# Game Validation

Local checks verify syntax, linting, and mocked contracts only; they do not validate live WoW loading, rendering, combat restrictions, or taint. Install by copying `addon/ForeverCharacterExport/` into `Interface/AddOns/` (`dev/`, `docs/`, and `references/` are not runtime dependencies).

## Running the current offline checks

Use CPython 3.12 (tested locally with 3.12) and Lua 5.1 via Lupa 2.6. If these are not already installed, from the repository root use an empty virtual environment and the fixed Luacheck source:

```text
python -m pip install --only-binary=:all: --no-deps lupa==2.6
git clone --branch v1.2.0 --depth 1 https://github.com/lunarmodules/luacheck.git dev/.tools/luacheck-1.2.0
git -C dev/.tools/luacheck-1.2.0 rev-parse HEAD
```

The last command must print `cc089e3f65acdd1ef8716cc73a3eca24a6b845e4`. Do not replace an existing tool checkout without checking its version. Run the two checks below; the historical benchmark additionally requires its original baseline in Git history. Use `python dev/measure_reports.py --baseline a9bda62` to compare the working tree to the pre-change revision on the same synthetic fixture (text length, not runtime or frame rate).

## Local Verification (historical 0.6.0)

Run from the repository root:

```powershell
python dev/check.py
python -m unittest discover -s dev/tests -p test_release.py
python dev/measure_reports.py
```

Current local coverage:

- **Syntax & lint:** Lua 5.1 compilation across every TOC Lua file and `luacheck 1.2.0` (0 warnings/errors).
- **Mocked tests:** Core contracts, settings/migration, locales, UI/scroll/entry points (`Bindings.xml`, AddOn Compartment, Blizzard Settings canvas), and all 21 collectors.
- **Release tests:** Offline validation of tag/TOC matching, `CHANGELOG.md` extraction, CurseForge project ID, and single-root ZIP packaging.

### Synthetic Report Size Benchmark (`dev/measure_reports.py`)

Measured against the same synthetic level-36 Hunter fixture (`koKR` mock client, 8 sections enabled: Character, Equipment, Bags, Bank, Quests, Spells, Skills, Spell Details) comparing baseline commit `22fcff0aa8edd802e32f228ed0677b1e38aecf5f` with `0.6.0`:

| Mode | Baseline lines | 0.6.0 lines | Line reduction | Baseline chars | 0.6.0 chars | Char reduction |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Summary | 476 | 282 | 40.76% | 21,406 | 13,715 | 35.93% |
| Full | 493 | 488 | 1.01% | 21,963 | 20,393 | 7.15% |

## Live Client Checklist (Pending for 0.6.0)

Record build, class, level, locale, combat state, expected vs. actual output, and any Lua error or taint notice when running these checks in-game:

1. **Install and migration**
   - Quit WoW completely, replace `Interface/AddOns/ForeverCharacterExport/` while keeping `WTF/`, and relaunch.
   - Confirm AddOn List and report header show `0.6.0`, localized title/notes/category, empty `Group` handling, and the refreshed icon on AddOn List, minimap, and AddOn Compartment.
   - Verify existing characters retain section overrides, recipe limits, window/minimap geometry, and saved snapshots; verify new characters inherit account defaults and explicit overrides survive relog.
2. **Presets, snapshots, and `/fce last`**
   - Compare `Compact`, `Standard`, `Full`, and single-section exports (e.g., **Disable All → Equipment**).
   - Open and close the bank, flight master map, and crafting windows; verify live reads vs. `[stale snapshot ...]` markers and timestamps after closing and relogging.
   - Run `/fce played` (or `/played`), wait for the chat reply, and confirm updated played time appears on the next export.
   - Check `/fce diag` for distinct `empty`, `unsupported`, `not_collected`, `error`, `restricted`, cached, disabled, and reduced-scope states.
   - Change settings after exporting and confirm `/fce last` replays the captured mode and options without re-collecting, and clears on `/reload`.
3. **Collector accuracy**
   - **Equipment & Spell Details:** Verify tooltip line extraction (enchants, sockets, effects, mana/cast details) succeeds without `FCE_UNSUPPORTED_VALUE_TYPE` on live `C_TooltipInfo` tables.
   - **Bags & Bank:** Compare Full output with the native tooltips for a random-suffix item, a bound item, and a vendorless item. Compare copper prices with Auctionator after a scan, then repeat with Auctionator disabled. Open the bank in Summary mode, close it, switch Bank to Full, and verify the saved tooltip text and stale timestamp before and after relogging.
   - **Legacy:** Compare `All` and `Relevant` against the native Legacy Challenges tab after an empty search settles, with an active search, and after a loading screen.
   - **Class State, Pet, Trainer & Professions:** Confirm active pet vs. stable boundaries, spell school labels, tracking filters, open-trainer reads, and open-profession recipes/reagents/cooldowns.
4. **Combat and taint**
   - Export and toggle the window both outside and inside combat (via `/fce`, minimap, compartment, and keybindings). Confirm zero Lua errors/taint and that secret/protected values appear only as `restricted`.
5. **Platform entry points and localization**
   - Verify one AddOn Compartment entry, one Settings category (**Esc → Options → AddOns → Forever Character Export → Open Export Settings**), and two initially unassigned bindings under **Esc → Options → Keybindings** (both at login and after `/reload`).
   - Hide the minimap button (`/fce button`) and test compartment left-click/primary activation and right-click; test minimap left-click set to **Export Now**.
   - Test UI language switching (EN/KO, case-insensitive `/fce locale`, `/fce locale auto`) and verify English report headings with unchanged game names.
6. **Scrolling, resize, and read-only UX**
   - Test wheel, track page click, thumb drag (including mouse release outside the frame), and window resize on Results, Raw Diagnostics, Settings, and long action banners under different UI scales.
   - Verify **Select Text**, `Ctrl+C`, read-only protection against typing/pasting/deleting, and `Esc` closing from both tabs (with/without edit focus and when opened over Blizzard Settings).
7. **Account export**
   - Enable **Save on Logout or Reload**, run `/reload` on one character and log out of a second character with the option enabled. Inspect `WTF/Account/<account>/SavedVariables/ForeverCharacterExport.lua` for both reports, their timestamps, and sections that the manual report has disabled. Reload the first character again and confirm that its report is replaced while the second report remains. After logging back in, compare the character count (two on a fresh account), latest capture time (client local), and account-level path in Preferences with the file. Turn the option off, reload, and verify that both reports and their timestamps remain unchanged. Check the file hint and path in a narrow window and in the selected UI language.

## Boss Kills live check (build 71619, 2026-12-30)

On a Korean client with no recorded boss kills, the expanded **우두머리 처치** category was blank. Category 14821 returned 30 rows. All 30 IDs were recognized and every row returned `"--"` with `skip=true`. Rivendare appeared as ID 15031 only. The Full export showed `## bosskills  [Empty]` and `<empty: no positive boss kill statistics reported>`.

## Remaining live checks

- With recorded kills, compare Character → Statistics and Boss Kills before and after opening the pane. Check Compact omission, Standard totals, Full localized rows, Custom overrides and a refresh after a kill. If both Rivendare IDs appear, confirm the larger value counts once. Repeat at logout for Account Export.
- On an existing install, compare a one-section and an all-disabled report with raw diagnostics. Switched-off sections must have no readable bodies, yet diagnostics must retain explicit off states.
- Confirm event registration status in diagnostics and that a new manual capture updates `/fce last` while a logout/reload capture does not change the active manual settings.
- **Equipment at logout (issue #1):** With **Account Export** on, compare the saved equipment after `/reload`, a normal logout (both the countdown and an instant logout in a rest area), and **Exit Game**. All must list the same gear; a logout report may label it `[stale snapshot captured ...]` with a time from that session. Repeat after swapping a weapon, after removing all gear, and shortly after login.
- **Other sections at logout:** Compare every section of a normal logout report with a `/reload` report made just before it. Note whether the header line `# NOTE: written while logging out ...` appears and which sections lost data; that is unknown and decides whether more sections need a capture. Bags must list the same items, if necessary as `[stale snapshot captured ...]`. Repeat once while standing at the open bank: the bank section must keep its contents.
- **Save on logout request (issue #3):** The contributor reports complete saves on a level 24 character for **Exit Game**, an instant rest-area logout, and the full countdown. Still to check: repeat at the level cap and compare each section with a `/reload` report, since a partly cleared read that does not count as cleared would replace the requested report. Cancel a countdown, keep playing, then log out again and confirm the newer report is saved. With full bags, watch for a hitch when choosing to log out, and confirm that no blocked-action error appears.
- **Background captures:** With **Account Export** on, loot, craft, and fight for a few minutes with several full bags. Watch for frame drops when bags change (scan 2 seconds after the change, 10 seconds in combat).
- **Formatting codes:** Look for a leftover `/` followed by a letter or digit in item tooltips, spell descriptions, and quest objectives. In a Korean client, check particles after item names (을/를, 이/가, 으로/로).
- **Quick Capture:** Open a profession that is already selected in its window and confirm "Waiting..." ends within 10 seconds. Refresh a `/fce diag` view and confirm it stays a diagnostic.
- Verify a fresh Full account export, then inspect its timestamp and report text in Preferences and the account file. A genuine critical collection/render failure must leave the good text intact; expected closed-window or partial data must not create a failure marker. Invalid clock/secret/exception fixtures are exercised offline instead of forcing faults in a live client.

## Earlier Live Observations (Historical Baseline)

Earlier builds were exercised on a live Forever 1.60.1 client (level 12–15 Hunter, `koKR`):

- **0.1.0–0.2.0:** Core read pipeline returned 91/91 `ok` API results; action bars (`HasAction`, `GetActionInfo`, `C_ActionBar.GetActionBarPage`, `GetPetActionInfo`) worked across 120 slots, and pet action token flags (`isToken = 1`) were verified.
- **0.3.0:** Verified `classstate` (forms, mana max, weapon enchant slots, totem slots, tracking), `combatdetails` (52/52 `ok`), `planning` (flyouts, cooldowns, PvP weekly/season caps), closed-window `professions` (`not_collected`), and `legacy` (29 categories, 3 trees, 4 reward tiers). Observed `GetMajorFactionData` failing whole-table copy with `FCE_UNSUPPORTED_VALUE_TYPE`, which led to `ProbeFields` / `ProbeListField` narrowed reads.
