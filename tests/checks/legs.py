"""The Cybernetic Descendant Scooter Leg's checks.

A new full item (no override, no variant) that looks like the Home & Harbor DLC's
Descendant leg and does what both that leg and the DLC scooter leg do, with the
scooter's motor drawn on the leg. Each copied part is compared with the installed item
it came from, so a DLC update that changes one fails the check:

* its InventoryIcon, item Sprite and Body equal the installed
  ``prostheticbasicleg_descendant`` merged onto its vanilla base;
* each Wearable equals the merged Descendant leg's Wearable on the same limb (its
  attributes, leg and foot sprites, damage modifier, MovementSpeed and install sound)
  with the motor sprite after the two sprites and the scooter leg's StatusEffects,
  SwimmingSpeed and battery RequiredItem on that limb before the sound;
* its AiTarget and ItemContainer (the one battery slot) equal the scooter leg's;
* each motor sprite is ``MOTOR_RECT`` with origin ``MOTOR_ORIGIN``, inside the scooter
  leg's strip (``SCOOTER_STRIP``, which the installed scooter leg must still draw on
  each limb), on the scooter strip's texture and the Wearable's own leg limb, with the
  leg sprite's scale attributes (so the two share one scale and the origin places it),
  and ``canbehiddenbyotherwearables="false"`` (the leg sprite hides other wearables);
* its root attributes (``ROOT_ATTRIBUTES`` of ``checks/eyes.py``: tags, scale,
  category, cargo container, impact sound) and its Deconstruct time equal the merged
  Descendant leg's;
* it is made at ``FABRICATOR`` (``LEG_RECIPE``, as the package's Medic Arm) from one
  Descendant leg and one scooter leg, deconstructs into the Descendant leg's outputs,
  costs the two base prices summed, and shares the eye items' loot, store and tint
  rules (``checks/eyes.py``).
"""

import copy
import xml.etree.ElementTree as ET
from collections.abc import Iterator
from pathlib import Path

from checks.engine import (
    GameIndex,
    MergeError,
    attr,
    children,
    diff_elements,
    is_true,
    parse_ints,
    resolve_item,
)
from checks.eyes import (
    Defined,
    Recipe,
    check_deconstruct,
    check_deconstruct_time,
    check_new_item,
    check_price,
    check_recipe,
    check_root,
    comparable,
)
from checks.medic_arm import base_price, recipe_entries

LEG_ID = "scooterleg_descendant"
DESCENDANT_LEG = "prostheticbasicleg_descendant"
SCOOTER_LEG = "underwaterscooterlegs"
REQUIRED_IDS = (LEG_ID,)
OVERRIDE_IDS: tuple[str, ...] = ()
# The Descendant leg's look, compared element by element with the merged DLC leg.
LOOK_PARTS = ("InventoryIcon", "Sprite", "Body")
# The scooter leg's item-level parts.
SCOOTER_PARTS = ("AiTarget", "ItemContainer")
# The scooter leg's worn strip (DLC Prosthetics.xml:20, :46) the motor is cut from, and
# the cut: the motor's lower part, drawn behind the calf (tools/render_leg.ps1, B).
SCOOTER_STRIP = "10,238,26,120"
MOTOR_RECT = "10,302,26,56"
MOTOR_ORIGIN = "0.92,0.51"
# The leg sprite attributes the motor shares, so both draw at one scale on one limb.
SHARED_SPRITE_ATTRIBUTES = (
    "limb", "inheritlimbdepth", "inheritscale", "ignorelimbscale", "scale", "rotation"
)
# The Wearable children that are not sprites or the install sound.
SPRITE, SOUND = "sprite", "sound"
LEG_RECIPE = Recipe(
    ["descendantfabricator"],
    20.0,
    [("medical", 50.0)],
    [(DESCENDANT_LEG, 1), (SCOOTER_LEG, 1)],
)


def sprites(wearable: ET.Element) -> list[ET.Element]:
    """Return a Wearable's direct sprite children (any case)."""
    return children(wearable, SPRITE)


def by_limb(item: ET.Element) -> dict[str, ET.Element]:
    """Return an item's Wearables by lower-case ``limbtype``."""
    return {(attr(w, "limbtype") or "").lower(): w for w in children(item, "Wearable")}


def expected_wearable(
    descendant: ET.Element, scooter: ET.Element, motor: ET.Element
) -> ET.Element:
    """Return the Wearable the leg must have on one limb.

    Args:
        descendant: The merged Descendant leg's Wearable on that limb.
        scooter: The scooter leg's Wearable on that limb.
        motor: The leg's own motor sprite (checked apart).
    """
    out = ET.Element(descendant.tag, descendant.attrib)
    rest = [c for c in descendant if c.tag.lower() not in (SPRITE, SOUND)]
    scooter_rest = [c for c in scooter if c.tag.lower() not in (SPRITE, SOUND)]
    sounds = children(descendant, SOUND)
    for child in [*sprites(descendant), motor, *rest, *scooter_rest, *sounds]:
        out.append(copy.deepcopy(child))
    return out


def check_motor(
    motor: ET.Element,
    leg_sprite: ET.Element,
    scooter_wearable: ET.Element,
    limb: str,
    label: str,
) -> Iterator[str]:
    """Yield a problem unless the motor sprite is the pinned crop placed like the leg.

    Args:
        motor: The leg's third sprite on that limb.
        leg_sprite: The leg's own leg sprite on that limb.
        scooter_wearable: The installed scooter leg's Wearable on that limb.
        limb: The Wearable's lower-case limbtype.
        label: How to name the Wearable in messages.
    """
    rect, origin = attr(motor, "sourcerect"), attr(motor, "origin")
    if parse_ints(rect, 4) != parse_ints(MOTOR_RECT, 4) or (origin or "").replace(
        " ", ""
    ) != MOTOR_ORIGIN:
        yield (
            f"{label}: motor sprite has sourcerect {rect}, origin {origin}; want "
            f"{MOTOR_RECT}, origin {MOTOR_ORIGIN}"
        )
    strips = [
        s for s in sprites(scooter_wearable) if (attr(s, "limb") or "").lower() == limb
    ]
    if len(strips) != 1:
        yield f"{label}: cannot find {SCOOTER_LEG}'s one sprite on {limb}"
    else:
        strip = parse_ints(attr(strips[0], "sourcerect"), 4)
        if strip != parse_ints(SCOOTER_STRIP, 4):
            yield (
                f"{label}: {SCOOTER_LEG}'s sprite on {limb} is sourcerect "
                f"{attr(strips[0], 'sourcerect')}; the motor was cut from "
                f"{SCOOTER_STRIP}"
            )
        cut = parse_ints(rect, 4)
        if strip is None or cut is None or not (
            strip[0] <= cut[0]
            and strip[1] <= cut[1]
            and cut[0] + cut[2] <= strip[0] + strip[2]
            and cut[1] + cut[3] <= strip[1] + strip[3]
        ):
            yield f"{label}: motor sourcerect {rect} is not inside the scooter strip"
        mine, theirs = (attr(comparable(s), "texture") for s in (motor, strips[0]))
        if mine != theirs:
            yield f"{label}: motor texture {mine} is not the scooter strip's {theirs}"
    if (attr(motor, "limb") or "").lower() != limb:
        yield f"{label}: motor sprite is on limb {attr(motor, 'limb')}, want {limb}"
    for name in SHARED_SPRITE_ATTRIBUTES:
        if attr(motor, name) != attr(leg_sprite, name):
            yield (
                f"{label}: motor sprite {name} is {attr(motor, name)}, the leg "
                f"sprite's is {attr(leg_sprite, name)} (both must draw at one scale "
                "on one limb)"
            )
    if (attr(motor, "canbehiddenbyotherwearables") or "").strip().lower() != "false":
        yield (
            f'{label}: motor sprite needs canbehiddenbyotherwearables="false"; the leg '
            "sprite hides other wearables"
        )
    if is_true(attr(motor, "hideotherwearables")):
        yield f"{label}: motor sprite hides other wearables"


def check_wearables(
    leg: ET.Element, descendant: ET.Element, scooter: ET.Element, label: str
) -> Iterator[str]:
    """Yield a problem where a side is not the two legs' Wearables plus the motor.

    Args:
        leg: The mod's leg as written.
        descendant: The installed Descendant leg merged onto its base.
        scooter: The installed scooter leg.
        label: How to name the leg in messages.
    """
    mine = by_limb(comparable(leg))
    theirs, scooters = by_limb(comparable(descendant)), by_limb(scooter)
    if sorted(mine) != sorted(theirs) or len(children(leg, "Wearable")) != len(mine):
        yield (
            f"{label}: Wearables on {sorted(mine)}, the Descendant leg's on "
            f"{sorted(theirs)}; want one per side"
        )
    for limb, wearable in mine.items():
        where = f"{label}: Wearable {limb}"
        if limb not in theirs or limb not in scooters:
            yield f"{where}: neither DLC leg has a Wearable on {limb} to compare with"
            continue
        own = sprites(wearable)
        if len(own) != len(sprites(theirs[limb])) + 1:
            yield (
                f"{where}: {len(own)} sprites, want the Descendant leg's "
                f"{len(sprites(theirs[limb]))} and the motor"
            )
            continue
        motor = own[-1]
        yield from check_motor(motor, own[0], scooters[limb], limb, where)
        want = expected_wearable(theirs[limb], scooters[limb], motor)
        difference = diff_elements(wearable, want)
        if difference is not None:
            yield f"{where}: differs from the two DLC legs' parts: {difference}"


def check_parts(
    leg: ET.Element, descendant: ET.Element, scooter: ET.Element, label: str
) -> Iterator[str]:
    """Yield a problem where an item-level copied part differs from its DLC leg's."""
    mine = comparable(leg)
    for parts, source, name in (
        (LOOK_PARTS, comparable(descendant), DESCENDANT_LEG),
        (SCOOTER_PARTS, comparable(scooter), SCOOTER_LEG),
    ):
        for part in parts:
            ours, theirs = children(mine, part), children(source, part)
            if len(ours) != 1 or len(theirs) != 1:
                yield f"{label}: <{part}> count {len(ours)} vs {name}'s {len(theirs)}"
                continue
            difference = diff_elements(ours[0], theirs[0])
            if difference is not None:
                yield f"{label}: <{part}> differs from {name}'s: {difference}"


def check_leg(leg: ET.Element, index: GameIndex, label: str) -> Iterator[str]:
    """Yield every problem of the leg against the installed DLC legs."""
    yield from check_new_item(leg, label)
    try:
        descendant = resolve_item(DESCENDANT_LEG, index.items)
    except MergeError as err:
        yield f"{label}: cannot merge {DESCENDANT_LEG} onto its base: {err}"
        return
    scooter = index.items.get(SCOOTER_LEG)
    if descendant is None or scooter is None:
        yield f"{label}: the installed game lacks {DESCENDANT_LEG} or {SCOOTER_LEG}"
        return
    yield from check_root(leg, descendant, DESCENDANT_LEG, label)
    yield from check_deconstruct_time(leg, descendant, DESCENDANT_LEG, label)
    yield from check_parts(leg, descendant, scooter, label)
    yield from check_wearables(leg, descendant, scooter, label)
    prices = [base_price(descendant), base_price(scooter)]
    total = None if None in prices else sum(p for p in prices if p is not None)
    yield from check_price(leg, total, label)
    yield from check_recipe(leg, LEG_RECIPE, index, label)
    outputs = [
        entry
        for d in children(descendant, "Deconstruct")
        for entry in recipe_entries(d, "Item", ("amount",))
    ]
    yield from check_deconstruct(leg, outputs, LEG_RECIPE.ingredients, index, label)


def check_part(
    defined: Defined,
    game_dir: Path,
    mod_dir: Path,
    index: GameIndex,
    mod_keys: set[str],
) -> Iterator[str]:
    """Yield the leg's problems in the mod's registered item files.

    Args:
        defined: Every item the registered Item files define.
        game_dir: The Barotrauma install folder (paths are checked by check_items).
        mod_dir: The content package folder.
        index: The game index.
        mod_keys: The text keys the mod's Text files define (checked by check_items).
    """
    if LEG_ID in defined:
        source, leg, _ = defined[LEG_ID]
        yield from check_leg(leg, index, f"{source}: {LEG_ID}")
