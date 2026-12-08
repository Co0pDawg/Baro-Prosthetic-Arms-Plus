"""The eye items' checks: Ocular Thermal Illuminators and Ocular Medical Scanners.

Both are new items (no override, no variant) built from the Home & Harbor DLC's eye
prosthetics, so each copied part is compared with the installed item it came from and a
DLC update that changes one fails the check:

* ``thermallighteyes`` has the item Sprite, InventoryIcon, Body, Wearable (with
  ``AllowUseWhenWorn``), Holdable (the secondary-use effect and both lights) and
  AiTarget of ``flashlighteyes``, and the StatusHUD (thermal view) of ``thermaleyes``;
  it is made at ``flashlighteyes``' fabricator, time and skills, without
  ``requiresrecipe``, from one of each eye by identifier, deconstructs into the two
  eyes' outputs together, and costs the two base prices summed;
* ``medicscannereyes`` has the item Sprite, InventoryIcon, Body and Wearable of
  ``thermaleyes`` (no ``AllowUseWhenWorn``), no Holdable and no light outside its
  Wearable, and the vanilla ``healthscanner``'s StatusHUD (no thermal view); it is made
  at the medical or the Descendant fabricator (``MEDIC_RECIPE``), deconstructs into ``MEDIC_DECONSTRUCT``
  and costs the health scanner's base price plus ``MEDIC_PRICE_EXTRA``;
* each item's root ``ROOT_ATTRIBUTES`` (tags, scale, category, cargo container, impact
  sound) and its Deconstruct time equal those of the item it was copied from
  (``thermallighteyes``: ``flashlighteyes``' attributes and ``thermaleyes``' time;
  ``medicscannereyes``: ``thermaleyes``' scale, cargo container, impact sound and time),
  except where they differ on purpose and are pinned here (``MEDIC_ROOT``: its tags
  without ``provocative``, since it has no AiTarget to provoke with, and its medical
  category); the leg (``checks/legs.py``) uses the same rule;
* each is worn in the eye slot only (``Any,HealthInterface``), is tinted (both colours
  set and equal, not white, and no other item of the package's tint), is not loot, no
  store sells it (one Price, ``sold="false"``), every fabricator and ingredient is an
  item of the installed game, and deconstructing gives back no more than went in and
  at most ``DECONSTRUCT_SHARE`` of its own price.

The recipe, price, loot and tint rules here are shared with ``checks/legs.py``.
"""

import copy
import xml.etree.ElementTree as ET
from collections.abc import Iterator, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path

from checks.engine import (
    GameIndex,
    attr,
    children,
    diff_elements,
    is_true,
    parse_float,
    split_list,
    store_ids,
)
from checks.medic_arm import TINT_ATTRIBUTES, base_price, recipe_entries
from checks.utility_arm import undo_paths

THERMAL_LIGHT_ID = "thermallighteyes"
MEDIC_ID = "medicscannereyes"
FLASHLIGHT_EYES = "flashlighteyes"
THERMAL_EYES = "thermaleyes"
HEALTH_SCANNER = "healthscanner"
REQUIRED_IDS = (THERMAL_LIGHT_ID, MEDIC_ID)
OVERRIDE_IDS: tuple[str, ...] = ()
# The folder of the DLC's Prosthetics.xml: a bare texture name there ("EyeAugments.png")
# resolves against it (Wearable.cs ParseSpritePath); the mod writes the full DLC path.
DLC_ITEM_FOLDER = "%ModDir%/Content/Items/Prosthetics/"
EYE_SLOTS = ["any", "healthinterface"]
# What each eye copies: (element, the installed item it is copied from).
THERMAL_LIGHT_PARTS = (
    ("Sprite", FLASHLIGHT_EYES),
    ("InventoryIcon", FLASHLIGHT_EYES),
    ("Body", FLASHLIGHT_EYES),
    ("Wearable", FLASHLIGHT_EYES),
    ("Holdable", FLASHLIGHT_EYES),
    ("AiTarget", FLASHLIGHT_EYES),
    ("StatusHUD", THERMAL_EYES),
)
MEDIC_PARTS = (
    ("Sprite", THERMAL_EYES),
    ("InventoryIcon", THERMAL_EYES),
    ("Body", THERMAL_EYES),
    ("Wearable", THERMAL_EYES),
    ("StatusHUD", HEALTH_SCANNER),
)
THERMAL_LIGHT_INGREDIENTS = [(FLASHLIGHT_EYES, 1), (THERMAL_EYES, 1)]
MEDIC_FABRICATORS = ["medicalfabricator", "descendantfabricator"]
MEDIC_TIME = 20.0
MEDIC_SKILLS = [("medical", 40.0)]
MEDIC_INGREDIENTS = [(HEALTH_SCANNER, 1), ("fpgacircuit", 1), ("plastic", 2)]
MEDIC_DECONSTRUCT = [("fpgacircuit", 1), ("plastic", 1)]
MEDIC_PRICE_EXTRA = 100
# The root attributes every new item keeps from the item it was copied from, unless
# pinned (names case-insensitive; tags and category compared as lists, scale as a
# number).
ROOT_ATTRIBUTES = (
    "tags", "scale", "category", "cargocontaineridentifier", "impactsoundtag"
)
LIST_ATTRIBUTES = ("tags", "category")
NUMBER_ATTRIBUTES = ("scale",)
# What each eye copies its root attributes and Deconstruct time from.
THERMAL_LIGHT_ROOT = FLASHLIGHT_EYES
THERMAL_LIGHT_DECONSTRUCT_TIME = THERMAL_EYES
MEDIC_ROOT_SOURCE = THERMAL_EYES
MEDIC_DECONSTRUCT_TIME = THERMAL_EYES
# The medic eyes' root attributes that differ from the thermal eyes' on purpose.
MEDIC_ROOT = {"tags": "smallitem,tool,prosthetic", "category": "Equipment,Medical"}
# Playbook section 4: what deconstructing gives back is worth at most this share of the
# item's own price.
DECONSTRUCT_SHARE = 0.9
# PreferredContainer attributes that make an item spawn as loot (ItemPrefab.cs:420-452).
LOOT_ATTRIBUTES = ("spawnprobability", "amount", "minamount", "maxamount")
# Every tint in the package (the medic arms, the Diver's Arm and the new items): no two
# items share one.
PACKAGE_TINTS = {
    "medicarmprosthetic": "185,225,195,255",
    "medicarmprosthetic_advanced": "195,205,240,255",
    "diverarmprosthetic": "165,215,205,255",
    THERMAL_LIGHT_ID: "255,210,160,255",
    MEDIC_ID: "175,230,190,255",
    "scooterleg_descendant": "225,205,170,255",
}
UNTINTED = "255,255,255,255"

# (mod-relative file name, element, is an <Override>) by lower-case identifier.
Defined = Mapping[str, tuple[str, ET.Element, bool]]


@dataclass(frozen=True)
class Recipe:
    """What a Fabricate must say: fabricators, time, skills and ingredients."""

    fabricators: list[str]
    time: float | None
    skills: list[tuple[str, float]]
    ingredients: list[tuple[str, int]]


def comparable(element: ET.Element) -> ET.Element:
    """Return a copy with every DLC path written one way, for comparisons.

    The mod's ``%ModDir:<DLC>%/`` paths become ``%ModDir%/`` (as the DLC writes them),
    and the DLC's bare texture names become paths in the DLC item folder.
    """
    out = copy.deepcopy(element)
    undo_paths(out)
    for node in out.iter():
        for key, value in node.attrib.items():
            if key.lower() == "texture" and "/" not in value and "\\" not in value:
                node.set(key, DLC_ITEM_FOLDER + value)
    return out


def check_copied_parts(
    item: ET.Element,
    parts: Sequence[tuple[str, str]],
    index: GameIndex,
    label: str,
) -> Iterator[str]:
    """Yield a problem for each part that is not the installed source item's.

    Args:
        item: The mod's item as written.
        parts: (element name, source identifier) pairs; each must occur once in both.
        index: The game index.
        label: How to name the item in messages.
    """
    mine = comparable(item)
    for part, source in parts:
        installed = index.items.get(source)
        if installed is None:
            yield f"{label}: the installed game has no {source} to copy <{part}> from"
            continue
        ours, theirs = children(mine, part), children(comparable(installed), part)
        if len(ours) != 1 or len(theirs) != 1:
            yield f"{label}: <{part}> count {len(ours)} vs {source}'s {len(theirs)}"
            continue
        difference = diff_elements(ours[0], theirs[0])
        if difference is not None:
            yield f"{label}: <{part}> differs from {source}'s: {difference}"


def root_value(name: str, value: str | None) -> object:
    """Return a root attribute's value in the form it is compared in."""
    if name in LIST_ATTRIBUTES:
        return split_list(value)
    if name in NUMBER_ATTRIBUTES:
        return parse_float(value)
    return value


def check_root(
    item: ET.Element,
    source: ET.Element | None,
    source_id: str,
    label: str,
    pinned: Mapping[str, str] | None = None,
) -> Iterator[str]:
    """Yield a problem for each root attribute that is not its source's or its pin.

    Args:
        item: The mod's item.
        source: The installed item it was copied from (merged onto its base), or None.
        source_id: The source's identifier, for messages.
        label: How to name the item in messages.
        pinned: The attributes that differ from the source's on purpose, by lower-case
            name.
    """
    pins = pinned or {}
    if source is None and set(ROOT_ATTRIBUTES) - set(pins):
        yield f"{label}: the installed game has no {source_id} to compare the root with"
        return
    for name in ROOT_ATTRIBUTES:
        mine = attr(item, name)
        if name in pins:
            want, whose = pins[name], "pinned"
        else:
            want = attr(source, name) if source is not None else None
            whose = source_id
        if root_value(name, mine) != root_value(name, want):
            yield f"{label}: {name} is {mine!r}, want {want!r} ({whose})"


def deconstruct_times(item: ET.Element) -> list[float | None]:
    """Return the ``time`` of each Deconstruct of an item."""
    return [parse_float(attr(d, "time")) for d in children(item, "Deconstruct")]


def check_deconstruct_time(
    item: ET.Element, source: ET.Element | None, source_id: str, label: str
) -> Iterator[str]:
    """Yield a problem unless the item's Deconstruct times equal the source item's."""
    if source is None:
        yield f"{label}: the installed game has no {source_id} to compare the time with"
        return
    mine, want = deconstruct_times(item), deconstruct_times(source)
    if mine != want:
        yield f"{label}: Deconstruct time is {mine}, want {source_id}'s {want}"


def check_slots(item: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem unless every Wearable and Holdable takes the eye slot only."""
    for name in ("Wearable", "Holdable"):
        for component in children(item, name):
            slots = split_list(attr(component, "slots"))
            if slots != EYE_SLOTS:
                yield f"{label}: <{name}> slots are {slots}, want {EYE_SLOTS}"


def check_new_item(item: ET.Element, label: str) -> Iterator[str]:
    """Yield the loot, tint and variant problems every new item of this kind shares."""
    if attr(item, "variantof") is not None:
        yield f"{label}: is a variant; it is written as a full item"
    for container in children(item, "PreferredContainer"):
        found = [name for name in LOOT_ATTRIBUTES if attr(container, name) is not None]
        if found:
            yield f"{label}: a PreferredContainer sets {found}, so it spawns as loot"
    identifier = (attr(item, "identifier") or "").lower()
    tint = [attr(item, name) for name in TINT_ATTRIBUTES]
    others = {t for i, t in PACKAGE_TINTS.items() if i != identifier}
    if None in tint or tint[0] != tint[1] or tint[0] in (UNTINTED, *others):
        yield (
            f"{label}: InventoryIconColor, SpriteColor are {tint}; want both set, "
            "equal, not white and no other item's, so it tells apart"
        )
    elif tint[0] != PACKAGE_TINTS.get(identifier):
        yield f"{label}: tint {tint[0]} is not the one PACKAGE_TINTS records"


def check_price(item: ET.Element, want: int | None, label: str) -> Iterator[str]:
    """Yield a problem unless the item has one unsold Price with base price ``want``."""
    prices = children(item, "Price")
    if want is None:
        yield f"{label}: cannot read the base prices its price is summed from"
    elif len(prices) != 1 or base_price(item) != want:
        yield (
            f"{label}: want one Price with baseprice {want}, found {len(prices)} "
            f"Price(s), baseprice {base_price(item)}"
        )
    stores = sorted(set(store_ids(item)))
    if stores or any(children(price, "Price") for price in prices):
        yield f"{label}: has a store Price entry {stores}; no store may sell it"
    if any((attr(price, "sold") or "").strip().lower() != "false" for price in prices):
        yield f'{label}: its Price needs sold="false"'


def skills_of(recipe: ET.Element) -> list[tuple[str, float]]:
    """Return (lower-case skill, level) for each RequiredSkill of a Fabricate."""
    return [
        ((attr(s, "identifier") or "").lower(), parse_float(attr(s, "level")) or 0.0)
        for s in children(recipe, "RequiredSkill")
    ]


def check_recipe(
    item: ET.Element, want: Recipe, index: GameIndex, label: str
) -> Iterator[str]:
    """Yield a problem where the item's one Fabricate is not ``want``.

    The fabricators and ingredients must be items of the installed game, the
    ingredients named by identifier (a tag could let another item in), and there is no
    ``requiresrecipe`` (nothing would unlock this item's recipe).
    """
    recipes = children(item, "Fabricate")
    if len(recipes) != 1:
        yield f"{label}: want one Fabricate, found {len(recipes)}"
        return
    recipe = recipes[0]
    fabricators = split_list(attr(recipe, "suitablefabricators"))
    if fabricators != want.fabricators:
        yield f"{label}: suitablefabricators is {fabricators}, want {want.fabricators}"
    for fabricator in fabricators:
        if fabricator not in index.items:
            yield f"{label}: fabricator {fabricator} is not an item of the game"
    if is_true(attr(recipe, "requiresrecipe")):
        yield f"{label}: requiresrecipe is true; nothing unlocks this item's recipe"
    time = parse_float(attr(recipe, "requiredtime"))
    if time != want.time:
        yield f"{label}: requiredtime is {time}, want {want.time}"
    skills = skills_of(recipe)
    if skills != want.skills:
        yield f"{label}: RequiredSkills are {skills}, want {want.skills}"
    for ref in children(recipe, "RequiredItem"):
        if attr(ref, "tag") is not None or not attr(ref, "identifier"):
            yield f"{label}: a RequiredItem is not named by identifier alone"
    found = recipe_entries(recipe, "RequiredItem", ("count", "amount"))
    if found != want.ingredients:
        yield f"{label}: Fabricate takes {found}, want {want.ingredients}"
    for identifier, _ in found:
        if identifier not in index.items:
            yield f"{label}: ingredient {identifier} is not an item of the game"


def worth(entries: Sequence[tuple[str, int]], index: GameIndex) -> int:
    """Return the summed base price of (identifier, amount) entries (unknown: 0)."""
    return sum((base_price(index.items.get(i)) or 0) * n for i, n in entries)


def check_deconstruct(
    item: ET.Element,
    want: Sequence[tuple[str, int]],
    ingredients: Sequence[tuple[str, int]],
    index: GameIndex,
    label: str,
) -> Iterator[str]:
    """Yield a problem unless one Deconstruct gives ``want``, worth no more than spent.

    Args:
        item: The mod's item.
        want: The (identifier, amount) outputs it must give, in order.
        ingredients: Its Fabricate ingredients, whose base prices bound the outputs'.
        index: The game index.
        label: How to name the item in messages.
    """
    outputs = [
        recipe_entries(d, "Item", ("amount",)) for d in children(item, "Deconstruct")
    ]
    if outputs != [list(want)]:
        yield (
            f"{label}: Deconstruct gives {outputs}, want one Deconstruct giving "
            f"{list(want)}"
        )
    value = sum(worth(o, index) for o in outputs)
    spent = worth(ingredients, index)
    own = base_price(item)
    if value > spent:
        yield (
            f"{label}: deconstructing gives {value} worth, more than the {spent} put "
            "in"
        )
    if own is None or value > own * DECONSTRUCT_SHARE:
        yield (
            f"{label}: deconstructing gives {value} worth, more than "
            f"{DECONSTRUCT_SHARE:.0%} of its price {own}"
        )


def check_thermal_light(
    item: ET.Element, index: GameIndex, label: str
) -> Iterator[str]:
    """Yield the Ocular Thermal Illuminators' problems (see the module docstring)."""
    yield from check_new_item(item, label)
    yield from check_slots(item, label)
    yield from check_copied_parts(item, THERMAL_LIGHT_PARTS, index, label)
    wearables = children(item, "Wearable")
    if not any(is_true(attr(w, "allowusewhenworn")) for w in wearables):
        yield f'{label}: the Wearable needs AllowUseWhenWorn="true" (beam used worn)'
    flashlight = index.items.get(FLASHLIGHT_EYES)
    thermal = index.items.get(THERMAL_EYES)
    if flashlight is None or thermal is None:
        yield f"{label}: the installed game lacks {FLASHLIGHT_EYES} or {THERMAL_EYES}"
        return
    yield from check_root(
        item, index.items.get(THERMAL_LIGHT_ROOT), THERMAL_LIGHT_ROOT, label
    )
    yield from check_deconstruct_time(
        item,
        index.items.get(THERMAL_LIGHT_DECONSTRUCT_TIME),
        THERMAL_LIGHT_DECONSTRUCT_TIME,
        label,
    )
    prices = [base_price(flashlight), base_price(thermal)]
    total = None if None in prices else sum(p for p in prices if p is not None)
    yield from check_price(item, total, label)
    source = children(flashlight, "Fabricate")
    if len(source) != 1:
        yield f"{label}: cannot read {FLASHLIGHT_EYES}' one Fabricate"
    else:
        want = Recipe(
            split_list(attr(source[0], "suitablefabricators")),
            parse_float(attr(source[0], "requiredtime")),
            skills_of(source[0]),
            THERMAL_LIGHT_INGREDIENTS,
        )
        yield from check_recipe(item, want, index, label)
    outputs = [
        entry
        for eye in (flashlight, thermal)
        for d in children(eye, "Deconstruct")
        for entry in recipe_entries(d, "Item", ("amount",))
    ]
    yield from check_deconstruct(
        item, outputs, THERMAL_LIGHT_INGREDIENTS, index, label
    )


def check_medic(item: ET.Element, index: GameIndex, label: str) -> Iterator[str]:
    """Yield the Ocular Medical Scanners' problems (see the module docstring)."""
    yield from check_new_item(item, label)
    yield from check_slots(item, label)
    yield from check_copied_parts(item, MEDIC_PARTS, index, label)
    if any(is_true(attr(w, "allowusewhenworn")) for w in children(item, "Wearable")):
        yield f"{label}: the Wearable has AllowUseWhenWorn; it has nothing to use"
    if children(item, "Holdable"):
        yield f"{label}: has a Holdable; the medic eyes hold no light"
    for component in item:
        if component.tag.lower() == "wearable":
            continue
        if any(n.tag.lower() == "lightcomponent" for n in component.iter()):
            yield (
                f"{label}: <{component.tag}> has a LightComponent; no light but the "
                "face glow"
            )
    for hud in children(item, "StatusHUD"):
        if is_true(attr(hud, "thermalgoggles")):
            yield f"{label}: its StatusHUD has thermalgoggles; it shows health only"
    yield from check_root(
        item, index.items.get(MEDIC_ROOT_SOURCE), MEDIC_ROOT_SOURCE, label, MEDIC_ROOT
    )
    yield from check_deconstruct_time(
        item, index.items.get(MEDIC_DECONSTRUCT_TIME), MEDIC_DECONSTRUCT_TIME, label
    )
    scanner = index.items.get(HEALTH_SCANNER)
    price = base_price(scanner)
    yield from check_price(
        item, None if price is None else price + MEDIC_PRICE_EXTRA, label
    )
    want = Recipe(MEDIC_FABRICATORS, MEDIC_TIME, MEDIC_SKILLS, MEDIC_INGREDIENTS)
    yield from check_recipe(item, want, index, label)
    yield from check_deconstruct(
        item, MEDIC_DECONSTRUCT, MEDIC_INGREDIENTS, index, label
    )


def check_part(
    defined: Defined,
    game_dir: Path,
    mod_dir: Path,
    index: GameIndex,
    mod_keys: set[str],
) -> Iterator[str]:
    """Yield the eye items' problems in the mod's registered item files.

    Args:
        defined: Every item the registered Item files define.
        game_dir: The Barotrauma install folder (paths are checked by check_items).
        mod_dir: The content package folder.
        index: The game index.
        mod_keys: The text keys the mod's Text files define (checked by check_items).
    """
    checks = ((THERMAL_LIGHT_ID, check_thermal_light), (MEDIC_ID, check_medic))
    for identifier, check in checks:
        if identifier in defined:
            source, item, _ = defined[identifier]
            yield from check(item, index, f"{source}: {identifier}")
