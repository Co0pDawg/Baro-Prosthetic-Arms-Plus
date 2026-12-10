# Arm Light and Battery

Every arm in Prosthetics Plus has a built-in flashlight mode, and with LuaCs every arm also gains tool lights and a single shared battery system.

## Flashlight mode (no LuaCs needed)

Every arm in this mod includes **Arm Flashlight** as a built-in mode:

- **Utility Arm Prosthetic** and **Worn Utility Arm Prosthetic:** mode 6
- **Medic Arm Prosthetic** and **Advanced Medic Arm Prosthetic:** mode 4
- **Diver's Arm Prosthetic:** mode 4
- **Security Arm Prosthetic:** mode 2
- **Flamer Arm**, **HMG Arm**, **Kinetic Hammer**, **Armblade**, and **Propulsion Arm** ([Descendant Arms](Descendant-Arms.md)): mode 2

The flashlight starts empty. Switch to flashlight mode and drag a **Battery Cell** (100 charge) or **Fulgurium Battery Cell** (200 charge) onto the held flashlight in your hand slot.

- Directional cone, range 800 (same as a vanilla Flashlight).
- Drains 0.2 condition per second while held (~500 seconds on a full Battery Cell; ~1000 seconds on a Fulgurium Battery Cell).
- Nothing lights while the arm is in bare hand mode.

## Tool beams and glows (needs LuaCs)

With LuaCs (in multiplayer, on both the server and your own game), you can switch on a light that shines while another tool is in the arm's hand.

### Switching the light

1. Hold the arm's mode key to open the [Tool Wheel](Tool-Wheel.md).
2. Pick the **Light** slice (the flashlight icon at the end of the wheel).
3. The center hub shows **Light: on** or **Light: off** (or **no battery** when the arm has no charged cell).

Each arm has its own switch. The switch stays on across tool switches and bare hand mode, but resets to off when you take the arm off, die, end the round, or load a save.
While shining, a tool light drains the arm's battery at 0.2 condition per second (checked every 0.25 seconds; paused when the game is paused).

### Which tools shine

| Light type | Shape and range | Tools |
|---|---|---|
| Flashlight mode | Directional cone, range 800 | Arm Flashlight on every arm of the mod |
| Aimed tool beam | Directional cone, range 480 (60% of flashlight) | Utility Arm (Welding Tool), Utility Arm (Plasma Cutter), Medic Arm (Syringe Gun), Medic Arm (Advanced Syringe Gun), Diver's Arm (Harpoon Gun), Diver's Arm (Flare Launcher), Flamer Arm (Flamer), HMG Arm (HMG) |
| Swinging or hanging glow | Round glow, range 200 (matches Diving Suit helmet light) | Utility Arm (Crowbar), Medic Arm (Bone Saw), Medic Arm (Medicine Pouch), Diver's Arm (Diving Knife), Diver's Arm (Sonar), Security Arm (Stun Baton), Kinetic Hammer, Armblade, Propulsion Arm (Propulsor) |
| No light | None | Bare hand, Utility Arm (Screwdriver), Utility Arm (Wrench), Security Arm mounted weapon |

The DLC screwdriver and wrench have no physics body in the game, so a light on them cannot shine; use flashlight mode instead.
Aimed beams start at the middle of the tool and point where the tool aims. Swinging and hanging tools use a round glow around the hand so the light does not sweep wildly across the room.

## One battery per arm (needs LuaCs)

With LuaCs (in multiplayer, on the server only), the single battery cell stored in an arm's flashlight powers everything on that arm:

- Flashlight mode and tool beams or glows.
- **Security Arm (Stun Baton)** hits.
- **Diver's Arm (Sonar)** pings.
- **Diver's Arm (Harpoon Gun)** coil-rifle shots (when a Harpoon Coil-Rifle is in the gun slot).

### Automatic cell movement

- Switching to the stun baton or wrist sonar moves the flashlight's battery cell into that tool automatically, as long as the tool's slot is empty.
- Switching away (by mode key, tool wheel, Shift stow, Automatic Hand, or taking the arm off) moves the cell back into the flashlight if the flashlight is empty.
- If a tool already holds its own battery cell, nothing overwrites it and no cell is ever dropped, spawned, or deleted.
- At round end, a held tool keeps its cell across the save and returns it on the next switch.
- Without LuaCs, cells do not move automatically; each tool needs its own battery cell and pays full vanilla cost.

### Battery cost by arm quality

Higher arm [Quality](Quality.md) reduces per-use battery cost on the stun baton, wrist sonar, and coil-rifle mode.
Flashlight mode and tool lights always drain 0.2 per second at every quality level.

| Arm quality | Cost share | Stun baton hit (vanilla 12.5) | Wrist sonar ping (vanilla 1.0) | Coil-rifle shot (vanilla 8.3) | Light drain per second |
|---|---|---|---|---|---|
| Normal (0) | 100% | 12.5 | 1.0 | 8.3 | 0.2 |
| Good (1) | 85% | 10.625 | 0.85 | 7.055 | 0.2 |
| Excellent (2) | 70% | 8.75 | 0.70 | 5.81 | 0.2 |
| Masterwork (3) | 50% | 6.25 | 0.50 | 4.15 | 0.2 |

## Compared with vanilla

| Stat | Vanilla or DLC | This mod | Why |
|---|---|---|---|
| Flashlight range and drain | Range 800, drain 0.2/s, slots `Any, Head, RightHand, LeftHand` (vanilla Flashlight) | Range 800, drain 0.2/s, slots `RightHand, LeftHand` | Keeps vanilla performance as a built-in arm mode |
| Aimed tool beam | No light on tools unless holding a separate flashlight | Directional beam range 480, drain 0.2/s (LuaCs) | Lights your work at 60% range so flashlight mode stays stronger |
| Tool glow | Diving Suit helmet light: range 200, no battery (vanilla) | Round glow range 200, drain 0.2/s from arm battery (LuaCs) | Matches helmet light size without flailing beams on melee or hanging tools |
| Battery management | Separate cell per tool, 100% cost (vanilla) | One shared cell per arm; 85% / 70% / 50% per-use cost at Good / Excellent / Masterwork (LuaCs) | Removes juggling multiple cells on one arm and rewards higher arm quality |

## Known limits and testing status

- Empty an arm's flashlight before deconstructing, selling, or removing the mod; any battery inside is destroyed with the arm.
- The game recalculates moving-light shadows every frame only for the vanilla flashlight item, so shadows from Arm Flashlight and tool beams may update slightly less often while moving.
- Earlier tool beams were run once in single player (which led to changing swinging and hanging tools to glows). Flashlight mode, tool glows, battery drain, one battery per arm, quality battery savings, and multiplayer syncing have not been tested in game.

Source: ProstheticsPlus/Items/armlight.xml, ProstheticsPlus/Items/utilityarm.xml, ProstheticsPlus/Items/medicarm.xml, ProstheticsPlus/Items/diverarm.xml, ProstheticsPlus/Items/securityarm.xml, ProstheticsPlus/Items/descendantarms.xml, ProstheticsPlus/Lua/armlight.lua, ProstheticsPlus/Lua/battery.lua, ProstheticsPlus/Texts/English.xml
