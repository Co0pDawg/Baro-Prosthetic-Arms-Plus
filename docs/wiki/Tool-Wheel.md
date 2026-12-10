# Tool Wheel, Automatic Hand, and Arm in Front

Prosthetics Plus includes three LuaCs helper features for prosthetic arms: a radial **Tool Wheel**, an **Automatic Hand**, and **Arm in Front** drawing.
All three require Lua For Barotrauma (LuaCs).

## Tool Wheel

The Tool Wheel lets you pick any mode directly on any multi-mode prosthetic arm that does not lock its mode (every arm in this mod, including the five [Descendant Arms](Descendant-Arms.md): Flamer Arm, HMG Arm, Kinetic Hammer, Armblade, and Propulsion Arm; and compatible modded arms).
It runs on your own game only; multiplayer servers do not need LuaCs for mode switching.

### Controls

| Input | Action |
|---|---|
| Tap arm mode key | Cycles to the next mode when you release the key. |
| Hold arm mode key (`0.25` s or longer) | Opens the radial Tool Wheel around your mouse cursor. Move toward a slice and release to switch directly. |
| **Shift** + arm mode key | Immediately stows the arm's tool back to bare hand (mode 0) on key press. |
| Release in center hub | Cancels and keeps your current mode. |

The left arm uses Previous Fire Mode and the right arm uses Next Fire Mode.
Because **Shift** is also the default Run key, pressing a mode key while running puts your arm tool away instead of cycling modes.
If you bind a mode key to a mouse button, tapping still cycles modes, but holding does not open the wheel because the game reports mouse buttons only on release.

### Wheel layout

- Compact ring about 300 pixels across at normal HUD scale (scales up with HUD scale), with a center cancel hub about 124 pixels across.
- Bare hand icon sits at the top, each tool's inventory icon runs clockwise, and the **Light** slice sits last (flashlight icon: green when on, dimmed when off or without a battery).
- A green dot on the rim marks your current mode.
- Moving toward a slice highlights it in green and shows its short name in the center hub with `release to select` underneath (`Cancel` and `release to keep mode` in the center).
- After installing or updating the mod, restart the game so short names (such as `Bone Saw`) load instead of full item names (`Medic Arm (Bone Saw)`).

### When the wheel stays out of the way

The wheel does not open while the game is paused, while the pause menu, settings menu, console, tab menu, event dialog, chat box, or health window is open, while aiming a Sprayer in your other hand, or while you are stunned, unconscious, or have locked hands.
Pressing Esc or F3 while the wheel is open closes it without switching modes.

If another mod ships its own copy of the shared tool wheel script, only the newest version runs so taps never fire twice.

## Automatic Hand

When a tool from a Prosthetics Plus arm is out and you try to pick up something that needs that hand, Automatic Hand stows the tool, lets you take the item, and restores the tool once that hand is free again.

- **Covered arms:** Utility Arm Prosthetic, Worn Utility Arm Prosthetic, Medic Arm Prosthetic, Advanced Medic Arm Prosthetic, Diver's Arm Prosthetic, Security Arm Prosthetic (including a mounted weapon), and the five [Descendant Arms](Descendant-Arms.md) (Flamer Arm, HMG Arm, Kinetic Hammer, Armblade, and Propulsion Arm). It does not stow the crude DLC arms or other mods' arms.
- **How it restores:** Checks every 0.25 seconds (up to 3 tries) once the hand is free and re-equips the tool you had out.
- **When it stays out of the way:**
  - Never acts for bots or for Handcuffs.
  - Does not stow if the item fits in a free inventory slot or your other free hand, or when wearing a Diving Suit with Select (carrying a Diving Suit with Use needs both hands, so it does stow).
  - Never stows when dragging ammo, fuel, oxygen, medicine, flares, batteries, or harpoon guns onto a held arm tool that accepts them, or when double-clicking the Medic Arm's bone saw for surgery.
- **Wearing two mod arms:** Picking a one-handed item from the floor frees only one arm. In single player, dragging a one-handed item to a hand slot or using a quick-use button stows both arms briefly, and the unneeded arm returns a moment later.
- **When switch-back is forgotten:** Picking a mode manually while carrying, switching to another character, taking the arm off, dying, ending a round, or saving and reloading while carrying forgets the saved tool; the arm stays in bare hand until you pick a mode.
- **Single player vs multiplayer:** Floor pickups run on the server (working for every player when the server has LuaCs). Taking items out of containers (double-click), dragging onto a hand slot, and quick-use equips work in single player only; in multiplayer, switch to bare hand first for those actions.

## Arm in Front

In vanilla Barotrauma, the right arm is always drawn in front of the body and the left arm behind it, even when the character flips direction, so a left-arm prosthetic stays hidden behind the torso both ways.

With **Arm in Front** (client-only LuaCs; server needs nothing):

- Applies to any human wearing any prosthetic in the left or right arm prosthetic slot (this mod's, DLC, vanilla, or other mods').
- **Facing right:** Swaps left and right arm, forearm, and hand draw depths so the left arm is drawn in front of the body.
- **Facing left:** Keeps vanilla order so the right arm is drawn in front.
- Held items follow their hand (front arm's tool draws in front of the body and head; back arm's tool draws behind; two-handed items draw between the arms).
- Updates every frame and scans for new wearers every 0.5 seconds. Removing the arm or ending the round restores vanilla draw order.

## Compared with vanilla

| Stat | Vanilla or DLC | This mod (with LuaCs) | Why |
|---|---|---|---|
| Switching arm modes | Key press cycles one mode forward or back | Tap cycles on release; hold 0.25 s opens radial wheel; Shift + key stows to bare hand | Lets multi-tool arms reach any mode in one motion |
| Picking up items with a tool out | Blocked until you manually switch to bare hand | Automatically stows tool and restores it when hand is free (0.25 s check) | Removes repetitive mode switching when hauling crates or gear |
| Arm draw order | Right arm always in front; left prosthetic always behind body | Left arm in front facing right; right arm in front facing left | Lets players see a left-arm prosthetic clearly while facing right |

## Known limits and testing status

- **Tool Wheel:** Version 1 was run once in single player on a Medic Arm. The updated visual layout, Shift + mode key, the Light slice on the current tool lights, and multiplayer mode requests have not been tested in game. If multiplayer mode requests fail with a red console error about the arm's network event, disable LuaCs to restore vanilla mode cycling.
- **Automatic Hand:** Floor pickups were played through on the Utility Arm in single player. Taking items from containers, medic/diver/security arms, the five Descendant Arms, and multiplayer have not been tested in game.
- **Arm in Front:** The first build (swapping while facing left) was run once in single player on 2026-12-07. This flipped version (swapping while facing right) and held-item depth have not been tested in game. Known visual limits read from game code:
  - Back-worn items inheriting LeftArm depth (such as Grenade Launcher, HMG, and some talent items) draw in front of the body while facing right.
  - Diving suit sleeves follow their arms, but elbow overlap can look different facing right.
  - Handcuffs draw their right-hand piece at a fixed depth in front of the body.
  - If a future game update renames the internal held-item depth method, Arm in Front disables itself safely (`arm depth off`) and restores vanilla draw order.

Source: ProstheticsPlus/Lua/armwheel.lua, ProstheticsPlus/Lua/autohand.lua, ProstheticsPlus/Lua/armdepth.lua, ProstheticsPlus/Texts/English.xml
