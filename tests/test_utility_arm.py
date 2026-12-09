"""Tests for tests/check_xml.py (the utility arm) on fixture strings and a fake install.

Run from the repo root with ``python -m unittest discover -s tests -p "test_*.py"``
(or pytest, or ``python tests/test_utility_arm.py``). The fixture package holds
the utility arm alone, so the checks run with only its rules (UTILITY_ARM), without
the bundle checks.
"""

import contextlib
import copy
import io
import os
import struct
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import check_xml  # noqa: E402
from checks import utility_arm  # noqa: E402

ONLY = ["--only", "utility-arm"]
PARTS = (check_xml.UTILITY_ARM,)

DLC = "%ModDir%/Content/p.png"
OURS = "%ModDir:Home &amp; Harbor Expansion%/Content/p.png"

def wearable(side: str, tex: str, extra: str = "", light: str = "") -> str:
    """Return a fixture Wearable with mode 0-3 sprites (right mode 3 is the 1x1).

    ``light`` goes inside the forearm sprite (the arm carries none; a test adds one).
    """
    hand, arm = f"{side}Hand", f"{side}Forearm"
    weld = "0,0,1,1" if side == "Right" else "4,0,4,4"

    def sprite(name: str, rect: str, mode: int) -> str:
        return (
            f'<Sprite name="{name}" texture="{tex}" sourcerect="{rect}" limb="{hand}" '
            f'depthlimb="{arm}"><Conditional mode="{mode}" '
            'targetitemcomponent="SwappableProsthetic"/></Sprite>'
        )

    return (
        f'<Wearable limbtype="{arm}" slots="Any,{side}HandProsthetic">'
        f'<Sprite name="Forearm" texture="{tex}" sourcerect="0,0,8,8" limb="{arm}">'
        f"{light}</Sprite>"
        + sprite("Hand", "0,0,4,4", 0)
        + sprite("Screwdriver", "4,0,4,4", 1)
        + sprite("Wrench", "8,0,4,4", 2)
        + sprite("Welding tool", weld, 3)
        + extra
        + '<Sound file="Content/s.ogg"/></Wearable>'
    )


def arm(
    tex: str,
    capacity: str,
    spawn: str,
    extras: tuple[str, str] = ("", ""),
    light: str = "",
    interface: str = "",
    quality: str = "",
    skill: str = "",
) -> str:
    """Return a fixture utilityarmprosthetic (``light`` in each forearm sprite).

    ``quality`` is the mod arm's Quality component and ``skill`` its recipe's added
    RequiredSkill (the DLC arm has neither).
    """
    return (
        '<Item identifier="utilityarmprosthetic" tags="prosthetic">'
        f'<Sprite texture="{tex}" sourcerect="0,0,16,16"/>'
        f'<Fabricate>{skill}<RequiredItem identifier="steel"/></Fabricate>'
        + quality
        + wearable("Left", tex, extras[0], light)
        + wearable("Right", tex, extras[1], light)
        + f'<ItemContainer capacity="{capacity}" SpawnWithIdOnce="true" '
        f'spawnwithid="{spawn}"/>'
        + interface
        + f'<SwappableProsthetic><SwapSound file="{tex.replace("p.png", "s.ogg")}"/>'
        "</SwappableProsthetic></Item>"
    )


def mode_sprite(side: str, mode: int) -> str:
    """Return the intended mode 4, 5 or 6 sprite of one Wearable of the mod's arm.

    Mode 4 copies that Wearable's mode 3 sprite, modes 5 and 6 its mode 0 hand sprite.
    """
    hand, forearm = f"{side}Hand", f"{side}Forearm"
    name = utility_arm.MODE_NAMES[mode]
    if mode in (5, 6):
        rect = "0,0,4,4"
    else:
        rect = "4,0,4,4" if side == "Left" else "0,0,1,1"
    return (
        f'<Sprite name="{name}" texture="{OURS}" sourcerect="{rect}" limb="{hand}" '
        f'depthlimb="{forearm}"><Conditional mode="{mode}" '
        'targetitemcomponent="SwappableProsthetic"/></Sprite>'
    )


SKILL = '<RequiredSkill identifier="mechanical" level="50"/>'
ORIGINAL = "utilityarm_screwdriver,utilityarm_wrench,utilityarm_weldingtool"
FIVE = ORIGINAL + ",utilityarm_plasmacutter,utilityarm_crowbar"
SIX = FIVE + ",armflashlight"
MOD_ARM = arm(
    OURS,
    "6",
    SIX,
    (
        mode_sprite("Left", 4) + mode_sprite("Left", 5) + mode_sprite("Left", 6),
        mode_sprite("Right", 4) + mode_sprite("Right", 5) + mode_sprite("Right", 6),
    ),
    quality="<Quality/>",
    skill=SKILL,
)

WELDER_PARTS = (
    '<Body width="1" height="1"/>'
    f'<Sprite name="W" texture="{DLC}" sourcerect="0,0,8,4" limb="RightHand"/>'
    # handle1 as the DLC welder has it (Prosthetics.xml:457): by the engine's handle-unit
    # rule the merged cutter's grip is then on its sprite, not at the vanilla handle1.
    '<Holdable slots="RightHand,LeftHand" aimpos="100,0" handle1="0,0"/>'
    '<RepairTool barrelpos="18,2"/><ItemContainer hideitems="true"/>'
)
REMOVE = (
    '<ItemComponent><StatusEffect type="OnNotContained" targettype="This" delay="1">'
    "<Remove/></StatusEffect></ItemComponent>"
)
TOOL_CLEARS = "<ClearAll><PreferredContainer/><Price/></ClearAll>"

VANILLA_ITEMS = """<Items>
  <Item identifier="steel"><Sprite texture="Content/v.png" sourcerect="0,0,4,4"/></Item>
  <Item identifier="screwdriver"><Sprite texture="Content/v.png"/></Item>
  <Item identifier="wrench"><Sprite texture="Content/v.png"/></Item>
  <Item identifier="weldingtool"><Sprite texture="Content/v.png"/>
    <RepairTool barrelpos="35,12"><ParticleEmitter particle="weld"/></RepairTool></Item>
  <Item identifier="plasmacutter" Scale="0.5"><Price baseprice="1"/>
    <Quality><QualityStat stattype="RepairToolStructureDamageMultiplier" value="0.1"/></Quality>
    <Sprite texture="Content/v.png" sourcerect="0,0,16,8"/>
    <Body radius="40" width="60"/>
    <Holdable slots="Any,RightHand+LeftHand" handle1="-60,-21"/>
    <RepairTool barrelpos="55,10">
      <RequiredItems items="oxygensource,weldingtoolfuel" type="Contained"/>
      <ParticleEmitter particle="plasma"/>
      <sound file="Content/Items/Tools/PlasmaCutterLoop.ogg"/>
      <LightComponent LightColor="204,178,255,100"/></RepairTool>
    <ItemContainer capacity="1"><Containable items="weldingtoolfuel,oxygensource"/>
    </ItemContainer></Item>
  <Item identifier="crowbar" Scale="0.5"><Sprite texture="Content/v.png" sourcerect="0,0,16,4"/>
    <Body width="120" height="20"/><MeleeWeapon slots="RightHand+LeftHand,Any"/>
    <Quality><QualityStat stattype="StrikingPowerMultiplier" value="0.1"/></Quality></Item>
  <Item identifier="flashlight"><Sprite texture="Content/v.png"/></Item>
</Items>"""

DLC_ITEMS = f"""<Items>
  {arm(DLC, "3", ORIGINAL)}
  <Item identifier="utilityarmprosthetic_damaged" variantof="utilityarmprosthetic">
    <Wearable><StatusEffect type="OnWearing"/></Wearable><Wearable/>
  </Item>
  <Item identifier="utilityarm_screwdriver" variantof="screwdriver">{REMOVE}</Item>
  <Item identifier="utilityarm_wrench" variantof="wrench">{REMOVE}</Item>
  <Item identifier="utilityarm_weldingtool" variantof="weldingtool">{WELDER_PARTS}{REMOVE}</Item>
</Items>"""

MOD_CUTTER = (
    '<Item identifier="utilityarm_plasmacutter" variantof="plasmacutter">'
    + TOOL_CLEARS
    + WELDER_PARTS.replace('height="1"/>', 'height="1" radius="0"/>', 1).replace(
        DLC, OURS
    )
    + REMOVE
    + "</Item>"
)
MOD_CROWBAR = (
    '<Item identifier="utilityarm_crowbar" variantof="crowbar" scale="0.35">'
    "<ClearAll><MeleeWeapon/></ClearAll>"
    '<Body width="1" height="1"/><Holdable slots="RightHand,LeftHand"/>'
    + REMOVE
    + "</Item>"
)
# The package's shared flashlight (Items/armlight.xml), the arm's mode 6; its own rules
# are tests/test_arm_light.py's.
MOD_FLASHLIGHT = '<Item identifier="armflashlight" variantof="flashlight"/>'
MOD_ITEMS = (
    f"<Items><Override>{MOD_ARM}</Override>{MOD_CUTTER}{MOD_CROWBAR}{MOD_FLASHLIGHT}"
    "</Items>"
)

MOD_TEXT = """<infotexts language="English">
  <entityname.utilityarm_plasmacutter>C</entityname.utilityarm_plasmacutter>
  <entitydescription.utilityarm_plasmacutter>C</entitydescription.utilityarm_plasmacutter>
  <entityname.utilityarm_crowbar>B</entityname.utilityarm_crowbar>
  <entitydescription.utilityarm_crowbar>B</entitydescription.utilityarm_crowbar>
  <entityname.armflashlight>F</entityname.armflashlight>
  <entitydescription.armflashlight>F</entitydescription.armflashlight>
  <Override>
    <entitydescription.utilityarmprosthetic>Five</entitydescription.utilityarmprosthetic>
  </Override>
</infotexts>"""

DLC_TEXT = """<infotexts language="English">
  <entityname.utilityarmprosthetic>Arm</entityname.utilityarmprosthetic>
  <entitydescription.utilityarmprosthetic>Three</entitydescription.utilityarmprosthetic>
</infotexts>"""

# Content/ContentPackages/Vanilla.xml: the engine reads only the Item files it lists.
VANILLA_FILELIST = """<contentpackage name="Vanilla">
  <Item file="Content/Items/items.xml" />
</contentpackage>"""

DLC_FILELIST = """<ContentPackage name="Home &amp; Harbor Expansion">
  <Item file="%ModDir%/Content/Items/p.xml"/>
  <Text file="%ModDir%/Content/Texts/English/EnglishDLC.xml"/>
</ContentPackage>"""

FILELIST = """<contentpackage name="Mod">
  <Item file="%ModDir%/Items/items.xml" />
  <Text file="%ModDir%/Texts/English.xml" />
</contentpackage>"""


def png(width: int, height: int) -> bytes:
    """Return just enough of a PNG file for the header to name its size."""
    header = struct.pack(">I4sII", 13, b"IHDR", width, height)
    return check_xml.PNG_SIGNATURE + header + b"\0" * 9


def make_world(
    root: Path, items: str = MOD_ITEMS, dlc_items: str = DLC_ITEMS
) -> tuple[Path, Path]:
    """Write a fake install (game + Home & Harbor) and mod under ``root``."""
    game = root / "game"
    (game / "Content" / "Items").mkdir(parents=True)
    vanilla = game / "Content" / "Items" / "items.xml"
    vanilla.write_text(VANILLA_ITEMS, encoding="utf-8")
    (game / "Content" / "ContentPackages").mkdir()
    registered = game / "Content" / "ContentPackages" / "Vanilla.xml"
    registered.write_text(VANILLA_FILELIST, encoding="utf-8")
    (game / "Content" / "v.png").write_bytes(png(16, 16))
    (game / "Content" / "s.ogg").write_bytes(b"ogg")
    (game / "Content" / "Lights").mkdir()
    (game / "Content" / "Lights" / "lightcone.png").write_bytes(png(16, 16))
    (game / "Content" / "Items" / "Tools").mkdir()
    (game / "Content" / "Items" / "Tools" / "PlasmaCutterLoop.ogg").write_bytes(b"ogg")
    dlc = game / "DLC" / "Home & Harbor"
    (dlc / "Content" / "Items").mkdir(parents=True)
    (dlc / "filelist.xml").write_text(DLC_FILELIST, encoding="utf-8")
    (dlc / "Content" / "Items" / "p.xml").write_text(dlc_items, encoding="utf-8-sig")
    (dlc / "Content" / "Texts" / "English").mkdir(parents=True)
    texts = dlc / "Content" / "Texts" / "English" / "EnglishDLC.xml"
    texts.write_text(DLC_TEXT, encoding="utf-8-sig")
    (dlc / "Content" / "p.png").write_bytes(png(32, 32))
    (dlc / "Content" / "s.ogg").write_bytes(b"ogg")
    mod = root / "mod"
    (mod / "Items").mkdir(parents=True)
    (mod / "Texts").mkdir()
    (mod / "filelist.xml").write_text(FILELIST, encoding="utf-8")
    (mod / "Items" / "items.xml").write_text(items, encoding="utf-8")
    (mod / "Texts" / "English.xml").write_text(MOD_TEXT, encoding="utf-8")
    return game, mod


def problems_for(
    items: str = MOD_ITEMS,
    dlc_items: str = DLC_ITEMS,
    filelist: str = FILELIST,
    text: str = MOD_TEXT,
) -> list[str]:
    """Run the package check on a fake world built from the given XML."""
    with tempfile.TemporaryDirectory() as tmp:
        game, mod = make_world(Path(tmp), items, dlc_items)
        (mod / "filelist.xml").write_text(filelist, encoding="utf-8")
        (mod / "Texts" / "English.xml").write_text(text, encoding="utf-8")
        index = check_xml.build_game_index(game)
        return check_xml.check_package(game, mod, index, PARTS, bundle=False)


def merged(base: str, variant: str) -> ET.Element:
    """Merge two fixture item strings."""
    return check_xml.merge_variant(ET.fromstring(base), ET.fromstring(variant))


class PackageTest(unittest.TestCase):
    """check_package on the fake install."""

    def test_clean_package_has_no_problems(self) -> None:
        """The fixture mod follows every rule."""
        assert problems_for() == []

    def test_unparsable_file_is_reported(self) -> None:
        """Broken XML is reported."""
        assert any("does not parse" in p for p in problems_for("<Items><Item"))

    def test_dlc_path_and_sourcerect_are_checked(self) -> None:
        """A DLC path resolves through the package name; a rect must fit the PNG."""
        problems = problems_for(MOD_ITEMS.replace("Content/p.png", "Content/q.png", 1))
        assert any("not found at" in p and "Home & Harbor" in p for p in problems)
        moved = MOD_ITEMS.replace('sourcerect="0,0,16,16"', 'sourcerect="20,0,16,16"')
        problems = problems_for(moved)
        assert any("does not fit inside the 32x32 texture" in p for p in problems)

    def test_unknown_package_and_own_moddir_are_reported(self) -> None:
        """%ModDir% inside the override means this mod, where the DLC art is not."""
        renamed = MOD_ITEMS.replace("Home &amp; Harbor Expansion", "Nope", 1)
        problems = problems_for(renamed)
        assert any('names package "Nope"' in p for p in problems)
        problems = problems_for(MOD_ITEMS.replace(OURS, DLC, 1))
        assert any("not found at" in p for p in problems)

    def test_unknown_ids_are_reported(self) -> None:
        """spawnwithid, variantof and recipe ids must exist."""
        bad = MOD_ITEMS.replace("utilityarm_crowbar,", "utilityarm_drill,", 1)
        want = "spawnwithid utilityarm_drill does not exist"
        assert any(want in p for p in problems_for(bad))
        bad = MOD_ITEMS.replace('variantof="crowbar"', 'variantof="nosuchitem"')
        assert any("variantof base nosuchitem" in p for p in problems_for(bad))
        bad = MOD_ITEMS.replace('identifier="steel"', 'identifier="unobtainium"')
        assert any("item unobtainium does not exist" in p for p in problems_for(bad))

    def test_missing_text_is_reported(self) -> None:
        """Both new tools need names and descriptions; the override needs none."""
        with tempfile.TemporaryDirectory() as tmp:
            game, mod = make_world(Path(tmp))
            text = MOD_TEXT.replace(
                "<entityname.utilityarm_crowbar>B</entityname.utilityarm_crowbar>", ""
            )
            (mod / "Texts" / "English.xml").write_text(text, encoding="utf-8")
            index = check_xml.build_game_index(game)
            problems = check_xml.check_package(game, mod, index, PARTS, bundle=False)
        assert problems == [
            "Items/items.xml: utilityarm_crowbar: text key entityname.utilityarm_crowbar "
            "missing from the mod's texts"
        ]

    def test_collision_is_reported(self) -> None:
        """A new tool may not reuse a game or DLC identifier."""
        bad = MOD_ITEMS.replace(
            'identifier="utilityarm_crowbar"', 'identifier="utilityarm_wrench"'
        )
        assert any("collides with a game or DLC item" in p for p in problems_for(bad))


class RegistrationTest(unittest.TestCase):
    """What the filelist registers, duplicates, texts and the install's own files."""

    def test_filelist_without_an_item_file_fails(self) -> None:
        """A filelist that registers no Item file checks nothing, so it fails."""
        filelist = FILELIST.replace('  <Item file="%ModDir%/Items/items.xml" />\n', "")
        problems = problems_for(filelist=filelist)
        assert "filelist.xml: registers no Item file" in problems
        assert any(
            "utilityarm_crowbar is not defined in an Item file registered" in p
            for p in problems
        )
        assert any("no <Override> of utilityarmprosthetic" in p for p in problems)

    def test_item_file_is_read_as_the_game_loads_it(self) -> None:
        """A root other than <Items> is one prefab; the items inside it never load."""
        renamed = MOD_ITEMS.replace("<Items>", "<ItemDefinitions>", 1).replace(
            "</Items>", "</ItemDefinitions>"
        )
        problems = problems_for(renamed)
        for want in (
            "utilityarm_plasmacutter is not defined in an Item file registered",
            "utilityarm_crowbar is not defined in an Item file registered",
            "no <Override> of utilityarmprosthetic in an Item file registered",
        ):
            assert any(want in p for p in problems), (want, problems)
        nested = MOD_ITEMS.replace(MOD_CROWBAR, f"<Group>{MOD_CROWBAR}</Group>")
        assert any(
            "utilityarm_crowbar is not defined in an Item file registered" in p
            for p in problems_for(nested)
        )

    def test_loaded_prefabs_follows_the_loader(self) -> None:
        """Override children are overrides, <Clear> loads nothing, any other is one."""
        root = ET.fromstring(
            '<Items><Item identifier="a"/><Override><Item identifier="b"/>'
            '<Items><Item identifier="c"/></Items></Override><Clear/>'
            '<Thing identifier="d"><Item identifier="e"/></Thing></Items>'
        )
        found = [(e.get("identifier"), o) for e, o in check_xml.loaded_prefabs(root)]
        assert found == [("a", False), ("b", True), ("c", True), ("d", False)]

    def test_tool_in_an_unregistered_file_is_not_defined(self) -> None:
        """A tool counts only when a registered Item file defines it."""
        with tempfile.TemporaryDirectory() as tmp:
            game, mod = make_world(Path(tmp), MOD_ITEMS.replace(MOD_CROWBAR, ""))
            (mod / "Items" / "extra.xml").write_text(
                f"<Items>{MOD_CROWBAR}</Items>", encoding="utf-8"
            )
            index = check_xml.build_game_index(game)
            problems = check_xml.check_package(game, mod, index, PARTS, bundle=False)
        assert problems == [
            "Items/items.xml: utilityarmprosthetic: spawnwithid utilityarm_crowbar "
            "does not exist",
            "utilityarm_crowbar is not defined in an Item file registered in "
            "filelist.xml",
        ]

    def test_duplicate_identifier_is_reported(self) -> None:
        """A second definition of an identifier is named, not silently dropped."""
        twice = MOD_ITEMS.replace(MOD_CROWBAR, MOD_CROWBAR + MOD_CROWBAR)
        assert problems_for(twice) == [
            "Items/items.xml: identifier utilityarm_crowbar is defined more than "
            "once (first in Items/items.xml)"
        ]

    def test_no_override_and_missing_tool(self) -> None:
        """The arm must be an <Override>, and both tools must be defined."""
        plain = MOD_ITEMS.replace("<Override>", "").replace("</Override>", "")
        problems = problems_for(plain)
        assert any("no <Override> of utilityarmprosthetic" in p for p in problems)
        assert any("collides with a game or DLC item" in p for p in problems)
        no_cutter = MOD_ITEMS.replace(MOD_CUTTER, "")
        assert problems_for(no_cutter) == [
            "Items/items.xml: utilityarmprosthetic: spawnwithid "
            "utilityarm_plasmacutter does not exist",
            "utilityarm_plasmacutter is not defined in an Item file registered in "
            "filelist.xml",
        ]

    def test_variantof_guard(self) -> None:
        """The crowbar must stay a variant of crowbar (doors ask for crowbar)."""
        bad = MOD_ITEMS.replace('variantof="crowbar"', 'variantof="wrench"')
        problems = problems_for(bad)
        want = "utilityarm_crowbar: variantof is wrench, want crowbar"
        assert any(want in p for p in problems), problems

    def test_deconstruct_ids_are_checked(self) -> None:
        """Deconstruct output ids must exist."""
        deconstruct = '<Deconstruct><Item identifier="nosuchmetal"/></Deconstruct>'
        bad = MOD_ITEMS.replace(
            f'<Fabricate>{SKILL}<RequiredItem identifier="steel"/></Fabricate>',
            f'<Fabricate>{SKILL}<RequiredItem identifier="steel"/></Fabricate>' + deconstruct,
            1,
        )
        problems = problems_for(bad)
        assert any(
            "utilityarmprosthetic: <Deconstruct> item nosuchmetal does not exist" in p
            for p in problems
        ), problems

    def test_override_text_key_must_exist_in_the_dlc(self) -> None:
        """A text <Override> must replace a key the DLC's English texts define."""
        bad = MOD_TEXT.replace(
            "entitydescription.utilityarmprosthetic", "entitydescription.utilityarmx"
        )
        assert problems_for(text=bad) == [
            "Texts: <Override> key entitydescription.utilityarmx is not in the "
            "Home & Harbor Expansion English texts, so it overrides nothing"
        ]

    def test_damaged_arm_must_exist_as_a_variant_of_the_arm(self) -> None:
        """The DLC's damaged arm must exist and inherit from the arm."""
        start = DLC_ITEMS.index('<Item identifier="utilityarmprosthetic_damaged"')
        end = DLC_ITEMS.index("</Item>", start) + len("</Item>")
        gone = DLC_ITEMS[:start] + DLC_ITEMS[end:]
        assert problems_for(dlc_items=gone) == [
            "the installed game has no utilityarmprosthetic_damaged, so its modes "
            "cannot be checked"
        ]
        other = DLC_ITEMS.replace(
            'variantof="utilityarmprosthetic"', 'variantof="armbladeprosthetic"'
        )
        assert problems_for(dlc_items=other) == [
            "the installed utilityarmprosthetic_damaged has "
            'variantof="armbladeprosthetic", want utilityarmprosthetic: it would '
            "not inherit the override"
        ]

    def test_unreadable_install_files_are_named(self) -> None:
        """A broken installed file is listed; a file the checks need fails the run."""
        with tempfile.TemporaryDirectory() as tmp:
            game, mod = make_world(Path(tmp))
            items = game / "DLC" / "Home & Harbor" / "Content" / "Items"
            (items / "Other.xml").write_text("<Items><Item", encoding="utf-8")
            # The engine reads only registered Item files, so register it.
            other = DLC_FILELIST.replace(
                "</ContentPackage>",
                '<Item file="%ModDir%/Content/Items/Other.xml"/></ContentPackage>',
            )
            (items.parent.parent / "filelist.xml").write_text(other, encoding="utf-8")
            index = check_xml.build_game_index(game)
            assert [p.name for p, _ in index.unreadable] == ["Other.xml"]
            assert check_xml.check_package(game, mod, index, PARTS, bundle=False) == []
            (items / "Prosthetics.xml").write_text("<Items", encoding="utf-8")
            needed = other.replace(
                "</ContentPackage>",
                '<Item file="%ModDir%/Content/Items/Prosthetics.xml"/></ContentPackage>',
            )
            (items.parent.parent / "filelist.xml").write_text(needed, encoding="utf-8")
            index = check_xml.build_game_index(game)
            problems = check_xml.check_package(game, mod, index, PARTS, bundle=False)
        assert len(problems) == 1, problems
        assert "Prosthetics.xml: the checks need this installed file" in problems[0]

    def test_main_names_skipped_install_files(self) -> None:
        """The command line prints a note for each unreadable installed file."""
        with tempfile.TemporaryDirectory() as tmp:
            game, mod = make_world(Path(tmp))
            items = game / "Content" / "Items"
            (items / "Broken.xml").write_text("<Items><Item", encoding="utf-8")
            # The engine reads only registered Item files, so register it.
            broken = VANILLA_FILELIST.replace(
                "</contentpackage>",
                '<Item file="Content/Items/Broken.xml" /></contentpackage>',
            )
            vanilla = game / "Content" / "ContentPackages" / "Vanilla.xml"
            vanilla.write_text(broken, encoding="utf-8")
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                status = check_xml.main([str(mod), "--game-dir", str(game)] + ONLY)
        assert status == 0
        assert "Broken.xml: cannot be read or parsed, skipped" in out.getvalue()


GAME_DIR = Path(os.environ.get("BAROTRAUMA_DIR", check_xml.DEFAULT_GAME_DIR))
PACKAGE = Path(__file__).resolve().parent.parent / "ProstheticsPlus"


@unittest.skipUnless((GAME_DIR / "Content").is_dir(), "Barotrauma is not installed")
class OnlyUtilityArmTest(unittest.TestCase):
    """``--only utility-arm`` on the real utility arm with its shared flashlight."""

    def test_only_utility_arm(self) -> None:
        """The arm, its welder override and the flashlight pass; arm-light is no choice."""
        with tempfile.TemporaryDirectory() as tmp:
            mod = Path(tmp) / "UtilityArm"
            (mod / "Items").mkdir(parents=True)
            (mod / "Texts").mkdir()
            for name in ("utilityarm.xml", "armlight.xml"):
                (mod / "Items" / name).write_bytes((PACKAGE / "Items" / name).read_bytes())
            text = (PACKAGE / "Texts" / "English.xml").read_bytes()
            (mod / "Texts" / "English.xml").write_bytes(text)
            (mod / "filelist.xml").write_text(
                '<contentpackage name="Utility Arm">'
                '<Item file="%ModDir%/Items/utilityarm.xml"/>'
                '<Item file="%ModDir%/Items/armlight.xml"/>'
                '<Text file="%ModDir%/Texts/English.xml"/></contentpackage>',
                encoding="utf-8",
            )
            out = io.StringIO()
            args = [str(mod), "--game-dir", str(GAME_DIR), "--only", "utility-arm"]
            with contextlib.redirect_stdout(out):
                status = check_xml.main(args)
            assert status == 0, out.getvalue()
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            check_xml.main(["--only", "arm-light"])


class RectTest(unittest.TestCase):
    """Malformed and sheet-cell texture areas."""

    def test_malformed_rect_attributes_are_problems(self) -> None:
        """A sourcerect, sheetindex or sheetelementsize that does not parse fails."""
        for good, bad in (
            ('sourcerect="0,0,16,16"', 'sourcerect="0,0,16"'),
            ('sourcerect="0,0,16,16"', 'sourcerect="a,0,16,16"'),
            ('<Sprite texture="', '<Sprite sheetindex="1;1" texture="'),
            ('<Sprite texture="', '<Sprite sheetelementsize="x" texture="'),
        ):
            with self.subTest(bad=bad):
                attribute = bad.split("=")[0].split()[-1]
                problems = problems_for(MOD_ITEMS.replace(good, bad, 1))
                assert any(
                    f"<Sprite {attribute}=" in p and "does not parse as" in p
                    for p in problems
                ), problems

    def test_sheetindex_icon_must_fit(self) -> None:
        """A sheet cell is checked against the PNG size like a sourcerect."""
        icon = (
            f'<InventoryIcon texture="{OURS}" sheetelementsize="16,16" '
            'sheetindex="1,1"/>'
        )
        good = MOD_ITEMS.replace('tags="prosthetic">', 'tags="prosthetic">' + icon, 1)
        dlc_icon = icon.replace(OURS, DLC)
        dlc = DLC_ITEMS.replace(
            'tags="prosthetic">', 'tags="prosthetic">' + dlc_icon, 1
        )
        assert problems_for(good, dlc) == []
        outside = good.replace('sheetindex="1,1"', 'sheetindex="2,1"')
        dlc_outside = dlc.replace('sheetindex="1,1"', 'sheetindex="2,1"')
        problems = problems_for(outside, dlc_outside)
        assert any(
            'sheetindex="2,1" does not fit inside the 32x32 texture' in p
            for p in problems
        ), problems


class DriftTest(unittest.TestCase):
    """The override against the DLC arm."""

    def test_dlc_change_is_named(self) -> None:
        """A DLC update that changes the arm fails and names the attribute."""
        dlc = DLC_ITEMS.replace('sourcerect="8,0,4,4"', 'sourcerect="8,0,5,4"', 1)
        problems = problems_for(dlc_items=dlc)
        assert any(
            "drifted from the installed DLC arm" in p
            and 'Item/Wearable[0]/Sprite[3] @sourcerect: "8,0,4,4" vs "8,0,5,4"' in p
            for p in problems
        ), problems

    def test_dlc_capacity_change_is_named(self) -> None:
        """A DLC arm that gains a tool no longer matches the undone override."""
        dlc = DLC_ITEMS.replace(
            f'spawnwithid="{ORIGINAL}"', f'spawnwithid="{ORIGINAL},steel"'
        )
        assert any("@spawnwithid" in p for p in problems_for(dlc_items=dlc))

    def test_mode_sprite_shapes(self) -> None:
        """Mode 4 copies its Wearable's mode 3 sprite; mode 5 copies its mode 0 hand."""
        hidden = mode_sprite("Left", 4).replace("4,0,4,4", "0,0,1,1")
        bad = MOD_ITEMS.replace(mode_sprite("Left", 4), hidden)
        want = "Wearable[0] mode 4 sprite is not the intended copy"
        assert any(want in p for p in problems_for(bad))
        left = mode_sprite("Left", 5)
        wrong_hand = left.replace('limb="LeftHand"', 'limb="RightHand"')
        bad = MOD_ITEMS.replace(left, wrong_hand)
        want = "Wearable[0] mode 5 sprite is not the intended copy"
        assert any(want in p for p in problems_for(bad))
        # The round 1 shape (a 1x1 that hides the hand) no longer passes.
        right = mode_sprite("Right", 5)
        bad = MOD_ITEMS.replace(right, right.replace("0,0,4,4", "0,0,1,1"))
        problems = problems_for(bad)
        assert any(
            "Wearable[1] mode 5 sprite is not the intended copy" in p
            and '@sourcerect: "0,0,1,1" vs "0,0,4,4"' in p
            for p in problems
        ), problems

    def test_spawnwithid_must_end_with_the_new_tools(self) -> None:
        """The new tools must be the last three spawnwithid ids, in mode order."""
        want = (
            "spawnwithid must end with utilityarm_plasmacutter,utilityarm_crowbar,"
            "armflashlight"
        )
        swapped = SIX.replace(
            "utilityarm_plasmacutter,utilityarm_crowbar",
            "utilityarm_crowbar,utilityarm_plasmacutter",
        )
        bad = MOD_ITEMS.replace(f'spawnwithid="{SIX}"', f'spawnwithid="{swapped}"')
        assert any(want in p for p in problems_for(bad))
        early = ORIGINAL + ",armflashlight,utilityarm_plasmacutter,utilityarm_crowbar"
        bad = MOD_ITEMS.replace(f'spawnwithid="{SIX}"', f'spawnwithid="{early}"')
        assert any(want in p for p in problems_for(bad))

    def test_cutter_must_copy_the_welder(self) -> None:
        """The cutter's Sprite, Holdable, RepairTool, ItemContainer and Body copy it."""
        bad = MOD_ITEMS.replace('barrelpos="18,2"/>', 'barrelpos="19,2"/>', 1)
        want = "<RepairTool> differs from utilityarm_weldingtool"
        assert any(want in p for p in problems_for(bad))
        bad = MOD_ITEMS.replace('height="1" radius="0"/>', 'height="2" radius="0"/>')
        assert any("<Body> differs" in p for p in problems_for(bad))


class IntendedChangesTest(unittest.TestCase):
    """The drift check undoes exactly the intended changes: capacity 6, the three added
    ids, the three added mode sprites; the arm carries no light of its own."""

    def drift(self, mod_arm: str, dlc_arm: str | None = None) -> list[str]:
        """Return check_drift's problems for a fixture override and DLC arm."""
        dlc = ET.fromstring(dlc_arm or arm(DLC, "3", ORIGINAL))
        return list(utility_arm.check_drift(ET.fromstring(mod_arm), dlc, "items.xml"))

    def test_the_intended_changes_are_undone(self) -> None:
        """Capacity 6, three added ids and three mode sprites equal the DLC arm."""
        assert self.drift(MOD_ARM) == []

    def test_the_recipe_skill_must_be_mechanical_50_first(self) -> None:
        """The added RequiredSkill (the quality level's source) is required as written."""
        want = 'Fabricate must start with <RequiredSkill identifier="mechanical" level="50"/>'
        for bad in (
            MOD_ARM.replace(SKILL, ""),
            MOD_ARM.replace(SKILL, SKILL.replace('"50"', '"30"')),
            MOD_ARM.replace(SKILL, SKILL.replace("mechanical", "medical")),
        ):
            assert any(want in p for p in self.drift(bad)), self.drift(bad)

    def test_the_mode_6_sprite_must_be_the_hand_copy(self) -> None:
        """Mode 6 (the flashlight) copies the Wearable's mode 0 hand sprite."""
        left = mode_sprite("Left", 6)
        bad = MOD_ARM.replace(left, left.replace("0,0,4,4", "0,0,1,1"))
        problems = self.drift(bad)
        assert any(
            "Wearable[0] mode 6 sprite is not the intended copy" in p for p in problems
        ), problems

    def test_a_missing_mode_6_sprite_is_caught_by_the_mode_check(self) -> None:
        """Without its mode 6 sprite the drift check has nothing to undo; the mode
        check names the missing sprite."""
        assert self.drift(MOD_ARM.replace(mode_sprite("Right", 6), "")) == []
        problems = list(
            utility_arm.check_modes(
                ET.fromstring(MOD_ARM.replace(mode_sprite("Right", 6), "")), "arm"
            )
        )
        assert problems == ["arm: Wearable[1] has 0 sprites for mode 6, want 1"]

    def test_an_arm_light_is_drift(self) -> None:
        """The old forearm light or tick box is no intended change any more."""
        light = (
            '<LightComponent range="480" lightcolor="0.5,0.5,0.5,1.0" '
            'directional="true" IsOn="false" InheritParentIsActive="false"/>'
        )
        lit = arm(
            OURS,
            "6",
            SIX,
            (
                mode_sprite("Left", 4) + mode_sprite("Left", 5) + mode_sprite("Left", 6),
                mode_sprite("Right", 4) + mode_sprite("Right", 5) + mode_sprite("Right", 6),
            ),
            light,
            skill=SKILL,
        )
        problems = self.drift(lit)
        assert len(problems) == 1 and "drifted" in problems[0], problems
        ticked = MOD_ARM.replace(
            "<SwappableProsthetic>", '<CustomInterface canbeselected="false"/><SwappableProsthetic>'
        )
        problems = self.drift(ticked)
        assert len(problems) == 1 and "drifted" in problems[0], problems

    def test_a_second_unintended_change_still_fails(self) -> None:
        """Any other difference from the DLC arm is drift."""
        rect = 'sourcerect="0,0,16,16"'
        changed = MOD_ARM.replace(rect, 'sourcerect="0,0,16,15"', 1)
        problems = self.drift(changed)
        assert len(problems) == 1, problems
        assert "drifted from the installed DLC arm" in problems[0]
        assert "Item/Sprite[0] @sourcerect" in problems[0]


class ModesTest(unittest.TestCase):
    """check_modes on fixture arms."""

    def test_capacity_and_sprites(self) -> None:
        """Capacity follows spawnwithid; each mode 0..N has one sprite per Wearable."""
        item = ET.fromstring(MOD_ARM)
        assert list(utility_arm.check_modes(item, "arm")) == []
        bad = ET.fromstring(MOD_ARM.replace('capacity="6"', 'capacity="5"'))
        problems = list(utility_arm.check_modes(bad, "arm"))
        assert "arm: capacity 5 but 6 spawnwithid ids" in problems
        missing = ET.fromstring(MOD_ARM.replace(mode_sprite("Right", 5), ""))
        assert list(utility_arm.check_modes(missing, "arm")) == [
            "arm: Wearable[1] has 0 sprites for mode 5, want 1"
        ]

    def test_damaged_variant_keeps_seven_modes(self) -> None:
        """The damaged variant merged onto the override still has modes 0..6."""
        damaged = (
            '<Item identifier="d" variantof="utilityarmprosthetic">'
            '<Wearable><StatusEffect type="OnWearing"/></Wearable><Wearable/></Item>'
        )
        result = merged(MOD_ARM, damaged)
        assert list(utility_arm.check_modes(result, "d")) == []
        assert not [e for e in result.iter() if e.tag == "LightComponent"]


class ToolTest(unittest.TestCase):
    """check_tool and check_plasma_flame on merged fixture tools."""

    def test_two_handed_slots_must_not_survive(self) -> None:
        """A MeleeWeapon left uncleared keeps the vanilla two-handed slots."""
        base = '<Item><Body/><MeleeWeapon slots="RightHand+LeftHand,Any"/></Item>'
        variant = f'<Item><Holdable slots="RightHand,LeftHand"/>{REMOVE}</Item>'
        problems = list(utility_arm.check_tool(merged(base, variant), "t"))
        assert problems == [
            't: <MeleeWeapon slots="RightHand+LeftHand,Any"> survives the merge'
        ]
        clear = "<ClearAll><MeleeWeapon/></ClearAll>"
        cleared = variant.replace("<Holdable", clear + "<Holdable")
        assert list(utility_arm.check_tool(merged(base, cleared), "t")) == []

    def test_body_is_required(self) -> None:
        """A held tool whose sprite is drawn needs a Body; ClearAll of Body loses it."""
        base = '<Item><Body width="120"/></Item>'
        variant = (
            '<Item><ClearAll><Body/></ClearAll><Body width="1"/>'
            f'<Holdable slots="RightHand,LeftHand"/>{REMOVE}</Item>'
        )
        problems = list(utility_arm.check_tool(merged(base, variant), "t"))
        assert problems == [
            "t: want one Body (a held tool without one is not moved to the hand)"
        ]
        kept = variant.replace("<ClearAll><Body/></ClearAll>", "")
        assert list(utility_arm.check_tool(merged(base, kept), "t")) == []

    def test_holdable_slots_and_remove_effect(self) -> None:
        """The Holdable is one-handed and the tool removes itself when dropped."""
        base = '<Item><Holdable slots="Any,RightHand+LeftHand"/></Item>'
        problems = list(utility_arm.check_tool(merged(base, "<Item/>"), "t"))
        assert any("no OnNotContained" in p for p in problems)
        want = "want one Holdable with slots=RightHand,LeftHand"
        assert any(want in p for p in problems)

    def test_cutter_body_radius(self) -> None:
        """The merged cutter Body must zero the vanilla radius (else a capsule)."""
        vanilla = ET.fromstring(VANILLA_ITEMS)
        cutter = next(i for i in vanilla if i.get("identifier") == "plasmacutter")
        good = check_xml.merge_variant(cutter, ET.fromstring(MOD_CUTTER))
        assert list(utility_arm.check_cutter_body(good, "c")) == []
        capsule = MOD_CUTTER.replace(' radius="0"', "")
        bad = check_xml.merge_variant(cutter, ET.fromstring(capsule))
        assert list(utility_arm.check_cutter_body(bad, "c")) == [
            'c: merged Body has radius="40", want "0" (the vanilla radius would make '
            "it a capsule)"
        ]
        assert any("merged Body has radius" in p for p in problems_for(
            MOD_ITEMS.replace(MOD_CUTTER, capsule)
        ))

    def test_cutter_keeps_its_oxygen_slot(self) -> None:
        """The merged cutter must still accept and require an oxygen tank."""
        vanilla = ET.fromstring(VANILLA_ITEMS)
        cutter = next(i for i in vanilla if i.get("identifier") == "plasmacutter")
        good = check_xml.merge_variant(cutter, ET.fromstring(MOD_CUTTER))
        assert list(utility_arm.check_cutter_oxygen(good, "c")) == []
        cleared = MOD_CUTTER.replace(
            "<Price/></ClearAll>", "<Price/><ItemContainer/></ClearAll>"
        ).replace('<ItemContainer hideitems="true"/>', "")
        bad = check_xml.merge_variant(cutter, ET.fromstring(cleared))
        problems = list(utility_arm.check_cutter_oxygen(bad, "c"))
        assert problems == [
            "c: want one ItemContainer whose Containable accepts oxygensource "
            "(found 0 ItemContainer(s), Containable items [])"
        ]
        package = problems_for(MOD_ITEMS.replace(MOD_CUTTER, cleared))
        assert any(
            "utilityarm_plasmacutter (merged onto plasmacutter): want one ItemContainer "
            "whose Containable accepts oxygensource" in p
            for p in package
        ), package
        fuel_only = VANILLA_ITEMS.replace(
            'items="oxygensource,weldingtoolfuel"', 'items="weldingtoolfuel"'
        )
        cutter = next(
            i for i in ET.fromstring(fuel_only) if i.get("identifier") == "plasmacutter"
        )
        bad = check_xml.merge_variant(cutter, ET.fromstring(MOD_CUTTER))
        assert list(utility_arm.check_cutter_oxygen(bad, "c")) == [
            "c: the RepairTool's RequiredItems do not include oxygensource "
            "(found [['weldingtoolfuel']])"
        ]

    def test_plasma_flame(self) -> None:
        """Redefining RepairTool's attributes keeps the vanilla plasma children."""
        vanilla = ET.fromstring(VANILLA_ITEMS)
        cutter = next(i for i in vanilla if i.get("identifier") == "plasmacutter")
        good = check_xml.merge_variant(cutter, ET.fromstring(MOD_CUTTER))
        assert list(utility_arm.check_plasma_flame(good, "c")) == []
        welder = next(i for i in vanilla if i.get("identifier") == "weldingtool")
        bad = check_xml.merge_variant(welder, ET.fromstring(MOD_CUTTER))
        problems = list(utility_arm.check_plasma_flame(bad, "c"))
        assert any("no plasma ParticleEmitter" in p for p in problems)
        assert any("weld ParticleEmitter" in p for p in problems)


class MergeTest(unittest.TestCase):
    """merge_variant reproduces IImplementsVariants.cs ReplaceElement."""

    def test_attributes_replace_case_insensitively(self) -> None:
        """A variant's scale replaces the parent's Scale under the parent's spelling."""
        result = merged('<Item Scale="0.5" a="1"/>', '<Item scale="0.35" b="2"/>')
        assert result.attrib == {"Scale": "0.35", "a": "1", "b": "2"}

    def test_children_match_by_name_and_index(self) -> None:
        """The second variant <A> merges into the parent's second <A>; rest kept."""
        result = merged(
            '<I><A n="0"><K/></A><B/><A n="1"><K/></A></I>', '<I><a/><A m="x"/><C/></I>'
        )
        assert [(e.tag, e.attrib) for e in result] == [
            ("B", {}),
            ("A", {"n": "1", "m": "x"}),
            ("C", {}),
        ]
        assert [k.tag for k in result[1]] == ["K"]

    def test_clearall_removes_and_wins_over_a_redefinition(self) -> None:
        """ClearAll removes listed elements, even one the variant also redefines."""
        result = merged(
            '<I><Body w="9"/><Price/><Price/><Keep/></I>',
            '<I><ClearAll><price/><Body/></ClearAll><Body w="1"/></I>',
        )
        assert [e.tag for e in result] == ["Keep"]

    def test_unsupported_features_raise(self) -> None:
        """<Clear> and attribute arithmetic are refused, not guessed."""
        for variant in ("<I><Clear/></I>", '<I a="*2"/>'):
            with self.subTest(variant=variant), self.assertRaises(check_xml.MergeError):
                merged('<I a="1"/>', variant)

    def test_inputs_are_not_changed(self) -> None:
        """Merging leaves the parent and the variant untouched."""
        base = ET.fromstring('<I><A x="1"/></I>')
        variant = ET.fromstring('<I><A x="2"/></I>')
        before = (ET.tostring(base), ET.tostring(variant))
        check_xml.merge_variant(base, copy.deepcopy(variant))
        check_xml.merge_variant(base, variant)
        assert (ET.tostring(base), ET.tostring(variant)) == before


class HelperTest(unittest.TestCase):
    """Path resolution, PNG size and element diffs."""

    def test_resolve_path(self) -> None:
        """Each prefix maps to its folder; unknown packages and bare names fail."""
        game, mod, dlc = Path("g"), Path("m"), Path("d")
        packages = {"home & harbor expansion": dlc}
        resolve = check_xml.resolve_path
        assert resolve("%ModDir%/a.png", game, mod, packages) == (mod / "a.png", None)
        dlc_path = "%ModDir:Home & Harbor Expansion%/C/a.png"
        assert resolve(dlc_path, game, mod, packages) == (dlc / "C" / "a.png", None)
        content = resolve("Content/a.png", game, mod, packages)
        assert content == (game / "Content/a.png", None)
        assert resolve("%ModDir:Other%/a.png", game, mod, packages)[0] is None
        assert resolve("a.png", game, mod, packages)[0] is None

    def test_png_size(self) -> None:
        """The size comes from the IHDR chunk; other files give None."""
        with tempfile.TemporaryDirectory() as tmp:
            good, bad = Path(tmp) / "a.png", Path(tmp) / "b.png"
            good.write_bytes(png(512, 384))
            bad.write_bytes(b"not a png at all, really not one")
            assert check_xml.png_size(good) == (512, 384)
            assert check_xml.png_size(bad) is None

    def test_diff_elements_names_the_path(self) -> None:
        """The first difference is reported with an indexed path."""
        a = ET.fromstring('<I><W/><W><S/><S x="1"/></W></I>')
        b = ET.fromstring('<I><W/><W><S/><S x="2"/></W></I>')
        assert check_xml.diff_elements(a, b) == 'I/W[1]/S[1] @x: "1" vs "2"'
        assert check_xml.diff_elements(a, copy.deepcopy(a)) is None


if __name__ == "__main__":
    unittest.main()
