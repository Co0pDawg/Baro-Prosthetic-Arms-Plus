"""Tests that the Lua tool lists, the item XML, the wheel names and the preview agree.

Run from the repo root with ``python -m unittest discover -s tests -p "test_*.py"``
(or pytest, or ``python tests/test_tool_lists.py``). No game install is needed: the
tests read only this repo's files.

The tool lists live in three Lua tables and in the item XML:

* ``AH.ARM_TOOLS`` (Lua/autohand.lua): each arm's tools, in mode order;
* ``UAP.ALL_TOOLS`` (Lua/core.lua): the utility arm's six tools, in mode order;
* ``UAP.ARMS`` (Lua/core.lua): each arm the upgrade step serves, its ``base`` tools then
  its ``added`` ones, in mode order;
* ``AL.BEAM_TOOLS`` (Lua/armlight.lua): the tools that carry an arm light, a beam or
  a glow (both an ``armlightbeam`` LightComponent);
* each arm's ItemContainer ``spawnwithid`` (Items/*.xml), and the tools that carry a
  ``LightComponent`` with ``identifier="armlightbeam"``.

A tool added on one side only is named. The DLC's damaged utility arm is a variant of
the utility arm (DLC Prosthetics.xml) and has no item of its own here: its Lua list
must equal the utility arm's. The tool wheel names each arm's modes from
``armwheel.<arm>.mode<N>`` (Lua/armwheel.lua), and tools/preview_wheel.ps1 draws the
medic arms' wheels from the same tools and names, with the light slice last.
"""

import re
import sys
import unittest
import xml.etree.ElementTree as ET
from collections.abc import Mapping, Sequence
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from checks.engine import children, loaded_prefabs, split_list  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
PACKAGE = REPO / "ProstheticsPlus"
LUA_FILES = ("core.lua", "autohand.lua", "armlight.lua")
ITEM_FILES = (
    "utilityarm.xml",
    "medicarm.xml",
    "diverarm.xml",
    "securityarm.xml",
    "descendantarms.xml",
    "armlight.xml",
)
TEXTS = PACKAGE / "Texts" / "English.xml"
PREVIEW = REPO / "tools" / "preview_wheel.ps1"
UTILITY_ARM = "utilityarmprosthetic"
DAMAGED_ARM = "utilityarmprosthetic_damaged"
ARM_TAG = "multimodeprosthetic"
BEAM_ID = "armlightbeam"
UTILITY_NAMES = (
    "Screwdriver",
    "Wrench",
    "Welding Tool",
    "Plasma Cutter",
    "Crowbar",
    "Flashlight",
)
# The preview's medic wheels: the PowerShell list and the arm it draws.
PREVIEW_ARMS = (
    ("$medic", "medicarmprosthetic"),
    ("$advanced", "medicarmprosthetic_advanced"),
)
LIGHT_SLICE = "Light: off"
QUOTED = r'"(\w+)"'


def lua_block(source: str, start: str) -> str:
    """Return the inside of the Lua table constructor that ``start`` opens."""
    begin = source.index(start) + len(start)
    end = source.index("\n}", begin)
    return source[begin:end]


def lua_lists(
    sources: Mapping[str, str],
) -> tuple[dict[str, list[str]], list[str], set[str]]:
    """Read ``AH.ARM_TOOLS``, ``UAP.ALL_TOOLS`` and ``AL.BEAM_TOOLS`` from the sources.

    Args:
        sources: The text of core.lua, autohand.lua and armlight.lua by file name.

    Returns:
        The arm tools by arm identifier (``UAP.ALL_TOOLS`` resolved), the utility
        arm's tools and the beam tools.
    """
    all_tools = re.findall(QUOTED, lua_block(sources["core.lua"], "UAP.ALL_TOOLS = {"))
    arm_tools: dict[str, list[str]] = {}
    body = lua_block(sources["autohand.lua"], "AH.ARM_TOOLS = {")
    for arm, value in re.findall(r"(\w+) = (UAP\.ALL_TOOLS|\{[^}]*\})", body):
        if value == "UAP.ALL_TOOLS":
            arm_tools[arm] = all_tools
        else:
            arm_tools[arm] = re.findall(QUOTED, value)
    beams = lua_block(sources["armlight.lua"], "AL.BEAM_TOOLS = {")
    return arm_tools, all_tools, set(re.findall(r"(\w+) = true", beams))


def lua_names(value: str, symbols: Mapping[str, list[str]]) -> list[str]:
    """Return the tools a Lua value names: a table of strings and names, or one name."""
    if not value.startswith("{"):
        return list(symbols[value])
    out: list[str] = []
    for quoted, name in re.findall(r'"(\w+)"|([A-Z_][\w.]*)', value):
        out.extend([quoted] if quoted else symbols[name])
    return out


def core_arms(sources: Mapping[str, str]) -> dict[str, list[str]]:
    """Read ``UAP.ARMS`` from core.lua: each arm's base tools, then its added ones.

    Args:
        sources: The text of core.lua, autohand.lua and armlight.lua by file name.
    """
    core = sources["core.lua"]
    symbols: dict[str, list[str]] = {}
    for name, text in re.findall(r'^local (\w+) = "(\w+)"$', core, re.MULTILINE):
        symbols[name] = [text]
    # The lists of quoted identifiers only (a trailing comment allowed).
    tables = r'^(?:local )?([\w.]+) = \{((?:\s|"\w+"|,)*)\}(?:\s*--.*)?$'
    for name, body in re.findall(tables, core, re.MULTILINE):
        symbols[name] = re.findall(QUOTED, body)
    body = lua_block(core, "UAP.ARMS = {")
    value = r"(\{[^}]*\}|[\w.]+)"
    found = re.findall(rf"(\w+) = \{{\s*base = {value},\s*added = {value},?\s*\}}", body)
    return {arm: lua_names(base, symbols) + lua_names(added, symbols) for arm, base, added in found}


def is_beam(element: ET.Element) -> bool:
    """Return True for a LightComponent with ``identifier="armlightbeam"``."""
    identifier = (element.get("identifier") or "").lower()
    return element.tag.lower() == "lightcomponent" and identifier == BEAM_ID


def xml_lists(roots: Sequence[ET.Element]) -> tuple[dict[str, list[str]], set[str]]:
    """Read each arm's ``spawnwithid`` and the beam tools from the item files.

    Args:
        roots: The root elements of the item files.

    Returns:
        The tools by arm identifier (items tagged ``multimodeprosthetic``) and the
        identifiers of the items that carry an ``armlightbeam`` LightComponent.
    """
    arms: dict[str, list[str]] = {}
    beams: set[str] = set()
    for root in roots:
        for item, _ in loaded_prefabs(root):
            identifier = (item.get("identifier") or "").lower()
            if ARM_TAG in split_list(item.get("tags")):
                arms[identifier] = [
                    tool
                    for container in children(item, "ItemContainer")
                    for tool in split_list(container.get("spawnwithid"))
                ]
            if any(is_beam(element) for element in item.iter()):
                beams.add(identifier)
    return arms, beams


def tool_list_problems(
    sources: Mapping[str, str], roots: Sequence[ET.Element]
) -> list[str]:
    """Return one line per disagreement between the Lua tool tables and the item XML.

    Args:
        sources: The text of core.lua, autohand.lua and armlight.lua by file name.
        roots: The root elements of the item files.

    Returns:
        The problems found; empty when every list agrees.
    """
    arm_tools, all_tools, beam_tools = lua_lists(sources)
    xml_arms, xml_beams = xml_lists(roots)
    problems = []
    for arm in sorted(set(xml_arms) | (set(arm_tools) - {DAMAGED_ARM})):
        if arm not in arm_tools:
            problems.append(f"AH.ARM_TOOLS has no entry for the arm {arm}")
        elif arm not in xml_arms:
            problems.append(f"AH.ARM_TOOLS lists {arm}, which no item file defines")
        elif arm_tools[arm] != xml_arms[arm]:
            problems.append(
                f"AH.ARM_TOOLS.{arm} is {arm_tools[arm]}, its spawnwithid "
                f"{xml_arms[arm]}"
            )
    upgrade = core_arms(sources)
    if set(upgrade) != set(arm_tools):
        problems.append(
            f"UAP.ARMS serves {sorted(upgrade)}, AH.ARM_TOOLS {sorted(arm_tools)}"
        )
    for arm in sorted(set(upgrade) & set(arm_tools)):
        if upgrade[arm] != arm_tools[arm]:
            problems.append(
                f"UAP.ARMS.{arm} is {upgrade[arm]} (base then added), AH.ARM_TOOLS "
                f"{arm_tools[arm]}"
            )
    if arm_tools.get(DAMAGED_ARM) != arm_tools.get(UTILITY_ARM):
        problems.append(f"AH.ARM_TOOLS.{DAMAGED_ARM} differs from {UTILITY_ARM}'s")
    if all_tools != xml_arms.get(UTILITY_ARM):
        problems.append(
            f"UAP.ALL_TOOLS is {all_tools}, the utility arm's spawnwithid "
            f"{xml_arms.get(UTILITY_ARM)}"
        )
    if beam_tools != xml_beams:
        problems.append(
            f"AL.BEAM_TOOLS is {sorted(beam_tools)}, the items with a beam "
            f"{sorted(xml_beams)}"
        )
    package_tools = {tool for tools in arm_tools.values() for tool in tools}
    for tool in sorted(xml_beams - package_tools):
        problems.append(f"{tool} carries a beam but is no arm's tool in AH.ARM_TOOLS")
    return problems


def read_sources() -> dict[str, str]:
    """Return the real Lua sources by file name."""
    folder = PACKAGE / "Lua"
    return {name: (folder / name).read_text(encoding="utf-8") for name in LUA_FILES}


def read_item_texts() -> dict[str, str]:
    """Return the real item files' text by file name."""
    folder = PACKAGE / "Items"
    return {name: (folder / name).read_text(encoding="utf-8") for name in ITEM_FILES}


def parse_items(texts: Mapping[str, str]) -> list[ET.Element]:
    """Return the root elements of item files given as text."""
    return [ET.fromstring(texts[name]) for name in ITEM_FILES]


def wheel_names(texts: ET.Element) -> dict[str, str]:
    """Return every ``armwheel.*`` text key (lower case) and its text."""
    return {
        child.tag.lower(): (child.text or "")
        for child in texts
        if child.tag.lower().startswith("armwheel.")
    }


def preview_labels(source: str, name: str) -> list[tuple[str, str]]:
    """Return each slice's label and tool identifier ('' if none) of a preview list."""
    begin = source.index(f"{name} = @(")
    end = source.index("\n)", begin)
    entries = re.findall(r"label = '([^']*)'; icon = ([^\n]*)", source[begin:end])
    out = []
    for label, icon in entries:
        found = re.search(r"-Identifier '(\w+)'", icon)
        out.append((label, found.group(1) if found else ""))
    return out


def replaced(texts: Mapping[str, str], name: str, old: str, new: str) -> dict[str, str]:
    """Return a copy of ``texts`` with ``old`` replaced once in file ``name``."""
    assert old in texts[name], (name, old)
    return dict(texts, **{name: texts[name].replace(old, new, 1)})


class ToolListTest(unittest.TestCase):
    """The Lua tool tables and the item XML name the same tools."""

    def test_real_lists_agree(self) -> None:
        """Every arm's tools, the utility arm's six and the beam tools agree."""
        items = parse_items(read_item_texts())
        assert tool_list_problems(read_sources(), items) == []

    def test_the_rule_bites_on_the_lua_side(self) -> None:
        """A tool added to, or dropped from, one Lua table only is named."""
        sources = read_sources()
        roots = parse_items(read_item_texts())
        medic = '"medicarm_pouch", "armflashlight" }'
        more = medic.replace('pouch", ', 'pouch", "bandage", ')
        added = replaced(sources, "autohand.lua", medic, more)
        problems = tool_list_problems(added, roots)
        assert len(problems) == 2, problems
        assert "AH.ARM_TOOLS.medicarmprosthetic is" in problems[0], problems
        assert problems[1].startswith("UAP.ARMS.medicarmprosthetic is"), problems
        last = '"utilityarm_crowbar", "armflashlight",\n}'
        core = replaced(sources, "core.lua", last, last.replace(",\n}", ', "x",\n}'))
        problems = tool_list_problems(core, roots)
        assert any(p.startswith("UAP.ALL_TOOLS is") for p in problems), problems
        launcher = '"diverarm_flarelauncher" },'
        core = replaced(sources, "core.lua", f"FLASHLIGHT, {launcher}", launcher)
        problems = tool_list_problems(core, roots)
        assert len(problems) == 1, problems
        assert problems[0].startswith("UAP.ARMS.diverarmprosthetic is"), problems
        core = replaced(sources, "core.lua", "    securityarmprosthetic = {", "    x = {")
        problems = tool_list_problems(core, roots)
        assert any(p.startswith("UAP.ARMS serves") for p in problems), problems
        light = replaced(sources, "armlight.lua", " diverarm_knife = true,", "")
        problems = tool_list_problems(light, roots)
        assert len(problems) == 1, problems
        assert problems[0].startswith("AL.BEAM_TOOLS is"), problems

    def test_the_rule_bites_on_the_xml_side(self) -> None:
        """A tool added to one arm's spawnwithid, or a beam to one tool, is named."""
        sources = read_sources()
        texts = read_item_texts()
        spawn = "diverarm_harpoongun,diverarm_knife,diverarm_sonar,armflashlight"
        more = spawn.replace("sonar,", "sonar,diverarm_flare,")
        diver = replaced(texts, "diverarm.xml", spawn, more)
        problems = tool_list_problems(sources, parse_items(diver))
        assert len(problems) == 1, problems
        assert "AH.ARM_TOOLS.diverarmprosthetic is" in problems[0], problems
        flashlight = '<Item identifier="armflashlight" variantof="flashlight"'
        beam = '<LightComponent identifier="armlightbeam"/>'
        source = texts["armlight.xml"]
        opened = source.index(">", source.index(flashlight)) + 1
        lit = dict(texts, **{"armlight.xml": source[:opened] + beam + source[opened:]})
        problems = tool_list_problems(sources, parse_items(lit))
        assert len(problems) == 1, problems
        assert problems[0].startswith("AL.BEAM_TOOLS is"), problems


class SecurityArmListTest(unittest.TestCase):
    """The Security Arm's built-in tools agree; a mounted weapon is no listed tool."""

    def test_security_arm_tools(self) -> None:
        """AH.ARM_TOOLS lists the baton and flashlight; its glow is in AL.BEAM_TOOLS."""
        arm_tools, _, beam_tools = lua_lists(read_sources())
        assert arm_tools["securityarmprosthetic"] == [
            "securityarm_stunbaton",
            "armflashlight",
        ]
        assert "securityarm_stunbaton" in beam_tools

    def test_the_rule_bites_on_the_security_arm(self) -> None:
        """A tool added to the Security Arm's spawnwithid only is named."""
        sources = read_sources()
        texts = read_item_texts()
        spawn = 'spawnwithid="securityarm_stunbaton,armflashlight"'
        more = 'spawnwithid="securityarm_stunbaton,revolver,armflashlight"'
        security = replaced(texts, "securityarm.xml", spawn, more)
        problems = tool_list_problems(sources, parse_items(security))
        assert len(problems) == 1, problems
        assert "AH.ARM_TOOLS.securityarmprosthetic is" in problems[0], problems


class WheelNameTest(unittest.TestCase):
    """Every arm's modes have wheel names; the preview draws the medic arms' tools."""

    def test_every_mode_is_named(self) -> None:
        """Each arm has exactly mode1..modeN for its N tools, its flashlight's a Flashlight."""
        arm_tools, _, _ = lua_lists(read_sources())
        names = wheel_names(ET.parse(TEXTS).getroot())
        for arm, tools in arm_tools.items():
            count = len(tools)
            modes = [names.get(f"armwheel.{arm}.mode{n}") for n in range(1, count + 1)]
            assert None not in modes, (arm, modes)
            assert modes[tools.index("armflashlight")] == "Flashlight", (arm, modes)
            keys = [key for key in names if key.startswith(f"armwheel.{arm}.mode")]
            assert len(keys) == count, (arm, keys)

    def test_diver_arm_names(self) -> None:
        """The Diver's Arm's five modes, the flare launcher last, after the flashlight."""
        names = wheel_names(ET.parse(TEXTS).getroot())
        arm = "diverarmprosthetic"
        got = tuple(names.get(f"armwheel.{arm}.mode{n}") for n in range(1, 6))
        want = ("Harpoon Gun", "Diving Knife", "Sonar", "Flashlight", "Flare Launcher")
        assert got == want, got

    def test_utility_arm_names(self) -> None:
        """Both utility arms name their six modes after the tools, in mode order."""
        names = wheel_names(ET.parse(TEXTS).getroot())
        for arm in (UTILITY_ARM, DAMAGED_ARM):
            got = tuple(names.get(f"armwheel.{arm}.mode{n}") for n in range(1, 7))
            assert got == UTILITY_NAMES, (arm, got)

    def test_preview_medic_wheels(self) -> None:
        """Each preview medic wheel: the hand, the arm's tools, the light slice."""
        arm_tools, _, _ = lua_lists(read_sources())
        names = wheel_names(ET.parse(TEXTS).getroot())
        source = PREVIEW.read_text(encoding="utf-8")
        for name, arm in PREVIEW_ARMS:
            want = [("Hand", "")]
            for n, tool in enumerate(arm_tools[arm], 1):
                want.append((names[f"armwheel.{arm}.mode{n}"], tool))
            want.append((LIGHT_SLICE, ""))
            got = preview_labels(source, name)
            assert got == want, (name, got)


if __name__ == "__main__":
    unittest.main()
