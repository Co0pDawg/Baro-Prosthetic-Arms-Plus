"""The arm quality checks: each arm's Quality, its tools' quality stats, the gun slot.

Called from each arm's ``check_part`` (``checks/utility_arm.py``, ``medic_arm.py``,
``diver_arm.py``, ``security_arm.py`` and ``arm_light.py`` for the flashlight); with
LuaCs, ``Lua/quality.lua`` hands each arm's level to its tools:

* each arm (``ARM_IDS``) has exactly one Quality component with no stats of its own (the
  fabricator gives a level only to an item with one, Fabricator.cs:663) and a recipe
  with a RequiredSkill (the level comes only from the recipe's RequiredSkills and the
  maker's talents, Fabricator.cs:660-735; which skill is each arm's own check);
* each tool in ``TOOL_COUNTERPARTS``, as the game builds it (merged onto its parent),
  has exactly the quality stats of its installed vanilla counterpart, which has at least
  one; each tool in ``NO_STATS`` has none, and so has its installed counterpart (or it
  has none: the pouch);
* the Diver's Arm gun's gun slot is its ItemContainer's second SubContainer (slot index
  2 = ``GUN_SLOT``, after the spears and the flashlight), one item, whose one Containable
  lists exactly ``STORED`` and also excludes exactly ``STORED`` (closed without LuaCs,
  RelatedItem.cs:172-194), with ``allowvariants="false"`` and ``hide="true"``;
* the gun's coil-rifle look is two DecorativeSprites, each with one Conditional
  ``holdtrigger="true"`` on ``targetitemcomponent="RangedWeapon"``: the gun's own sprite
  (its texture and source rectangle) tinted ``OVERLAY_COLOR``, and the slats
  (``SLAT_RECT``) cut from the installed coil-rifle's own sprite on its texture; both
  drawn just in front of the gun's sprite (depth lower, by at most ``DEPTH_STEP``);
* the flare launcher (``LAUNCHER_ID``) wears that look: its Sprite's texture and source
  rectangle are the gun's, and its two DecorativeSprites equal the gun's but for their one
  Conditional, ``LAUNCHER_LOOK_CONDITION`` (its Holdable's SwingWhenUsing, set by
  Lua/quality.lua; the Holdable has no ``swingamount``, so the flag moves nothing).

``undo_quality`` and ``undo_gun_slot`` give the drift checks the element as it was
before this change.
"""

import copy
import xml.etree.ElementTree as ET
from collections.abc import Iterable, Iterator, Mapping

from checks.engine import (
    GameIndex,
    MergeError,
    attr,
    children,
    is_true,
    merge_variant,
    parse_float,
    parse_ints,
    resolve_item,
    split_list,
)

ARM_IDS = (
    "utilityarmprosthetic",
    "medicarmprosthetic",
    "medicarmprosthetic_advanced",
    "diverarmprosthetic",
    "securityarmprosthetic",
)
# Each tool that keeps quality stats, and the vanilla item whose stats it has.
TOOL_COUNTERPARTS = {
    "diverarm_harpoongun": "harpoongun",
    "diverarm_knife": "divingknife",
    "securityarm_stunbaton": "stunbaton",
    "utilityarm_weldingtool": "weldingtool",
    "utilityarm_plasmacutter": "plasmacutter",
    "utilityarm_crowbar": "crowbar",
}
# Each tool with no quality stats, and its vanilla counterpart (which has none either),
# or None for a tool with no vanilla counterpart.
NO_STATS = {
    "armflashlight": "flashlight",
    "medicarm_bonesaw": "bonesaw",
    "medicarm_syringegun": "syringegun",
    "medicarm_advancedsyringegun": "advancedsyringegun",
    "medicarm_pouch": None,
    "diverarm_sonar": "handheldsonar",
    "diverarm_flarelauncher": None,
}
GUN_ID = "diverarm_harpoongun"
COIL_ID = "harpooncoilrifle"
STORED = ["harpoongun", COIL_ID]
GUN_SLOT = 2
OVERLAY_COLOR = "0.42,0.42,0.46,1.0"
SLAT_RECT = [267, 389, 25, 10]
# Item.cs draws a decorative sprite at the item's depth plus its offset from the item
# sprite's; within this step it stays in front of the gun and behind anything else.
DEPTH_STEP = 1e-6
LOOK_CONDITION = {"holdtrigger": "true", "targetitemcomponent": "rangedweapon"}
# The flare launcher wears the gun's look; with no RangedWeapon, its DecorativeSprites test
# its Holdable's SwingWhenUsing, which Lua/quality.lua sets with the gun's coil values.
LAUNCHER_ID = "diverarm_flarelauncher"
LAUNCHER_LOOK_CONDITION = {"swingwhenusing": "true", "targetitemcomponent": "holdable"}

# (mod-relative file name, element, is an <Override>) by lower-case identifier.
Defined = Mapping[str, tuple[str, ET.Element, bool]]


def quality_stats(item: ET.Element) -> list[tuple[str, float]] | None:
    """Return the item's quality stats as sorted (stat type, value), or None.

    None when the item has no Quality component at all.
    """
    qualities = children(item, "Quality")
    if not qualities:
        return None
    stats = []
    for quality in qualities:
        for stat in children(quality, "QualityStat"):
            stats.append(
                ((attr(stat, "stattype") or "").lower(), parse_float(attr(stat, "value")) or 0.0)
            )
    return sorted(stats)


def built(
    identifier: str, defined: Defined, index: GameIndex
) -> tuple[str, ET.Element | None, str | None]:
    """Return (label, the item as the game builds it, a problem) for one mod item."""
    source, item, _ = defined[identifier]
    label = f"{source}: {identifier}"
    base_id = (attr(item, "variantof") or "").lower()
    if not base_id:
        return label, item, None
    try:
        base = resolve_item(base_id, index.items)
        if base is None:
            return label, None, f"{label}: the installed game has no {base_id}"
        return label, merge_variant(base, item), None
    except MergeError as err:
        return label, None, f"{label}: cannot reproduce the merge: {err}"


def check_arm_quality(arm: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem unless the arm has one Quality component with no stats and a
    recipe with a RequiredSkill."""
    qualities = children(arm, "Quality")
    if len(qualities) != 1:
        yield (
            f"{label}: want one <Quality> (the fabricator gives a level only to an item "
            f"with one), found {len(qualities)}"
        )
    elif list(qualities[0]):
        yield f"{label}: the arm's <Quality> has stats; its tools carry them"
    recipes = children(arm, "Fabricate")
    if not recipes or any(not children(r, "RequiredSkill") for r in recipes):
        yield (
            f"{label}: want a RequiredSkill in each Fabricate (the fabricator's level "
            "comes only from the recipe's skills and talents)"
        )


def check_tool_quality(
    tool_id: str, merged: ET.Element, index: GameIndex, label: str
) -> Iterator[str]:
    """Yield a problem unless the tool's quality stats are its counterpart's."""
    counterpart_id = TOOL_COUNTERPARTS.get(tool_id) or NO_STATS.get(tool_id)
    want: list[tuple[str, float]] = []
    if counterpart_id is not None:
        try:
            counterpart = resolve_item(counterpart_id, index.items)
        except MergeError as err:
            yield f"{label}: cannot resolve {counterpart_id}: {err}"
            return
        if counterpart is None:
            yield f"{label}: the installed game has no {counterpart_id} to compare with"
            return
        want = quality_stats(counterpart) or []
    mine = quality_stats(merged) or []
    if tool_id in TOOL_COUNTERPARTS:
        if not want:
            yield f"{label}: the installed {counterpart_id} has no quality stats to copy"
        elif mine != want:
            yield (
                f"{label}: quality stats {mine} are not the installed "
                f"{counterpart_id}'s {want}"
            )
    else:
        if want:
            yield (
                f"{label}: the installed {counterpart_id} has quality stats {want}; "
                "give them to the tool"
            )
        if mine:
            yield f"{label}: has quality stats {mine}; its counterpart has none"


def gun_slot(gun: ET.Element) -> ET.Element | None:
    """Return the gun slot's SubContainer (the one listing the coil-rifle), or None."""
    for container in children(gun, "ItemContainer"):
        for sub in children(container, "SubContainer"):
            for containable in children(sub, "Containable"):
                if COIL_ID in split_list(attr(containable, "items")):
                    return sub
    return None


def check_gun_slot(gun: ET.Element, merged: ET.Element, label: str) -> Iterator[str]:
    """Yield problems unless the gun has the closed gun slot at index 2.

    Args:
        gun: The mod's gun as written (its SubContainers in order).
        merged: The gun as the game builds it (the spear container's capacity).
        label: How to name the gun in messages.
    """
    containers = children(gun, "ItemContainer")
    built_containers = children(merged, "ItemContainer")
    if len(containers) != 1 or len(built_containers) != 1:
        yield f"{label}: want one ItemContainer, found {len(containers)}"
        return
    subs = children(containers[0], "SubContainer")
    slot = gun_slot(gun)
    if slot is None:
        yield f"{label}: no gun slot (a SubContainer whose Containable lists {COIL_ID})"
        return
    # Slot 0 is the main container's (capacity 1, the spears), then one slot per
    # SubContainer of capacity 1 (ItemContainer.cs:358-392).
    position = 1 + subs.index(slot)
    if position != GUN_SLOT or attr(built_containers[0], "capacity") not in (None, "1"):
        yield f"{label}: the gun slot is slot {position}, want {GUN_SLOT} (Lua/quality.lua)"
    for name in ("capacity", "maxstacksize"):
        if attr(slot, name) != "1":
            yield f'{label}: the gun slot wants {name}="1", has {attr(slot, name)}'
    containables = children(slot, "Containable")
    if len(containables) != 1:
        yield f"{label}: the gun slot wants one Containable, found {len(containables)}"
        return
    containable = containables[0]
    if sorted(split_list(attr(containable, "items"))) != sorted(STORED):
        yield f"{label}: the gun slot must list exactly {','.join(STORED)}"
    if sorted(split_list(attr(containable, "excludeditems"))) != sorted(STORED):
        yield (
            f"{label}: the gun slot must also exclude exactly {','.join(STORED)}, so it "
            "takes nothing without LuaCs"
        )
    if attr(containable, "allowvariants") != "false":
        yield f'{label}: the gun slot wants allowvariants="false" (no other mod\'s variant)'
    if not is_true(attr(containable, "hide")):
        yield f'{label}: the gun slot wants hide="true", as the spears are hidden'


def check_gun_look(
    gun: ET.Element, merged: ET.Element, index: GameIndex, label: str
) -> Iterator[str]:
    """Yield problems unless the gun's coil-rifle look is as described above."""
    sprites = children(merged, "Sprite")
    decoratives = children(gun, "DecorativeSprite")
    if len(sprites) != 1 or len(decoratives) != 2:
        yield (
            f"{label}: want one Sprite and two DecorativeSprites (the coil-rifle look), "
            f"found {len(sprites)} and {len(decoratives)}"
        )
        return
    sprite = sprites[0]
    sprite_depth = parse_float(attr(sprite, "depth"))
    for decorative in decoratives:
        conditionals = children(decorative, "Conditional")
        if len(conditionals) != 1 or {
            key.lower(): value.lower() for key, value in conditionals[0].attrib.items()
        } != LOOK_CONDITION:
            yield (
                f"{label}: each DecorativeSprite wants one Conditional "
                'holdtrigger="true" targetitemcomponent="RangedWeapon"'
            )
        depth = parse_float(attr(decorative, "depth"))
        if sprite_depth is None or depth is None or not 0 < sprite_depth - depth <= DEPTH_STEP:
            yield (
                f"{label}: a DecorativeSprite's depth {depth} is not just in front of the "
                f"gun's {sprite_depth}"
            )
    overlay, slats = decoratives
    for name in ("texture", "sourcerect"):
        if attr(overlay, name) != attr(sprite, name):
            yield f"{label}: the overlay's {name} is not the gun sprite's"
    if attr(overlay, "color") != OVERLAY_COLOR:
        yield f"{label}: the overlay's color is not {OVERLAY_COLOR}"
    if parse_ints(attr(slats, "sourcerect"), 4) != SLAT_RECT:
        yield f"{label}: the slats' sourcerect is not {SLAT_RECT}"
    coil = index.items.get(COIL_ID)
    coil_sprites = children(coil, "Sprite") if coil is not None else []
    if len(coil_sprites) != 1:
        yield f"{label}: the installed game has no {COIL_ID} sprite to cut the slats from"
        return
    coil_sprite = coil_sprites[0]
    if (attr(slats, "texture") or "").lower() != (attr(coil_sprite, "texture") or "").lower():
        yield f"{label}: the slats are not on the {COIL_ID}'s texture"
    rect = parse_ints(attr(coil_sprite, "sourcerect"), 4)
    if rect is None or not (
        rect[0] <= SLAT_RECT[0] and SLAT_RECT[0] + SLAT_RECT[2] <= rect[0] + rect[2]
        and rect[1] <= SLAT_RECT[1] and SLAT_RECT[1] + SLAT_RECT[3] <= rect[1] + rect[3]
    ):
        yield f"{label}: the slats are not inside the {COIL_ID}'s sprite {rect}"


def lowered(element: ET.Element) -> dict[str, str]:
    """Return the element's attributes with lower-case names."""
    return {key.lower(): value for key, value in element.attrib.items()}


def check_launcher_look(launcher: ET.Element, gun: ET.Element, label: str) -> Iterator[str]:
    """Yield problems unless the launcher wears the gun's sprite and coil-rifle look."""
    sprites, gun_sprites = children(launcher, "Sprite"), children(gun, "Sprite")
    if len(sprites) != 1 or len(gun_sprites) != 1 or any(
        attr(sprites[0], name) != attr(gun_sprites[0], name) for name in ("texture", "sourcerect")
    ):
        yield f"{label}: its Sprite is not the {GUN_ID}'s"
    decoratives, gun_decoratives = (
        children(launcher, "DecorativeSprite"), children(gun, "DecorativeSprite")
    )
    if len(decoratives) != len(gun_decoratives) or len(decoratives) != 2:
        yield (
            f"{label}: want the {GUN_ID}'s two DecorativeSprites (the coil-rifle look), "
            f"found {len(decoratives)}"
        )
        return
    for mine, theirs in zip(decoratives, gun_decoratives):
        if lowered(mine) != lowered(theirs):
            yield f"{label}: a DecorativeSprite differs from the {GUN_ID}'s"
        conditionals = children(mine, "Conditional")
        if len(conditionals) != 1 or {
            key: value.lower() for key, value in lowered(conditionals[0]).items()
        } != LAUNCHER_LOOK_CONDITION:
            yield (
                f"{label}: each DecorativeSprite wants one Conditional "
                'SwingWhenUsing="true" targetitemcomponent="Holdable"'
            )
    holdables = children(launcher, "Holdable")
    swing = attr(holdables[0], "swingamount") if len(holdables) == 1 else None
    if len(holdables) != 1 or swing not in (None, "0,0"):
        yield f"{label}: the Holdable swings (swingamount {swing}); SwingWhenUsing must move nothing"


def check_quality(ids: Iterable[str], defined: Defined, index: GameIndex) -> Iterator[str]:
    """Yield the quality problems of the given mod items (arms and tools) that exist."""
    for identifier in ids:
        if identifier not in defined:
            continue
        if identifier in ARM_IDS:
            source, arm, _ = defined[identifier]
            yield from check_arm_quality(arm, f"{source}: {identifier}")
            continue
        label, merged, problem = built(identifier, defined, index)
        if problem is not None:
            yield problem
        if merged is None:
            continue
        yield from check_tool_quality(identifier, merged, index, label)
        if identifier == GUN_ID:
            gun = defined[identifier][1]
            yield from check_gun_slot(gun, merged, label)
            yield from check_gun_look(gun, merged, index, label)
        if identifier == LAUNCHER_ID and GUN_ID in defined:
            yield from check_launcher_look(defined[identifier][1], defined[GUN_ID][1], label)


def undo_quality(item: ET.Element, original: ET.Element) -> None:
    """Undo this change's Quality edits on ``item`` (a copy), in place.

    Removes a stat-less Quality component the original lacks, and puts back the
    ``<Quality/>`` the original's ClearAll lists where ``item``'s no longer does.
    """
    if not children(original, "Quality"):
        for quality in children(item, "Quality"):
            if not list(quality):
                item.remove(quality)
    for theirs, mine in zip(children(original, "ClearAll"), children(item, "ClearAll")):
        cleared = [child.tag.lower() for child in theirs]
        if "quality" in cleared and not children(mine, "Quality"):
            mine.insert(cleared.index("quality"), copy.deepcopy(children(theirs, "Quality")[0]))


def undo_gun_slot(gun: ET.Element) -> None:
    """Remove the gun slot's SubContainer from ``gun`` (a copy), in place."""
    slot = gun_slot(gun)
    if slot is None:
        return
    for container in children(gun, "ItemContainer"):
        if slot in list(container):
            container.remove(slot)

