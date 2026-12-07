# Changelog

## 1.0.0 (unreleased)

The first release of **Prosthetic Arms Plus**, for Barotrauma 1.15.34.1 with the Home & Harbor DLC. It is the two mods **Utility Arm Plus** (1.0.0, not released) and **Medic Arm** (0.1.0, not released) in one content package: one entry in the mod list, one Workshop item. The item ids and text keys are unchanged, and each arm does what it did, with one addition: the tool wheel now serves the utility arm too (a tap of its mode key cycles on key release; holding it opens the wheel), because the wheel works for every multi-mode arm in the package.

### The bundle

- One package, `ProstheticArmsPlus`, named **Prosthetic Arms Plus**. Its filelist lists the old names **Utility Arm Plus** and **Medic Arm** in `altnames`, so a local copy also answers to them and saves made with the old mods keep loading. Don't enable an old copy next to it.
- One text file with both mods' texts, and one Lua start-up file (`Lua/Autorun/init.lua`) for the four Lua features, with one global table, `ProstheticArmsPlus`, and one log prefix, `[ProstheticArmsPlus]` (the tool wheel keeps `[ArmWheel]`). Each feature registers in the same game modes as before.
- One test command for the Lua (`lua tests/run_tests.lua`), one checker for the whole package (`python tests/check_xml.py`) and one unit-test command for it, with every test of both mods kept, plus checks for the bundle (the old names, the registered files, no id or text key defined twice) and a test that keeps the shared `armwheel.lua` unchanged.

### Utility Arm

- The Utility Arm prosthetic has two more modes: a plasma cutter (mode 4) and a crowbar (mode 5). The worn Utility Arm gets them too.
- The plasma cutter uses the arm's welding tool art with the plasma cutter's own flame, light and sound. It takes an oxygen tank.
- The crowbar is held in the arm's hand and opens unpowered doors like a normal crowbar.
- The arm's description lists all five tools.
- With Lua For Barotrauma: Utility Arms that were already in a save get the two new tools, also when a tool is out at the time.
- With Lua For Barotrauma: automatic hand. Picking up something that needs the arm's hand stows the tool, and the tool comes back when that hand is free.

### Medic Arm

- **Medic Arm**, an arm prosthetic that looks like the DLC's arm blade, tinted pale green. It has four modes: bare hand, bone saw, syringe gun (the regular one, one-handed) and medicine pouch (one stack of medicine).
- It is sold by the Descendants' medical merchant (base price 700, 20 reputation) and made at a Descendant fabricator from 3 titanium-aluminium alloy, 2 plastic and 2 rubber, with no research. It never spawns as loot.
- **Bone saw placement.** The first Medic Arm build was tested in game: the saw floated past the end of the arm, about a hand's length from the forearm. The hand now holds the saw just past its handle, sprite point (40, 16) instead of (8, 21), so the handle sits inside the forearm and only the blade shows (`handle1`/`handle2` `-6.88,-0.83`, was `-20.64,-2.98`).
- **Advanced Medic Arm.** A Medic Arm with the advanced syringe gun in mode 2 (two syringe slots, built-in health scanner), tinted pale blue. It is made at a medical fabricator from one Medic Arm and one Advanced Syringe Gun (a doctor talent item, so you need one first), and deconstructed into one Medic Arm. No store sells it; its base price is 1000.
- **Arm light.** Both medic arms have a light in the forearm that needs no battery, switched with a **Light** tick box shown while the arm is worn (no Lua; in multiplayer it syncs by the game's own tick-box sync, not yet tried in game). It is the vanilla flashlight's cone at 60% of its range (480 against 800). It starts off, keeps its setting through mode switches, taking the arm off and on, and saves, and goes dark when the arm is not worn; dropping the arm switches it off.
- **Surgery with the arm's saw** (needs Lua For Barotrauma; everything else works without it): with the health window open, double-click the saw in the arm's hand slot to apply it like a vanilla bone saw.
- Docs: deconstructing or selling an arm destroys what its pouch and syringe gun hold (by the game's code), not leaving it on the floor.

### Tool wheel

- **Tool wheel** (needs Lua For Barotrauma on your own game). A tap of an arm's mode key still cycles, now on release; holding it opens a wheel around the cursor to pick any mode directly (and, in single player, switch the light). It works for every arm prosthetic with several modes: the utility arm, the medic arms, the DLC's arm blade and other mods' arms. `Lua/armwheel.lua` is written to be shared unchanged with other arm mods (newest copy wins). Multiplayer is not confirmed in game.
