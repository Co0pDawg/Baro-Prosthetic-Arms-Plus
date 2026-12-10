# Cybernetic Descendant Scooter Leg

The **Cybernetic Descendant Scooter Leg** combines the Home & Harbor DLC's **Cybernetic Descendant Leg** and **Underwater Scooter Leg Prosthetic** into one leg prosthetic. It looks like the Cybernetic Descendant Leg tinted warm grey, with the scooter motor mounted behind the calf. It requires no Lua For Barotrauma (LuaCs).

This leg has not been run in game yet.

## What it does

- Fits either the left or right leg prosthetic slot (replacing a missing leg and foot).
- **Bite protection:** Cuts bite-wound damage on that leg by 10% (0.9x multiplier). This works even without a battery.
- **Powered movement and swimming** (while holding a charged, unbroken battery cell):
  - **+10% movement speed** (from the Cybernetic Descendant Leg).
  - **+50% swimming speed** (from the Underwater Scooter Leg Prosthetic).
  - Lets you **swim fast while encumbered** (for example while dragging a crewmate or carrying heavy cargo).
  - Produces bubbles and scooter sound (range 500) while fast-swimming.
- **Battery drain:** Drains 0.2 condition per second while fast-swimming (500 seconds, or about 8 minutes 20 seconds, on a Battery Cell; 1000 seconds, or about 16 minutes 40 seconds, on a Fulgurium Battery Cell). Walking does not drain the battery.
- **Battery requirement:** Unlike the plain Cybernetic Descendant Leg, **both** speed bonuses (+10% movement and +50% swimming) require a charged, unbroken battery inside the leg. Without a battery, walking and swimming speeds are normal, and only the 10% bite-wound reduction stays active.
- **Monster detection:** Attracts monsters at sound range 3000 and sight range 3000, matching the Underwater Scooter Leg Prosthetic.

## How to get it

- **Fabricator:** Fabricator (Descendants)
- **Time:** 20 seconds
- **Skill:** Medical 50
- **Research required:** None
- **Ingredients:** 1 Cybernetic Descendant Leg, 1 Underwater Scooter Leg Prosthetic (both undamaged; legs you are wearing count if undamaged)
- **Battery tip:** Take any battery out of the Underwater Scooter Leg Prosthetic before crafting, or the fabricator drops it loose on the floor.
- **Store and loot:** Not sold in stores (base value 1200) and does not spawn as loot
- **Deconstruct:** 15 seconds -> 2 Titanium-Aluminum Alloy, 2 Steel Bar, 1 FPGA Circuit (same output as the Cybernetic Descendant Leg; any battery inside comes out with the materials)

## How to use it

1. Equip the leg in your Left Leg or Right Leg prosthetic slot (after amputation, as with any leg prosthetic).
2. Open the leg's single battery slot and insert a Battery Cell or Fulgurium Battery Cell.
3. With a charged battery the leg gives +10% movement speed and +50% swimming speed. Hold sprint while swimming to swim fast, also when carrying something heavy; fast swimming is what drains the battery.
4. Recharge or swap the battery cell when it runs dry. You can wear two scooter legs if both legs are replaced.

## Compared with vanilla

| Stat | Home & Harbor DLC | Cybernetic Descendant Scooter Leg | Why |
|---|---|---|---|
| Bite-wound damage on leg | 0.9x (Descendant Leg) / 1.0x (Scooter Leg) | 0.9x (works without battery) | Keeps the Descendant Leg's bite protection |
| Movement speed | +10%, no battery needed (Descendant Leg) / none (Scooter Leg) | +10%, requires a charged battery | Combines both legs; shares the scooter leg's battery check |
| Swimming speed | None (Descendant Leg) / +50%, requires a charged battery (Scooter Leg) | +50%, requires a charged battery | Keeps the Scooter Leg's swimming boost |
| Fast-swim while encumbered | No (Descendant Leg) / Yes with battery (Scooter Leg) | Yes with battery | Keeps the Scooter Leg's encumbered swimming |
| Battery slot and drain | None (Descendant Leg) / 1 cell, -0.2 condition/s while fast-swimming (Scooter Leg) | 1 cell, -0.2 condition/s while fast-swimming | Matches the Scooter Leg's drain |
| Monster detection | None (Descendant Leg) / sound 3000, sight 3000 (Scooter Leg) | Sound 3000, sight 3000 | Keeps the Scooter Leg's noise and visibility drawback |
| Fabricate | Not craftable (both DLC legs are bought or looted) | Descendant Fabricator, 20 s, Medical 50; 1 Descendant Leg + 1 Scooter Leg | Craft-only combination of both DLC legs |
| Base value | 800 (Descendant Leg) + 400 (Scooter Leg) | 1200 (not sold, not loot) | Sum of both ingredients |
| Deconstruct | 15 s -> 2 Titanium-Aluminum Alloy, 2 Steel Bar, 1 FPGA Circuit (Descendant); 20 s -> 1 Alloy, 1 Copper, 1 Tin, 1 Plastic (Scooter) | 15 s -> 2 Titanium-Aluminum Alloy, 2 Steel Bar, 1 FPGA Circuit | Matches the Descendant Leg's deconstruct output |

See also: [Balance](Balance.md), [Install and Multiplayer](Install-and-Multiplayer.md), [Home](Home.md).

Source: ProstheticsPlus/Items/legs.xml, ProstheticsPlus/Texts/English.xml
