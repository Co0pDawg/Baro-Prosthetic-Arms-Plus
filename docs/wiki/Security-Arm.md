# Security Arm

The **Security Arm Prosthetic** is a combat prosthetic arm modeled on the Home & Harbor DLC Armblade, tinted pale red.
Its hand stays visible in every mode.
It includes a built-in stun baton, a flashlight, and (with LuaCs) a weapon mount that turns one one-handed weapon into an arm mode.

## Modes

| Mode | Tool name | What it does | Power or ammo |
|---|---|---|---|
| 0 | Bare hand | Normal empty hand. | None |
| 1 | Security Arm (Stun Baton) | One-handed stun baton with vanilla attack and stun. | Arm battery (LuaCs) or own Battery Cell |
| 2 | Arm Flashlight | One-handed flashlight (range 800). Holds the arm's battery. | Battery Cell or Fulgurium Battery Cell |
| 3 | Mounted weapon (LuaCs, when mounted) | Holds and fires or swings your mounted one-handed weapon. | Weapon's own ammo or battery |

## How to get it

- **Buy:** Not sold in stores. Can be sold for a base price of 900 marks (store adjusts price).
- **Fabricate:** Made at a **Fabricator (Descendants)** with no research needed.
  - Ingredients: 3 Titanium-Aluminum Alloy, 2 Steel Bar, 1 Stun Baton.
  - Skill: Weapons 50 (base time 20 seconds; faster above 50, slower below, and higher skill raises [Quality](Quality.md)).
- **Deconstruct:** 15 seconds into 2 Titanium-Aluminum Alloy and 1 Steel Bar.
- **Loot:** Never appears as loot.

Take any battery cells out of the stun baton and flashlight before deconstructing or selling the arm; items inside are destroyed with the arm.

## How to use it

1. Install the arm on a missing left or right forearm in the health window (tick **Augments and prostheses**).
2. Switch modes with Previous Fire Mode (left arm) or Next Fire Mode (right arm), or hold the key for the [Tool Wheel](Tool-Wheel.md) with LuaCs.
3. With LuaCs, the flashlight's battery cell automatically moves into the stun baton when you switch to mode 1 and back when you leave (see [Arm Light and Battery](Arm-Light-and-Battery.md)). Without LuaCs, drag a Battery Cell directly onto the held stun baton.

### Weapon mount

Mounting and unmounting a weapon requires LuaCs (in multiplayer, on both the server and your own game).

#### Accepted weapons

The mount holds one exact vanilla or Home & Harbor DLC item at a time (modded variants do not fit):

- **Revolver**
- **Stun Gun**
- **Machine Pistol**
- **Alien Pistol**
- **Gloop Lobber** (Home & Harbor DLC)
- **Diving Knife**
- **Europan Handshake**
- **Ceremonial Sword**

#### Mounting and unmounting

1. With the arm in your inventory or a cabinet, open the arm as a container. Only the mount slot is shown (the stun baton and flashlight slots are hidden).
2. Drag one accepted weapon into the mount slot. Its ammo or battery stays inside the weapon, and it becomes mode 3 (listed under its own name in the [Tool Wheel](Tool-Wheel.md)).
3. To unmount, switch the arm out of mode 3 first (a weapon held in mode 3 is locked in hand), then drag the weapon out of the mount slot. It returns to being a normal weapon and the arm drops back to three modes.

If you wear two Security Arms, each arm mounts its own weapon.

#### Protections and behavior

- **One weapon at a time:** While your mounted weapon is out in mode 3, the mount slot refuses any second weapon so the held weapon always has space to stow.
- **Unequip and death:** Taking the arm off puts a held mounted weapon back into its mount slot. On death, a held weapon stays in that hand on the body and returns to the mount if the arm is removed from the body.
- **Quality and light:** A mounted weapon keeps its own quality level (it does not take the arm's quality) and receives no beam or glow from the arm light.
- **Automatic hand:** Stows and restores a mounted weapon just like the arm's built-in tools.
- **Deconstruction and selling:** With LuaCs, an arm holding a mounted weapon (in the mount or in hand) cannot be placed in a deconstructor or sold. Nothing inside a Security Arm (batteries, mounted weapon, or its ammo) can be sold separately. A weapon cannot be mounted while the arm is inside a deconstructor. These protections stay active even if the mount script encounters an error and closes the mount slot.
- **Without LuaCs:** You cannot open the arm's slots to mount or unmount a weapon. A weapon mounted in an earlier save stays as mode 3 until LuaCs is enabled again, and deconstructing or selling the arm is no longer blocked (unmount the weapon before disabling LuaCs or removing the mod).

## Compared with vanilla

| Stat | Vanilla or DLC | This mod | Why |
|---|---|---|---|
| Arm modes | 2 modes on DLC Armblade (bare hand, blade) | 3 built-in modes + optional 4th mounted weapon mode | Pairs non-lethal stun, light, and a chosen sidearm in one prosthetic |
| Recipe skill and quality | No skill, no quality (DLC arms) | Weapons 50, Normal to Masterwork | Enables fabricator quality rolls and battery savings |
| Stun baton combat stats | Reload 0.95 s, range 100, blunt trauma 4, stun 0.2; Battery Cell electric shock 45, +0.3 stun (mass < 40); Fulgurium Cell electric shock 60, +0.3 stun (mass < 60) (vanilla) | Identical combat stats; slots `RightHand, LeftHand`; adds glow range 200 | Full vanilla Stun Baton built into mode 1 |
| Stun baton battery and quality | Drain 12.5 per character hit (8 hits per Battery Cell, 16 per Fulgurium Cell), +25% striking power per quality level (vanilla) | Same +25% striking power per level; shared arm battery and cost cut to 85% / 70% / 50% at Good / Excellent / Masterwork with LuaCs | Matches vanilla striking quality while rewarding higher-quality arms |
| Mounted weapon | Held in normal hand or inventory slot | Built into mode 3 with own stats and quality, no arm light | Keeps a one-handed sidearm ready on the prosthetic without changing weapon balance |

## Known limits and testing status

- The Security Arm, its stun baton, its weapon mount, and multiplayer support have not been tested in game.
- Whether opening a worn Security Arm directly from its prosthetic slot works is not yet confirmed; if it does not open while worn, take the arm off first to mount or unmount.
- If your inventory is full when buying one of the eight listed weapons at an outpost, the game may deliver it into a carried Security Arm's empty mount slot; drag it out to unmount it.
- A bot wearing a Security Arm that equips the mounted weapon directly instead of switching modes will unmount it and hold it as a normal weapon (nothing is lost).
- If another mod changes one of the eight accepted weapons to two-handed, mounting it makes mode 3 two-handed.
- In multiplayer, keep LuaCs enabled on the server: a server without LuaCs can accept a mount from a LuaCs client and then leave the weapon unable to unmount. Switching modes at the exact instant of mounting or unmounting in multiplayer may cause a network read error (read from code, not seen in game).
- Ordering several crew bots to clean up many loose items may cause brief frame dips while bots test container slots against the mount check.

Source: ProstheticsPlus/Items/securityarm.xml, ProstheticsPlus/Items/armlight.xml, ProstheticsPlus/Lua/mount.lua, ProstheticsPlus/Lua/battery.lua, ProstheticsPlus/Lua/core.lua, ProstheticsPlus/Texts/English.xml
