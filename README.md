# Utility Arm Plus

A Barotrauma mod that gives the Home & Harbor DLC's **Utility Arm** prosthetic two more tools: a **plasma cutter** and a **crowbar**. The arm keeps its screwdriver, wrench and welding tool, so it now cycles through six modes.

Tested in game on Barotrauma 1.15.34.1 in single player, with no issues found. Multiplayer has not been played yet; [TESTING.md](TESTING.md) is the check list.

## Requirements

- Barotrauma **1.15.34.1** with the **Home & Harbor** DLC. The mod reuses the DLC's arm art and needs it to load.
- **Lua For Barotrauma (LuaCs)**, Workshop id 2559634234, to upgrade arms that already exist in a save and for the [automatic hand](#automatic-hand). Lua only; "Enable CSharp" can stay off.
  - Without LuaCs, every new arm (bought, crafted, found or spawned after you enable the mod) still has all six modes. Arms that were already in your save keep their four modes, and picking things up works as in the DLC (switch to the bare hand first).

## Install

Copy the `UtilityArmPlus` folder into `<Barotrauma install>\LocalMods\UtilityArmPlus`. Then, in **Settings → Mods**, enable **Utility Arm Plus**, and enable **Lua For Barotrauma** too if you have it.

## Modes

Cycle with the arm's mode keys, as in the DLC (the previous/next fire mode keys, one for each arm).

| Mode | Tool |
|---|---|
| 0 | Bare hand |
| 1 | Screwdriver |
| 2 | Wrench |
| 3 | Welding tool |
| 4 | **Plasma cutter**: looks like the arm's welding tool, with the plasma cutter's purple flame. It cuts walls and unwelds doors like a vanilla plasma cutter, and needs an **oxygen tank** inside, just as the vanilla one does. Never put a welding fuel tank in it: as with the vanilla plasma cutter, a welding fuel tank explodes when you use the cutter. |
| 5 | **Crowbar**: a small crowbar that pops out into the arm's hand; the hand stays visible, gripping it. It pries open unpowered doors, like a vanilla crowbar. |

The two new tools are part of the arm. You can't drop or sell them, and they disappear if they ever end up outside the arm.

## Arms from an existing save

The game puts an arm's tools in it only once, when the arm is first made, so arms saved before you enabled the mod have no room for the new tools by themselves. With LuaCs, the mod adds them within a couple of seconds of the round starting, wherever the arm is:

- An arm in bare hand mode, or not worn, simply gets the tools.
- A worn arm with a tool out is switched to the bare hand for a moment, gets the tools, and is then switched back to the tool you had out. If that does not work (the console says `a tool is out of the arm; ...`), switch to the bare hand yourself and it is upgraded then.

The console (F3) shows `[UtilityArmPlus] utilityarmprosthetic #<id>: added plasma cutter and crowbar; ...`, ending with either `the new modes are ready.` (cycle to modes 4 and 5 right away) or `the new modes appear after the next save and reload.` (save, quit to the menu and load the save again). An arm that already has all five tools is never given more, even when its plasma cutter or crowbar is the tool in your hand.

## Automatic hand

With LuaCs, the arm gets out of the way when you pick something up. If you try to pick up something that needs the arm's hand (a crate, or a one-handed item when your other hand is full) while one of the arm's tools is out, the arm stows the tool, you pick the item up, and once that hand is free again (you put the item down or away) the arm switches back to the tool you had out. In single player, dragging an item onto the arm's hand slot in your inventory, or equipping one from the quick-use buttons, stows the tool the same way.

- Only the utility arm whose tool is in the way stows it: an arm blade or other prosthetic, and a second utility arm whose hand the item does not need, keep their tools out.
- It does nothing for bots, for items that would have gone somewhere else anyway (a free inventory slot, your other hand, or a diving suit you wear with Select, which goes in the suit slot), and for handcuffs, which keep their vanilla handling. A diving suit you *carry* with Use needs both hands, so the arm stows its tool for it and takes it back when you put the suit down.
- With a utility arm on each arm, a one-handed item frees one hand only (the other arm keeps its tool); something that needs both hands, like a crate, frees both.
- Dragging an oxygen tank onto the held plasma cutter (or a fuel tank onto the held welding tool) still puts the tank into the tool, as in the DLC.
- The switch back is only for a character you control: if you switch to another crew member while carrying, the first character's arm stays in the bare hand.
- If you pick a mode yourself while carrying, take the arm off, or die, the arm stays as you left it. A new round, or a save and reload while you carry the item, also forgets the switch back; the arm then stays in the bare hand until you pick a mode.
- **Multiplayer:** the server handles picking things up from the floor, so that works for every player when the server has LuaCs and the mod. Dragging an item onto the arm's hand slot, or the quick-use equip, works in single player only for now: in multiplayer your game decides those first, and the server would refuse a tool that only your game had stowed, so the mod leaves them as in the DLC (switch to the bare hand first).
- The console says `[UtilityArmPlus] auto hand on` at load. If something in the game does not behave as the mod expects, it says `auto hand off: <reason>` once and turns only this feature off; upgrading old arms keeps working.

## Removing the mod

Take the oxygen tank out of the arm's plasma cutter first, or it is lost with the cutter. When the mod is disabled, the plasma cutter and crowbar vanish from every arm and the arm goes back to its four DLC modes.

## Compatibility

- Any other mod that also overrides the DLC's `utilityarmprosthetic` conflicts with this one; only one of the two arms can be active, and the load order decides which (the mod higher in the list wins). If the other mod's arm wins and has fewer than five tool slots, this mod's Lua leaves arms alone and says so in the console.
- The DLC's worn utility arm (`utilityarmprosthetic_damaged`) is a variant of the arm, so it gets the six modes too.
- If a DLC update changes the utility arm, this mod's copy of it stays as it is until the mod is updated. `tests/check_xml.py` detects that.

## Multiplayer

The server (or the host's game) adds the tools. Every player needs the mod; LuaCs is needed on the server for old arms. A joined client's console says `auto hand on (multiplayer client: the server handles pickups)` and `loaded (..., multiplayer client): the server upgrades the arms.` See [Automatic hand](#automatic-hand) for how it behaves in multiplayer.

## Development

- `UtilityArmPlus/` is the mod package: items in `Items/utilityarm.xml` (the arm override and the two tools), texts in `Texts/English.xml` (the two tools, and the arm's description listing five tools), Lua in `Lua/Autorun/init.lua` (start-up and hooks), `Lua/core.lua` (the upgrade of saved arms) and `Lua/autohand.lua` (the automatic hand). The Lua files are not listed in `filelist.xml`; LuaCs runs `Lua/Autorun` by itself.
- Lua tests: `lua tests/run_tests.lua` (Lua 5.2+) loads the real Lua against stub game globals.
- XML check: `python tests/check_xml.py` checks the mod against your install (set `BAROTRAUMA_DIR`, or pass `--game-dir`, if the game is not in `D:/Steam Library/steamapps/common/Barotrauma`). It also fails when the installed DLC arm no longer matches this mod's copy.
- Its own tests: `python -m unittest discover -s tests -p "test_*.py"` (pytest works too).
- Lint: `luacheck UtilityArmPlus/Lua tests/run_tests.lua` (config in `.luacheckrc`).
- Coding standards: [STANDARDS.md](STANDARDS.md). Target Lua 5.2 semantics (MoonSharp).
- In-game test script: [TESTING.md](TESTING.md).
- Steam Workshop: the page text, the preview image and the publishing steps are in [docs/workshop/](docs/workshop/PUBLISHING.md). `pwsh tools/make_preview.ps1` rebuilds the preview from your install. Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## License

MIT, see [LICENSE](LICENSE). The MIT license covers this mod's code and XML. The mod ships no art: it uses the Home & Harbor DLC's arm art and the game's crowbar art from your own install. The Workshop preview image in `docs/workshop/previews/` is drawn from the game's and the DLC's sprites, which belong to their owners; it is not part of the mod package and not covered by the MIT license.
