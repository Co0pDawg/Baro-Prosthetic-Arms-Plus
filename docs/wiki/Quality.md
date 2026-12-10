# Quality

Every arm prosthetic in Prosthetics Plus — including the upgraded DLC **Utility Arm Prosthetic** and **Worn Utility Arm Prosthetic** — has a quality level: **Normal (0)**, **Good (1)**, **Excellent (2)**, or **Masterwork (3)**.

## Crafting higher-quality arms

Barotrauma rolls crafted item quality from a recipe's required skill and your fabrication talents.
Every craftable arm in this mod asks for a skill at level 50:

| Arm | Fabricator | Recipe skill |
|---|---|---|
| Utility Arm Prosthetic | Fabricator (Descendants) | Mechanical 50 (added over DLC recipe) |
| Medic Arm Prosthetic | Fabricator (Descendants) | Medical 50 |
| Advanced Medic Arm Prosthetic | Medical Fabricator | Medical 50 |
| Diver's Arm Prosthetic | Fabricator | Weapons 50 |
| Security Arm Prosthetic | Fabricator (Descendants) | Weapons 50 |
| Flamer Arm, HMG Arm, Kinetic Hammer, Armblade ([Descendant Arms](Descendant-Arms.md)) | Fabricator (Descendants) | Weapons 50 (added over DLC recipe) |
| Propulsion Arm ([Descendant Arms](Descendant-Arms.md)) | Fabricator | Weapons 50 (added over DLC recipe) |

- Anyone can still craft an arm below skill 50 (it takes longer: about 4x slower at skill 49, up to 16x slower at skill 0).
- Skill above 60 adds a chance for **Good** quality; skill above 80 adds a chance for **Excellent**; at skill 100 both bonus rolls are certain, so every arm comes out at least **Excellent**.
- Talents that raise fabrication quality add on top, up to **Masterwork**.

## How quality affects built-in tools

An arm's quality does nothing on the arm item itself.
With **LuaCs** (in multiplayer, on the server and every player's game), the arm passes its quality level down to its built-in tools on creation, load, round start, and reload.
Without LuaCs, tools keep whatever quality level they already have (Normal on newly crafted arms).

| Built-in tool | Bonus per quality level (+1 Good, +2 Excellent, +3 Masterwork) | Source vanilla tool |
|---|---|---|
| Utility Arm (Welding Tool) | Structure repair +10% | Welding Tool |
| Utility Arm (Plasma Cutter) | Structure cutting +10%, detach speed +10% | Plasma Cutter |
| Utility Arm (Crowbar) | Striking power +10% (no effect; arm crowbar cannot strike) | Crowbar |
| Diver's Arm (Harpoon Gun) | Firepower +10% | Harpoon Gun |
| Diver's Arm (Diving Knife) | Striking power +10% | Diving Knife |
| Security Arm (Stun Baton) | Striking power +25% | Stun Baton |
| HMG Arm (HMG) | Firepower +10% (gained: the DLC cleared it) | HMG |
| Kinetic Hammer | Striking power +10% (gained: the DLC cleared it) | Diving Knife (its parent item) |
| Armblade | Striking power +10% (gained: the DLC cleared it) | Diving Knife (its parent item) |

### Tools without quality stats

These built-in tools have no quality stats (matching their vanilla counterparts or DLC originals):

- Medic Arm (Bone Saw), Medic Arm (Syringe Gun), Medic Arm (Advanced Syringe Gun), Medic Arm (Medicine Pouch)
- Diver's Arm (Sonar), Diver's Arm (Flare Launcher)
- Flamer Arm (Flamer) (the vanilla Flamer has none), Propulsion Arm (Propulsor) (the DLC original has none)
- Arm Flashlight
- Utility Arm (Screwdriver), Utility Arm (Wrench) (DLC originals clear quality; in vanilla, repair speed is read from the device being repaired)

### Special cases

- **Battery efficiency (LuaCs):** Arm quality also reduces battery cost per stun baton hit, wrist sonar ping, and coil-rifle shot: 100% at Normal, 85% at Good, 70% at Excellent, and 50% at Masterwork. See [Arm Light and Battery](Arm-Light-and-Battery.md).
- **Diver's Arm gun slot (LuaCs):** Storing a Harpoon Gun or Harpoon Coil-Rifle in slot 1 makes the arm's harpoon gun use the stored gun's quality instead of the arm's quality. See [Diver's Arm](Divers-Arm.md).
- **Security Arm weapon mount (LuaCs):** A mounted weapon always keeps its own quality level. See [Security Arm](Security-Arm.md).

## Setting arm quality with the console

With LuaCs, you can set the quality of worn Prosthetics Plus arms using the console (F3):

```text
pp_armquality <0-3|normal|good|excellent|masterwork> [character name]
```

- **Level:** Accepts `0` to `3` or `normal`, `good`, `excellent`, `masterwork` (any letter case).
- **Character name:** Optional in single player and for players in multiplayer (defaults to your own character). Required when run from a dedicated server console. Supports spaces and any letter case.
- **Response:** Prints `pp_armquality: N of character's arms set to level` (or an error if the level, character, or worn arm is missing).
- **Multiplayer permissions:** Runs on the server. The host can always use it; other players need console permission from the server (`givecommandperm player pp_armquality`). Server tool stats update immediately, while clients see the new quality label starting on the next round or campaign load.

## Compared with vanilla

| Stat | Vanilla or DLC | This mod | Why |
|---|---|---|---|
| DLC prosthetic arms | No quality component, no recipe skill | Quality Normal to Masterwork, recipe skill 50 | Lets skilled crafters make better prosthetics |
| Utility Arm Welding Tool | DLC clears vanilla quality | Restores +10% structure repair per level | Keeps vanilla welding progression |
| Harpoon Gun Arm gun | DLC clears vanilla quality | Restores +10% firepower per level (or stored gun's quality) | Keeps vanilla harpoon progression |
| Battery cost by quality | Always 100% per use | 85% / 70% / 50% at Good / Excellent / Masterwork (LuaCs) | Gives quality value on battery-powered arm tools |

## Known limits and testing status

- Arm quality, tool quality hand-down, the Diver's Arm gun slot, the `pp_armquality` console command, and multiplayer syncing have not been tested in game.
- If the quality script hits an unexpected engine error, it logs `arm quality off` once, closes gun slots, resets coil-rifle guns and flare launchers to plain mode, keeps existing tool quality levels, and keeps the sale and deconstruction protections active.

Source: ProstheticsPlus/Lua/quality.lua, ProstheticsPlus/Lua/battery.lua, ProstheticsPlus/Items/utilityarm.xml, ProstheticsPlus/Items/medicarm.xml, ProstheticsPlus/Items/diverarm.xml, ProstheticsPlus/Items/securityarm.xml, ProstheticsPlus/Items/descendantarms.xml
