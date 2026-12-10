"""Check the Prosthetics Plus content package against an installed Barotrauma.

Usage (from the repo root)::

    python tests/check_xml.py [mod_dir] [--game-dir DIR] [--only PART]

The install comes from ``--game-dir``, else the ``BAROTRAUMA_DIR`` environment
variable, else ``D:/Steam Library/steamapps/common/Barotrauma``. ``mod_dir``
defaults to the ``ProstheticsPlus`` folder next to this script's folder.
``--only utility-arm``, ``--only medic-arm``, ``--only diver-arm``,
``--only security-arm``, ``--only descendant-arms``, ``--only eyes``, ``--only legs`` or
``--only chest`` runs one
part's rules on a package that holds only that part, without the bundle checks or the arm light's rules
(which span every arm, so they run only on the whole package).

The engine (how the game reads the files) is ``checks/engine.py``; each arm's rules
are ``checks/utility_arm.py``, ``checks/medic_arm.py``, ``checks/diver_arm.py`` and
``checks/security_arm.py``, the DLC weapon arms' ``checks/descendant_arms.py``, and the
arm light's (shared by every arm)
``checks/arm_light.py``, and the eye items', the scooter leg's and the chest implants'
``checks/eyes.py``, ``checks/legs.py`` and ``checks/chest.py``.
Checks, against the real game and Home & Harbor DLC files:

1. every mod XML file parses, every filelist content entry has a ``file`` that
   exists, the filelist registers at least one Item file, every Item file is in the
   mod folder and is checked, and the Item files are read the way the game's item
   loader reads them (root ``<Items>``, prefabs directly inside), so every item of
   each arm must be defined there;
2. every texture and sound path resolves (``%ModDir%`` to the mod folder,
   ``%ModDir:<package name>%`` to that DLC's folder, ``Content/...`` to the game
   folder), every sourcerect, sheetindex and sheetelementsize parses, a sheetindex
   has a usable sheetelementsize, and the area the game draws (the sheet cell when
   there is a sheetindex, else the sourcerect) fits its PNG;
3. no identifier is defined twice in the mod (across all its Item files), the only
   ``<Override>``s are the utility arm's, the DLC welding tool's and the five DLC weapon
   arms' and their tools' (each must override a game or DLC item), and no other item's
   id already exists in the game or DLC;
4. every ``spawnwithid`` id, ``variantof`` base, Fabricate/Deconstruct item and Price
   ``storeidentifier`` exists (items and stores: those in the Item files the
   installed Vanilla and DLC filelists register), and every recipe entry names an
   item (a RequiredItem by identifier or tag, a Deconstruct Item by identifier);
5. every new item has non-empty name and description texts, no text key is defined
   twice, and every ``<Override>`` text key replaces a key the DLC's English texts
   define;
6. the utility arm's rules (``checks/utility_arm.py``: drift against the installed
   DLC arm, modes, the tools, the plasma flame), the medic arms' rules
   (``checks/medic_arm.py``: the arms, their tools, the advanced arm), the Diver's
   Arm's rules (``checks/diver_arm.py``: the arm, its look against the DLC harpoon arm
   with its forearm cut at the wrist, its recipe and price, its gun against the DLC
   arm's gun, its knife and sonar), the Security Arm's rules
   (``checks/security_arm.py``: the arm and its look against the DLC arm blade and
   the Medic Arm, its container with the weapon mount closed without LuaCs, the
   mount's weapons one-handed in the installed game, its recipe, price and texts, its
   stun baton), the DLC weapon arms' rules (``checks/descendant_arms.py``: each arm and
   tool override built again from the installed DLC item and the intended changes, the
   modes, no flashlight slot left on a tool) and
   the arm light's rules (``checks/arm_light.py``: no arm has a light or panel of its
   own, every arm has the shared flashlight (its last tool but for the Diver's Arm's flare launcher), the flashlight tool, the
   tools' beams, the DLC welder override's drift), the eye items' rules
   (``checks/eyes.py``: each copied part against the installed DLC eyes and health
   scanner, recipe, price, loot and tint) and the scooter leg's (``checks/legs.py``:
   the Descendant leg's look and Wearables plus the scooter leg's parts against the
   installed DLC legs, the motor sprite, recipe and price) and the chest implants'
   (``checks/chest.py``: slots, protection at two thirds of the installed originals',
   limbs, the port and its glow, recipe, price, loot and tint);
7. the bundle: the filelist is named ``Prosthetics Plus``, lists the old package
   names ``Prosthetic Arms Plus`` (this package's development name), ``Utility Arm
   Plus`` and ``Medic Arm`` in ``altnames`` (comma-separated and
   trimmed, XMLExtensions.cs:316, ContentPackage.cs:444-445, matched exactly,
   :546), and registers the nine item files and the text file;
8. installed XML files that cannot be read, and registered Item files that are
   missing, are named in the output; the run fails when one of them is a file these
   checks need (Vanilla.xml, a DLC filelist, either prosthetics XML, tools.xml).

Prints one line per problem and exits with status 1 when there is any, or 2 when
the install is missing.
"""

import argparse
import os
import sys
import xml.etree.ElementTree as ET
from collections.abc import Callable, Iterator, Sequence
from dataclasses import dataclass
from pathlib import Path

from checks import (
    arm_light,
    chest,
    descendant_arms,
    diver_arm,
    eyes,
    legs,
    medic_arm,
    security_arm,
    utility_arm,
)
from checks.engine import (  # noqa: F401  (re-exported for the tests)
    DEFAULT_GAME_DIR,
    DLC_NAME,
    NOT_CONTENT_FILES,
    PARSE_ERRORS,
    PNG_SIGNATURE,
    GameIndex,
    MergeError,
    attr,
    build_game_index,
    check_paths,
    children,
    diff_elements,
    grip_point,
    is_needed_file,
    loaded_prefabs,
    merge_variant,
    parse_xml,
    png_size,
    resolve_item,
    resolve_path,
    split_list,
    store_ids,
)

PACKAGE_NAME = "Prosthetics Plus"
# The packages this one replaces; a local copy that names them keeps old saves loading.
ALT_NAMES = ("Prosthetic Arms Plus", "Utility Arm Plus", "Medic Arm")
# (filelist element, file) that the bundle must register.
REGISTERED_FILES = (
    ("Item", "%ModDir%/Items/utilityarm.xml"),
    ("Item", "%ModDir%/Items/medicarm.xml"),
    ("Item", "%ModDir%/Items/diverarm.xml"),
    ("Item", "%ModDir%/Items/securityarm.xml"),
    ("Item", "%ModDir%/Items/descendantarms.xml"),
    ("Item", "%ModDir%/Items/armlight.xml"),
    ("Item", "%ModDir%/Items/eyes.xml"),
    ("Item", "%ModDir%/Items/legs.xml"),
    ("Item", "%ModDir%/Items/chest.xml"),
    ("Text", "%ModDir%/Texts/English.xml"),
)

Defined = dict[str, tuple[str, ET.Element, bool]]


@dataclass(frozen=True)
class Part:
    """One arm's rule set: the ids it must define, its overrides and its checks."""

    name: str
    required_ids: tuple[str, ...]
    override_ids: tuple[str, ...]
    check: Callable[[Defined, Path, Path, GameIndex, set[str]], Iterator[str]]


UTILITY_ARM = Part(
    "utility-arm",
    utility_arm.REQUIRED_IDS,
    utility_arm.OVERRIDE_IDS,
    lambda defined, game_dir, mod_dir, index, _keys: utility_arm.check_part(
        defined, game_dir, mod_dir, index
    ),
)
MEDIC_ARM = Part(
    "medic-arm", medic_arm.REQUIRED_IDS, medic_arm.OVERRIDE_IDS, medic_arm.check_part
)
DIVER_ARM = Part(
    "diver-arm", diver_arm.REQUIRED_IDS, diver_arm.OVERRIDE_IDS, diver_arm.check_part
)
SECURITY_ARM = Part(
    "security-arm",
    security_arm.REQUIRED_IDS,
    security_arm.OVERRIDE_IDS,
    security_arm.check_part,
)
DESCENDANT_ARMS = Part(
    "descendant-arms",
    descendant_arms.REQUIRED_IDS,
    descendant_arms.OVERRIDE_IDS,
    lambda defined, game_dir, mod_dir, index, _keys: descendant_arms.check_part(
        defined, game_dir, mod_dir, index
    ),
)
ARM_LIGHT = Part(
    "arm-light",
    arm_light.REQUIRED_IDS,
    arm_light.OVERRIDE_IDS,
    lambda defined, game_dir, mod_dir, index, _keys: arm_light.check_part(
        defined, game_dir, mod_dir, index
    ),
)
EYES = Part("eyes", eyes.REQUIRED_IDS, eyes.OVERRIDE_IDS, eyes.check_part)
LEGS = Part("legs", legs.REQUIRED_IDS, legs.OVERRIDE_IDS, legs.check_part)
CHEST = Part("chest", chest.REQUIRED_IDS, chest.OVERRIDE_IDS, chest.check_part)
PARTS = (
    UTILITY_ARM,
    MEDIC_ARM,
    DIVER_ARM,
    SECURITY_ARM,
    DESCENDANT_ARMS,
    ARM_LIGHT,
    EYES,
    LEGS,
    CHEST,
)


def check_package(
    game_dir: Path,
    mod_dir: Path,
    index: GameIndex,
    parts: Sequence[Part] = PARTS,
    bundle: bool = True,
) -> list[str]:
    """Run every check on the mod folder and return the problems found.

    Args:
        game_dir: The Barotrauma install folder.
        mod_dir: The content package folder (holds filelist.xml).
        index: The game index from :func:`build_game_index`.
        parts: The parts whose rules run (default: all nine).
        bundle: Whether to run the bundle checks (check 7).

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
    if bundle:
        problems.extend(check_bundle(filelist))

    item_files: list[Path] = []
    text_roots: list[ET.Element] = []
    for element in filelist:
        if element.tag in NOT_CONTENT_FILES:
            continue
        value = attr(element, "file")
        if value is None:
            # ContentFile.CreateFromXElement refuses it (ContentFile.cs:119-123).
            problems.append(
                f"filelist.xml: <{element.tag}> has no file attribute; the game "
                "refuses it"
            )
            continue
        target, _ = resolve_path(value, game_dir, mod_dir, index.packages)
        if target is None or not target.is_file():
            problems.append(
                f'filelist.xml: <{element.tag} file="{value}"> does not exist'
            )
        elif element.tag.lower() == "item":
            item_files.append(target)
        elif element.tag.lower() == "text" and target in parsed:
            text_roots.append(parsed[target])
    mod_keys, override_keys = text_keys(text_roots)
    problems.extend(check_text_keys(text_roots))

    if not item_files:
        problems.append("filelist.xml: registers no Item file")
    roots: list[tuple[str, ET.Element]] = []
    for path in item_files:
        if not path.resolve().is_relative_to(mod_dir.resolve()):
            problems.append(
                f"filelist.xml: Item file {path} is outside the mod folder, so it is "
                "not checked"
            )
        elif path not in parsed:
            problems.append(
                f"filelist.xml: Item file {path.relative_to(mod_dir).as_posix()} was "
                "not checked (it did not parse as XML)"
            )
        else:
            roots.append((path.relative_to(mod_dir).as_posix(), parsed[path]))
    problems.extend(check_items(roots, game_dir, mod_dir, index, mod_keys, parts))
    for key in override_keys:
        if key not in index.text_keys:
            problems.append(
                f"Texts: <Override> key {key} is not in the {DLC_NAME} English texts, "
                "so it overrides nothing"
            )
    return list(dict.fromkeys(problems))


def text_keys(roots: Sequence[ET.Element]) -> tuple[set[str], list[str]]:
    """Return the mod's text keys and its ``<Override>`` text keys, lower case.

    A key whose text is empty does not count as defined: the game would show nothing.
    """
    keys: set[str] = set()
    overrides: list[str] = []
    for root in roots:
        for child in root:
            if child.tag.lower() == "override":
                overrides.extend(key.tag.lower() for key in child)
            elif (child.text or "").strip():
                keys.add(child.tag.lower())
    return keys, overrides


def check_text_keys(roots: Sequence[ET.Element]) -> Iterator[str]:
    """Yield a problem for each text key defined twice (the second would win silently).

    Keys inside ``<Override>`` are counted apart from the others.
    """
    seen: set[tuple[bool, str]] = set()
    for root in roots:
        for child in root:
            if not isinstance(child.tag, str):
                continue
            overriding = child.tag.lower() == "override"
            for key in (list(child) if overriding else [child]):
                entry = (overriding, key.tag.lower())
                if entry in seen:
                    where = " in <Override>" if overriding else ""
                    yield (
                        f"Texts: text key {key.tag.lower()} is defined more than "
                        f"once{where}"
                    )
                seen.add(entry)


def check_bundle(filelist: ET.Element) -> Iterator[str]:
    """Yield the bundle's filelist problems (check 7)."""
    name = (attr(filelist, "name") or "").strip()
    if name != PACKAGE_NAME:
        yield f'filelist.xml: name is "{name}", want "{PACKAGE_NAME}"'
    alt_names = [n.strip() for n in (attr(filelist, "altnames") or "").split(",")]
    for old in ALT_NAMES:
        if old not in alt_names:
            yield (
                f'filelist.xml: altnames lacks "{old}", so a save that lists the old '
                "package would not find this one"
            )
    registered = {
        (element.tag.lower(), attr(element, "file") or "") for element in filelist
    }
    for tag, file in REGISTERED_FILES:
        if (tag.lower(), file) not in registered:
            yield f'filelist.xml: does not register <{tag} file="{file}">'


def check_items(
    roots: Sequence[tuple[str, ET.Element]],
    game_dir: Path,
    mod_dir: Path,
    index: GameIndex,
    mod_keys: set[str],
    parts: Sequence[Part] = PARTS,
) -> Iterator[str]:
    """Yield the problems in the mod's registered item files.

    Args:
        roots: (mod-relative file name, root element) of each Item file the
            filelist registers.
        game_dir: The Barotrauma install folder.
        mod_dir: The content package folder.
        index: The game index.
        mod_keys: The text keys the mod's Text files define (not overrides).
        parts: The parts whose rules run.
    """
    allowed = {i for part in parts for i in part.override_ids}
    defined: Defined = {}
    for source, root in roots:
        yield from check_paths(root, source, game_dir, mod_dir, index)
        for item, overriding in loaded_prefabs(root):
            identifier = (attr(item, "identifier") or item.tag).lower()
            if overriding and identifier not in allowed:
                only = ", ".join(sorted(allowed)) or "nothing"
                yield (
                    f"{source}: {identifier} is an <Override>; this mod adds new "
                    f"items and overrides only {only}"
                )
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
                    # The game skips such an entry with an error (ItemPrefab.cs:313-319,
                    # 1368-1373); only a RequiredItem may name a tag instead.
                    by_tag = tag == "fabricate" and bool(attr(ref, "tag"))
                    if not ref_id and not by_tag:
                        want = "identifier"
                        if tag == "fabricate":
                            want = "identifier or tag"
                        yield (
                            f"{source}: {identifier}: a <{recipe.tag}> <{ref.tag}> has "
                            f"no {want}"
                        )
                    if ref_id and ref_id not in known:
                        yield (
                            f"{source}: {identifier}: <{recipe.tag}> item "
                            f"{ref_id} does not exist"
                        )
        for store in store_ids(item):
            if store not in index.stores:
                yield (
                    f"{source}: {identifier}: storeidentifier {store} is not a store "
                    "the game or DLC sells from"
                )
        if not overriding:
            for key in (f"entityname.{identifier}", f"entitydescription.{identifier}"):
                if key not in mod_keys:
                    yield (
                        f"{source}: {identifier}: text key {key} missing from the "
                        "mod's texts"
                    )

    for part in parts:
        for identifier in part.required_ids:
            if identifier not in defined:
                yield (
                    f"{identifier} is not defined in an Item file registered in "
                    "filelist.xml"
                )

    for part in parts:
        yield from part.check(defined, game_dir, mod_dir, index, mod_keys)


def main(argv: list[str] | None = None) -> int:
    """Run the checks from the command line and return the exit status."""
    default_mod = Path(__file__).resolve().parent.parent / "ProstheticsPlus"
    parser = argparse.ArgumentParser(description="Check the Prosthetics Plus XML.")
    parser.add_argument(
        "mod_dir", type=Path, nargs="?", default=default_mod,
        help="package folder (has filelist.xml); default: ProstheticsPlus",
    )
    parser.add_argument(
        "--game-dir", type=Path,
        default=Path(os.environ.get("BAROTRAUMA_DIR", DEFAULT_GAME_DIR)),
        help="Barotrauma install folder; default: $BAROTRAUMA_DIR or the Steam path",
    )
    parser.add_argument(
        "--only", choices=[part.name for part in PARTS if part is not ARM_LIGHT],
        help="run one part's rules on a package of that part alone, without the "
        "bundle checks",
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
    parts = [part for part in PARTS if args.only in (None, part.name)]
    problems = check_package(
        args.game_dir, args.mod_dir, index, parts, bundle=args.only is None
    )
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
