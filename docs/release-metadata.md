# Release Metadata

The supported target is WoW Forever 1.60.1 (`## Interface: 16001`). The release workflow uses CurseForge game version ID `17053` and validates its project ID against `## X-Curse-Project-ID: 1787685` in `addon/ForeverCharacterExport/ForeverCharacterExport.toc`.

## AddOn List and Icon

- `## Category: Utility` defines the English default; `Category-<locale>` provides localized category labels for each supported locale (including `enGB`).
- The main add-on declares an empty `## Group:`. If a separately installed module is added later, its TOC should declare `## Group: ForeverCharacterExport` using the exact parent folder name and casing.
- The AddOn List, minimap button, and AddOn Compartment share `Interface\AddOns\ForeverCharacterExport\icon`. The packaged ZIP ships a 128 × 128, 32-bit uncompressed `icon.tga` derived from `assets/curseforge/logo_transparent.png` with an 8 px transparent margin.
- Metadata and compartment behavior are cross-checked against the local Blizzard UI reference in `references/upstream-71139/` (see `references/sources.json`).

## Changelog and Packaging

For a release tag such as `v0.6.0`:

1. `## Version:` in the TOC must be `0.6.0`.
2. `CHANGELOG.md` must contain exactly one top-level ATX heading `## 0.6.0` (including any prerelease suffix) with a non-blank body. Subsections inside the notes must use level-three (`###`) or deeper headings.

The tag workflow first runs a read-only verification job on Ubuntu 24.04 / CPython 3.12.8: Lua 5.1 syntax, Luacheck, mocked TOC/UI/collector contracts, and offline release/ZIP unit tests. Publishing requires that job to pass; its steps do not receive the CurseForge secret. Its Lupa 2.6 wheel is hash-locked for Linux x86-64 and its Luacheck 1.2.0 checkout is fixed at `cc089e3f65acdd1ef8716cc73a3eca24a6b845e4`. Lint checks string sources directly, without launching the Luacheck CLI.

After verification, `.github/workflows/release.yml` runs `dev/prepare_release.py` on pushed `v*` tags and rejects missing, duplicate, or blank changelog sections or mismatched metadata before publishing. The release ZIP omits Lua source comments while preserving strings and source line numbers; the checkout, TOC, XML, icon, and LICENSE are not modified. GitHub Releases and CurseForge receive the same ZIP and Markdown body. A hyphenated prerelease tag (e.g., `v0.6.0-beta.1`) publishes as a GitHub prerelease and a CurseForge `beta`.

## Local Release Verification

Run the release unit tests and build local artifacts without making network requests:

```powershell
python -m unittest discover -s dev/tests -p test_release.py
python dev/prepare_release.py --tag v0.6.0 --curse-project-id 1787685 --output-dir dist
```

This writes `ForeverCharacterExport-<version>.zip` (installing under a single `ForeverCharacterExport/` root folder) and `release-notes.md` into `dist/`.
