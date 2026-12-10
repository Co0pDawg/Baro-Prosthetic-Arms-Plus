"""Tests for the arm battery (Lua/battery.lua) against the item files and the installed game.

Run from the repo root with ``python -m unittest discover -s tests -p "test_*.py"``
(or pytest, or ``python tests/test_battery.py``). The first class reads only this repo:
the battery tool list and the quality shares. The second runs against the installed game
and is skipped when it is not installed: the arms' own tools that take a battery are
exactly the Lua list, the vanilla battery costs tests/lua/battery.lua stands in for are the
installed ones (and the mod's tools keep them), and the game has the private method the
baton's patch names.
"""

import copy
import os
import re
import sys
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import check_xml  # noqa: E402
from checks import engine, quality  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
PACKAGE = REPO / "ProstheticsPlus"
BATTERY_LUA = PACKAGE / "Lua" / "battery.lua"
AUTOHAND_LUA = PACKAGE / "Lua" / "autohand.lua"
LUA_SUITE = REPO / "tests" / "lua" / "battery.lua"
GAME_DIR = Path(os.environ.get("BAROTRAUMA_DIR", check_xml.DEFAULT_GAME_DIR))
FILES = (
    "utilityarm.xml",
    "medicarm.xml",
    "diverarm.xml",
    "securityarm.xml",
    "descendantarms.xml",
    "armlight.xml",
)
FLASHLIGHT = "armflashlight"
BATTERY = "mobilebattery"


def lua_battery_tools() -> set[str]:
    """Return the identifiers in ``B.TOOLS`` (by the ``B.BATON`` and ``B.SONAR`` names)."""
    text = BATTERY_LUA.read_text(encoding="utf-8")
    names = dict(re.findall(r'^B\.(\w+) = "(\w+)"$', text, re.MULTILINE))
    body = re.search(r"^B\.TOOLS = \{(.*?)\}$", text, re.MULTILINE)
    assert body is not None
    return {names[key] for key in re.findall(r"\[B\.(\w+)\] = true", body.group(1))}


def lua_shares() -> list[float]:
    """Return ``B.QUALITY_COST`` of Lua/battery.lua."""
    text = BATTERY_LUA.read_text(encoding="utf-8")
    body = re.search(r"^B\.QUALITY_COST = \{(.*?)\}$", text, re.MULTILINE)
    assert body is not None
    return [float(value) for value in body.group(1).split(",") if value.strip()]


def own_tools() -> set[str]:
    """Return every arm's own tool identifier in ``AH.ARM_TOOLS`` (Lua/autohand.lua)."""
    text = AUTOHAND_LUA.read_text(encoding="utf-8")
    body = text[text.index("AH.ARM_TOOLS = {"):text.index("\n}", text.index("AH.ARM_TOOLS = {"))]
    return set(re.findall(r'"(\w+)"', body))


def suite_cost(name: str) -> float:
    """Return one ``local NAME = <number>`` of tests/lua/battery.lua."""
    found = re.search(r"^local " + name + r" = (-?[\d.]+)$", LUA_SUITE.read_text(encoding="utf-8"), re.MULTILINE)
    assert found is not None, name
    return float(found.group(1))


def mod_items() -> dict[str, tuple[str, ET.Element, bool]]:
    """Return every item of the package's arm files as check_items collects them."""
    out = {}
    for name in FILES:
        root = engine.parse_xml(PACKAGE / "Items" / name)
        for element, overriding in engine.loaded_prefabs(root):
            out[(element.get("identifier") or "").lower()] = (
                f"Items/{name}", copy.deepcopy(element), overriding
            )
    return out


def takes_a_battery(item: ET.Element) -> bool:
    """Return whether the item has a one-slot ItemContainer that takes a mobilebattery."""
    for container in engine.children(item, "ItemContainer"):
        if engine.attr(container, "capacity") != "1":
            continue
        for containable in engine.children(container, "Containable"):
            if BATTERY in engine.split_list(engine.attr(containable, "items")):
                return True
    return False


def battery_costs(item: ET.Element, component: str) -> list[float]:
    """Return the Condition of each OnUse StatusEffect on a contained item in ``component``."""
    out = []
    for element in engine.children(item, component):
        for effect in engine.children(element, "StatusEffect"):
            kind = (engine.attr(effect, "type") or "").lower()
            target = (engine.attr(effect, "target") or engine.attr(effect, "targettype") or "").lower()
            change = engine.parse_float(engine.attr(effect, "Condition"))
            if kind == "onuse" and "contained" in target and change is not None:
                out.append(change)
    return out


class BatteryListTest(unittest.TestCase):
    """The Lua list and shares, from this repo alone."""

    def test_tools_are_own_tools(self) -> None:
        """The baton and the sonar, both own tools of an arm, and never the flashlight."""
        tools = lua_battery_tools()
        assert tools == {"securityarm_stunbaton", "diverarm_sonar"}, tools
        assert tools <= own_tools(), tools - own_tools()
        assert FLASHLIGHT not in tools

    def test_shares(self) -> None:
        """Normal 100%, good 85%, excellent 70%, masterwork 50%, by quality level 0 to 3."""
        assert lua_shares() == [1.0, 0.85, 0.70, 0.50]

    def test_no_tool_clears_its_battery_slot(self) -> None:
        """Neither tool's item clears or overrides the container or the drain it inherits."""
        defined = mod_items()
        for tool in lua_battery_tools():
            _, item, _ = defined[tool]
            clear = item.find("ClearAll")
            cleared = {child.tag.lower() for child in clear} if clear is not None else set()
            assert not cleared & {"itemcontainer", "meleeweapon", "sonar"}, (tool, cleared)
            assert not engine.children(item, "ItemContainer"), tool
            assert not battery_costs(item, "MeleeWeapon") and not battery_costs(item, "Sonar"), tool


@unittest.skipUnless((GAME_DIR / "Content").is_dir(), "Barotrauma is not installed")
class InstalledBatteryTest(unittest.TestCase):
    """The real tools against the installed game."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.index = check_xml.build_game_index(GAME_DIR)
        cls.defined = mod_items()

    def built(self, identifier: str) -> ET.Element:
        """Return a mod item as the game builds it (its variant merged onto the installed one)."""
        _, item, problem = quality.built(identifier, self.defined, self.index)
        assert problem is None and item is not None, problem
        return item

    def test_battery_tools_are_the_lua_list(self) -> None:
        """Of every arm's own tools, those with a one-slot battery container are the Lua list."""
        found = {
            tool for tool in own_tools()
            if tool != FLASHLIGHT and tool in self.defined and takes_a_battery(self.built(tool))
        }
        assert found == lua_battery_tools(), found
        assert takes_a_battery(self.built(FLASHLIGHT)), "the flashlight holds the arm's battery"

    def test_suite_costs_are_the_installed_ones(self) -> None:
        """tests/lua/battery.lua's baton and sonar costs are the installed items' and the tools'."""
        cases = (
            ("BATON_COST", "stunbaton", "securityarm_stunbaton", "MeleeWeapon"),
            ("SONAR_COST", "handheldsonar", "diverarm_sonar", "Sonar"),
        )
        for name, vanilla_id, tool, component in cases:
            vanilla = engine.resolve_item(vanilla_id, self.index.items)
            assert vanilla is not None, vanilla_id
            want = [suite_cost(name)]
            assert battery_costs(vanilla, component) == want, (vanilla_id, battery_costs(vanilla, component))
            assert battery_costs(self.built(tool), component) == want, tool

    def test_installed_game_has_the_hit_method(self) -> None:
        """MeleeWeapon.HandleImpact, patched by name, is in the game's metadata string heap."""
        data = (GAME_DIR / "Barotrauma.dll").read_bytes()
        assert b"\x00HandleImpact\x00" in data
        assert b"\x00HandleImpactX\x00" not in data  # the check bites on a missing name


if __name__ == "__main__":
    unittest.main()
