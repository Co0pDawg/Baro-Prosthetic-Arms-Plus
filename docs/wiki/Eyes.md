# Eye Prosthetics

Prosthetics Plus adds two eye prosthetics worn in the Health Interface slot (the same slot as the Home & Harbor DLC eye prosthetics and the Gene Splicer). Neither requires Lua For Barotrauma (LuaCs), and neither uses a battery.

Neither eye prosthetic has been run in game yet.

## Ocular Thermal Illuminators

Ocular Thermal Illuminators combine the Home & Harbor DLC's **Ocular Illuminators** and **Ocular Thermal Sensors** into one item. They are tinted amber so you can tell them apart from the DLC eyes.

### What they do

- **Thermal view:** Active automatically while worn. Uses a red overlay at range 3000 and hides dead characters and health text, matching Ocular Thermal Sensors.
- **Eye beam:** Hold the aim key (right mouse button) while worn to shine a red directional beam at range 800, matching Ocular Illuminators. No battery is needed.
- **Face glow and visibility:** Adds a faint red glow on your face (range 2) and attracts monsters at sight range 3000, matching Ocular Illuminators.

### How to get them

- **Fabricator:** Fabricator (Descendants)
- **Time:** 10 seconds
- **Skill:** Mechanical 25
- **Research required:** None
- **Ingredients:** 1 Ocular Illuminators, 1 Ocular Thermal Sensors (both undamaged; eyes you are currently wearing count if undamaged)
- **Store and loot:** Not sold in stores (base value 1050) and does not spawn as loot
- **Deconstruct:** 20 seconds -> 1 Aluminum, 1 Light Component, 1 Copper, 2 Plastic, 1 Fulgurium

### How to use them

1. Open the health window and place the item in the Health Interface slot.
2. Thermal vision turns on automatically while worn.
3. Hold the aim key (right mouse button) whenever you want the red eye beam.

Because the game has one Health Interface slot, you cannot wear them at the same time as another eye prosthetic, a Gene Splicer, or a [chest implant](Chest-Implants.md).

### Compared with vanilla

| Stat | Home & Harbor DLC | Ocular Thermal Illuminators | Why |
|---|---|---|---|
| Slot | Health Interface (one slot; cannot wear both DLC eyes at once) | Health Interface (both effects in one item) | Lets you use thermal vision and the eye beam together |
| Eye beam (hold aim) | Range 800, red directional beam, no battery (Ocular Illuminators) | Range 800, red directional beam, no battery | Keeps the DLC eye beam unchanged |
| Thermal view | Range 3000, red overlay, hides dead bodies and health text (Ocular Thermal Sensors) | Range 3000, red overlay, hides dead bodies and health text | Keeps the DLC thermal view unchanged |
| Face glow | Range 2, red | Range 2, red | Keeps the DLC decorative glow |
| Monster detection | Sight range 3000, provocative (Ocular Illuminators) | Sight range 3000, provocative | Keeps the eye beam's drawback |
| Fabricate | Descendant Fabricator, 10 s, Mechanical 25, research required (Illuminators); Thermal Sensors not craftable | Descendant Fabricator, 10 s, Mechanical 25, no research; 1 of each DLC eye | Combines two eyes you already own |
| Base value | 250 (Illuminators) + 800 (Thermal Sensors) | 1050 (not sold, not loot) | Sum of the two ingredients; craft-only upgrade |
| Deconstruct | 15 s -> 1 Aluminum, 1 Light Component (Illuminators); 20 s -> 1 Copper, 2 Plastic, 1 Fulgurium (Thermal Sensors) | 20 s -> 1 Aluminum, 1 Light Component, 1 Copper, 2 Plastic, 1 Fulgurium | Returns both eyes' materials |

## Ocular Medical Scanners

Ocular Medical Scanners put the vanilla **Health Scanner HUD** into the Health Interface slot so your Head slot stays free for a helmet. They use the shape of the DLC's Ocular Thermal Sensors tinted pale green, with the small red face glow (range 2). They have no thermal view and no eye beam.

### What they do

- **Health scanner:** Active automatically while worn. Shows health readouts for nearby characters (default range 500, fade-out range 50) with the faint green screen-edge glow of the vanilla Health Scanner HUD. No battery is needed.
- **No monster alert:** Unlike the DLC eyes, they do not attract monsters.
- **No beam or thermal view:** They only show the medical health scanner.

### How to get them

- **Fabricator:** Medical Fabricator or Fabricator (Descendants)
- **Time:** 20 seconds
- **Skill:** Medical 40
- **Research required:** None
- **Ingredients:** 1 Health Scanner HUD (undamaged), 1 FPGA Circuit, 2 Plastic
- **Store and loot:** Not sold in stores (base value 250) and does not spawn as loot
- **Deconstruct:** 20 seconds -> 1 FPGA Circuit, 1 Plastic

### How to use them

1. Open the health window and place the item in the Health Interface slot.
2. Health readouts appear automatically while worn, leaving your Head slot open for a helmet.

They share the single Health Interface slot with other eye prosthetics, the Gene Splicer, and [chest implants](Chest-Implants.md).

### Compared with vanilla

| Stat | Vanilla / Home & Harbor DLC | Ocular Medical Scanners | Why |
|---|---|---|---|
| Slot | Head (vanilla Health Scanner HUD) | Health Interface | Frees the Head slot for a helmet |
| Health scanner HUD | Range 500, fade-out 50, always on while worn, no battery | Range 500, fade-out 50, always on while worn, no battery | Matches the vanilla Health Scanner HUD |
| Thermal view | Range 3000 (Ocular Thermal Sensors) | None | Medical scanner only |
| Eye beam | Range 800 (Ocular Illuminators) | None | Medical scanner only |
| Monster detection | None (Health Scanner HUD) | None | Matches the vanilla scanner |
| Fabricate | Fabricator, 10 s, Mechanical 30 + Medical 50, 1 FPGA Circuit + 1 Plastic (Health Scanner HUD) | Medical Fabricator or Fabricator (Descendants), 20 s, Medical 40; 1 Health Scanner HUD + 1 FPGA Circuit + 2 Plastic | Adds implant parts and medical skill on top of a vanilla scanner |
| Base value | 150 (Health Scanner HUD) | 250 (not sold, not loot) | Vanilla scanner value plus 100 for extra materials |
| Deconstruct | 20 s -> 1 Copper, 2 Plastic (Health Scanner HUD) | 20 s -> 1 FPGA Circuit, 1 Plastic | Returns part of the added materials |

See also: [Chest Implants](Chest-Implants.md), [Balance](Balance.md), [Install and Multiplayer](Install-and-Multiplayer.md), [Home](Home.md).

Source: ProstheticsPlus/Items/eyes.xml, ProstheticsPlus/Texts/English.xml
