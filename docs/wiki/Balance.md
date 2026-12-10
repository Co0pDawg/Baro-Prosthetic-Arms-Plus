# Balance and Vanilla Comparison

This page collects every item in Prosthetics Plus and compares its stats, crafting cost, value, and trade-offs against the vanilla Barotrauma or Home & Harbor DLC item it extends or matches.

Only the Utility Arm core tools, an early Medic Arm build, the first tool wheel, an earlier arm-light build, and the first direction of arm-in-front have been run in game, and on 2026-12-10 the DLC weapon arms (except the Kinetic Hammer on its own) and the chest implants; most items and Lua features listed here have not been run in game yet.

## Overview of all craftable and wearable items

| Item | Slot | Fabricator | Time | Skill | Ingredients | Store / Loot | Base value | Deconstruct |
|---|---|---|---|---|---|---|---|---|
| **Utility Arm Prosthetic** (DLC override) | Left or Right Hand Prosthetic | Fabricator (Descendants), research required | 20 s | Mechanical 50 | 3 Titanium-Aluminum Alloy, 1 Steel Bar, 2 Rubber | Descendant Engineering Merchant (rep 20, min 2); DLC med cabinet loot (0.5) | 700 | 15 s -> 2 Alloy, 1 Rubber |
| **Medic Arm Prosthetic** | Left or Right Hand Prosthetic | Fabricator (Descendants) | 20 s | Medical 50 | 3 Titanium-Aluminum Alloy, 2 Plastic, 2 Rubber | Descendant Medical Merchant (rep 20, min 2); no loot | 700 | 15 s -> 2 Alloy, 1 Plastic |
| **Advanced Medic Arm Prosthetic** | Left or Right Hand Prosthetic | Medical Fabricator | 20 s | Medical 50 | 1 Medic Arm Prosthetic, 1 Advanced Syringe Gun | Not sold; no loot | 1000 | 15 s -> 1 Medic Arm Prosthetic |
| **Diver's Arm Prosthetic** | Left or Right Hand Prosthetic | Fabricator | 20 s | Weapons 50 | 1 Harpoon Gun Arm Prosthetic, 1 Diving Knife, 1 Handheld Sonar | Not sold; no loot | 1000 | 15 s -> 1 Harpoon Gun Arm Prosthetic |
| **Security Arm Prosthetic** | Left or Right Hand Prosthetic | Fabricator (Descendants) | 20 s | Weapons 50 | 3 Titanium-Aluminum Alloy, 2 Steel Bar, 1 Stun Baton | Not sold; no loot | 900 | 15 s -> 2 Alloy, 1 Steel Bar |
| **Flamer Arm Prosthetic** (DLC override) | Left or Right Hand Prosthetic | Fabricator (Descendants), research required | 20 s | Weapons 50 | 4 Titanium-Aluminum Alloy, 2 Physicorium, 2 Rubber | Descendant armory merchant (min 2); DLC med cabinet loot (0.2) | 1200 | 15 s -> 3 Alloy, 1 Physicorium, 1 Rubber |
| **HMG Arm Prosthetic** (DLC override) | Left or Right Hand Prosthetic | Fabricator (Descendants), research required | 20 s | Weapons 50 | 5 Titanium-Aluminum Alloy, 3 Physicorium | Descendant armory merchant (1-2); DLC med cabinet loot (0.2) | 1500 | 15 s -> 3 Alloy, 2 Physicorium |
| **Kinetic Hammer Prosthetic** (DLC override) | Left or Right Hand Prosthetic | Fabricator (Descendants), research required | 20 s | Weapons 50 | 4 Titanium-Aluminum Alloy, 2 Physicorium | Descendant armory merchant (min 2); DLC med cabinet loot (0.1) | 1200 | 15 s -> 3 Alloy, 1 Physicorium |
| **Armblade Prosthetic** (DLC override) | Left or Right Hand Prosthetic | Fabricator (Descendants), research required | 20 s | Weapons 50 | 3 Titanium-Aluminum Alloy, 3 Steel Bar | Descendant armory merchant (min 2); DLC med cabinet loot (0.2) | 800 | 15 s -> 2 Alloy, 2 Steel Bar |
| **Propulsion Arm** (DLC override) | Left or Right Hand Prosthetic | Fabricator, research required | 20 s | Weapons 50 | 4 Titanium-Aluminum Alloy, 1 Physicorium, 1 Incendium Fuel Tank | Not sold; no loot | 1200 | 15 s -> 3 Alloy |
| **Ocular Thermal Illuminators** | Health Interface | Fabricator (Descendants) | 10 s | Mechanical 25 | 1 Ocular Illuminators, 1 Ocular Thermal Sensors | Not sold; no loot | 1050 | 20 s -> 1 Aluminum, 1 Light Component, 1 Copper, 2 Plastic, 1 Fulgurium |
| **Ocular Medical Scanners** | Health Interface | Medical Fabricator or Fabricator (Descendants) | 20 s | Medical 40 | 1 Health Scanner HUD, 1 FPGA Circuit, 2 Plastic | Not sold; no loot | 250 | 20 s -> 1 FPGA Circuit, 1 Plastic |
| **Cybernetic Descendant Scooter Leg** | Left or Right Leg Prosthetic | Fabricator (Descendants) | 20 s | Medical 50 | 1 Cybernetic Descendant Leg, 1 Underwater Scooter Leg Prosthetic | Not sold; no loot | 1200 | 15 s -> 2 Alloy, 2 Steel Bar, 1 FPGA Circuit |
| **Subdermal Body Armor** | Health Interface | Fabricator | 30 s | Weapons 50 | 1 Body Armor, 2 Titanium-Aluminum Alloy | Not sold; no loot | 780 | 40 s -> 1 Body Armor |
| **Subdermal Descendant Armor** | Health Interface | Fabricator (Descendants) | 30 s | Weapons 50 | 1 Body Armor (Descendants), 2 Titanium-Aluminum Alloy | Not sold; no loot | 800 | 40 s -> 1 Body Armor (Descendants) |
| **Integrated Safety Harness** | Health Interface | Fabricator | 30 s | Mechanical 50 | 1 Safety Harness, 2 Titanium-Aluminum Alloy | Not sold; no loot | 420 | 20 s -> 1 Safety Harness |

## Utility Arm and tools

See [Utility Arm](Utility-Arm.md). The DLC's **Worn Utility Arm Prosthetic** inherits all 7 modes and the Quality component while keeping its DLC radiation sickness (0.088/s below 25 radiation, 0.22/s at 25 or above), base value 300, and its DLC deconstruct output (2 Scrap and 1 Rubber). The DLC's built-in screwdriver and wrench are not modified by this mod and carry no arm light or quality stats.

### Utility Arm Prosthetic

| Stat | Home & Harbor DLC | This mod | Why |
|---|---|---|---|
| Modes | 4 (bare hand, screwdriver, wrench, welding tool) | 7 (+ plasma cutter, crowbar, flashlight) | Covers hull cutting, prying doors, and lighting in one arm |
| Crafting skill | None | Mechanical 50 | Allows the fabricator to roll arm quality levels; still 20 s at skill 50 |
| Quality | None | Quality component (levels 0-3); with LuaCs passes to built-in tools | Lets high-skill crafters make stronger welding and cutting arms |
| Price, recipe ingredients, deconstruct, loot | 700, 3 Alloy + 1 Steel + 2 Rubber, 15 s -> 2 Alloy + 1 Rubber, loot 0.5 | Unchanged | Keeps DLC economy intact |

### Utility Arm (Welding Tool)

| Stat | Vanilla Welding Tool / DLC Arm Welder | This mod | Why |
|---|---|---|---|
| Hands required | Two-handed (vanilla) / One-handed (DLC arm) | One-handed | Matches DLC arm welder |
| Welding stats (range 150, fix 2.0, skill Mechanical 50, fuel drain -1.0/s) | Identical in vanilla and DLC | Identical | No buff to base welding speed |
| Quality bonus | +10% structure repair per level (vanilla) / Cleared (DLC arm) | +10% structure repair per level (via arm quality with LuaCs) | Restores vanilla welding quality scaling |
| Arm light | None | Range-480 directional beam (LuaCs, -0.2/s from arm battery) | Adds built-in work light at 60% of flashlight range |

### Utility Arm (Plasma Cutter)

| Stat | Vanilla Plasma Cutter | This mod | Why |
|---|---|---|---|
| Hands required | Two-handed | One-handed | Built into one prosthetic arm |
| Cutting stats (structure -0.5, level wall -5.0, range 150, Mechanical 50, oxygen -1.0/s) | Vanilla values | Identical | Same cutting speed and tank drain as vanilla |
| Fuel tank hazard | Welding fuel or incendium tank explodes on use | Identical | Keeps vanilla hazard |
| Quality bonus | +10% structure damage and +10% detach speed per level | Identical (via arm quality with LuaCs) | Matches vanilla quality scaling |
| Arm light | None | Range-480 directional beam (LuaCs, -0.2/s from arm battery) | Adds built-in work light |

### Utility Arm (Crowbar)

| Stat | Vanilla Crowbar | This mod | Why |
|---|---|---|---|
| Hands required | Two-handed | One-handed | Built into one prosthetic arm |
| Prying unpowered doors | Yes | Yes | Primary utility role |
| Melee attack | 10 blunt trauma, 0.5 stun, 8 structure/item damage, reload 1 s, range 100 | None (melee weapon removed) | Prevents free one-handed melee crowbar; prying only |
| Quality bonus | +10% striking power per level | Kept on item, no effect without melee attack | Inherited from vanilla crowbar |
| Arm light | None | Range-200 round glow (LuaCs, -0.2/s from arm battery) | Avoids a beam flailing with the tool |

## Medic Arm, Advanced Medic Arm, and tools

See [Medic Arm](Medic-Arm.md). Neither arm has tools with quality stats, so crafting a higher-quality Medic Arm changes no tool stat (LuaCs still passes the quality level down).

### Medic Arm Prosthetic and Advanced Medic Arm Prosthetic

| Stat | Home & Harbor DLC Armblade / Utility Arm | Medic Arm / Advanced Medic Arm | Why |
|---|---|---|---|
| Modes | 2 (Armblade) / 4 (DLC Utility Arm) | 5 (bare hand, bone saw, syringe gun or advanced syringe gun, medicine pouch, flashlight) | Dedicated medical prosthetic |
| Always-on Health Scanner HUD | None (vanilla Health Scanner HUD uses Head slot; vanilla Advanced Syringe Gun scans only while held) | None on Medic Arm; always-on range-500 scanner (fade-out 50, no battery) on Advanced Medic Arm | Rewards upgrading with an Advanced Syringe Gun while freeing the Head slot |
| Store and loot | Utility Arm: 700, Descendant Engineering Merchant rep 20, loot 0.5 | Medic Arm: 700, Descendant Medical Merchant rep 20, no loot; Advanced: 1000, craft-only, no loot | Mirrors Utility Arm pricing; Advanced adds the 310 gun value rounded down |
| Fabricate | Utility Arm: Descendant Fabricator, 20 s, 3 Alloy + 1 Steel + 2 Rubber, research required | Medic Arm: Descendant Fabricator, 20 s, Medical 50, 3 Alloy + 2 Plastic + 2 Rubber, no research; Advanced: Medical Fabricator, 20 s, Medical 50, 1 Medic Arm + 1 Advanced Syringe Gun | Advanced requires an existing talent-crafted Advanced Syringe Gun |
| Deconstruct | 15 s -> 2 Alloy, 1 Rubber | Medic Arm: 15 s -> 2 Alloy, 1 Plastic; Advanced: 15 s -> 1 Medic Arm | Advanced deconstruct does not refund the Advanced Syringe Gun |

### Medic Arm (Bone Saw)

| Stat | Vanilla Bone Saw | This mod | Why |
|---|---|---|---|
| Hands required | One-handed (Any, RightHand, LeftHand) | One-handed (RightHand, LeftHand) | Built into arm |
| Melee and amputation stats | Reload 1 s, range 100, Medical 40, 8 lacerations, 8 amputation per treatment stroke | Identical | Same combat and surgery stats as vanilla |
| Health-window surgery | Direct use from inventory | Double-click in hand slot while health window is open (requires LuaCs) | Built-in tools cannot be dragged out of hand slots |
| Arm light | None | Range-200 round glow (LuaCs, -0.2/s from arm battery) | Avoids a beam swinging with the blade |

### Medic Arm (Syringe Gun) and Medic Arm (Advanced Syringe Gun)

| Stat | Vanilla Syringe Gun / Advanced Syringe Gun | This mod | Why |
|---|---|---|---|
| Hands required | Two-handed | One-handed | Built into one prosthetic arm |
| Capacity | 1 slot x 4 syringes (regular) / 2 slots x 8 syringes (advanced) | Identical | Same ammo capacity as vanilla |
| Firing stats and skill | Regular: spread 0 / 10 unskilled, Weapons 20, Medical 30; Advanced: launch impulse 10.0, spread 0 / 10, Weapons 30, Medical 50 | Identical | Same shooting performance as vanilla |
| Health Scanner HUD | None (regular) / Active while held (advanced) | Cleared on the gun; carried permanently by Advanced Medic Arm | Prevents drawing the HUD and green glow twice |
| Arm light | None | Range-480 directional beam (LuaCs, -0.2/s from arm battery) | Adds built-in aim light |

### Medic Arm (Medicine Pouch)

| Stat | Vanilla Medic Uniform | This mod | Why |
|---|---|---|---|
| Capacity | 3 slots (stack size 8) | 1 slot, standard item stack sizes | Small built-in emergency medical pocket |
| Accepted items | Medical and chemical items | Medical and chemical items, excluding tools and weapons | Keeps tools such as bone saws out of the pouch |
| Arm light | None | Range-200 round glow (LuaCs, -0.2/s from arm battery) | Gives light while managing medicines |

## Diver's Arm and tools

See [Diver's Arm](Divers-Arm.md).

### Diver's Arm Prosthetic

| Stat | Home & Harbor DLC Harpoon Gun Arm Prosthetic | Diver's Arm Prosthetic | Why |
|---|---|---|---|
| Modes | 1 (locked in harpoon gun mode; no bare hand) | 6 (bare hand, harpoon gun, diving knife, wrist sonar, flashlight, flare launcher) | Upgrades the DLC arm into an all-around diving arm with a hand |
| Quality | None | Quality component (levels 0-3); with LuaCs scales harpoon gun, knife, and battery costs | Rewards skilled weapons crafting |
| Store and loot | 900, Descendant Arms Dealer rep 40, loot 0.2 | 1000, craft-only (not sold, no loot) | Upgrade built on top of the DLC arm (900 + 29 + 150 rounded down) |
| Fabricate | Descendant Fabricator, 20 s, research required, 2 Alloy + 2 Steel | Fabricator, 20 s, Weapons 50, no research; 1 Harpoon Gun Arm Prosthetic + 1 Diving Knife + 1 Handheld Sonar | Combines the DLC arm with standard diving tools; crude harpoon arms cannot substitute |
| Deconstruct | 15 s -> 1 Alloy, 1 Steel | 15 s -> 1 Harpoon Gun Arm Prosthetic | Returns the DLC arm; knife and sonar are spent |

### Diver's Arm (Harpoon Gun) and coil-rifle mode

| Stat | Vanilla Harpoon Gun / DLC Arm Gun / Vanilla Harpoon Coil-Rifle | Diver's Arm (Harpoon Gun) | Why |
|---|---|---|---|
| Hands required | Two-handed (vanilla guns) / One-handed (DLC arm gun) | One-handed | Matches DLC arm gun |
| Weapons skill required | 30 (both vanilla guns) / None (DLC arm gun) | None | Matches DLC arm gun |
| Spear capacity | 6 spears | 6 spears (stored gun's own spears fire after these) | Keeps standard 6-spear capacity |
| Flashlight rail | Yes (vanilla and DLC) | Removed; replaced by LuaCs gun slot (accepts 1 vanilla Harpoon Gun or Harpoon Coil-Rifle) | Arm has its own flashlight mode and beam |
| Quality bonus | +10% firepower per level (vanilla) / Cleared (DLC arm gun) | +10% firepower per level (arm quality, or stored gun's quality with LuaCs) | Restores quality scaling and lets a crafted gun upgrade the arm |
| Plain firing stats | Reload 1.75 s, launch impulse 20.0, damage x1.0, spread 1 / 10 unskilled, no charge | Identical when no charged coil-rifle is stored | Matches vanilla Harpoon Gun |
| Coil-rifle mode (LuaCs, coil-rifle stored + charged arm battery) | Reload 1.5 s, launch impulse 30.0, damage x1.25, charge 0.25 s, spread 0.2 / 5 unskilled, -8.3 battery/shot | Identical firing stats; battery cost is 8.3 times arm quality share from arm battery (reverts to plain gun if battery is empty) | Brings coil-rifle power to the arm using the arm's own battery |
| Arm light | None | Range-480 directional beam (LuaCs, -0.2/s from arm battery) | Built-in aim light |

### Diver's Arm (Diving Knife)

| Stat | Vanilla Diving Knife | This mod | Why |
|---|---|---|---|
| Combat stats | One-handed, reload 0.75 s, range 50, 10 lacerations, 10 bleeding, 0.2 stun | Identical | Same melee performance as vanilla |
| Quality bonus | +10% striking power per level | Identical (via arm quality with LuaCs) | Matches vanilla quality scaling |
| Arm light | None | Range-200 round glow (LuaCs, -0.2/s from arm battery) | Avoids a beam swinging with the knife |

### Diver's Arm (Sonar)

| Stat | Vanilla Handheld Sonar | This mod | Why |
|---|---|---|---|
| Sonar range and ping drain | Range 6000, -1.0 battery condition per ping, mineral scanner | Range 6000, -1.0 base ping drain scaled by arm quality share with LuaCs (uses arm battery) | Same sonar capability; shares arm battery with LuaCs |
| Durability | Health 10, damaged by monsters (destroys item when broken) | Not damaged by monsters | Prevents a broken built-in tool from being lost permanently |
| Arm light | None | Range-200 round glow (LuaCs, -0.2/s from arm battery) | Keeps light steady while looking at the wrist sonar |

### Diver's Arm (Flare Launcher)

| Stat | Vanilla Flare (thrown) / 40mm Grenade | Diver's Arm (Flare Launcher) | Why |
|---|---|---|---|
| Capacity | 8 per inventory stack | 2 slots x 8 (Flares, Alien Flares, Glowsticks; plus EK Utility chemlights and electro flares) | Holds two full stacks ready to fire |
| Launch speed | Vanilla flare throw: 6.0 m/s; 40mm grenade launch impulse: 20.0 | With LuaCs: 4.0 m/s on tap up to 20.0 m/s after 1.0 s hold (linear), 0.5 s cooldown; fires nothing without LuaCs | Tap for a short drop or charge for grenade-launcher distance |
| Water drag in flight | Standard throwable drag | Projectile water drag (0.1) until slowing below 5.0 m/s or after 10.0 s | Lets launched flares carry underwater |
| Quality bonus | None | None | No flare-launcher stats scale with quality |
| Arm light | None | Range-480 directional beam (LuaCs, -0.2/s from arm battery) | Built-in aim light |

## Security Arm and tools

See [Security Arm](Security-Arm.md).

### Security Arm Prosthetic

| Stat | Home & Harbor DLC Armblade / Utility Arm | Security Arm Prosthetic | Why |
|---|---|---|---|
| Modes | 2 (Armblade) / 4 (DLC Utility Arm) | 3 without LuaCs (bare hand, stun baton, flashlight); 4 with LuaCs when a one-handed weapon is mounted | Built-in non-lethal baton plus one swappable sidearm |
| Supported mounted weapons (LuaCs) | None | 8 one-handed weapons: Revolver, Stun Gun, Machine Pistol, Alien Pistol, Gloop Lobber, Diving Knife, Europan Handshake, Ceremonial Sword | Keeps mount restricted to one-handed weapons; mounted weapon keeps its own quality and ammo |
| Quality | None | Quality component (levels 0-3); with LuaCs scales stun baton and battery costs (never the mounted weapon) | Avoids overriding a mounted weapon's own quality |
| Store and loot | Armblade: 800, rep 30, loot 0.2 | 900, craft-only (not sold, no loot) | Medic Arm 700 + Stun Baton 200 |
| Fabricate | Armblade: Descendant Fabricator, 20 s, research required, 3 Alloy + 3 Steel | Descendant Fabricator, 20 s, Weapons 50, no research; 3 Titanium-Aluminum Alloy, 2 Steel Bar, 1 Stun Baton | Uses a real Stun Baton in crafting |
| Deconstruct | Armblade: 15 s -> 2 Alloy, 2 Steel | 15 s -> 2 Titanium-Aluminum Alloy, 1 Steel Bar | Stun Baton is not returned |

### Security Arm (Stun Baton)

| Stat | Vanilla Stun Baton | This mod | Why |
|---|---|---|---|
| Combat and shock stats | One-handed, reload 0.95 s, range 100, 4 blunt trauma, 0.2 stun; Battery Cell: 45 electric shock + 0.3 stun (mass under 40); Fulgurium Cell: 60 electric shock + 0.3 stun (mass under 60) | Identical | Same melee and stun output as vanilla |
| Battery drain per hit | -12.5 condition (8 hits per Battery Cell, 16 per Fulgurium Cell) | -12.5 base, scaled by arm quality share with LuaCs (down to -6.25 at Masterwork); shares arm battery | Rewards higher-quality Security Arms with longer battery life |
| Quality bonus | +25% striking power per level | Identical (via arm quality with LuaCs) | Matches vanilla quality scaling |
| Arm light | None | Range-200 round glow (LuaCs, -0.2/s from arm battery) | Avoids a beam swinging with the baton |

## Descendant arms and tools

See [Descendant Arms](Descendant-Arms.md). The five DLC weapon arms keep their DLC price, ingredients, stores, loot, research and deconstruct output (listed in the overview above). Each one gains the arm flashlight as mode 2, a Weapons 50 recipe skill and a Quality component. With LuaCs, which hands the arm's level down to its weapon, the HMG, kinetic hammer and armblade gain the vanilla weapon's quality bonus that the DLC cleared (HMG +10% firepower per level, hammer and armblade +10% striking power per level, so up to +30% at Masterwork). The crude versions are not changed.

### Flamer, HMG, and Kinetic Hammer arms

| Stat | Home & Harbor DLC | This mod | Why |
|---|---|---|---|
| Modes | 1 (the weapon, always out; no hand) | 3 (bare hand, weapon, flashlight) | A working hand without taking the arm off |
| Weapon stats | DLC values | Unchanged | Same weapons, reached through a mode switch |
| Crafting skill | None | Weapons 50 | Allows the fabricator to roll arm quality levels; still 20 s at skill 50 |
| Description | "replaces the hand" | Names the working hand and the flashlight | The old text is no longer true |

### Armblade Prosthetic and Propulsion Arm

| Stat | Home & Harbor DLC | This mod | Why |
|---|---|---|---|
| Modes | 2 (bare hand, armblade or propulsor) | 3 (+ flashlight) | Adds the arm flashlight |
| Left Armblade hand | No hand in the bare-hand mode (the hand sprite set to blade mode) | Hand in bare-hand and flashlight modes, hidden in blade mode, as on the right | A visible left hand for the bare hand and the flashlight |
| Crafting skill | None | Weapons 50 | Allows the fabricator to roll arm quality levels |

### Descendant arm weapons

| Weapon | DLC quality | This mod's quality bonus (LuaCs) | Arm light (LuaCs) | Other change |
|---|---|---|---|---|
| Flamer (Flamer Arm) | Cleared; the vanilla Flamer has none | None | Range-480 beam | None |
| HMG (HMG Arm) | Cleared | +10% firepower per level (vanilla HMG) | Range-480 beam | Vanilla HMG flashlight slot removed (the arm's flashlight mode replaces it) |
| Kinetic Hammer | Cleared | +10% striking power per level (vanilla Diving Knife) | Range-200 glow | None |
| Armblade | Cleared | +10% striking power per level (vanilla Diving Knife) | Range-200 glow | None |
| Propulsor (Propulsion Arm) | None | None | Range-200 glow | None |

## Arm light, flashlight, and battery scaling

See [Arm Light and Battery](Arm-Light-and-Battery.md) and [Quality](Quality.md).

### Arm Flashlight and tool lights

| Light | Vanilla reference | This mod | Battery drain | Why |
|---|---|---|---|---|
| **Arm Flashlight** (flashlight mode on every arm) | Vanilla Flashlight: range 800, directional cone, slots Any/Head/Hands | Range 800, directional cone, slots LeftHand/RightHand only | -0.2 condition/s while held (not scaled by quality) | Full flashlight performance in flashlight mode; holds the arm's battery |
| **Tool beam** (welding tool, plasma cutter, both syringe guns, harpoon gun, flare launcher, flamer, HMG; LuaCs) | Vanilla Flashlight: range 800 | Range 480 (60% of flashlight), directional cone | -0.2 condition/s while lit (not scaled by quality) | Keeps flashlight mode stronger while giving aimed tools a practical beam |
| **Tool glow** (crowbar, bone saw, medicine pouch, diving knife, wrist sonar, stun baton, kinetic hammer, armblade, propulsor; LuaCs) | Vanilla Diving Suit helmet light: range 200 | Range 200, round point light | -0.2 condition/s while lit (not scaled by quality) | Lights close work without a beam flailing as tools swing or hang |

### One-battery use cost by arm quality (LuaCs)

With LuaCs, higher arm quality lowers the battery cost of Stun Baton hits, Wrist Sonar pings, and Diver's Arm coil-rifle shots. Flashlight and tool-light drain (-0.2 condition/s) is never reduced by quality.

| Arm quality | Level | Share of vanilla cost | Stun Baton hit (vanilla 12.5) | Wrist Sonar ping (vanilla 1.0) | Coil-rifle shot (vanilla 8.3) |
|---|---|---|---|---|---|
| Normal | 0 | 100% | 12.5 | 1.0 | 8.3 |
| Good | 1 | 85% | 10.625 | 0.85 | 7.055 |
| Excellent | 2 | 70% | 8.75 | 0.70 | 5.81 |
| Masterwork | 3 | 50% | 6.25 | 0.50 | 4.15 |

## Eye prosthetics

See [Eyes](Eyes.md) for full details.

| Item | Compared with | Key difference | Why |
|---|---|---|---|
| **Ocular Thermal Illuminators** | DLC Ocular Illuminators (250) + DLC Ocular Thermal Sensors (800) | Both effects in one Health Interface slot: thermal view (range 3000) + aim beam (range 800, no battery) + sight range 3000; craft-only (1050 base value, Mechanical 25, 10 s); deconstructs into 1 Aluminum, 1 Light Component, 1 Copper, 2 Plastic, 1 Fulgurium | Lets a player use both DLC eye effects without needing two eye slots |
| **Ocular Medical Scanners** | Vanilla Health Scanner HUD (150, Head slot) | Moves the range-500 Health Scanner HUD (fade-out 50, no battery) to the Health Interface slot; no thermal view, no beam, no monster alert; craft-only (250 base value, Medical 40, 20 s) | Frees the Head slot for a helmet at the cost of the Health Interface slot |

## Leg prosthetic

See [Leg](Leg.md) for full details.

| Item | Compared with | Key difference | Why |
|---|---|---|---|
| **Cybernetic Descendant Scooter Leg** | DLC Cybernetic Descendant Leg (800) + DLC Underwater Scooter Leg Prosthetic (400) | Combines 0.9x bite damage, +10% movement speed, +50% swimming speed, encumbered fast-swim, -0.2/s fast-swim battery drain, and 3000 sound/sight detection; **both speed bonuses require a charged battery** (Descendant Leg needs none); craft-only (1200 base value, Medical 50, 20 s); deconstructs as Descendant Leg | Combines land and underwater leg prosthetics into one slot with the scooter leg's battery requirement |

## Chest implants and harness cap

See [Chest Implants](Chest-Implants.md) for full details. Every chest implant gives two-thirds of the original item's protection in the Health Interface slot (freeing Outer Clothing) and costs the original item plus 2 Titanium-Aluminum Alloy.

| Implant | Original item | Protection comparison (original -> implant) | Special rule |
|---|---|---|---|
| **Subdermal Body Armor** | Vanilla Body Armor (480, Outer Clothing) | Torso only, deflects projectiles; burn 0.90x -> 0.93x; blunt/lacerations/gunshot 0.30x -> 0.53x; bite/explosions 0.50x -> 0.67x; bleeding 0.20x -> 0.47x | Craft-only (780, Weapons 50, 30 s); deconstructs back to Body Armor |
| **Subdermal Descendant Armor** | DLC Body Armor (Descendants) (500, Outer Clothing) | Identical to Subdermal Body Armor (originals share identical stats) | Craft-only at Descendant Fabricator (800, Weapons 50, 30 s); deconstructs back to Body Armor (Descendants) |
| **Integrated Safety Harness** | Vanilla Safety Harness (120, Outer Clothing, Safety First talent) | Torso + all 6 arm/hand limbs; lacerations 0.10x -> 0.40x; burns 0.10x -> 0.40x; stun 0.25x -> 0.50x; flow resistance 90% -> 60% | No talent needed (420, Mechanical 50, 30 s); deconstructs back to Safety Harness; **with LuaCs, wearing both harnesses caps their combined flow resistance at 95%** (100% without LuaCs) |

See also: [Home](Home.md), [Install and Multiplayer](Install-and-Multiplayer.md).

Source: ProstheticsPlus/Items/utilityarm.xml, ProstheticsPlus/Items/medicarm.xml, ProstheticsPlus/Items/diverarm.xml, ProstheticsPlus/Items/securityarm.xml, ProstheticsPlus/Items/descendantarms.xml, ProstheticsPlus/Items/armlight.xml, ProstheticsPlus/Items/eyes.xml, ProstheticsPlus/Items/legs.xml, ProstheticsPlus/Items/chest.xml, ProstheticsPlus/Lua/battery.lua, ProstheticsPlus/Lua/flare.lua, ProstheticsPlus/Lua/chest.lua, ProstheticsPlus/Lua/armlight.lua, ProstheticsPlus/Lua/quality.lua, ProstheticsPlus/Texts/English.xml
