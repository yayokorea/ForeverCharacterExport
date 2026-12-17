<p align="center">
  <img src=".github/images/logo.png" width="112" height="112" alt="Forever Character Export logo">
</p>
<h1 align="center">Forever Character Export</h1>
<p align="center">A plain-text character sheet for WoW Forever 1.60.1.</p>
<p align="center">
  <a href="https://github.com/yayokorea/ForeverCharacterExport/releases/latest"><img src="https://img.shields.io/github/v/release/yayokorea/ForeverCharacterExport?style=flat-square&amp;label=release&amp;color=236b88" alt="Latest GitHub release"></a>
  <a href="https://www.curseforge.com/wow/addons/forever-character-export"><img src="https://img.shields.io/badge/CurseForge-Download-d44816?style=flat-square&amp;logo=curseforge&amp;logoColor=white" alt="Download on CurseForge"></a>
</p>

Send your gear and talents to a guildmate for a second opinion, paste your quest log into an AI chat to plan your next route, or keep a record of your character as you level. You choose which sections to copy.

## Your first export

1. **Install.** Quit WoW, download the add-on ZIP from [CurseForge](https://www.curseforge.com/wow/addons/forever-character-export), and extract its `ForeverCharacterExport` folder into the Forever client's `Interface/AddOns/` directory. Restart the game.
2. **Open the report.** Type `/fce` in chat or click the minimap button. The **Result** tab builds a report for the character you're playing.
3. **Copy it.** Click **Select Text (Ctrl+C)**, then press `Ctrl+C`. Paste the text into your notes or a chat. Nothing is posted for you.

## Reading and sharing a report

For a gear check, open **Sections** and leave only **Equipment** enabled. For a broader snapshot, choose **Compact**, **Standard**, or **Full**. Return to **Result** and click **Refresh** after changing what you want to include.

Bank contents are current when the bank is open. With the bank closed, the report shows the last capture and its timestamp, if one exists. Data the add-on hasn't seen is marked as unread, not empty. Report headings are in English; item and quest names keep the game's language.

## Reference

- [In-game screenshots](https://www.curseforge.com/wow/addons/forever-character-export/gallery)
- [How reports work: sections, status labels, and saved data](docs/architecture.md)
- [Testing in the client](docs/game-validation.md) · [Packaging a release](docs/release-metadata.md)
- [Changelog](CHANGELOG.md) · [MIT license](LICENSE)
