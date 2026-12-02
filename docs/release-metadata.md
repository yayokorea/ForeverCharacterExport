# Release metadata

The supported target is WoW Forever 1.60.1, build 70790, with `## Interface: 16001`. The workflow uses CurseForge game version ID `17053` and checks its project ID against `## X-Curse-Project-ID: 1787685` in the addon TOC.

## AddOn List and icon

- `## Category: Utility` provides the English default. `Category-<locale>` provides the category string for each supported client locale, including English for `enGB`.
- The main addon declares an empty `## Group:`. If a separately installed addon module is added, its TOC should declare `## Group: ForeverCharacterExport`. Use the exact parent addon folder name and casing as the group value. The 70790 AddOn List uses that name for its parent comparison. [70790 AddOn List source](https://github.com/Gethe/wow-ui-source/blob/eac30af597e5aaa43a60f6675ef5fdcea100375f/Interface/AddOns/Blizzard_AddOnList/AddonList.lua#L450-L510)
- The AddOn List, minimap button, and compartment use the texture path `Interface\AddOns\ForeverCharacterExport\icon`. The ZIP contains a 128 × 128, 32-bit uncompressed `icon.tga`. The refreshed icon uses the transparent CurseForge artwork with a lightly sharpened center and an eight-pixel transparent margin (two pixels at 32 × 32).

The primary reference is the Blizzard UI mirror pinned to `eac30af597e5aaa43a60f6675ef5fdcea100375f` in `references/sources.json`. The 70790 AddOn List Lua is in `references/upstream/`. The pinned AddOn List and Minimap TOCs were checked in the mirror because the local reference tree and research cache omit them. The Camelot compartment wrapper in `dev/.tools/forever-research/` comes from that same pin. Build 71139's local TOCs were used for comparison only. [70790 version](https://github.com/Gethe/wow-ui-source/blob/eac30af597e5aaa43a60f6675ef5fdcea100375f/version.txt) · [AddOn List TOC](https://github.com/Gethe/wow-ui-source/blob/eac30af597e5aaa43a60f6675ef5fdcea100375f/Interface/AddOns/Blizzard_AddOnList/Blizzard_AddOnList.toc) · [Minimap TOC](https://github.com/Gethe/wow-ui-source/blob/eac30af597e5aaa43a60f6675ef5fdcea100375f/Interface/AddOns/Blizzard_Minimap/Blizzard_Minimap.toc) · [Camelot compartment wrapper](https://github.com/Gethe/wow-ui-source/blob/eac30af597e5aaa43a60f6675ef5fdcea100375f/Interface/AddOns/Blizzard_Minimap/Camelot/AddonCompartment.lua)

The game still needs to confirm locale-specific category selection, how the loader interprets the empty Group value, module grouping, and rendering of the icon on all three surfaces.

## Changelog and packaging

For a release tag such as `v0.5.0`, the TOC version must be `0.5.0` and `CHANGELOG.md` must contain exactly one `## 0.5.0` heading. Use a level-two ATX heading with the literal version, including any prerelease suffix. Write release notes beneath it and use level-three or deeper headings for subsections. The body ends at the next ATX heading of level one or two outside fenced code, or at the end of the file.

The workflow rejects missing, duplicate, or blank sections and mismatched metadata before publishing. GitHub and CurseForge receive the same Markdown body. A hyphenated prerelease tag such as `v0.5.0-beta.1` creates a GitHub prerelease and a CurseForge beta. The CurseForge workflow summary reports an accepted upload with the returned file ID, a skip when the secret is missing, or a failure that fails the upload step. [CurseForge Upload API](https://support.curseforge.com/support/solutions/articles/9000197321-curseforge-upload-api)

For local verification, run the tests and prepare artifacts with the checked-out TOC version:

```powershell
python -m unittest discover -s dev/tests -p test_release.py
python dev/prepare_release.py --tag v0.5.0 --curse-project-id 1787685 --output-dir dist
```

The preparation command writes the ZIP and `release-notes.md` locally and makes no network requests. The ZIP installs under a single `ForeverCharacterExport/` directory.
