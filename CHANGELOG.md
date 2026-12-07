# Changelog

## 1.0.0 (unreleased)

The first release of **Prosthetic Arms Plus**, for Barotrauma 1.15.34.1 with the Home & Harbor DLC. It is the two mods **Utility Arm Plus** (1.0.0, not released) and **Medic Arm** (0.1.0, not released) in one content package: one entry in the mod list, one Workshop item. The item ids and text keys are unchanged, and each arm does what it did, with three additions: the tool wheel now serves the utility arm too (a tap of its mode key cycles on key release; holding it opens the wheel), because the wheel works for every multi-mode arm in the package; every arm has the arm light (a flashlight mode, and beams on its tools fed by that flashlight's battery); and automatic hand serves every arm in the package.

### The bundle

- One package, `ProstheticArmsPlus`, named **Prosthetic Arms Plus**. Its filelist lists the old names **Utility Arm Plus** and **Medic Arm** in `altnames`, so a local copy also answers to them and saves made with the old mods keep loading. Don't enable an old copy next to it.
- One text file with both mods' texts, and one Lua start-up file (`Lua/Autorun/init.lua`) for the five Lua features, with one global table, `ProstheticArmsPlus`, and one log prefix, `[ProstheticArmsPlus]` (the tool wheel keeps `[ArmWheel]`). Each feature registers in the same game modes as before.
- One test command for the Lua (`lua tests/run_tests.lua`), one checker for the whole package (`python tests/check_xml.py`) and one unit-test command for it, with every test of both mods kept, plus checks for the bundle (the old names, the registered files, no id or text key defined twice) and a test that keeps the shared `armwheel.lua` unchanged.

### Utility Arm

- The Utility Arm prosthetic has three more modes: a plasma cutter (mode 4), a crowbar (mode 5) and the arm flashlight (mode 6). The worn Utility Arm gets them too.
- The plasma cutter uses the arm's welding tool art with the plasma cutter's own flame, light and sound. It takes an oxygen tank.
- The crowbar is held in the arm's hand and opens unpowered doors like a normal crowbar.
- The arm's description lists all six tools.
- With Lua For Barotrauma: Utility Arms that were already in a save get the new tools, also when a tool is out at the time: an arm saved without the mod gets all three, an arm saved by the earlier build of this mod (five tools) gets the flashlight. Not run in game yet for the flashlight.
- With Lua For Barotrauma: automatic hand. Picking up something that needs the arm's hand stows the tool, and the tool comes back when that hand is free.
- The DLC's welding tool (`utilityarm_weldingtool`) is overridden, as the DLC item plus only the arm light's beam (checked against the installed DLC).

### Medic Arm

- **Medic Arm**, an arm prosthetic that looks like the DLC's arm blade, tinted pale green. It has five modes: bare hand, bone saw, syringe gun (the regular one, one-handed), medicine pouch (one stack of medicine) and the arm flashlight.
- It is sold by the Descendants' medical merchant (base price 700, 20 reputation) and made at a Descendant fabricator from 3 titanium-aluminium alloy, 2 plastic and 2 rubber, with no research. It never spawns as loot.
- **Bone saw placement.** The first Medic Arm build was tested in game: the saw floated past the end of the arm, about a hand's length from the forearm. The hand now holds the saw just past its handle, sprite point (40, 16) instead of (8, 21), so the handle sits inside the forearm and only the blade shows (`handle1`/`handle2` `-6.88,-0.83`, was `-20.64,-2.98`).
- **Advanced Medic Arm.** A Medic Arm with the advanced syringe gun in mode 2 (two syringe slots), tinted pale blue, with the advanced syringe gun's **health scanner on the arm itself**: it works in every mode while the arm is worn, needs no battery, and is gone when the arm is taken off. The gun's own scanner is cleared, so gun mode does not show it twice. The regular Medic Arm has none. It is made at a medical fabricator from one Medic Arm and one Advanced Syringe Gun (a doctor talent item, so you need one first), and deconstructed into one Medic Arm. No store sells it; its base price is 1000.
- **Syringe gun mode hides the hand.** On both medic arms the hand is hidden in syringe gun mode, as in saw mode. The guns keep their pistol grips (`0,-7` and `-3,-13.5`): that grip already puts about 22 px of the gun back over the forearm, as the DLC's harpoon gun arm mounts its gun (23 px), so no shift is needed. Barrel and firing are unchanged. Not run in game yet.
- **Pouch icon.** The medicine pouch has an inventory icon, the game's belt of pouches (the toolbelt's and medicine belt's), so the hand slot no longer looks empty in pouch mode and the wheel shows it.
- **Surgery with the arm's saw** (needs Lua For Barotrauma; everything else works without it): with the health window open, double-click the saw in the arm's hand slot to apply it like a vanilla bone saw.
- **Automatic hand** (needs Lua For Barotrauma) on both medic arms, as on the utility arm: picking up something that needs the arm's hand stows the saw, gun or pouch, and it comes back when that hand is free. Medicine dragged onto the held pouch and syringes onto a held syringe gun still go into it, and saw surgery's double-click is never taken for a pickup. With a utility arm and a medic arm worn together, only the arm in the way stows. Not run in game yet.
- Docs: deconstructing or selling an arm destroys what its pouch and syringe gun hold (by the game's code), not leaving it on the floor.

### Diver's Arm

- **Diver's Arm**, a new arm prosthetic that looks like the DLC's Harpoon Gun Arm, tinted pale teal, with a hand: five modes, bare hand, harpoon gun (the DLC harpoon arm's own gun), diving knife, handheld sonar (battery-powered, as the vanilla one) and the arm flashlight. It has the arm light, automatic hand and the tool wheel. Not run in game yet.
- Made at a regular fabricator from one Harpoon Gun Arm, one diving knife and one handheld sonar (no research, no skill), deconstructed into one Harpoon Gun Arm. No store sells it; its base price is 1000. It never spawns as loot.
- With Mining Sonar Plus enabled, the arm's sonar is that mod's handheld sonar.
- **Automatic hand** leaves the tool out when another mod's pickup retry has already put the item in your hands (works alongside another mod that retries pickups).

### Arm light

- **Arm light, version 2.** The previous build put a battery-free light on each arm's forearm with an always-visible **Light** tick box. It was run in game once (single player): the tool wheel's light slice switched it (the one part of the light confirmed in game), but the tick box was always on screen, and the light pointed out of the forearm, bobbed with the arm and pointed straight up while cutting or welding. It is removed from every arm, with its tick box, texts and checks.
- **Flashlight mode.** Every arm's last mode is the shared **Arm Flashlight** (`armflashlight`, a variant of the vanilla flashlight in `Items/armlight.xml`): held in the arm's hand, it takes a battery cell by drag onto the held flashlight and lights and drains it like a vanilla flashlight (range 800, 0.2 condition per second). Needs no Lua.
- **Beams on the tools** (needs Lua For Barotrauma): every other tool but the DLC's screwdriver and wrench (which have no body to shine from) carries a beam, the flashlight's cone at 60% of its range (480), nested in the tool's holdable part so that it follows the tool's aim. Switched from the tool wheel's light slice, it lights the tool in the arm's hand, fed by the battery in the arm's flashlight at the flashlight's rate; no battery or an empty one puts it out, and a fresh one brings it back. Nothing lights in the bare hand. The switch is per arm, starts off and is not saved. In multiplayer the wheel sends the switch to the server as a LuaCs message; the server only switches an arm the sender's own character wears (`Lua/armlight.lua`).
- None of this version's light has been run in game.

### Tool wheel

- **Tool wheel** (needs Lua For Barotrauma on your own game). A tap of an arm's mode key still cycles, now on release; holding it opens a wheel around the cursor to pick any mode directly (and, in single player, switch the light). It works for every arm prosthetic with several modes: the utility arm, the medic arms, the DLC's arm blade and other mods' arms. `Lua/armwheel.lua` is written to be shared unchanged with other arm mods (newest copy wins). Multiplayer is not confirmed in game.
- **Version 2 of the wheel.** The first version was run once in single player: it opened and a mode could be picked, but it drew only thin lines, long overlapping names and no icons. Version 2 draws the approved design from the game's own art: a compact ring (about 300 px at normal interface scale, following the HUD scale) in the sonar display's band, pale line and tick marks, the sonar's line sprite as dividers, each tool's inventory icon in its slice and the game's hand slot icon for the bare hand, a green pip on the rim for the current mode, a soft dim just around the wheel, and only the highlighted name in the hub ("Cancel" in the centre), fitted inside the hub (one line, two, or the small font), in the game's heading and small fonts and its style colours. Slices show icons only: a tool with no picture gets the game's bag slot icon, and the light slice the flashlight's icon in green when on, dimmed when off (its name, from `armwheel.light.on` / `armwheel.light.off` or "Light: on/off", only in the hub). Nothing is shipped: the art is read from your install, and a piece that does not load is drawn with plain lines.
- **Icons fixed:** version 1 passed the `SpriteEffects` global, which is nil under LuaCs, so every icon draw failed; each slice now falls back on its own from the inventory icon to the sprite to a placeholder icon; a slice never shows text.
- **Short names:** the version-1 lookup was right; the game had been started before the mod's new texts were copied in. The lookup now also keeps the English names for players in other languages. Restart the game after updating the mod.
- A newer copy of the wheel turns an older one off and frees its cached sprites (`ArmWheel.release()`, added to the contract); an older copy that loads later steps aside.
- `tools/preview_wheel.ps1` draws offline previews of the wheel from your install (a development tool, not in the mod).
- **Version 3 of the wheel: light providers.** A mod can register a light provider (`ArmWheel.add_light_provider(name, { state, toggle })`), which the wheel asks whether an arm has a switchable light and whether it is on, and calls to switch it. The arm light uses it, so the light slice now also works in multiplayer for this mod's arms. Everything in the version-2 contract is unchanged, including an arm with its own LightComponents (single player). A newer copy keeps the older copy's providers. A provider's hint (the arm light's "no battery") dims the slice and shows in the hub.
