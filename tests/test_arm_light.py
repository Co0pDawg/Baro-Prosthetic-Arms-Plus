"""Tests for the arm light's checks (tests/checks/arm_light.py).

Run from the repo root with ``python -m unittest discover -s tests -p "test_*.py"``
(or pytest, or ``python tests/test_arm_light.py``). The unit tests run each rule on the
real item files with small stand-in vanilla items; the last class runs the whole part
on the real package against the installed game and is skipped when it is not
installed.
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
from checks import arm_light, engine  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
PACKAGE = REPO / "ProstheticsPlus"
GAME_DIR = Path(os.environ.get("BAROTRAUMA_DIR", check_xml.DEFAULT_GAME_DIR))
FILES = ("utilityarm.xml", "medicarm.xml", "diverarm.xml", "armlight.xml")

# A stand-in for the vanilla flashlight (tools.xml): what the rules read.
FLASHLIGHT = """<Item identifier="flashlight" Tags="smallitem,tool">
  <PreferredContainer primary="divingcab"/>
  <Price baseprice="200"/>
  <Fabricate suitablefabricators="fabricator"/>
  <Deconstruct time="15"/>
  <InventoryIcon texture="Content/v.png" sourcerect="0,0,64,64"/>
  <Sprite texture="Content/v.png" sourcerect="0,0,49,18"/>
  <Body width="48" height="15" density="15"/>
  <Holdable slots="Any,RightHand,LeftHand,Head" holdpos="30,-50" aimpos="60,0" handle1="-20,0">
    <StatusEffect type="OnActive" targettype="Contained" Condition="-0.2">
      <RequiredItem items="mobilebattery" type="Contained"/>
    </StatusEffect>
    <LightComponent LightColor="0.5,0.5,0.5,1.0" directional="true" range="800" IsOn="true"/>
    <LightComponent LightColor="0.5,0.5,0.5,1.0" directional="true" range="800" IsOn="true"/>
  </Holdable>
  <ItemContainer capacity="1" maxstacksize="1" hideitems="true">
    <Containable items="mobilebattery"/>
  </ItemContainer>
  <Upgrade gameversion="0.10.0.0" scale="0.5"/>
</Item>"""


def package_items() -> dict[str, tuple[str, ET.Element, bool]]:
    """Return the real package's items as check_items collects them (fresh copies)."""
    out: dict[str, tuple[str, ET.Element, bool]] = {}
    for name in FILES:
        root = engine.parse_xml(PACKAGE / "Items" / name)
        for item, overriding in engine.loaded_prefabs(root):
            identifier = (item.get("identifier") or "").lower()
            out[identifier] = (f"Items/{name}", copy.deepcopy(item), overriding)
    return out


def element(identifier: str) -> ET.Element:
    """Return a fresh copy of one of the package's items."""
    return package_items()[identifier][1]


def has(problems: list[str], text: str) -> bool:
    """Tell whether one of the problems contains the text."""
    return any(text in problem for problem in problems)


def flashlight_problems(item: ET.Element, vanilla: str = FLASHLIGHT) -> list[str]:
    """Run the flashlight rules on ``item`` merged onto the stand-in flashlight."""
    base = ET.fromstring(vanilla)
    merged = engine.merge_variant(base, item)
    return list(arm_light.check_flashlight(item, merged, base, "f"))


def beam_problems(item: ET.Element, vanilla: str = FLASHLIGHT) -> list[str]:
    """Run the beam rules on ``item`` as written (its own holdable component)."""
    return list(arm_light.check_beam(item, "t", ET.fromstring(vanilla)))


class ArmTest(unittest.TestCase):
    """No light of the arm's own; the flashlight is its last tool."""

    def test_every_arm_is_clean(self) -> None:
        """Each real arm has no light or panel and ends with the flashlight."""
        for arm_id in arm_light.ARM_IDS:
            arm = element(arm_id)
            assert list(arm_light.check_no_arm_light(arm, arm_id)) == [], arm_id
            assert list(arm_light.check_last_tool(arm, arm_id)) == [], arm_id

    def test_an_arm_light_or_panel_is_named(self) -> None:
        """A LightComponent anywhere in the arm, or a CustomInterface, fails."""
        arm = element("medicarmprosthetic")
        sprite = arm.find("Wearable/Sprite")
        ET.SubElement(sprite, "LightComponent", {"range": "480"})
        assert has(list(arm_light.check_no_arm_light(arm, "a")), "1 LightComponent(s)")
        arm = element("diverarmprosthetic")
        ET.SubElement(arm, "CustomInterface", {"canbeselected": "false"})
        problems = list(arm_light.check_no_arm_light(arm, "a"))
        assert has(problems, "1 CustomInterface(s)")

    def test_the_flashlight_must_be_last_and_once(self) -> None:
        """Reordered, doubled or missing, the flashlight is named."""
        for spawn in (
            "medicarm_bonesaw,armflashlight,medicarm_syringegun,medicarm_pouch",
            "medicarm_bonesaw,medicarm_syringegun,medicarm_pouch",
            "armflashlight,medicarm_bonesaw,medicarm_pouch,armflashlight",
        ):
            with self.subTest(spawn=spawn):
                arm = element("medicarmprosthetic")
                arm.find("ItemContainer").set("spawnwithid", spawn)
                arm.find("ItemContainer").set("capacity", str(len(spawn.split(","))))
                problems = list(arm_light.check_last_tool(arm, "a"))
                assert has(problems, "the last tool must be armflashlight, once"), problems

    def test_capacity_must_match(self) -> None:
        """The capacity equals the id count."""
        arm = element("utilityarmprosthetic")
        arm.find("ItemContainer").set("capacity", "5")
        assert has(list(arm_light.check_last_tool(arm, "a")), "capacity 5 but 6")

    def test_the_last_mode_sprite_shows_the_hand_holding_it(self) -> None:
        """Mode N must exist once per Wearable, show the hand, and copy mode 0."""
        arm = element("diverarmprosthetic")
        wearable = arm.find("Wearable")
        last = [s for s in wearable.findall("Sprite") if engine.sprite_mode(s) == 4][0]
        wearable.remove(last)
        problems = list(arm_light.check_last_tool(arm, "a"))
        assert has(problems, "Wearable[0] has 0 sprite(s) for mode 4"), problems
        arm = element("diverarmprosthetic")
        wearable = arm.findall("Wearable")[1]
        last = [s for s in wearable.findall("Sprite") if engine.sprite_mode(s) == 4][0]
        last.set("sourcerect", "0,0,1,1")
        problems = list(arm_light.check_last_tool(arm, "a"))
        assert has(problems, "Wearable[1] mode 4 sprite hides the hand"), problems
        arm = element("medicarmprosthetic_advanced")
        wearable = arm.find("Wearable")
        last = [s for s in wearable.findall("Sprite") if engine.sprite_mode(s) == 4][0]
        last.set("scale", "0.7")
        problems = list(arm_light.check_last_tool(arm, "a"))
        assert has(problems, "mode 4 sprite is not a copy of its mode 0 hand sprite")


class FlashlightTest(unittest.TestCase):
    """The flashlight tool, merged onto the stand-in vanilla flashlight."""

    def test_the_flashlight_is_clean(self) -> None:
        """The real armflashlight passes on the stand-in."""
        assert flashlight_problems(element("armflashlight")) == []

    def test_wrong_parent_and_menus(self) -> None:
        """It stays a variant of flashlight, hidden in menus."""
        item = element("armflashlight")
        item.set("hideinmenus", "false")
        assert has(flashlight_problems(item), 'needs hideinmenus="true"')
        item = element("armflashlight")
        item.set("variantof", "lamp")
        assert has(flashlight_problems(item), "variantof is lamp, want flashlight")

    def test_slots_must_be_one_handed(self) -> None:
        """Without its own slots it keeps the vanilla Any and Head."""
        item = element("armflashlight")
        del item.find("Holdable").attrib["slots"]
        problems = flashlight_problems(item)
        assert has(problems, "want one Holdable with slots=RightHand,LeftHand"), problems

    def test_the_lights_and_drain_are_kept(self) -> None:
        """A changed or dropped flashlight light or drain is named."""
        item = element("armflashlight")
        holdable = item.find("Holdable")
        ET.SubElement(holdable, "LightComponent", {"range": "400"})
        problems = flashlight_problems(item)
        assert has(problems, "lights and battery drain differ"), problems
        item = element("armflashlight")
        clear = item.find("ClearAll")
        ET.SubElement(clear, "Holdable")
        problems = flashlight_problems(item)
        assert has(problems, "want one Holdable"), problems

    def test_battery_container_and_icon(self) -> None:
        """The battery slot is the flashlight's; the icon is kept."""
        item = element("armflashlight")
        ET.SubElement(item, "ItemContainer", {"capacity": "2"})
        assert has(flashlight_problems(item), "the battery ItemContainer differs")
        battery_less = FLASHLIGHT.replace('items="mobilebattery"/>', 'items="fuel"/>')
        problems = flashlight_problems(element("armflashlight"), battery_less)
        assert has(problems, "does not take a mobilebattery"), problems
        item = element("armflashlight")
        ET.SubElement(item.find("ClearAll"), "InventoryIcon")
        assert has(flashlight_problems(item), "no InventoryIcon")

    def test_cleared_data_remove_effect_and_no_beam(self) -> None:
        """Loot, price and recipe are cleared; it removes itself; it has no beam."""
        item = element("armflashlight")
        clear = item.find("ClearAll")
        clear.remove(clear.find("Price"))
        assert has(flashlight_problems(item), "the parent's <Price> survives")
        item = element("armflashlight")
        item.remove(item.find("ItemComponent"))
        assert has(flashlight_problems(item), "no OnNotContained StatusEffect")
        item = element("armflashlight")
        item.find("Holdable").append(copy.deepcopy(arm_light.BEAM))
        problems = flashlight_problems(item)
        assert has(problems, "carries a beam"), problems


class BeamTest(unittest.TestCase):
    """The beam on each beam tool."""

    def test_every_written_beam_is_the_pinned_beam(self) -> None:
        """Each of the mod's beam tools as written carries the one pinned beam."""
        items = package_items()
        for tool in arm_light.BEAM_TOOLS:
            assert beam_problems(items[tool][1]) == [], tool

    def test_a_missing_or_second_beam(self) -> None:
        """No beam, or two, is named."""
        item = element("medicarm_pouch")
        holdable = item.find("Holdable")
        holdable.remove(holdable.find("LightComponent"))
        assert has(beam_problems(item), "has 0 beams")
        item = element("medicarm_pouch")
        item.find("Holdable").append(copy.deepcopy(arm_light.BEAM))
        assert has(beam_problems(item), "has 2 beams")

    def test_the_beam_must_be_in_the_holdable(self) -> None:
        """A beam on the item itself has no holdable parent to sit in."""
        item = element("diverarm_knife")
        weapon = item.find("MeleeWeapon")
        beam = weapon.find("LightComponent")
        weapon.remove(beam)
        item.append(beam)
        problems = beam_problems(item)
        assert has(problems, "the beam is not a direct child of its <MeleeWeapon>"), problems

    def test_pinned_values(self) -> None:
        """Every pinned value is checked: range, power, on, inheritance, offset."""
        for name, value, want in (
            ("range", "500", '@range: "500" vs "480"'),
            ("IsOn", "true", '@IsOn: "true" vs "false"'),
            ("InheritParentIsActive", "true", '@InheritParentIsActive: "true"'),
            ("powerconsumption", "10", '@powerconsumption: "10" vs "None"'),
            ("LightOffset", "20,0", '@LightOffset: "20,0" vs "None"'),
            ("lightcolor", "1,1,1,1", '@lightcolor: "1,1,1,1"'),
        ):
            with self.subTest(name=name):
                item = element("utilityarm_crowbar")
                item.find("Holdable/LightComponent").set(name, value)
                problems = beam_problems(item)
                assert has(problems, want), problems

    def test_range_against_the_installed_flashlight(self) -> None:
        """At most 60% of the flashlight's range; no flashlight to compare is named."""
        weak = FLASHLIGHT.replace('range="800"', 'range="700"')
        problems = beam_problems(element("medicarm_bonesaw"), weak)
        assert has(problems, "more than 60% of the flashlight's 700"), problems
        none = FLASHLIGHT.replace("<LightComponent", "<Light")
        problems = beam_problems(element("medicarm_bonesaw"), none)
        assert has(problems, "no flashlight to compare with"), problems

    def test_no_other_light_in_the_holdable(self) -> None:
        """Another light beside the beam is named; a RepairTool's or Sonar's is not."""
        item = element("medicarm_syringegun")
        ET.SubElement(item.find("Holdable"), "LightComponent", {"range": "50"})
        assert has(beam_problems(item), "1 other LightComponent(s)")
        item = element("utilityarm_plasmacutter")
        tool = ET.SubElement(item, "RepairTool")
        ET.SubElement(tool, "LightComponent", {"range": "50"})
        assert beam_problems(item) == []

    def test_strip_beams_leaves_the_rest(self) -> None:
        """strip_beams removes only beams."""
        item = element("diverarm_harpoongun")
        stripped = arm_light.strip_beams(item)
        assert not [e for e in stripped.iter() if arm_light.is_beam(e)]
        assert stripped.find("Holdable") is not None
        assert [e for e in item.iter() if arm_light.is_beam(e)]


class WelderOverrideTest(unittest.TestCase):
    """The DLC welder override is the DLC item plus only the beam."""

    DLC_WELDER = (
        '<Item identifier="utilityarm_weldingtool" variantof="weldingtool" '
        'hideinmenus="true"><ClearAll><PreferredContainer/><Deconstruct/><Fabricate/>'
        "<Price/><Quality/><Upgrade/></ClearAll>"
        '<Body width="1" height="1"/>'
        '<Sprite name="Utility Arm Welding Tool" '
        'texture="%ModDir%/Content/Items/Prosthetics/Prosthetics.png" '
        'sourcerect="205,1,36,15" limb="RightHand" scale="0.6" origin="0.3,0.5"/>'
        '<Holdable slots="RightHand,LeftHand" aimpos="100,0" barrelpos="20,2" '
        'handle1="0,0" handle2="0,0"/>'
        '<RepairTool barrelpos="18,2"/><ItemContainer hideitems="true"/>'
        '<ItemComponent><StatusEffect type="OnNotContained" targettype="This" '
        'delay="1"><Remove /></StatusEffect></ItemComponent></Item>'
    )

    def drift(self, override: ET.Element) -> list[str]:
        """Return check_welder_drift's problems against the stand-in DLC welder."""
        dlc = ET.fromstring(self.DLC_WELDER)
        return list(arm_light.check_welder_drift(override, dlc, "items.xml"))

    def test_the_override_is_the_dlc_welder_plus_the_beam(self) -> None:
        """The real override undoes to the DLC item."""
        assert self.drift(element("utilityarm_weldingtool")) == []

    def test_a_changed_or_beamless_override_fails(self) -> None:
        """Any other change is drift; an override without its beam is named."""
        override = element("utilityarm_weldingtool")
        override.find("RepairTool").set("barrelpos", "19,2")
        problems = self.drift(override)
        assert has(problems, "drifted from the installed DLC welder"), problems
        override = element("utilityarm_weldingtool")
        holdable = override.find("Holdable")
        holdable.remove(holdable.find("LightComponent"))
        problems = self.drift(override)
        assert has(problems, "want one Holdable holding the one beam"), problems


class NoBatteryTextTest(unittest.TestCase):
    """The text key armlight.lua shows on the wheel without a battery exists."""

    def test_the_lua_key_is_in_the_english_texts(self) -> None:
        """AL.NO_BATTERY_KEY names a non-empty key of Texts/English.xml."""
        lua = (PACKAGE / "Lua" / "armlight.lua").read_text(encoding="utf-8")
        found = re.findall(r'^AL\.NO_BATTERY_KEY\s*=\s*"([^"]+)"', lua, re.MULTILINE)
        assert len(found) == 1, found
        texts = engine.parse_xml(PACKAGE / "Texts" / "English.xml")
        keys, _ = check_xml.text_keys([texts])
        assert found[0].lower() in keys, found[0]


@unittest.skipUnless((GAME_DIR / "Content").is_dir(), "Barotrauma is not installed")
class InstalledGameTest(unittest.TestCase):
    """The whole part on the real package against the installed game and DLC."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.index = check_xml.build_game_index(GAME_DIR)

    def run_part(self, defined: dict[str, tuple[str, ET.Element, bool]]) -> list[str]:
        """Run the arm light part as check_xml does."""
        return list(arm_light.check_part(defined, GAME_DIR, PACKAGE, self.index))

    def test_clean(self) -> None:
        """The real package passes the arm light's rules."""
        assert self.run_part(package_items()) == []

    def test_the_installed_screwdriver_and_wrench_have_no_body(self) -> None:
        """The reason they get no beam: the merged DLC tools have no Body."""
        for tool in arm_light.NO_BEAM_TOOLS:
            merged = engine.resolve_item(tool, self.index.items)
            assert merged is not None and not engine.children(merged, "Body"), tool

    def test_a_beam_tool_missing_or_a_no_beam_tool_defined(self) -> None:
        """A beam tool the mod does not define, or a screwdriver it does, is named."""
        defined = package_items()
        del defined["medicarm_pouch"]
        assert has(self.run_part(defined), "medicarm_pouch: not defined by the mod")
        defined = package_items()
        defined["utilityarm_wrench"] = ("Items/utilityarm.xml", ET.Element("Item"), True)
        problems = self.run_part(defined)
        assert has(problems, "utilityarm_wrench is defined by the mod"), problems

    def test_the_welder_must_be_an_override(self) -> None:
        """A plain welder definition is named."""
        defined = package_items()
        source, welder, _ = defined["utilityarm_weldingtool"]
        defined["utilityarm_weldingtool"] = (source, welder, False)
        problems = self.run_part(defined)
        assert has(problems, "utilityarm_weldingtool must be an <Override>"), problems

    def test_the_damaged_arm_is_checked_merged(self) -> None:
        """A light on the override reaches the DLC's damaged variant too."""
        defined = package_items()
        arm = defined["utilityarmprosthetic"][1]
        ET.SubElement(arm.find("Wearable/Sprite"), "LightComponent", {"range": "480"})
        problems = self.run_part(defined)
        assert has(problems, "utilityarmprosthetic_damaged (merged): has 1"), problems


if __name__ == "__main__":
    unittest.main()
