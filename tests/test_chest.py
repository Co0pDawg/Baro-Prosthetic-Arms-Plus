"""Tests for tests/checks/chest.py (the three chest implants) on the real item file.

Run from the repo root with ``python -m unittest discover -s tests -p "test_*.py"``
(or pytest, or ``python tests/test_chest.py``). Most tests run the checks on the real
``Items/chest.xml`` against stand-ins for the originals it is made from (vanilla body
armor and safety harness, the DLC's Descendant body armor as the variant it is, their
read parts copied from the installed files) and for the alloy and fabricators, then
break one rule on a copy, or change a stand-in as a game update would, and expect that
rule's message. The last classes read the real texts and filelist, and run against the
installed game (skipped when it is not installed).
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
from checks import chest, engine  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
PACKAGE = REPO / "ProstheticsPlus"
GAME_DIR = Path(os.environ.get("BAROTRAUMA_DIR", check_xml.DEFAULT_GAME_DIR))
ARMOR, DESCENDANT, HARNESS = chest.REQUIRED_IDS
WORKSHOP_ID = "3853019943"

# The originals (securityofficer_gear.xml:221-251, DLC DescendantSecurityOfficerGear.xml:71-99,
# mechanic_talent_items.xml:123-160; loot entries, store prices and comments left out).
BODYARMOR = """<Item name="" identifier="bodyarmor" category="Equipment" tags="smallitem,clothing,armor" scale="0.35" cargocontaineridentifier="metalcrate" description="" impactsoundtag="impact_soft">
  <Price baseprice="480"><Price storeidentifier="merchantmilitary" multiplier="0.9" minavailable="3" /></Price>
  <Deconstruct time="40"><Item identifier="ballisticfiber" amount="2" /></Deconstruct>
  <Fabricate suitablefabricators="fabricator" requiredtime="30">
    <RequiredSkill identifier="weapons" level="40" />
    <RequiredItem identifier="ballisticfiber" amount="3" />
  </Fabricate>
  <InventoryIcon texture="Content/Items/InventoryIconAtlas.png" sourcerect="960,256,64,64" origin="0.5,0.5" />
  <Sprite name="Security Vest Item" texture="Content/Items/Jobgear/Mechanic/safetyharness.png" sourcerect="4,32,126,183" depth="0.6" origin="0.5,0.35" />
  <Body width="85" height="90" density="25" />
  <Wearable slots="Any,OuterClothes" msg="ItemMsgPickUpSelect">
    <damagemodifier afflictiontypes="burn" armorsector="0.0,360.0" damagemultiplier="0.9" />
    <damagemodifier afflictionidentifiers="blunttrauma,lacerations,gunshotwound" armorsector="0.0,360.0" damagemultiplier="0.3" damagesound="LimbArmor" deflectprojectiles="true" />
    <damagemodifier afflictionidentifiers="bitewounds,explosiondamage" armorsector="0.0,360.0" damagemultiplier="0.5" damagesound="LimbArmor" deflectprojectiles="true" />
    <damagemodifier afflictiontypes="bleeding" armorsector="0.0,360.0" damagemultiplier="0.2" damagesound="LimbArmor" deflectprojectiles="true" />
    <sprite name="Security Vest Wearable" texture="Content/Items/Jobgear/Mechanic/safetyharness.png" limb="Torso" hidelimb="false" inheritscale="true" scale="0.65" inheritorigin="false" origin="0.5,0.5" inheritsourcerect="false" sourcerect="4,32,126,183" />
  </Wearable>
</Item>"""
DESCENDANTARMOR = """<Item name="" identifier="bodyarmordescendant" variantof="bodyarmor" subcategory="descendants">
  <Price baseprice="500" requiredfaction="descendants">
    <Clear />
    <Price storeidentifier="merchantarmorydescendants" multiplier="0.9" minavailable="3" />
  </Price>
  <Deconstruct time="40"><Item identifier="ballisticfiber" amount="2" /></Deconstruct>
  <Fabricate suitablefabricators="descendantfabricator" requiredtime="30">
    <RequiredSkill identifier="weapons" level="40" />
    <RequiredItem identifier="ballisticfiber" amount="3" />
  </Fabricate>
  <InventoryIcon texture="%ModDir%/Content/Items/Jobgear/Security/SecurityGears.png" sourcerect="128,0,128,128" origin="0.5,0.5" />
  <Sprite name="Security Vest Item" texture="%ModDir%/Content/Items/Jobgear/Security/SecurityGears.png" sourcerect="4,20,126,173" depth="0.6" origin="0.5,0.5" />
  <Body width="85" height="90" density="25" />
  <Wearable slots="Any,OuterClothes" msg="ItemMsgPickUpSelect">
    <damagemodifier afflictiontypes="burn" armorsector="0.0,360.0" damagemultiplier="0.9" />
    <damagemodifier afflictionidentifiers="blunttrauma,lacerations,gunshotwound" armorsector="0.0,360.0" damagemultiplier="0.3" damagesound="LimbArmor" deflectprojectiles="true" />
    <damagemodifier afflictionidentifiers="bitewounds,explosiondamage" armorsector="0.0,360.0" damagemultiplier="0.5" damagesound="LimbArmor" deflectprojectiles="true" />
    <damagemodifier afflictiontypes="bleeding" armorsector="0.0,360.0" damagemultiplier="0.2" damagesound="LimbArmor" deflectprojectiles="true" />
    <sprite name="Descendant Armor Wearable" texture="%ModDir%/Content/Items/Jobgear/Security/SecurityGears.png" limb="Torso" hidelimb="false" inheritscale="true" scale="0.65" inheritorigin="false" origin="0.5,0.55" inheritsourcerect="false" sourcerect="4,20,126,173" />
  </Wearable>
</Item>"""
SAFETYHARNESS = """<Item name="" identifier="safetyharness" category="Equipment" tags="smallitem,clothing" scale="0.35" cargocontaineridentifier="metalcrate" allowasextracargo="true" description="" impactsoundtag="impact_soft">
  <Price baseprice="120" sold="false"><Price storeidentifier="merchantoutpost" multiplier="1.2" /></Price>
  <Deconstruct time="20"><Item identifier="rubber" /><Item identifier="steel" /><Item identifier="organicfiber" /></Deconstruct>
  <Fabricate suitablefabricators="fabricator" requiredtime="30" requiresrecipe="true">
    <RequiredSkill identifier="mechanical" level="25" />
    <RequiredItem identifier="rubber" amount="2" />
    <RequiredItem identifier="steel" />
    <RequiredItem identifier="organicfiber" amount="2" />
  </Fabricate>
  <InventoryIcon texture="Content/Items/JobGear/TalentGear.png" sourcerect="198,132,67,57" origin="0.5,0.5" />
  <Sprite texture="Content/Items/JobGear/TalentGear.png" sourcerect="58,326,143,40" depth="0.6" origin="0.5,0.5" />
  <Body width="120" height="35" density="15" />
  <Wearable slots="Any,OuterClothes" msg="ItemMsgPickUpSelect">
    <damagemodifier afflictionidentifiers="lacerations" armorsector="0.0,360.0" damagemultiplier="0.1" />
    <damagemodifier afflictiontypes="burn" armorsector="0.0,360.0" damagemultiplier="0.1" />
    <damagemodifier afflictiontypes="stun" armorsector="0.0,360.0" damagemultiplier="0.25" />
    <sprite name="safetyharness Torso" texture="safetyharness.png" limb="Torso" hidelimb="false" inherittexturescale="true" hideotherwearables="false" origin="0.45,0.5" inheritsourcerect="false" SourceRect="160,0,112,192" />
    <sprite name="safetyharness Right Hand" texture="safetyharness.png" limb="RightHand" hidelimb="true" inherittexturescale="true" hideotherwearables="true" inheritorigin="true" inheritsourcerect="true" />
    <sprite name="safetyharness Left Hand" texture="safetyharness.png" limb="LeftHand" hidelimb="true" inherittexturescale="true" hideotherwearables="true" inheritorigin="true" inheritsourcerect="true" />
    <sprite name="safetyharness Right Lower Arm" texture="safetyharness.png" limb="RightArm" hidelimb="true" inherittexturescale="true" hideotherwearables="true" inheritorigin="true" inheritsourcerect="true" />
    <sprite name="safetyharness Left Lower Arm" texture="safetyharness.png" limb="LeftArm" hidelimb="true" inherittexturescale="true" hideotherwearables="true" inheritorigin="true" inheritsourcerect="true" />
    <sprite name="safetyharness Right Upper Arm" texture="safetyharness.png" limb="RightForearm" hidelimb="true" inherittexturescale="true" hideotherwearables="true" inheritorigin="true" inheritsourcerect="true" />
    <sprite name="safetyharness Left Upper Arm" texture="safetyharness.png" limb="LeftForearm" hidelimb="true" inherittexturescale="true" hideotherwearables="true" inheritorigin="true" inheritsourcerect="true" />
    <StatValue stattype="FlowResistance" value="0.9" />
  </Wearable>
</Item>"""
# The items the prices and deconstruct outputs name, with their installed base prices.
PRICED = {"titaniumaluminiumalloy": 150, "ballisticfiber": 40}
FABRICATORS = ("fabricator", "descendantfabricator")


def stand_ins() -> dict[str, ET.Element]:
    """Return the stand-in game items by identifier."""
    items = {
        (element.get("identifier") or ""): element
        for element in (
            ET.fromstring(text) for text in (BODYARMOR, DESCENDANTARMOR, SAFETYHARNESS)
        )
    }
    for identifier, price in PRICED.items():
        items[identifier] = ET.fromstring(
            f'<Item identifier="{identifier}"><Price baseprice="{price}"/></Item>'
        )
    for identifier in FABRICATORS:
        items[identifier] = ET.Element("Item", identifier=identifier)
    return items


ROOT = engine.parse_xml(PACKAGE / "Items" / "chest.xml")
IMPLANTS = {(i.get("identifier") or ""): i for i, _ in engine.loaded_prefabs(ROOT)}


def problems_of(
    identifier: str,
    change: Callable[[ET.Element], object] = lambda _: None,
    game: Callable[[dict[str, ET.Element]], object] = lambda _: None,
) -> list[str]:
    """Return the problems of a copy of an implant after ``change``.

    Args:
        identifier: One of ``chest.REQUIRED_IDS``.
        change: Breaks the copy of the item.
        game: Changes the stand-in game items, as a game update would.
    """
    element = copy.deepcopy(IMPLANTS[identifier])
    change(element)
    items = stand_ins()
    game(items)
    index = engine.GameIndex(items=items)
    return list(chest.check_implant(element, identifier, index, identifier))


def has(problems: list[str], text: str) -> bool:
    """Tell whether one of the problems contains the text."""
    return any(text in problem for problem in problems)


def modifier(element: ET.Element, number: int) -> ET.Element:
    """Return the implant's damage modifier ``number`` (1-based)."""
    return element.findall("Wearable/damagemodifier")[number - 1]


class CleanTest(unittest.TestCase):
    """The real item file passes every check against the stand-ins."""

    def test_all_three_are_clean(self) -> None:
        """Each implant passes its checks."""
        for identifier in chest.REQUIRED_IDS:
            with self.subTest(identifier=identifier):
                assert problems_of(identifier) == []

    def test_written_as_new_items(self) -> None:
        """Three items, none an <Override> or a variant."""
        assert [o for _, o in engine.loaded_prefabs(ROOT)] == [False, False, False]
        assert sorted(IMPLANTS) == sorted(chest.REQUIRED_IDS)


class ProtectionTest(unittest.TestCase):
    """Two thirds of the original's protection, computed from the original."""

    def test_the_built_values(self) -> None:
        """The table as built: 0.9 -> 0.93, 0.3 -> 0.53, 0.5 -> 0.67, 0.2 -> 0.47 ..."""
        for identifier in (ARMOR, DESCENDANT):
            got = [m.get("damagemultiplier") for m in IMPLANTS[identifier].iter("damagemodifier")]
            assert got == ["0.93", "0.53", "0.67", "0.47"], (identifier, got)
        got = [m.get("damagemultiplier") for m in IMPLANTS[HARNESS].iter("damagemodifier")]
        assert got == ["0.40", "0.40", "0.50"], got
        assert IMPLANTS[HARNESS].find("Wearable/StatValue").get("value") == "0.60"
        assert chest.shared("damagemultiplier", "0.25") == 0.5
        assert chest.shared("value", "0.9") == 0.6

    def test_a_multiplier_off_the_formula(self) -> None:
        """A changed multiplier names the original's value at two thirds."""
        problems = problems_of(ARMOR, lambda e: modifier(e, 2).set("damagemultiplier", "0.3"))
        assert has(problems, "<damagemodifier> 2 damagemultiplier is 0.3, want 0.53")
        problems = problems_of(HARNESS, lambda e: modifier(e, 3).set("damagemultiplier", "0.25"))
        assert has(problems, "<damagemodifier> 3 damagemultiplier is 0.25, want 0.5")

    def test_the_stat_value_is_scaled(self) -> None:
        """The flow resistance is v * 2/3, not the multiplier formula."""
        problems = problems_of(
            HARNESS, lambda e: e.find("Wearable/StatValue").set("value", "0.93")
        )
        assert has(problems, "<statvalue> 1 value is 0.93, want 0.6")

    def test_a_game_update_moves_the_value(self) -> None:
        """A changed original multiplier or stat is named against the implant."""
        def weaker(items: dict[str, ET.Element]) -> None:
            items["bodyarmor"].findall("Wearable/damagemodifier")[3].set("damagemultiplier", "0.4")

        assert has(problems_of(ARMOR, game=weaker), "damagemultiplier is 0.47, want 0.6")

        def descendant(items: dict[str, ET.Element]) -> None:
            items["bodyarmordescendant"].findall("Wearable/damagemodifier")[0].set(
                "damagemultiplier", "0.6"
            )

        assert has(problems_of(DESCENDANT, game=descendant), "is 0.93, want 0.73")

        def flow(items: dict[str, ET.Element]) -> None:
            items["safetyharness"].find("Wearable/StatValue").set("value", "0.75")

        assert has(problems_of(HARNESS, game=flow), "value is 0.60, want 0.5")

    def test_other_attributes_and_children_are_the_originals(self) -> None:
        """Afflictions, sector, sound and deflection kept; no modifier added or lost."""
        problems = problems_of(ARMOR, lambda e: modifier(e, 2).set("deflectprojectiles", "false"))
        assert has(problems, "<damagemodifier> 2 attributes")
        problems = problems_of(HARNESS, lambda e: modifier(e, 1).set("afflictionidentifiers", "burn"))
        assert has(problems, "<damagemodifier> 1 attributes")
        problems = problems_of(ARMOR, lambda e: e.find("Wearable").remove(modifier(e, 4)))
        assert has(problems, "3 <damagemodifier> vs bodyarmor's 4")

        def skilled(items: dict[str, ET.Element]) -> None:
            ET.SubElement(
                items["safetyharness"].find("Wearable"), "SkillModifier",
                skillidentifier="mechanical", skillvalue="5",
            )

        assert has(problems_of(HARNESS, game=skilled), "0 <skillmodifier> vs safetyharness's 1")


class SlotTest(unittest.TestCase):
    """The health interface slot only, worn, no limb replaced."""

    def test_slots(self) -> None:
        """Adding OuterClothes (it would never equip) or dropping the slot is named."""
        for slots in ("Any,OuterClothes,HealthInterface", "Any,OuterClothes"):
            with self.subTest(slots=slots):
                problems = problems_of(ARMOR, lambda e, s=slots: e.find("Wearable").set("slots", s))
                assert has(problems, "<Wearable> slots are"), problems

    def test_worn_only(self) -> None:
        """No Holdable, no prostheticslimbtypes, one Wearable."""
        holdable = ET.fromstring('<Holdable slots="Any,HealthInterface"/>')
        assert has(problems_of(ARMOR, lambda e: e.append(holdable)), "has a Holdable")
        problems = problems_of(
            ARMOR, lambda e: e.find("Wearable").set("prostheticslimbtypes", "Torso")
        )
        assert has(problems, "sets prostheticslimbtypes")
        problems = problems_of(ARMOR, lambda e: e.append(copy.deepcopy(e.find("Wearable"))))
        assert has(problems, "want one Wearable, found 2")


class LookTest(unittest.TestCase):
    """One small port with a faint glow; blank sprites elsewhere; nothing hidden."""

    def test_the_glow(self) -> None:
        """Range above 0 and under the cap, no shadows, only in the port."""
        light = "Wearable/sprite/LightComponent"
        problems = problems_of(ARMOR, lambda e: e.find(light).set("range", "100"))
        assert has(problems, "glow range 100, want above 0 and at most 16.0")
        problems = problems_of(ARMOR, lambda e: e.find(light).set("castshadows", "true"))
        assert has(problems, 'the glow needs castshadows="false"')

        def second(element: ET.Element) -> None:
            blank = element.findall("Wearable/sprite")[1]
            ET.SubElement(blank, "LightComponent", range="5", castshadows="false")

        assert has(problems_of(HARNESS, second), "want one LightComponent, in the port sprite")

    def test_the_port(self) -> None:
        """One torso port at PORT_RECT, inheriting scale and depth."""
        problems = problems_of(
            ARMOR, lambda e: e.find("Wearable/sprite").set("sourcerect", "4,32,126,183")
        )
        assert has(problems, "is neither the port nor blank")
        assert has(problems, "want one port sprite")
        problems = problems_of(ARMOR, lambda e: e.find("Wearable/sprite").set("inheritscale", "false"))
        assert has(problems, "must inherit the torso's scale and depth")
        problems = problems_of(ARMOR, lambda e: e.find("Wearable/sprite").set("depth", "0.0001"))
        assert has(problems, "the port's depth is 0.0001, want 0.001")

    def test_hides_nothing(self) -> None:
        """No sprite hides a limb or other wearables."""
        for name in ("hidelimb", "hideotherwearables"):
            problems = problems_of(
                HARNESS, lambda e, n=name: e.findall("Wearable/sprite")[2].set(n, "true")
            )
            assert has(problems, "hides a limb or other wearables"), name

    def test_covers_the_originals_limbs(self) -> None:
        """Dropping a blank arm sprite loses that limb's protection, and is named."""
        def one_less(element: ET.Element) -> None:
            wearable = element.find("Wearable")
            wearable.remove(wearable.findall("sprite")[-1])

        assert has(problems_of(HARNESS, one_less), "not every limb the original covers")

    def test_no_ai_target_or_provocative_tag(self) -> None:
        """The glow must not draw monsters."""
        problems = problems_of(ARMOR, lambda e: ET.SubElement(e, "AiTarget", sightrange="3000"))
        assert has(problems, "has an AiTarget")
        problems = problems_of(ARMOR, lambda e: e.set("Tags", "smallitem,prosthetic,provocative"))
        assert has(problems, "tags are ['smallitem', 'prosthetic', 'provocative']")


class RecipeTest(unittest.TestCase):
    """The original plus two alloy, at the original's fabricator; back to the original."""

    def test_recipe(self) -> None:
        """Fabricator, time, skill, ingredients and no requiresrecipe."""
        problems = problems_of(
            DESCENDANT, lambda e: e.find("Fabricate").set("suitablefabricators", "fabricator")
        )
        assert has(problems, "want ['descendantfabricator']")
        problems = problems_of(HARNESS, lambda e: e.find("Fabricate").set("requiresrecipe", "true"))
        assert has(problems, "requiresrecipe is true")
        problems = problems_of(
            HARNESS, lambda e: e.find("Fabricate/RequiredSkill").set("level", "25")
        )
        assert has(problems, "RequiredSkills are [('mechanical', 25.0)], want [('mechanical', 50.0)]")
        problems = problems_of(
            ARMOR, lambda e: e.find("Fabricate/RequiredItem[2]").set("amount", "1")
        )
        assert has(problems, "want [('bodyarmor', 1), ('titaniumaluminiumalloy', 2)]")

        def slower(items: dict[str, ET.Element]) -> None:
            items["bodyarmor"].find("Fabricate").set("requiredtime", "40")

        assert has(problems_of(ARMOR, game=slower), "requiredtime is 30.0, want 40.0")

    def test_deconstruct(self) -> None:
        """One original back, at the original's time."""
        problems = problems_of(
            ARMOR, lambda e: e.find("Deconstruct/Item").set("identifier", "ballisticfiber")
        )
        assert has(problems, "want one Deconstruct giving [('bodyarmor', 1)]")
        problems = problems_of(HARNESS, lambda e: e.find("Deconstruct").set("time", "40"))
        assert has(problems, "Deconstruct time is [40.0], want safetyharness's [20.0]")

    def test_price_store_and_loot(self) -> None:
        """Original plus alloy, sold nowhere, not loot."""
        problems = problems_of(ARMOR, lambda e: e.find("Price").set("baseprice", "480"))
        assert has(problems, "want one Price with baseprice 780")

        def dearer(items: dict[str, ET.Element]) -> None:
            items["titaniumaluminiumalloy"].find("Price").set("baseprice", "200")

        assert has(problems_of(HARNESS, game=dearer), "baseprice 520")
        problems = problems_of(DESCENDANT, lambda e: e.find("Price").set("baseprice", "780"))
        assert has(problems, "want one Price with baseprice 800")
        problems = problems_of(ARMOR, lambda e: e.find("Price").attrib.pop("sold"))
        assert has(problems, 'its Price needs sold="false"')

        def stocked(element: ET.Element) -> None:
            ET.SubElement(element.find("Price"), "Price", storeidentifier="merchantcity")

        assert has(problems_of(ARMOR, stocked), "has a store Price entry")

        def looted(element: ET.Element) -> None:
            ET.SubElement(element, "PreferredContainer", primary="secarmcab", amount="1")

        assert has(problems_of(ARMOR, looted), "so it spawns as loot")


class RootTest(unittest.TestCase):
    """Icon, root attributes and tint."""

    def test_icon_is_the_originals(self) -> None:
        """The original's InventoryIcon, the DLC's path written in full."""
        problems = problems_of(
            DESCENDANT, lambda e: e.find("InventoryIcon").set("sourcerect", "0,0,128,128")
        )
        assert has(problems, "<InventoryIcon> differs from bodyarmordescendant's")

    def test_root(self) -> None:
        """Category, crate and impact sound are the original's (a variant's, merged)."""
        problems = problems_of(DESCENDANT, lambda e: e.set("category", "Medical"))
        assert has(problems, "category is 'Medical', want the original's 'Equipment'")

        def crate(items: dict[str, ET.Element]) -> None:
            items["bodyarmor"].set("cargocontaineridentifier", "crate")

        assert has(problems_of(DESCENDANT, game=crate), "want the original's 'crate'")

    def test_tint(self) -> None:
        """Both colours set and equal, its own, no other item's in the package."""
        problems = problems_of(ARMOR, lambda e: e.set("SpriteColor", "255,255,255,255"))
        assert has(problems, "want both set, equal, not white and no other item's")

        def eyes_tint(element: ET.Element) -> None:
            for key in ("InventoryIconColor", "SpriteColor"):
                element.set(key, "175,230,190,255")

        assert has(problems_of(ARMOR, eyes_tint), "no other item's")

        def harness_tint(element: ET.Element) -> None:
            for key in ("InventoryIconColor", "SpriteColor"):
                element.set(key, chest.TINTS[HARNESS])

        assert has(problems_of(ARMOR, harness_tint), "no other item's")
        problems = problems_of(ARMOR, lambda e: e.set("variantof", "bodyarmor"))
        assert has(problems, "is a variant")

    def test_missing_original(self) -> None:
        """An original gone from the game is named."""
        def gone(items: dict[str, ET.Element]) -> None:
            del items["safetyharness"]

        assert problems_of(HARNESS, game=gone) == [
            f"{HARNESS}: the installed game has no safetyharness to compare with"
        ]


class PackageTest(unittest.TestCase):
    """The texts and the filelist of the real package."""

    def test_texts(self) -> None:
        """Each implant has a name and a description that states the slot rule and share."""
        texts = engine.parse_xml(PACKAGE / "Texts" / "English.xml")
        for identifier in chest.REQUIRED_IDS:
            with self.subTest(identifier=identifier):
                name = texts.find(f"entityname.{identifier}")
                description = texts.find(f"entitydescription.{identifier}")
                assert name is not None and (name.text or "").strip()
                text = (description.text or "") if description is not None else ""
                for phrase in ("health interface slot", "eye prosthetic", "gene splicer", "two thirds"):
                    assert phrase in text, (identifier, phrase)

    def test_filelist(self) -> None:
        """chest.xml is registered and the Workshop id is unchanged."""
        filelist = engine.parse_xml(PACKAGE / "filelist.xml")
        assert filelist.get("steamworkshopid") == WORKSHOP_ID
        files = [(e.tag, e.get("file")) for e in filelist]
        assert ("Item", "%ModDir%/Items/chest.xml") in files
        assert ("Item", "%ModDir%/Items/chest.xml") in check_xml.REGISTERED_FILES


@unittest.skipUnless((GAME_DIR / "Content").is_dir(), "Barotrauma is not installed")
class InstalledGameTest(unittest.TestCase):
    """The real implants against the installed game and DLC."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.index = check_xml.build_game_index(GAME_DIR)

    def test_clean(self) -> None:
        """All three pass against the installed originals (the descendant one merged)."""
        defined = {
            i: ("Items/chest.xml", copy.deepcopy(e), False) for i, e in IMPLANTS.items()
        }
        assert list(chest.check_part(defined, GAME_DIR, PACKAGE, self.index, set())) == []
        merged = chest.original("bodyarmordescendant", self.index)
        assert merged is not None and merged.get("category") == "Equipment"

    def test_only_chest(self) -> None:
        """``--only chest`` passes a package of the implants alone, and bites."""
        with tempfile.TemporaryDirectory() as tmp:
            mod = Path(tmp) / "Chest"
            (mod / "Items").mkdir(parents=True)
            (mod / "Texts").mkdir()
            shutil.copy(PACKAGE / "Items" / "chest.xml", mod / "Items")
            shutil.copy(PACKAGE / "Texts" / "English.xml", mod / "Texts")
            (mod / "filelist.xml").write_text(
                '<contentpackage name="Chest">'
                '<Item file="%ModDir%/Items/chest.xml"/>'
                '<Text file="%ModDir%/Texts/English.xml"/></contentpackage>',
                encoding="utf-8",
            )
            args = [str(mod), "--game-dir", str(GAME_DIR), "--only", "chest"]
            with contextlib.redirect_stdout(io.StringIO()):
                assert check_xml.main(args) == 0
            path = mod / "Items" / "chest.xml"
            text = path.read_text(encoding="utf-8")
            path.write_text(
                text.replace('damagemultiplier="0.53"', 'damagemultiplier="0.3"', 1),
                encoding="utf-8",
            )
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                assert check_xml.main(args) == 1
            assert "damagemultiplier is 0.3, want 0.53" in out.getvalue()


if __name__ == "__main__":
    unittest.main()
