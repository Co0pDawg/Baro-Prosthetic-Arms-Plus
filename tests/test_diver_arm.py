"""Tests for tests/checks/diver_arm.py (the Diver's Arm) on the real item file.

Run from the repo root with ``python -m unittest discover -s tests -p "test_*.py"``
(or pytest, or ``python tests/test_diver_arm.py``). Most tests run the checks on the
real ``Items/diverarm.xml`` against small stand-ins for the game items it builds on
(their relevant parts copied from the installed files), then break one rule on a copy
and expect that rule's message. The last classes run against the installed game and
are skipped when it is not installed; the Mining Sonar Plus one runs only when
``MINING_SONAR_PLUS_DIR`` names that mod's checkout.
"""

import contextlib
import copy
import io
import os
import shutil
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from collections.abc import Callable
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import check_xml  # noqa: E402
from checks import diver_arm, engine, medic_arm  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
PACKAGE = REPO / "ProstheticsPlus"
GAME_DIR = Path(os.environ.get("BAROTRAUMA_DIR", check_xml.DEFAULT_GAME_DIR))
MSP_DIR = os.environ.get("MINING_SONAR_PLUS_DIR", "")
DLC = "%ModDir%/Content"
GUN, KNIFE, SONAR = diver_arm.GUN_ID, diver_arm.KNIFE_ID, diver_arm.SONAR_ID

# Stand-ins for the game items the arm builds on: the parts the checks read, copied
# from the installed vanilla and DLC files (weapons.xml, tools.xml, Prosthetics.xml).
HARPOONGUN = """<Item identifier="harpoongun" Scale="0.5">
  <PreferredContainer primary="armcab"/>
  <Price baseprice="170"><Price storeidentifier="merchantoutpost"/></Price>
  <Deconstruct time="10"><Item identifier="steel"/></Deconstruct>
  <Fabricate suitablefabricators="fabricator"><RequiredItem identifier="steel"/></Fabricate>
  <Sprite texture="Content/w.png" sourcerect="0,203,181,39" origin="0.5,0.5"/>
  <Body width="180" height="30" density="25"/>
  <Holdable slots="Any,RightHand+LeftHand" holdpos="35,-10" aimpos="45,-10" handle1="-20,-6" handle2="30,10"/>
  <RangedWeapon reload="1.75"><RequiredItems items="harpoonammo" type="Contained"/>
    <RequiredSkill identifier="weapons" level="30"/></RangedWeapon>
  <ItemContainer capacity="1" maxstacksize="6"><Containable items="harpoonammo"/>
    <SubContainer capacity="1"><Containable items="flashlight" itempos="18,12"/></SubContainer>
  </ItemContainer>
  <Quality/><Upgrade gameversion="0.10.0.0" scale="0.5"/>
  <SkillRequirementHint identifier="weapons" level="30"/>
</Item>"""
DIVINGKNIFE = """<Item identifier="divingknife" scale="0.5">
  <PreferredContainer primary="armcab"/>
  <Price baseprice="29"><Price storeidentifier="merchantoutpost"/></Price>
  <Deconstruct time="10"><Item identifier="iron"/></Deconstruct>
  <Fabricate suitablefabricators="fabricator"><RequiredItem identifier="iron"/></Fabricate>
  <InventoryIcon texture="Content/i.png" sourcerect="835,385,64,64"/>
  <Sprite texture="Content/w.png" sourcerect="183,203,66,16" origin="0.5,0.5"/>
  <Body width="65" height="15" density="25"/>
  <MeleeWeapon slots="Any,RightHand,LeftHand" aimpos="50,0" handle1="-10,0" holdangle="30">
    <Attack itemdamage="3"/></MeleeWeapon>
  <Quality/><Upgrade gameversion="0.10.0.0" scale="0.5"/>
</Item>"""
HANDHELDSONAR = """<Item identifier="handheldsonar" Scale="0.5" health="10" damagedbymonsters="true">
  <Preferredcontainer secondary="respawncontainer" amount="1"/>
  <PreferredContainer primary="divingcab"/>
  <Price baseprice="150"><Price storeidentifier="merchantoutpost"/></Price>
  <Deconstruct time="15"><Item identifier="copper"/></Deconstruct>
  <Fabricate suitablefabricators="fabricator"><RequiredItem identifier="plastic"/></Fabricate>
  <InventoryIcon texture="Content/i.png" sourcerect="64,0,64,64"/>
  <Sprite texture="Content/t.png" sourcerect="227,163,48,24" origin="0.5,0.5"/>
  <Body width="40" height="22" density="12"/>
  <Holdable slots="Any,RightHand,LeftHand" holdangle="30" handle1="-25,0"/>
  <Sonar range="6000.0" drawhudwhenequipped="true" characterusable="false">
    <StatusEffect type="OnUse" targettype="Contained" Condition="-1.0">
      <RequiredItem items="mobilebattery" type="Contained"/></StatusEffect>
    <ScreenOverlay texture="Content/o.png"/></Sonar>
  <ItemContainer capacity="1" hideitems="true"><Containable items="mobilebattery"/></ItemContainer>
  <Upgrade gameversion="0.10.0.0" scale="0.5"/>
</Item>"""
DLC_ARM = f"""<Item identifier="prostheticharpoongun" scale="0.55">
  <InventoryIcon texture="%ModDir%/Content/UI/InventoryIconAtlas.png" sheetelementsize="64,64" sheetindex="7,2" />
  <Sprite name="Crude Harpoon Gun" texture="{DLC}/Items/Prosthetics/Prosthetics.png" sourcerect="64,360,182,27" origin="0.5,0.5" depth="0.6"/>
  <Body width="180" height="20" density="15" />
  <Price baseprice="900"><Price storeidentifier="merchantarmorydescendants"/></Price>
  <Wearable limbtype="RightForearm">
    <sprite name="Prosthetic Harpoon Gun Wearable Forearm" texture="{DLC}/Items/Prosthetics/Prosthetics.png" sourcerect="321,99,21,73" limb="RightForearm" hidelimb="true" inheritlimbdepth="true" inheritscale="true" ignorelimbscale="true" scale="1.1" hideotherwearables="true" hidewearablesoftype="Item" origin="0.48,0.4" />
  </Wearable>
  <Wearable limbtype="LeftForearm">
    <sprite name="Prosthetic Harpoon Gun Wearable Forearm" texture="{DLC}/Items/Prosthetics/Prosthetics.png" sourcerect="321,99,21,73" limb="LeftForearm" hidelimb="true" inheritlimbdepth="true" inheritscale="true" ignorelimbscale="true" scale="1.1" hideotherwearables="true" hidewearablesoftype="Item" origin="0.48,0.4" />
  </Wearable>
  <SwappableProsthetic ForceMode="1" />
</Item>"""
DLC_GUN = f"""<Item identifier="prostheticharpoongun_harpoongun" variantof="harpoongun" nameidentifier="harpoongun" hideinmenus="true">
  <ClearAll><PreferredContainer/><Deconstruct/><Fabricate/><Price/><Quality/><Upgrade/><SkillRequirementHint /></ClearAll>
  <InventoryIcon texture="{DLC}/UI/InventoryIconAtlas.png" sheetelementsize="64,64" sheetindex="7,2" />
  <Sprite name="Prosthetic Harpoon Gun" texture="{DLC}/Items/Prosthetics/Prosthetics.png" sourcerect="64,360,182,27" origin="0.5,0.5"/>
  <RangedWeapon AIHoldAimTimer="5" CombatPriority="45"><RequiredSkill /></RangedWeapon>
  <Holdable slots="RightHand,LeftHand" handle1="-45,0" handle2="-45,0" holdpos="80,-55" aimpos="80,-20" />
  <ItemContainer HideItems="true"><SubContainer><Containable itempos="18,0" /></SubContainer></ItemContainer>
  <ItemComponent><StatusEffect type="OnNotContained" targettype="This"><Remove /></StatusEffect></ItemComponent>
</Item>"""
FLASHLIGHT = '<Item identifier="flashlight"><LightComponent range="800"/></Item>'


def stand_ins() -> dict[str, ET.Element]:
    """Return the stand-in game items by identifier."""
    items = [HARPOONGUN, DIVINGKNIFE, HANDHELDSONAR, DLC_ARM, DLC_GUN, FLASHLIGHT]
    return {
        (element.get("identifier") or ""): element
        for element in (ET.fromstring(text) for text in items)
    }


def mod_items(name: str) -> dict[str, ET.Element]:
    """Return the items of one of the package's Item files by identifier."""
    root = engine.parse_xml(PACKAGE / "Items" / name)
    prefabs = engine.loaded_prefabs(root)
    return {(item.get("identifier") or ""): item for item, _ in prefabs}


DIVER = mod_items("diverarm.xml")
MEDIC = mod_items("medicarm.xml")
TEXTS = engine.parse_xml(PACKAGE / "Texts" / "English.xml")
TEXT_KEYS, _ = check_xml.text_keys([TEXTS])


def item(identifier: str) -> ET.Element:
    """Return a fresh copy of one of the Diver's Arm items."""
    return copy.deepcopy(DIVER[identifier])


def merged(tool: ET.Element) -> ET.Element:
    """Return a tool merged onto its stand-in parent."""
    return engine.merge_variant(stand_ins()[tool.get("variantof") or ""], tool)


def index(**prices: int) -> engine.GameIndex:
    """Return a game index of the stand-ins, with base prices changed as given."""
    items = stand_ins()
    for identifier, price in prices.items():
        for element in items[identifier].iter("Price"):
            if element.get("baseprice") is not None:
                element.set("baseprice", str(price))
    return engine.GameIndex(items=items)


def arm_problems(arm: ET.Element, game: engine.GameIndex | None = None) -> list[str]:
    """Run every arm-level check on an arm (the medic arms' and the Diver's Arm's)."""
    game = game or index()
    label = "diverarmprosthetic"
    out: list[str] = []
    hidden = diver_arm.HIDDEN_HAND_MODES
    out += medic_arm.check_arm(arm, label, diver_arm.ARM_TOOLS, hidden)
    out += diver_arm.check_arm_extras(arm, label)
    out += diver_arm.check_look(arm, game.items["prostheticharpoongun"], label)
    out += diver_arm.check_recipe(arm, game, label)
    return out


def tool_problems(tool: ET.Element) -> list[str]:
    """Run every check a merged tool gets (as check_part does, without the paths)."""
    whole = merged(tool)
    identifier = tool.get("identifier")
    out = list(medic_arm.check_tool(whole, identifier or ""))
    out += diver_arm.check_icon(whole, identifier or "")
    if identifier == GUN:
        out += diver_arm.check_gun(whole, "gun")
        dlc_gun = stand_ins()[diver_arm.DLC_GUN_ID]
        out += diver_arm.check_gun_matches_dlc(tool, dlc_gun, "gun")
    elif identifier == KNIFE:
        out += diver_arm.check_knife(whole, stand_ins()["divingknife"], "knife")
    else:
        out += diver_arm.check_sonar(whole, "sonar")
    return out


def has(problems: list[str], text: str) -> bool:
    """Tell whether one of the problems contains the text."""
    return any(text in problem for problem in problems)


class CleanTest(unittest.TestCase):
    """The real item file passes every check against the stand-ins."""

    def test_arm_is_clean(self) -> None:
        """The arm passes the arm, look and recipe checks (its light: test_arm_light)."""
        assert arm_problems(item(diver_arm.ARM_ID)) == []

    def test_tools_are_clean(self) -> None:
        """Each tool passes the tool checks and its own."""
        for tool in diver_arm.TOOLS:
            assert tool_problems(item(tool)) == [], tool


class ArmRuleTest(unittest.TestCase):
    """Each arm rule names its break."""

    def broken(self, change: Callable[[ET.Element], None], **prices: int) -> list[str]:
        """Return the problems of a copy of the arm after ``change``."""
        arm = item(diver_arm.ARM_ID)
        change(arm)
        return arm_problems(arm, index(**prices))

    def test_second_container(self) -> None:
        """A second ItemContainer would add modes."""
        problems = self.broken(lambda a: a.append(ET.Element("ItemContainer")))
        assert has(problems, "expected exactly one ItemContainer, found 2")

    def test_capacity(self) -> None:
        """The capacity equals the tool count."""
        problems = self.broken(lambda a: a.find("ItemContainer").set("capacity", "5"))
        assert has(problems, "capacity 5 but 4 spawnwithid ids")

    def test_mode_order(self) -> None:
        """The tools spawn in mode order."""
        swapped = "diverarm_knife,diverarm_harpoongun,diverarm_sonar,armflashlight"
        problems = self.broken(
            lambda a: a.find("ItemContainer").set("spawnwithid", swapped)
        )
        assert has(problems, "spawnwithid is diverarm_knife,diverarm_harpoongun")

    def test_hand_shown_in_gun_mode(self) -> None:
        """Mode 1 hides the hand; modes 0, 2 and 3 show it."""
        def show(arm: ET.Element) -> None:
            arm.find("Wearable").findall("Sprite")[2].set("sourcerect", "124,49,19,24")

        want = 'mode 1 sprite has sourcerect "124,49,19,24"; the hand hides'
        assert has(self.broken(show), want)

        def hide(arm: ET.Element) -> None:
            arm.find("Wearable").findall("Sprite")[3].set("sourcerect", "0,0,1,1")

        want = 'mode 2 sprite has sourcerect "0,0,1,1"; the hand shows'
        assert has(self.broken(hide), want)

    def test_mode_sprite_on_the_wrong_limb(self) -> None:
        """Each mode sprite sits on its Wearable's own hand."""
        problems = self.broken(
            lambda a: a.find("Wearable").findall("Sprite")[4].set("limb", "RightHand")
        )
        assert has(problems, "mode 3 sprite is on limb RightHand, want lefthand")

    def test_force_mode(self) -> None:
        """ForceMode, as the DLC arm has it, would lock the arm in gun mode."""
        problems = self.broken(
            lambda a: a.find("SwappableProsthetic").set("ForceMode", "1")
        )
        assert has(problems, 'SwappableProsthetic ForceMode="1" locks the arm')

    def test_tint(self) -> None:
        """Both colours set, equal, and not a medic arm's."""
        problems = self.broken(lambda a: a.set("SpriteColor", "185,225,195,255"))
        assert has(problems, "want both set, equal, and not a medic arm's")
        problems = self.broken(lambda a: [a.set(k, "185,225,195,255") for k in
                                          ("InventoryIconColor", "SpriteColor")])
        assert has(problems, "want both set, equal, and not a medic arm's")

    def test_loot(self) -> None:
        """A spawn probability or an amount makes it loot."""
        for name in diver_arm.LOOT_ATTRIBUTES:
            problems = self.broken(
                lambda a, n=name: a.find("PreferredContainer").set(n, "1")
            )
            assert has(problems, f"a PreferredContainer sets ['{name}']"), name

    def test_look(self) -> None:
        """The item sprite, icon, body and forearm sprites are the DLC arm's."""
        problems = self.broken(
            lambda a: a.find("Sprite").set("sourcerect", "64,330,182,27")
        )
        assert has(problems, "<Sprite> differs from prostheticharpoongun's")
        problems = self.broken(
            lambda a: a.find("InventoryIcon").set("sheetindex", "0,2")
        )
        assert has(problems, "<InventoryIcon> differs from prostheticharpoongun's")
        problems = self.broken(lambda a: a.find("Body").set("width", "100"))
        assert has(problems, "<Body> differs from prostheticharpoongun's")
        problems = self.broken(
            lambda a: a.find("Wearable/Sprite").set("scale", "1.0")
        )
        assert has(problems, "Wearable[0] forearm sprite differs")

    def test_forearm_cut_at_the_wrist(self) -> None:
        """Both forearm sprites are the DLC one's top 54 rows, origin 0.48,0.54."""
        want = "want 321,99,21,54, origin 0.48,0.54 (the DLC forearm cut at the wrist)"
        for side in (0, 1):
            for name, value in (
                ("sourcerect", "321,99,21,73"),
                ("sourcerect", "321,99,21,50"),
                ("origin", "0.48,0.4"),
                ("origin", "0.48,0.5"),
            ):
                def change(
                    arm: ET.Element, s: int = side, n: str = name, v: str = value
                ) -> None:
                    arm.findall("Wearable")[s].find("Sprite").set(n, v)

                problems = self.broken(change)
                assert has(problems, f"Wearable[{side}]: forearm sprite has "), problems
                assert has(problems, want), problems
                assert not has(problems, "forearm sprite differs"), problems
                assert len(problems) == 1, problems

    def test_dlc_forearm_is_the_one_cut(self) -> None:
        """A DLC forearm moved, resized or re-centred on its atlas is named."""
        cases = (
            ("sourcerect", "321,100,21,73"),
            ("sourcerect", "322,99,21,73"),
            ("sourcerect", "321,99,20,73"),
            ("sourcerect", "321,99,21,80"),
            ("sourcerect", "321,99,21,53"),
            ("origin", "0.5,0.4"),
            ("origin", "0.48,0.45"),
        )
        for name, value in cases:
            game = index()
            for sprite in game.items[diver_arm.DLC_ARM_ID].iter("sprite"):
                sprite.set(name, value)
            problems = arm_problems(item(diver_arm.ARM_ID), game)
            want = (
                "prostheticharpoongun's forearm sprite is sourcerect "
                f"{value if name == 'sourcerect' else '321,99,21,73'}, origin "
                f"{value if name == 'origin' else '0.48,0.4'}; the cut was made from "
                "321,99,21,73, origin 0.48,0.4"
            )
            assert sum(want in p for p in problems) == 2, (name, value, problems)
            assert len(problems) == 2, (name, value, problems)

    def test_store(self) -> None:
        """No store sells it."""
        def stocked(arm: ET.Element) -> None:
            price = arm.find("Price")
            ET.SubElement(price, "Price", storeidentifier="merchantarmorydescendants")

        assert has(self.broken(stocked), "has a store Price entry")
        problems = self.broken(lambda a: a.find("Price").attrib.pop("sold"))
        assert has(problems, 'its Price needs sold="false"')

    def test_price(self) -> None:
        """The base price is the ingredients' summed and rounded down."""
        problems = self.broken(lambda a: a.find("Price").set("baseprice", "1100"))
        assert has(problems, "want one Price with baseprice 1000")
        assert has(self.broken(lambda a: None, divingknife=129), "baseprice 1100")

    def test_recipe(self) -> None:
        """Regular fabricator, no recipe unlock, no skill, the three ingredients."""
        def at(fabricator: str) -> Callable[[ET.Element], None]:
            return lambda a: a.find("Fabricate").set("suitablefabricators", fabricator)

        assert has(self.broken(at("descendantfabricator")), "want ['fabricator']")
        problems = self.broken(
            lambda a: a.find("Fabricate").set("requiresrecipe", "true")
        )
        assert has(problems, "requiresrecipe is true")

        def skilled(arm: ET.Element) -> None:
            ET.SubElement(arm.find("Fabricate"), "RequiredSkill", identifier="weapons")

        assert has(self.broken(skilled), "has a RequiredSkill")
        problems = self.broken(
            lambda a: a.find("Fabricate").remove(a.find("Fabricate/RequiredItem[3]"))
        )
        want = "Fabricate takes [('prostheticharpoongun', 1), ('divingknife', 1)]"
        assert has(problems, want)

    def test_crude_harpoon_arm_cannot_stand_in(self) -> None:
        """The DLC arm is named by identifier; a crude arm or a tag is refused."""
        def crude(arm: ET.Element) -> None:
            first = arm.find("Fabricate/RequiredItem")
            first.set("identifier", "prostheticharpoongun_crude")

        want = "Fabricate takes [('prostheticharpoongun_crude', 1)"
        assert has(self.broken(crude), want)

        def by_tag(arm: ET.Element) -> None:
            first = arm.find("Fabricate/RequiredItem")
            del first.attrib["identifier"]
            first.set("tag", "prosthetic")

        want = "a RequiredItem is not named by identifier alone"
        assert has(self.broken(by_tag), want)

    def test_deconstruct(self) -> None:
        """One DLC arm back, worth at most 90% of the price."""
        def more(arm: ET.Element) -> None:
            ET.SubElement(arm.find("Deconstruct"), "Item", identifier="handheldsonar")

        assert has(self.broken(more), "the knife and sonar are not returned")
        problems = self.broken(lambda a: None, prostheticharpoongun=1000)
        assert has(problems, "deconstructing gives 1000 worth, more than 90%")


class ToolRuleTest(unittest.TestCase):
    """Each tool rule names its break."""

    def broken(self, tool: str, change: Callable[[ET.Element], None]) -> list[str]:
        """Return the problems of a copy of a tool after ``change``."""
        element = item(tool)
        change(element)
        return tool_problems(element)

    def test_variant_bases(self) -> None:
        """Each tool is a variant of its vanilla item."""
        for tool, base in diver_arm.VARIANT_BASES.items():
            assert DIVER[tool].get("variantof") == base

    def test_slots(self) -> None:
        """One-handed, never Any."""
        problems = self.broken(
            KNIFE, lambda t: t.find("MeleeWeapon").set("slots", "Any,RightHand")
        )
        assert has(problems, "want exactly one Holdable, MeleeWeapon or Throwable")

    def test_remove_effect(self) -> None:
        """A tool removes itself outside every container."""
        problems = self.broken(SONAR, lambda t: t.remove(t.find("ItemComponent")))
        assert has(problems, "no OnNotContained StatusEffect with <Remove/> on This")

    def test_cleared_parent_data(self) -> None:
        """The parent's loot, price, recipe and deconstruct data are cleared."""
        cleared = ("Price", "PreferredContainer", "Fabricate", "Deconstruct", "Upgrade")
        for name in cleared:
            def keep(tool: ET.Element, n: str = name) -> None:
                tool.find("ClearAll").remove(tool.find(f"ClearAll/{n}"))

            problems = self.broken(SONAR, keep)
            assert has(problems, f"the parent's <{name}"), name

    def test_body_radius(self) -> None:
        """A merged Body keeps no radius."""
        problems = self.broken(GUN, lambda t: t.append(ET.Element("Body", radius="10")))
        assert has(problems, 'merged Body keeps radius="10"')

    def test_grip(self) -> None:
        """The grip is on the sprite: the sonar's vanilla handle is a pixel off it."""
        problems = self.broken(
            SONAR, lambda t: t.find("Holdable").set("handle1", "-25,0")
        )
        assert has(problems, "grips sprite point (-1, 12), outside the 48x24 sprite")

    def test_icon(self) -> None:
        """The wheel draws icons: each tool has one."""
        problems = self.broken(GUN, lambda t: t.remove(t.find("InventoryIcon")))
        assert has(problems, "want one InventoryIcon with a texture")

    def test_gun_spears_and_fire(self) -> None:
        """The gun keeps its RangedWeapon without the skill and its spear container."""
        def skilled(tool: ET.Element) -> None:
            tool.find("RangedWeapon").remove(tool.find("RangedWeapon/RequiredSkill"))

        problems = self.broken(GUN, skilled)
        assert has(problems, "the RangedWeapon keeps a RequiredSkill")
        whole = merged(item(GUN))
        container = whole.find("ItemContainer")
        container.remove(container.find("Containable"))
        assert has(list(diver_arm.check_gun(whole, "gun")), "accepts harpoonammo")

    def test_gun_matches_the_dlc_gun(self) -> None:
        """The copied parts drift from the DLC arm's gun."""
        problems = self.broken(
            GUN, lambda t: t.find("Holdable").set("holdpos", "70,-55")
        )
        assert has(problems, "<Holdable> differs from prostheticharpoongun_harpoongun")
        problems = self.broken(
            GUN, lambda t: t.find("ClearAll").remove(t.find("ClearAll/Quality"))
        )
        assert has(problems, "<ClearAll> differs from prostheticharpoongun_harpoongun")

    def test_knife(self) -> None:
        """The knife hits with a blade-sized body and is held like the vanilla knife."""
        small = ET.Element("Body", width="20", height="15")
        problems = self.broken(KNIFE, lambda t: t.append(small))
        assert has(problems, "the Body 20x15 covers")
        problems = self.broken(KNIFE, lambda t: t.set("scale", "0.3"))
        assert has(problems, "scale is 0.3, the vanilla knife's is 0.5")
        problems = self.broken(
            KNIFE, lambda t: t.find("MeleeWeapon").set("handle1", "-20,0")
        )
        assert has(problems, "MeleeWeapon handle1 is -20,0, the vanilla knife's is -10")
        whole = merged(item(KNIFE))
        weapon = whole.find("MeleeWeapon")
        weapon.remove(weapon.find("Attack"))
        knife = stand_ins()["divingknife"]
        assert has(list(diver_arm.check_knife(whole, knife, "knife")), "with an Attack")

    def test_sonar(self) -> None:
        """The sonar shows, takes a battery, takes no keys and does not break."""
        whole = merged(item(SONAR))
        whole.remove(whole.find("ItemContainer"))
        assert has(list(diver_arm.check_sonar(whole, "sonar")), "accepts mobilebattery")
        interface = ET.Element("CustomInterface")
        problems = self.broken(SONAR, lambda t: t.append(interface))
        assert has(problems, "has a CustomInterface")
        problems = self.broken(SONAR, lambda t: t.attrib.pop("damagedbymonsters"))
        assert has(problems, 'needs damagedbymonsters="false"')
        hidden = ET.Element("Sonar", drawhudwhenequipped="false")
        problems = self.broken(SONAR, lambda t: t.append(hidden))
        assert has(problems, 'the Sonar needs drawhudwhenequipped="true"')


class OtherSonarTest(unittest.TestCase):
    """check_sonar_on: the arm's sonar merged onto another mod's handheldsonar."""

    def test_an_override_like_mining_sonar_plus(self) -> None:
        """A longer range and the mod's own art keep a working arm sonar."""
        base = stand_ins()["handheldsonar"]
        base.find("Sonar").set("range", "9000.0")
        overlay = "%ModDir%/Assets/sonarOverlay.png"
        base.find("Sonar/ScreenOverlay").set("texture", overlay)
        assert list(diver_arm.check_sonar_on(item(SONAR), base, "msp")) == []

    def test_an_override_that_breaks_it(self) -> None:
        """An override without the battery slot or the Body is named."""
        base = stand_ins()["handheldsonar"]
        base.remove(base.find("ItemContainer"))
        base.remove(base.find("Body"))
        problems = list(diver_arm.check_sonar_on(item(SONAR), base, "msp"))
        assert has(problems, "accepts mobilebattery")
        assert has(problems, "want one Body, found 0")


@unittest.skipUnless((GAME_DIR / "Content").is_dir(), "Barotrauma is not installed")
class InstalledGameTest(unittest.TestCase):
    """The real arm against the installed game and DLC."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.index = check_xml.build_game_index(GAME_DIR)

    def defined(self) -> dict[str, tuple[str, ET.Element, bool]]:
        """Return the package's items as check_items collects them."""
        out = {}
        files = (("Items/diverarm.xml", DIVER), ("Items/medicarm.xml", MEDIC))
        for name, items in files:
            for identifier, element in items.items():
                out[identifier] = (name, copy.deepcopy(element), False)
        return out

    def run_part(self, defined: dict[str, tuple[str, ET.Element, bool]]) -> list[str]:
        """Run the Diver's Arm part as check_xml does."""
        part = diver_arm.check_part(defined, GAME_DIR, PACKAGE, self.index, TEXT_KEYS)
        return list(part)

    def test_clean_and_the_drift_checks_bite(self) -> None:
        """Clean; a drifted gun or look is named against the installed files."""
        assert self.run_part(self.defined()) == []
        defined = self.defined()
        defined[GUN][1].find("Holdable").set("aimpos", "70,-20")
        defined[diver_arm.ARM_ID][1].find("Wearable/Sprite").set("scale", "1.0")
        problems = self.run_part(defined)
        assert has(problems, "<Holdable> differs from prostheticharpoongun_harpoongun")
        assert has(problems, "Wearable[0] forearm sprite differs")

    def test_wrong_variant_base(self) -> None:
        """A tool on the wrong vanilla item is named."""
        defined = self.defined()
        defined[KNIFE][1].set("variantof", "armblade_blade")
        assert has(self.run_part(defined), "diverarm_knife: variantof is armblade_")

    def test_only_diver_arm(self) -> None:
        """``--only diver-arm`` passes a package of the Diver's Arm alone, and bites."""
        with tempfile.TemporaryDirectory() as tmp:
            mod = Path(tmp) / "DiverArm"
            (mod / "Items").mkdir(parents=True)
            (mod / "Texts").mkdir()
            shutil.copy(PACKAGE / "Items" / "diverarm.xml", mod / "Items")
            # The shared flashlight, the arm's last tool, comes with it.
            shutil.copy(PACKAGE / "Items" / "armlight.xml", mod / "Items")
            shutil.copy(PACKAGE / "Texts" / "English.xml", mod / "Texts")
            (mod / "filelist.xml").write_text(
                '<contentpackage name="Diver Arm">'
                '<Item file="%ModDir%/Items/diverarm.xml"/>'
                '<Item file="%ModDir%/Items/armlight.xml"/>'
                '<Text file="%ModDir%/Texts/English.xml"/></contentpackage>',
                encoding="utf-8",
            )
            args = [str(mod), "--game-dir", str(GAME_DIR), "--only", "diver-arm"]
            with contextlib.redirect_stdout(io.StringIO()):
                assert check_xml.main(args) == 0
            arm = mod / "Items" / "diverarm.xml"
            text = arm.read_text(encoding="utf-8")
            forced = '<SwappableProsthetic ForceMode="1">'
            arm.write_text(
                text.replace("<SwappableProsthetic>", forced), encoding="utf-8"
            )
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                assert check_xml.main(args) == 1
            assert 'ForceMode="1" locks the arm in one mode' in out.getvalue()


@unittest.skipUnless(
    MSP_DIR and (Path(MSP_DIR) / "MiningSonarPlus").is_dir(),
    "MINING_SONAR_PLUS_DIR not set",
)
class MiningSonarPlusTest(unittest.TestCase):
    """The arm's sonar on Mining Sonar Plus's own handheldsonar overrides."""

    def test_both_packages(self) -> None:
        """Merged onto each package's override, the sonar passes the tool rules."""
        for package in ("MiningSonarPlus", "MiningSonarPlusLook"):
            path = Path(MSP_DIR) / package / "Items" / "Tools" / "tools.xml"
            root = engine.parse_xml(path)
            bases = [
                element for element, overriding in engine.loaded_prefabs(root)
                if overriding and element.get("identifier") == "handheldsonar"
            ]
            assert len(bases) == 1, package
            sonar = item(SONAR)
            problems = list(diver_arm.check_sonar_on(sonar, bases[0], package))
            assert problems == [], problems


if __name__ == "__main__":
    unittest.main()
