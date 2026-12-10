# Publishing to the Steam Workshop

The in-game steps for Barotrauma 1.15.34.1. UI names in quotes are the game's English texts, cited as
`EnglishVanilla.xml:<line>` (in `<Barotrauma>/Content/Texts/English/`). Code references are to the game
source (`Barotrauma/BarotraumaClient/ClientSource/...`). Names marked *(Steam)* are Steam's own web pages,
not game texts.

Prosthetics Plus is one package with no add-ons, and it is original work, so there is no author to notify.
It replaces Utility Arm Plus and Medic Arm, which were never published: there is no older Workshop item to
update or retire.

## Before you start

- [ ] The in-game test of the bundle passed ([TESTING.md](../../TESTING.md); the Utility Arm Plus part passed in
  single player on 1.15.34.1 before the bundle).
- [ ] The preview image is `docs/workshop/previews/prosthetics-plus.png` (512x512, under 1 MB:
  `Steam/Workshop.cs:19`; `EnglishVanilla.xml:230`). Rebuild it with `pwsh tools/make_preview.ps1` if
  you want to change it.
- [ ] Copy `ProstheticsPlus/` from the repo's `main` into `<Barotrauma>/LocalMods/ProstheticsPlus/`,
  replacing the old copy completely. Remove any `LocalMods/UtilityArmPlus/`, `LocalMods/MedicArm/` or `LocalMods/ProstheticArmsPlus/` folder.

### Two things the publish button does to the filelist

- **The Title becomes the package name.** The Title box starts with the package name
  (`PublishTab.cs:221`), and the published copy's filelist gets `name` = the Title
  (`Steam/Workshop.cs:219-225`). Leave the Title exactly as the package name: `Prosthetics Plus`.
- **The LocalMods filelist is rewritten.** After a publish the game saves the LocalMods filelist again
  with the new `steamworkshopid` (`PublishTab.cs:590-596`), and sets `gameversion` to the running game
  (`ContentManagement/ContentPackage/ModProject.cs:225-255`). So copy back only the `steamworkshopid`
  attribute, never the whole file.

### The old names (`altnames`)

The repo's filelist has `altnames="Prosthetic Arms Plus,Utility Arm Plus,Medic Arm"`: the game reads it as a comma-separated
list, trimmed (`ContentPackage.cs:444-445`, `Serialization/XMLExtensions.cs:316`), and a package answers to
any of those names exactly (`ContentPackage.cs:546`), so a save or server list that names an old package
finds this one.

- **The LocalMods copy keeps them.** The publish button's rewrite carries the package's alternative names
  over (`ModProject.cs:109`) and writes them back as `altnames` (`ModProject.cs:238`).
- **A Workshop install drops them.** When the game installs a Workshop item it removes every attribute of
  the copied filelist and writes its own: `name`, `steamworkshopid`, `corepackage`, `modversion`,
  `gameversion`, `installtime`, and `altnames` set to the package's folder or name only when that differs
  from the item's title (`Steam/Workshop.cs:493-506`). So subscribers get no `Prosthetic Arms Plus`,
  `Utility Arm Plus` or `Medic Arm` alias; the old names only help local copies. That is why the page and the README tell
  players not to enable an old copy, and that the item ids are unchanged (saves keep their arms).

## 1. Publish as Hidden

1. Main menu: "Mods" (`settingstab.mods`, `EnglishVanilla.xml:177`; `MainMenuScreen.cs:378-379`).
2. The "Publish" tab (`workshopmenutab.publish`, `EnglishVanilla.xml:277`).
3. Under "Not published" (`EnglishVanilla.xml:285`), select **Prosthetics Plus**.

## 2. Fill in the form

| Field | Text key | Value |
|---|---|---|
| "Preview Image", "Browse..." | `EnglishVanilla.xml:205-206` | `docs/workshop/previews/prosthetics-plus.png` |
| "Title" | `EnglishVanilla.xml:201` | Leave it: `Prosthetics Plus` |
| "Description" | `EnglishVanilla.xml:202` | Paste all of `docs/workshop/prosthetics-plus.bbcode` |
| "Mod version" | `EnglishVanilla.xml:283` | Check it reads the filelist's `modversion` (the game may raise it when you publish; then copy the new number back into the repo's `filelist.xml` and `Lua/Autorun/init.lua`) |
| "Change note" | `EnglishVanilla.xml:211` | The newest section of `CHANGELOG.md`, without the `#` marks |
| "Tags" | `EnglishVanilla.xml:240`, `9471-9472` | "Item", "Equipment" |
| "Visibility" | `EnglishVanilla.xml:259`, `263` | "Hidden" |

The tags must come from the game's list (`Steam/Workshop.cs:25-50`). Then press "Publish item"
(`EnglishVanilla.xml:215`). On success the game says "... is now available in the Steam Workshop!"
(`EnglishVanilla.xml:227`). If the item needs the Workshop legal agreement, the game opens it in the
Steam overlay (`PublishTab.cs:600-603`); accept it.

## 3. Copy the Workshop id back to the repo

Done on 2026-12-08: the item is Workshop id `3853019943`, published as Hidden, and the repo filelist carries it.
Later builds ship as updates to this item (section 8); keep the id in `LocalMods` on every copy.

Open `<Barotrauma>/LocalMods/ProstheticsPlus/filelist.xml` and copy its `steamworkshopid="..."`
attribute into `ProstheticsPlus/filelist.xml` in the repo, on the `<contentpackage>` element. Change
nothing else in the repo copy. Commit it on a branch and open a draft PR, as for any change. Without the
id in LocalMods, a later publish makes a new Workshop item instead of updating this one.

Add the Workshop link to `README.md` in the same change.

## 4. Required items on Steam

On the item's Steam page, use "Add/Remove Required Items" *(Steam)* to add
[Lua For Barotrauma](https://steamcommunity.com/sharedfiles/filedetails/?id=2559634234) only if you want
Steam to prompt subscribers for it. It is optional for this mod (new arms work without it), so leaving
it off is also right; the description already explains it (everything but the seven Lua features works
without it). The DLC cannot be listed there; the
description says it is required.

## 5. Subscribe test

1. "Mods", then "Installed mods" (`EnglishVanilla.xml:275`). Disable the LocalMods copy first.
2. The game downloads and installs the Workshop copy right after the publish (`PublishTab.cs:544-584`),
   so it should already be listed. Subscribe on Steam only if it is missing (the owner can see Hidden
   items). Enable the Workshop copy.
3. Start a round and check the console shows `[ProstheticsPlus] auto hand on`,
   `[ProstheticsPlus] arm saw surgery on (v1.0.3): ...`, `[ProstheticsPlus] weapon mount on`,
   `[ProstheticsPlus] arm depth on`, `[ArmWheel] tool wheel on (v4): ...` and
   `[ProstheticsPlus] loaded (v1.0.3)`, with no `arm light off` line; that a Utility Arm cycles through
   seven modes and its description lists six tools, that a Medic Arm and a Diver's Arm each cycle
   through five, and that a Security Arm with nothing mounted cycles through three. The mod list shows one entry, **Prosthetics Plus**.
4. Disable the Workshop copy and enable the LocalMods copy again for development.

## 6. Switch to Public

Set the item's visibility to Public on its Steam page *(Steam)*, or in the game: "Publish" tab, select
the item under "Published" (`EnglishVanilla.xml:284`), "Visibility" "Public" (`EnglishVanilla.xml:261`),
then "Update" (`EnglishVanilla.xml:314`).

## 7. Mod Support Bot

Give Mod Support Bot the Workshop link.

## 8. Updating later

1. Bump `modversion` in `ProstheticsPlus/filelist.xml` and `ProstheticsPlus.VERSION` in
   `ProstheticsPlus/Lua/Autorun/init.lua` (the load lines and the suites in `tests/lua/` quote it). Add
   a `CHANGELOG.md` entry. Never change `Lua/armwheel.lua` here alone: it is shared with other arm mods, and
   `tests/test_bundle.py` pins its hash.
2. Run the tests (`README.md`, Development), then copy the package to `LocalMods/` as before, keeping
   the `steamworkshopid` on its filelist.
3. "Mods", "Publish" tab, select the item under "Published". Check "Mod version": the game adds 1 to the
   last number when the version equals the Workshop copy's (`PublishTab.cs:249-254`). Paste the new
   CHANGELOG entry as the "Change note". If `docs/workshop/prosthetics-plus.bbcode` changed, paste all of it
   into "Description" (`EnglishVanilla.xml:202`), as in section 2. Press "Update" (`EnglishVanilla.xml:314`).
4. After a game or DLC update, run `python tests/check_xml.py` first: it fails when one of the DLC items this
   mod overrides no longer matches this mod's copy: the Utility Arm and its welding tool, and the Flamer, HMG,
   Kinetic Hammer, Armblade and Propulsion arms and their flamer, HMG, kinetic hammer, armblade and
   propulsor.
