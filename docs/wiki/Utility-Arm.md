# Utility Arm

Prosthetics Plus expands the Home & Harbor DLC **Utility Arm Prosthetic** from four modes to seven.
It keeps the screwdriver, wrench, and welding tool, and adds a plasma cutter, a crowbar, and a flashlight.
The DLC **Worn Utility Arm Prosthetic** inherits all seven modes as well.

## Modes

| Mode | Tool name | What it does | Power or fuel |
|---|---|---|---|
| 0 | Bare hand | Normal empty hand. | None |
| 1 | Utility Arm (Screwdriver) | Repairs and rewires electrical devices. | None |
| 2 | Utility Arm (Wrench) | Repairs and detaches mechanical devices. | None |
| 3 | Utility Arm (Welding Tool) | Welds hulls and doors one-handed. | Welding Fuel Tank or Incendium Fuel Tank |
| 4 | Utility Arm (Plasma Cutter) | Cuts walls, doors, and ores one-handed. | Oxygen Tank |
| 5 | Utility Arm (Crowbar) | Pries open unpowered doors one-handed. Cannot be swung as a weapon. | None |
| 6 | Arm Flashlight | One-handed flashlight. Also powers the arm's tool lights with LuaCs. | Battery Cell or Fulgurium Battery Cell |

The arm's hand shows in the bare hand, crowbar and flashlight modes. The screwdriver, wrench, welding tool and plasma cutter replace the hand with the tool.
The plasma cutter uses the arm welding tool's look with the vanilla plasma cutter's purple flame, light, and sound.
Do not put a Welding Fuel Tank or Incendium Fuel Tank into the plasma cutter, or an Oxygen Tank into the welding tool: like the vanilla tools, the wrong tank explodes after 1 second of use.

## How to get it

- **Buy:** Sold by the Descendant Engineering Merchant for a base price of 700 marks (store adjusts price). At least 2 are stocked once your Descendants reputation is 20 or higher.
- **Loot:** Can spawn in Descendant medical cabinets (50% chance, 1 item).
- **Fabricate:** Made at a **Fabricator (Descendants)** after unlocking the DLC recipe through research.
  - Ingredients: 3 Titanium-Aluminum Alloy, 1 Steel Bar, 2 Rubber.
  - Skill: Mechanical 50 (anyone can still craft it; skill 50 gives base speed, higher skill is faster, lower skill is slower, and higher skill can raise [Quality](Quality.md)).
  - Base time: 20 seconds (about 16.7 seconds on a submarine at speed 1.2; 4 seconds in an outpost at speed 5.0).
- **Deconstruct:** 15 seconds into 2 Titanium-Aluminum Alloy and 1 Rubber.
- **Worn Utility Arm Prosthetic:** Cannot be bought or fabricated (sell base price 300 marks). Deconstructs in 15 seconds into 2 Scrap and 1 Rubber. Inflicts radiation sickness while worn (0.088 per second below 25; 0.22 per second at 25 or higher).

Empty the welding tool, plasma cutter, and flashlight before deconstructing or selling the arm.
Any fuel tank, oxygen tank, or battery left inside is destroyed with the arm.

## How to use it

1. Install the arm on a missing left or right forearm in the health window (tick **Augments and prostheses**).
2. Switch modes with the arm mode keys: Previous Fire Mode (left arm) or Next Fire Mode (right arm).
3. With LuaCs, hold the mode key to open the [Tool Wheel](Tool-Wheel.md), or press **Shift** plus the mode key to return straight to bare hand.
4. Load fuel, oxygen, or a battery by dragging the tank or cell onto the held tool in your hand slot.
5. With LuaCs, toggle tool beams and glows from the tool wheel's Light slice (see [Arm Light and Battery](Arm-Light-and-Battery.md)).

### Existing saves

The game spawns an arm's built-in tools only when the arm is created.
With LuaCs, Prosthetics Plus checks every saved Utility Arm and Worn Utility Arm within a few seconds of round start and adds any missing tools:

- A 3-tool DLC arm receives the plasma cutter (mode 4), crowbar (mode 5), and flashlight (mode 6).
- A 5-tool arm from an earlier version of this mod receives the flashlight (mode 6).
- If a tool is currently out in your hand, the mod stows it briefly, adds the missing tools, and brings it back. If the console reports that a tool is out of the arm, switch to bare hand manually and it will upgrade.

Without LuaCs, newly crafted or bought arms still have all seven modes, but arms already in an older save keep only the modes they had.

## Compared with vanilla

| Stat | Vanilla or DLC | This mod | Why |
|---|---|---|---|
| Utility Arm modes | 4 (bare hand, screwdriver, wrench, welding tool) | 7 (adds plasma cutter, crowbar, flashlight) | Gives mechanics and engineers a complete tool set in one arm |
| Utility Arm recipe skill | None (DLC) | Mechanical 50 | Enables fabricator quality rolls while keeping the same ingredients and 20 s base time |
| Utility Arm quality | None (DLC) | Normal to Masterwork | Passes quality to tools with LuaCs (see [Quality](Quality.md)) |
| Welding tool quality and light | Quality cleared, no arm light (DLC) | +10% structure repair per level, directional beam range 480 | Restores vanilla welding tool quality and adds the aimed tool light |
| Plasma cutter hands | Two-handed (vanilla) | One-handed, same cut `-0.5`, range 150, Mechanical 50 | Fits on one prosthetic arm with vanilla cutting stats and +10% cutting and detach per quality level |
| Crowbar hands, scale, and combat | Two-handed melee weapon, scale 0.5 (vanilla) | One-handed holdable, scale 0.35, cannot strike | Pries unpowered doors without turning a utility tool into a melee weapon; adds round glow range 200 |
| Arm Flashlight slots | `Any, Head, RightHand, LeftHand`, range 800, drain 0.2/s (vanilla) | One-handed `RightHand, LeftHand`, range 800, drain 0.2/s | Matches vanilla brightness and battery life as an arm tool |

## Known limits and testing status

- The screwdriver and wrench have no arm light because those DLC tools have no physics body in the game; switch to flashlight mode when you need light with them.
- The crowbar carries the vanilla striking power quality line, but it has no effect because the arm crowbar cannot strike.
- Only the earlier five-tool Utility Arm was played through in single player. Multiplayer, the added flashlight mode, arm quality, tool glow, and the save-upgrade step for the flashlight have not been tested in game.
- If you remove the mod, take the oxygen tank out of the plasma cutter and the battery out of the flashlight first; those tools and their contents vanish when the mod is disabled.

Source: ProstheticsPlus/Items/utilityarm.xml, ProstheticsPlus/Items/armlight.xml, ProstheticsPlus/Lua/core.lua, ProstheticsPlus/Texts/English.xml
