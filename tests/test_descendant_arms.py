"""Tests for the DLC weapon arms' checks (tests/checks/descendant_arms.py) and their rules elsewhere.

Run from the repo root with ``python -m unittest discover -s tests -p "test_*.py"``
(or pytest, or ``python tests/test_descendant_arms.py``). The checks build each override
from the installed DLC item, so the tests are skipped when the game is not installed; the
tool list and arm light bites read only this repo's files.

Each bite changes one rule in a fresh copy of the real ``Items/descendantarms.xml`` (or of
the Lua sources) and asserts that the change is named.
"""

import copy
import dataclasses
import os
import sys
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import check_xml  # noqa: E402
import test_tool_lists  # noqa: E402
from checks import arm_light, descendant_arms, engine  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
PACKAGE = REPO / "ProstheticsPlus"
GAME_DIR = Path(os.environ.get("BAROTRAUMA_DIR", check_xml.DEFAULT_GAME_DIR))
SOURCE = "Items/descendantarms.xml"
HMG_ARM = "prosthetichmgarm"
HMG = "prosthetichmgarm_hmg"
FLAMER_ARM = "flamerarmprosthetic"

Defined = dict[str, tuple[str, ET.Element, bool]]


def package_items() -> Defined:
    """Return the items of Items/descendantarms.xml as check_items collects them (fresh copies)."""
    root = engine.parse_xml(PACKAGE / "Items" / "descendantarms.xml")
    out: Defined = {}
    for item, overriding in engine.loaded_prefabs(root):
        identifier = (item.get("identifier") or "").lower()
        out[identifier] = (SOURCE, copy.deepcopy(item), overriding)
    return out


def has(problems: list[str], text: str) -> bool:
    """Tell whether one of the problems contains the text."""
    return any(text in problem for problem in problems)


def wearable_sprites(arm: ET.Element, position: int) -> list[ET.Element]:
    """Return the sprites of the arm's Wearable at ``position``."""
    return engine.children(engine.children(arm, "Wearable")[position], "Sprite")


def mode_conditional(sprite: ET.Element) -> ET.Element:
    """Return the sprite's mode Conditional."""
    found = [c for c in engine.children(sprite, "Conditional") if c.get("mode") is not None]
    assert len(found) == 1, found
    return found[0]


def last_tool(arm_id: str, arm: ET.Element, mode0: tuple[int, ...] | None = None) -> list[str]:
    """Run the arm light's last-tool rule on ``arm``, with its MODE0_SPRITES unless given."""
    if mode0 is None:
        mode0 = arm_light.MODE0_SPRITES.get(arm_id, ())
    return list(arm_light.check_last_tool(arm, arm_id, (), mode0))


class LastToolTest(unittest.TestCase):
    """The arm light's flashlight-mode rule on the arms whose mode 0 is not one hand sprite a side."""

    def test_the_real_arms_pass(self) -> None:
        """Every DLC arm as written passes with its MODE0_SPRITES entry."""
        items = package_items()
        for arm_id in descendant_arms.ARM_IDS:
            assert last_tool(arm_id, items[arm_id][1]) == [], arm_id

    def test_the_table_is_pinned(self) -> None:
        """The arm blade has 2 mode 0 sprites a side, the propulsion arm none; no other arm is listed."""
        assert arm_light.MODE0_SPRITES == {
            "armbladeprosthetic": (2, 2),
            "prosthetic_propulsionarm": (0, 0),
        }

    def test_the_blade_without_its_entry_fails(self) -> None:
        """Each blade side has two mode 0 sprites: the one-each default names both."""
        arm = package_items()["armbladeprosthetic"][1]
        problems = last_tool("armbladeprosthetic", arm, ())
        for position in (0, 1):
            want = f"Wearable[{position}] has 2 sprite(s) for mode 2 (the flashlight) and 2 for mode 0"
            assert has(problems, want), problems

    def test_the_dlc_left_hand_mode_fails(self) -> None:
        """The DLC's left hand (mode 1, not 0) leaves the left side one mode 0 sprite short."""
        arm = package_items()["armbladeprosthetic"][1]
        hand = [s for s in wearable_sprites(arm, 0) if s.get("name") == "Armblade Hand Extended"][0]
        mode_conditional(hand).set("mode", "1")
        problems = last_tool("armbladeprosthetic", arm)
        assert has(problems, "Wearable[0] has 2 sprite(s) for mode 2 (the flashlight) and 1 for mode 0"), problems

    def test_the_propulsion_arm_without_its_entry_fails(self) -> None:
        """The propulsion arm has no mode sprites: the one-each default names it."""
        arm = package_items()["prosthetic_propulsionarm"][1]
        problems = last_tool("prosthetic_propulsionarm", arm, ())
        assert has(problems, "has 0 sprite(s) for mode 2 (the flashlight) and 0 for mode 0"), problems

    def test_a_mode_sprite_on_the_propulsion_arm_fails(self) -> None:
        """Any sprite with a mode on the propulsion arm is named."""
        arm = package_items()["prosthetic_propulsionarm"][1]
        descendant_arms.set_mode(wearable_sprites(arm, 0)[0], 2)
        problems = last_tool("prosthetic_propulsionarm", arm)
        assert has(problems, "Wearable[0] has 1 sprite(s) for mode 2"), problems

    def test_a_changed_blade_copy_fails(self) -> None:
        """A right-side mode 2 copy that is not its mode 0 sprite is named."""
        arm = package_items()["armbladeprosthetic"][1]
        copies = [s for s in wearable_sprites(arm, 1) if engine.sprite_mode(s) == 2]
        copies[1].set("origin", "0,0")
        problems = last_tool("armbladeprosthetic", arm)
        assert has(problems, "Wearable[1] mode 2 sprite is not a copy of its mode 0 hand sprite"), problems

    def test_capacity_one_fails(self) -> None:
        """An arm back at the DLC's capacity 1 is named."""
        arm = package_items()[HMG_ARM][1]
        arm.find("ItemContainer").set("capacity", "1")
        assert has(last_tool(HMG_ARM, arm), "capacity 1 but 2 spawnwithid ids")


class ToolListBiteTest(unittest.TestCase):
    """The Lua lists name every DLC arm (tests/test_tool_lists.py runs the rule)."""

    def test_an_arm_missing_from_auto_hand_fails(self) -> None:
        """A DLC arm dropped from AH.ARM_TOOLS is named."""
        sources = test_tool_lists.read_sources()
        roots = test_tool_lists.parse_items(test_tool_lists.read_item_texts())
        line = '    kinetichammerprosthetic = { "kinetichammer", "armflashlight" },\n'
        dropped = test_tool_lists.replaced(sources, "autohand.lua", line, "")
        problems = test_tool_lists.tool_list_problems(dropped, roots)
        assert has(problems, "AH.ARM_TOOLS has no entry for the arm kinetichammerprosthetic"), problems
        assert has(problems, "UAP.ARMS serves"), problems

    def test_a_flashlight_missing_from_a_spawnwithid_fails(self) -> None:
        """A DLC arm's spawnwithid without armflashlight is named against the Lua lists."""
        sources = test_tool_lists.read_sources()
        texts = test_tool_lists.read_item_texts()
        spawn = 'spawnwithid="flamerarm_flamer,armflashlight"'
        changed = test_tool_lists.replaced(
            texts, "descendantarms.xml", spawn, 'spawnwithid="flamerarm_flamer"'
        )
        problems = test_tool_lists.tool_list_problems(sources, test_tool_lists.parse_items(changed))
        assert has(problems, "AH.ARM_TOOLS.flamerarmprosthetic is"), problems

    def test_every_arm_has_wheel_names(self) -> None:
        """Each DLC arm names its weapon mode and its flashlight mode."""
        names = test_tool_lists.wheel_names(ET.parse(test_tool_lists.TEXTS).getroot())
        want = {
            "flamerarmprosthetic": ("Flamer", "Flashlight"),
            "prosthetichmgarm": ("HMG", "Flashlight"),
            "kinetichammerprosthetic": ("Kinetic Hammer", "Flashlight"),
            "armbladeprosthetic": ("Armblade", "Flashlight"),
            "prosthetic_propulsionarm": ("Propulsor", "Flashlight"),
        }
        for arm, labels in want.items():
            got = tuple(names.get(f"armwheel.{arm}.mode{n}") for n in (1, 2))
            assert got == labels, (arm, got)


@unittest.skipUnless((GAME_DIR / "Content").is_dir(), "Barotrauma is not installed")
class InstalledGameTest(unittest.TestCase):
    """The part on the real file against the installed game and DLC, and one bite per rule."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.index = check_xml.build_game_index(GAME_DIR)

    def run_part(self, defined: Defined) -> list[str]:
        """Run the DLC arms' part as check_xml does."""
        return list(descendant_arms.check_part(defined, GAME_DIR, PACKAGE, self.index))

    def changed(self, identifier: str, change) -> list[str]:
        """Return the part's problems after ``change(item)`` on a fresh copy of one item."""
        defined = package_items()
        change(defined[identifier][1])
        return self.run_part(defined)

    def installed_changed(self, identifier: str, change) -> list[str]:
        """Return the part's problems on the real file after ``change(item)`` on a copy of one installed item."""
        items = dict(self.index.items)
        items[identifier] = copy.deepcopy(items[identifier])
        change(items[identifier])
        index = dataclasses.replace(self.index, items=items)
        return list(descendant_arms.check_part(package_items(), GAME_DIR, PACKAGE, index))

    def test_clean(self) -> None:
        """The real file passes."""
        assert self.run_part(package_items()) == []

    def test_parent_hmg_taking_another_item_fails(self) -> None:
        """The vanilla hmg's SubContainer taking something else than a flashlight is named, though its SlotIcon stays."""
        def other(hmg: ET.Element) -> None:
            for containable in hmg.iter("Containable"):
                if containable.get("items") == "flashlight":
                    containable.set("items", "flare")
        problems = self.installed_changed("hmg", other)
        assert has(problems, f"{HMG}: the installed tool has 1 SubContainers, 0 taking flashlight"), problems

    def test_parent_hmg_without_its_slot_icon_fails(self) -> None:
        """The vanilla hmg without the flashlight slot's SlotIcon is named on its own."""
        def no_icon(hmg: ET.Element) -> None:
            container = hmg.find("ItemContainer")
            for icon in container.findall("SlotIcon"):
                if icon.get("slotindex") == "1":
                    container.remove(icon)
        problems = self.installed_changed("hmg", no_icon)
        assert has(problems, f"{HMG}: the installed tool has 0 SlotIcons for slot 1"), problems

    def test_upstream_capacity_change_fails(self) -> None:
        """An installed DLC arm whose capacity is no longer 1 is named."""
        problems = self.installed_changed(
            FLAMER_ARM, lambda arm: arm.find("ItemContainer").set("capacity", "2")
        )
        assert has(problems, f"{FLAMER_ARM}: the installed arm's capacity is 2, not 1"), problems

    def test_upstream_swap_attribute_fails(self) -> None:
        """An attribute added to an installed DLC arm's SwappableProsthetic is named."""
        for arm_id in ("kinetichammerprosthetic", "armbladeprosthetic"):
            with self.subTest(arm=arm_id):
                problems = self.installed_changed(
                    arm_id, lambda arm: arm.find("SwappableProsthetic").set("hidelimb", "true")
                )
                assert has(problems, f"{arm_id}: the installed arm's SwappableProsthetic is not"), problems

    def test_force_mode_back_fails(self) -> None:
        """ForceMode="1" on a locked arm again (no hand) is named."""
        problems = self.changed(HMG_ARM, lambda arm: arm.find("SwappableProsthetic").set("ForceMode", "1"))
        assert has(problems, f"{SOURCE}: {HMG_ARM} is not the installed DLC arm plus the intended changes"), problems
        assert has(problems, "ForceMode"), problems

    def test_flashlight_dropped_from_spawnwithid_fails(self) -> None:
        """An arm that no longer spawns armflashlight is named."""
        def drop(arm: ET.Element) -> None:
            container = arm.find("ItemContainer")
            container.set("spawnwithid", container.get("spawnwithid").replace(",armflashlight", ""))
        problems = self.changed(FLAMER_ARM, drop)
        assert has(problems, f"{FLAMER_ARM} is not the installed DLC arm plus the intended changes"), problems
        assert has(problems, "@spawnwithid"), problems

    def test_capacity_one_fails(self) -> None:
        """An arm at capacity 1 is named."""
        problems = self.changed(
            "kinetichammerprosthetic", lambda arm: arm.find("ItemContainer").set("capacity", "1")
        )
        assert has(problems, '@capacity: "1" vs "2"'), problems

    def test_hmg_flashlight_slot_left_in_fails(self) -> None:
        """The HMG override without the entries that drop the flashlight slot is named twice over."""
        def keep(tool: ET.Element) -> None:
            container = tool.find("ItemContainer")
            for element in list(container):
                if element.tag in ("SlotIcon", "SubContainer"):
                    container.remove(element)
        problems = self.changed(HMG, keep)
        assert has(problems, f"{HMG} is not the installed DLC tool plus the intended changes"), problems
        assert has(problems, f"{HMG}: as the game builds it, it still has a flashlight slot"), problems

    def test_two_modes_swapped_fails(self) -> None:
        """The hand (mode 0) and the flashlight hand (mode 2) swapped on one side are named."""
        def swap(arm: ET.Element) -> None:
            sprites = wearable_sprites(arm, 0)
            hand = [s for s in sprites if engine.sprite_mode(s) == 0][0]
            light = [s for s in sprites if engine.sprite_mode(s) == 2][0]
            mode_conditional(hand).set("mode", "2")
            mode_conditional(light).set("mode", "0")
        problems = self.changed(FLAMER_ARM, swap)
        assert has(problems, f"{FLAMER_ARM} is not the installed DLC arm plus the intended changes"), problems

    def test_modes_lost_fail(self) -> None:
        """A sprite moved to a mode that already has one is named by the per-mode count."""
        def move(arm: ET.Element) -> None:
            light = [s for s in wearable_sprites(arm, 1) if engine.sprite_mode(s) == 2][0]
            mode_conditional(light).set("mode", "1")
        problems = self.changed(FLAMER_ARM, move)
        assert has(problems, "Wearable[1] has (1, 2, 0) sprites for modes 0, 1, 2, want (1, 1, 1)"), problems

    def test_the_dlc_left_blade_hand_fails(self) -> None:
        """The DLC's left arm blade hand (mode 1, no hand in mode 0) is named three ways."""
        def dlc_left(arm: ET.Element) -> None:
            hand = [s for s in wearable_sprites(arm, 0) if s.get("name") == "Armblade Hand Extended"][0]
            mode_conditional(hand).set("mode", "1")
        problems = self.changed("armbladeprosthetic", dlc_left)
        label = f"{SOURCE}: armbladeprosthetic"
        assert has(problems, f"{label} is not the installed DLC arm plus the intended changes"), problems
        assert has(problems, f"{label}: Wearable[0] has (1, 2, 2) sprites for modes 0, 1, 2, want (2, 1, 2)"), problems
        assert has(problems, f"{label}: the left Wearable is not the right one with Left for Right"), problems

    def test_blade_sides_that_differ_fail(self) -> None:
        """A left-side attribute that differs from the right one is named, even with the DLC compare aside."""
        arm = package_items()["armbladeprosthetic"][1]
        assert list(descendant_arms.check_blade_sides(arm, "a")) == []
        wearable_sprites(arm, 0)[2].set("scale", "0.7")
        problems = list(descendant_arms.check_blade_sides(arm, "a"))
        assert has(problems, "the left Wearable is not the right one with Left for Right"), problems

    def test_the_installed_left_hand_is_mode_1(self) -> None:
        """The pin: the installed DLC left Wearable still shows its hand in mode 1, the right in mode 0."""
        blade = self.index.items["armbladeprosthetic"]
        modes = []
        for wearable in engine.children(blade, "Wearable"):
            hands = [
                s for s in engine.children(wearable, "Sprite")
                if (s.get("name") or "").lower() == descendant_arms.BLADE_HAND
            ]
            assert len(hands) == 1, wearable.get("limbtype")
            modes.append((wearable.get("limbtype"), engine.sprite_mode(hands[0])))
        assert modes == [("LeftForearm", 1), ("RightForearm", 0)], modes

    def test_quality_cleared_again_fails(self) -> None:
        """<Quality/> back in a tool's ClearAll (its vanilla stats lost) is named."""
        problems = self.changed(HMG, lambda tool: ET.SubElement(tool.find("ClearAll"), "Quality"))
        assert has(problems, f"{HMG} is not the installed DLC tool plus the intended changes"), problems

    def test_a_missing_quality_or_skill_fails(self) -> None:
        """An arm without its Quality or its weapons 50 recipe skill is named."""
        def strip(arm: ET.Element) -> None:
            arm.remove(arm.find("Quality"))
        problems = self.changed("armbladeprosthetic", strip)
        assert has(problems, "armbladeprosthetic is not the installed DLC arm plus the intended changes"), problems
        def unskilled(arm: ET.Element) -> None:
            recipe = arm.find("Fabricate")
            recipe.remove(recipe.find("RequiredSkill"))
        problems = self.changed("prosthetic_propulsionarm", unskilled)
        assert has(problems, "prosthetic_propulsionarm is not the installed DLC arm plus the intended changes"), problems

    def test_a_missing_light_fails(self) -> None:
        """A tool without its beam or glow is named."""
        def unlit(tool: ET.Element) -> None:
            for parent in tool.iter():
                for child in list(parent):
                    if arm_light.is_beam(child):
                        parent.remove(child)
        for tool in ("flamerarm_flamer", "kinetichammer"):
            with self.subTest(tool=tool):
                problems = self.changed(tool, unlit)
                assert has(problems, f"{tool} is not the installed DLC tool plus the intended changes"), problems

    def test_the_flashlight_slot_is_only_on_the_hmg(self) -> None:
        """The installed DLC tools: only the HMG has a flashlight slot (the vanilla hmg's)."""
        for tool in descendant_arms.TOOL_IDS:
            merged = engine.resolve_item(tool, self.index.items)
            slots = descendant_arms.flashlight_slots(merged)
            assert bool(slots) == (tool == HMG), (tool, slots)

    def test_the_vanilla_parents_quality(self) -> None:
        """hmg and divingknife have quality stats, flamer has none: QUALITY_KEPT follows them."""
        for tool in descendant_arms.TOOL_IDS:
            installed = self.index.items[tool]
            parent_id = (installed.get("variantof") or "").lower()
            parent = engine.resolve_item(parent_id, self.index.items) if parent_id else None
            stats = parent is not None and parent.find("Quality") is not None and len(parent.find("Quality")) > 0
            assert stats == (tool in descendant_arms.QUALITY_KEPT), (tool, parent_id)


class DescriptionTest(unittest.TestCase):
    """The DLC texts that say the arm replaces the hand are overridden."""

    KEYS = (
        "entitydescription.flamerarmprosthetic",
        "entitydescription.prosthetichmgarm",
        "entitydescription.kinetichammerprosthetic",
        "entitydescription.kinetichammer",
    )

    def test_each_description_is_overridden_and_true(self) -> None:
        """Each key sits in an Override block and no longer says the hand is replaced."""
        root = ET.parse(PACKAGE / "Texts" / "English.xml").getroot()
        overridden = {
            child.tag.lower(): (child.text or "")
            for block in root.iter("Override")
            for child in block
        }
        for key in self.KEYS:
            with self.subTest(key=key):
                assert key in overridden, key
                assert overridden[key].strip(), key
                assert "replac" not in overridden[key].lower(), overridden[key]


if __name__ == "__main__":
    unittest.main()
