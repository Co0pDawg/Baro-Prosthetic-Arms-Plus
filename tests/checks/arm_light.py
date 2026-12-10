"""The arm light's checks: the shared flashlight mode and the tools' beams and glows.

The light of every arm of the package (Items/armlight.xml, Lua/armlight.lua):

* no arm (the utility arm override and the DLC's damaged variant merged onto it, both
  medic arms, the Diver's Arm, the Security Arm, the five DLC weapon arm overrides of
  ``checks/descendant_arms.py``) has a LightComponent or a
  CustomInterface of its own: the old forearm light and its always-visible tick box
  are gone;
* each arm's flashlight is ``armflashlight``, its last tool but for the tools added
  after it (``AFTER_FLASHLIGHT``: the Diver's Arm's flare launcher, last so an arm
  saved before it keeps its mode numbers): its one ItemContainer's ``spawnwithid``
  ends with it and those tools and holds it once, the capacity equals the id count,
  and each Wearable has exactly one sprite for the flashlight's mode, a copy of its
  mode 0 hand sprite (the hand shows and holds the flashlight) apart from the
  sprite's name and mode; on the arms of ``MODE0_SPRITES`` (the DLC arm blade, two mode
  0 sprites on each side, and the DLC propulsion arm, none) as many as that
  Wearable's mode 0 sprites, each a copy of the one at the same position, and on a
  Wearable with none no sprite with a mode at all;
* ``armflashlight``, merged onto the installed vanilla ``flashlight``, is a variant of
  it, hidden in menus, with exactly one Holdable whose slots are exactly
  ``RightHand,LeftHand`` and that keeps the flashlight's two LightComponents and its
  OnActive battery drain unchanged, the flashlight's battery ItemContainer unchanged
  (it takes a ``mobilebattery``), an InventoryIcon, one Body, the house Remove effect,
  none of the parent's PreferredContainer, Deconstruct, Fabricate, Price or Upgrade,
  and no beam;
* each tool with a light, as the game builds it (merged onto its parents), has exactly
  one LightComponent with ``identifier="armlightbeam"``, and no other LightComponent
  directly in the item or in its holdable-type component (vanilla's own lights, the
  plasma flame's and the sonar's indicator, stay in their components); that light is a
  direct child of the tool's one holdable-type component (Holdable or MeleeWeapon), its
  range is at most 60% of the installed flashlight's, and it equals its group's pinned
  light: ``BEAM`` on the aimed tools (``BEAM_TOOLS``: the flashlight's colour, cone
  texture and directional cone), ``GLOW`` on the tools that swing or hang
  (``GLOW_TOOLS``: the same colour, no texture, so the round point light, not
  directional, range 200), both off by default, ``InheritParentIsActive="false"``, no
  power need and no offset;
* the DLC's screwdriver and wrench (``NO_BEAM_TOOLS``, the no-light list) have no
  light: they have no Body, so a light on them is never lit while held; they must not
  be overridden;
* every tool of every arm but the flashlight is in exactly one of ``BEAM_TOOLS``,
  ``GLOW_TOOLS`` and ``NO_BEAM_TOOLS``, and every tool of those lists is an arm's tool;
* the DLC welding tool's ``<Override>`` equals the installed DLC item once its two
  intended changes (the beam in its Holdable, and ``<Quality/>`` no longer in its
  ClearAll, ``checks/quality.py``) and the DLC path spelling are undone.
"""

import copy
import xml.etree.ElementTree as ET
from collections.abc import Iterable, Iterator, Mapping, Sequence
from pathlib import Path

from checks.engine import (
    DLC_MOD_DIR,
    HOLDABLE_TYPES,
    ONE_HANDED_SLOTS,
    OWN_MOD_DIR,
    GameIndex,
    MergeError,
    attr,
    check_paths,
    children,
    diff_elements,
    has_remove_on_not_contained,
    is_true,
    merge_variant,
    parse_float,
    parse_ints,
    resolve_item,
    set_attr,
    sprite_mode,
    split_list,
)
from checks.quality import check_quality, undo_quality

FLASHLIGHT_ID = "armflashlight"
VANILLA_FLASHLIGHT = "flashlight"
BEAM_ID = "armlightbeam"
BATTERY_TAG = "mobilebattery"
# The beam every beam tool carries, as written in the item files (Items/armlight.xml).
BEAM = ET.fromstring(
    '<LightComponent identifier="armlightbeam" range="480" '
    'lightcolor="0.5,0.5,0.5,1.0" directional="true" IsOn="false" '
    'InheritParentIsActive="false">'
    '<LightTexture texture="Content/Lights/lightcone.png" origin="0.0, 0.5" '
    'size="1.0,1.0"/>'
    "</LightComponent>"
)
# The glow every glow tool carries instead: a round light centred on the tool (no
# LightTexture, so the game's point-light texture, client LightSource.cs:368-377).
GLOW = ET.fromstring(
    '<LightComponent identifier="armlightbeam" range="200" '
    'lightcolor="0.5,0.5,0.5,1.0" directional="false" IsOn="false" '
    'InheritParentIsActive="false"/>'
)
PINNED_LIGHTS = {"beam": BEAM, "glow": GLOW}
BEAM_RANGE_SHARE = 0.6
DEFAULT_LIGHT_RANGE = "100"  # LightComponent.cs:43
# Every arm and the item files' arm definitions it is checked on.
ARM_IDS = (
    "utilityarmprosthetic",
    "medicarmprosthetic",
    "medicarmprosthetic_advanced",
    "diverarmprosthetic",
    "securityarmprosthetic",
    "flamerarmprosthetic",
    "prosthetichmgarm",
    "kinetichammerprosthetic",
    "armbladeprosthetic",
    "prosthetic_propulsionarm",
)
UTILITY_ARM_ID = "utilityarmprosthetic"
DAMAGED_ARM_ID = "utilityarmprosthetic_damaged"
# The tools that carry the beam: the aimed tools, whose aim the beam follows.
BEAM_TOOLS = (
    "utilityarm_weldingtool",
    "utilityarm_plasmacutter",
    "medicarm_syringegun",
    "medicarm_advancedsyringegun",
    "diverarm_harpoongun",
    "diverarm_flarelauncher",
    "flamerarm_flamer",
    "prosthetichmgarm_hmg",
)
# The tools that come after the flashlight, by arm: added later, after it, so an arm
# saved before them keeps its mode numbers (Lua/core.lua's upgrade step adds them).
AFTER_FLASHLIGHT = {"diverarmprosthetic": ("diverarm_flarelauncher",)}
# The arms whose Wearables do not have one mode 0 sprite each: the number of mode 0
# sprites of each Wearable, in order, which the flashlight mode copies one for one. The
# DLC arm blade draws the retracted blade and the hand in mode 0 on both sides (the left
# hand moved from the DLC's mode 1, checks/descendant_arms.py); the DLC propulsion arm's
# sprites have no mode at all (it looks the same in every mode, the flashlight's too).
# Every other arm: one each.
MODE0_SPRITES = {
    "armbladeprosthetic": (2, 2),
    "prosthetic_propulsionarm": (0, 0),
}
# The tools that carry the glow: they swing or hang, so a beam on them points wherever
# the tool does (run in game: it flailed with each swing and pointed down while the
# tool hung).
GLOW_TOOLS = (
    "utilityarm_crowbar",
    "medicarm_bonesaw",
    "medicarm_pouch",
    "diverarm_knife",
    "diverarm_sonar",
    "securityarm_stunbaton",
    "kinetichammer",
    "armblade_blade",
    "prosthetic_propulsionarm_propulsionitem",
)
# The no-light list: the DLC's bodiless screwdriver and wrench.
NO_BEAM_TOOLS = ("utilityarm_screwdriver", "utilityarm_wrench")
# Each tool group and the light its tools carry ("" for none).
TOOL_GROUPS = (("beam", BEAM_TOOLS), ("glow", GLOW_TOOLS), ("", NO_BEAM_TOOLS))
# The DLC tool this mod overrides to give it the beam.
DLC_WELDER_ID = "utilityarm_weldingtool"
CLEARED = ("preferredcontainer", "deconstruct", "fabricate", "price", "upgrade")
HIDE_RECT = [0, 0, 1, 1]
# What this part adds: the flashlight, and the DLC welder as an <Override>.
REQUIRED_IDS = (FLASHLIGHT_ID, DLC_WELDER_ID)
OVERRIDE_IDS = (DLC_WELDER_ID,)

# (mod-relative file name, element, is an <Override>) by lower-case identifier.
Defined = Mapping[str, tuple[str, ET.Element, bool]]


def is_beam(element: ET.Element) -> bool:
    """Tell whether an element is an arm light beam (by its identifier)."""
    return (
        element.tag.lower() == "lightcomponent"
        and (attr(element, "identifier") or "").lower() == BEAM_ID
    )


def strip_beams(element: ET.Element) -> ET.Element:
    """Return a copy of ``element`` with every beam removed (for copy comparisons)."""
    stripped = copy.deepcopy(element)
    for parent in stripped.iter():
        for child in [c for c in parent if is_beam(c)]:
            parent.remove(child)
    return stripped


def undo_paths(element: ET.Element) -> None:
    """Point every DLC path back to ``%ModDir%`` as the DLC file writes it."""
    for node in element.iter():
        for key, value in node.attrib.items():
            if value.lower().startswith(DLC_MOD_DIR.lower()):
                node.set(key, OWN_MOD_DIR + value[len(DLC_MOD_DIR) :])


def light_ranges(item: ET.Element | None) -> list[float]:
    """Return the range of every LightComponent anywhere in an item."""
    if item is None:
        return []
    out = []
    for element in item.iter():
        if element.tag.lower() == "lightcomponent":
            value = parse_float(attr(element, "range") or DEFAULT_LIGHT_RANGE)
            if value is not None:
                out.append(value)
    return out


def check_no_arm_light(arm: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem for a light or a CustomInterface the arm itself carries."""
    lights = sum(1 for e in arm.iter() if e.tag.lower() == "lightcomponent")
    if lights:
        yield (
            f"{label}: has {lights} LightComponent(s) of its own; the arm light is the "
            "flashlight mode and the tools' beams"
        )
    interfaces = children(arm, "CustomInterface")
    if interfaces:
        yield (
            f"{label}: has {len(interfaces)} CustomInterface(s); the arm shows no "
            "always-visible panel (the tool wheel switches the light)"
        )


def check_last_tool(
    arm: ET.Element,
    label: str,
    after: Sequence[str] = (),
    mode0: Sequence[int] = (),
) -> Iterator[str]:
    """Yield the problems of the arm's flashlight, its last tool but for ``after``.

    Args:
        arm: One of the package's arms.
        label: How to name the arm in messages.
        after: The tools that follow the flashlight, in mode order
            (``AFTER_FLASHLIGHT``).
        mode0: The number of mode 0 sprites of each Wearable, in order
            (``MODE0_SPRITES``); empty for one each. The flashlight mode has the same
            number, each a copy of the mode 0 sprite at the same position; with none, the
            Wearable has no sprite with a mode at all.
    """
    containers = children(arm, "ItemContainer")
    if len(containers) != 1:
        yield f"{label}: expected one ItemContainer, found {len(containers)}"
        return
    ids = split_list(attr(containers[0], "spawnwithid"))
    tail = [FLASHLIGHT_ID, *after]
    if ids[-len(tail):] != tail or ids.count(FLASHLIGHT_ID) != 1:
        yield (
            f"{label}: spawnwithid is {','.join(ids)}; the last tool must be "
            f"{FLASHLIGHT_ID}, once" + (f", then {','.join(after)}" if after else "")
        )
    capacity = attr(containers[0], "capacity")
    if capacity != str(len(ids)):
        yield f"{label}: capacity {capacity} but {len(ids)} spawnwithid ids"
    last = len(ids) - len(after)
    wearables = children(arm, "Wearable")
    if mode0 and len(mode0) != len(wearables):
        yield f"{label}: {len(wearables)} Wearables, want {len(mode0)}"
        return
    for position, wearable in enumerate(wearables):
        sprites = children(wearable, "Sprite")
        want_count = mode0[position] if mode0 else 1
        found = [s for s in sprites if sprite_mode(s) == last]
        hands = [s for s in sprites if sprite_mode(s) == 0]
        if len(found) != want_count or len(hands) != want_count:
            yield (
                f"{label}: Wearable[{position}] has {len(found)} sprite(s) for mode "
                f"{last} (the flashlight) and {len(hands)} for mode 0, want "
                f"{want_count} each"
            )
            continue
        if want_count == 0:
            moded = [s for s in sprites if sprite_mode(s) is not None]
            if moded:
                yield (
                    f"{label}: Wearable[{position}] has {len(moded)} sprite(s) with a mode; "
                    "this arm looks the same in every mode, the flashlight's too"
                )
            continue
        for found_sprite, hand in zip(found, hands):
            if parse_ints(attr(found_sprite, "sourcerect"), 4) == HIDE_RECT:
                yield (
                    f"{label}: Wearable[{position}] mode {last} sprite hides the hand; it "
                    "shows the hand holding the flashlight"
                )
            want = copy.deepcopy(hand)
            set_attr(want, "name", attr(found_sprite, "name") or "")
            for conditional in children(want, "Conditional"):
                set_attr(conditional, "mode", str(last))
            difference = diff_elements(found_sprite, want)
            if difference is not None:
                yield (
                    f"{label}: Wearable[{position}] mode {last} sprite is not a copy of "
                    f"its mode 0 hand sprite: {difference}"
                )


def check_flashlight(
    item: ET.Element, merged: ET.Element, vanilla: ET.Element, label: str
) -> Iterator[str]:
    """Yield the flashlight tool's problems (see the module docstring).

    Args:
        item: ``armflashlight`` as written.
        merged: It merged onto the installed flashlight.
        vanilla: The installed ``flashlight``.
        label: How to name it in messages.
    """
    if (attr(item, "variantof") or "").lower() != VANILLA_FLASHLIGHT:
        yield f"{label}: variantof is {attr(item, 'variantof')}, want {VANILLA_FLASHLIGHT}"
    if not is_true(attr(merged, "hideinmenus")):
        yield f'{label}: needs hideinmenus="true", like every arm tool'
    if not has_remove_on_not_contained(merged):
        yield f"{label}: no OnNotContained StatusEffect with <Remove/> on This"
    holdables = [c for c in merged if c.tag.lower() in HOLDABLE_TYPES]
    if [(c.tag.lower(), attr(c, "slots")) for c in holdables] != [
        ("holdable", ONE_HANDED_SLOTS)
    ]:
        yield (
            f"{label}: want one Holdable with slots={ONE_HANDED_SLOTS}, found "
            f"{[(c.tag, attr(c, 'slots')) for c in holdables]}"
        )
    for component in merged:
        slots = attr(component, "slots")
        if slots is not None and slots != ONE_HANDED_SLOTS:
            yield f'{label}: <{component.tag} slots="{slots}"> survives the merge'
    theirs = children(vanilla, "Holdable")
    if holdables and len(theirs) == 1:
        # The flashlight's lights and its OnActive drain are the Holdable's children.
        mine_kids = [copy.deepcopy(c) for c in holdables[0]]
        their_kids = [copy.deepcopy(c) for c in theirs[0]]
        if [e.tag.lower() for e in mine_kids] != [e.tag.lower() for e in their_kids] or any(
            diff_elements(a, b) is not None for a, b in zip(mine_kids, their_kids)
        ):
            yield (
                f"{label}: the Holdable's lights and battery drain differ from the "
                f"{VANILLA_FLASHLIGHT}'s"
            )
    mine_box, their_box = children(merged, "ItemContainer"), children(vanilla, "ItemContainer")
    if len(mine_box) != 1 or len(their_box) != 1:
        yield f"{label}: want the {VANILLA_FLASHLIGHT}'s one battery ItemContainer"
    else:
        difference = diff_elements(mine_box[0], their_box[0])
        if difference is not None:
            yield f"{label}: the battery ItemContainer differs: {difference}"
        takes = [
            item_id
            for containable in children(mine_box[0], "Containable")
            for item_id in split_list(attr(containable, "items"))
        ]
        if BATTERY_TAG not in takes:
            yield f"{label}: its ItemContainer does not take a {BATTERY_TAG}"
    if not children(merged, "InventoryIcon"):
        yield f"{label}: no InventoryIcon (the hand slot and the tool wheel show it)"
    if len(children(merged, "Body")) != 1:
        yield f"{label}: want one Body (a held item without one is not moved to the hand)"
    for name in CLEARED:
        for leftover in children(merged, name):
            yield f"{label}: the parent's <{leftover.tag}> survives; list it in ClearAll"
    if any(is_beam(e) for e in merged.iter()):
        yield f"{label}: carries a beam; the flashlight mode has the flashlight's own lights"


def check_tool_groups(
    arm_tools: Iterable[str],
    groups: Sequence[tuple[str, Sequence[str]]] = TOOL_GROUPS,
) -> Iterator[str]:
    """Yield a problem unless each arm tool is in one light group, each group tool an arm's.

    Args:
        arm_tools: Every tool of every arm (their ``spawnwithid``), the flashlight
            included.
        groups: (light, tools) pairs: ``TOOL_GROUPS``.
    """
    tools = {tool.lower() for tool in arm_tools} - {FLASHLIGHT_ID}
    named = [tool for _, members in groups for tool in members]
    for tool in sorted(set(named)):
        lights = [light or "no light" for light, members in groups if tool in members]
        if len(lights) != 1:
            yield (
                f"{tool}: in {len(lights)} light groups ({', '.join(lights)}), "
                "want one"
            )
    for tool in sorted(tools - set(named)):
        yield f"{tool}: an arm's tool in no light group (beam, glow or no light)"
    for tool in sorted(set(named) - tools):
        yield f"{tool}: in a light group but no arm's tool"


def check_beam(
    merged: ET.Element, label: str, flashlight: ET.Element | None, light: str = "beam"
) -> Iterator[str]:
    """Yield the light problems of one merged beam or glow tool (see the module doc).

    Args:
        merged: The tool as the game builds it.
        label: How to name it in messages.
        flashlight: The installed vanilla flashlight, whose range bounds the light's.
        light: ``"beam"`` or ``"glow"``, its pinned light's key in ``PINNED_LIGHTS``.
    """
    pinned = PINNED_LIGHTS[light]
    beams = [e for e in merged.iter() if is_beam(e)]
    if len(beams) != 1:
        yield f"{label}: has {len(beams)} beams (LightComponent identifier={BEAM_ID}), want 1"
    holdables = [c for c in merged if c.tag.lower() in HOLDABLE_TYPES]
    if len(holdables) != 1:
        yield f"{label}: want one holdable-type component to carry the beam"
    else:
        inside = [c for c in holdables[0] if is_beam(c)]
        if len(inside) != 1:
            # Only a light nested here, with its own IsActive, is switched by the script
            # alone; any light follows the item's body (client LightComponent.cs:80-92).
            yield f"{label}: the beam is not a direct child of its <{holdables[0].tag}>"
    # The tool's own lights stay where vanilla has them (the plasma flame's in the
    # RepairTool, the sonar's indicator in the Sonar); the holdable-type component and
    # the item itself hold no light but the beam.
    others = [
        e
        for e in [*merged, *(c for h in holdables for c in h)]
        if e.tag.lower() == "lightcomponent" and not is_beam(e)
    ]
    if others:
        yield (
            f"{label}: {len(others)} other LightComponent(s) beside the beam in the "
            "item or its holdable-type component"
        )
    for beam in beams:
        difference = diff_elements(beam, pinned)
        if difference is not None:
            yield f"{label}: the light is not the pinned {light}: {difference}"
        allowed = light_ranges(flashlight)
        mine = parse_float(attr(beam, "range") or DEFAULT_LIGHT_RANGE)
        if not allowed:
            yield f"{label}: the installed game has no {VANILLA_FLASHLIGHT} to compare with"
        elif mine is None or mine > max(allowed) * BEAM_RANGE_SHARE:
            yield (
                f"{label}: the beam's range is {attr(beam, 'range')}, more than "
                f"{BEAM_RANGE_SHARE:.0%} of the {VANILLA_FLASHLIGHT}'s {max(allowed):g}"
            )


def check_welder_drift(
    override: ET.Element, dlc_welder: ET.Element, source: str
) -> Iterator[str]:
    """Yield a problem unless the override is the DLC welder plus the beam and Quality."""
    holdables = children(override, "Holdable")
    beams = [c for h in holdables for c in h if is_beam(c)]
    if len(holdables) != 1 or len(beams) != 1:
        yield (
            f"{source}: {DLC_WELDER_ID}: want one Holdable holding the one beam (the "
            "override's only change)"
        )
    undone = strip_beams(override)
    undo_paths(undone)
    undo_quality(undone, dlc_welder)
    difference = diff_elements(undone, dlc_welder)
    if difference is not None:
        yield (
            f"{source}: {DLC_WELDER_ID} drifted from the installed DLC welder (after "
            f"undoing the beam and the kept Quality): {difference}"
        )


def merged_tool(
    identifier: str, defined: Defined, index: GameIndex
) -> tuple[str, ET.Element | None, str | None]:
    """Return (label, the tool as the game builds it, a problem) for one tool."""
    if identifier in defined:
        source, item, _ = defined[identifier]
        base_id = (attr(item, "variantof") or "").lower()
        label = f"{source}: {identifier}"
        if not base_id:
            return label, item, None
        try:
            base = resolve_item(base_id, index.items)
        except MergeError as err:
            return label, None, f"{label}: cannot reproduce the merge: {err}"
        if base is None:
            return label, None, None
        try:
            return label, merge_variant(base, item), None
        except MergeError as err:
            return label, None, f"{label}: cannot reproduce the merge: {err}"
    label = f"installed {identifier}"
    try:
        return label, resolve_item(identifier, index.items), None
    except MergeError as err:
        return label, None, f"{label}: cannot reproduce the merge: {err}"


def check_part(
    defined: Defined, game_dir: Path, mod_dir: Path, index: GameIndex
) -> Iterator[str]:
    """Yield the arm light's problems in the mod's registered item files.

    Args:
        defined: Every item the registered Item files define.
        game_dir: The Barotrauma install folder.
        mod_dir: The content package folder.
        index: The game index.
    """
    yield from check_quality((FLASHLIGHT_ID, DLC_WELDER_ID), defined, index)
    flashlight = index.items.get(VANILLA_FLASHLIGHT)
    for arm_id in ARM_IDS:
        if arm_id not in defined:
            continue
        source, arm, _ = defined[arm_id]
        label = f"{source}: {arm_id}"
        yield from check_no_arm_light(arm, label)
        yield from check_last_tool(
            arm, label, AFTER_FLASHLIGHT.get(arm_id, ()), MODE0_SPRITES.get(arm_id, ())
        )
        if arm_id == UTILITY_ARM_ID and DAMAGED_ARM_ID in index.items:
            try:
                damaged = merge_variant(arm, index.items[DAMAGED_ARM_ID])
            except MergeError as err:
                yield f"{label}: cannot merge {DAMAGED_ARM_ID} onto it: {err}"
            else:
                yield from check_no_arm_light(damaged, f"{source}: {DAMAGED_ARM_ID} (merged)")

    if FLASHLIGHT_ID in defined:
        source, item, _ = defined[FLASHLIGHT_ID]
        label = f"{source}: {FLASHLIGHT_ID} (merged onto {VANILLA_FLASHLIGHT})"
        if flashlight is None:
            yield f"{label}: the installed game has no {VANILLA_FLASHLIGHT}"
        else:
            try:
                merged = merge_variant(flashlight, item)
            except MergeError as err:
                yield f"{label}: cannot reproduce the merge: {err}"
            else:
                yield from check_flashlight(item, merged, flashlight, label)
                yield from check_paths(merged, source, game_dir, mod_dir, index)

    yield from check_tool_groups(
        tool
        for arm_id in ARM_IDS
        if arm_id in defined
        for container in children(defined[arm_id][1], "ItemContainer")
        for tool in split_list(attr(container, "spawnwithid"))
    )
    for light, tools in TOOL_GROUPS[:2]:
        for tool in tools:
            if tool not in defined:
                yield f"{tool}: not defined by the mod, so it carries no {light}"
                continue
            label, merged, problem = merged_tool(tool, defined, index)
            if problem is not None:
                yield problem
            if merged is not None:
                yield from check_beam(merged, label, flashlight, light)
    for tool in NO_BEAM_TOOLS:
        if tool in defined:
            yield (
                f"{defined[tool][0]}: {tool} is defined by the mod; the DLC tool has no "
                "Body, so it gets no beam and is not overridden"
            )
            continue
        label, merged, problem = merged_tool(tool, defined, index)
        if problem is not None:
            yield problem
        if merged is not None and any(is_beam(e) for e in merged.iter()):
            yield f"{label}: carries a beam, but has no Body to shine from"

    if DLC_WELDER_ID in defined and defined[DLC_WELDER_ID][2]:
        dlc_welder = index.items.get(DLC_WELDER_ID)
        if dlc_welder is None:
            yield f"the installed game has no {DLC_WELDER_ID} to compare the override with"
        else:
            yield from check_welder_drift(
                defined[DLC_WELDER_ID][1], dlc_welder, defined[DLC_WELDER_ID][0]
            )
    elif DLC_WELDER_ID in defined:
        yield (
            f"{defined[DLC_WELDER_ID][0]}: {DLC_WELDER_ID} must be an <Override> of the "
            "DLC item"
        )
