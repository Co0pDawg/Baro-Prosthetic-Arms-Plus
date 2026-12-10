# Descendant Arms

Prosthetics Plus changes five Home & Harbor DLC weapon arms: the **Flamer Arm Prosthetic**, the **HMG Arm Prosthetic**, the **Kinetic Hammer Prosthetic**, the **Armblade Prosthetic** and the **Propulsion Arm**.
Each one gets the mod's **arm flashlight** as a new mode 2.
The Flamer, HMG and Kinetic Hammer arms also get a **bare hand** in mode 0, so they no longer lock you into the weapon.
The crude versions of these arms are not changed.

## What changed per arm

- **Flamer Arm Prosthetic:** In the DLC the flamer is always out and the arm has no hand. Now the arm has a bare hand (mode 0), the flamer (mode 1) and the flashlight (mode 2). The forearm is cut at the wrist like the [Diver's Arm](Divers-Arm.md), and the hand is the DLC Armblade's hand. In flamer mode the hand is hidden, as in the DLC.
- **HMG Arm Prosthetic:** The same change as the Flamer Arm: a bare hand, the HMG, and the flashlight. The arm's HMG no longer has the vanilla HMG's flashlight slot, because the arm's own flashlight mode replaces it. Its ammunition slot is unchanged.
- **Kinetic Hammer Prosthetic:** The same change: a bare hand, the hammer, and the flashlight. The hammer still takes raw phosphorus.
- **Armblade Prosthetic:** It already had a bare hand. It gains the flashlight as mode 2, drawn like its bare hand (mode 0) with the flashlight in it. Worn on the left, the DLC Armblade drew no hand in its bare-hand mode (its hand sprite was set to the blade mode); now the left side draws the hand in the bare-hand and flashlight modes and hides it in blade mode, the same as the right side.
- **Propulsion Arm:** It gains the flashlight as mode 2. The arm looks the same in every mode, as in the DLC.

Every one of these arms also gets:

- A **Quality** level. The recipe now asks for **Weapons 50**, so the fabricator can roll a higher [Quality](Quality.md). Anyone can still make it. With LuaCs the arm hands its level down to its weapon: the HMG gains the vanilla HMG's +10% firepower per level, and the kinetic hammer and the armblade the vanilla Diving Knife's +10% striking power per level, bonuses the DLC cleared, so up to +30% at Masterwork. The flamer and the propulsor have no quality stats.
- The [Arm Light](Arm-Light-and-Battery.md) (with LuaCs): a range-480 beam on the flamer and the HMG, and a range-200 glow on the kinetic hammer, the armblade and the propulsor.
- The [Tool Wheel](Tool-Wheel.md), the automatic hand, and upgrades for arms already in a save (with LuaCs).

The descriptions of the Flamer, HMG and Kinetic Hammer arms now say that the arm has a working hand and a flashlight, and the Kinetic Hammer's own description says it hides the hand only while it is out. The arms keep their DLC names.

## Modes

| Arm | Mode 0 | Mode 1 | Mode 2 |
|---|---|---|---|
| Flamer Arm Prosthetic | Bare hand (new) | Flamer (hand hidden) | Arm Flashlight (new) |
| HMG Arm Prosthetic | Bare hand (new) | HMG (hand hidden) | Arm Flashlight (new) |
| Kinetic Hammer Prosthetic | Bare hand (new) | Kinetic Hammer (hand hidden) | Arm Flashlight (new) |
| Armblade Prosthetic | Bare hand | Armblade | Arm Flashlight (new) |
| Propulsion Arm | Bare hand | Propulsor | Arm Flashlight (new) |

The flashlight is the mod's one-handed arm flashlight (range 800). It holds a Battery Cell, and with LuaCs that battery also powers the beam or glow on the arm's weapon.

## How to get them

Price, ingredients, stores, loot, research and deconstruction are the DLC's. Only the recipe skill is new.

| Arm | Fabricator | Ingredients | Store | Base price | Deconstruct |
|---|---|---|---|---|---|
| Flamer Arm Prosthetic | Fabricator (Descendants), research required | 4 Titanium-Aluminum Alloy, 2 Physicorium, 2 Rubber | Descendant armory merchant | 1200 | 3 Alloy, 1 Physicorium, 1 Rubber |
| HMG Arm Prosthetic | Fabricator (Descendants), research required | 5 Titanium-Aluminum Alloy, 3 Physicorium | Descendant armory merchant | 1500 | 3 Alloy, 2 Physicorium |
| Kinetic Hammer Prosthetic | Fabricator (Descendants), research required | 4 Titanium-Aluminum Alloy, 2 Physicorium | Descendant armory merchant | 1200 | 3 Alloy, 1 Physicorium |
| Armblade Prosthetic | Fabricator (Descendants), research required | 3 Titanium-Aluminum Alloy, 3 Steel Bar | Descendant armory merchant | 800 | 2 Alloy, 2 Steel Bar |
| Propulsion Arm | Fabricator, research required | 4 Titanium-Aluminum Alloy, 1 Physicorium, 1 Incendium Fuel Tank | Not sold | 1200 | 3 Alloy |

Every recipe takes 20 seconds at Weapons 50 (faster above, slower below). Deconstruction takes 15 seconds.

Take the battery out of the arm's flashlight before you deconstruct or sell the arm. Items inside the arm are destroyed with it.

## How to use them

1. Install the arm on a missing left or right forearm in the health window (tick **Augments and prostheses**).
2. Switch modes with Previous Fire Mode (left arm) or Next Fire Mode (right arm), or hold the key for the [Tool Wheel](Tool-Wheel.md) with LuaCs.
3. Load the flashlight by dragging a Battery Cell onto it while it is in your hand.

### Arms from an existing save

- **With LuaCs:** An arm saved before this change gets its flashlight as mode 2 within a few seconds of the round starting. This works for an arm in a cabinet and for a worn arm, also when its weapon is out. A worn arm with its weapon out puts the weapon away for a moment and then gives it back. What the weapon holds (fuel, ammunition, phosphorus) is not touched.
- **Without LuaCs:** A saved arm keeps only its weapon. The Flamer, HMG and Kinetic Hammer arms still gain the bare hand, so they cycle between the bare hand and the weapon.
- **A worn Flamer, HMG or Kinetic Hammer arm** was always in weapon mode in the DLC. It loads in mode 1, with the weapon out and the hand hidden. Switch to mode 0 for the hand.
- **A flashlight stored in the HMG's old flashlight slot is not deleted.** On an arm you wear or carry, the game puts it in a duffel bag that it spawns on the floor of the room you are in, or in the main submarine's cargo area when you are not in one of its rooms. It never goes into your inventory. On an arm in a cabinet or on the floor, the game leaves it loose, outside the HMG. This was read from the game's code and not seen in game.

## Compared with the DLC

| Stat | Home & Harbor DLC | This mod | Why |
|---|---|---|---|
| Hand on the Flamer, HMG and Kinetic Hammer arms | None: the weapon is always out | A bare hand in mode 0 | Lets you pick things up and use items without swapping the arm |
| Modes | 1 (Flamer, HMG, Hammer) or 2 (Armblade, Propulsion Arm) | 3 on every arm | Adds the arm flashlight |
| Recipe skill and quality | No skill, no quality | Weapons 50, Normal to Masterwork | Lets the fabricator roll arm quality, as on the mod's other arms |
| HMG quality | Cleared on the arm's HMG | Gains +10% firepower per level, up to +30% at Masterwork (from the vanilla HMG; LuaCs) | Restores the vanilla weapon's quality bonus |
| Kinetic Hammer and Armblade quality | Cleared | Gain +10% striking power per level, up to +30% at Masterwork (from the vanilla Diving Knife they are built on; LuaCs) | Restores the vanilla quality bonus |
| Flamer and Propulsor quality | No stats | No stats | The vanilla Flamer has no quality stats |
| Left Armblade hand | No hand sprite in the bare-hand mode; the hand sprite set to blade mode | Hand in bare-hand and flashlight modes, hidden in blade mode, as on the right side | The left bare hand and the held flashlight need a visible hand |
| HMG flashlight slot | One slot for a vanilla flashlight on the gun | Removed | The arm's flashlight mode replaces it |
| Arm light | None | Beam on the flamer and HMG, glow on the hammer, armblade and propulsor (LuaCs) | Same arm light as the mod's other arms |
| Price, ingredients, store, loot, deconstruct | DLC values | Unchanged | Keeps the DLC economy |

## Known limits and testing status

- Run in game on 2026-12-10 (single player, Barotrauma 1.15.38.1, LuaCs on, version 1.0.3) with no fault found: the Flamer, HMG, Armblade and Propulsion arms' modes and look, the HMG loading its magazine with no flashlight slot, the flashlight mode, the tool wheel, the automatic hand and the arm light.
- Not run in game: the Kinetic Hammer on its own, the quality bonus, crafting, the old-save rows (X6 to X8) and deconstructing (X9).
- Outpost and enemy NPCs can wear the Armblade. How bots use the added flashlight mode has not been checked.
- These five arms and their weapons are overrides of the DLC items: copies of the current DLC items with this mod's changes. A DLC update that changes these arms needs a mod update before it shows up. Another mod that overrides any of them conflicts with this one, and the mod higher in the load order wins. If another mod's arm wins with only one tool slot, the mod's Lua leaves that arm alone and says so in the console.
- Removing the mod puts the arms back to the DLC versions. The arm flashlight and the battery in it are lost, so take the battery out first.

Source: ProstheticsPlus/Items/descendantarms.xml, ProstheticsPlus/Items/armlight.xml, ProstheticsPlus/Lua/core.lua, ProstheticsPlus/Lua/autohand.lua, ProstheticsPlus/Lua/armlight.lua, ProstheticsPlus/Texts/English.xml
