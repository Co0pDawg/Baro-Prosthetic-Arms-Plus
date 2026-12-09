"""The chest implants' checks: Subdermal Body Armor, Subdermal Descendant Armor and
Integrated Safety Harness.

Each is a new item (no override, no variant) made from an installed original
(``IMPLANTS``: vanilla ``bodyarmor``, the DLC's ``bodyarmordescendant``, vanilla
``safetyharness``), so every value taken from the original is compared with the
installed item and a game update that changes one fails the check:

* it is worn in the health interface slot only (``Any,HealthInterface``; Wearable.Equip
  returns unless the item is in every non-Any slot it lists, Wearable.cs:548-560), as
  one Wearable on the torso, with no Holdable and no ``prostheticslimbtypes``;
* each damage modifier is the original's, in order, with its multiplier ``m`` turned
  into ``1 - (1 - m) * SHARE`` and each StatValue ``v`` into ``v * SHARE``, both
  rounded to two decimals; every other attribute, and every other Wearable child but
  the sprites (skill modifiers, status effects, sounds), is the original's unchanged;
* its sprites cover every limb the original's sprites cover (a damage modifier acts
  on the limbs that carry one of the Wearable's sprites, Limb.cs:932-934), and none
  hides a limb or other wearables;
* its look is one torso port sprite (``PORT_TEXTURE``, ``PORT_RECT``) holding the only
  LightComponent, whose range is at most ``LIGHT_MAX_RANGE`` and which casts no
  shadows; every other sprite is the blank ``BLANK_RECT``; it has no AiTarget and no
  ``provocative`` tag, so the glow draws no monster;
* it is made at the original's fabricators and time with ``SKILLS``, from the original
  and ``ALLOY_AMOUNT`` titanium-aluminium alloy, without ``requiresrecipe``; it
  deconstructs into the original at the original's deconstruct time, worth no more
  than went in (``checks/eyes.py``'s rule); it costs the original's base price plus the
  alloy's, sold nowhere, and is not loot;
* its InventoryIcon is the original's; its category, cargo container and impact sound
  are the original's, its tags ``TAGS``; it is tinted (both colours set, equal, not
  white, its ``TINTS`` entry, and no other item's tint in the package).

``bodyarmordescendant`` is a variant of ``bodyarmor`` whose Price holds a ``<Clear>``
that the variant merge does not reproduce: its Price is left out of the merge (the
merged item gives the Wearable, recipe and root) and its base price is read from its
own definition.
"""

import copy
import xml.etree.ElementTree as ET
from collections.abc import Iterator, Mapping
from pathlib import Path

from checks.engine import (
    GameIndex,
    MergeError,
    attr,
    children,
    diff_elements,
    is_true,
    parse_float,
    resolve_item,
    split_list,
)
from checks.eyes import (
    LOOT_ATTRIBUTES,
    PACKAGE_TINTS,
    UNTINTED,
    Recipe,
    check_deconstruct,
    check_price,
    check_recipe,
    comparable,
)
from checks.medic_arm import TINT_ATTRIBUTES, base_price

# Each implant and the installed original it is made from.
IMPLANTS = {
    "chestimplant_bodyarmor": "bodyarmor",
    "chestimplant_bodyarmordescendant": "bodyarmordescendant",
    "chestimplant_safetyharness": "safetyharness",
}
REQUIRED_IDS = tuple(IMPLANTS)
OVERRIDE_IDS: tuple[str, ...] = ()
SLOTS = ["any", "healthinterface"]
# The share of the original's protection the implant gives.
SHARE = 2 / 3
ALLOY = "titaniumaluminiumalloy"
ALLOY_AMOUNT = 2
SKILLS = {
    "chestimplant_bodyarmor": [("weapons", 50.0)],
    "chestimplant_bodyarmordescendant": [("weapons", 50.0)],
    "chestimplant_safetyharness": [("mechanical", 50.0)],
}
TAGS = "smallitem,prosthetic"
# The root attributes kept from the original (tags are pinned to TAGS).
ROOT_KEPT = ("category", "cargocontaineridentifier", "impactsoundtag")
TINTS = {
    "chestimplant_bodyarmor": "170,205,255,255",
    "chestimplant_bodyarmordescendant": "205,180,255,255",
    "chestimplant_safetyharness": "255,190,120,255",
}
# The worn look: a DLC arm joint disc on the torso, the other limbs' sprites blank.
PORT_TEXTURE = (
    "%ModDir:Home & Harbor Expansion%/Content/Items/Prosthetics/Prosthetics.png"
)
PORT_RECT = "166,1,15,13"
PORT_DEPTH = "0.001"
BLANK_RECT = "0,0,1,1"
# The glow's range cap (world pixels): a flashlight's is 800, the DLC eyes' face glow 2.
LIGHT_MAX_RANGE = 16.0
MODIFIER = "damagemodifier"
STAT = "statvalue"
# Wearable children compared as numbers scaled by SHARE, and the sprites checked apart.
SCALED = {MODIFIER: "damagemultiplier", STAT: "value"}
SPRITE = "sprite"

Defined = Mapping[str, tuple[str, ET.Element, bool]]


def original(identifier: str, index: GameIndex) -> ET.Element | None:
    """Return the installed original as the game builds it, or None when missing.

    A variant is merged onto its parent with its own Price left out (the module
    docstring says why).
    """
    raw = index.items.get(identifier)
    if raw is None or attr(raw, "variantof") is None:
        return raw
    trimmed = copy.deepcopy(raw)
    for price in children(trimmed, "Price"):
        trimmed.remove(price)
    try:
        return resolve_item(identifier, {**index.items, identifier: trimmed})
    except MergeError:
        return None


def shared(name: str, value: str | None) -> float | None:
    """Return the implant's value for an original's multiplier or stat value."""
    number = parse_float(value)
    if number is None:
        return None
    if name == "damagemultiplier":
        return round(1 - (1 - number) * SHARE, 2)
    return round(number * SHARE, 2)


def wearable_of(item: ET.Element, label: str) -> tuple[ET.Element | None, list[str]]:
    """Return the item's one Wearable (or None) and the problems finding it."""
    wearables = children(item, "Wearable")
    if len(wearables) != 1:
        return None, [f"{label}: want one Wearable, found {len(wearables)}"]
    return wearables[0], []


def check_protection(
    mine: ET.Element, theirs: ET.Element, source: str, label: str
) -> Iterator[str]:
    """Yield a problem where a Wearable child is not the original's at SHARE.

    Args:
        mine: The implant's Wearable.
        theirs: The original's Wearable.
        source: The original's identifier, for messages.
        label: How to name the item in messages.
    """
    tags = {c.tag.lower() for c in (*mine, *theirs)} - {SPRITE}
    for tag in sorted(tags):
        ours, wanted = children(mine, tag), children(theirs, tag)
        if len(ours) != len(wanted):
            yield f"{label}: {len(ours)} <{tag}> vs {source}'s {len(wanted)}"
            continue
        scaled = SCALED.get(tag)
        for number, (a, b) in enumerate(zip(ours, wanted), 1):
            if scaled is None:
                difference = diff_elements(a, b)
                if difference is not None:
                    yield (
                        f"{label}: <{tag}> {number} differs from {source}'s: "
                        f"{difference}"
                    )
                continue
            want = shared(scaled, attr(b, scaled))
            got = parse_float(attr(a, scaled))
            if want is None or got is None or round(got, 2) != want:
                yield (
                    f"{label}: <{tag}> {number} {scaled} is {attr(a, scaled)}, want "
                    f"{want} ({source}'s {attr(b, scaled)} at two thirds)"
                )
            rest_a = {k.lower(): v for k, v in a.attrib.items() if k.lower() != scaled}
            rest_b = {k.lower(): v for k, v in b.attrib.items() if k.lower() != scaled}
            if rest_a != rest_b or len(a) or len(b):
                yield (
                    f"{label}: <{tag}> {number} attributes {rest_a} are not "
                    f"{source}'s {rest_b}"
                )


def check_look(wearable: ET.Element, theirs: ET.Element, label: str) -> Iterator[str]:
    """Yield the worn look's problems: limbs, the port, the blanks and the glow."""
    sprites = children(wearable, SPRITE)
    limbs = {(attr(s, "limb") or "head").lower() for s in sprites}
    wanted = {(attr(s, "limb") or "head").lower() for s in children(theirs, SPRITE)}
    if not wanted <= limbs:
        yield (
            f"{label}: sprites cover {sorted(limbs)}, not every limb the original "
            f"covers {sorted(wanted)}, so it protects fewer limbs"
        )
    ports = [s for s in sprites if attr(s, "sourcerect") == PORT_RECT]
    for sprite in sprites:
        where = f"{label}: the {attr(sprite, 'limb')} sprite"
        hides = (attr(sprite, "hidelimb"), attr(sprite, "hideotherwearables"))
        if any(is_true(value) for value in hides):
            yield f"{where} hides a limb or other wearables"
        if sprite not in ports and attr(sprite, "sourcerect") != BLANK_RECT:
            yield f"{where} is neither the port nor blank ({BLANK_RECT})"
        if attr(sprite, "texture") != PORT_TEXTURE:
            yield f"{where} texture is {attr(sprite, 'texture')}, want {PORT_TEXTURE}"
    if len(ports) != 1 or (attr(ports[0], "limb") or "").lower() != "torso":
        yield f"{label}: want one port sprite ({PORT_RECT}) on the torso"
        return
    port = ports[0]
    inherits = (attr(port, "inheritscale"), attr(port, "inheritlimbdepth"))
    if not all(is_true(value) for value in inherits):
        yield f"{label}: the port must inherit the torso's scale and depth"
    if attr(port, "depth") != PORT_DEPTH:
        # Sprite.cs:78 clamps depth to 0.001-0.999; a smaller number reads as a layer it cannot have.
        yield f"{label}: the port's depth is {attr(port, 'depth')}, want {PORT_DEPTH}"
    lights = [e for e in wearable.iter() if e.tag.lower() == "lightcomponent"]
    glows = children(port, "LightComponent")
    if len(lights) != 1 or len(glows) != 1:
        yield (
            f"{label}: want one LightComponent, in the port sprite; found "
            f"{len(lights)}"
        )
        return
    light = glows[0]
    reach = parse_float(attr(light, "range"))
    if reach is None or not 0 < reach <= LIGHT_MAX_RANGE:
        yield (
            f"{label}: glow range {attr(light, 'range')}, want above 0 and at most "
            f"{LIGHT_MAX_RANGE}"
        )
    if attr(light, "castshadows") is None or is_true(attr(light, "castshadows")):
        yield f'{label}: the glow needs castshadows="false"'


def check_root_and_tint(
    item: ET.Element, source: ET.Element, identifier: str, label: str
) -> Iterator[str]:
    """Yield the root attribute, tint, loot and variant problems."""
    if attr(item, "variantof") is not None:
        yield f"{label}: is a variant; it is written as a full item"
    for name in ROOT_KEPT:
        if (attr(item, name) or "").lower() != (attr(source, name) or "").lower():
            yield (
                f"{label}: {name} is {attr(item, name)!r}, want the original's "
                f"{attr(source, name)!r}"
            )
    tags = split_list(attr(item, "tags"))
    if tags != split_list(TAGS):
        yield f"{label}: tags are {tags}, want {split_list(TAGS)}"
    if children(item, "AiTarget"):
        yield f"{label}: has an AiTarget; the glow must draw no monster"
    for container in children(item, "PreferredContainer"):
        found = [n for n in LOOT_ATTRIBUTES if attr(container, n) is not None]
        if found:
            yield f"{label}: a PreferredContainer sets {found}, so it spawns as loot"
    tint = [attr(item, name) for name in TINT_ATTRIBUTES]
    others = set(PACKAGE_TINTS.values()) | {
        t for i, t in TINTS.items() if i != identifier
    }
    if None in tint or tint[0] != tint[1] or tint[0] in (UNTINTED, *others):
        yield (
            f"{label}: InventoryIconColor, SpriteColor are {tint}; want both set, "
            "equal, not white and no other item's"
        )
    elif tint[0] != TINTS.get(identifier):
        yield f"{label}: tint {tint[0]} is not the one TINTS records"


def check_implant(
    item: ET.Element, identifier: str, index: GameIndex, label: str
) -> Iterator[str]:
    """Yield one chest implant's problems (see the module docstring)."""
    source_id = IMPLANTS[identifier]
    source = original(source_id, index)
    if source is None:
        yield f"{label}: the installed game has no {source_id} to compare with"
        return
    wearable, problems = wearable_of(item, label)
    yield from problems
    theirs = children(source, "Wearable")
    if children(item, "Holdable"):
        yield f"{label}: has a Holdable; it is worn only"
    if any(attr(e, "prostheticslimbtypes") is not None for e in item.iter()):
        yield f"{label}: sets prostheticslimbtypes; it replaces no limb"
    if wearable is not None:
        slots = split_list(attr(wearable, "slots"))
        if slots != SLOTS:
            yield f"{label}: <Wearable> slots are {slots}, want {SLOTS}"
        if len(theirs) != 1:
            yield f"{label}: cannot read {source_id}'s one Wearable"
        else:
            yield from check_protection(wearable, theirs[0], source_id, label)
            yield from check_look(wearable, theirs[0], label)
    yield from check_root_and_tint(item, source, identifier, label)
    mine_icon = children(comparable(item), "InventoryIcon")
    their_icon = children(comparable(source), "InventoryIcon")
    if len(mine_icon) != 1 or len(their_icon) != 1:
        yield (
            f"{label}: <InventoryIcon> count {len(mine_icon)} vs {source_id}'s "
            f"{len(their_icon)}"
        )
    else:
        difference = diff_elements(mine_icon[0], their_icon[0])
        if difference is not None:
            yield f"{label}: <InventoryIcon> differs from {source_id}'s: {difference}"
    own = base_price(index.items.get(source_id))
    alloy = base_price(index.items.get(ALLOY))
    total = None if own is None or alloy is None else own + alloy * ALLOY_AMOUNT
    yield from check_price(item, total, label)
    ingredients = [(source_id, 1), (ALLOY, ALLOY_AMOUNT)]
    recipes = children(source, "Fabricate")
    if len(recipes) != 1:
        yield f"{label}: cannot read {source_id}'s one Fabricate"
    else:
        want = Recipe(
            split_list(attr(recipes[0], "suitablefabricators")),
            parse_float(attr(recipes[0], "requiredtime")),
            SKILLS[identifier],
            ingredients,
        )
        yield from check_recipe(item, want, index, label)
    yield from check_deconstruct(item, [(source_id, 1)], ingredients, index, label)
    mine = [parse_float(attr(d, "time")) for d in children(item, "Deconstruct")]
    want_times = [parse_float(attr(d, "time")) for d in children(source, "Deconstruct")]
    if mine != want_times:
        yield f"{label}: Deconstruct time is {mine}, want {source_id}'s {want_times}"


def check_part(
    defined: Defined,
    game_dir: Path,
    mod_dir: Path,
    index: GameIndex,
    mod_keys: set[str],
) -> Iterator[str]:
    """Yield the chest implants' problems in the mod's registered item files.

    Args:
        defined: Every item the registered Item files define.
        game_dir: The Barotrauma install folder (paths are checked by check_items).
        mod_dir: The content package folder.
        index: The game index.
        mod_keys: The text keys the mod's Text files define (checked by check_items).
    """
    for identifier in IMPLANTS:
        if identifier in defined:
            source, item, _ = defined[identifier]
            yield from check_implant(item, identifier, index, f"{source}: {identifier}")
