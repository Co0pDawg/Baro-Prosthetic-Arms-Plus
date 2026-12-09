"""Tests for tests/checks/eyes.py (the two eye items) on the real item file.

Run from the repo root with ``python -m unittest discover -s tests -p "test_*.py"``
(or pytest, or ``python tests/test_eyes.py``). Most tests run the checks on the real
``Items/eyes.xml`` against stand-ins for the game items it copies (the DLC eyes and the
health scanner, their read parts copied from the installed files) and for the items its
recipes and prices name, then break one rule on a copy, or change a stand-in as a game
update would, and expect that rule's message. The last class runs against the installed
game and is skipped when it is not installed.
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
from checks import engine, eyes  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
PACKAGE = REPO / "ProstheticsPlus"
GAME_DIR = Path(os.environ.get("BAROTRAUMA_DIR", check_xml.DEFAULT_GAME_DIR))
DLC = "%ModDir%/Content"
LIGHT, MEDIC = eyes.THERMAL_LIGHT_ID, eyes.MEDIC_ID

# The DLC eyes (DLC Prosthetics.xml:155-231, loot entries and comments left out) and the
# vanilla health scanner (medic_gear.xml:3-31): the parts the checks read.
FLASHLIGHTEYES = f"""<Item name="" identifier="flashlighteyes" category="Equipment" Tags="smallitem,tool,provocative,prosthetic" cargocontaineridentifier="metalcrate" Scale="0.5" impactsoundtag="impact_soft">
  <Price baseprice="250" minavailable="0" maxavailable="2" requiredfaction="descendants">
    <Price storeidentifier="merchantmedicaldescendants"/>
  </Price>
  <Fabricate suitablefabricators="descendantfabricator" requiredtime="10" requiresrecipe="true">
    <RequiredSkill identifier="mechanical" level="25" />
    <RequiredItem identifier="aluminium" amount="2" />
    <RequiredItem tag="lightcomponent" />
  </Fabricate>
  <Deconstruct time="15">
    <Item identifier="aluminium" />
    <Item identifier="lightcomponent" />
  </Deconstruct>
  <InventoryIcon texture="{DLC}/UI/InventoryIconAtlas.png" sheetelementsize="64,64" sheetindex="5,0" />
  <Sprite name="Basic Flashlight Eye Prosthetic" texture="{DLC}/Items/Prosthetics/Prosthetics.png" sourcerect="480,32,26,17" depth="0.6" origin="0.5,0.5" scale="0.4"/>
  <Body width="48" height="15" density="15" />
  <Wearable limbtype="Head" slots="Any,HealthInterface" msg="ItemMsgPickUpSelect" displaycontainedstatus="true" AllowUseWhenWorn="true">
    <sprite name="Basic Flashlight Eye Prosthetic" texture="EyeAugments.png" limb="Head" hidelimb="false" inheritlimbdepth="true" inheritscale="true" ignorelimbscale="true" scale="0.5" hideotherwearables="false" sourcerect="0,0,128,128" origin="0.5,0.5">
      <LightComponent range="2.0" lightcolor="255,100,100,255" allowingameediting="false">
        <LightTexture texture="Content/Lights/light.png" origin="-0.8,0.5" size="1.0,1.0" />
        <IsActive targetcontaineditem="true" condition="gt 1.0" />
      </LightComponent>
    </sprite>
    <Sound file="Content/Sounds/Damage/Gore8.ogg" range="500" type="OnEquippedAsProsthetic" />
  </Wearable>
  <Holdable slots="Any,HealthInterface" holdpos="30,-50" aimpos="60,0" handle1="-20,0" msg="ItemMsgPickUpSelect">
    <StatusEffect type="OnSecondaryUse" targettype="This" Voltage="1.0" setvalue="true" />
    <LightComponent LightColor="255,100,100,255" directional="true" Flicker="0.02" range="800" powerconsumption="1" IsOn="true">
      <LightTexture texture="Content/Lights/lightcone.png" origin="0.008, 0.5" size="1.0,1.0" />
    </LightComponent>
    <LightComponent LightColor="255,100,100,255" directional="true" range="800" powerconsumption="1" IsOn="true" flicker="0.8" flickerspeed="1.0" pulsefrequency="0.1" pulseamount="0.5">
      <LightTexture texture="Content/Lights/light.png" origin="0.008, 0.5" size="1.0,1.0" />
    </LightComponent>
  </Holdable>
  <AiTarget sightrange="3000" />
</Item>"""
THERMALEYES = f"""<Item name="" identifier="thermaleyes" category="Equipment" Tags="smallitem,tool,provocative,prosthetic" cargocontaineridentifier="metalcrate" Scale="0.5" impactsoundtag="impact_soft">
  <Price baseprice="800" requiredfaction="descendants">
    <Price storeidentifier="merchantarmorydescendants" minavailable="2"/>
  </Price>
  <Deconstruct time="20">
    <Item identifier="copper" />
    <Item identifier="plastic" amount="2" />
    <Item identifier="fulgurium" />
  </Deconstruct>
  <InventoryIcon texture="{DLC}/UI/InventoryIconAtlas.png" sheetelementsize="64,64" sheetindex="4,0" />
  <Sprite name="Thermal Vision Eye Prosthetic" texture="{DLC}/Items/Prosthetics/Prosthetics.png" sourcerect="452,31,28,18" depth="0.6" origin="0.5,0.5" scale="0.4"/>
  <Body width="48" height="15" density="15" />
  <Wearable limbtype="Head" slots="Any,HealthInterface" msg="ItemMsgPickUpSelect" displaycontainedstatus="true">
    <sprite name="Thermal Vision Eye Prosthetic" texture="EyeAugments.png" limb="Head" hidelimb="false" inheritlimbdepth="true" inheritscale="true" ignorelimbscale="true" scale="0.5" hideotherwearables="false" sourcerect="0,0,128,128" origin="0.5,0.5">
      <LightComponent range="2.0" lightcolor="250,0,0,200" allowingameediting="false">
        <LightTexture texture="Content/Lights/light.png" origin="-0.8,0.5" size="1.0,1.0" />
      </LightComponent>
    </sprite>
    <Sound file="Content/Sounds/Damage/Gore8.ogg" range="500" type="OnEquippedAsProsthetic" />
  </Wearable>
  <StatusHUD drawhudwhenequipped="true" overlaycolor="176,0,0,120" range="3000" thermalgoggles="true" showdeadcharacters="false" showtexts="false" />
</Item>"""
HEALTHSCANNER = """<Item name="" identifier="healthscanner" scale="0.5">
  <Price baseprice="150" minavailable="1"><Price storeidentifier="merchantmedical"/></Price>
  <Wearable limbtype="Head" slots="Any,Head"/>
  <StatusHUD drawhudwhenequipped="true" />
</Item>"""
# The items the recipes and deconstruct outputs name, with their installed base prices.
PRICED = {
    "aluminium": 42, "lightcomponent": 110, "copper": 22, "plastic": 45,
    "fulgurium": 200, "fpgacircuit": 80,
}
FABRICATORS = ("fabricator", "descendantfabricator", "medicalfabricator")


def stand_ins() -> dict[str, ET.Element]:
    """Return the stand-in game items by identifier."""
    items = {
        (element.get("identifier") or ""): element
        for element in (
            ET.fromstring(text) for text in (FLASHLIGHTEYES, THERMALEYES, HEALTHSCANNER)
        )
    }
    for identifier, price in PRICED.items():
        items[identifier] = ET.fromstring(
            f'<Item identifier="{identifier}"><Price baseprice="{price}"/></Item>'
        )
    for identifier in FABRICATORS:
        items[identifier] = ET.Element("Item", identifier=identifier)
    return items


def mod_items() -> dict[str, ET.Element]:
    """Return the items of the package's eyes.xml by identifier."""
    root = engine.parse_xml(PACKAGE / "Items" / "eyes.xml")
    return {(i.get("identifier") or ""): i for i, _ in engine.loaded_prefabs(root)}


EYES = mod_items()


def item(identifier: str) -> ET.Element:
    """Return a fresh copy of one of the eye items."""
    return copy.deepcopy(EYES[identifier])


def problems_of(
    identifier: str,
    change: Callable[[ET.Element], object] = lambda _: None,
    game: Callable[[dict[str, ET.Element]], object] = lambda _: None,
) -> list[str]:
    """Return the problems of a copy of an eye item after ``change``.

    Args:
        identifier: ``thermallighteyes`` or ``medicscannereyes``.
        change: Breaks the copy of the item.
        game: Changes the stand-in game items, as a game update would.
    """
    element = item(identifier)
    change(element)
    items = stand_ins()
    game(items)
    index = engine.GameIndex(items=items)
    check = eyes.check_thermal_light if identifier == LIGHT else eyes.check_medic
    return list(check(element, index, identifier))


def has(problems: list[str], text: str) -> bool:
    """Tell whether one of the problems contains the text."""
    return any(text in problem for problem in problems)


class CleanTest(unittest.TestCase):
    """The real item file passes every check against the stand-ins."""

    def test_both_eyes_are_clean(self) -> None:
        """Each eye item passes its checks."""
        assert problems_of(LIGHT) == []
        assert problems_of(MEDIC) == []

    def test_written_as_new_items(self) -> None:
        """No eye is an <Override> or a variant."""
        root = engine.parse_xml(PACKAGE / "Items" / "eyes.xml")
        assert [o for _, o in engine.loaded_prefabs(root)] == [False, False]


class ThermalLightTest(unittest.TestCase):
    """Each Ocular Thermal Illuminators rule names its break."""

    def test_copied_parts(self) -> None:
        """The flashlight eyes' parts and the thermal eyes' HUD are copied unchanged."""
        problems = problems_of(
            LIGHT, lambda e: e.find("Holdable/LightComponent").set("range", "600")
        )
        assert has(problems, "<Holdable> differs from flashlighteyes'")
        problems = problems_of(
            LIGHT, lambda e: e.find("Holdable").remove(e.find("Holdable/StatusEffect"))
        )
        assert has(problems, "<Holdable> differs from flashlighteyes'")
        problems = problems_of(
            LIGHT, lambda e: e.find("Wearable/sprite").set("sourcerect", "0,0,64,64")
        )
        assert has(problems, "<Wearable> differs from flashlighteyes'")
        problems = problems_of(
            LIGHT, lambda e: e.find("StatusHUD").set("thermalgoggles", "false")
        )
        assert has(problems, "<StatusHUD> differs from thermaleyes'")
        problems = problems_of(LIGHT, lambda e: e.remove(e.find("AiTarget")))
        assert has(problems, "<AiTarget> count 0 vs flashlighteyes's 1")
        problems = problems_of(LIGHT, lambda e: e.find("Sprite").set("scale", "0.5"))
        assert has(problems, "<Sprite> differs from flashlighteyes'")

    def test_a_dlc_update_fails_the_copy(self) -> None:
        """A changed installed eye is named against the copy."""
        def lights(items: dict[str, ET.Element]) -> None:
            items["flashlighteyes"].find("Holdable/LightComponent").set("range", "900")

        assert has(problems_of(LIGHT, game=lights), "<Holdable> differs from flashl")

        def hud(items: dict[str, ET.Element]) -> None:
            items["thermaleyes"].find("StatusHUD").set("range", "2500")

        assert has(problems_of(LIGHT, game=hud), "<StatusHUD> differs from thermaleyes")

    def test_dlc_bare_texture_name_is_the_dlc_folder(self) -> None:
        """The DLC's bare EyeAugments.png compares equal to the mod's full DLC path."""
        sprite = ET.fromstring('<sprite texture="EyeAugments.png"/>')
        mine = ET.fromstring(
            '<sprite texture="%ModDir:Home &amp; Harbor Expansion%/Content/Items/'
            'Prosthetics/EyeAugments.png"/>'
        )
        assert eyes.comparable(sprite).get("texture") == eyes.comparable(mine).get(
            "texture"
        )

    def test_use_when_worn_and_slots(self) -> None:
        """The beam is used worn, and both components take only the eye slot."""
        problems = problems_of(
            LIGHT, lambda e: e.find("Wearable").attrib.pop("AllowUseWhenWorn")
        )
        assert has(problems, 'needs AllowUseWhenWorn="true"')
        problems = problems_of(
            LIGHT, lambda e: e.find("Holdable").set("slots", "Any,HealthInterface,Head")
        )
        assert has(problems, "<Holdable> slots are ['any', 'healthinterface', 'head']")

    def test_price(self) -> None:
        """The two eyes' base prices summed, sold nowhere."""
        problems = problems_of(LIGHT, lambda e: e.find("Price").set("baseprice", "1000"))
        assert has(problems, "want one Price with baseprice 1050")

        def dearer(items: dict[str, ET.Element]) -> None:
            items["thermaleyes"].find("Price").set("baseprice", "900")

        assert has(problems_of(LIGHT, game=dearer), "baseprice 1150")

        def stocked(element: ET.Element) -> None:
            ET.SubElement(element.find("Price"), "Price", storeidentifier="merchantcity")

        assert has(problems_of(LIGHT, stocked), "has a store Price entry")
        problems = problems_of(LIGHT, lambda e: e.find("Price").attrib.pop("sold"))
        assert has(problems, 'its Price needs sold="false"')

    def test_recipe(self) -> None:
        """The flashlight eyes' fabricator, time and skill; both eyes; no unlock."""
        problems = problems_of(
            LIGHT, lambda e: e.find("Fabricate").set("suitablefabricators", "fabricator")
        )
        assert has(problems, "want ['descendantfabricator']")
        problems = problems_of(
            LIGHT, lambda e: e.find("Fabricate").set("requiresrecipe", "true")
        )
        assert has(problems, "requiresrecipe is true")
        problems = problems_of(
            LIGHT, lambda e: e.find("Fabricate").set("requiredtime", "15")
        )
        assert has(problems, "requiredtime is 15.0, want 10.0")
        problems = problems_of(
            LIGHT, lambda e: e.find("Fabricate/RequiredSkill").set("level", "20")
        )
        assert has(problems, "RequiredSkills are [('mechanical', 20.0)]")
        problems = problems_of(
            LIGHT,
            lambda e: e.find("Fabricate/RequiredItem[2]").set("identifier", "flashlighteyes"),
        )
        assert has(problems, "Fabricate takes [('flashlighteyes', 1), ('flashlighteyes', 1)]")

        def by_tag(element: ET.Element) -> None:
            first = element.find("Fabricate/RequiredItem")
            del first.attrib["identifier"]
            first.set("tag", "prosthetic")

        assert has(problems_of(LIGHT, by_tag), "not named by identifier alone")

        def slower(items: dict[str, ET.Element]) -> None:
            items["flashlighteyes"].find("Fabricate").set("requiredtime", "12")

        assert has(problems_of(LIGHT, game=slower), "requiredtime is 10.0, want 12.0")

        def gone(items: dict[str, ET.Element]) -> None:
            del items["descendantfabricator"]

        problems = problems_of(LIGHT, game=gone)
        assert has(problems, "fabricator descendantfabricator is not an item")

    def test_deconstruct(self) -> None:
        """The two eyes' outputs together, worth no more than went in."""
        problems = problems_of(
            LIGHT, lambda e: e.find("Deconstruct").remove(e.find("Deconstruct/Item"))
        )
        assert has(problems, "Deconstruct gives [[('lightcomponent', 1)")

        def more(items: dict[str, ET.Element]) -> None:
            ET.SubElement(items["thermaleyes"].find("Deconstruct"), "Item", identifier="tin")

        want = (
            "giving [('aluminium', 1), ('lightcomponent', 1), ('copper', 1), "
            "('plastic', 2), ('fulgurium', 1), ('tin', 1)]"
        )
        assert has(problems_of(LIGHT, game=more), want)

        def precious(items: dict[str, ET.Element]) -> None:
            items["fulgurium"].find("Price").set("baseprice", "2000")

        problems = problems_of(LIGHT, game=precious)
        assert has(problems, "deconstructing gives 2264 worth, more than the 1050 put in")
        assert has(problems, "more than 90% of its price 1050")

    def test_root_attributes(self) -> None:
        """Tags, scale, category, crate and impact sound are the flashlight eyes'."""
        for name, value, want in (
            ("Tags", "smallitem,tool,provocative", "tags is 'smallitem,tool,provocative'"),
            ("Scale", "3", "scale is '3', want '0.5' (flashlighteyes)"),
            ("category", "Medical", "category is 'Medical', want 'Equipment'"),
            ("cargocontaineridentifier", "crate", "cargocontaineridentifier is 'crate'"),
            ("impactsoundtag", "impact_metal_light", "impactsoundtag is 'impact_metal"),
        ):
            with self.subTest(name=name):
                problems = problems_of(LIGHT, lambda e, n=name, v=value: e.set(n, v))
                assert has(problems, want), problems
        problems = problems_of(LIGHT, lambda e: e.attrib.pop("Tags"))
        assert has(problems, "tags is None, want 'smallitem,tool,provocative,prosthetic'")
        assert problems_of(LIGHT, lambda e: e.set("Scale", "0.50")) == []

        def bigger(items: dict[str, ET.Element]) -> None:
            items["flashlighteyes"].set("Scale", "0.6")

        assert has(problems_of(LIGHT, game=bigger), "want '0.6' (flashlighteyes)")

    def test_deconstruct_time(self) -> None:
        """The thermal eyes' deconstruct time, 20 s."""
        problems = problems_of(LIGHT, lambda e: e.find("Deconstruct").set("time", "1"))
        assert has(problems, "Deconstruct time is [1.0], want thermaleyes's [20.0]")

        def slower(items: dict[str, ET.Element]) -> None:
            items["thermaleyes"].find("Deconstruct").set("time", "25")

        problems = problems_of(LIGHT, game=slower)
        assert has(problems, "Deconstruct time is [20.0], want thermaleyes's [25.0]")

    def test_loot_tint_and_variant(self) -> None:
        """Not loot, tinted its own colour, a full item."""
        for name in eyes.LOOT_ATTRIBUTES:
            problems = problems_of(
                LIGHT, lambda e, n=name: e.find("PreferredContainer").set(n, "1")
            )
            assert has(problems, f"a PreferredContainer sets ['{name}']"), name
        problems = problems_of(LIGHT, lambda e: e.set("SpriteColor", "255,255,255,255"))
        assert has(problems, "want both set, equal, not white and no other item's")

        def medic_tint(element: ET.Element) -> None:
            for key in ("InventoryIconColor", "SpriteColor"):
                element.set(key, "175,230,190,255")

        assert has(problems_of(LIGHT, medic_tint), "no other item's")
        problems = problems_of(LIGHT, lambda e: e.set("variantof", "flashlighteyes"))
        assert has(problems, "is a variant; it is written as a full item")


class MedicTest(unittest.TestCase):
    """Each Ocular Medical Scanners rule names its break."""

    def test_copied_parts(self) -> None:
        """The thermal eyes' look and Wearable, the health scanner's HUD."""
        problems = problems_of(
            MEDIC, lambda e: e.find("Wearable/sprite").set("scale", "0.6")
        )
        assert has(problems, "<Wearable> differs from thermaleyes'")
        problems = problems_of(
            MEDIC, lambda e: e.find("InventoryIcon").set("sheetindex", "5,0")
        )
        assert has(problems, "<InventoryIcon> differs from thermaleyes'")
        problems = problems_of(MEDIC, lambda e: e.remove(e.find("StatusHUD")))
        assert has(problems, "<StatusHUD> count 0 vs healthscanner's 1")

        def scanner(items: dict[str, ET.Element]) -> None:
            items["healthscanner"].find("StatusHUD").set("range", "800")

        assert has(problems_of(MEDIC, game=scanner), "<StatusHUD> differs from healthsc")

    def test_health_not_heat(self) -> None:
        """No thermal view, no use, no Holdable and no light but the face glow."""
        problems = problems_of(
            MEDIC, lambda e: e.find("StatusHUD").set("thermalgoggles", "true")
        )
        assert has(problems, "its StatusHUD has thermalgoggles")
        problems = problems_of(
            MEDIC, lambda e: e.find("Wearable").set("AllowUseWhenWorn", "true")
        )
        assert has(problems, "the Wearable has AllowUseWhenWorn")
        holdable = ET.fromstring(
            '<Holdable slots="Any,HealthInterface"><LightComponent range="800"/></Holdable>'
        )
        problems = problems_of(MEDIC, lambda e: e.append(holdable))
        assert has(problems, "has a Holdable")
        assert has(problems, "<Holdable> has a LightComponent")
        problems = problems_of(
            MEDIC, lambda e: e.find("Wearable").set("slots", "Any,Head")
        )
        assert has(problems, "<Wearable> slots are ['any', 'head']")

    def test_price(self) -> None:
        """The health scanner's base price plus 100, sold nowhere."""
        problems = problems_of(MEDIC, lambda e: e.find("Price").set("baseprice", "150"))
        assert has(problems, "want one Price with baseprice 250")

        def dearer(items: dict[str, ET.Element]) -> None:
            items["healthscanner"].find("Price").set("baseprice", "200")

        assert has(problems_of(MEDIC, game=dearer), "baseprice 300")

    def test_recipe(self) -> None:
        """Medical or Descendant fabricator, medical 40, 20 s, scanner, FPGA and two plastic."""
        problems = problems_of(
            MEDIC, lambda e: e.find("Fabricate/RequiredSkill").set("level", "50")
        )
        assert has(problems, "RequiredSkills are [('medical', 50.0)], want [('medical', 40.0)]")
        problems = problems_of(
            MEDIC, lambda e: e.find("Fabricate/RequiredItem[3]").set("amount", "1")
        )
        assert has(problems, "('plastic', 1)], want [('healthscanner', 1)")
        problems = problems_of(
            MEDIC, lambda e: e.find("Fabricate").set("suitablefabricators", "fabricator")
        )
        assert has(problems, "want ['medicalfabricator', 'descendantfabricator']")
        problems = problems_of(
            MEDIC, lambda e: e.find("Fabricate").set("requiredtime", "10")
        )
        assert has(problems, "requiredtime is 10.0, want 20.0")

    def test_root_attributes(self) -> None:
        """The thermal eyes' scale, crate and sound; pinned tags and category."""
        assert eyes.MEDIC_ROOT["tags"] == "smallitem,tool,prosthetic"
        for name, value, want in (
            ("Tags", "smallitem,tool,provocative,prosthetic", "want 'smallitem,tool,prost"),
            ("Tags", "smallitem,tool", "tags is 'smallitem,tool', want"),
            ("Scale", "3", "scale is '3', want '0.5' (thermaleyes)"),
            ("category", "Equipment", "category is 'Equipment', want 'Equipment,Medical'"),
            ("cargocontaineridentifier", "crate", "cargocontaineridentifier is 'crate'"),
            ("impactsoundtag", "impact_metal_light", "impactsoundtag is 'impact_metal"),
        ):
            with self.subTest(name=name, value=value):
                problems = problems_of(MEDIC, lambda e, n=name, v=value: e.set(n, v))
                assert has(problems, want), problems

        def no_crate(items: dict[str, ET.Element]) -> None:
            del items["thermaleyes"].attrib["cargocontaineridentifier"]

        problems = problems_of(MEDIC, game=no_crate)
        assert has(problems, "cargocontaineridentifier is 'metalcrate', want None"), problems

    def test_deconstruct_time(self) -> None:
        """The thermal eyes' deconstruct time, 20 s."""
        problems = problems_of(MEDIC, lambda e: e.find("Deconstruct").set("time", "1"))
        assert has(problems, "Deconstruct time is [1.0], want thermaleyes's [20.0]")

        def gone(items: dict[str, ET.Element]) -> None:
            del items["thermaleyes"]

        problems = problems_of(MEDIC, game=gone)
        assert has(problems, "no thermaleyes to compare the root with"), problems
        assert has(problems, "no thermaleyes to compare the time with"), problems

    def test_deconstruct(self) -> None:
        """One FPGA circuit and one plastic."""
        def more(element: ET.Element) -> None:
            ET.SubElement(element.find("Deconstruct"), "Item", identifier="copper")

        assert has(problems_of(MEDIC, more), "want one Deconstruct giving [('fpgacircuit'")


@unittest.skipUnless((GAME_DIR / "Content").is_dir(), "Barotrauma is not installed")
class InstalledGameTest(unittest.TestCase):
    """The real eyes against the installed game and DLC."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.index = check_xml.build_game_index(GAME_DIR)

    def run_part(self) -> list[str]:
        """Run the eyes part on the real items as check_xml does."""
        defined = {
            i: ("Items/eyes.xml", copy.deepcopy(e), False) for i, e in EYES.items()
        }
        return list(eyes.check_part(defined, GAME_DIR, PACKAGE, self.index, set()))

    def test_clean(self) -> None:
        """Both eyes pass against the installed DLC eyes and health scanner."""
        assert self.run_part() == []

    def test_only_eyes(self) -> None:
        """``--only eyes`` passes a package of the eyes alone, and bites."""
        with tempfile.TemporaryDirectory() as tmp:
            mod = Path(tmp) / "Eyes"
            (mod / "Items").mkdir(parents=True)
            (mod / "Texts").mkdir()
            shutil.copy(PACKAGE / "Items" / "eyes.xml", mod / "Items")
            shutil.copy(PACKAGE / "Texts" / "English.xml", mod / "Texts")
            (mod / "filelist.xml").write_text(
                '<contentpackage name="Eyes">'
                '<Item file="%ModDir%/Items/eyes.xml"/>'
                '<Text file="%ModDir%/Texts/English.xml"/></contentpackage>',
                encoding="utf-8",
            )
            args = [str(mod), "--game-dir", str(GAME_DIR), "--only", "eyes"]
            with contextlib.redirect_stdout(io.StringIO()):
                assert check_xml.main(args) == 0
            path = mod / "Items" / "eyes.xml"
            text = path.read_text(encoding="utf-8")
            path.write_text(
                text.replace('thermalgoggles="true"', 'thermalgoggles="false"'),
                encoding="utf-8",
            )
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                assert check_xml.main(args) == 1
            assert "<StatusHUD> differs from thermaleyes'" in out.getvalue()


if __name__ == "__main__":
    unittest.main()
