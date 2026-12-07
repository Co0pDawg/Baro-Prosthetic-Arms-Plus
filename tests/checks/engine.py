"""The checker's engine: how the game reads the files, shared by every arm's checks.

Carried over from the Medic Arm checker, the stricter of the two the bundle merged:
the loader-style traversal of Item files, the game index built from the Item files the
installed Vanilla and DLC filelists register, the sprite sheet rule, the handle-unit
rule and the variant merge. The index also keeps the DLCs' English text keys, which the
Utility Arm's ``<Override>`` text check needs.
"""

import copy
import struct
import xml.etree.ElementTree as ET
from collections.abc import Iterator
from dataclasses import dataclass, field
from pathlib import Path

DEFAULT_GAME_DIR = "D:/Steam Library/steamapps/common/Barotrauma"
DLC_NAME = "Home & Harbor Expansion"
DLC_MOD_DIR = f"%ModDir:{DLC_NAME}%/"
OWN_MOD_DIR = "%ModDir%/"
ONE_HANDED_SLOTS = "RightHand,LeftHand"
# Components that derive from Holdable (MeleeWeapon.cs, Throwable.cs): each one puts the
# item in a hand and carries its own slots.
HOLDABLE_TYPES = ("holdable", "meleeweapon", "throwable")
# Components whose Update passes the raw handle to AnimController.HoldItem, so the
# handle is in drawn pixels (sprite pixels times the item's scale): MeleeWeapon.Update
# (MeleeWeapon.cs:206-276) and Throwable.Update (Throwable.cs:77-163) never call
# Holdable.Update, the only place that multiplies the handle by item.Scale
# (Holdable.cs:1721-1722); HoldItem applies no scale (AnimController.cs:556-558).
UNSCALED_HANDLES = ("meleeweapon", "throwable")
PATH_ATTRIBUTES = ("texture", "file")
RECT_ATTRIBUTES = (("sourcerect", 4), ("sheetindex", 2), ("sheetelementsize", 2))
# Installed files the checks cannot do without (Vanilla.xml and the DLC filelist
# register the Item files and the DLC texts; the DLC's Prosthetics.xml and the game's
# prosthetics.xml hold the arms and the bone saw; tools.xml the plasma cutter, crowbar
# and syringe gun).
NEEDED_FILES = ("vanilla.xml", "filelist.xml", "prosthetics.xml", "tools.xml")
VANILLA_FILELIST = "Content/ContentPackages/Vanilla.xml"  # ContentPackageManager.cs:23
# Filelist children that are not content files (ContentPackage.cs:634-647).
NOT_CONTENT_FILES = ("Dependency", "FileGroup")
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
PARSE_ERRORS = (ET.ParseError, OSError, UnicodeDecodeError)


class MergeError(Exception):
    """A variant uses a merge feature this checker does not reproduce."""


@dataclass
class GameIndex:
    """Item definitions, stores and DLC texts of the game, and where each DLC lives."""

    items: dict[str, ET.Element] = field(default_factory=dict)
    packages: dict[str, Path] = field(default_factory=dict)
    stores: set[str] = field(default_factory=set)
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
    """Index the item definitions and stores of the game and its DLCs.

    Reads the Item files that the installed Vanilla filelist
    (``Content/ContentPackages/Vanilla.xml``) and each DLC filelist register, as
    the game loads them, not every XML file on disk (an unregistered file, such as
    an item assembly, defines no items).

    Args:
        game_dir: The Barotrauma install folder (holds ``Content`` and ``DLC``).

    Returns:
        The index. Files that do not parse, and registered Item files that are
        missing, are skipped and listed in ``unreadable``. The first definition of
        an identifier wins (vanilla, then DLCs in name order). ``stores`` holds
        every ``storeidentifier`` the item prices name. ``text_keys`` holds the
        keys of the DLCs' English text files named in their filelists.
    """
    index = GameIndex()
    packages: list[tuple[ET.Element, Path]] = []
    text_files: list[Path] = []
    vanilla = game_dir / VANILLA_FILELIST
    dlc_filelists = sorted((game_dir / "DLC").glob("*/filelist.xml"))
    filelists = [(vanilla, game_dir)] + [(path, path.parent) for path in dlc_filelists]
    for filelist, folder in filelists:
        if not filelist.is_file():
            index.unreadable.append((filelist, "missing"))
            continue
        try:
            root = parse_xml(filelist)
        except PARSE_ERRORS as err:
            index.unreadable.append((filelist, str(err)))
            continue
        name = attr(root, "name")
        if filelist != vanilla and name:
            index.packages[name.lower()] = folder
            text_files.extend(dlc_text_files(root, folder))
        packages.append((root, folder))
    for root, folder in packages:
        for entry in children(root, "Item"):
            value = attr(entry, "file")
            if value is None:
                continue
            path, _ = resolve_path(value, game_dir, folder, index.packages)
            if path is None or not path.is_file():
                index.unreadable.append(
                    (path or folder / value, "registered Item file is missing")
                )
                continue
            try:
                item_root = parse_xml(path)
            except PARSE_ERRORS as err:
                index.unreadable.append((path, str(err)))
                continue
            # The loader's rule, so prefabs named after their type (<Bandage>,
            # medical.xml) count as well as <Item>.
            for item, _ in loaded_prefabs(item_root):
                identifier = attr(item, "identifier")
                if identifier:
                    index.items.setdefault(identifier.lower(), item)
            index.stores.update(store_ids(item_root))
    for path in text_files:
        try:
            root = parse_xml(path)
        except PARSE_ERRORS as err:
            index.unreadable.append((path, str(err)))
            continue
        if (attr(root, "language") or "").lower() == "english":
            index.text_keys.update(child.tag.lower() for child in root)
    return index


def dlc_text_files(root: ET.Element, folder: Path) -> Iterator[Path]:
    """Yield the ``%ModDir%`` Text files a DLC filelist registers, in its folder."""
    for entry in children(root, "Text"):
        value = attr(entry, "file") or ""
        if value.lower().startswith(OWN_MOD_DIR.lower()):
            yield folder / value[len(OWN_MOD_DIR) :]


def store_ids(root: ET.Element) -> Iterator[str]:
    """Yield the lower-case ``storeidentifier`` of every ``<Price>`` under ``root``."""
    for element in root.iter():
        if element.tag.lower() == "price":
            store = attr(element, "storeidentifier")
            if store:
                yield store.lower()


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
    """Return (description, [x, y, w, h]) of the texture area the game draws.

    Mirrors Sprite.cs:144-155: with a ``sheetindex`` the sheet cell replaces the
    ``sourcerect``. None when that area does not parse (reported elsewhere).
    """
    if attr(element, "sheetindex") is not None:
        size = parse_ints(attr(element, "sheetelementsize"), 2)
        cell = parse_ints(attr(element, "sheetindex"), 2)
        if size is None or cell is None:
            return None
        rect = [cell[0] * size[0], cell[1] * size[1], size[0], size[1]]
        return f'sheetindex="{attr(element, "sheetindex")}"', rect
    rect = parse_ints(attr(element, "sourcerect"), 4)
    if rect is not None:
        return f'sourcerect="{attr(element, "sourcerect")}"', rect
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
        sheet_index = attr(element, "sheetindex")
        if sheet_index is not None:
            size = parse_ints(attr(element, "sheetelementsize"), 2)
            if size is None or size[0] <= 0 or size[1] <= 0:
                yield (
                    f'{source}: <{element.tag} sheetindex="{sheet_index}"> has no '
                    "usable sheetelementsize (the game draws a cell of that size, "
                    "Sprite.cs:150-155)"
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
            if name != "texture" or target.suffix.lower() != ".png":
                continue
            area = texture_rect(element)
            if area is None:
                continue
            size = png_size(target)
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


def resolve_item(
    identifier: str, items: dict[str, ET.Element], seen: tuple[str, ...] = ()
) -> ET.Element | None:
    """Return the item the game builds for ``identifier``, its variant chain merged.

    The game merges a variant onto its parent's already merged definition, parents
    first (PrefabCollection.cs:202-213, ItemPrefab.cs:1813-1815), so a variant of a
    variant gets its grandparent's elements too.

    Args:
        identifier: The item to resolve (any case).
        items: Item definitions by lower-case identifier.
        seen: The variants already on this chain, to catch a cycle.

    Returns:
        The merged element (the definition itself when it is no variant), or None
        when the item or a parent on its chain is missing.

    Raises:
        MergeError: The chain has a cycle, or a variant uses a merge feature this
            checker does not reproduce.
    """
    key = identifier.lower()
    item = items.get(key)
    if item is None:
        return None
    parent = (attr(item, "variantof") or "").lower()
    if not parent:
        return item
    if parent == key or parent in seen:
        raise MergeError(f"variant cycle through {parent}")
    base = resolve_item(parent, items, (*seen, key))
    if base is None:
        return None
    return merge_variant(base, item)


def diff_elements(a: ET.Element, b: ET.Element, here: str = "") -> str | None:
    """Return where two elements first differ, or None when they are equal.

    Tags, attribute names and values compare exactly; child elements compare in
    order; text, tails and comments are ignored. The utility arm's drift check and
    the advanced medic arm's comparison both use it.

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


# Items -------------------------------------------------------------------------


def mode_conditional(sprite: ET.Element) -> ET.Element | None:
    """Return a Wearable sprite's first Conditional with a ``mode``, or None."""
    for conditional in children(sprite, "Conditional"):
        if attr(conditional, "mode") is not None:
            return conditional
    return None


def sprite_mode(sprite: ET.Element) -> int | None:
    """Return the SwappableProsthetic mode a Wearable sprite is shown in, or None."""
    conditional = mode_conditional(sprite)
    if conditional is None:
        return None
    try:
        return int(attr(conditional, "mode") or "")
    except ValueError:
        return None


def is_true(value: str | None) -> bool:
    """Tell whether an XML boolean attribute is true."""
    return (value or "").strip().lower() == "true"


def parse_float(value: str | None) -> float | None:
    """Parse one number, or return None."""
    if value is None:
        return None
    try:
        return float(value)
    except ValueError:
        return None


def parse_vector(value: str | None) -> tuple[float, float] | None:
    """Parse an "x,y" pair of numbers, or return None."""
    parts = (value or "").split(",")
    if len(parts) != 2:
        return None
    x, y = parse_float(parts[0].strip()), parse_float(parts[1].strip())
    return None if x is None or y is None else (x, y)


def sprite_frame(item: ET.Element) -> tuple[float, float, float, float] | None:
    """Return (width, height, origin_x, origin_y) of an item's sprite in pixels."""
    sprites = children(item, "Sprite")
    if not sprites:
        return None
    rect = parse_ints(attr(sprites[0], "sourcerect"), 4)
    origin = parse_vector(attr(sprites[0], "origin") or "0.5,0.5")
    if rect is None or origin is None or rect[2] <= 0 or rect[3] <= 0:
        return None
    return rect[2], rect[3], origin[0] * rect[2], origin[1] * rect[3]


def grip_point(item: ET.Element, component: ET.Element) -> tuple[float, float] | None:
    """Return the sprite pixel the hand holds: the origin plus handle1, y up.

    A Holdable's handle is in sprite pixels (the game scales it by the item's
    scale); a MeleeWeapon's or Throwable's is in drawn pixels and is divided by the
    item's scale here (see UNSCALED_HANDLES). None when something does not parse.
    """
    frame = sprite_frame(item)
    handle = parse_vector(attr(component, "handle1") or "0,0")
    scale = parse_float(attr(item, "scale") or "1")
    if frame is None or handle is None or not scale:
        return None
    if component.tag.lower() in UNSCALED_HANDLES:
        handle = (handle[0] / scale, handle[1] / scale)
    return frame[2] + handle[0], frame[3] - handle[1]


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


def check_grip(merged: ET.Element, holdable: ET.Element, label: str) -> Iterator[str]:
    """Yield a problem when the hand would grip a point outside the tool's sprite.

    The handle-unit rule: a MeleeWeapon's or Throwable's handle is in drawn pixels, a
    Holdable's in sprite pixels (see UNSCALED_HANDLES and grip_point).

    Args:
        merged: A tool merged onto its parent.
        holdable: Its one holdable-type component.
        label: How to name the tool in messages.
    """
    grip = grip_point(merged, holdable)
    frame = sprite_frame(merged)
    if grip is not None and frame is not None and not (
        0 <= grip[0] <= frame[0] and 0 <= grip[1] <= frame[1]
    ):
        yield (
            f"{label}: the hand grips sprite point ({grip[0]:g}, {grip[1]:g}), "
            f"outside the {frame[0]:g}x{frame[1]:g} sprite (check the handle's "
            "units: a MeleeWeapon's is in drawn pixels, a Holdable's in sprite "
            "pixels)"
        )
