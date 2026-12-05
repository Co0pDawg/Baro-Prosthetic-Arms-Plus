"""Check the Utility Arm Plus content package against an installed Barotrauma.

Usage (from the repo root)::

    python tests/check_xml.py [mod_dir] [--game-dir DIR]

The install comes from ``--game-dir``, else the ``BAROTRAUMA_DIR`` environment
variable, else ``D:/Steam Library/steamapps/common/Barotrauma``. ``mod_dir``
defaults to the ``UtilityArmPlus`` folder next to this script's folder.

Checks, against the real game and Home & Harbor DLC files:

1. every mod XML file parses, every filelist entry exists, the filelist
   registers at least one Item file, and the arm override and both new tools are
   defined in registered Item files, each identifier only once;
2. every texture and sound path resolves (``%ModDir%`` to the mod folder,
   ``%ModDir:<package name>%`` to that DLC's folder, ``Content/...`` to the game
   folder), every sourcerect, sheetindex and sheetelementsize parses, and every
   sourcerect or sheet cell fits inside its PNG;
3. every ``spawnwithid`` id, ``variantof`` base and Fabricate/Deconstruct item
   exists in the game's or DLC's item XML or in this mod;
4. drift: the override equals the installed DLC arm once the three intended
   changes are undone, the mode 4/5 sprites have their intended shape, and the
   plasma cutter copies the DLC welding tool's parts;
5. the arm's capacity equals its ``spawnwithid`` count, and each Wearable has
   exactly one sprite per mode 0..N (also for the DLC's damaged variant, which
   must exist as a variant of the arm, merged onto the override);
6. both new tools have name and description texts, and every ``<Override>`` text
   key replaces a key the DLC's English texts define;
7. both new tools, merged onto their vanilla parents the way the game merges
   variants, carry the ``OnNotContained`` Remove effect, one Body, and a Holdable
   whose slots are exactly ``RightHand,LeftHand`` (no other slots survive), and the
   merged plasma cutter keeps the vanilla plasma flame (``plasma`` particles, no
   ``weld`` particles, the purple light and the plasma cutter loop sound) and its
   oxygen tank slot (a Containable and RequiredItems that accept ``oxygensource``).

Installed XML files that cannot be read are named in the output; the run fails
when one of them is a file these checks need (a DLC filelist, Prosthetics.xml,
tools.xml). Prints one line per problem and exits with status 1 when there is
any, or 2 when the install is missing.
"""

import argparse
import copy
import os
import struct
import sys
import xml.etree.ElementTree as ET
from collections.abc import Callable, Iterator, Sequence
from dataclasses import dataclass, field
from pathlib import Path

DEFAULT_GAME_DIR = "D:/Steam Library/steamapps/common/Barotrauma"
DLC_NAME = "Home & Harbor Expansion"
DLC_MOD_DIR = f"%ModDir:{DLC_NAME}%/"
OWN_MOD_DIR = "%ModDir%/"
ARM_ID = "utilityarmprosthetic"
DAMAGED_ARM_ID = "utilityarmprosthetic_damaged"
NEW_TOOLS = ("utilityarm_plasmacutter", "utilityarm_crowbar")
DLC_WELDER_ID = "utilityarm_weldingtool"
CUTTER_ID = "utilityarm_plasmacutter"
ONE_HANDED_SLOTS = "RightHand,LeftHand"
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
PATH_ATTRIBUTES = ("texture", "file")
RECT_ATTRIBUTES = (("sourcerect", 4), ("sheetindex", 2), ("sheetelementsize", 2))
# Installed files the checks cannot do without (the DLC filelist names the DLC and its
# texts; Prosthetics.xml holds the arm; tools.xml the plasma cutter and crowbar).
NEEDED_FILES = ("filelist.xml", "prosthetics.xml", "tools.xml")
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
PARSE_ERRORS = (ET.ParseError, OSError, UnicodeDecodeError)


class MergeError(Exception):
    """A variant uses a merge feature this checker does not reproduce."""


@dataclass
class GameIndex:
    """Item definitions and texts of the game and its DLCs, and where each DLC lives."""

    items: dict[str, ET.Element] = field(default_factory=dict)
    packages: dict[str, Path] = field(default_factory=dict)
    text_keys: set[str] = field(default_factory=set)
    unreadable: list[tuple[Path, str]] = field(default_factory=list)


def parse_xml(path: Path) -> ET.Element:
    """Parse one XML file, tolerating a UTF-8 byte order mark.

    Args:
        path: The file to parse.

    Returns:
        The root element.

    Raises:
        ET.ParseError: The file is not well-formed XML.
        OSError: The file cannot be read.
    """
    return ET.fromstring(path.read_text(encoding="utf-8-sig"))


def attr(element: ET.Element, name: str) -> str | None:
    """Return an attribute value looked up case-insensitively, or None."""
    lowered = name.lower()
    for key, value in element.attrib.items():
        if key.lower() == lowered:
            return value
    return None


def set_attr(element: ET.Element, name: str, value: str) -> None:
    """Set an attribute, reusing the existing key's spelling when there is one."""
    lowered = name.lower()
    for key in element.attrib:
        if key.lower() == lowered:
            element.set(key, value)
            return
    element.set(name, value)


def children(element: ET.Element, name: str) -> list[ET.Element]:
    """Return the direct children with the given tag, compared case-insensitively."""
    return [child for child in element if child.tag.lower() == name.lower()]


def split_list(value: str | None) -> list[str]:
    """Split a comma-separated XML list into lower-case entries."""
    if not value:
        return []
    return [part.strip().lower() for part in value.split(",") if part.strip()]


def is_definition(item: ET.Element) -> bool:
    """Tell an item definition from a recipe or deconstruct ``<Item>`` entry."""
    if attr(item, "variantof") is not None:
        return True
    return any(child.tag.lower() in ("sprite", "inventoryicon") for child in item)


def iter_definitions(root: ET.Element) -> Iterator[ET.Element]:
    """Yield every item definition in a file, including those inside ``<Override>``."""
    for element in root.iter():
        if element.tag.lower() == "item" and attr(element, "identifier"):
            if is_definition(element):
                yield element


def loaded_prefabs(root: ET.Element) -> Iterator[tuple[ET.Element, bool]]:
    """Yield (element, overriding) for each item prefab the game builds from a file.

    Mirrors GenericPrefabFile.LoadFromXElement with ItemFile's names
    (GenericPrefabFile.cs:76-124, ItemFile.cs:10-11): an ``<Override>`` loads its
    children as overrides, ``<Clear>`` loads nothing, ``<Items>`` loads its
    children, and any other element is one item prefab, nested elements and all.
    So a file whose root is, say, ``<ItemDefinitions>`` defines one prefab of that
    name and none of the items inside it.

    Args:
        root: The root element of an Item file.
    """
    pending = [(root, False)]
    while pending:
        element, overriding = pending.pop(0)
        name = element.tag.lower()
        if name == "override":
            pending[0:0] = [(child, True) for child in element]
        elif name == "items":
            pending[0:0] = [(child, overriding) for child in element]
        elif name != "clear":
            yield element, overriding


def build_game_index(game_dir: Path) -> GameIndex:
    """Index the item definitions of the game and its DLCs.

    Args:
        game_dir: The Barotrauma install folder (holds ``Content`` and ``DLC``).

    Returns:
        The index. Files that do not parse are skipped and listed in
        ``unreadable``. The first definition of an identifier wins (vanilla,
        then DLCs in name order). ``text_keys`` holds the keys of the DLCs'
        English text files named in their filelists.
    """
    index = GameIndex()
    item_dirs = [game_dir / "Content" / "Items"]
    text_files: list[Path] = []
    for filelist in sorted((game_dir / "DLC").glob("*/filelist.xml")):
        try:
            root = parse_xml(filelist)
        except PARSE_ERRORS as err:
            index.unreadable.append((filelist, str(err)))
            continue
        name = attr(root, "name")
        if name:
            index.packages[name.lower()] = filelist.parent
            item_dirs.append(filelist.parent / "Content" / "Items")
        for entry in children(root, "Text"):
            value = attr(entry, "file") or ""
            if value.lower().startswith(OWN_MOD_DIR.lower()):
                text_files.append(filelist.parent / value[len(OWN_MOD_DIR) :])
    for item_dir in item_dirs:
        for path in sorted(item_dir.rglob("*.xml")):
            try:
                root = parse_xml(path)
            except PARSE_ERRORS as err:
                index.unreadable.append((path, str(err)))
                continue
            for item in iter_definitions(root):
                index.items.setdefault((attr(item, "identifier") or "").lower(), item)
    for path in text_files:
        try:
            root = parse_xml(path)
        except PARSE_ERRORS as err:
            index.unreadable.append((path, str(err)))
            continue
        if (attr(root, "language") or "").lower() == "english":
            index.text_keys.update(child.tag.lower() for child in root)
    return index


def is_needed_file(path: Path) -> bool:
    """Tell whether the checks cannot run properly without this installed file."""
    return path.name.lower() in NEEDED_FILES


def resolve_path(
    value: str, game_dir: Path, mod_dir: Path, packages: dict[str, Path]
) -> tuple[Path | None, str | None]:
    """Return where a content path points, or (None, reason) when it cannot.

    Args:
        value: The attribute value as the game reads it (entities decoded).
        game_dir: The Barotrauma install folder.
        mod_dir: This mod's folder.
        packages: Package name (lower case) to folder, from the game index.

    Returns:
        (path, None) on success, else (None, a short reason).
    """
    lowered = value.lower()
    if lowered.startswith(OWN_MOD_DIR.lower()):
        return mod_dir / value[len(OWN_MOD_DIR) :], None
    if lowered.startswith("%moddir:"):
        end = value.find("%", len("%moddir:"))
        if end < 0:
            return None, "has an unterminated %ModDir:...% prefix"
        name = value[len("%moddir:") : end]
        folder = packages.get(name.lower())
        if folder is None:
            return None, f'names package "{name}", which is not installed'
        return folder / value[end + 1 :].lstrip("/\\"), None
    if "/" not in value and "\\" not in value:
        return None, "is a bare file name; use a Content/ or %ModDir%/ path"
    return game_dir / value, None


def png_size(path: Path) -> tuple[int, int] | None:
    """Read (width, height) from a PNG header, or None when it is not a PNG."""
    with path.open("rb") as handle:
        header = handle.read(24)
    if len(header) < 24 or not header.startswith(PNG_SIGNATURE):
        return None
    if header[12:16] != b"IHDR":
        return None
    width, height = struct.unpack(">II", header[16:24])
    return width, height


def parse_ints(value: str | None, count: int) -> list[int] | None:
    """Parse ``count`` comma-separated integers, or return None."""
    if value is None:
        return None
    parts = [part.strip() for part in value.split(",")]
    if len(parts) != count:
        return None
    try:
        return [int(float(part)) for part in parts]
    except ValueError:
        return None


def texture_rect(element: ET.Element) -> tuple[str, list[int]] | None:
    """Return (description, [x, y, w, h]) of the texture area an element uses."""
    rect = parse_ints(attr(element, "sourcerect"), 4)
    if rect is not None:
        return f'sourcerect="{attr(element, "sourcerect")}"', rect
    size = parse_ints(attr(element, "sheetelementsize"), 2)
    cell = parse_ints(attr(element, "sheetindex"), 2)
    if size is not None and cell is not None:
        rect = [cell[0] * size[0], cell[1] * size[1], size[0], size[1]]
        return f'sheetindex="{attr(element, "sheetindex")}"', rect
    return None


def check_paths(
    root: ET.Element, source: str, game_dir: Path, mod_dir: Path, index: GameIndex
) -> Iterator[str]:
    """Yield a problem for each path that does not resolve or rect that does not fit."""
    for element in root.iter():
        for name, count in RECT_ATTRIBUTES:
            value = attr(element, name)
            if value is not None and parse_ints(value, count) is None:
                yield (
                    f'{source}: <{element.tag} {name}="{value}"> does not parse '
                    f"as {count} numbers"
                )
        for name in PATH_ATTRIBUTES:
            value = attr(element, name)
            if value is None:
                continue
            where = f'{source}: <{element.tag} {name}="{value}">'
            target, reason = resolve_path(value, game_dir, mod_dir, index.packages)
            if target is None:
                yield f"{where} {reason}"
                continue
            if not target.is_file():
                yield f"{where} not found at {target}"
                continue
            if name != "texture" or not target.suffix.lower() == ".png":
                continue
            area = texture_rect(element)
            size = png_size(target)
            if area is None:
                continue
            if size is None:
                yield f"{where} is not a readable PNG"
                continue
            label, (x, y, w, h) = area
            if x < 0 or y < 0 or w <= 0 or h <= 0 or x + w > size[0] or y + h > size[1]:
                yield (
                    f"{where} {label} does not fit inside the "
                    f"{size[0]}x{size[1]} texture"
                )


# Variant merge -------------------------------------------------------------------
# A port of VariantExtensions.CreateVariantXML / ReplaceElement
# (Barotrauma Prefabs/IImplementsVariants.cs:48-141): variant attributes replace
# the parent's (case-insensitive names, :143-150); a variant child matches the
# parent child with the same name and the same index among same-named siblings
# (:72-125) and merges into it recursively, keeping the parent child's own
# children; an empty variant child deletes its match (:110-115); <ClearAll>
# removes every parent child with a listed name (:63-70, :85-92), applied after
# the merges (:135); unmatched variant children are appended (:127-130).
# Not reproduced: <Clear>, and "*x" / "+x" attribute arithmetic (raise MergeError).


def merge_variant(base: ET.Element, variant: ET.Element) -> ET.Element:
    """Return the item element the game builds for ``variant`` of ``base``.

    Args:
        base: The parent item definition.
        variant: The variant item definition.

    Returns:
        A new element; neither argument is changed.

    Raises:
        MergeError: The variant uses ``<Clear>`` or attribute arithmetic.
    """
    result = copy.deepcopy(base)
    _replace_element(result, variant)
    return result


def _replace_element(element: ET.Element, replacement: ET.Element) -> None:
    """Merge ``replacement`` into ``element`` in place (see the block comment)."""
    for key, value in replacement.attrib.items():
        if value.startswith(("*", "+")):
            raise MergeError(f'attribute arithmetic {key}="{value}" is not reproduced')
        set_attr(element, key, value)
    names_to_clear = {
        listed.tag.lower()
        for sub in replacement
        if sub.tag.lower() == "clearall"
        for listed in sub
    }
    to_remove: list[ET.Element] = []
    for sub in replacement:
        name = sub.tag.lower()
        if name == "clear":
            raise MergeError("<Clear> is not reproduced")
        if name == "clearall":
            for existing in element:
                if existing.tag.lower() in names_to_clear and not any(
                    existing is e for e in to_remove
                ):
                    to_remove.append(existing)
            continue
        same_named = [e for e in replacement if e.tag.lower() == name]
        index = next(i for i, e in enumerate(same_named) if e is sub)
        position = 0
        matched = False
        for existing in list(element):
            if existing.tag.lower() != name:
                continue
            if position == index:
                if not sub.attrib and len(sub) == 0:
                    to_remove.append(existing)
                else:
                    _replace_element(existing, sub)
                matched = True
                break
            position += 1
        if not matched:
            element.append(copy.deepcopy(sub))
    for existing in to_remove:
        if any(existing is e for e in element):
            element.remove(existing)


# Arm checks --------------------------------------------------------------------


def sprite_mode(sprite: ET.Element) -> int | None:
    """Return the SwappableProsthetic mode a Wearable sprite is shown in, or None."""
    for conditional in children(sprite, "Conditional"):
        mode = attr(conditional, "mode")
        if mode is not None:
            try:
                return int(mode)
            except ValueError:
                return None
    return None


def diff_elements(a: ET.Element, b: ET.Element, here: str = "") -> str | None:
    """Return where two elements first differ, or None when they are equal.

    Tags, attribute names and values compare exactly; child elements compare in
    order; text, tails and comments are ignored.

    Args:
        a: The first element (the mod's, in messages).
        b: The second element (the reference).
        here: The path of ``a`` so far, e.g. ``Item/Wearable[1]``.

    Returns:
        A message such as ``Item/Wearable[1]/Sprite[3] @sourcerect: "x" vs "y"``.
    """
    here = here or a.tag
    if a.tag != b.tag:
        return f"{here}: element <{a.tag}> vs <{b.tag}>"
    for key in sorted(set(a.attrib) | set(b.attrib)):
        if a.get(key) != b.get(key):
            return f'{here} @{key}: "{a.get(key)}" vs "{b.get(key)}"'
    a_kids, b_kids = list(a), list(b)
    counts: dict[str, int] = {}
    for a_kid, b_kid in zip(a_kids, b_kids):
        number = counts.get(a_kid.tag, 0)
        counts[a_kid.tag] = number + 1
        found = diff_elements(a_kid, b_kid, f"{here}/{a_kid.tag}[{number}]")
        if found is not None:
            return found
    if len(a_kids) != len(b_kids):
        return f"{here}: {len(a_kids)} child elements vs {len(b_kids)}"
    return None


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


def has_remove_on_not_contained(item: ET.Element) -> bool:
    """Tell whether an item removes itself when it is not in a container."""
    for component in children(item, "ItemComponent"):
        for effect in children(component, "StatusEffect"):
            if (attr(effect, "type") or "").lower() != "onnotcontained":
                continue
            if (attr(effect, "targettype") or "").lower() != "this":
                continue
            if children(effect, "Remove"):
                return True
    return False


def check_tool(merged: ET.Element, label: str) -> Iterator[str]:
    """Yield problems for check (7) on a tool merged onto its vanilla parent."""
    if not has_remove_on_not_contained(merged):
        yield f"{label}: no OnNotContained StatusEffect with <Remove/> on This"
    holdables = children(merged, "Holdable")
    if [attr(h, "slots") for h in holdables] != [ONE_HANDED_SLOTS]:
        yield (
            f"{label}: want one Holdable with slots={ONE_HANDED_SLOTS}, found "
            f"{[attr(h, 'slots') for h in holdables]}"
        )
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


# Package -----------------------------------------------------------------------


def check_package(game_dir: Path, mod_dir: Path, index: GameIndex) -> list[str]:
    """Run every check on the mod folder and return the problems found.

    Args:
        game_dir: The Barotrauma install folder.
        mod_dir: The content package folder (holds filelist.xml).
        index: The game index from :func:`build_game_index`.

    Returns:
        One message per problem, without duplicates; empty when the package is clean.
    """
    problems: list[str] = []
    for path, err in index.unreadable:
        if is_needed_file(path):
            problems.append(
                f"{path}: the checks need this installed file, but it does not "
                f"parse: {err}"
            )
    parsed: dict[Path, ET.Element] = {}
    for path in sorted(mod_dir.rglob("*.xml")):
        try:
            parsed[path] = parse_xml(path)
        except PARSE_ERRORS as err:
            problems.append(f"{path}: does not parse: {err}")

    filelist = parsed.get(mod_dir / "filelist.xml")
    if filelist is None:
        problems.append(f"{mod_dir / 'filelist.xml'}: missing or unreadable")
        return problems

    item_files: list[Path] = []
    mod_keys: set[str] = set()
    override_keys: list[str] = []
    for element in filelist:
        value = attr(element, "file")
        if value is None:
            continue
        target, _ = resolve_path(value, game_dir, mod_dir, index.packages)
        if target is None or not target.is_file():
            problems.append(
                f'filelist.xml: <{element.tag} file="{value}"> does not exist'
            )
        elif element.tag.lower() == "item":
            item_files.append(target)
        elif element.tag.lower() == "text" and target in parsed:
            for child in parsed[target]:
                if child.tag.lower() == "override":
                    override_keys.extend(key.tag.lower() for key in child)
                else:
                    mod_keys.add(child.tag.lower())

    if not item_files:
        problems.append("filelist.xml: registers no Item file")
    roots = [
        (path.relative_to(mod_dir).as_posix(), parsed[path])
        for path in item_files
        if path in parsed
    ]
    problems.extend(check_items(roots, game_dir, mod_dir, index, mod_keys))
    for key in override_keys:
        if key not in index.text_keys:
            problems.append(
                f"Texts: <Override> key {key} is not in the {DLC_NAME} English texts, "
                "so it overrides nothing"
            )
    return list(dict.fromkeys(problems))


def check_items(
    roots: Sequence[tuple[str, ET.Element]],
    game_dir: Path,
    mod_dir: Path,
    index: GameIndex,
    mod_keys: set[str],
) -> Iterator[str]:
    """Yield the problems in the mod's registered item files.

    Args:
        roots: (mod-relative file name, root element) of each Item file the
            filelist registers.
        game_dir: The Barotrauma install folder.
        mod_dir: The content package folder.
        index: The game index.
        mod_keys: The text keys the mod's Text files define (not overrides).
    """
    defined: dict[str, tuple[str, ET.Element, bool]] = {}
    for source, root in roots:
        yield from check_paths(root, source, game_dir, mod_dir, index)
        for item, overriding in loaded_prefabs(root):
            identifier = (attr(item, "identifier") or item.tag).lower()
            if identifier in defined:
                yield (
                    f"{source}: identifier {identifier} is defined more than once "
                    f"(first in {defined[identifier][0]})"
                )
                continue
            defined[identifier] = (source, item, overriding)
    known = set(index.items) | set(defined)

    for identifier, (source, item, overriding) in defined.items():
        if overriding and identifier not in index.items:
            yield f"{source}: override {identifier} overrides no game or DLC item"
        if not overriding and identifier in index.items:
            yield f"{source}: identifier {identifier} collides with a game or DLC item"
        base = attr(item, "variantof")
        if base is not None and base.lower() not in known:
            yield f"{source}: {identifier}: variantof base {base} does not exist"
        for container in children(item, "ItemContainer"):
            for spawn in split_list(attr(container, "spawnwithid")):
                if spawn not in known:
                    yield f"{source}: {identifier}: spawnwithid {spawn} does not exist"
        for tag, entry in (("fabricate", "requireditem"), ("deconstruct", "item")):
            for recipe in children(item, tag):
                for ref in children(recipe, entry):
                    ref_id = (attr(ref, "identifier") or "").lower()
                    if ref_id and ref_id not in known:
                        yield (
                            f"{source}: {identifier}: <{recipe.tag}> item "
                            f"{ref_id} does not exist"
                        )
        if not overriding:
            for key in (f"entityname.{identifier}", f"entitydescription.{identifier}"):
                if key not in mod_keys:
                    yield (
                        f"{source}: {identifier}: text key {key} "
                        "missing from the mod's texts"
                    )

    for tool in NEW_TOOLS:
        if tool not in defined:
            yield f"{tool} is not defined in an Item file registered in filelist.xml"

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
        base = index.items.get(variant_of)
        if base is None:
            continue
        label = f"{source}: {tool} (merged onto {attr(item, 'variantof')})"
        try:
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


def main(argv: list[str] | None = None) -> int:
    """Run the checks from the command line and return the exit status."""
    default_mod = Path(__file__).resolve().parent.parent / "UtilityArmPlus"
    parser = argparse.ArgumentParser(description="Check the Utility Arm Plus XML.")
    parser.add_argument(
        "mod_dir", type=Path, nargs="?", default=default_mod,
        help="package folder (has filelist.xml); default: UtilityArmPlus",
    )
    parser.add_argument(
        "--game-dir", type=Path,
        default=Path(os.environ.get("BAROTRAUMA_DIR", DEFAULT_GAME_DIR)),
        help="Barotrauma install folder; default: $BAROTRAUMA_DIR or the Steam path",
    )
    args = parser.parse_args(argv)
    if not (args.game_dir / "Content").is_dir():
        print(f"no Content folder in {args.game_dir}")
        return 2
    index = build_game_index(args.game_dir)
    for path, err in index.unreadable:
        if not is_needed_file(path):
            print(f"note: {path}: cannot be read or parsed, skipped: {err}")
    if DLC_NAME.lower() not in index.packages:
        for path, err in index.unreadable:
            if is_needed_file(path):
                print(f"{path}: does not parse: {err}")
        print(f"no {DLC_NAME} under {args.game_dir / 'DLC'}")
        return 2
    problems = check_package(args.game_dir, args.mod_dir, index)
    for problem in problems:
        print(problem)
    xml_count = len(list(args.mod_dir.rglob("*.xml")))
    print(
        f"checked {xml_count} XML files against {len(index.items)} game and DLC items: "
        f"{len(problems)} problem(s)"
    )
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
