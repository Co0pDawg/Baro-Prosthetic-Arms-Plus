"""The medic arms' checks: the Medic Arm, the Advanced Medic Arm and their tools.

Carried over from the Medic Arm checker, on the shared engine:

* each arm has exactly one ItemContainer whose ``spawnwithid`` is its three tools in
  mode order and whose capacity equals that count, and two Wearables (left forearm,
  then right), each with the forearm sprite and exactly one sprite per mode 0..N, on
  that Wearable's own hand and conditional on the SwappableProsthetic; the hand is
  hidden (a 1x1 sprite) in the saw and syringe gun modes and shown in the others;
* each tool, merged onto its parent the way the game merges variants (a variant of a
  variant onto its parent's merged definition), has the ``OnNotContained`` Remove
  effect, exactly one Body (any radius zeroed), exactly one holdable-type component
  (Holdable, MeleeWeapon or Throwable) whose slots are exactly ``RightHand,LeftHand``
  and whose grip falls on the sprite, no other slots attribute, and none of the
  parent's PreferredContainer, Deconstruct, Fabricate, Price, Quality or Upgrade;
* the merged bone saw keeps what amputation needs (``UseInHealthInterface`` and
  ``RequireAmputableLimb`` true, and a MeleeWeapon whose OnTreatment effects apply the
  ``amputation`` affliction with a positive strength), has a Body that covers its
  sprite (a melee weapon hits only with its body), and is held like the installed arm
  blade's extended blade; the merged syringe gun keeps its RangedWeapon and a
  Containable that accepts ``syringe`` after its exclusions; the merged advanced
  syringe gun also keeps the two-slot syringe container (capacity 2, stacks of 8) and
  the parent's RangedWeapon skill requirements, and has no StatusHUD (the arm carries
  the scanner); each gun is held on its pistol grip, which already puts the gun's back
  over the forearm with the hand hidden; the pouch has one ItemContainer of capacity 1
  that accepts a medicine tag and refuses tools and weapons, and an InventoryIcon (the
  hand slot and the tool wheel show it; the path check fits it to its texture);
* ``medicarm_bonesaw`` is a variant of ``bonesaw``, ``medicarm_syringegun`` of
  ``syringegun`` (not the advanced one), ``medicarm_advancedsyringegun`` of
  ``advancedsyringegun``, and the pouch is no variant;
* the Advanced Medic Arm equals the Medic Arm except for its identifier, its tint
  (both colours set, equal, and not the base arm's), its Price (base price = the two
  ingredients' base prices summed and rounded down to 100, ``sold="false"``, no store
  entry), its Fabricate ingredients and fabricator (one Medic Arm and one advanced
  syringe gun at a medical fabricator, no ``requiresrecipe``), its Deconstruct output
  (one Medic Arm), its tools (the advanced syringe gun in mode 2) and its health
  scanner (exactly one StatusHUD drawn while worn, with no power setting; the Medic
  Arm has none): everything else is compared element by element, so the two arms
  cannot drift apart;
* each arm's light: each Wearable's forearm sprite holds exactly one LightComponent
  and the arm has no other, with no ``powerconsumption`` (no battery), the
  flashlight's colour and directional cone, ``InheritParentIsActive="false"``, not on
  by default, an ``OnNotContained`` effect that switches it off on the floor, and a
  range of at most 60% of the installed flashlight's; and exactly one CustomInterface,
  not selectable and drawn while the arm is worn, whose one TickBox is bound to the
  lights' ``IsOn`` (``targetitemcomponent="LightComponent"``,
  ``ContinuousSignal="false"``) with a label the mod's texts define, and no element
  with a keybind;
* the utility arm carries the same light (Items/utilityarm.xml, intended change 4):
  the override and the DLC's worn variant merged onto it pass the light rules above,
  and the override's lights and tick box equal the Medic Arm's.
"""

import copy
import xml.etree.ElementTree as ET
from collections.abc import Iterator, Mapping, Sequence
from pathlib import Path

from checks.engine import (
    HOLDABLE_TYPES,
    ONE_HANDED_SLOTS,
    GameIndex,
    MergeError,
    attr,
    check_grip,
    check_paths,
    children,
    diff_elements,
    has_remove_on_not_contained,
    is_true,
    merge_variant,
    mode_conditional,
    parse_float,
    parse_ints,
    parse_vector,
    grip_point,
    resolve_item,
    sprite_frame,
    sprite_mode,
    split_list,
    store_ids,
)
from checks.utility_arm import ARM_ID as UTILITY_ARM_ID
from checks.utility_arm import DAMAGED_ARM_ID as UTILITY_DAMAGED_ID

ARM_ID = "medicarmprosthetic"
ADV_ARM_ID = "medicarmprosthetic_advanced"
SAW_ID = "medicarm_bonesaw"
GUN_ID = "medicarm_syringegun"
ADV_GUN_ID = "medicarm_advancedsyringegun"
POUCH_ID = "medicarm_pouch"
TOOLS = (SAW_ID, GUN_ID, POUCH_ID)
ADV_TOOLS = (SAW_ID, ADV_GUN_ID, POUCH_ID)
# Each arm and its tools in mode order.
ARMS = {ARM_ID: TOOLS, ADV_ARM_ID: ADV_TOOLS}
ALL_TOOLS = (SAW_ID, GUN_ID, ADV_GUN_ID, POUCH_ID)
MOD_IDS = (ARM_ID, ADV_ARM_ID, *ALL_TOOLS)
# The saw stays a bone saw for amputation. The Medic Arm's gun is the regular syringe
# gun; only the Advanced Medic Arm, made from an advanced syringe gun (a doctor talent
# item), carries the advanced one.
ADV_PARENT = "advancedsyringegun"
VARIANT_BASES = {SAW_ID: "bonesaw", GUN_ID: "syringegun", ADV_GUN_ID: ADV_PARENT}
# The advanced syringe gun's ItemContainer (medic_talent_items.xml:277): two slots,
# stacks of 8.
ADV_GUN_CAPACITY = "2"
ADV_GUN_STACK = "8"
# The Advanced Medic Arm: made at a medical fabricator from one Medic Arm and one
# advanced syringe gun, deconstructed into one Medic Arm; its base price is the two
# ingredients' summed and rounded down to this step. Everything else equals the
# Medic Arm (see check_advanced_arm).
ADV_FABRICATOR = "medicalfabricator"
ADV_INGREDIENTS = [(ARM_ID, 1), (ADV_PARENT, 1)]
ADV_DECONSTRUCT = [(ARM_ID, 1)]
PRICE_STEP = 100
TINT_ATTRIBUTES = ("inventoryiconcolor", "spritecolor")
WEARABLE_LIMBS = ("leftforearm", "rightforearm")
# What each Wearable needs to go on as an arm prosthetic, as the DLC arms have it
# (DLC Prosthetics.xml:331, 347): the limbs it replaces, and its side's prosthetic
# slot (without it the arm can only be carried in an Any slot).
WEARABLE_PROSTHETIC = {
    "leftforearm": (["leftforearm", "lefthand"], "lefthandprosthetic"),
    "rightforearm": (["rightforearm", "righthand"], "righthandprosthetic"),
}
CLEARED = (
    "preferredcontainer", "deconstruct", "fabricate", "price", "quality", "upgrade"
)
# Item.ApplyTreatment (Item.cs:3806-3866) returns early unless UseInHealthInterface;
# RequireAmputableLimb makes the health UI target an amputable limb; the amputation
# itself is the component's OnTreatment StatusEffects (prosthetics.xml:176-178).
SAW_ITEM_FLAGS = ("useinhealthinterface", "requireamputablelimb")
AMPUTATION = "amputation"
SYRINGE_TAG = "syringe"
# What the medic uniforms accept (medic_gear.xml:67) and what the pouch must refuse.
MEDICINE_TAGS = ("medical", "chem")
POUCH_REFUSED = ("tool", "weapon")
# A melee weapon hits only through its body's collisions and takes its damage range
# from the body (MeleeWeapon.cs:38, 140-144). The body is centred on the sprite
# origin (Item.Draw passes the origin to body.Draw), so it must cover most of the
# saw's sprite around that point: the arm blade's 100x20 covers its 97x19 sprite.
BODY_COVER_X = 0.9
BODY_COVER_Y = 0.6
# The saw is held like the arm blade's extended blade (DLC Prosthetics.xml:283-300):
# these MeleeWeapon values must equal the merged armblade_blade's, with the game's
# defaults when absent (Holdable.cs: controlpose false, EquipRotationDegrees 90,
# EquipRotationDuration 0.15, the rest 0).
BLADE_ID = "armblade_blade"
HOLD_DEFAULTS = {
    "aimpos": "0,0",
    "holdangle": "0",
    "aimangle": "0",
    "equiprotationdegrees": "90",
    "equiprotationduration": "0.15",
    "controlpose": "false",
}
# Where the hand holds the saw sprite (pixels from its top-left): just past the
# D-shaped handle (decoded sprite: the handle fills x 0-33, rows 1-30; the blade
# starts at x 34), at the handle's vertical middle. The item is held at the hand's
# centre and the hand sprite is hidden in saw mode, so the whole handle then sits
# inside the forearm and only the blade shows (a grip on the handle's bar, (8, 21),
# left the saw a hand's length past the arm). A handle is relative to its item's own
# origin (the body centre), so the saw's cannot equal the blade's; the grip point it
# gives is pinned instead (handle y is up).
SAW_GRIP = (40.0, 16.0)
GRIP_TOLERANCE = 1.0
# The hand is hidden (the DLC's 1x1 pattern) in the saw and syringe gun modes, where
# the tool joins the forearm itself, and shown in the bare hand and pouch modes.
HIDDEN_HAND_MODES = (1, 2)
HIDE_RECT = [0, 0, 1, 1]
# With the hand hidden a held item still sits at the hand's centre. Each gun is held on
# its pistol grip, as before the hand was hidden: that grip already puts about 22 drawn
# px of the gun (at scale 0.3) behind the hand's centre, over the forearm, as the DLC's
# harpoon gun arm puts 23 px of its gun (prostheticharpoongun_harpoongun). The grips:
# vanilla's primary handle1 on the regular gun, and the same grip point on the advanced
# gun's sprite (a Holdable's handle is in sprite pixels).
GUN_PISTOL_GRIPS = {GUN_ID: (0.0, -7.0), ADV_GUN_ID: (-3.0, -13.5)}
HANDLE_TOLERANCE = 0.5
# The Advanced Medic Arm's health scanner: the advanced syringe gun's StatusHUD
# (medic_talent_items.xml:282) on the arm, drawn while it is worn.
SCANNER = "statushud"
POWER_ATTRIBUTES = ("powerconsumption", "minvoltage")
# The arm light: no stronger than this share of the vanilla flashlight's
# range (tools.xml, flashlight). A LightComponent's range defaults to 100
# (LightComponent.cs:43).
FLASHLIGHT_ID = "flashlight"
LIGHT_RANGE_SHARE = 0.6
DEFAULT_LIGHT_RANGE = "100"
# The flashlight's beam (tools.xml, flashlight): its colour and a directional cone.
LIGHT_COLOR = (0.5, 0.5, 0.5, 1.0)
# What this part adds: six new items, and no <Override>.
REQUIRED_IDS = MOD_IDS
OVERRIDE_IDS: tuple[str, ...] = ()

# (mod-relative file name, element, is an <Override>) by lower-case identifier.
Defined = Mapping[str, tuple[str, ET.Element, bool]]


def check_arm(
    arm: ET.Element,
    label: str,
    tools: Sequence[str],
    hidden_modes: Sequence[int] = HIDDEN_HAND_MODES,
) -> Iterator[str]:
    """Yield the arm problems: one container, capacity, Wearables and modes.

    Args:
        arm: One of the mod's arm items.
        label: How to name the arm in messages.
        tools: The arm's tool ids in mode order.
        hidden_modes: The modes whose hand sprite is the 1x1 sprite that hides the hand
            (the medic arms': 1 and 2; the Diver's Arm uses this check too).
    """
    containers = children(arm, "ItemContainer")
    if len(containers) != 1:
        # SwappableProsthetic takes every contained item of every ItemContainer as a
        # tool (Item.cs:1153-1175), so a second container would add modes.
        yield f"{label}: expected exactly one ItemContainer, found {len(containers)}"
        return
    ids = split_list(attr(containers[0], "spawnwithid"))
    if ids != list(tools):
        # Mode N is the N-th contained tool (SwappableProsthetic.cs:32, 203-252).
        yield (
            f"{label}: spawnwithid is {','.join(ids)}, want {','.join(tools)} "
            "(the three tools in mode order, each once)"
        )
    capacity = attr(containers[0], "capacity")
    if capacity != str(len(ids)):
        yield f"{label}: capacity {capacity} but {len(ids)} spawnwithid ids"
    wearables = children(arm, "Wearable")
    limbs = [(attr(w, "limbtype") or "").lower() for w in wearables]
    if tuple(limbs) != WEARABLE_LIMBS:
        yield f"{label}: Wearable limbtypes are {limbs}, want {list(WEARABLE_LIMBS)}"
    swappables = children(arm, "SwappableProsthetic")
    if len(swappables) != 1:
        # Without it the arm never switches tools (SwappableProsthetic.cs).
        yield f"{label}: want one SwappableProsthetic, found {len(swappables)}"
    for position, (wearable, limb) in enumerate(zip(wearables, limbs)):
        if limb not in WEARABLE_PROSTHETIC:
            continue
        replaces, slot = WEARABLE_PROSTHETIC[limb]
        found = split_list(attr(wearable, "prostheticslimbtypes"))
        if found != replaces:
            yield (
                f"{label}: Wearable[{position}] prostheticslimbtypes is {found}, "
                f"want {replaces}"
            )
        slots = split_list(attr(wearable, "slots"))
        if slot not in slots:
            yield (
                f"{label}: Wearable[{position}] slots {slots} lack {slot}, so the arm "
                "cannot be worn as a prosthetic"
            )
    for position, wearable in enumerate(wearables):
        sprites = children(wearable, "Sprite")
        modes = [sprite_mode(s) for s in sprites]
        forearms = [
            s for s, m in zip(sprites, modes)
            if m is None and (attr(s, "limb") or "").lower() == limbs[position]
        ]
        if len(forearms) != 1:
            yield (
                f"{label}: Wearable[{position}] has {len(forearms)} forearm sprites "
                "without a mode, want 1"
            )
        for mode in range(len(ids) + 1):
            if modes.count(mode) != 1:
                yield (
                    f"{label}: Wearable[{position}] has {modes.count(mode)} sprites "
                    f"for mode {mode}, want 1"
                )
        hand = limbs[position].replace("forearm", "hand")
        for sprite, mode in zip(sprites, modes):
            if mode is None:
                continue
            if (attr(sprite, "limb") or "").lower() != hand:
                yield (
                    f"{label}: Wearable[{position}] mode {mode} sprite is on limb "
                    f"{attr(sprite, 'limb')}, want {hand}"
                )
            conditional = mode_conditional(sprite)
            target = None
            if conditional is not None:
                target = attr(conditional, "targetitemcomponent")
            if (target or "").lower() != "swappableprosthetic":
                yield (
                    f"{label}: Wearable[{position}] mode {mode} sprite's Conditional "
                    f'has targetitemcomponent="{target}", want SwappableProsthetic'
                )
            hidden = parse_ints(attr(sprite, "sourcerect"), 4) == HIDE_RECT
            if hidden != (mode in hidden_modes):
                want = "hides" if mode in hidden_modes else "shows"
                yield (
                    f"{label}: Wearable[{position}] mode {mode} sprite has sourcerect "
                    f'"{attr(sprite, "sourcerect")}"; the hand {want} in this mode '
                    f"(the 1x1 sprite {HIDE_RECT} hides it in modes "
                    f"{list(hidden_modes)})"
                )
        extra = len(sprites) - len(forearms) - sum(
            1 for m in modes if m is not None and 0 <= m <= len(ids)
        )
        if extra:
            yield (
                f"{label}: Wearable[{position}] has {extra} sprite(s) that are neither "
                f"the forearm nor a mode 0..{len(ids)} hand sprite"
            )


def forearm_sprites(wearable: ET.Element) -> list[ET.Element]:
    """Return a Wearable's sprites on its own forearm limb shown in every mode."""
    limb = (attr(wearable, "limbtype") or "").lower()
    return [
        sprite
        for sprite in children(wearable, "Sprite")
        if sprite_mode(sprite) is None
        and (attr(sprite, "limb") or "").lower() == limb
    ]


def light_ranges(item: ET.Element | None) -> list[float]:
    """Return the range of every LightComponent anywhere in an item."""
    if item is None:
        return []
    ranges = []
    for element in item.iter():
        if element.tag.lower() == "lightcomponent":
            value = parse_float(attr(element, "range") or DEFAULT_LIGHT_RANGE)
            if value is not None:
                ranges.append(value)
    return ranges


def switches_off_on_the_floor(light: ET.Element) -> bool:
    """Tell whether a light has an OnNotContained effect setting IsOn false on This.

    The effect fires only while the item is in no inventory (Item.cs:2758), and This
    reaches every component with an IsOn, both lights included (Item.cs:2450-2456).
    """
    for effect in children(light, "StatusEffect"):
        if (attr(effect, "type") or "").lower() != "onnotcontained":
            continue
        if (attr(effect, "targettype") or "").lower() != "this":
            continue
        if (attr(effect, "ison") or "").strip().lower() == "false":
            return True
    return False


def check_light(
    arm: ET.Element, label: str, mod_keys: set[str], flashlight: ET.Element | None
) -> Iterator[str]:
    """Yield the light problems: the arm's lights and their tick box.

    Args:
        arm: One of the mod's arm items.
        label: How to name the arm in messages.
        mod_keys: The text keys the mod's Text files define.
        flashlight: The installed vanilla flashlight, or None.
    """
    wearables = children(arm, "Wearable")
    for position, wearable in enumerate(wearables):
        forearms = forearm_sprites(wearable)
        if len(forearms) != 1:
            continue  # check_arm reports it
        lights = children(forearms[0], "LightComponent")
        where = f"{label}: Wearable[{position}] forearm sprite"
        if len(lights) != 1:
            # The Wearable moves a sprite's light with that sprite's limb, and a second
            # light in one sprite is added twice (Wearable.cs:484-495).
            yield f"{where} has {len(lights)} LightComponents, want 1"
            continue
        light = lights[0]
        if attr(light, "powerconsumption") is not None:
            yield (
                f'{where}: the light has powerconsumption="'
                f'{attr(light, "powerconsumption")}"; the arm light needs no battery'
            )
        if (attr(light, "inheritparentisactive") or "").strip().lower() != "false":
            # Otherwise the Wearable's activation switches it on at every equip
            # (ItemComponent.cs:96-112, Wearable.cs:310, LightComponent.cs:301-306).
            yield f'{where}: the light needs InheritParentIsActive="false"'
        if is_true(attr(light, "ison")):
            yield f"{where}: the light is on by default; it starts off"
        if not switches_off_on_the_floor(light):
            yield (
                f"{where}: the light has no OnNotContained StatusEffect setting IsOn "
                'to "false" on This, so a dropped arm would keep shining '
                "(LightComponent.cs:445-451)"
            )
        color = attr(light, "lightcolor")
        parts = [parse_float(part.strip()) for part in (color or "").split(",")]
        if tuple(parts) != LIGHT_COLOR:
            want = ",".join(f"{v:g}" for v in LIGHT_COLOR)
            yield (
                f"{where}: the light's lightcolor is {color!r}, want the flashlight's "
                f"{want}"
            )
        if not is_true(attr(light, "directional")):
            yield (
                f'{where}: the light needs directional="true", a cone like the '
                "flashlight's"
            )
        allowed = light_ranges(flashlight)
        mine = parse_float(attr(light, "range") or DEFAULT_LIGHT_RANGE)
        if not allowed:
            yield (
                f"{label}: the installed game has no {FLASHLIGHT_ID} light to compare "
                "with"
            )
        elif mine is None or mine > max(allowed) * LIGHT_RANGE_SHARE:
            shown = attr(light, "range") or f"{DEFAULT_LIGHT_RANGE} (the default)"
            yield (
                f"{where}: the light's range is {shown}, more than "
                f"{LIGHT_RANGE_SHARE:.0%} of the {FLASHLIGHT_ID}'s {max(allowed):g}"
            )
    total = sum(1 for e in arm.iter() if e.tag.lower() == "lightcomponent")
    if total != len(wearables):
        yield (
            f"{label}: {total} LightComponents, want one per Wearable, each in its "
            "forearm sprite (a light elsewhere has no limb to shine from while worn)"
        )
    interfaces = children(arm, "CustomInterface")
    if len(interfaces) != 1:
        yield (
            f"{label}: want one CustomInterface (the light's tick box), found "
            f"{len(interfaces)}"
        )
        return
    interface = interfaces[0]
    if (attr(interface, "canbeselected") or "").strip().lower() != "false":
        # A selected item's CustomInterface can claim the fire-mode keys from the arm
        # (client SwappableProsthetic.cs:78-86).
        yield f'{label}: the CustomInterface needs canbeselected="false"'
    if not is_true(attr(interface, "drawhudwhenequipped")):
        yield f'{label}: the CustomInterface needs drawhudwhenequipped="true"'
    for element in interface:
        if attr(element, "keybind") is not None:
            yield (
                f"{label}: CustomInterface <{element.tag} "
                f'keybind="{attr(element, "keybind")}"> would take a key'
            )
    ticks = children(interface, "TickBox")
    bound = [t for t in ticks if (attr(t, "propertyname") or "").lower() == "ison"]
    if len(ticks) != 1 or len(bound) != 1:
        yield (
            f"{label}: want one TickBox bound to IsOn (propertyname), found "
            f"{len(ticks)} TickBox(es), {len(bound)} bound"
        )
        return
    tick = bound[0]
    target = attr(tick, "targetitemcomponent") or ""
    if target.lower() != "lightcomponent":
        yield (
            f'{label}: the TickBox targetitemcomponent is "{target}", want '
            "LightComponent"
        )
    if (attr(tick, "continuoussignal") or "").strip().lower() != "false":
        # A continuous tick box never writes its property (CustomInterface.cs:412-421).
        yield f'{label}: the TickBox needs ContinuousSignal="false" to set IsOn'
    key = (attr(tick, "text") or "").lower()
    if key not in mod_keys:
        yield (
            f'{label}: the TickBox label "{attr(tick, "text")}" is not in the '
            "mod's texts"
        )


def light_parts(arm: ET.Element) -> list[ET.Element]:
    """Return an arm's forearm-sprite lights, by Wearable, then its interfaces."""
    lights = [
        light
        for wearable in children(arm, "Wearable")
        for sprite in forearm_sprites(wearable)
        for light in children(sprite, "LightComponent")
    ]
    return lights + children(arm, "CustomInterface")


def check_utility_light(
    defined: Defined,
    index: GameIndex,
    mod_keys: set[str],
    flashlight: ET.Element | None,
) -> Iterator[str]:
    """Yield the light problems of the utility arm, which carries the medic arms' light.

    The override and the DLC's worn variant merged onto it (the variant redefines
    both Wearables, DLC Prosthetics.xml:361-406) get the light rules of
    :func:`check_light`; the override's lights and tick box must equal the Medic
    Arm's. Nothing when the package has no utility arm override.

    Args:
        defined: Every item the registered Item files define.
        index: The game index.
        mod_keys: The text keys the mod's Text files define.
        flashlight: The installed vanilla flashlight, or None.
    """
    if UTILITY_ARM_ID not in defined:
        return
    source, utility, _ = defined[UTILITY_ARM_ID]
    yield from check_light(utility, f"{source}: {UTILITY_ARM_ID}", mod_keys, flashlight)
    damaged = index.items.get(UTILITY_DAMAGED_ID)
    if damaged is not None:  # checks/utility_arm.py names a missing variant
        label = f"{source}: {UTILITY_DAMAGED_ID} (merged)"
        try:
            merged = merge_variant(utility, damaged)
        except MergeError as err:
            yield f"{label}: cannot reproduce the merge: {err}"
        else:
            yield from check_light(merged, label, mod_keys, flashlight)
    if ARM_ID not in defined:
        return
    mine, theirs = light_parts(utility), light_parts(defined[ARM_ID][1])
    if [e.tag for e in mine] != [e.tag for e in theirs]:
        yield (
            f"{source}: {UTILITY_ARM_ID}: its lights and tick box "
            f"{[e.tag for e in mine]} are not the {ARM_ID}'s {[e.tag for e in theirs]}"
        )
        return
    for ours, medic in zip(mine, theirs):
        difference = diff_elements(ours, medic)
        if difference is not None:
            yield (
                f"{source}: {UTILITY_ARM_ID}: <{ours.tag}> differs from the "
                f"{ARM_ID}'s: {difference}"
            )


def check_tool(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield the tool problems (see the module docstring) of a merged tool."""
    if not has_remove_on_not_contained(merged):
        yield f"{label}: no OnNotContained StatusEffect with <Remove/> on This"
    bodies = children(merged, "Body")
    if len(bodies) != 1:
        # Holdable.Equip and AnimController.HoldItem return early without a body
        # (Holdable.cs:723-731), so the tool would not be placed in the hand.
        yield (
            f"{label}: want one Body, found {len(bodies)} (a held item without one "
            "is not placed in the hand)"
        )
    for body in bodies:
        radius = attr(body, "radius")
        if radius is not None and radius != "0":
            yield (
                f'{label}: merged Body keeps radius="{radius}"; zero it '
                '(radius="0"), or the box becomes a capsule'
            )
    holdables = [c for c in merged if c.tag.lower() in HOLDABLE_TYPES]
    found = [(c.tag, attr(c, "slots")) for c in holdables]
    if len(holdables) != 1 or attr(holdables[0], "slots") != ONE_HANDED_SLOTS:
        yield (
            f"{label}: want exactly one Holdable, MeleeWeapon or Throwable with "
            f"slots={ONE_HANDED_SLOTS}, found {found}"
        )
    if len(holdables) == 1:
        yield from check_grip(merged, holdables[0], label)
    for component in merged:
        slots = attr(component, "slots")
        if slots is not None and slots != ONE_HANDED_SLOTS:
            yield f'{label}: <{component.tag} slots="{slots}"> survives the merge'
    yield from check_contained_requirements(merged, label)
    for name in CLEARED:
        for leftover in children(merged, name):
            yield (
                f"{label}: the parent's <{leftover.tag}> survives; "
                "list it in ClearAll"
            )


def check_contained_requirements(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem for a contained-item requirement the tool cannot hold.

    A component with ``<RequiredItems type="Contained">`` works only with such an
    item inside (ItemComponent.cs:845); the tool's own
    Containables, exclusions removed, must accept at least one of them.
    """
    takes = {item for c in children(merged, "ItemContainer") for item in accepted(c)}
    for component in merged:
        for required in component:
            if required.tag.lower() not in ("requireditems", "requireditem"):
                continue
            if (attr(required, "type") or "").lower() != "contained":
                continue
            if is_true(attr(required, "optional")):
                continue
            wants = split_list(attr(required, "items") or attr(required, "identifiers"))
            if not set(wants) & takes:
                yield (
                    f"{label}: <{component.tag}> needs a contained {wants}, but the "
                    f"tool's containers accept only {sorted(takes)}"
                )


def check_saw(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield problems unless the merged saw keeps what amputation needs."""
    for flag in SAW_ITEM_FLAGS:
        if not is_true(attr(merged, flag)):
            yield f'{label}: item attribute {flag} is "{attr(merged, flag)}", want true'
    weapons = children(merged, "MeleeWeapon")
    if len(weapons) != 1:
        yield (
            f"{label}: want one MeleeWeapon (it carries the amputation), "
            f"found {len(weapons)}"
        )
        return
    strengths = [
        parse_float(attr(affliction, "strength") or attr(affliction, "amount"))
        for effect in children(weapons[0], "StatusEffect")
        if (attr(effect, "type") or "").lower() == "ontreatment"
        for affliction in children(effect, "Affliction")
        if (attr(affliction, "identifier") or "").lower() == AMPUTATION
    ]
    if not strengths:
        yield (
            f"{label}: the MeleeWeapon has no OnTreatment StatusEffect applying "
            f"the {AMPUTATION} affliction"
        )
    elif not any(s is not None and s > 0 for s in strengths):
        yield (
            f"{label}: the MeleeWeapon's OnTreatment {AMPUTATION} has strength "
            f"{strengths}, want a positive strength"
        )
    yield from check_saw_body(merged, label)


def overlap(low: float, high: float, length: float) -> float:
    """Return the share of [0, length] that [low, high] covers."""
    return max(0.0, min(high, length) - max(low, 0.0)) / length


def check_saw_body(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem unless the saw's Body covers its sprite around the origin."""
    frame = sprite_frame(merged)
    bodies = children(merged, "Body")
    if frame is None or len(bodies) != 1:
        yield f"{label}: cannot read the saw's sprite and one Body to compare them"
        return
    width, height, origin_x, origin_y = frame
    body_w = parse_float(attr(bodies[0], "width")) or 0.0
    body_h = parse_float(attr(bodies[0], "height")) or 0.0
    cover_x = overlap(origin_x - body_w / 2, origin_x + body_w / 2, width)
    cover_y = overlap(origin_y - body_h / 2, origin_y + body_h / 2, height)
    if cover_x < BODY_COVER_X or cover_y < BODY_COVER_Y:
        yield (
            f"{label}: the Body {body_w:g}x{body_h:g}, centred on the sprite origin, "
            f"covers {cover_x:.0%} of the saw's length and {cover_y:.0%} of its "
            f"height, want at least {BODY_COVER_X:.0%} and {BODY_COVER_Y:.0%} (a "
            "melee weapon hits only with its body, MeleeWeapon.cs:140-144)"
        )


def hold_value(weapon: ET.Element, name: str) -> object:
    """Return a MeleeWeapon holding value, with the game's default, for comparing."""
    value = attr(weapon, name) or HOLD_DEFAULTS[name]
    if name == "controlpose":
        return is_true(value)
    if name == "aimpos":
        return parse_vector(value)
    return parse_float(value)


def check_saw_hold(saw: ET.Element, blade: ET.Element, label: str) -> Iterator[str]:
    """Yield problems where the merged saw is not held like the merged arm blade.

    Args:
        saw: ``medicarm_bonesaw`` merged onto ``bonesaw``.
        blade: The installed ``armblade_blade`` merged onto its parent.
        label: How to name the saw in messages.
    """
    saw_weapons = children(saw, "MeleeWeapon")
    blade_weapons = children(blade, "MeleeWeapon")
    if len(saw_weapons) != 1 or len(blade_weapons) != 1:
        yield f"{label}: cannot compare the MeleeWeapon with {BLADE_ID}'s"
        return
    for name in HOLD_DEFAULTS:
        mine = hold_value(saw_weapons[0], name)
        theirs = hold_value(blade_weapons[0], name)
        if mine != theirs:
            yield (
                f"{label}: MeleeWeapon {name} is {mine}, the arm blade's "
                f"({BLADE_ID}) is {theirs}"
            )
    handle1 = parse_vector(attr(saw_weapons[0], "handle1"))
    handle2 = parse_vector(attr(saw_weapons[0], "handle2")) or handle1
    grip = grip_point(saw, saw_weapons[0])
    if handle1 is None or grip is None or handle2 != handle1:
        yield f"{label}: want handle1, handle2 equal to it, and a readable sprite"
        return
    if max(abs(grip[0] - SAW_GRIP[0]), abs(grip[1] - SAW_GRIP[1])) > GRIP_TOLERANCE:
        yield (
            f"{label}: the hand grips sprite point ({grip[0]:.3g}, {grip[1]:.3g}), "
            f"want {SAW_GRIP}, just past the D-shaped handle so the handle sits inside "
            "the forearm (origin plus handle1 divided by the item's scale, y up: a "
            "MeleeWeapon's handle is in drawn pixels)"
        )


def excluded_items(containable: ET.Element) -> list[str]:
    """Return a Containable's excluded tags or ids (RelatedItem.cs:260-268)."""
    for name in (
        "excludeditems", "excludeditem", "excludedidentifiers", "excludedtags",
        "excludedidentifier", "excludedtag",
    ):
        value = attr(containable, name)
        if value is not None:
            return split_list(value)
    return []


def accepted(container: ET.Element) -> list[str]:
    """Return what a container's Containables accept, their exclusions removed.

    A Containable's exclusions win over its ``items`` (RelatedItem.cs:172-194).
    """
    out: list[str] = []
    for containable in children(container, "Containable"):
        excluded = set(excluded_items(containable))
        items = split_list(attr(containable, "items"))
        out.extend(item for item in items if item not in excluded)
    return out


def check_gun(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield problems unless the merged syringe gun can still be loaded and fired."""
    weapons = children(merged, "RangedWeapon")
    if len(weapons) != 1:
        yield f"{label}: want one RangedWeapon, found {len(weapons)}"
    containers = children(merged, "ItemContainer")
    if not any(SYRINGE_TAG in accepted(c) for c in containers):
        yield (
            f"{label}: no ItemContainer whose Containable accepts {SYRINGE_TAG} "
            f"(found {[accepted(c) for c in containers]})"
        )
    if children(merged, SCANNER):
        yield (
            f"{label}: has a StatusHUD; list it in ClearAll (the Advanced Medic Arm "
            "carries the scanner, so the gun's would draw it twice in gun mode)"
        )


def check_gun_grip(merged: ET.Element, tool: str, label: str) -> Iterator[str]:
    """Yield a problem unless both of the gun's handles are on its pistol grip.

    Args:
        merged: The merged gun.
        tool: Its identifier, a key of GUN_PISTOL_GRIPS.
        label: How to name the gun in messages.
    """
    holdables = children(merged, "Holdable")
    if len(holdables) != 1:
        yield f"{label}: cannot read one Holdable"
        return
    want = GUN_PISTOL_GRIPS[tool]
    for name in ("handle1", "handle2"):
        handle = parse_vector(attr(holdables[0], name))
        if handle is None or max(
            abs(handle[0] - want[0]), abs(handle[1] - want[1])
        ) > HANDLE_TOLERANCE:
            yield (
                f"{label}: Holdable {name} is {handle}, want the pistol grip "
                f"{want[0]:g},{want[1]:g} (it already puts the gun's back over the "
                "forearm with the hand hidden, like the DLC harpoon gun arm's)"
            )


def check_scanner(arm: ET.Element, label: str, wanted: bool) -> Iterator[str]:
    """Yield a problem unless the arm carries the scanner exactly when ``wanted``.

    The scanner is one StatusHUD drawn while the arm is worn
    (``drawhudwhenequipped``), with no power setting: StatusHUD is not a Powered
    component, so it needs no battery (StatusHUD.cs).
    """
    huds = children(arm, SCANNER)
    if not wanted:
        if huds:
            yield f"{label}: has {len(huds)} StatusHUD(s); only {ADV_ARM_ID} scans"
        return
    if len(huds) != 1:
        yield (
            f"{label}: want exactly one StatusHUD (the health scanner), "
            f"found {len(huds)}"
        )
        return
    if not is_true(attr(huds[0], "drawhudwhenequipped")):
        yield (
            f'{label}: the StatusHUD needs drawhudwhenequipped="true", or it is never '
            "drawn while the arm is worn (CharacterHUD.cs:649-670)"
        )
    powered = [name for name in POWER_ATTRIBUTES if attr(huds[0], name) is not None]
    if powered:
        yield f"{label}: the StatusHUD sets {powered}; the scanner needs no battery"


def required_skills(component: ET.Element) -> list[tuple[str, str]]:
    """Return a component's (skill identifier, level) requirements, lower case."""
    return [
        ((attr(skill, "identifier") or "").lower(), attr(skill, "level") or "")
        for skill in children(component, "RequiredSkill")
    ]


def check_advanced_gun(
    merged: ET.Element, parent: ET.Element, label: str
) -> Iterator[str]:
    """Yield problems unless the merged advanced gun keeps what makes it advanced.

    Args:
        merged: ``medicarm_advancedsyringegun`` merged onto the resolved parent.
        parent: The installed ``advancedsyringegun``, merged onto its own parent.
        label: How to name the gun in messages.
    """
    yield from check_gun(merged, label)
    slots = [
        (attr(c, "capacity"), attr(c, "maxstacksize"))
        for c in children(merged, "ItemContainer")
        if SYRINGE_TAG in accepted(c)
    ]
    if (ADV_GUN_CAPACITY, ADV_GUN_STACK) not in slots:
        yield (
            f"{label}: no syringe ItemContainer with capacity {ADV_GUN_CAPACITY} and "
            f"maxstacksize {ADV_GUN_STACK}, found (capacity, maxstacksize) {slots}"
        )
    mine = [required_skills(w) for w in children(merged, "RangedWeapon")]
    theirs = [required_skills(w) for w in children(parent, "RangedWeapon")]
    if mine != theirs:
        yield (
            f"{label}: RangedWeapon skill requirements are {mine}, the installed "
            f"{ADV_PARENT}'s are {theirs}"
        )


def check_pouch(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield problems unless the pouch holds one stack of medicine and nothing else."""
    containers = children(merged, "ItemContainer")
    if len(containers) != 1:
        yield f"{label}: want one ItemContainer, found {len(containers)}"
        return
    capacity = attr(containers[0], "capacity")
    if capacity != "1":
        yield f'{label}: ItemContainer capacity is "{capacity}", want "1"'
    containables = children(containers[0], "Containable")
    if not containables:
        yield f"{label}: the ItemContainer has no Containable"
        return
    # The slot must be reachable while the pouch is in the hand: not locked, shown,
    # and taking items by drag and drop (ItemContainer.cs:115-127, 248).
    for name, unwanted in (("locked", "true"), ("drawinventory", "false"),
                           ("allowdraganddrop", "false")):
        value = (attr(containers[0], name) or "").strip().lower()
        if value == unwanted:
            yield f'{label}: ItemContainer {name}="{value}" keeps medicine out'
    icons = children(merged, "InventoryIcon")
    if len(icons) != 1 or not attr(icons[0], "texture") or not (
        attr(icons[0], "sourcerect") or attr(icons[0], "sheetindex")
    ):
        yield (
            f"{label}: want one InventoryIcon with a texture and a source rectangle "
            "(without one the hand slot and the tool wheel show the 1x1 sprite)"
        )
    takes = accepted(containers[0])
    if not set(takes) & set(MEDICINE_TAGS):
        yield f"{label}: the pouch accepts {takes}, want one of {list(MEDICINE_TAGS)}"
    for containable in containables:
        excluded = excluded_items(containable)
        missing = [tag for tag in POUCH_REFUSED if tag not in excluded]
        if missing:
            yield f"{label}: a Containable does not exclude {missing}"


TOOL_CHECKS = {SAW_ID: check_saw, GUN_ID: check_gun, POUCH_ID: check_pouch}


def remove_attributes(element: ET.Element, *names: str) -> None:
    """Delete the named attributes, compared case-insensitively, in place."""
    lowered = {name.lower() for name in names}
    for key in [k for k in element.attrib if k.lower() in lowered]:
        del element.attrib[key]


def strip_intended(arm: ET.Element) -> ET.Element:
    """Return a copy of an arm without the parts the two arms are meant to differ in.

    Removed: the identifier and tint attributes, every Price and StatusHUD, the
    Fabricate's fabricators and RequiredItems, the Deconstruct's Items and the
    ItemContainer's ``spawnwithid``. check_advanced_arm and check_scanner pin each of
    those on its own.
    """
    out = copy.deepcopy(arm)
    remove_attributes(out, "identifier", *TINT_ATTRIBUTES)
    for child in list(out):
        tag = child.tag.lower()
        if tag in ("price", SCANNER):
            out.remove(child)
        elif tag == "fabricate":
            remove_attributes(child, "suitablefabricators")
            for entry in children(child, "RequiredItem"):
                child.remove(entry)
        elif tag == "deconstruct":
            for entry in children(child, "Item"):
                child.remove(entry)
        elif tag == "itemcontainer":
            remove_attributes(child, "spawnwithid")
    return out


def base_price(item: ET.Element | None) -> int | None:
    """Return an item's first Price ``baseprice``, or None when there is none."""
    if item is None:
        return None
    for price in children(item, "Price"):
        value = parse_float(attr(price, "baseprice"))
        if value is not None:
            return int(value)
    return None


def recipe_entries(
    recipe: ET.Element, entry: str, amount_keys: Sequence[str]
) -> list[tuple[str, int]]:
    """Return (lower-case identifier or tag, amount) for each ``entry`` child.

    Args:
        recipe: A Fabricate or Deconstruct element.
        entry: The child tag to read (RequiredItem or Item).
        amount_keys: The amount attributes the game reads, first found wins:
            ``count`` then ``amount`` for a RequiredItem (ItemPrefab.cs:326),
            ``amount`` for a Deconstruct Item (ItemPrefab.cs:60). The default is 1;
            an unreadable amount counts as 0.
    """
    out: list[tuple[str, int]] = []
    for ref in children(recipe, entry):
        name = (attr(ref, "identifier") or attr(ref, "tag") or "").lower()
        value = next((v for v in (attr(ref, k) for k in amount_keys) if v), "1")
        amount = parse_float(value)
        out.append((name, int(amount) if amount is not None else 0))
    return out


def check_advanced_arm(
    adv: ET.Element, base: ET.Element, gun: ET.Element | None, label: str
) -> Iterator[str]:
    """Yield the advanced arm problems: it must be the base arm plus its deltas.

    Args:
        adv: The mod's ``medicarmprosthetic_advanced``.
        base: The mod's ``medicarmprosthetic``.
        gun: The installed ``advancedsyringegun``, merged onto its parent, or None.
        label: How to name the advanced arm in messages.
    """
    tint = [attr(adv, name) for name in TINT_ATTRIBUTES]
    base_tint = [attr(base, name) for name in TINT_ATTRIBUTES]
    if None in tint or tint[0] != tint[1] or tint[0] in base_tint:
        yield (
            f"{label}: InventoryIconColor, SpriteColor are {tint}; want both set, "
            f"equal, and not the {ARM_ID}'s {base_tint}, so the two arms tell apart"
        )
    prices = children(adv, "Price")
    mine, theirs, gun_price = base_price(adv), base_price(base), base_price(gun)
    if theirs is None or gun_price is None:
        yield f"{label}: cannot read the base prices of {ARM_ID} and {ADV_PARENT}"
    else:
        want = (theirs + gun_price) // PRICE_STEP * PRICE_STEP
        if len(prices) != 1 or mine != want:
            yield (
                f"{label}: want one Price with baseprice {want} ({ARM_ID} {theirs} + "
                f"{ADV_PARENT} {gun_price}, rounded down to {PRICE_STEP}), found "
                f"{len(prices)} Price(s), baseprice {mine}"
            )
    stores = sorted(set(store_ids(adv)))
    if stores or any(children(price, "Price") for price in prices):
        yield f"{label}: has a store Price entry {stores}; no store may sell it"
    if any((attr(price, "sold") or "").strip().lower() != "false" for price in prices):
        # A Price's CanBeBought is never read (PriceInfo.cs:129-189 reads sold).
        yield f'{label}: its Price needs sold="false"'
    recipes = children(adv, "Fabricate")
    if len(recipes) != 1:
        yield f"{label}: want one Fabricate, found {len(recipes)}"
    else:
        fabricators = split_list(attr(recipes[0], "suitablefabricators"))
        if fabricators != [ADV_FABRICATOR]:
            yield (
                f"{label}: suitablefabricators is {fabricators}, want "
                f"[{ADV_FABRICATOR!r}]"
            )
        if is_true(attr(recipes[0], "requiresrecipe")):
            yield (
                f"{label}: requiresrecipe is true; the advanced syringe gun it takes "
                "is the unlock"
            )
        found = recipe_entries(recipes[0], "RequiredItem", ("count", "amount"))
        if found != ADV_INGREDIENTS:
            yield f"{label}: Fabricate takes {found}, want {ADV_INGREDIENTS}"
    outputs = [
        recipe_entries(d, "Item", ("amount",)) for d in children(adv, "Deconstruct")
    ]
    if outputs != [ADV_DECONSTRUCT]:
        yield (
            f"{label}: Deconstruct gives {outputs}, want one Deconstruct giving "
            f"{ADV_DECONSTRUCT} (the advanced gun is not returned)"
        )
    difference = diff_elements(strip_intended(adv), strip_intended(base))
    if difference is not None:
        yield (
            f"{label} drifted from {ARM_ID} (the intended differences left out): "
            f"{difference}"
        )


def check_against_blade(saw: ET.Element, index: GameIndex, label: str) -> Iterator[str]:
    """Compare the merged saw's holding values with the installed arm blade's."""
    blade = index.items.get(BLADE_ID)
    parent = (attr(blade, "variantof") or "").lower() if blade is not None else ""
    base = index.items.get(parent)
    if blade is None or base is None:
        yield f"the installed game has no {BLADE_ID} and parent to hold the saw like"
        return
    try:
        merged_blade = merge_variant(base, blade)
    except MergeError as err:
        yield f"{label}: cannot reproduce the {BLADE_ID} merge: {err}"
        return
    yield from check_saw_hold(saw, merged_blade, label)


def check_part(
    defined: Defined,
    game_dir: Path,
    mod_dir: Path,
    index: GameIndex,
    mod_keys: set[str],
) -> Iterator[str]:
    """Yield the medic arms' problems in the mod's registered item files.

    Args:
        defined: Every item the registered Item files define.
        game_dir: The Barotrauma install folder.
        mod_dir: The content package folder.
        index: The game index.
        mod_keys: The text keys the mod's Text files define.
    """
    for arm_id, tools in ARMS.items():
        if arm_id in defined:
            source, arm, _ = defined[arm_id]
            yield from check_arm(arm, f"{source}: {arm_id}", tools)
            flashlight = index.items.get(FLASHLIGHT_ID)
            yield from check_light(arm, f"{source}: {arm_id}", mod_keys, flashlight)
            yield from check_scanner(arm, f"{source}: {arm_id}", arm_id == ADV_ARM_ID)
    yield from check_utility_light(
        defined, index, mod_keys, index.items.get(FLASHLIGHT_ID)
    )

    try:
        advanced_gun = resolve_item(ADV_PARENT, index.items)
    except MergeError as err:
        yield f"cannot reproduce the installed {ADV_PARENT} merge: {err}"
        advanced_gun = None
    if ADV_ARM_ID in defined and ARM_ID in defined:
        source, adv, _ = defined[ADV_ARM_ID]
        yield from check_advanced_arm(
            adv, defined[ARM_ID][1], advanced_gun, f"{source}: {ADV_ARM_ID}"
        )

    for tool in ALL_TOOLS:
        if tool not in defined:
            continue
        source, item, _ = defined[tool]
        variant_of = (attr(item, "variantof") or "").lower()
        want = VARIANT_BASES.get(tool, "")
        if variant_of != want:
            yield (
                f"{source}: {tool}: variantof is {variant_of or 'missing'}, "
                f"want {want or 'none (a plain item)'}"
            )
        if variant_of:
            label = f"{source}: {tool} (merged onto {attr(item, 'variantof')})"
            try:
                base = resolve_item(variant_of, index.items)
                if base is None:
                    continue
                merged = merge_variant(base, item)
            except MergeError as err:
                yield f"{label}: cannot reproduce the merge: {err}"
                continue
        else:
            label, merged = f"{source}: {tool}", item
        yield from check_tool(merged, label)
        if tool == ADV_GUN_ID:
            if advanced_gun is None:
                yield f"{label}: the installed game has no {ADV_PARENT} to compare with"
            else:
                yield from check_advanced_gun(merged, advanced_gun, label)
        else:
            yield from TOOL_CHECKS[tool](merged, label)
        if tool in GUN_PISTOL_GRIPS:
            yield from check_gun_grip(merged, tool, label)
        if tool == SAW_ID:
            yield from check_against_blade(merged, index, label)
        yield from check_paths(merged, source, game_dir, mod_dir, index)
