# Publishing to the Steam Workshop

The in-game steps for Barotrauma 1.15.34.1. UI names in quotes are the game's English texts, cited as
`EnglishVanilla.xml:<line>` (in `<Barotrauma>/Content/Texts/English/`). Code references are to the game
source (`Barotrauma/BarotraumaClient/ClientSource/...`). Names marked *(Steam)* are Steam's own web pages,
not game texts.

Utility Arm Plus is one package with no add-ons, and it is original work, so there is no author to notify.

## Before you start

- [x] The in-game test passed (single player, 1.15.34.1).
- [ ] The preview image is `docs/workshop/previews/utility-arm-plus.png` (512x512, under 1 MB:
  `Steam/Workshop.cs:19`; `EnglishVanilla.xml:230`). Rebuild it with `pwsh tools/make_preview.ps1` if
  you want to change it.
- [ ] Copy `UtilityArmPlus/` from the repo's `main` into `<Barotrauma>/LocalMods/UtilityArmPlus/`,
  replacing the old copy completely.

### Two things the publish button does to the filelist

- **The Title becomes the package name.** The Title box starts with the package name
  (`PublishTab.cs:221`), and the published copy's filelist gets `name` = the Title
  (`Steam/Workshop.cs:219-225`). Leave the Title exactly as the package name: `Utility Arm Plus`.
- **The LocalMods filelist is rewritten.** After a publish the game saves the LocalMods filelist again
  with the new `steamworkshopid` (`PublishTab.cs:590-596`), and sets `gameversion` to the running game
  (`ContentManagement/ContentPackage/ModProject.cs:225-255`). So copy back only the `steamworkshopid`
  attribute, never the whole file.

## 1. Publish as Hidden

1. Main menu: "Mods" (`settingstab.mods`, `EnglishVanilla.xml:177`; `MainMenuScreen.cs:378-379`).
2. The "Publish" tab (`workshopmenutab.publish`, `EnglishVanilla.xml:277`).
3. Under "Not published" (`EnglishVanilla.xml:285`), select **Utility Arm Plus**.

## 2. Fill in the form

| Field | Text key | Value |
|---|---|---|
| "Preview Image", "Browse..." | `EnglishVanilla.xml:205-206` | `docs/workshop/previews/utility-arm-plus.png` |
| "Title" | `EnglishVanilla.xml:201` | Leave it: `Utility Arm Plus` |
| "Description" | `EnglishVanilla.xml:202` | Paste all of `docs/workshop/utility-arm-plus.bbcode` |
| "Mod version" | `EnglishVanilla.xml:283` | Check it reads `1.0.0`, the filelist's `modversion` |
| "Change note" | `EnglishVanilla.xml:211` | The 1.0.0 section of `CHANGELOG.md`, without the `#` marks |
| "Tags" | `EnglishVanilla.xml:240`, `9471-9472` | "Item", "Equipment" |
| "Visibility" | `EnglishVanilla.xml:259`, `263` | "Hidden" |

The tags must come from the game's list (`Steam/Workshop.cs:25-50`). Then press "Publish item"
(`EnglishVanilla.xml:215`). On success the game says "... is now available in the Steam Workshop!"
(`EnglishVanilla.xml:227`). If the item needs the Workshop legal agreement, the game opens it in the
Steam overlay (`PublishTab.cs:600-603`); accept it.

## 3. Copy the Workshop id back to the repo

Open `<Barotrauma>/LocalMods/UtilityArmPlus/filelist.xml` and copy its `steamworkshopid="..."`
attribute into `UtilityArmPlus/filelist.xml` in the repo, on the `<contentpackage>` element. Change
nothing else in the repo copy. Commit it on a branch and open a draft PR, as for any change. Without the
id in LocalMods, a later publish makes a new Workshop item instead of updating this one.

Add the Workshop link to `README.md` in the same change.

## 4. Required items on Steam

On the item's Steam page, use "Add/Remove Required Items" *(Steam)* to add
[Lua For Barotrauma](https://steamcommunity.com/sharedfiles/filedetails/?id=2559634234) only if you want
Steam to prompt subscribers for it. It is optional for this mod (new arms work without it), so leaving
it off is also right; the description already explains it. The DLC cannot be listed there; the
description says it is required.

## 5. Subscribe test

1. "Mods", then "Installed mods" (`EnglishVanilla.xml:275`). Disable the LocalMods copy first.
2. The game downloads and installs the Workshop copy right after the publish (`PublishTab.cs:544-584`),
   so it should already be listed. Subscribe on Steam only if it is missing (the owner can see Hidden
   items). Enable the Workshop copy.
3. Start a round and check the console shows `[UtilityArmPlus] loaded (v1.0.0)` and
   `[UtilityArmPlus] auto hand on`, that a Utility Arm cycles through six modes, and that the arm's
   description lists five tools.
4. Disable the Workshop copy and enable the LocalMods copy again for development.

## 6. Switch to Public

Set the item's visibility to Public on its Steam page *(Steam)*, or in the game: "Publish" tab, select
the item under "Published" (`EnglishVanilla.xml:284`), "Visibility" "Public" (`EnglishVanilla.xml:261`),
then "Update" (`EnglishVanilla.xml:314`).

## 7. Mod Support Bot

Give Mod Support Bot the Workshop link.

## 8. Updating later

1. Bump `modversion` in `UtilityArmPlus/filelist.xml` and `UtilityArmPlus.VERSION` in
   `UtilityArmPlus/Lua/Autorun/init.lua` (the load line and `tests/run_tests.lua` quote it). Add a
   `CHANGELOG.md` entry.
2. Run the tests (`README.md`, Development), then copy the package to `LocalMods/` as before, keeping
   the `steamworkshopid` on its filelist.
3. "Mods", "Publish" tab, select the item under "Published". Check "Mod version": the game adds 1 to the
   last number when the version equals the Workshop copy's (`PublishTab.cs:249-254`). Paste the new
   CHANGELOG entry as the "Change note" and press "Update" (`EnglishVanilla.xml:314`).
4. After a game or DLC update, run `python tests/check_xml.py` first: it fails when the DLC's Utility
   Arm no longer matches this mod's copy.
