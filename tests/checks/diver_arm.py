"""The Diver's Arm checks: the arm, its harpoon gun, diving knife and handheld sonar.

On the shared engine, with the medic arms' arm and tool rules (``checks/medic_arm.py``);
the arm light (no light of its own, the shared flashlight as its last tool, the tools'
beams) is checked by ``checks/arm_light.py``:

* the arm (``diverarmprosthetic``) passes the medic arms' arm check (one ItemContainer
  whose ``spawnwithid`` is its four tools in mode order, the shared ``armflashlight``
  last, capacity 4, two Wearables with the forearm and one hand sprite per mode on
  their own hand), with the hand hidden in mode 1 (the harpoon gun, as on the DLC arm)
  and shown in modes 0, 2, 3 and 4; it has a plain SwappableProsthetic (no
  ``ForceMode``, which would lock it in one mode as the DLC arm is);
* it looks like the installed DLC Harpoon Gun Arm (``prostheticharpoongun``): its item
  Sprite, InventoryIcon and Body, and each Wearable's forearm sprite (attributes, its
  name, source rectangle and origin aside), equal the DLC arm's; its tint (both colours
  set, equal) is not a medic arm's;
* each forearm sprite is cut at the wrist: its source rectangle is ``FOREARM_RECT``
  and its origin ``FOREARM_ORIGIN`` on both sides, and the installed DLC forearm
  sprite is still the one the cut was made from (``DLC_FOREARM_RECT``, origin
  ``DLC_FOREARM_ORIGIN``);
* it is not loot (no PreferredContainer with a spawn probability or an amount) and no
  store sells it (one Price, ``sold="false"``, no store entry), its base price is the
  three ingredients' base prices summed and rounded down to 100, it is made at the
  regular ``fabricator`` without ``requiresrecipe`` or a skill from exactly one DLC
  Harpoon Gun Arm, one diving knife and one handheld sonar, each named by identifier
  (a tag could let a crude harpoon arm in), and it deconstructs into one DLC Harpoon
  Gun Arm worth at most 90% of its own price;
* each tool, merged onto its parent, passes the medic arms' tool check (the Remove
  effect, one Body without a radius, one holdable-type component with slots exactly
  ``RightHand,LeftHand`` and its grip on the sprite, the parent's loot, price, recipe,
  deconstruct, quality and upgrade data cleared) and has an InventoryIcon (the tool
  wheel draws icons); ``diverarm_harpoongun`` is a variant of ``harpoongun``,
  ``diverarm_knife`` of ``divingknife`` and ``diverarm_sonar`` of ``handheldsonar``;
* the gun keeps a RangedWeapon with no skill requirement and a container that takes
  ``harpoonammo``, and its ClearAll, InventoryIcon, Sprite, RangedWeapon, Holdable (its
  beam aside) and ItemContainer equal the installed DLC arm's gun's
  (``prostheticharpoongun_harpoongun``);
* the knife keeps a MeleeWeapon with an Attack, a Body covering its sprite (a melee
  weapon hits only with its body), and the vanilla knife's scale, handle, hold angle and
  aim position (a MeleeWeapon's handle is in drawn pixels, so the two move together);
* the sonar keeps one Sonar drawn while equipped, a container that takes a
  ``mobilebattery``, no CustomInterface (it would take the arm's mode keys), and is
  not damaged by monsters (a broken sonar removes itself, and the arm spawns its tools
  once).

``check_sonar_on`` runs the sonar's tool rules on another mod's ``handheldsonar`` (a
variant inherits whichever definition is active), for Mining Sonar Plus.
"""

import copy
import xml.etree.ElementTree as ET
from collections.abc import Iterator, Mapping
from pathlib import Path

from checks.engine import (
    GameIndex,
    MergeError,
    attr,
    check_paths,
    children,
    diff_elements,
    is_true,
    merge_variant,
    parse_float,
    resolve_item,
    sprite_frame,
    split_list,
    store_ids,
)
from checks.medic_arm import (
    BODY_COVER_X,
    BODY_COVER_Y,
    PRICE_STEP,
    TINT_ATTRIBUTES,
    accepted,
    base_price,
    check_arm,
    check_tool,
    forearm_sprites,
    overlap,
    recipe_entries,
)
from checks.arm_light import strip_beams
from checks.utility_arm import undo_paths

ARM_ID = "diverarmprosthetic"
GUN_ID = "diverarm_harpoongun"
KNIFE_ID = "diverarm_knife"
SONAR_ID = "diverarm_sonar"
TOOLS = (GUN_ID, KNIFE_ID, SONAR_ID)
# The arm's tools in mode order: its own three, then the package's shared flashlight.
ARM_TOOLS = (*TOOLS, "armflashlight")
VARIANT_BASES = {
    GUN_ID: "harpoongun", KNIFE_ID: "divingknife", SONAR_ID: "handheldsonar"
}
# The DLC Harpoon Gun Arm (DLC Prosthetics.xml:605-636) and its gun (:637-660).
DLC_ARM_ID = "prostheticharpoongun"
DLC_GUN_ID = "prostheticharpoongun_harpoongun"
# The hand is hidden (the 1x1 sprite) only while the harpoon gun is out.
HIDDEN_HAND_MODES = (1,)
# What the arm copies from the DLC arm's look, compared element by element.
LOOK_PARTS = ("Sprite", "InventoryIcon", "Body")
# The worn forearm is the DLC forearm sprite cut at the wrist: its top 54 rows, so its
# rounded end no longer covers the hand, with the origin moved so the sprite's top sits
# where the DLC sprite's does (0.54 x 54 and 0.4 x 73 are both 29 rows from the top).
DLC_FOREARM_RECT = "321,99,21,73"
DLC_FOREARM_ORIGIN = "0.48,0.4"
FOREARM_RECT = "321,99,21,54"
FOREARM_ORIGIN = "0.48,0.54"
# The forearm sprite attributes the cut changes; the rest equal the DLC sprite's.
FOREARM_CUT = ("sourcerect", "origin")
# What the gun copies from the DLC arm's gun, compared element by element.
GUN_PARTS = (
    "ClearAll", "InventoryIcon", "Sprite", "RangedWeapon", "Holdable", "ItemContainer"
)
FABRICATOR = "fabricator"
INGREDIENTS = [(DLC_ARM_ID, 1), ("divingknife", 1), ("handheldsonar", 1)]
DECONSTRUCT = [(DLC_ARM_ID, 1)]
# Playbook section 4: what deconstructing gives back is worth at most this share of the
# item's own price.
DECONSTRUCT_SHARE = 0.9
# PreferredContainer attributes that make an item spawn as loot (ItemPrefab.cs:420-452).
LOOT_ATTRIBUTES = ("spawnprobability", "amount", "minamount", "maxamount")
SPEAR_TAG = "harpoonammo"
BATTERY_TAG = "mobilebattery"
# The knife is held like the vanilla diving knife: these MeleeWeapon values and the
# item's scale equal the installed knife's.
KNIFE_HOLD = ("handle1", "holdangle", "aimpos")
REQUIRED_IDS = (ARM_ID, *TOOLS)
OVERRIDE_IDS: tuple[str, ...] = ()

# (mod-relative file name, element, is an <Override>) by lower-case identifier.
Defined = Mapping[str, tuple[str, ET.Element, bool]]


def without_paths(element: ET.Element) -> ET.Element:
    """Return a copy with every DLC path written as the DLC file writes it."""
    out = copy.deepcopy(element)
    undo_paths(out)
    return out


def check_look(arm: ET.Element, dlc_arm: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem where the arm does not look like the installed DLC harpoon arm.

    Args:
        arm: The mod's ``diverarmprosthetic``.
        dlc_arm: The installed ``prostheticharpoongun``.
        label: How to name the arm in messages.
    """
    mine, theirs = without_paths(arm), without_paths(dlc_arm)
    for part in LOOK_PARTS:
        ours, dlc = children(mine, part), children(theirs, part)
        if len(ours) != 1 or len(dlc) != 1:
            yield f"{label}: <{part}> count {len(ours)} vs the DLC arm's {len(dlc)}"
            continue
        difference = diff_elements(ours[0], dlc[0])
        if difference is not None:
            yield f"{label}: <{part}> differs from {DLC_ARM_ID}'s: {difference}"
    dlc_forearms = {
        (attr(w, "limbtype") or "").lower(): forearm_sprites(w)
        for w in children(theirs, "Wearable")
    }
    for position, wearable in enumerate(children(mine, "Wearable")):
        limb = (attr(wearable, "limbtype") or "").lower()
        ours, dlc = forearm_sprites(wearable), dlc_forearms.get(limb, [])
        if len(ours) != 1 or len(dlc) != 1:
            yield (
                f"{label}: Wearable[{position}] cannot compare its forearm sprite with "
                f"{DLC_ARM_ID}'s on {limb}"
            )
            continue
        yield from check_wrist_cut(ours[0], dlc[0], f"{label}: Wearable[{position}]")
        # The DLC writes <sprite>; the game reads either (names are case-insensitive).
        a, b = (ET.Element("Sprite", s.attrib) for s in (ours[0], dlc[0]))
        for sprite in (a, b):
            for key in list(sprite.attrib):
                if key.lower() in ("name", *FOREARM_CUT):
                    del sprite.attrib[key]
        difference = diff_elements(a, b)
        if difference is not None:
            yield (
                f"{label}: Wearable[{position}] forearm sprite differs from "
                f"{DLC_ARM_ID}'s: {difference}"
            )


def rect_numbers(text: str | None) -> list[int] | None:
    """Return a ``sourcerect``'s four numbers, or None when it is not four integers."""
    parts = (text or "").split(",")
    try:
        numbers = [int(part.strip()) for part in parts]
    except ValueError:
        return None
    return numbers if len(numbers) == 4 else None


def check_wrist_cut(
    sprite: ET.Element, dlc_sprite: ET.Element, label: str
) -> Iterator[str]:
    """Yield a problem unless the forearm sprite is the DLC one cut at the wrist.

    Args:
        sprite: One of the arm's forearm sprites.
        dlc_sprite: The installed DLC arm's forearm sprite on the same limb.
        label: How to name the Wearable in messages.
    """
    rect, origin = attr(sprite, "sourcerect"), attr(sprite, "origin")
    if rect_numbers(rect) != rect_numbers(FOREARM_RECT) or (origin or "").replace(
        " ", ""
    ) != FOREARM_ORIGIN:
        yield (
            f"{label}: forearm sprite has sourcerect {rect}, origin {origin}; want "
            f"{FOREARM_RECT}, origin {FOREARM_ORIGIN} (the DLC forearm cut at the wrist)"
        )
    dlc_rect, dlc_origin = attr(dlc_sprite, "sourcerect"), attr(dlc_sprite, "origin")
    if rect_numbers(dlc_rect) != rect_numbers(DLC_FOREARM_RECT) or (
        dlc_origin or ""
    ).replace(" ", "") != DLC_FOREARM_ORIGIN:
        yield (
            f"{label}: {DLC_ARM_ID}'s forearm sprite is sourcerect {dlc_rect}, origin "
            f"{dlc_origin}; the cut was made from {DLC_FOREARM_RECT}, origin "
            f"{DLC_FOREARM_ORIGIN}"
        )


def check_arm_extras(arm: ET.Element, label: str) -> Iterator[str]:
    """Yield the arm's own problems: ForceMode, tint and loot."""
    for swappable in children(arm, "SwappableProsthetic"):
        mode = attr(swappable, "forcemode")
        if mode is not None:
            yield (
                f'{label}: SwappableProsthetic ForceMode="{mode}" locks the arm in one '
                "mode; the Diver's Arm has a hand"
            )
    tint = [attr(arm, name) for name in TINT_ATTRIBUTES]
    medic = {"185,225,195,255", "195,205,240,255"}
    if None in tint or tint[0] != tint[1] or tint[0] in medic:
        yield (
            f"{label}: InventoryIconColor, SpriteColor are {tint}; want both set, "
            "equal, and not a medic arm's, so the arms tell apart"
        )
    for container in children(arm, "PreferredContainer"):
        found = [name for name in LOOT_ATTRIBUTES if attr(container, name) is not None]
        if found:
            yield f"{label}: a PreferredContainer sets {found}, so it spawns as loot"


def check_recipe(arm: ET.Element, index: GameIndex, label: str) -> Iterator[str]:
    """Yield the price, store, recipe and deconstruct problems (see the docstring)."""
    prices = children(arm, "Price")
    parts = [base_price(index.items.get(i)) for i, _ in INGREDIENTS]
    mine = base_price(arm)
    if None in parts:
        yield f"{label}: cannot read the base prices of {[i for i, _ in INGREDIENTS]}"
    else:
        want = sum(p for p in parts if p is not None) // PRICE_STEP * PRICE_STEP
        if len(prices) != 1 or mine != want:
            yield (
                f"{label}: want one Price with baseprice {want} (the ingredients' "
                f"{parts} summed, rounded down to {PRICE_STEP}), found {len(prices)} "
                f"Price(s), baseprice {mine}"
            )
    stores = sorted(set(store_ids(arm)))
    if stores or any(children(price, "Price") for price in prices):
        yield f"{label}: has a store Price entry {stores}; no store may sell it"
    if any((attr(price, "sold") or "").strip().lower() != "false" for price in prices):
        yield f'{label}: its Price needs sold="false"'
    recipes = children(arm, "Fabricate")
    if len(recipes) != 1:
        yield f"{label}: want one Fabricate, found {len(recipes)}"
    else:
        recipe = recipes[0]
        fabricators = split_list(attr(recipe, "suitablefabricators"))
        if fabricators != [FABRICATOR]:
            yield (
                f"{label}: suitablefabricators is {fabricators}, want "
                f"[{FABRICATOR!r}]"
            )
        if is_true(attr(recipe, "requiresrecipe")):
            yield (
                f"{label}: requiresrecipe is true; the Harpoon Gun Arm it takes is "
                "the unlock"
            )
        if children(recipe, "RequiredSkill"):
            yield f"{label}: has a RequiredSkill; the DLC harpoon arm's recipe has none"
        for ref in children(recipe, "RequiredItem"):
            if attr(ref, "tag") is not None or not attr(ref, "identifier"):
                # A RequiredItem by identifier matches that identifier only
                # (ItemPrefab.cs:167-170); a tag would let a crude harpoon arm in.
                yield f"{label}: a RequiredItem is not named by identifier alone"
        found = recipe_entries(recipe, "RequiredItem", ("count", "amount"))
        if found != INGREDIENTS:
            yield f"{label}: Fabricate takes {found}, want {INGREDIENTS}"
    outputs = [
        recipe_entries(d, "Item", ("amount",)) for d in children(arm, "Deconstruct")
    ]
    if outputs != [DECONSTRUCT]:
        yield (
            f"{label}: Deconstruct gives {outputs}, want one Deconstruct giving "
            f"{DECONSTRUCT} (the knife and sonar are not returned)"
        )
    value = sum(
        (base_price(index.items.get(i)) or 0) * n for o in outputs for i, n in o
    )
    if mine is None or value > mine * DECONSTRUCT_SHARE:
        yield (
            f"{label}: deconstructing gives {value} worth, more than "
            f"{DECONSTRUCT_SHARE:.0%} of its price {mine}"
        )


def check_icon(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem unless the tool has one InventoryIcon with a texture and area."""
    icons = children(merged, "InventoryIcon")
    if len(icons) != 1 or not attr(icons[0], "texture") or not (
        attr(icons[0], "sourcerect") or attr(icons[0], "sheetindex")
    ):
        yield (
            f"{label}: want one InventoryIcon with a texture and a source rectangle "
            "(the hand slot and the tool wheel draw it)"
        )


def check_gun(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield problems unless the merged gun can be loaded with spears and fired."""
    weapons = children(merged, "RangedWeapon")
    if len(weapons) != 1:
        yield f"{label}: want one RangedWeapon, found {len(weapons)}"
    elif children(weapons[0], "RequiredSkill"):
        yield (
            f"{label}: the RangedWeapon keeps a RequiredSkill; the DLC arm's gun "
            "clears it (an empty <RequiredSkill/>)"
        )
    if not any(SPEAR_TAG in accepted(c) for c in children(merged, "ItemContainer")):
        yield f"{label}: no ItemContainer whose Containable accepts {SPEAR_TAG}"


def check_gun_matches_dlc(
    gun: ET.Element, dlc_gun: ET.Element, label: str
) -> Iterator[str]:
    """Yield a problem where the gun's copied parts differ from the DLC arm's gun's.

    Args:
        gun: The mod's ``diverarm_harpoongun`` as written (not merged).
        dlc_gun: The installed ``prostheticharpoongun_harpoongun`` as written.
        label: How to name the gun in messages.
    """
    bases = [(attr(g, "variantof") or "").lower() for g in (gun, dlc_gun)]
    if bases[0] != bases[1]:
        yield f"{label}: its variantof is not {DLC_GUN_ID}'s"
    mine, theirs = without_paths(strip_beams(gun)), without_paths(dlc_gun)
    for part in GUN_PARTS:
        ours, dlc = children(mine, part), children(theirs, part)
        if len(ours) != 1 or len(dlc) != 1:
            yield f"{label}: <{part}> count {len(ours)} vs {DLC_GUN_ID}'s {len(dlc)}"
            continue
        difference = diff_elements(ours[0], dlc[0])
        if difference is not None:
            yield f"{label}: <{part}> differs from {DLC_GUN_ID}'s: {difference}"


def check_knife(merged: ET.Element, knife: ET.Element, label: str) -> Iterator[str]:
    """Yield problems unless the merged knife hits and is held like the vanilla knife.

    Args:
        merged: ``diverarm_knife`` merged onto its parent.
        knife: The installed ``divingknife``.
        label: How to name the knife in messages.
    """
    weapons = children(merged, "MeleeWeapon")
    if len(weapons) != 1 or not children(weapons[0], "Attack"):
        yield f"{label}: want one MeleeWeapon with an Attack"
        return
    frame = sprite_frame(merged)
    bodies = children(merged, "Body")
    if frame is None or len(bodies) != 1:
        yield f"{label}: cannot read the knife's sprite and one Body to compare them"
    else:
        width, height, origin_x, origin_y = frame
        body_w = parse_float(attr(bodies[0], "width")) or 0.0
        body_h = parse_float(attr(bodies[0], "height")) or 0.0
        cover_x = overlap(origin_x - body_w / 2, origin_x + body_w / 2, width)
        cover_y = overlap(origin_y - body_h / 2, origin_y + body_h / 2, height)
        if cover_x < BODY_COVER_X or cover_y < BODY_COVER_Y:
            yield (
                f"{label}: the Body {body_w:g}x{body_h:g} covers {cover_x:.0%} of the "
                f"blade's length and {cover_y:.0%} of its height, want at least "
                f"{BODY_COVER_X:.0%} and {BODY_COVER_Y:.0%} (a melee weapon hits only "
                "with its body, MeleeWeapon.cs:140-144)"
            )
    vanilla = children(knife, "MeleeWeapon")
    if len(vanilla) != 1:
        yield f"{label}: cannot read the installed divingknife's MeleeWeapon"
        return
    if attr(merged, "scale") != attr(knife, "scale"):
        yield (
            f"{label}: scale is {attr(merged, 'scale')}, the vanilla knife's is "
            f"{attr(knife, 'scale')} (a MeleeWeapon's handle is in drawn pixels, so a "
            "new scale moves the grip)"
        )
    for name in KNIFE_HOLD:
        if attr(weapons[0], name) != attr(vanilla[0], name):
            yield (
                f"{label}: MeleeWeapon {name} is {attr(weapons[0], name)}, the vanilla "
                f"knife's is {attr(vanilla[0], name)}"
            )


def check_sonar(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield problems unless the merged sonar shows, pings and takes a battery."""
    sonars = children(merged, "Sonar")
    if len(sonars) != 1:
        yield f"{label}: want one Sonar, found {len(sonars)}"
    elif not is_true(attr(sonars[0], "drawhudwhenequipped")):
        yield f'{label}: the Sonar needs drawhudwhenequipped="true"'
    if not any(BATTERY_TAG in accepted(c) for c in children(merged, "ItemContainer")):
        yield f"{label}: no ItemContainer whose Containable accepts {BATTERY_TAG}"
    if children(merged, "CustomInterface"):
        yield (
            f"{label}: has a CustomInterface, which could take the arm's mode keys "
            "(client SwappableProsthetic.cs:78-86)"
        )
    if (attr(merged, "damagedbymonsters") or "").strip().lower() != "false":
        yield (
            f'{label}: needs damagedbymonsters="false": a broken sonar removes itself '
            "and the arm spawns its tools once"
        )


def check_sonar_on(item: ET.Element, base: ET.Element, label: str) -> Iterator[str]:
    """Yield the sonar's tool problems when merged onto ``base`` (another mod's sonar).

    Args:
        item: The mod's ``diverarm_sonar`` as written.
        base: A ``handheldsonar`` definition (vanilla, or another mod's override).
        label: How to name the merged sonar in messages.
    """
    try:
        merged = merge_variant(base, item)
    except MergeError as err:
        yield f"{label}: cannot reproduce the merge: {err}"
        return
    yield from check_tool(merged, label)
    yield from check_icon(merged, label)
    yield from check_sonar(merged, label)


def check_part(
    defined: Defined,
    game_dir: Path,
    mod_dir: Path,
    index: GameIndex,
    mod_keys: set[str],
) -> Iterator[str]:
    """Yield the Diver's Arm's problems in the mod's registered item files.

    Args:
        defined: Every item the registered Item files define.
        game_dir: The Barotrauma install folder.
        mod_dir: The content package folder.
        index: The game index.
        mod_keys: The text keys the mod's Text files define.
    """
    if ARM_ID in defined:
        source, arm, _ = defined[ARM_ID]
        label = f"{source}: {ARM_ID}"
        yield from check_arm(arm, label, ARM_TOOLS, HIDDEN_HAND_MODES)
        yield from check_arm_extras(arm, label)
        dlc_arm = index.items.get(DLC_ARM_ID)
        if dlc_arm is None:
            yield f"{label}: the installed game has no {DLC_ARM_ID} to look like"
        else:
            yield from check_look(arm, dlc_arm, label)
        yield from check_recipe(arm, index, label)

    for tool in TOOLS:
        if tool not in defined:
            continue
        source, item, _ = defined[tool]
        variant_of = (attr(item, "variantof") or "").lower()
        if variant_of != VARIANT_BASES[tool]:
            yield (
                f"{source}: {tool}: variantof is {variant_of or 'missing'}, "
                f"want {VARIANT_BASES[tool]}"
            )
            continue
        label = f"{source}: {tool} (merged onto {variant_of})"
        try:
            base = resolve_item(variant_of, index.items)
            if base is None:
                continue
            merged = merge_variant(base, item)
        except MergeError as err:
            yield f"{label}: cannot reproduce the merge: {err}"
            continue
        yield from check_tool(merged, label)
        yield from check_icon(merged, label)
        if tool == GUN_ID:
            yield from check_gun(merged, label)
            dlc_gun = index.items.get(DLC_GUN_ID)
            if dlc_gun is None:
                yield f"{label}: the installed game has no {DLC_GUN_ID} to compare with"
            else:
                yield from check_gun_matches_dlc(item, dlc_gun, f"{source}: {tool}")
        elif tool == KNIFE_ID:
            yield from check_knife(merged, base, label)
        else:
            yield from check_sonar(merged, label)
        yield from check_paths(merged, source, game_dir, mod_dir, index)
