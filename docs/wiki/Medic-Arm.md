# Medic Arm

Prosthetics Plus adds two medical arm prosthetics modeled on the Home & Harbor DLC Armblade: the **Medic Arm Prosthetic** (pale green) and the **Advanced Medic Arm Prosthetic** (pale blue).

## Modes

| Mode | Medic Arm Prosthetic | Advanced Medic Arm Prosthetic | What it does |
|---|---|---|---|
| 0 | Bare hand | Bare hand | Normal empty hand. |
| 1 | Medic Arm (Bone Saw) | Medic Arm (Bone Saw) | Melee bone saw; also performs surgery with LuaCs. |
| 2 | Medic Arm (Syringe Gun) | Medic Arm (Advanced Syringe Gun) | One-handed syringe gun. Arm hand is hidden in this mode. |
| 3 | Medic Arm (Medicine Pouch) | Medic Arm (Medicine Pouch) | Holds 1 stack of medical or chemical items. Invisible in hand. |
| 4 | Arm Flashlight | Arm Flashlight | One-handed flashlight (range 800). Also feeds tool lights with LuaCs. |

### Always-on health scanner (Advanced Medic Arm)

While you wear the **Advanced Medic Arm Prosthetic**, its built-in health scanner stays active in every mode, including bare hand.

- Shows nearby characters' health near your cursor at range 500 (fade distance 50), matching the vanilla Health Scanner HUD.
- Adds the scanner's faint green screen-edge glow while worn.
- Needs no battery and turns off when you remove the arm.
- The regular **Medic Arm Prosthetic** does not have a health scanner.

## How to get them

### Medic Arm Prosthetic

- **Buy:** Sold by the Descendant Medical Merchant for a base price of 700 marks (store adjusts price). At least 2 are stocked once your Descendants reputation is 20 or higher.
- **Fabricate:** Made at a **Fabricator (Descendants)** with no research needed.
  - Ingredients: 3 Titanium-Aluminum Alloy, 2 Plastic, 2 Rubber.
  - Skill: Medical 50 (base time 20 seconds; about 16.7 seconds on a submarine at speed 1.2, 4 seconds in an outpost at speed 5.0; faster above 50, slower below).
- **Deconstruct:** 15 seconds into 2 Titanium-Aluminum Alloy and 1 Plastic.
- **Loot:** Never appears as loot.

### Advanced Medic Arm Prosthetic

- **Buy:** Not sold in stores. Can be sold for a base price of 1000 marks (store adjusts price).
- **Fabricate:** Made at a **Medical Fabricator** with no research needed.
  - Ingredients: 1 undamaged **Medic Arm Prosthetic** and 1 undamaged **Advanced Syringe Gun** (doctor talent item).
  - Skill: Medical 50 (base time 20 seconds).
- **Deconstruct:** 15 seconds into 1 **Medic Arm Prosthetic** with fresh default tools. The Advanced Syringe Gun is not returned.
- **Loot:** Never appears as loot.

Before crafting an Advanced Medic Arm or deconstructing or selling either arm:

- Empty the medicine pouch, syringe gun, and flashlight first. Items inside an arm are destroyed when the arm is consumed, deconstructed, or sold (syringes inside an ingredient Advanced Syringe Gun drop loose at the fabricator).
- Put the ingredient Medic Arm into the Medical Fabricator's input slots or take off your worn Medic Arm first. Fabricators can pull ingredients straight from prosthetic slots.

## How to use them

1. Install the arm on a missing left or right forearm in the health window (tick **Augments and prostheses**).
2. Switch modes with Previous Fire Mode (left arm) or Next Fire Mode (right arm), or use the [Tool Wheel](Tool-Wheel.md) with LuaCs.
3. With LuaCs, an older 3-tool Medic Arm from a previous save automatically receives its flashlight as mode 4 shortly after round start.

### Loading the syringe gun and medicine pouch

Switch to mode 2 or mode 3 so the tool's slot appears next to your hand slot:

- **Syringe gun (Medic Arm):** 1 slot holding up to 4 syringes. Uses Weapons 20 and Medical 30.
- **Advanced syringe gun (Advanced Medic Arm):** 2 slots holding up to 8 syringes each. Uses Weapons 30 and Medical 50.
- **Medicine pouch:** 1 slot for any item tagged medical or chemical (bandages, syringes, blood packs, and similar items), up to that item's normal stack size. Tools and weapons do not fit. Contents stay inside across mode switches and unequip. The pouch is invisible in the hand and shows a belt-of-pouches icon in the hand slot.

### Surgery with the bone saw

Using the built-in bone saw for limb amputation requires LuaCs on your own game. In multiplayer, the server does not need LuaCs for saw surgery.

1. Switch the arm to mode 1 (**Medic Arm (Bone Saw)**).
2. Open the health window on the patient (a crew member or yourself) and select the limb to remove.
3. **Double-click the bone saw in your arm's hand slot** (both clicks must land on the saw).
4. Wait out the short treatment cooldown and repeat until the limb comes off.

Anesthesia, trauma, bleeding, stun, and skill checks work the same as a vanilla Bone Saw.
The saw stays in your arm's hand and is not consumed.
Dragging the saw onto a limb does not work because the game blocks dragging built-in arm tools.
Without LuaCs, double-clicking the arm's saw does nothing; use a vanilla Bone Saw for surgery.

## Compared with vanilla

| Stat | Vanilla or DLC | This mod | Why |
|---|---|---|---|
| Bone saw slots and size | `RightHand, LeftHand, Any`, scale 0.5 (vanilla) | `RightHand, LeftHand`, scale 0.43, wrist-mounted | Extends cleanly from the wrist like the DLC Armblade; keeps reload 1 s, range 100, Medical 40, lacerations 8, amputation 8 per stroke; adds glow range 200 |
| Bone saw surgery | Drag or double-click in health window (vanilla) | Double-click in hand slot (needs LuaCs) | Built-in arm tools cannot be dragged; Lua forwards double-clicks to the vanilla treatment call |
| Syringe gun hands and size | Two-handed, scale 0.5 (vanilla) | One-handed, scale 0.3, hand hidden | Keeps 1 slot x 4 syringes, Weapons 20, Medical 30, spread 0°/10°; adds beam range 480 |
| Advanced syringe gun hands and HUD | Two-handed, scale 0.5, scanner only while held (vanilla) | One-handed, scale 0.3, scanner moved onto arm | Keeps 2 slots x 8 syringes, launch impulse 10, Weapons 30, Medical 50, spread 0°/10°; adds beam range 480 |
| Health scanner slot | Head slot via Health Scanner HUD, range 500, fade 50 (vanilla) | Built into Advanced Medic Arm, always on, range 500, fade 50 | Leaves the head slot free for a helmet while keeping vanilla scanner range and no battery drain |
| Medicine pouch | No vanilla counterpart | 1 slot for medical or chemical items | Quick medical storage on the arm; adds glow range 200 |
| Arm quality | DLC arms have none | Normal to Masterwork | Medic arm tools have no vanilla quality stats, but arm [Quality](Quality.md) is tracked on the arm |

## Known limits and testing status

- On the right arm the forearm covers the bone saw handle; on the left arm the game draws held items in front of the arm, so the handle shows over the forearm.
- There is no worn (damaged) Medic Arm.
- An earlier Medic Arm build was run once in single player (the floating saw bug from that build is fixed here). The updated saw placement, Advanced Medic Arm, always-on health scanner, hidden hand in syringe gun mode, flashlight mode, tool lights, save upgrade, automatic hand on medic arms, and multiplayer have not been tested in game.

Source: ProstheticsPlus/Items/medicarm.xml, ProstheticsPlus/Items/armlight.xml, ProstheticsPlus/Lua/saw.lua, ProstheticsPlus/Lua/core.lua, ProstheticsPlus/Texts/English.xml
