# Diver's Arm

The **Diver's Arm Prosthetic** rebuilds the Home & Harbor DLC **Harpoon Gun Arm Prosthetic** with a working hand, a pale teal tint, a forearm cut at the wrist, a permanent wrist sonar display on the forearm, and six modes.

## Modes

| Mode | Tool name | What it does | Power or ammo |
|---|---|---|---|
| 0 | Bare hand | Normal empty hand. | None |
| 1 | Diver's Arm (Harpoon Gun) | One-handed harpoon gun. Hand is hidden. Has a gun slot with LuaCs. | Up to 6 Harpoons; arm battery for coil-rifle mode |
| 2 | Diver's Arm (Diving Knife) | Standard diving knife in the arm's hand. | None |
| 3 | Diver's Arm (Sonar) | Wrist-mounted handheld sonar. Hand stays empty. | Arm battery (LuaCs) or own Battery Cell |
| 4 | Arm Flashlight | One-handed flashlight (range 800). Holds the arm's battery. | Battery Cell or Fulgurium Battery Cell |
| 5 | Diver's Arm (Flare Launcher) | Launches flares and glowsticks (firing needs LuaCs). Hand is hidden. | 2 slots x 8 flares or glowsticks |

## How to get it

- **Buy:** Not sold in stores. Can be sold for a base price of 1000 marks (store adjusts price).
- **Fabricate:** Made at a regular **Fabricator** with no research needed.
  - Ingredients: 1 undamaged **Harpoon Gun Arm Prosthetic** (the DLC item; **Crude Harpoon Gun Arm Prosthetic** does not work), 1 undamaged **Diving Knife**, and 1 undamaged **Handheld Sonar**.
  - Skill: Weapons 50 (base time 20 seconds; faster above 50, slower below, and higher skill raises [Quality](Quality.md)).
- **Deconstruct:** 15 seconds into 1 **Harpoon Gun Arm Prosthetic**. The diving knife and handheld sonar are not returned.
- **Loot:** Never appears as loot.

Before crafting or deconstructing:

- Empty all ingredients first. Spears left in the Harpoon Gun Arm are destroyed on craft; a battery in the Handheld Sonar drops loose at the fabricator.
- Take off a worn Harpoon Gun Arm before crafting, or put the ingredient arm into the fabricator's input slots. If the fabricator takes a worn Harpoon Gun Arm, its gun can be left stuck in your hand.
- Empty the arm's spears, flares, stored gun, and batteries before deconstructing or selling. With LuaCs, an arm holding a stored gun or loaded flares cannot be deconstructed or sold.

## How to use it

1. Install the arm on a missing left or right forearm in the health window (tick **Augments and prostheses**).
2. Switch modes with Previous Fire Mode (left arm) or Next Fire Mode (right arm), or hold the key for the [Tool Wheel](Tool-Wheel.md) with LuaCs.
3. With LuaCs, an older 4-tool Diver's Arm saved before the flare launcher existed receives the flare launcher as mode 5 shortly after round start.

### Harpoon gun and the gun slot

Mode 1 works like the DLC Harpoon Gun Arm: it fires one-handed, holds 6 harpoons, and needs no Weapons skill.
Its vanilla flashlight slot is replaced by a **gun slot** (slot 1), which shows a faint Harpoon Gun hint.

The gun slot requires LuaCs (in multiplayer, on the server and every player's game). Without LuaCs, the slot accepts nothing while spears load normally.

- **Accepted items:** 1 real **Harpoon Gun** or 1 real **Harpoon Coil-Rifle** (exact items only; modded variants do not fit). Drag it into or out of slot 1 while mode 1 is out. The stored gun itself is not modified.
- **Nothing stored:** Uses the arm's [Quality](Quality.md) and plain harpoon gun stats (launch impulse 20, reload 1.75 s, spread 1° or 10° unskilled).
- **Harpoon Gun stored:** Takes the stored gun's quality level. Firing stats stay plain. Needs no battery.
- **Harpoon Coil-Rifle stored:** Takes the stored coil-rifle's quality level. While the arm's flashlight holds a charged battery, the arm gun switches to coil-rifle firing, look, and sounds:
  - Launch impulse 30, charge time 0.25 seconds (clicks shorter than 0.25 s do not fire), reload 1.5 seconds, damage multiplier 1.25, spread 0.2° (5° unskilled).
  - Draws dark grey with the coil-rifle's orange and green slats (the flare launcher matches this look).
  - Uses 8.3 charge per shot from the arm's battery, scaled by arm quality share (see [Arm Light and Battery](Arm-Light-and-Battery.md)): at Normal quality a 100-charge Battery Cell gives 12 full shots plus 1 final shot (13 total, since any remaining charge counts); at Masterwork it takes 4.15 per shot (about 24 shots). A Fulgurium Battery Cell has 200 charge for double the shots.
  - When the battery empties, is removed, or flashlight mode is out, the gun returns to plain firing and plain look while keeping the coil-rifle's quality.
- **Spears in the stored gun:** The arm gun fires its own 6 spears first, then fires any spears stored inside the slotted gun.
- **Safety:** Take a stored gun out before turning off LuaCs or removing the mod. Without LuaCs the slot closes on load and a stored gun on a worn or carried arm can be lost.

### Flare launcher

Mode 5 uses the arm's harpoon gun barrel to launch light sources. Loading and unloading work without LuaCs; **firing requires LuaCs** (in multiplayer, on the server only).

- **Loading:** 2 slots holding up to 8 items each. Accepts **Flare**, **Alien Flare**, **Glowstick**, and (if EK Utility is installed, optional) EK Utility chemlights and electro flares.
- **Visual cue:** The next item to fire shows sticking out of the muzzle (slot 0 first, then slot 1). A Flare or Alien Flare lit before loading shows light, smoke, and underwater bubbles at the muzzle while held.
- **Firing:** Hold Aim and press or hold Shoot; the item launches on release of Shoot.
  - Tap launch speed: 4.0 (short lob).
  - Full charge at 1.0 second: launch speed 20.0 (same launch impulse as a 40mm Grenade).
  - Cooldown between shots: 0.5 seconds.
  - Fired flares are real items: they land lit, burn down normally, and can be picked up.
  - If a wall or closed door is between your shoulder and the muzzle, the flare starts from you instead of clipping through the wall.
- **Cancelled shots:** Switching modes, removing the arm, releasing Aim before Shoot, getting stunned or knocked out, or dying cancels the charge without firing. No charge starts while holding a gun in the other hand or using a periscope.
- **UI release note:** Moving the cursor onto a UI element, opening chat, console, or pause menu, or a 0.5-second input gap on a server counts as releasing Shoot and fires a started charge.
- **No quality stats:** Arm quality does not change flare range or speed.

### Wrist sonar and Mining Sonar Plus

Mode 3 activates the sonar built into the forearm.

- The small sonar sits lengthwise on the wrist in every mode; in mode 3 your hand stays empty and relaxed, without an aiming pose.
- Swimming still slows that hand's paddle stroke, because the game treats any held tool slot as occupied.
- Cannot be damaged by monsters. Has mineral scanner enabled and range 6000.
- Uses the arm's shared battery with LuaCs (cost 1.0 x quality share per ping), or its own battery cell without LuaCs (drag a cell onto the hand slot).
- **Mining Sonar Plus:** Because the arm's sonar is a variant of the active Handheld Sonar, installing Mining Sonar Plus automatically gives it that mod's longer range (9000), its O'Clock Look add-on sound, blips, and overlay, and its LuaCs Extras biome colors, ore echoes, and tinted border. It does not show plants, because the Plant Scanner upgrade applies only to submarine terminals.

## Compared with vanilla

| Stat | Vanilla or DLC | This mod | Why |
|---|---|---|---|
| Arm modes and hand | 1 locked gun mode, no bare hand (DLC Harpoon Gun Arm) | 6 modes with working bare hand | Turns the gun arm into a full multi-tool diving prosthetic |
| Recipe skill and quality | No skill, no quality (DLC Harpoon Gun Arm) | Weapons 50, Normal to Masterwork | Enables fabricator quality rolls and tool scaling |
| Harpoon gun slots | Spears + flashlight slot (vanilla and DLC) | Spears (6) + gun slot for Harpoon Gun or Harpoon Coil-Rifle | Arm already has its own flashlight; gun slot adds upgrade path |
| Harpoon gun firing (plain) | Launch impulse 20, reload 1.75 s, spread 1°/10°, Weapons 30 (vanilla) | Same firing, no Weapons 30 requirement, beam range 480, quality +10% firepower/level | Matches DLC arm gun skill freedom and keeps vanilla quality |
| Harpoon gun firing (coil mode) | Launch impulse 30, charge 0.25 s, reload 1.5 s, damage 1.25x, spread 0.2°/5°, battery 8.3/shot (vanilla Coil-Rifle) | Same stats while Coil-Rifle is stored and arm battery is charged; battery cost scales with arm quality | Mirrors the real Coil-Rifle using the arm's 6-spear slot and shared battery |
| Diving knife | Reload 0.75 s, range 50, lacerations 10, bleeding 10, stun 0.2, quality +10% striking/level (vanilla) | Identical combat stats; slots `RightHand, LeftHand`; adds glow range 200 | Full vanilla knife in one prosthetic mode |
| Wrist sonar | Range 6000, ping cost 1.0, health 10, damaged by monsters (vanilla Handheld Sonar) | Same range 6000 and ping cost 1.0 (scaled with LuaCs), not damaged by monsters, invisible in hand, glow range 200 | Prevents a built-in arm tool from being permanently destroyed by bites |
| Flare launcher speed | Vanilla flare throw speed 6.0 | Tap 4.0 up to 20.0 at 1.0 s hold (40mm Grenade speed); 2 x 8 slots; beam range 480 | Lets divers place flares nearby or light distant caves |

## Known limits and testing status

- Most of the Diver's Arm — including its inventory icon, wrist sonar placement, gun slot, coil-rifle mode, flare launcher, flashlight mode, tool lights, quality, battery sharing, and multiplayer — has not been tested in game.
- In multiplayer, a fired flare's light syncs through the game's normal update and can appear up to 0.5 seconds after launch.
- Without LuaCs, loaded flares are not protected from deconstruction or sale: unload the launcher first.

Source: ProstheticsPlus/Items/diverarm.xml, ProstheticsPlus/Items/armlight.xml, ProstheticsPlus/Lua/flare.lua, ProstheticsPlus/Lua/quality.lua, ProstheticsPlus/Lua/battery.lua, ProstheticsPlus/Lua/core.lua, ProstheticsPlus/Texts/English.xml
