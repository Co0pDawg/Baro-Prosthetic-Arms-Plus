"""The Home & Harbor DLC arms' checks: the five weapon arm overrides and their tools.

``Items/descendantarms.xml`` overrides five DLC arms and their five tools. Each override
is built again here from the installed DLC item and the intended changes, and the mod's
copy (DLC path spelling undone) must equal it exactly, so a DLC update or an unintended
edit fails:

* every arm (``ARM_IDS``): ``multimodeprosthetic`` in its tags (added on the HMG arm, after
  ``prosthetic``), a first RequiredSkill weapons 50 in Fabricate (``ARM_SKILL``), a
  stat-less ``<Quality/>`` after Deconstruct, and the ItemContainer at capacity 2 with
  ``armflashlight`` after the DLC tool in ``spawnwithid``; the installed arm must still
  have capacity 1 (``DLC_CAPACITY``) and the SwappableProsthetic the change was made for
  (``DLC_SWAPS``: ``ForceMode="1"`` alone on the locked arms, the switch sound on the arm
  blade and the propulsion arm);
* the locked arms that get a bare hand (``HAND_ARMS``): a plain SwappableProsthetic
  equal to the installed arm blade's (its switch sound, no ForceMode), and on each
  Wearable the forearm cut at the wrist (``FOREARM_CUT`` for the DLC's ``FOREARM_FULL``,
  which the installed arm must still have), a mode 0 hand that is the installed arm
  blade's "Armblade Hand Extended" sprite on that side with this arm's name
  (``HAND_NAMES``), the DLC's 1x1 hand sprite shown in mode 1 only, and a mode 2 copy of
  the hand (the flashlight is held in it);
* the arm blade: on the left Wearable the DLC's "Armblade Hand Extended" moved from mode 1
  to mode 0 (``BLADE_LEFT_HAND``: the DLC's left bare hand draws no hand; the installed
  arm must still have mode 1 there), so both sides draw the hand in mode 0, and a mode 2
  copy of each mode 0 sprite on each side (``BLADE_FLASHLIGHT``), appended after the DLC's
  sprites; the two Wearables then agree but for Left/Right (``check_blade_sides``); the
  propulsion arm: no sprite change;
* each arm's sprites per mode and Wearable are exactly ``MODE_SPRITES`` (so two modes'
  Conditionals swapped, or a sprite lost, fail even where the copy compare would not
  name the mode);
* every tool (``TOOLS``): the house beam (``checks/arm_light.py``'s ``BEAM_TOOLS``) or
  glow (the others) as the
  last child of its Holdable or MeleeWeapon; ``<Quality/>`` out of ClearAll where the
  vanilla parent has quality stats (``QUALITY_KEPT``); on the HMG, the variant entries
  that drop the vanilla hmg's flashlight slot and its slot icon
  (``FLASHLIGHT_SLOT_DROPPED``);
* every tool as the game builds it (merged onto its parent) has no flashlight slot left;
  the installed merged HMG has exactly one SubContainer, which takes ``flashlight``, and
  one SlotIcon for that slot (``installed_slot_problems``), and the other installed
  tools have no flashlight slot.

The arm light's rules (``checks/arm_light.py``: the flashlight last, the beams) and the
quality rules (``checks/quality.py``) also run on these items.
"""

import copy
import xml.etree.ElementTree as ET
from collections.abc import Iterator, Mapping
from pathlib import Path

from checks.arm_light import BEAM, BEAM_TOOLS, GLOW
from checks.quality import check_quality
from checks.engine import (
    DLC_MOD_DIR,
    DLC_NAME,
    HOLDABLE_TYPES,
    OWN_MOD_DIR,
    GameIndex,
    MergeError,
    attr,
    check_paths,
    children,
    diff_elements,
    merge_variant,
    parse_ints,
    resolve_item,
    set_attr,
    sprite_mode,
    split_list,
)

SOURCE = "Items/descendantarms.xml"
FLASHLIGHT_ID = "armflashlight"
ARM_TAG = "multimodeprosthetic"
# Each arm and its one DLC tool (mode 1).
TOOLS = {
    "flamerarmprosthetic": "flamerarm_flamer",
    "prosthetichmgarm": "prosthetichmgarm_hmg",
    "kinetichammerprosthetic": "kinetichammer",
    "armbladeprosthetic": "armblade_blade",
    "prosthetic_propulsionarm": "prosthetic_propulsionarm_propulsionitem",
}
ARM_IDS = tuple(TOOLS)
TOOL_IDS = tuple(TOOLS.values())
# The arms the DLC locks in weapon mode with no hand (ForceMode="1"); here a bare hand.
HAND_ARMS = ("flamerarmprosthetic", "prosthetichmgarm", "kinetichammerprosthetic")
BLADE_ARM = "armbladeprosthetic"
PROPULSION_ARM = "prosthetic_propulsionarm"
# The RequiredSkill added first in each recipe (the DLC's have none), for the quality level.
ARM_SKILL = {"identifier": "weapons", "level": "50"}
# The DLC forearm of the locked arms and the Diver's Arm's cut at the wrist (Items/diverarm.xml).
FOREARM_FULL = {"sourcerect": "321,99,21,73", "origin": "0.48,0.4"}
FOREARM_CUT = {"sourcerect": "321,99,21,54", "origin": "0.48,0.54"}
HIDE_RECT = [0, 0, 1, 1]
# The installed arm blade's bare hand, drawn by the locked arms in modes 0 and 2.
BLADE_HAND = "armblade hand extended"
# (mode 0 name, mode 2 name) of the hand sprites the locked arms get.
HAND_NAMES = {
    "flamerarmprosthetic": ("Flamer Arm Hand", "Flamer Arm Flashlight"),
    "prosthetichmgarm": (
        "Prosthetic HMG Wearable Bare Hand",
        "Prosthetic HMG Wearable Flashlight",
    ),
    "kinetichammerprosthetic": (
        "Kinetic HammerWearable Bare Hand",
        "Kinetic HammerWearable Flashlight",
    ),
}
# The arm blade's mode 2 sprites: each mode 0 sprite's copy, by the DLC sprite's name.
BLADE_FLASHLIGHT = {
    "armblade blade retracted": "Armblade Flashlight Blade Retracted",
    "armblade hand extended": "Armblade Flashlight Hand",
}
# The arm blade's left hand sprite: the DLC shows it in mode 1 (so the left bare hand has
# no hand), the right side's in mode 0; here the left one is mode 0, as on the right.
BLADE_LEFT_HAND = {"limbtype": "leftforearm", "dlc_mode": 1, "mode": 0}
# Sprites per mode (0, 1, 2) of each Wearable, in the DLC's Wearable order. The arm
# blade's two sides agree: the retracted blade and the hand in modes 0 and 2, the 1x1
# hand in mode 1; the propulsion arm's sprites have no mode, so it looks the same in
# every mode.
MODE_SPRITES = {
    "flamerarmprosthetic": ((1, 1, 1), (1, 1, 1)),
    "prosthetichmgarm": ((1, 1, 1), (1, 1, 1)),
    "kinetichammerprosthetic": ((1, 1, 1), (1, 1, 1)),
    "armbladeprosthetic": ((2, 1, 2), (2, 1, 2)),
    "prosthetic_propulsionarm": ((0, 0, 0), (0, 0, 0)),
}
# The installed arm's container capacity (its one tool) and SwappableProsthetic, which the
# intended changes are made against: the locked arms' ForceMode="1" alone, the arm blade's
# and propulsion arm's switch sound. Anything else installed is named.
DLC_CAPACITY = "1"
DLC_SWAPS = {
    **{arm: '<SwappableProsthetic ForceMode="1"/>' for arm in HAND_ARMS},
    BLADE_ARM: (
        '<SwappableProsthetic><SwapSound file="%ModDir%/Content/Items/Prosthetics/'
        'OTHER_prostheticBladeSwitch.ogg" range="500"/></SwappableProsthetic>'
    ),
    PROPULSION_ARM: (
        '<SwappableProsthetic><SwapSound file="%ModDir%/Content/Items/Prosthetics/'
        'OTHER_prostheticToolSwitch.ogg" range="500"/></SwappableProsthetic>'
    ),
}
# The tools whose vanilla parent has quality stats: <Quality/> leaves their ClearAll.
QUALITY_KEPT = ("prosthetichmgarm_hmg", "kinetichammer", "armblade_blade")
# The tools whose merged DLC version has a flashlight slot, which the override drops.
FLASHLIGHT_SLOT_DROPPED = ("prosthetichmgarm_hmg",)
REQUIRED_IDS = (*ARM_IDS, *TOOL_IDS)
OVERRIDE_IDS = REQUIRED_IDS

# (mod-relative file name, element, is an <Override>) by lower-case identifier.
Defined = Mapping[str, tuple[str, ET.Element, bool]]


def undo_paths(element: ET.Element) -> None:
    """Point every DLC path back to ``%ModDir%`` as the DLC file writes it."""
    for node in element.iter():
        for key, value in node.attrib.items():
            if value.lower().startswith(DLC_MOD_DIR.lower()):
                node.set(key, OWN_MOD_DIR + value[len(DLC_MOD_DIR) :])


def set_mode(sprite: ET.Element, mode: int) -> None:
    """Show ``sprite`` in ``mode`` only: set its mode Conditional, adding one if needed."""
    for conditional in children(sprite, "Conditional"):
        if attr(conditional, "mode") is not None:
            set_attr(conditional, "mode", str(mode))
            return
    ET.SubElement(
        sprite,
        "Conditional",
        {"mode": str(mode), "targetitemcomponent": "SwappableProsthetic"},
    )


def with_tag(tags: str | None, tag: str) -> str:
    """Return a tags attribute with ``tag`` added after ``prosthetic`` unless present."""
    parts = [part.strip() for part in (tags or "").split(",") if part.strip()]
    lowered = [part.lower() for part in parts]
    if tag not in lowered:
        at = lowered.index("prosthetic") + 1 if "prosthetic" in lowered else len(parts)
        parts.insert(at, tag)
    return ",".join(parts)


def blade_hand(blade: ET.Element, limbtype: str) -> ET.Element | None:
    """Return the installed arm blade's bare hand sprite on the Wearable for ``limbtype``."""
    for wearable in children(blade, "Wearable"):
        if (attr(wearable, "limbtype") or "").lower() != limbtype.lower():
            continue
        for sprite in children(wearable, "Sprite"):
            if (attr(sprite, "name") or "").lower() == BLADE_HAND:
                return sprite
    return None


def expected_hand_wearable(
    wearable: ET.Element, arm_id: str, blade: ET.Element, label: str
) -> Iterator[str]:
    """Turn one DLC Wearable of a locked arm into the intended one, in place.

    Yields a problem when the installed Wearable is not the shape the change was made
    for (forearm sprite, then one 1x1 hand sprite), or the arm blade's hand is missing.
    """
    sprites = children(wearable, "Sprite")
    limbtype = attr(wearable, "limbtype") or ""
    if len(sprites) != 2 or parse_ints(attr(sprites[1], "sourcerect"), 4) != HIDE_RECT:
        yield (
            f"{label}: the installed {limbtype} Wearable is not a forearm sprite and "
            "one 1x1 hand sprite; the change was made for that"
        )
        return
    forearm, hide = sprites
    if {key: attr(forearm, key) for key in FOREARM_FULL} != FOREARM_FULL:
        yield (
            f"{label}: the installed {limbtype} forearm sprite is no longer "
            f"{FOREARM_FULL}; check the cut at the wrist"
        )
    for key, value in FOREARM_CUT.items():
        set_attr(forearm, key, value)
    if sprite_mode(hide) is None:
        set_mode(hide, 1)
    source = blade_hand(blade, limbtype)
    if source is None:
        yield f"{label}: the installed {BLADE_ARM} has no {BLADE_HAND} on {limbtype}"
        return
    mode0, mode2 = HAND_NAMES[arm_id]
    hand = copy.deepcopy(source)
    hand.tag = forearm.tag
    set_attr(hand, "name", mode0)
    set_mode(hand, 0)
    flashlight = copy.deepcopy(hand)
    set_attr(flashlight, "name", mode2)
    set_mode(flashlight, 2)
    items = list(wearable)
    wearable.insert(items.index(hide) + 1, flashlight)
    wearable.insert(items.index(forearm) + 1, hand)


def expected_blade_wearable(wearable: ET.Element, label: str) -> Iterator[str]:
    """Turn one installed arm blade Wearable into the intended one, in place.

    On the left side the hand sprite moves from the DLC's mode 1 to mode 0
    (``BLADE_LEFT_HAND``); yields a problem when the installed left side no longer has it
    in mode 1. Then a mode 2 copy of each mode 0 sprite goes after the last sprite.
    """
    limbtype = (attr(wearable, "limbtype") or "").lower()
    if limbtype == BLADE_LEFT_HAND["limbtype"]:
        hands = [
            s
            for s in children(wearable, "Sprite")
            if (attr(s, "name") or "").lower() == BLADE_HAND
        ]
        if len(hands) != 1 or sprite_mode(hands[0]) != BLADE_LEFT_HAND["dlc_mode"]:
            yield (
                f"{label}: the installed left Wearable's {BLADE_HAND} is no longer one "
                f"sprite in mode {BLADE_LEFT_HAND['dlc_mode']}; the left hand fix was made "
                "for that"
            )
        for hand in hands:
            set_mode(hand, BLADE_LEFT_HAND["mode"])
    sprites = children(wearable, "Sprite")
    copies = []
    for sprite in sprites:
        if sprite_mode(sprite) != 0:
            continue
        duplicate = copy.deepcopy(sprite)
        name = (attr(sprite, "name") or "").lower()
        set_attr(duplicate, "name", BLADE_FLASHLIGHT.get(name, f"? {name}"))
        set_mode(duplicate, 2)
        copies.append(duplicate)
    at = list(wearable).index(sprites[-1]) + 1 if sprites else len(wearable)
    for offset, duplicate in enumerate(copies):
        wearable.insert(at + offset, duplicate)


def expected_arm(
    arm_id: str, dlc_arm: ET.Element, blade: ET.Element, label: str
) -> tuple[ET.Element, list[str]]:
    """Build the intended override of one DLC arm (with ``%ModDir%`` paths).

    Args:
        arm_id: One of ``ARM_IDS``.
        dlc_arm: The installed DLC arm.
        blade: The installed ``armbladeprosthetic`` (its hand and switch sound).
        label: How to name the arm in messages.

    Returns:
        The intended element and the problems met while building it.
    """
    want = copy.deepcopy(dlc_arm)
    problems: list[str] = []
    set_attr(want, "tags", with_tag(attr(want, "tags"), ARM_TAG))
    for recipe in children(want, "Fabricate"):
        recipe.insert(0, ET.Element("RequiredSkill", dict(ARM_SKILL)))
    recipes = children(want, "Deconstruct")
    if not recipes:
        problems.append(f"{label}: the installed arm has no Deconstruct to put Quality after")
    else:
        want.insert(list(want).index(recipes[-1]) + 1, ET.Element("Quality"))
    containers = children(want, "ItemContainer")
    if len(containers) != 1:
        problems.append(f"{label}: the installed arm has {len(containers)} ItemContainers, want 1")
    else:
        container = containers[0]
        if attr(container, "capacity") != DLC_CAPACITY:
            problems.append(
                f"{label}: the installed arm's capacity is {attr(container, 'capacity')}, not "
                f"{DLC_CAPACITY}; the change was made for that"
            )
        ids = split_list(attr(container, "spawnwithid"))
        if ids != [TOOLS[arm_id]]:
            problems.append(
                f"{label}: the installed arm spawns {ids}, not its one tool {TOOLS[arm_id]}"
            )
        set_attr(container, "capacity", str(len(ids) + 1))
        set_attr(container, "spawnwithid", f"{attr(container, 'spawnwithid')},{FLASHLIGHT_ID}")
    swaps = children(want, "SwappableProsthetic")
    difference = (
        diff_elements(swaps[0], ET.fromstring(DLC_SWAPS[arm_id])) if len(swaps) == 1 else "count"
    )
    if difference is not None:
        problems.append(
            f"{label}: the installed arm's SwappableProsthetic is not {DLC_SWAPS[arm_id]} "
            f"({difference}); the change was made for that"
        )
    wearables = children(want, "Wearable")
    if arm_id in HAND_ARMS:
        swaps, sounds = children(want, "SwappableProsthetic"), children(blade, "SwappableProsthetic")
        if len(swaps) != 1 or len(sounds) != 1:
            problems.append(f"{label}: want one SwappableProsthetic here and on {BLADE_ARM}")
        else:
            at = list(want).index(swaps[0])
            want.remove(swaps[0])
            want.insert(at, copy.deepcopy(sounds[0]))
        for wearable in wearables:
            problems.extend(expected_hand_wearable(wearable, arm_id, blade, label))
    elif arm_id == BLADE_ARM:
        for wearable in wearables:
            problems.extend(expected_blade_wearable(wearable, label))
    return want, problems


def expected_tool(tool_id: str, dlc_tool: ET.Element, label: str) -> tuple[ET.Element, list[str]]:
    """Build the intended override of one DLC tool (with ``%ModDir%`` paths).

    Args:
        tool_id: One of ``TOOL_IDS``.
        dlc_tool: The installed DLC tool, as written (not merged).
        label: How to name the tool in messages.

    Returns:
        The intended element and the problems met while building it.
    """
    want = copy.deepcopy(dlc_tool)
    problems: list[str] = []
    if tool_id in QUALITY_KEPT:
        cleared = 0
        for clear in children(want, "ClearAll"):
            for quality in children(clear, "Quality"):
                clear.remove(quality)
                cleared += 1
        if cleared != 1:
            problems.append(f"{label}: the installed tool's ClearAll no longer clears Quality")
    holders = [c for c in want if c.tag.lower() in HOLDABLE_TYPES]
    if len(holders) != 1:
        problems.append(f"{label}: the installed tool has {len(holders)} holdable parts, want 1")
    else:
        light = BEAM if tool_id in BEAM_TOOLS else GLOW
        holders[0].append(copy.deepcopy(light))
    if tool_id in FLASHLIGHT_SLOT_DROPPED:
        containers = children(want, "ItemContainer")
        if len(containers) != 1:
            problems.append(f"{label}: the installed tool has {len(containers)} ItemContainers")
        else:
            ET.SubElement(containers[0], "SlotIcon", {"slotindex": "0"})
            ET.SubElement(containers[0], "SlotIcon")
            ET.SubElement(containers[0], "SubContainer")
    return want, problems


def flashlight_slots(merged: ET.Element) -> list[str]:
    """Return where a merged item can hold a flashlight: Containables and slot icons."""
    found = []
    for container in children(merged, "ItemContainer"):
        for element in container.iter():
            tag = element.tag.lower()
            if tag == "containable" and "flashlight" in split_list(attr(element, "items")):
                found.append(f'Containable items="{attr(element, "items")}"')
        capacity = int(attr(container, "capacity") or "1")
        for icon in children(container, "SlotIcon"):
            index = int(attr(icon, "slotindex") or "-1")
            if index >= capacity:
                found.append(f'SlotIcon slotindex="{index}"')
    return found


def installed_slot_problems(tool_id: str, installed: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem unless the installed merged tool has the flashlight slot this change drops.

    A tool of ``FLASHLIGHT_SLOT_DROPPED`` must have one ItemContainer with exactly one
    SubContainer, whose Containable takes ``flashlight``, and exactly one SlotIcon for that
    slot (its index the container's capacity); any other tool must have no flashlight slot.
    """
    if tool_id not in FLASHLIGHT_SLOT_DROPPED:
        had = flashlight_slots(installed)
        if had:
            yield (
                f"{label}: the installed tool has flashlight slots {had}; this change drops "
                f"them on {', '.join(FLASHLIGHT_SLOT_DROPPED)} only"
            )
        return
    containers = children(installed, "ItemContainer")
    if len(containers) != 1:
        yield f"{label}: the installed tool has {len(containers)} ItemContainers, want 1"
        return
    container = containers[0]
    subs = children(container, "SubContainer")
    takes = [
        sub
        for sub in subs
        if any(
            "flashlight" in split_list(attr(c, "items"))
            for c in children(sub, "Containable")
        )
    ]
    if len(subs) != 1 or len(takes) != 1:
        yield (
            f"{label}: the installed tool has {len(subs)} SubContainers, {len(takes)} taking "
            "flashlight; this change drops exactly one flashlight SubContainer"
        )
    capacity = attr(container, "capacity") or "1"
    icons = [i for i in children(container, "SlotIcon") if attr(i, "slotindex") == capacity]
    if len(icons) != 1:
        yield (
            f"{label}: the installed tool has {len(icons)} SlotIcons for slot {capacity} (the "
            "flashlight slot); this change drops exactly one"
        )


def check_modes(arm_id: str, arm: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem unless each Wearable has ``MODE_SPRITES`` sprites per mode."""
    want = MODE_SPRITES[arm_id]
    wearables = children(arm, "Wearable")
    if len(wearables) != len(want):
        yield f"{label}: {len(wearables)} Wearables, want {len(want)}"
        return
    for position, (wearable, counts) in enumerate(zip(wearables, want)):
        modes = [sprite_mode(s) for s in children(wearable, "Sprite")]
        got = tuple(modes.count(mode) for mode in range(len(counts)))
        if got != counts:
            yield (
                f"{label}: Wearable[{position}] has {got} sprites for modes 0, 1, 2, "
                f"want {counts}"
            )
        extra = sorted({m for m in modes if m is not None and m >= len(counts)})
        if extra:
            yield f"{label}: Wearable[{position}] has sprites for unused modes {extra}"


def swap_sides(element: ET.Element) -> ET.Element:
    """Return a copy of ``element`` with Left and Right swapped in every attribute value."""
    out = copy.deepcopy(element)
    for node in out.iter():
        for key, value in node.attrib.items():
            node.set(
                key,
                value.replace("Left", "<side>").replace("Right", "Left").replace("<side>", "Right"),
            )
    return out


def check_blade_sides(arm: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem unless the arm blade's left Wearable is its right one, Left for Right."""
    wearables = children(arm, "Wearable")
    if len(wearables) != 2:
        yield f"{label}: {len(wearables)} Wearables, want 2"
        return
    difference = diff_elements(swap_sides(wearables[1]), wearables[0])
    if difference is not None:
        yield f"{label}: the left Wearable is not the right one with Left for Right: {difference}"


def check_arm(
    arm_id: str, defined: Defined, index: GameIndex
) -> Iterator[str]:
    """Yield the problems of one arm override against the installed DLC arm."""
    if arm_id not in defined or not defined[arm_id][2]:
        yield f"no <Override> of {arm_id} in an Item file registered in filelist.xml"
        return
    source, override, _ = defined[arm_id]
    label = f"{source}: {arm_id}"
    dlc_arm, blade = index.items.get(arm_id), index.items.get(BLADE_ARM)
    if dlc_arm is None or blade is None:
        yield f"the installed game has no {arm_id} or {BLADE_ARM} (is the {DLC_NAME} installed?)"
        return
    want, problems = expected_arm(arm_id, dlc_arm, blade, label)
    yield from problems
    mine = copy.deepcopy(override)
    undo_paths(mine)
    difference = diff_elements(mine, want)
    if difference is not None:
        yield (
            f"{label} is not the installed DLC arm plus the intended changes: {difference}"
        )
    yield from check_modes(arm_id, override, label)
    if arm_id == BLADE_ARM:
        yield from check_blade_sides(override, label)


def check_tool(
    tool_id: str, defined: Defined, game_dir: Path, mod_dir: Path, index: GameIndex
) -> Iterator[str]:
    """Yield the problems of one tool override against the installed DLC tool."""
    if tool_id not in defined or not defined[tool_id][2]:
        yield f"no <Override> of {tool_id} in an Item file registered in filelist.xml"
        return
    source, override, _ = defined[tool_id]
    label = f"{source}: {tool_id}"
    dlc_tool = index.items.get(tool_id)
    if dlc_tool is None:
        yield f"the installed game has no {tool_id} (is the {DLC_NAME} installed?)"
        return
    want, problems = expected_tool(tool_id, dlc_tool, label)
    yield from problems
    mine = copy.deepcopy(override)
    undo_paths(mine)
    difference = diff_elements(mine, want)
    if difference is not None:
        yield (
            f"{label} is not the installed DLC tool plus the intended changes: {difference}"
        )
    try:
        installed = resolve_item(tool_id, index.items)
        parent_id = (attr(override, "variantof") or "").lower()
        parent = resolve_item(parent_id, index.items) if parent_id else None
    except MergeError as err:
        yield f"{label}: cannot reproduce the merge: {err}"
        return
    if installed is not None:
        yield from installed_slot_problems(tool_id, installed, label)
    if parent_id and parent is None:
        yield f"{label}: the installed game has no {parent_id}"
        return
    merged = merge_variant(parent, override) if parent is not None else override
    left = flashlight_slots(merged)
    if left:
        yield f"{label}: as the game builds it, it still has a flashlight slot: {left}"
    yield from check_paths(merged, source, game_dir, mod_dir, index)


def check_part(
    defined: Defined, game_dir: Path, mod_dir: Path, index: GameIndex
) -> Iterator[str]:
    """Yield the DLC arms' problems in the mod's registered item files.

    Args:
        defined: Every item the registered Item files define.
        game_dir: The Barotrauma install folder.
        mod_dir: The content package folder.
        index: The game index.
    """
    yield from check_quality((*ARM_IDS, *TOOL_IDS), defined, index)
    for arm_id in ARM_IDS:
        yield from check_arm(arm_id, defined, index)
    for tool_id in TOOL_IDS:
        yield from check_tool(tool_id, defined, game_dir, mod_dir, index)
