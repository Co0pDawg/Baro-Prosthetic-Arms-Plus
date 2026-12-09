"""The Diver's Arm checks: the arm, its harpoon gun, diving knife, handheld sonar and flare launcher.

On the shared engine, with the medic arms' arm and tool rules (``checks/medic_arm.py``);
the arm light (no light of its own, the shared flashlight before the flare launcher, the tools'
beams) is checked by ``checks/arm_light.py``:

* the arm (``diverarmprosthetic``), its wrist sonar sprites aside, passes the medic
  arms' arm check (one ItemContainer whose ``spawnwithid`` is its five tools in mode
  order, the shared ``armflashlight`` then the flare launcher last, capacity 5, two
  Wearables with the forearm and one hand sprite per mode on their own hand), with the
  hand hidden in modes 1 and 5 (the harpoon gun, as on the DLC arm, and the flare
  launcher, mounted the same way) and shown in modes 0, 2, 3 and 4; it has a plain
  SwappableProsthetic (no ``ForceMode``, which would lock it in one mode as the DLC arm
  is);
* it looks like the installed DLC Harpoon Gun Arm (``prostheticharpoongun``): its item
  Sprite and Body, and each Wearable's forearm sprite (attributes, its name, source
  rectangle and origin aside), equal the DLC arm's; its tint (both colours set, equal)
  is not a medic arm's;
* its InventoryIcon is the arm itself: ``ICON_RECT`` (the worn forearm) on the atlas of
  the installed DLC arm's forearm sprite, centred (``ICON_ORIGIN``), with no sheet
  index;
* each Wearable has one wrist sonar sprite (a sprite on its own forearm limb with a
  vanilla ``Content/`` texture, ``VANILLA_TEXTURE``; the forearm sprite is on the DLC
  atlas), with no Conditional, so it is drawn in every mode (the sonar is used in its
  own mode, the arm's third tool), after the forearm sprite (so drawn in front of it),
  not hidden by it (``canbehiddenbyotherwearables="false"``) and hiding nothing, with
  the forearm sprite's scale and depth attributes, cut from the installed
  ``handheldsonar``'s sprite and no wider than the forearm; the two sides' are alike
  but for the limb;
* each forearm sprite is cut at the wrist: its source rectangle is ``FOREARM_RECT``
  and its origin ``FOREARM_ORIGIN`` on both sides, and the installed DLC forearm
  sprite is still the one the cut was made from (``DLC_FOREARM_RECT``, origin
  ``DLC_FOREARM_ORIGIN``);
* it is not loot (no PreferredContainer with a spawn probability or an amount) and no
  store sells it (one Price, ``sold="false"``, no store entry), its base price is the
  three ingredients' base prices summed and rounded down to 100, it is made at the
  regular ``fabricator`` without ``requiresrecipe``, with one RequiredSkill (weapons
  50, for the quality level, ``checks/quality.py``), from exactly one DLC
  Harpoon Gun Arm, one diving knife and one handheld sonar, each named by identifier
  (a tag could let a crude harpoon arm in), and it deconstructs into one DLC Harpoon
  Gun Arm worth at most 90% of its own price;
* each tool, merged onto its parent, passes the medic arms' tool check (the Remove
  effect, one Body without a radius, one holdable-type component with slots exactly
  ``RightHand,LeftHand`` and its grip on the sprite, the parent's loot, price, recipe,
  deconstruct and upgrade data cleared) and has an InventoryIcon (the tool
  wheel draws icons); ``diverarm_harpoongun`` is a variant of ``harpoongun``,
  ``diverarm_knife`` of ``divingknife`` and ``diverarm_sonar`` of ``handheldsonar``;
* the gun keeps a RangedWeapon with no skill requirement and a container that takes
  ``harpoonammo``, and its ClearAll, InventoryIcon, Sprite, RangedWeapon, Holdable (its
  beam aside) and ItemContainer equal the installed DLC arm's gun's
  (``prostheticharpoongun_harpoongun``) once this mod's quality and slot changes are
  undone (the Quality it keeps, dropping the vanilla flashlight slot, and adding the gun
  slot, ``checks/quality.py``, which also checks the tools' quality stats, the gun slot
  and the coil-rifle look);
* the knife keeps a MeleeWeapon with an Attack, a Body covering its sprite (a melee
  weapon hits only with its body), and the vanilla knife's scale, handle, hold angle and
  aim position (a MeleeWeapon's handle is in drawn pixels, so the two move together);
* the sonar keeps one Sonar drawn while equipped, a container that takes a
  ``mobilebattery``, no CustomInterface (it would take the arm's mode keys), and is
  not damaged by monsters (a broken sonar removes itself, and the arm spawns its tools
  once); it is wrist-mounted: its one Sprite is the 1x1 sprite (the arm draws it on the
  wrist), its InventoryIcon is its parent's (the hand slot and the wheel show the
  sonar), and its Holdable does not pose the arm (``POSE_ATTRIBUTES`` absent or 0,0).

* the flare launcher (``diverarm_flarelauncher``, its own item, no variant) passes the
  medic arms' tool check and has an InventoryIcon; it is hidden in menus, shootable
  with the aim (``isshootable``, ``requireaimtouse``: Lua/flare.lua fires on the
  release), has no RangedWeapon, Throwable or Projectile (the game would fire or throw
  it itself), and has one ItemContainer of ``LAUNCHER_SLOTS`` slots of
  ``LAUNCHER_STACK`` that takes exactly ``LAUNCHER_LOAD``, nothing else, in the two
  Containables of ``LAUNCHER_CONTAINABLES`` (the upright EK sprites turned by
  ``LAUNCHER_UPRIGHT_ROTATION``, neither hidden nor placed on its own); it has no
  SpriteColor (the arm's gun, untinted) and draws the loaded item at the muzzle
  (``check_launcher_draw``: ``hideitems="false"``, ``itempos`` ``LAUNCHER_ITEMPOS``, no
  ``iteminterval``, ``itemsuseinventoryplacement`` and two ``containedspritedepths``, the
  first slot's in front of the second's, both behind the launcher's sprite); each item of
  that list the installed game defines (``flare``, ``alienflare``, ``glowstick``)
  carries a LightComponent and stacks to at least ``LAUNCHER_STACK`` in a container
  (``check_load``; the EK items, by tag and identifier, are checked against the
  installed EK file by ``tests/test_diver_arm.py`` when it is present).

* every StatusEffect RequiredItem of every item the package defines names items,
  identifiers or tags (``check_required_items``, ``RELATED_ITEM_IDS``); the launcher's
  slot-1 smoke names everything the launcher takes (``SMOKE_EMPTY_SLOT0``).

``check_sonar_on`` runs the sonar's tool rules on another mod's ``handheldsonar`` (a
variant inherits whichever definition is active), for Mining Sonar Plus.
"""

import copy
import xml.etree.ElementTree as ET
from collections.abc import Iterable, Iterator, Mapping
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
    parse_ints,
    parse_vector,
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
from checks.quality import check_quality, undo_gun_slot, undo_gun_sounds, undo_quality
from checks.utility_arm import undo_paths

ARM_ID = "diverarmprosthetic"
GUN_ID = "diverarm_harpoongun"
KNIFE_ID = "diverarm_knife"
SONAR_ID = "diverarm_sonar"
TOOLS = (GUN_ID, KNIFE_ID, SONAR_ID)
LAUNCHER_ID = "diverarm_flarelauncher"
# The arm's tools in mode order: its own three, the package's shared flashlight, then the
# flare launcher (added after the flashlight, so an arm saved before keeps its modes).
ARM_TOOLS = (*TOOLS, "armflashlight", LAUNCHER_ID)
# The launcher's load: two slots of eight, vanilla's three lights and EK Utility's
# chemlights (by tag) and electro flare (by identifier); nothing depends on EK.
LAUNCHER_SLOTS = 2
LAUNCHER_STACK = 8
LAUNCHER_LOAD = ("flare", "alienflare", "glowstick", "ek_chemlight", "ekutility_electroflare")
VANILLA_LOAD = ("flare", "alienflare", "glowstick")
# The loaded item drawn at the muzzle: vanilla's lights lie along the barrel; EK's are upright
# sprites, turned along it by their own Containable.
LAUNCHER_CONTAINABLES = (VANILLA_LOAD, ("ek_chemlight", "ekutility_electroflare"))
LAUNCHER_UPRIGHT_ROTATION = 90.0
# Sprite pixels from the sprite centre, y up, times the launcher's scale: the gun sprite's bore.
LAUNCHER_ITEMPOS = (80.0, 4.0)
# Components with which the game would fire or throw the launcher itself.
LAUNCHER_FORBIDDEN = ("rangedweapon", "throwable", "projectile")
# Vanilla flare items that produce smoke (tools.xml: flare and alienflare; glowstick and
# EK Utility's chemlights and electro flares emit no smoke).
SMOKE_FLARES = ("flare", "alienflare")
SMOKE_CONDITIONS = (
    {"ison": "true", "targetitemcomponent": "lightcomponent"},
    {"condition": "gt 0"},
)
# Slot 1's smoke runs only while slot 0 is empty: a RequiredItem with these attributes and an
# ``items`` list of everything the launcher's ItemContainer accepts (the game drops a
# RequiredItem naming no identifiers, RelatedItem.cs:461, and checks requireempty before the
# identifiers, RelatedItem.cs:408-411).
SMOKE_EMPTY_SLOT0 = {"type": "contained", "targetslot": "0", "requireempty": "true"}
# RelatedItem's identifier attributes (RelatedItem.cs:248-266): a StatusEffect RequiredItem
# naming none of them is dropped with a console error when the effect loads (RelatedItem.cs:
# 461, StatusEffect.cs:1302-1306), and the effect then runs without it.
RELATED_ITEM_IDS = (
    "items", "item", "identifiers", "tags", "identifier", "tag",
    "excludeditems", "excludeditem", "excludedidentifiers", "excludedtags",
    "excludedidentifier", "excludedtag",
)
VARIANT_BASES = {
    GUN_ID: "harpoongun", KNIFE_ID: "divingknife", SONAR_ID: "handheldsonar"
}
# The DLC Harpoon Gun Arm (DLC Prosthetics.xml:605-636) and its gun (:637-660).
DLC_ARM_ID = "prostheticharpoongun"
DLC_GUN_ID = "prostheticharpoongun_harpoongun"
# The hand is hidden (the 1x1 sprite) only while the harpoon gun or the flare launcher is
# out (both mounted on the forearm).
HIDDEN_HAND_MODES = (1, 5)
# What the arm copies from the DLC arm's look, compared element by element.
LOOK_PARTS = ("Sprite", "Body")
# The worn forearm is the DLC forearm sprite cut at the wrist: its top 54 rows, so its
# rounded end no longer covers the hand, with the origin moved so the sprite's top sits
# where the DLC sprite's does (0.54 x 54 and 0.4 x 73 are both 29 rows from the top).
DLC_FOREARM_RECT = "321,99,21,73"
DLC_FOREARM_ORIGIN = "0.48,0.4"
FOREARM_RECT = "321,99,21,54"
FOREARM_ORIGIN = "0.48,0.54"
# The forearm sprite attributes the cut changes; the rest equal the DLC sprite's.
FOREARM_CUT = ("sourcerect", "origin")
# The inventory icon is the arm itself, the worn forearm, on the atlas the forearm
# sprite uses: a slot draws an InventoryIcon upright, centred on its origin, scaled to
# fit (client Inventory.cs:1996-2034); the whole 73-row forearm reads thinner.
ICON_RECT = FOREARM_RECT
ICON_ORIGIN = "0.5,0.5"
# The wrist sonar is cut from a vanilla atlas, whose path starts here; the arm's forearm
# sprite is on the DLC atlas (a %ModDir path), so the two tell apart by texture alone.
VANILLA_TEXTURE = "content/"
# The wrist sonar shares the forearm sprite's scale and depth attributes, so it is drawn
# at its own scale times the forearm's multipliers, at the forearm's depth.
MOUNT_SHARED = ("inheritlimbdepth", "inheritscale", "ignorelimbscale")
# A hidden sprite (the DLC's 1x1 pattern).
HIDE_RECT = [0, 0, 1, 1]
# The Holdable attributes through which a held item poses the arm: a non-zero holdpos
# or aimpos makes AnimController.DoHoldItem pull the hand to the item (HandIK, the hand
# disabled), and swingamount is added to them (Holdable.cs:1717-1792).
POSE_ATTRIBUTES = ("holdpos", "aimpos", "swingamount")
# What the gun copies from the DLC arm's gun, compared element by element.
GUN_PARTS = (
    "ClearAll", "InventoryIcon", "Sprite", "RangedWeapon", "Holdable", "ItemContainer"
)
FABRICATOR = "fabricator"
# The recipe's one skill: the fabricator's quality level comes only from it (and talents).
SKILLS = [("weapons", "50")]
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
REQUIRED_IDS = (ARM_ID, *TOOLS, LAUNCHER_ID)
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
    atlas_sprites = [sprite for found in dlc_forearms.values() for sprite in found]
    yield from check_arm_icon(mine, atlas_sprites, label)
    for position, wearable in enumerate(children(mine, "Wearable")):
        limb = (attr(wearable, "limbtype") or "").lower()
        ours, dlc = arm_forearms(wearable), dlc_forearms.get(limb, [])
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


def check_arm_icon(
    arm: ET.Element, dlc_forearms: list[ET.Element], label: str
) -> Iterator[str]:
    """Yield a problem unless the arm's icon is the worn forearm on the DLC atlas.

    Args:
        arm: The mod's ``diverarmprosthetic``, its DLC paths undone.
        dlc_forearms: The installed DLC arm's forearm sprites, their paths as written.
        label: How to name the arm in messages.
    """
    icons = children(arm, "InventoryIcon")
    textures = {attr(sprite, "texture") for sprite in dlc_forearms}
    if len(icons) != 1 or len(textures) != 1:
        yield (
            f"{label}: cannot compare its InventoryIcon ({len(icons)}) with the "
            f"atlas of {DLC_ARM_ID}'s forearm sprites "
            f"({sorted(t or '' for t in textures)})"
        )
        return
    icon, atlas = icons[0], textures.pop()
    rect, origin = attr(icon, "sourcerect"), attr(icon, "origin")
    if (
        attr(icon, "texture") != atlas
        or rect_numbers(rect) != rect_numbers(ICON_RECT)
        or (origin or "").replace(" ", "") != ICON_ORIGIN
        or attr(icon, "sheetindex") is not None
    ):
        yield (
            f"{label}: InventoryIcon is texture {attr(icon, 'texture')}, sourcerect "
            f"{rect}, origin {origin}, sheetindex {attr(icon, 'sheetindex')}; want the "
            f"arm itself: {atlas}, sourcerect {ICON_RECT} (the worn forearm), origin "
            f"{ICON_ORIGIN}, no sheetindex"
        )


def mount_sprites(wearable: ET.Element) -> list[ET.Element]:
    """Return a Wearable's wrist sonar sprites.

    They are its sprites on its own forearm limb with a vanilla texture
    (``VANILLA_TEXTURE``), with or without a Conditional.
    """
    limb = (attr(wearable, "limbtype") or "").lower()
    return [
        sprite
        for sprite in children(wearable, "Sprite")
        if (attr(sprite, "limb") or "").lower() == limb
        and (attr(sprite, "texture") or "").replace("\\", "/").lower().startswith(
            VANILLA_TEXTURE
        )
    ]


def arm_forearms(wearable: ET.Element) -> list[ET.Element]:
    """Return a Wearable's forearm sprites (shown in every mode), its wrist sonar aside."""
    mounts = mount_sprites(wearable)
    return [sprite for sprite in forearm_sprites(wearable) if sprite not in mounts]


def without_mounts(arm: ET.Element) -> ET.Element:
    """Return a copy of the arm without its wrist sonar sprites (see ``mount_sprites``).

    The medic arms' arm check wants one forearm sprite and every mode sprite on the
    hand; the wrist sonar is a second sprite on the forearm, checked by ``check_mount``
    instead.
    """
    out = copy.deepcopy(arm)
    for wearable in children(out, "Wearable"):
        for sprite in mount_sprites(wearable):
            wearable.remove(sprite)
    return out


def check_mount(
    arm: ET.Element, sonar: ET.Element | None, label: str
) -> Iterator[str]:
    """Yield problems unless each Wearable draws the wrist sonar in every mode.

    Args:
        arm: The mod's ``diverarmprosthetic``.
        sonar: The installed ``handheldsonar`` (its variant chain merged), or None.
        label: How to name the arm in messages.
    """
    sprites = children(sonar, "Sprite") if sonar is not None else []
    base_rect = rect_numbers(attr(sprites[0], "sourcerect")) if sprites else None
    if base_rect is None:
        yield (
            f"{label}: cannot read the installed {VARIANT_BASES[SONAR_ID]}'s Sprite to "
            "cut the wrist sonar from"
        )
        return
    base_texture = attr(sprites[0], "texture")
    found: list[ET.Element] = []
    for position, wearable in enumerate(children(arm, "Wearable")):
        where = f"{label}: Wearable[{position}]"
        mounts = mount_sprites(wearable)
        if len(mounts) != 1:
            yield (
                f"{where} has {len(mounts)} wrist sonar sprite(s) (a sprite on its "
                "forearm limb with a vanilla Content/ texture), want 1"
            )
            continue
        mount = mounts[0]
        found.append(mount)
        conditionals = children(mount, "Conditional")
        if conditionals:
            yield (
                f"{where} wrist sonar has {len(conditionals)} Conditional(s); want "
                "none, so it is drawn on the wrist in every mode"
            )
        forearms = arm_forearms(wearable)
        siblings = children(wearable, "Sprite")
        if len(forearms) == 1 and siblings.index(mount) < siblings.index(forearms[0]):
            yield (
                f"{where} wrist sonar comes before the forearm sprite, so it is drawn "
                "behind it (a limb's later sprites are drawn in front, client Limb.cs)"
            )
        if (attr(mount, "canbehiddenbyotherwearables") or "").lower() != "false":
            yield (
                f'{where} wrist sonar needs canbehiddenbyotherwearables="false": the '
                "forearm sprite hides other wearables (client Limb.cs:943, 1005)"
            )
        for name in ("hidelimb", "hideotherwearables"):
            if is_true(attr(mount, name)):
                yield f'{where} wrist sonar sets {name}="true"; it hides nothing'
        if len(forearms) == 1:
            for name in MOUNT_SHARED:
                if attr(mount, name) != attr(forearms[0], name):
                    yield (
                        f"{where} wrist sonar has {name}={attr(mount, name)}, the "
                        f"forearm sprite {attr(forearms[0], name)}; want them equal"
                    )
        rect = rect_numbers(attr(mount, "sourcerect"))
        inside = rect is not None and (
            base_rect[0] <= rect[0]
            and base_rect[1] <= rect[1]
            and rect[0] + rect[2] <= base_rect[0] + base_rect[2]
            and rect[1] + rect[3] <= base_rect[1] + base_rect[3]
            and rect[2] > 0
            and rect[3] > 0
        )
        if attr(mount, "texture") != base_texture or not inside:
            yield (
                f"{where} wrist sonar is {attr(mount, 'texture')} "
                f"{attr(mount, 'sourcerect')}; want a crop of the installed "
                f"{VARIANT_BASES[SONAR_ID]}'s sprite, {base_texture} "
                f"{attr(sprites[0], 'sourcerect')}"
            )
        yield from check_mount_size(mount, forearms, where)
    if len(found) == 2:
        a, b = (ET.Element("Sprite", s.attrib) for s in found)
        for sprite in (a, b):
            for key in list(sprite.attrib):
                if key.lower() == "limb":
                    del sprite.attrib[key]
        difference = diff_elements(a, b)
        if difference is not None:
            yield (
                f"{label}: the two wrist sonars differ beyond their limb: "
                f"{difference}"
            )


def check_mount_size(
    mount: ET.Element, forearms: list[ET.Element], where: str
) -> Iterator[str]:
    """Yield a problem when the wrist sonar is longer than the forearm is wide.

    Both sprites share their scale multipliers (``MOUNT_SHARED``), so their scale
    attributes compare directly.
    """
    rect = rect_numbers(attr(mount, "sourcerect"))
    scale = parse_float(attr(mount, "scale") or "1")
    if rect is None or not scale or len(forearms) != 1:
        return
    forearm_rect = rect_numbers(attr(forearms[0], "sourcerect"))
    forearm_scale = parse_float(attr(forearms[0], "scale") or "1")
    if forearm_rect is None or not forearm_scale:
        return
    size, width = max(rect[2], rect[3]) * scale, forearm_rect[2] * forearm_scale
    if size > width:
        yield (
            f"{where} wrist sonar is {size:g} px at its longest, wider than the "
            f"forearm's {width:g} (both at their scale attributes)"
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
        skills = [
            (attr(s, "identifier"), attr(s, "level"))
            for s in children(recipe, "RequiredSkill")
        ]
        if skills != SKILLS:
            yield f"{label}: RequiredSkill is {skills}, want {SKILLS}"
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

    The gun's own quality changes (its kept Quality, the gun slot) are undone first.

    Args:
        gun: The mod's ``diverarm_harpoongun`` as written (not merged).
        dlc_gun: The installed ``prostheticharpoongun_harpoongun`` as written.
        label: How to name the gun in messages.
    """
    bases = [(attr(g, "variantof") or "").lower() for g in (gun, dlc_gun)]
    if bases[0] != bases[1]:
        yield f"{label}: its variantof is not {DLC_GUN_ID}'s"
    mine, theirs = without_paths(strip_beams(gun)), without_paths(dlc_gun)
    # This change's own parts: the kept Quality, the gun slot and the coil sounds (checks/quality.py).
    undo_quality(mine, theirs)
    undo_gun_slot(mine, theirs)
    undo_gun_sounds(mine)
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


def check_sonar(merged: ET.Element, base: ET.Element, label: str) -> Iterator[str]:
    """Yield problems unless the merged sonar works and is worn on the wrist.

    Args:
        merged: ``diverarm_sonar`` merged onto ``base``.
        base: The ``handheldsonar`` it is a variant of.
        label: How to name the sonar in messages.
    """
    sprites = children(merged, "Sprite")
    if len(sprites) != 1 or parse_ints(attr(sprites[0], "sourcerect"), 4) != HIDE_RECT:
        yield (
            f"{label}: want one Sprite, the 1x1 sprite {HIDE_RECT}: the arm draws the "
            "sonar on its wrist, so the held item draws nothing"
        )
    for holdable in children(merged, "Holdable"):
        for name in POSE_ATTRIBUTES:
            value = attr(holdable, name)
            if parse_vector(value or "0,0") != (0.0, 0.0):
                yield (
                    f"{label}: Holdable {name} is {value}; want it absent or 0,0, or "
                    "the arm is held in a pose (AnimController DoHoldItem)"
                )
    icons = children(merged, "InventoryIcon")
    base_icons = children(base, "InventoryIcon")
    if (
        len(icons) != 1
        or len(base_icons) != 1
        or diff_elements(icons[0], base_icons[0]) is not None
    ):
        yield (
            f"{label}: its InventoryIcon is not {VARIANT_BASES[SONAR_ID]}'s; the hand "
            "slot and the tool wheel show the sonar's icon"
        )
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
    yield from check_sonar(merged, base, label)


def item_stack(item: ET.Element) -> int:
    """Return how many of ``item`` stack in an item container (ItemPrefab.MaxStackSize).

    An ItemContainer slot holds the item's ``maxstacksize`` (default 1); the
    ``maxstacksizecharacterinventory`` limit is for a character's own slots.
    """
    value = parse_float(attr(item, "maxstacksize") or "1")
    return int(value or 1)


def check_load(
    items: Mapping[str, ET.Element], ids: Iterable[str], label: str
) -> Iterator[str]:
    """Yield a problem unless each of ``ids`` is defined, lights and stacks to eight.

    Args:
        items: Item definitions by lower-case identifier (the game's, or EK's).
        ids: The identifiers the launcher's Containable names that ``items`` must define.
        label: How to name the launcher in messages.
    """
    for identifier in ids:
        item = items.get(identifier)
        if item is None:
            yield f"{label}: loads {identifier}, which the installed files do not define"
            continue
        if not any(e.tag.lower() == "lightcomponent" for e in item.iter()):
            yield f"{label}: loads {identifier}, which has no LightComponent to light"
        if item_stack(item) < LAUNCHER_STACK:
            yield (
                f"{label}: loads {identifier}, which stacks to {item_stack(item)} in a "
                f"container, under the launcher's {LAUNCHER_STACK}"
            )


def check_launcher(item: ET.Element, index: GameIndex, label: str) -> Iterator[str]:
    """Yield the flare launcher's problems (see the module docstring)."""
    if attr(item, "variantof") is not None:
        yield f"{label}: is a variant; the launcher is its own item"
    yield from check_tool(item, label)
    yield from check_icon(item, label)
    if not is_true(attr(item, "hideinmenus")):
        yield f'{label}: needs hideinmenus="true" (a tool of the arm only)'
    for name in ("isshootable", "requireaimtouse"):
        if not is_true(attr(item, name)):
            yield f'{label}: needs {name}="true" (Lua/flare.lua fires on the aimed release)'
    for component in item:
        if component.tag.lower() in LAUNCHER_FORBIDDEN:
            yield f"{label}: has a {component.tag}; the game would fire or throw it itself"
    containers = children(item, "ItemContainer")
    if len(containers) != 1:
        yield f"{label}: want one ItemContainer, found {len(containers)}"
    else:
        container = containers[0]
        capacity, stack = attr(container, "capacity"), attr(container, "maxstacksize")
        if capacity != str(LAUNCHER_SLOTS) or stack != str(LAUNCHER_STACK):
            yield (
                f"{label}: ItemContainer capacity {capacity}, maxstacksize {stack}; want "
                f"{LAUNCHER_SLOTS} slots of {LAUNCHER_STACK}"
            )
        takes = [split_list(attr(c, "items")) for c in children(container, "Containable")]
        if takes != [list(load) for load in LAUNCHER_CONTAINABLES]:
            yield (
                f"{label}: Containable items {takes}, want "
                f"{[list(load) for load in LAUNCHER_CONTAINABLES]}"
            )
        yield from check_launcher_draw(item, container, label)
    yield from check_load(index.items, VANILLA_LOAD, label)
    yield from check_launcher_smoke(item, index, label)


def _norm_attrs(element: ET.Element) -> dict[str, str]:
    """Return lower-cased attribute names and stripped values."""
    return {key.lower(): value.strip().lower() for key, value in element.attrib.items()}


def flare_emitters(flare: ET.Element) -> list[dict[str, str]]:
    """Return the normalized ParticleEmitter attributes of a flare's LightComponent."""
    out: list[dict[str, str]] = []
    for light in children(flare, "LightComponent"):
        for effect in children(light, "StatusEffect"):
            if (attr(effect, "type") or "").lower() != "onactive":
                continue
            for emitter in children(effect, "ParticleEmitter"):
                out.append(_norm_attrs(emitter))
    return out


def check_launcher_smoke(
    item: ET.Element, index: GameIndex, label: str
) -> Iterator[str]:
    """Yield problems unless the launcher shows vanilla smoke for a held lit shown flare."""
    for component in item:
        if component.tag.lower() == "holdable":
            continue
        for effect in children(component, "StatusEffect"):
            if children(effect, "ParticleEmitter"):
                yield (
                    f"{label}: <{component.tag}> has a particle StatusEffect; flare smoke "
                    "belongs in <Holdable> OnActive so it runs only while held"
                )
    holdables = children(item, "Holdable")
    if len(holdables) != 1:
        return
    effects = [
        effect
        for effect in children(holdables[0], "StatusEffect")
        if children(effect, "ParticleEmitter")
    ]
    launcher_accepts = {
        name.lower() for container in children(item, "ItemContainer") for name in accepted(container)
    }
    want_keys = [(flare_id, slot) for flare_id in SMOKE_FLARES for slot in range(LAUNCHER_SLOTS)]
    by_key: dict[tuple[str, int], ET.Element] = {}
    for effect in effects:
        effect_type = (attr(effect, "type") or "").lower()
        target = (attr(effect, "target") or attr(effect, "targettype") or "").lower()
        targets = split_list(attr(effect, "targets"))
        slot_raw = attr(effect, "targetslot")
        slot = int(slot_raw) if slot_raw is not None and slot_raw.isdigit() else -1
        if effect_type != "onactive":
            yield f'{label}: smoke StatusEffect has type="{effect_type}", want "OnActive"'
        if target != "contained":
            yield f'{label}: smoke StatusEffect has target="{target}", want "Contained"'
        if len(targets) != 1 or targets[0] not in SMOKE_FLARES:
            yield (
                f"{label}: smoke StatusEffect targets {targets}; want one of "
                f"{list(SMOKE_FLARES)} (glowsticks and EK items need no smoke)"
            )
            continue
        key = (targets[0], slot)
        if key not in want_keys:
            yield f"{label}: smoke StatusEffect has unexpected targetslot={slot_raw}"
            continue
        if key in by_key:
            yield f"{label}: duplicate smoke StatusEffect for {targets[0]} slot {slot}"
            continue
        by_key[key] = effect

    for flare_id, slot in want_keys:
        effect = by_key.get((flare_id, slot))
        if effect is None:
            yield f"{label}: missing Holdable OnActive smoke StatusEffect for {flare_id} slot {slot}"
            continue
        where = f"{label}: smoke StatusEffect ({flare_id} slot {slot})"
        if (attr(effect, "comparison") or "").lower() != "and":
            yield f'{where}: wants comparison="And" so both IsOn and Condition must hold'
        conds = [_norm_attrs(c) for c in children(effect, "Conditional")]
        for want_cond in SMOKE_CONDITIONS:
            if want_cond not in conds:
                yield f"{where}: missing Conditional {want_cond}"
        if len(conds) != len(SMOKE_CONDITIONS):
            yield f"{where}: has {len(conds)} Conditionals, want {len(SMOKE_CONDITIONS)}"
        required = [_norm_attrs(r) for r in children(effect, "RequiredItem")]
        if slot == 0:
            if required:
                yield f"{where}: slot 0 should have no RequiredItem, found {required}"
        elif (
            len(required) != 1
            or {k: v for k, v in required[0].items() if k != "items"} != SMOKE_EMPTY_SLOT0
            or set(split_list(required[0].get("items"))) != launcher_accepts
        ):
            yield (
                f"{where}: slot {slot} wants RequiredItem {SMOKE_EMPTY_SLOT0} with items "
                f"{sorted(launcher_accepts)} (everything the launcher takes) so it fires "
                f"only when slot 0 is empty, found {required}"
            )
        flare_def = index.items.get(flare_id)
        if flare_def is None:
            continue
        want_emitters = flare_emitters(flare_def)
        got_emitters = [_norm_attrs(e) for e in children(effect, "ParticleEmitter")]
        if not want_emitters:
            yield f"{where}: installed {flare_id} has no LightComponent ParticleEmitters"
        elif got_emitters != want_emitters:
            yield (
                f"{where}: ParticleEmitters {got_emitters} do not match installed "
                f"{flare_id}'s {want_emitters}"
            )


def check_required_items(defined: Defined) -> Iterator[str]:
    """Yield each StatusEffect RequiredItem in the package's items that names no identifiers.

    The game drops such a RequiredItem with a console error and runs the effect without
    it (``RELATED_ITEM_IDS``).
    """
    for identifier, (source, item, _) in defined.items():
        for effect in item.iter():
            if not isinstance(effect.tag, str) or effect.tag.lower() != "statuseffect":
                continue
            for required in effect:
                if not isinstance(required.tag, str) or required.tag.lower() not in (
                    "requireditem", "requireditems"
                ):
                    continue
                attrs = _norm_attrs(required)
                if not any(split_list(attrs.get(name)) for name in RELATED_ITEM_IDS):
                    yield (
                        f"{source}: {identifier}: a StatusEffect RequiredItem {attrs} names "
                        "no items, identifiers or tags; the game drops it with a console "
                        "error and runs the effect without it"
                    )


def check_launcher_draw(
    item: ET.Element, container: ET.Element, label: str
) -> Iterator[str]:
    """Yield problems unless the launcher draws one loaded item at its muzzle."""
    if attr(item, "spritecolor") is not None:
        yield f"{label}: has a SpriteColor; the launcher is the arm's gun, untinted"
    if is_true(attr(container, "hideitems")) or attr(container, "hideitems") is None:
        yield f'{label}: needs hideitems="false" (the loaded flare is drawn)'
    if parse_vector(attr(container, "itempos")) != LAUNCHER_ITEMPOS:
        yield f"{label}: itempos {attr(container, 'itempos')}, want the muzzle {LAUNCHER_ITEMPOS}"
    interval = parse_vector(attr(container, "iteminterval"))
    if interval not in (None, (0.0, 0.0)):
        yield f"{label}: iteminterval {interval} spreads a stack; every item sits at the muzzle"
    if not is_true(attr(container, "itemsuseinventoryplacement")):
        yield f'{label}: needs itemsuseinventoryplacement="true" (each slot its own depth)'
    depths = [parse_float(part) for part in (attr(container, "containedspritedepths") or "").split(",")]
    sprites = children(item, "Sprite")
    own = parse_float(attr(sprites[0], "depth")) if len(sprites) == 1 else None
    if (
        len(depths) != LAUNCHER_SLOTS or None in depths or own is None
        or not own < depths[0] < depths[1]
    ):
        yield (
            f"{label}: containedspritedepths {depths}; want the first slot's in front of the "
            f"second's, both behind the launcher's {own}"
        )
    for containable in children(container, "Containable"):
        upright = split_list(attr(containable, "items")) == list(LAUNCHER_CONTAINABLES[1])
        rotation = parse_float(attr(containable, "rotation")) or 0.0
        if rotation != (LAUNCHER_UPRIGHT_ROTATION if upright else 0.0):
            yield f"{label}: Containable {attr(containable, 'items')} rotation {rotation}"
        for name in ("hide", "itempos"):
            if attr(containable, name) is not None:
                yield f"{label}: Containable {attr(containable, 'items')} sets {name}"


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
    yield from check_quality((ARM_ID, *TOOLS, LAUNCHER_ID), defined, index)
    yield from check_required_items(defined)
    if ARM_ID in defined:
        source, arm, _ = defined[ARM_ID]
        label = f"{source}: {ARM_ID}"
        yield from check_arm(without_mounts(arm), label, ARM_TOOLS, HIDDEN_HAND_MODES)
        yield from check_arm_extras(arm, label)
        dlc_arm = index.items.get(DLC_ARM_ID)
        if dlc_arm is None:
            yield f"{label}: the installed game has no {DLC_ARM_ID} to look like"
        else:
            yield from check_look(arm, dlc_arm, label)
        try:
            sonar = resolve_item(VARIANT_BASES[SONAR_ID], index.items)
        except MergeError as err:
            yield f"{label}: cannot resolve {VARIANT_BASES[SONAR_ID]}: {err}"
        else:
            yield from check_mount(arm, sonar, label)
        yield from check_recipe(arm, index, label)

    if LAUNCHER_ID in defined:
        source, item, _ = defined[LAUNCHER_ID]
        yield from check_launcher(item, index, f"{source}: {LAUNCHER_ID}")
        yield from check_paths(item, source, game_dir, mod_dir, index)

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
            yield from check_sonar(merged, base, label)
        yield from check_paths(merged, source, game_dir, mod_dir, index)
