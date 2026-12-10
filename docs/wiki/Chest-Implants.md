# Chest Implants

Prosthetics Plus adds three chest implants built from the vanilla **Body Armor**, the Home & Harbor DLC's **Body Armor (Descendants)**, and the vanilla **Safety Harness**. They are worn in the **Health Interface** slot, leaving your Outer Clothing slot free for a diving suit or another vest.

The chest implants were run in game on 2026-12-10 (single player, Barotrauma 1.15.38.1): each showed its port and description, installed in the health window, worked under a diving suit, and two were worn together with the Health Interface Second Slot mod. The harness cap has not been run in game yet.

## How they work

- **Slot:** Health Interface (the same slot as eye prosthetics and the Gene Splicer). You install and remove them by hand in the health window; no amputation or surgery is required.
- **One slot in vanilla:** Because Barotrauma has one Health Interface slot, you cannot wear a chest implant at the same time as an [eye prosthetic](Eyes.md) or a Gene Splicer. A separate mod, Health Interface Second Slot (not yet published), is planned to add a second slot.
- **Two-thirds protection:** Every chest implant provides two-thirds of the original item's damage reduction and water-flow resistance.
- **Look:** Each implant adds a small tinted port on the chest with a faint glow (range 12, no shadows). It does not attract monsters. Outer armor draws over the port, and a diving suit hides the port (its faint glow still shows).
- **LuaCs requirement:** All three implants work without Lua For Barotrauma (LuaCs). With LuaCs enabled, the **harness cap** applies when wearing both the Integrated Safety Harness and a vanilla Safety Harness.

## How to get them

All three implants are craft-only: none is sold in stores and none spawns as loot. All crafting ingredients must be undamaged. Deconstructing returns the original armor or harness, while the 2 Titanium-Aluminum Alloy are not returned.

| Implant | Fabricator | Time | Skill | Ingredients | Deconstruct | Base value | Port tint |
|---|---|---|---|---|---|---|---|
| **Subdermal Body Armor** | Fabricator | 30 s | Weapons 50 | 1 Body Armor, 2 Titanium-Aluminum Alloy | 40 s -> 1 Body Armor | 780 | Pale blue |
| **Subdermal Descendant Armor** | Fabricator (Descendants) | 30 s | Weapons 50 | 1 Body Armor (Descendants), 2 Titanium-Aluminum Alloy | 40 s -> 1 Body Armor (Descendants) | 800 | Pale violet |
| **Integrated Safety Harness** | Fabricator | 30 s | Mechanical 50 | 1 Safety Harness, 2 Titanium-Aluminum Alloy | 20 s -> 1 Safety Harness | 420 | Amber |

The Integrated Safety Harness recipe does not require the Mechanic's Safety First talent, since it takes an existing Safety Harness as an ingredient.

## How to use them

1. Craft the implant at its fabricator from the original armor or harness plus 2 Titanium-Aluminum Alloy.
2. Open the health window and place the implant in the Health Interface slot.
3. Protection applies automatically while worn, and your Outer Clothing slot remains free.

## Compared with vanilla

### Subdermal Body Armor and Subdermal Descendant Armor

Both cover the **torso** only, deflect projectiles, and play the armor hit sound. In the game files, vanilla Body Armor and DLC Body Armor (Descendants) have identical protection values, so both subdermal implants have identical protection as well.

| Stat | Body Armor / Body Armor (Descendants) | Subdermal Implant | Why |
|---|---|---|---|
| Slot | Outer Clothing | Health Interface | Leaves Outer Clothing free for another suit or armor |
| Protected limb | Torso | Torso | Matches the original armor |
| Burn damage taken | 0.90x (10% reduction) | 0.93x (7% reduction) | Two-thirds of original reduction |
| Blunt trauma, lacerations, gunshot wounds | 0.30x (70% reduction) | 0.53x (47% reduction) | Two-thirds of original reduction |
| Bite wounds, explosions | 0.50x (50% reduction) | 0.67x (33% reduction) | Two-thirds of original reduction |
| Bleeding | 0.20x (80% reduction) | 0.47x (53% reduction) | Two-thirds of original reduction |
| Deflects projectiles | Yes | Yes | Kept from the original armor |
| Fabricate | 30 s, Weapons 40, 3 Ballistic Fiber | 30 s, Weapons 50, 1 original armor + 2 Titanium-Aluminum Alloy | Upgrade on top of an existing armor |
| Base value | 480 (Body Armor) / 500 (Descendant) | 780 / 800 (not sold, not loot) | Original value plus 300 for 2 Titanium-Aluminum Alloy |
| Deconstruct | 40 s -> 2 Ballistic Fiber | 40 s -> 1 original armor | Recovers the original armor; alloy is spent |

### Integrated Safety Harness

Covers the **torso, both upper arms, both forearms, and both hands** (the same limbs as the vanilla Safety Harness, without hiding your arms).

| Stat | Vanilla Safety Harness | Integrated Safety Harness | Why |
|---|---|---|---|
| Slot | Outer Clothing | Health Interface | Leaves Outer Clothing free while keeping harness protection |
| Protected limbs | Torso, both upper arms, forearms, hands | Torso, both upper arms, forearms, hands | Matches the original harness |
| Laceration damage taken | 0.10x (90% reduction) | 0.40x (60% reduction) | Two-thirds of original reduction |
| Burn damage taken | 0.10x (90% reduction) | 0.40x (60% reduction) | Two-thirds of original reduction |
| Stun taken | 0.25x (75% reduction) | 0.50x (50% reduction) | Two-thirds of original reduction |
| Water-flow resistance | 90% (0.90) | 60% (0.60) | Two-thirds of original resistance |
| Talent required to craft | Safety First (Mechanic) | None (takes an existing Safety Harness) | Anyone who owns a harness can implant it |
| Fabricate | Fabricator, 30 s, Mechanical 25; 2 Rubber, 1 Steel Bar, 2 Organic Fiber | Fabricator, 30 s, Mechanical 50; 1 Safety Harness, 2 Titanium-Aluminum Alloy | Upgrade on top of an existing harness |
| Base value | 120 | 420 (not sold, not loot) | Original value plus 300 for 2 Titanium-Aluminum Alloy |
| Deconstruct | 20 s -> 1 Rubber, 1 Steel Bar, 1 Organic Fiber | 20 s -> 1 Safety Harness | Recovers the harness; alloy is spent |

## The harness cap (LuaCs)

Without a cap, wearing an Integrated Safety Harness (60%) together with a vanilla Safety Harness (90%) adds up to 150%, which Barotrauma clamps to **100%** water-flow resistance.

With Lua For Barotrauma (LuaCs) enabled:

- Wearing **both** the Integrated Safety Harness and a vanilla Safety Harness caps the pair at **95%** water-flow resistance (instead of 100%).
- Wearing only the Integrated Safety Harness gives **60%**, and wearing only a vanilla Safety Harness gives **90%**.
- Carrying a vanilla Safety Harness in your inventory without wearing it does not trigger the cap.
- Other sources of water-flow resistance (talents, afflictions, or other gear) still add on top of the pair up to 100%.
- In multiplayer, every machine (the server and each player's game) calculates the cap locally, so every machine needs LuaCs for it. See [Install and Multiplayer](Install-and-Multiplayer.md).
- Without LuaCs, wearing both items together reaches 100% water-flow resistance.

See also: [Eye Prosthetics](Eyes.md), [Balance](Balance.md), [Install and Multiplayer](Install-and-Multiplayer.md), [Home](Home.md).

Source: ProstheticsPlus/Items/chest.xml, ProstheticsPlus/Lua/chest.lua, ProstheticsPlus/Texts/English.xml
