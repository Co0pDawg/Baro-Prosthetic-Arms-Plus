"""The utility arm's checks: the DLC arm override, its plasma cutter and its crowbar.

Carried over from the Utility Arm Plus checker, on the shared engine:

* drift: the override equals the installed DLC arm once the four intended changes
  are undone, the mode 4/5 sprites have their intended shape, each Wearable's forearm
  sprite holds exactly one LightComponent and the arm exactly one CustomInterface,
  both the intended copies of the medic arms' light and tick box (``INTENDED_LIGHT``,
  ``INTENDED_INTERFACE``), and the plasma cutter copies the DLC welding tool's parts
  (the light's own rules, also on the worn variant merged onto the override, run with
  the medic arms' light rules in ``checks/medic_arm.py``);
* the arm's capacity equals its ``spawnwithid`` count, and each Wearable has exactly
  one sprite per mode 0..N (also for the DLC's damaged variant, which must exist as a
  variant of the arm, merged onto the override);
* both new tools, merged onto their vanilla parents, carry the ``OnNotContained``
  Remove effect, one Body, and a Holdable whose slots are exactly
  ``RightHand,LeftHand`` (no other slots survive) and whose grip falls on the sprite
  (the engine's handle-unit rule), and the merged plasma cutter keeps the vanilla
  plasma flame (``plasma`` particles, no ``weld`` particles, the purple light and the
  plasma cutter loop sound), a 1x1 box Body, and its oxygen tank slot (a Containable
  and RequiredItems that accept ``oxygensource``).
"""

import copy
import xml.etree.ElementTree as ET
from collections.abc import Callable, Iterator, Mapping
from pathlib import Path

from checks.engine import (
    DLC_MOD_DIR,
    DLC_NAME,
    ONE_HANDED_SLOTS,
    OWN_MOD_DIR,
    GameIndex,
    MergeError,
    attr,
    check_grip,
    check_paths,
    children,
    diff_elements,
    has_remove_on_not_contained,
    merge_variant,
    resolve_item,
    set_attr,
    sprite_mode,
    split_list,
)

ARM_ID = "utilityarmprosthetic"
DAMAGED_ARM_ID = "utilityarmprosthetic_damaged"
NEW_TOOLS = ("utilityarm_plasmacutter", "utilityarm_crowbar")
DLC_WELDER_ID = "utilityarm_weldingtool"
CUTTER_ID = "utilityarm_plasmacutter"
# What this part adds: two new tools, and the arm as an <Override> of the DLC's.
REQUIRED_IDS = NEW_TOOLS
OVERRIDE_IDS = (ARM_ID,)
# Doors ask for items="crowbar" type="Equipped" and accept variants, so the arm's crowbar
# must stay a variant of crowbar; the cutter's flame comes from the vanilla plasma cutter.
VARIANT_BASES = {"utilityarm_plasmacutter": "plasmacutter", "utilityarm_crowbar": "crowbar"}
MODE_NAMES = {4: "Utility Arm Plasma Cutter", 5: "Utility Arm Crowbar"}
# Each new mode's sprite copies the sprite of another mode of the same Wearable: the
# plasma cutter shows the welding tool's arm art; the crowbar is held in the visible
# hand.
MODE_SOURCES = {4: 3, 5: 0}
PLASMA_LIGHT = "204,178,255,100"
PLASMA_SOUND = "PlasmaCutterLoop.ogg"
OXYGEN_TAG = "oxygensource"
WELDER_PARTS = ("Sprite", "Holdable", "RepairTool", "ItemContainer")
# Intended change 4: the medic arms' light (Items/medicarm.xml), one LightComponent in
# each Wearable's forearm sprite, and its tick box. checks/medic_arm.py also requires
# them to equal the Medic Arm's own.
INTENDED_LIGHT = ET.fromstring(
    '<LightComponent range="480" lightcolor="0.5,0.5,0.5,1.0" directional="true" '
    'IsOn="false" InheritParentIsActive="false">'
    '<LightTexture texture="Content/Lights/lightcone.png" origin="0.0, 0.5" '
    'size="1.0,1.0"/>'
    '<StatusEffect type="OnNotContained" targettype="This" IsOn="false"/>'
    "</LightComponent>"
)
INTENDED_INTERFACE = ET.fromstring(
    '<CustomInterface canbeselected="false" drawhudwhenequipped="true" '
    'allowuioverlap="true">'
    '<GuiFrame relativesize="0.16,0.15" anchor="CenterLeft" pivot="BottomLeft" '
    'relativeoffset="0.006,-0.05" style="ItemUI"/>'
    '<TickBox text="medicarm.light" targetitemcomponent="LightComponent" '
    'propertyname="IsOn" ContinuousSignal="false" GetValueInterval="1"/>'
    "</CustomInterface>"
)

# (mod-relative file name, element, is an <Override>) by lower-case identifier.
Defined = Mapping[str, tuple[str, ET.Element, bool]]


def expected_mode_sprite(mode: int, source: ET.Element) -> ET.Element:
    """Build the sprite the mod intends for mode 4 or 5 of one Wearable.

    Args:
        mode: 4 (plasma cutter: a copy of this Wearable's mode 3 welding tool
            sprite) or 5 (crowbar: a copy of this Wearable's mode 0 hand sprite).
        source: This Wearable's sprite for ``MODE_SOURCES[mode]``.

    Returns:
        The expected sprite element: the copy with the mode's name and number.
    """
    sprite = copy.deepcopy(source)
    set_attr(sprite, "name", MODE_NAMES[mode])
    for conditional in children(sprite, "Conditional"):
        set_attr(conditional, "mode", str(mode))
    return sprite


def undo_paths(element: ET.Element) -> None:
    """Point every DLC path back to ``%ModDir%`` as the DLC file writes it."""
    for node in element.iter():
        for key, value in node.attrib.items():
            if value.lower().startswith(DLC_MOD_DIR.lower()):
                node.set(key, OWN_MOD_DIR + value[len(DLC_MOD_DIR) :])


def forearm_sprites(wearable: ET.Element) -> list[ET.Element]:
    """Return a Wearable's sprites on its own forearm limb shown in every mode."""
    limb = (attr(wearable, "limbtype") or "").lower()
    return [
        sprite
        for sprite in children(wearable, "Sprite")
        if sprite_mode(sprite) is None
        and (attr(sprite, "limb") or "").lower() == limb
    ]


def undo_light(undone: ET.Element, source: str) -> Iterator[str]:
    """Remove intended change 4 (the light and its tick box), yielding what is off.

    Each Wearable's forearm sprite must hold exactly one LightComponent and the arm
    exactly one CustomInterface, equal to ``INTENDED_LIGHT`` and
    ``INTENDED_INTERFACE``. A single one is removed even when it differs (the
    difference is named here); several are left in, so the DLC comparison names
    them too.

    Args:
        undone: The copy of the override being turned back into the DLC arm.
        source: The mod file name, for messages.
    """
    for position, wearable in enumerate(children(undone, "Wearable")):
        forearms = forearm_sprites(wearable)
        lights = [
            (sprite, light)
            for sprite in forearms
            for light in children(sprite, "LightComponent")
        ]
        where = f"{source}: {ARM_ID}: Wearable[{position}] forearm sprite"
        if len(forearms) != 1 or len(lights) != 1:
            yield (
                f"{where} has {len(lights)} LightComponents, want 1 (the medic arms' "
                "light)"
            )
            continue
        sprite, light = lights[0]
        difference = diff_elements(light, INTENDED_LIGHT)
        if difference is not None:
            yield f"{where}: the light is not the medic arms' light: {difference}"
        sprite.remove(light)
    interfaces = children(undone, "CustomInterface")
    if len(interfaces) != 1:
        yield (
            f"{source}: {ARM_ID}: want one CustomInterface (the light's tick box), "
            f"found {len(interfaces)}"
        )
        return
    difference = diff_elements(interfaces[0], INTENDED_INTERFACE)
    if difference is not None:
        yield (
            f"{source}: {ARM_ID}: the CustomInterface is not the medic arms' tick "
            f"box: {difference}"
        )
    undone.remove(interfaces[0])


def check_drift(
    override: ET.Element, dlc_arm: ET.Element, source: str
) -> Iterator[str]:
    """Yield a problem when the override is not the DLC arm plus the intended changes.

    Args:
        override: The mod's ``utilityarmprosthetic``.
        dlc_arm: The installed DLC's ``utilityarmprosthetic``.
        source: The mod file name, for messages.
    """
    undone = copy.deepcopy(override)
    undo_paths(undone)
    for container in children(undone, "ItemContainer"):
        ids = split_list(attr(container, "spawnwithid"))
        if ids[-2:] != list(NEW_TOOLS):
            yield f"{source}: {ARM_ID}: spawnwithid must end with {','.join(NEW_TOOLS)}"
        kept = [i for i in ids if i not in NEW_TOOLS]
        original = attr(container, "spawnwithid") or ""
        set_attr(container, "spawnwithid", ",".join(original.split(",")[: len(kept)]))
        set_attr(container, "capacity", str(len(kept)))
    for position, wearable in enumerate(children(undone, "Wearable")):
        sprites = children(wearable, "Sprite")
        for mode, source_mode in MODE_SOURCES.items():
            found = [s for s in sprites if sprite_mode(s) == mode]
            sources = [s for s in sprites if sprite_mode(s) == source_mode]
            if len(found) != 1 or len(sources) != 1:
                continue
            want = expected_mode_sprite(mode, sources[0])
            difference = diff_elements(found[0], want)
            if difference is not None:
                yield (
                    f"{source}: {ARM_ID}: Wearable[{position}] mode {mode} sprite "
                    f"is not the intended copy: {difference}"
                )
            wearable.remove(found[0])
    yield from undo_light(undone, source)
    difference = diff_elements(undone, dlc_arm)
    if difference is not None:
        yield (
            f"{source}: {ARM_ID} drifted from the installed DLC arm (after undoing "
            f"the intended changes): {difference}"
        )


def check_modes(arm: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem unless capacity matches spawnwithid and each mode has one sprite.

    Args:
        arm: An arm item (the override, or the damaged variant merged onto it).
        label: How to name the arm in messages.
    """
    containers = children(arm, "ItemContainer")
    if len(containers) != 1:
        yield f"{label}: expected one ItemContainer, found {len(containers)}"
        return
    ids = split_list(attr(containers[0], "spawnwithid"))
    capacity = attr(containers[0], "capacity")
    if capacity != str(len(ids)):
        yield f"{label}: capacity {capacity} but {len(ids)} spawnwithid ids"
    wearables = children(arm, "Wearable")
    if not wearables:
        yield f"{label}: has no Wearable"
    for position, wearable in enumerate(wearables):
        modes = [sprite_mode(s) for s in children(wearable, "Sprite")]
        for mode in range(len(ids) + 1):
            if modes.count(mode) != 1:
                yield (
                    f"{label}: Wearable[{position}] has {modes.count(mode)} sprites "
                    f"for mode {mode}, want 1"
                )
        extra = sorted({m for m in modes if m is not None and m > len(ids)})
        if extra:
            yield f"{label}: Wearable[{position}] has sprites for unused modes {extra}"


def check_cutter_matches_welder(
    cutter: ET.Element, welder: ET.Element, source: str
) -> Iterator[str]:
    """Yield a problem where the cutter's copied parts differ from the DLC welder's."""
    welder = copy.deepcopy(welder)
    undo_paths(welder)
    mine = copy.deepcopy(cutter)
    undo_paths(mine)
    for part in WELDER_PARTS:
        ours, theirs = children(mine, part), children(welder, part)
        if len(ours) != 1 or len(theirs) != 1:
            yield (
                f"{source}: {CUTTER_ID}: <{part}> count {len(ours)} "
                f"vs the DLC welder's {len(theirs)}"
            )
            continue
        difference = diff_elements(ours[0], theirs[0])
        if difference is not None:
            yield (
                f"{source}: {CUTTER_ID}: <{part}> differs from "
                f"{DLC_WELDER_ID}: {difference}"
            )
    bodies, welder_bodies = children(mine, "Body"), children(welder, "Body")
    if len(bodies) == 1 and len(welder_bodies) == 1:
        body = copy.deepcopy(bodies[0])
        if attr(body, "radius") == "0":
            del body.attrib[next(k for k in body.attrib if k.lower() == "radius")]
        difference = diff_elements(body, welder_bodies[0])
        if difference is not None:
            yield (
                f"{source}: {CUTTER_ID}: <Body> differs from "
                f"{DLC_WELDER_ID}: {difference}"
            )
    else:
        yield f"{source}: {CUTTER_ID}: expected one <Body> like {DLC_WELDER_ID}"


def check_cutter_body(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem when the merged cutter Body is not the welder's 1x1 box.

    The vanilla plasma cutter's Body has radius="40"; unless the variant zeroes it, the
    merged Body is a capsule instead of the box the DLC welder has.
    """
    for body in children(merged, "Body"):
        if attr(body, "radius") != "0":
            yield (
                f'{label}: merged Body has radius="{attr(body, "radius")}", want "0" '
                "(the vanilla radius would make it a capsule)"
            )


def check_tool(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield the tool problems (see the module docstring) of a merged tool."""
    if not has_remove_on_not_contained(merged):
        yield f"{label}: no OnNotContained StatusEffect with <Remove/> on This"
    holdables = children(merged, "Holdable")
    if [attr(h, "slots") for h in holdables] != [ONE_HANDED_SLOTS]:
        yield (
            f"{label}: want one Holdable with slots={ONE_HANDED_SLOTS}, found "
            f"{[attr(h, 'slots') for h in holdables]}"
        )
    if len(holdables) == 1:
        yield from check_grip(merged, holdables[0], label)
    if len(children(merged, "Body")) != 1:
        # Holdable.Equip and AnimController.HoldItem return early without a body, so a
        # tool whose own sprite is drawn would not follow the hand.
        yield (
            f"{label}: want one Body (a held tool without one is not moved to the hand)"
        )
    for component in merged:
        slots = attr(component, "slots")
        if slots is not None and slots != ONE_HANDED_SLOTS:
            yield f'{label}: <{component.tag} slots="{slots}"> survives the merge'


def check_plasma_flame(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield problems unless the merged cutter keeps the vanilla plasma flame."""
    tools = children(merged, "RepairTool")
    if len(tools) != 1:
        yield f"{label}: expected one RepairTool, found {len(tools)}"
        return
    particles = [
        (attr(e, "particle") or "").lower()
        for e in children(tools[0], "ParticleEmitter")
    ]
    if "plasma" not in particles:
        yield f"{label}: RepairTool has no plasma ParticleEmitter (found {particles})"
    if "weld" in particles:
        yield f"{label}: RepairTool has a weld ParticleEmitter"
    lights = [attr(e, "lightcolor") for e in children(tools[0], "LightComponent")]
    if lights != [PLASMA_LIGHT]:
        yield f"{label}: RepairTool light is {lights}, want [{PLASMA_LIGHT}]"
    sounds = [attr(e, "file") or "" for e in children(tools[0], "sound")]
    if not any(s.endswith(PLASMA_SOUND) for s in sounds):
        yield f"{label}: RepairTool has no {PLASMA_SOUND} sound (found {sounds})"


def check_cutter_oxygen(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield problems unless the merged cutter still takes and needs an oxygen tank."""
    containers = children(merged, "ItemContainer")
    accepted = [
        split_list(attr(containable, "items"))
        for container in containers
        for containable in children(container, "Containable")
    ]
    if len(containers) != 1 or not any(OXYGEN_TAG in items for items in accepted):
        yield (
            f"{label}: want one ItemContainer whose Containable accepts {OXYGEN_TAG} "
            f"(found {len(containers)} ItemContainer(s), Containable items {accepted})"
        )
    required = [
        split_list(attr(entry, "items"))
        for tool in children(merged, "RepairTool")
        for entry in children(tool, "RequiredItems")
    ]
    if not any(OXYGEN_TAG in items for items in required):
        yield (
            f"{label}: the RepairTool's RequiredItems do not include {OXYGEN_TAG} "
            f"(found {required})"
        )


def check_part(
    defined: Defined, game_dir: Path, mod_dir: Path, index: GameIndex
) -> Iterator[str]:
    """Yield the utility arm's problems in the mod's registered item files.

    Args:
        defined: Every item the registered Item files define.
        game_dir: The Barotrauma install folder.
        mod_dir: The content package folder.
        index: The game index.
    """
    arm = defined.get(ARM_ID)
    dlc_arm = index.items.get(ARM_ID)
    if arm is None or not arm[2]:
        yield f"no <Override> of {ARM_ID} in an Item file registered in filelist.xml"
    elif dlc_arm is None:
        yield f"the installed game has no {ARM_ID} (is the {DLC_NAME} installed?)"
    else:
        source, override, _ = arm
        yield from check_drift(override, dlc_arm, source)
        yield from check_modes(override, f"{source}: {ARM_ID}")
        damaged = index.items.get(DAMAGED_ARM_ID)
        if damaged is None:
            yield (
                f"the installed game has no {DAMAGED_ARM_ID}, so its six modes "
                "cannot be checked"
            )
        elif (attr(damaged, "variantof") or "").lower() != ARM_ID:
            yield (
                f"the installed {DAMAGED_ARM_ID} has variantof="
                f'"{attr(damaged, "variantof")}", want {ARM_ID}: it would not '
                "inherit the override"
            )
        else:
            yield from _merged(
                override, damaged, f"{source}: {DAMAGED_ARM_ID} (merged)", check_modes
            )

    cutter = defined.get(CUTTER_ID)
    welder = index.items.get(DLC_WELDER_ID)
    if cutter is not None and welder is not None:
        yield from check_cutter_matches_welder(cutter[1], welder, cutter[0])
    for tool in NEW_TOOLS:
        if tool not in defined:
            continue
        source, item, _ = defined[tool]
        variant_of = (attr(item, "variantof") or "").lower()
        if variant_of != VARIANT_BASES[tool]:
            yield (
                f"{source}: {tool}: variantof is {variant_of or 'missing'}, "
                f"want {VARIANT_BASES[tool]}"
            )
        label = f"{source}: {tool} (merged onto {attr(item, 'variantof')})"
        try:
            base = resolve_item(variant_of, index.items)
            if base is None:
                continue
            merged = merge_variant(base, item)
        except MergeError as err:
            yield f"{label}: cannot reproduce the merge: {err}"
            continue
        yield from check_tool(merged, label)
        if tool == CUTTER_ID:
            yield from check_plasma_flame(merged, label)
            yield from check_cutter_body(merged, label)
            yield from check_cutter_oxygen(merged, label)
        yield from check_paths(merged, source, game_dir, mod_dir, index)


def _merged(
    base: ET.Element,
    variant: ET.Element,
    label: str,
    check: Callable[[ET.Element, str], Iterator[str]],
) -> Iterator[str]:
    """Merge ``variant`` onto ``base`` and run ``check(merged, label)`` on it."""
    try:
        merged = merge_variant(base, variant)
    except MergeError as err:
        yield f"{label}: cannot reproduce the merge: {err}"
        return
    yield from check(merged, label)
