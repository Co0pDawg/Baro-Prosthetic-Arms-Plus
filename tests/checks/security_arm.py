"""The Security Arm checks: the arm, its weapon mount and its stun baton.

On the shared engine, with the medic arms' tool rules (``checks/medic_arm.py``); the
arm light (no light of its own, the shared flashlight as its last built-in tool, the
baton's glow) is checked by ``checks/arm_light.py``:

* the arm (``securityarmprosthetic``) has two Wearables (left forearm, then right),
  each going on its side's prosthetic slot, with the forearm sprite and exactly one
  hand sprite for each mode 0..3 (bare hand, stun baton, flashlight, the mounted
  weapon), each on that Wearable's own hand, conditional on the SwappableProsthetic
  and a copy of the mode 0 hand (the hand shows and holds the tool); one plain
  SwappableProsthetic (no ``ForceMode``);
* it looks like the installed DLC arm blade (``armbladeprosthetic``) as the Medic Arm
  does: its item Sprite, InventoryIcon and Body, each forearm sprite and the mode 0
  hand sprite (names and the mode aside) equal the DLC arm's, and equal the Medic
  Arm's; its tint is ``TINT`` on both colours;
* its one ItemContainer: ``spawnwithid`` is the two built-in tools in mode order
  (``securityarm_stunbaton``, then the shared ``armflashlight``), capacity 2, whose
  one Containable takes exactly those two tools by identifier with
  ``allowvariants="false"``; then exactly one SubContainer of capacity 1 (stack 1),
  the mount, whose one Containable takes exactly ``MOUNT_IDS`` by identifier with
  ``allowvariants="false"`` (a variant such as the arm blade's blade is refused,
  RelatedItem.cs:172-194); the container is unreachable without LuaCs
  (``drawinventory`` and ``allowdraganddrop`` false), refuses swaps, spawns its tools
  once and removes its contents on deconstruct, as every arm of the package; no
  ``locked`` (not read, and Lua opens the container);
* the mount's list: each identifier is an installed item (game or DLC) whose merged
  definition has exactly one holdable-type component, a Holdable or MeleeWeapon (not
  a Throwable), whose slots name a single hand (``RightHand`` and ``LeftHand`` as
  separate entries, no ``RightHand+LeftHand`` entry, so it is one-handed), not a hand
  locker (handcuffs) and not a stun baton (the arm has one); no installed item uses a
  listed identifier as a tag (a Containable's ``items`` also matches tags);
* it is not loot (no PreferredContainer with a spawn probability or an amount), no
  store sells it (one Price, ``sold="false"``, no store entry) and its base price is
  the Medic Arm's plus the installed stun baton's; it is made at the Medic Arm's
  fabricator in the Medic Arm's time without ``requiresrecipe``, with one
  RequiredSkill (weapons 50), from exactly ``INGREDIENTS`` by identifier; it
  deconstructs into exactly ``DECONSTRUCT`` in the Medic Arm's time;
* its texts: name and description of the arm and the baton, the wheel's names of
  modes 1 and 2, and none for mode 3 (the frozen wheel then shows the weapon's own
  name, Lua/armwheel.lua: ``text(...) or tostring(tool.Name)``);
* the baton, merged onto the installed ``stunbaton``, is a variant of it, hidden in
  menus, passes the medic arms' tool check (the Remove effect, one Body without a
  radius, one MeleeWeapon with slots exactly ``RightHand,LeftHand`` and its grip on
  the sprite, the parent's loot, price, recipe, deconstruct and upgrade data cleared;
  its quality stats are ``checks/quality.py``'s), keeps the vanilla baton's battery ItemContainer unchanged and its
  MeleeWeapon's Attack and effects unchanged (its glow aside), and has an
  InventoryIcon.
"""

import copy
import xml.etree.ElementTree as ET
from collections.abc import Iterator, Mapping
from pathlib import Path

from checks.arm_light import strip_beams
from checks.quality import check_quality
from checks.diver_arm import LOOT_ATTRIBUTES, check_icon, without_paths
from checks.engine import (
    HOLDABLE_TYPES,
    GameIndex,
    MergeError,
    attr,
    check_paths,
    children,
    diff_elements,
    is_true,
    merge_variant,
    mode_conditional,
    parse_ints,
    resolve_item,
    set_attr,
    sprite_mode,
    split_list,
    store_ids,
)
from checks.medic_arm import (
    ARM_ID as MEDIC_ARM_ID,
    TINT_ATTRIBUTES,
    WEARABLE_LIMBS,
    WEARABLE_PROSTHETIC,
    base_price,
    check_tool,
    forearm_sprites,
    recipe_entries,
)

ARM_ID = "securityarmprosthetic"
BATON_ID = "securityarm_stunbaton"
VANILLA_BATON = "stunbaton"
# The built-in tools in mode order: the baton, then the package's shared flashlight.
TOOLS = (BATON_ID, "armflashlight")
# Modes 0..3: the bare hand, the two built-in tools, the mounted weapon.
MODES = tuple(range(len(TOOLS) + 2))
# The one-handed weapons the mount takes, by identifier.
MOUNT_IDS = (
    "revolver",
    "stungun",
    "machinepistol",
    "alienpistol",
    "glooplobber",
    "divingknife",
    "divingknifeunique",
    "ceremonialsword",
)
TINT = "235,195,190,255"
DLC_ARM_ID = "armbladeprosthetic"
# What the arm copies from the DLC arm blade's look, compared element by element.
LOOK_PARTS = ("Sprite", "InventoryIcon", "Body")
# The DLC arm blade's shown hand, which every mode's hand sprite copies.
DLC_HAND = "armblade hand extended"
HIDE_RECT = [0, 0, 1, 1]
INGREDIENTS = [("titaniumaluminiumalloy", 3), ("steel", 2), (VANILLA_BATON, 1)]
DECONSTRUCT = [("titaniumaluminiumalloy", 2), ("steel", 1)]
SKILLS = [("weapons", "50")]
# ItemContainer attributes every arm of the package sets this way.
CONTAINER_FLAGS = {
    "drawinventory": "false",
    "allowdraganddrop": "false",
    "allowswappingcontaineditems": "false",
    "removecontaineditemsondeconstruct": "true",
    "spawnwithidonce": "true",
    "maxstacksize": "1",
}
TAGS = ["smallitem", "prosthetic", "multimodeprosthetic"]
# Tags that make an item a restraint: worn in the wearer's own hands it cuffs them.
HAND_LOCKER_TAG = "handlocker"
REQUIRED_IDS = (ARM_ID, BATON_ID)
OVERRIDE_IDS: tuple[str, ...] = ()

# (mod-relative file name, element, is an <Override>) by lower-case identifier.
Defined = Mapping[str, tuple[str, ET.Element, bool]]


def without_name(sprite: ET.Element, mode: int | None = None) -> ET.Element:
    """Return a copy of a sprite without its name, its Conditional mode at ``mode``."""
    out = copy.deepcopy(sprite)
    out.tag = "Sprite"
    for key in [k for k in out.attrib if k.lower() == "name"]:
        del out.attrib[key]
    if mode is not None:
        for conditional in children(out, "Conditional"):
            set_attr(conditional, "mode", str(mode))
    return out


def hand_sprites(wearable: ET.Element) -> dict[int, list[ET.Element]]:
    """Return a Wearable's mode sprites by mode."""
    out: dict[int, list[ET.Element]] = {}
    for sprite in children(wearable, "Sprite"):
        mode = sprite_mode(sprite)
        if mode is not None:
            out.setdefault(mode, []).append(sprite)
    return out


def check_wearables(arm: ET.Element, label: str) -> Iterator[str]:
    """Yield the Wearable problems: limbs, slots, forearm, one hand sprite per mode."""
    wearables = children(arm, "Wearable")
    limbs = [(attr(w, "limbtype") or "").lower() for w in wearables]
    if tuple(limbs) != WEARABLE_LIMBS:
        yield f"{label}: Wearable limbtypes are {limbs}, want {list(WEARABLE_LIMBS)}"
        return
    for position, (wearable, limb) in enumerate(zip(wearables, limbs)):
        replaces, slot = WEARABLE_PROSTHETIC[limb]
        if split_list(attr(wearable, "prostheticslimbtypes")) != replaces:
            yield (
                f"{label}: Wearable[{position}] prostheticslimbtypes are not {replaces}"
            )
        if slot not in split_list(attr(wearable, "slots")):
            yield f"{label}: Wearable[{position}] slots lack {slot}"
        if len(forearm_sprites(wearable)) != 1:
            yield (
                f"{label}: Wearable[{position}] wants one forearm sprite without a mode"
            )
        hand = limb.replace("forearm", "hand")
        by_mode = hand_sprites(wearable)
        one_each = all(len(s) == 1 for s in by_mode.values())
        if sorted(by_mode) != list(MODES) or not one_each:
            counts = {mode: len(found) for mode, found in sorted(by_mode.items())}
            yield (
                f"{label}: Wearable[{position}] hand sprites by mode {counts}, "
                f"want one for each mode {list(MODES)} "
                "(bare hand, baton, flashlight, weapon)"
            )
            continue
        base = by_mode[0][0]
        for mode in MODES:
            sprite = by_mode[mode][0]
            if (attr(sprite, "limb") or "").lower() != hand:
                yield (
                    f"{label}: Wearable[{position}] mode {mode} sprite is not on {hand}"
                )
            conditional = mode_conditional(sprite)
            target = None
            if conditional is not None:
                target = attr(conditional, "targetitemcomponent")
            if (target or "").lower() != "swappableprosthetic":
                yield (
                    f"{label}: Wearable[{position}] mode {mode} sprite's Conditional "
                    "does not target the SwappableProsthetic"
                )
            if parse_ints(attr(sprite, "sourcerect"), 4) == HIDE_RECT:
                yield f"{label}: Wearable[{position}] mode {mode} sprite hides the hand"
            difference = diff_elements(without_name(sprite, 0), without_name(base, 0))
            if difference is not None:
                yield (
                    f"{label}: Wearable[{position}] mode {mode} sprite is not a copy "
                    f"of its mode 0 hand: {difference}"
                )
    swappables = children(arm, "SwappableProsthetic")
    if len(swappables) != 1:
        yield f"{label}: want one SwappableProsthetic, found {len(swappables)}"
    elif attr(swappables[0], "forcemode") is not None:
        yield (
            f"{label}: SwappableProsthetic sets ForceMode, which locks the arm in a "
            "mode"
        )


def check_look(
    arm: ET.Element, dlc_arm: ET.Element, medic: ET.Element | None, label: str
) -> Iterator[str]:
    """Yield a problem where the arm looks unlike the DLC arm blade and the Medic Arm.

    Args:
        arm: The mod's ``securityarmprosthetic``.
        dlc_arm: The installed ``armbladeprosthetic``.
        medic: The mod's ``medicarmprosthetic``, or None when it is not defined.
        label: How to name the arm in messages.
    """
    mine, theirs = without_paths(arm), without_paths(dlc_arm)
    for part in LOOK_PARTS:
        ours, dlc = children(mine, part), children(theirs, part)
        if len(ours) != 1 or len(dlc) != 1:
            yield f"{label}: <{part}> count {len(ours)} vs {DLC_ARM_ID}'s {len(dlc)}"
            continue
        difference = diff_elements(ours[0], dlc[0])
        if difference is not None:
            yield f"{label}: <{part}> differs from {DLC_ARM_ID}'s: {difference}"
    dlc_wearables = {
        (attr(w, "limbtype") or "").lower(): w for w in children(theirs, "Wearable")
    }
    for position, wearable in enumerate(children(mine, "Wearable")):
        limb = (attr(wearable, "limbtype") or "").lower()
        dlc = dlc_wearables.get(limb)
        if dlc is None:
            yield f"{label}: Wearable[{position}]: {DLC_ARM_ID} has no {limb} Wearable"
            continue
        ours, dlc_forearm = forearm_sprites(wearable), forearm_sprites(dlc)
        if len(ours) != 1 or len(dlc_forearm) != 1:
            yield f"{label}: Wearable[{position}] cannot compare its forearm sprite"
        else:
            difference = diff_elements(
                without_name(ours[0]), without_name(dlc_forearm[0])
            )
            if difference is not None:
                yield (
                    f"{label}: Wearable[{position}] forearm sprite differs from "
                    f"{DLC_ARM_ID}'s: {difference}"
                )
        hands = [
            s
            for s in children(dlc, "Sprite")
            if (attr(s, "name") or "").lower() == DLC_HAND
        ]
        mode0 = hand_sprites(wearable).get(0, [])
        if len(hands) != 1 or len(mode0) != 1:
            yield (
                f"{label}: Wearable[{position}] cannot compare its hand with "
                f"{DLC_HAND!r}"
            )
            continue
        difference = diff_elements(
            without_name(mode0[0], 0), without_name(hands[0], 0)
        )
        if difference is not None:
            yield (
                f"{label}: Wearable[{position}] hand sprite differs from "
                f"{DLC_ARM_ID}'s "
                f"{DLC_HAND!r}: {difference}"
            )
    tint = [attr(arm, name) for name in TINT_ATTRIBUTES]
    if tint != [TINT, TINT]:
        yield (
            f"{label}: InventoryIconColor, SpriteColor are {tint}, want {TINT} on both"
        )
    if split_list(attr(arm, "tags")) != TAGS:
        yield f"{label}: tags are {attr(arm, 'tags')}, want {','.join(TAGS)}"
    if medic is None:
        return
    a, b = without_paths(arm), without_paths(medic)
    for part in LOOK_PARTS:
        pairs = zip(children(a, part), children(b, part))
        if [diff_elements(x, y) for x, y in pairs] != [None]:
            yield f"{label}: <{part}> differs from {MEDIC_ARM_ID}'s"
    wearables = zip(children(a, "Wearable"), children(b, "Wearable"))
    for position, (x, y) in enumerate(wearables):
        sprites = [
            (forearm_sprites(x), forearm_sprites(y)),
            (hand_sprites(x).get(0, []), hand_sprites(y).get(0, [])),
        ]
        for ours, medics in sprites:
            if len(ours) != 1 or len(medics) != 1 or diff_elements(
                without_name(ours[0]), without_name(medics[0])
            ) is not None:
                yield (
                    f"{label}: Wearable[{position}] sprites differ from "
                    f"{MEDIC_ARM_ID}'s"
                )


def containable_ids(
    container: ET.Element,
) -> tuple[list[list[str]], list[str | None]]:
    """Return each Containable's ``items`` and its ``allowvariants`` value."""
    containables = children(container, "Containable")
    return (
        [split_list(attr(c, "items")) for c in containables],
        [attr(c, "allowvariants") for c in containables],
    )


def check_container(arm: ET.Element, label: str) -> Iterator[str]:
    """Yield the container problems: built-in slots, mount, unreachable without Lua."""
    containers = children(arm, "ItemContainer")
    if len(containers) != 1:
        # The arm stows only through its first container
        # (SwappableProsthetic.cs:383, 425) but lists every container's items
        # (Item.cs:1153-1177).
        yield f"{label}: expected exactly one ItemContainer, found {len(containers)}"
        return
    container = containers[0]
    ids = split_list(attr(container, "spawnwithid"))
    if ids != list(TOOLS):
        yield f"{label}: spawnwithid is {','.join(ids)}, want {','.join(TOOLS)}"
    if attr(container, "capacity") != str(len(TOOLS)):
        yield (
            f"{label}: capacity {attr(container, 'capacity')}, want {len(TOOLS)} "
            "(the built-in slots)"
        )
    for name, want in CONTAINER_FLAGS.items():
        if (attr(container, name) or "").strip().lower() != want:
            yield (
                f'{label}: ItemContainer needs {name}="{want}", '
                f"has {attr(container, name)}"
            )
    if attr(container, "locked") is not None:
        yield (
            f"{label}: ItemContainer sets locked, which the game does not read; "
            "leave it out"
        )
    items, variants = containable_ids(container)
    if items != [list(TOOLS)] or variants != ["false"]:
        yield (
            f"{label}: the built-in slots' Containable takes {items} (allowvariants "
            f"{variants}), want exactly {list(TOOLS)} with allowvariants=\"false\""
        )
    subs = children(container, "SubContainer")
    if len(subs) != 1:
        yield f"{label}: want one SubContainer (the mount), found {len(subs)}"
        return
    sub = subs[0]
    if attr(sub, "capacity") != "1" or attr(sub, "maxstacksize") != "1":
        yield f"{label}: the mount SubContainer needs capacity=\"1\" maxstacksize=\"1\""
    items, variants = containable_ids(sub)
    if items != [list(MOUNT_IDS)] or variants != ["false"]:
        yield (
            f"{label}: the mount takes {items} (allowvariants {variants}), want "
            f"exactly {list(MOUNT_IDS)} with allowvariants=\"false\""
        )


def holdables_of(item: ET.Element) -> list[ET.Element]:
    """Return an item's holdable-type components (Holdable, MeleeWeapon, Throwable)."""
    return [c for c in item if c.tag.lower() in HOLDABLE_TYPES]


def check_mount_list(
    index: GameIndex, label: str, ids: tuple[str, ...] = MOUNT_IDS
) -> Iterator[str]:
    """Yield a problem for a mount identifier that is missing, two-handed or no weapon.

    Args:
        index: The game index (the installed game and DLC items).
        label: How to name the arm in messages.
        ids: The mount's identifiers.
    """
    for identifier in ids:
        try:
            item = resolve_item(identifier, index.items)
        except MergeError as err:
            yield f"{label}: mount {identifier}: cannot reproduce the merge: {err}"
            continue
        if item is None:
            yield f"{label}: mount {identifier} is no installed game or DLC item"
            continue
        if identifier == VANILLA_BATON:
            yield f"{label}: mount {identifier}: the arm has its own stun baton"
        holdables = holdables_of(item)
        if len(holdables) != 1 or holdables[0].tag.lower() == "throwable":
            yield (
                f"{label}: mount {identifier} has holdable-type components "
                f"{[h.tag for h in holdables]}, want one Holdable or MeleeWeapon "
                "(no throwable)"
            )
            continue
        slots = split_list(attr(holdables[0], "slots"))  # lower case
        two_handed = [s for s in slots if "+" in s]
        if two_handed or "righthand" not in slots or "lefthand" not in slots:
            yield (
                f"{label}: mount {identifier} has slots {slots}; want RightHand and "
                "LeftHand as separate entries and no two-handed entry"
            )
        if HAND_LOCKER_TAG in [t.lower() for t in split_list(attr(item, "tags"))]:
            yield f"{label}: mount {identifier} is a restraint (tag {HAND_LOCKER_TAG})"
    for other_id, other in sorted(index.items.items()):
        tags = {t.lower() for t in split_list(attr(other, "tags"))}
        for identifier in ids:
            if identifier in tags:
                yield (
                    f"{label}: the installed {other_id} is tagged {identifier}, so the "
                    "mount would take it too"
                )


def check_trade(
    arm: ET.Element, medic: ET.Element | None, index: GameIndex, label: str
) -> Iterator[str]:
    """Yield the loot, price, store, recipe and deconstruct problems (see above)."""
    for container in children(arm, "PreferredContainer"):
        found = [name for name in LOOT_ATTRIBUTES if attr(container, name) is not None]
        if found:
            yield f"{label}: a PreferredContainer sets {found}, so it spawns as loot"
    prices = children(arm, "Price")
    mine = base_price(arm)
    medic_price = base_price(medic)
    baton_price = base_price(index.items.get(VANILLA_BATON))
    if medic_price is None or baton_price is None:
        yield (
            f"{label}: cannot read the base prices of {MEDIC_ARM_ID} and "
            f"{VANILLA_BATON}"
        )
    elif len(prices) != 1 or mine != medic_price + baton_price:
        yield (
            f"{label}: want one Price with baseprice {medic_price + baton_price} "
            f"({MEDIC_ARM_ID} {medic_price} + {VANILLA_BATON} {baton_price}), found "
            f"{len(prices)} Price(s), baseprice {mine}"
        )
    stores = sorted(set(store_ids(arm)))
    if stores or any(children(price, "Price") for price in prices):
        yield f"{label}: has a store Price entry {stores}; no store may sell it"
    if any((attr(price, "sold") or "").strip().lower() != "false" for price in prices):
        yield f'{label}: its Price needs sold="false"'
    medic_recipe = children(medic, "Fabricate") if medic is not None else []
    recipes = children(arm, "Fabricate")
    if len(recipes) != 1 or len(medic_recipe) != 1:
        yield f"{label}: want one Fabricate (and the Medic Arm's one to compare with)"
    else:
        recipe = recipes[0]
        for name in ("suitablefabricators", "requiredtime"):
            if attr(recipe, name) != attr(medic_recipe[0], name):
                yield (
                    f"{label}: Fabricate {name} is {attr(recipe, name)}, the Medic "
                    f"Arm's is {attr(medic_recipe[0], name)}"
                )
        if is_true(attr(recipe, "requiresrecipe")):
            yield f"{label}: requiresrecipe is true; the Medic Arm's recipe has none"
        skills = [
            (attr(s, "identifier"), attr(s, "level"))
            for s in children(recipe, "RequiredSkill")
        ]
        if skills != SKILLS:
            yield f"{label}: RequiredSkill is {skills}, want {SKILLS}"
        for ref in children(recipe, "RequiredItem"):
            if attr(ref, "tag") is not None or not attr(ref, "identifier"):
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
            f"{DECONSTRUCT}"
        )
    medic_times = []
    if medic is not None:
        medic_times = [attr(d, "time") for d in children(medic, "Deconstruct")]
    if [attr(d, "time") for d in children(arm, "Deconstruct")] != medic_times:
        yield f"{label}: Deconstruct time differs from the Medic Arm's {medic_times}"


def check_texts(mod_keys: set[str], label: str) -> Iterator[str]:
    """Yield a text problem: names, descriptions, wheel modes 1 and 2, none for 3."""
    for identifier in (ARM_ID, BATON_ID):
        for kind in ("entityname", "entitydescription"):
            if f"{kind}.{identifier}" not in mod_keys:
                yield f"{label}: no {kind}.{identifier} text"
    for mode in range(1, len(TOOLS) + 1):
        if f"armwheel.{ARM_ID}.mode{mode}" not in mod_keys:
            yield f"{label}: no armwheel.{ARM_ID}.mode{mode} text"
    weapon_key = f"armwheel.{ARM_ID}.mode{len(TOOLS) + 1}"
    if weapon_key in mod_keys:
        yield (
            f"{label}: {weapon_key} is set, so the wheel would show it for every "
            "mounted weapon instead of the weapon's own name"
        )


def check_baton(merged: ET.Element, vanilla: ET.Element, label: str) -> Iterator[str]:
    """Yield the baton's problems beside the tool check: its battery and its effects."""
    if not is_true(attr(merged, "hideinmenus")):
        yield f'{label}: needs hideinmenus="true", like every arm tool'
    mine, theirs = children(merged, "ItemContainer"), children(vanilla, "ItemContainer")
    same = len(mine) == len(theirs) == 1 and diff_elements(mine[0], theirs[0]) is None
    if not same:
        yield f"{label}: the battery ItemContainer differs from the {VANILLA_BATON}'s"
    weapons = [strip_beams(w) for w in children(merged, "MeleeWeapon")]
    vanilla_weapons = children(vanilla, "MeleeWeapon")
    if len(weapons) != 1 or len(vanilla_weapons) != 1:
        yield f"{label}: want one MeleeWeapon, as the {VANILLA_BATON}"
        return
    ours, base = list(weapons[0]), list(vanilla_weapons[0])
    if [c.tag for c in ours] != [c.tag for c in base] or any(
        diff_elements(a, b) is not None for a, b in zip(ours, base)
    ):
        yield (
            f"{label}: the MeleeWeapon's attack and effects differ from the "
            f"{VANILLA_BATON}'s"
        )


def check_part(
    defined: Defined,
    game_dir: Path,
    mod_dir: Path,
    index: GameIndex,
    mod_keys: set[str],
) -> Iterator[str]:
    """Yield the Security Arm's problems in the mod's registered item files.

    Args:
        defined: Every item the registered Item files define.
        game_dir: The Barotrauma install folder.
        mod_dir: The content package folder.
        index: The game index.
        mod_keys: The text keys the mod's Text files define.
    """
    yield from check_quality((ARM_ID, BATON_ID), defined, index)
    medic = defined[MEDIC_ARM_ID][1] if MEDIC_ARM_ID in defined else None
    if ARM_ID in defined:
        source, arm, _ = defined[ARM_ID]
        label = f"{source}: {ARM_ID}"
        yield from check_wearables(arm, label)
        dlc_arm = index.items.get(DLC_ARM_ID)
        if dlc_arm is None:
            yield f"{label}: the installed game has no {DLC_ARM_ID} to look like"
        else:
            yield from check_look(arm, dlc_arm, medic, label)
        yield from check_container(arm, label)
        yield from check_mount_list(index, label)
        yield from check_trade(arm, medic, index, label)
        yield from check_texts(mod_keys, label)

    if BATON_ID in defined:
        source, item, _ = defined[BATON_ID]
        variant_of = (attr(item, "variantof") or "").lower()
        if variant_of != VANILLA_BATON:
            yield (
                f"{source}: {BATON_ID}: variantof is {variant_of or 'missing'}, "
                f"want {VANILLA_BATON}"
            )
            return
        label = f"{source}: {BATON_ID} (merged onto {VANILLA_BATON})"
        try:
            vanilla = resolve_item(VANILLA_BATON, index.items)
            if vanilla is None:
                yield f"{label}: the installed game has no {VANILLA_BATON}"
                return
            merged = merge_variant(vanilla, item)
        except MergeError as err:
            yield f"{label}: cannot reproduce the merge: {err}"
            return
        yield from check_tool(merged, label)
        yield from check_icon(merged, label)
        yield from check_baton(merged, vanilla, label)
        yield from check_paths(merged, source, game_dir, mod_dir, index)
