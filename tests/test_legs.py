"""Tests for tests/checks/legs.py (the Cybernetic Descendant Scooter Leg).

Run from the repo root with ``python -m unittest discover -s tests -p "test_*.py"``
(or pytest, or ``python tests/test_legs.py``). Most tests run the checks on the real
``Items/legs.xml`` against stand-ins for the game legs it copies (the vanilla basic leg,
the DLC Descendant leg that is its variant, and the DLC scooter leg, their read parts
copied from the installed files), then break one rule on a copy, or change a stand-in
as a game update would, and expect that rule's message. The last class runs against the
installed game and is skipped when it is not installed.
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
from checks import engine, legs  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
PACKAGE = REPO / "ProstheticsPlus"
GAME_DIR = Path(os.environ.get("BAROTRAUMA_DIR", check_xml.DEFAULT_GAME_DIR))
DLC = "%ModDir%/Content"
TOOLS = "Content/Items/Tools/tools.png"
INSTALL = '<Sound file="Content/Items/Jobgear/OTHER_prostheticsInstall.ogg" range="500" type="OnEquippedAsProsthetic" />'

# The vanilla basic leg (Content/Items/Jobgear/prosthetics.xml:55-75, loot entries left
# out), the DLC Descendant leg (DLC Prosthetics.xml:75-112) and scooter leg (:3-74).
BASICLEG = f"""<Item name="" identifier="prostheticbasicleg" scale="0.55" category="Equipment" tags="smallitem,prosthetic" description="" cargocontaineridentifier="metalcrate" impactsoundtag="impact_metal_light">
  <PreferredContainer primary="medcab" />
  <Price baseprice="1000"><Price storeidentifier="merchantmedical" minavailable="2" /></Price>
  <InventoryIcon texture="Content/Items/InventoryIconAtlas2.png" sheetelementsize="64,64" sheetindex="9,3" />
  <Sprite name="Basic Prosthetic Leg" texture="{TOOLS}" depth="0.6" sourcerect="456,250,50,128" origin="0.5,0.5" />
  <Body radius="10" height="70" density="15" />
  <Wearable limbtype="RightLeg" prostheticsLimbTypes="RightLeg,RightFoot" slots="Any,RightLegProsthetic" msg="ItemMsgPickUpSelect">
    <sprite name="Basic Prosthetic Wearable Leg" texture="{TOOLS}" limb="RightLeg" hidelimb="true" inheritlimbdepth="true" inheritscale="true" ignorelimbscale="true" scale="1.1" rotation="0" hideotherwearables="true" sourcerect="456,250,28,98" origin="0.4,0.6" depth="0.6" />
    <sprite name="Basic Prosthetic Wearable Foot" texture="{TOOLS}" limb="RightFoot" sound="footstep_armor_heavy" hidelimb="true" hideotherwearables="true" sourcerect="456,348,50,30" origin="0.4,0.4" scale="0.5" />
    {INSTALL}
  </Wearable>
  <Wearable limbtype="LeftLeg" prostheticsLimbTypes="LeftLeg,LeftFoot" slots="Any,LeftLegProsthetic" msg="ItemMsgPickUpSelect">
    <sprite name="Basic Prosthetic Wearable Leg" texture="{TOOLS}" limb="LeftLeg" hidelimb="true" inheritlimbdepth="true" inheritscale="true" ignorelimbscale="true" scale="1.1" rotation="0" hideotherwearables="true" sourcerect="456,250,28,98" origin="0.4,0.6" depth="0.6" />
    <sprite name="Basic Prosthetic Wearable Foot" texture="{TOOLS}" limb="LeftFoot" sound="footstep_armor_heavy" hidelimb="true" hideotherwearables="true" sourcerect="456,348,50,30" origin="0.4,0.4" scale="0.5" />
    {INSTALL}
  </Wearable>
</Item>"""
DESCENDANT_WEARABLE = f"""<Wearable>
    <sprite name="Basic Prosthetic Wearable Descendant Leg" texture="{DLC}/Items/Prosthetics/Prosthetics.png" sourcerect="64,102,30,98" />
    <sprite name="Basic Prosthetic Wearable Descendant Foot" texture="{DLC}/Items/Prosthetics/Prosthetics.png" sourcerect="66,202,52,28" />
    <damagemodifier armorsector="0.0,360.0" afflictionidentifiers="bitewounds" damagemultiplier="0.9" />
    <StatValue stattype="MovementSpeed" value="0.1" />
    {INSTALL}
  </Wearable>"""
DESCENDANT = f"""<Item name="" identifier="prostheticbasicleg_descendant" variantof="prostheticbasicleg">
  <ClearAll><PreferredContainer/></ClearAll>
  <PreferredContainer secondary="descendantmedcabinet" amount="1" spawnprobability="0.2"/>
  <Price baseprice="800" requiredfaction="descendants">
    <Price storeidentifier="merchantoutpostdescendants" minavailable="0" maxavailable="2"/>
  </Price>
  <Deconstruct time="15">
    <Item identifier="titaniumaluminiumalloy" amount="2" />
    <Item identifier="steel" amount="2"/>
    <Item identifier="fpgacircuit" />
  </Deconstruct>
  <InventoryIcon texture="{DLC}/UI/InventoryIconAtlas.png" sheetelementsize="64,64" sheetindex="1,1" />
  <Sprite name="Basic Prosthetic Leg Descendant" texture="{DLC}/Items/Prosthetics/Prosthetics.png" sourcerect="64,102,53,128"/>
  {DESCENDANT_WEARABLE}
  {DESCENDANT_WEARABLE}
</Item>"""


def scooter_wearable(side: str) -> str:
    """Return the scooter leg's Wearable on one side (DLC :19-44 and :45-68)."""
    tex = f"{DLC}/Items/Prosthetics/Prosthetics.png"
    return f"""<Wearable limbtype="{side}Leg" prostheticsLimbTypes="{side}Leg,{side}Foot" slots="Any,{side}LegProsthetic" msg="ItemMsgPickUpSelect">
    <sprite name="UnderwaterScooter Prosthetic Leg" texture="{tex}" limb="{side}Leg" hidelimb="true" inheritlimbdepth="true" inheritscale="true" ignorelimbscale="true" scale="1.1" rotation="0" hideotherwearables="true" sourcerect="10,238,26,120" origin="0.4,0.5" depth="0.6" />
    <sprite name="UnderwaterScooter Prosthetic Foot" texture="{tex}" limb="{side}Foot" sound="footstep_armor_heavy" hidelimb="true" hideotherwearables="true" sourcerect="0,0,1,1" origin="0.4,0.4" depthLimb="{side}Thigh" scale="0.5" />
    <StatusEffect type="OnWearing" target="Contained,Character" Condition="-0.2" comparison="And">
      <Conditional IsMovingFastWithoutSpeedMultiplier="true" />
      <Conditional IsSwimming="true" />
      <RequiredItem items="mobilebattery" type="Contained" />
    </StatusEffect>
    <StatusEffect type="OnWearing" target="Limb" Disabled="true" targetlimb="{side}Foot" comparison="And">
      <Conditional IsMovingFastWithoutSpeedMultiplier="true" />
      <Conditional IsSwimming="true" />
      <RequiredItem items="mobilebattery" type="Contained" ExcludeBroken="true" />
      <ParticleEmitter particle="bubbles" copytargetangle="true" VelocityMin="230" VelocityMax="350" ScaleMax="0.5" ParticlesPerSecond="15" LifeTimeMultiplier="0.5" angle="-45" ColorMultiplier="1,1,1,0.9"/>
      <sound file="Content/Items/Diving/ScooterLoop.ogg" range="500.0" frequencymultiplier="0.8" loop="true" />
    </StatusEffect>
    <StatusEffect type="OnWearing" target="Character" AllowRunningWhileEncumbered="true">
      <Conditional IsSwimming="true" />
      <RequiredItem items="mobilebattery" type="Contained" ExcludeBroken="true" />
    </StatusEffect>
    <StatValue stattype="SwimmingSpeed" value="0.5" />
    <RequiredItem items="mobilebattery" type="Contained" ExcludeBroken="true" />
    {INSTALL}
  </Wearable>"""


SCOOTER = f"""<Item name="" identifier="underwaterscooterlegs" scale="0.55" category="Equipment" tags="smallitem,prosthetic" description="" cargocontaineridentifier="metalcrate" impactsoundtag="impact_metal_light">
  <Price baseprice="400"><Price storeidentifier="merchantoutpost" minavailable="2" /></Price>
  <Deconstruct time="20"><Item identifier="copper" /></Deconstruct>
  <Sprite name="UnderwaterScooter Prosthetic Leg" texture="{DLC}/Items/Prosthetics/Prosthetics.png" depth="0.6" sourcerect="10,238,26,120" origin="0.5,0.5" />
  <Body radius="10" height="70" density="15" />
  {scooter_wearable("Right")}
  {scooter_wearable("Left")}
  <AiTarget soundrange="3000" maxsightrange="3000" />
  <ItemContainer capacity="1" maxstacksize="1" hideitems="true" containedstateindicatorstyle="battery">
    <SlotIcon slotindex="0" texture="Content/UI/StatusMonitorUI.png" sourcerect="128,448,64,64" origin="0.5,0.5" />
    <Containable items="mobilebattery" />
  </ItemContainer>
</Item>"""
PRICED = {"titaniumaluminiumalloy": 150, "steel": 28, "fpgacircuit": 80, "copper": 22}


def stand_ins() -> dict[str, ET.Element]:
    """Return the stand-in game items by identifier."""
    items = {
        (element.get("identifier") or ""): element
        for element in (ET.fromstring(t) for t in (BASICLEG, DESCENDANT, SCOOTER))
    }
    for identifier, price in PRICED.items():
        items[identifier] = ET.fromstring(
            f'<Item identifier="{identifier}"><Price baseprice="{price}"/></Item>'
        )
    items["descendantfabricator"] = ET.Element("Item", identifier="descendantfabricator")
    return items


ROOT = engine.parse_xml(PACKAGE / "Items" / "legs.xml")
LEG = next(i for i, _ in engine.loaded_prefabs(ROOT))


def problems_of(
    change: Callable[[ET.Element], object] = lambda _: None,
    game: Callable[[dict[str, ET.Element]], object] = lambda _: None,
) -> list[str]:
    """Return the leg's problems after ``change`` (the leg) and ``game`` (stand-ins)."""
    element = copy.deepcopy(LEG)
    change(element)
    items = stand_ins()
    game(items)
    return list(legs.check_leg(element, engine.GameIndex(items=items), "leg"))


def side(element: ET.Element, number: int) -> ET.Element:
    """Return the leg's Wearable ``number`` (0 right, 1 left)."""
    return element.findall("Wearable")[number]


def motor(element: ET.Element, number: int) -> ET.Element:
    """Return the motor sprite of Wearable ``number``."""
    return side(element, number).findall("sprite")[2]


def has(problems: list[str], text: str) -> bool:
    """Tell whether one of the problems contains the text."""
    return any(text in problem for problem in problems)


class CleanTest(unittest.TestCase):
    """The real item file passes every check against the stand-ins."""

    def test_the_leg_is_clean(self) -> None:
        """The leg passes its checks."""
        assert problems_of() == []

    def test_a_full_new_item(self) -> None:
        """No <Override>, no variant, the one item in the file."""
        assert [(i.get("identifier"), o) for i, o in engine.loaded_prefabs(ROOT)] == [
            (legs.LEG_ID, False)
        ]
        assert LEG.get("variantof") is None


class LookTest(unittest.TestCase):
    """The Descendant leg's look, merged onto its vanilla base."""

    def test_item_parts(self) -> None:
        """Icon, item sprite and body equal the merged Descendant leg's."""
        problems = problems_of(lambda e: e.find("Sprite").set("sourcerect", "64,102,30,98"))
        assert has(problems, "<Sprite> differs from prostheticbasicleg_descendant's")
        problems = problems_of(lambda e: e.find("InventoryIcon").set("sheetindex", "3,0"))
        assert has(problems, "<InventoryIcon> differs from prostheticbasicleg_descendant")
        problems = problems_of(lambda e: e.find("Body").set("height", "60"))
        assert has(problems, "<Body> differs from prostheticbasicleg_descendant's")

    def test_updates_through_the_merge(self) -> None:
        """A changed DLC variant or vanilla base is named against the copy."""
        def icon(items: dict[str, ET.Element]) -> None:
            items["prostheticbasicleg_descendant"].find("InventoryIcon").set(
                "sheetindex", "2,1"
            )

        assert has(problems_of(game=icon), "<InventoryIcon> differs")

        def base_origin(items: dict[str, ET.Element]) -> None:
            for sprite in items["prostheticbasicleg"].iter("sprite"):
                if sprite.get("limb", "").endswith("Leg"):
                    sprite.set("origin", "0.4,0.5")

        problems = problems_of(game=base_origin)
        assert has(problems, 'Wearable rightleg: differs from the two DLC legs\' parts')
        assert has(problems, 'Wearable leftleg: differs from the two DLC legs\' parts')


class WearableTest(unittest.TestCase):
    """Each side is both legs' parts plus the motor."""

    def test_descendant_parts(self) -> None:
        """The leg and foot sprites, damage modifier and walking speed."""
        problems = problems_of(
            lambda e: side(e, 0).find("StatValue").set("value", "0.2")
        )
        assert has(problems, "Wearable rightleg: differs")
        problems = problems_of(
            lambda e: side(e, 1).find("damagemodifier").set("damagemultiplier", "0.8")
        )
        assert has(problems, "Wearable leftleg: differs")
        problems = problems_of(
            lambda e: side(e, 1).findall("sprite")[1].set("sourcerect", "66,202,52,30")
        )
        assert has(problems, "Wearable leftleg: differs")

    def test_scooter_parts(self) -> None:
        """The drain, bubbles, running, swimming speed and battery on each side."""
        problems = problems_of(
            lambda e: side(e, 0).find("StatusEffect").set("Condition", "-0.1")
        )
        assert has(problems, "Wearable rightleg: differs")
        problems = problems_of(
            lambda e: side(e, 1).findall("StatusEffect")[1].set("targetlimb", "RightFoot")
        )
        assert has(problems, "Wearable leftleg: differs")
        problems = problems_of(
            lambda e: side(e, 0).findall("StatValue")[1].set("value", "0.6")
        )
        assert has(problems, "Wearable rightleg: differs")
        problems = problems_of(
            lambda e: side(e, 1).remove(side(e, 1).find("RequiredItem"))
        )
        assert has(problems, "Wearable leftleg: differs")

        def faster(items: dict[str, ET.Element]) -> None:
            for value in items["underwaterscooterlegs"].iter("StatValue"):
                value.set("value", "0.6")

        problems = problems_of(game=faster)
        assert has(problems, "Wearable rightleg: differs")
        assert has(problems, "Wearable leftleg: differs")

    def test_a_side_missing(self) -> None:
        """Both sides are worn."""
        problems = problems_of(lambda e: e.remove(side(e, 1)))
        assert has(problems, "Wearables on ['rightleg']")

    def test_item_level_scooter_parts(self) -> None:
        """The battery slot and the AI target are the scooter leg's."""
        problems = problems_of(lambda e: e.find("ItemContainer").set("capacity", "2"))
        assert has(problems, "<ItemContainer> differs from underwaterscooterlegs's")
        problems = problems_of(lambda e: e.remove(e.find("AiTarget")))
        assert has(problems, "<AiTarget> count 0 vs underwaterscooterlegs's 1")


class MotorTest(unittest.TestCase):
    """The motor sprite: the pinned crop, placed like the leg sprite, never hidden."""

    def test_pinned_crop_and_origin(self) -> None:
        """Both sides use the recorded crop and origin."""
        for number in (0, 1):
            # Broken values that are none of the render's candidates (A, B, C).
            for name, value in (("sourcerect", "10,300,26,50"), ("origin", "0.5,0.5")):
                problems = problems_of(
                    lambda e, n=number, k=name, v=value: motor(e, n).set(k, v)
                )
                want = f"want {legs.MOTOR_RECT}, origin {legs.MOTOR_ORIGIN}"
                assert has(problems, want), (number, name, problems)

    def test_cut_from_the_scooter_strip(self) -> None:
        """The DLC strip must still be the one cut, and hold the crop."""
        def moved(items: dict[str, ET.Element]) -> None:
            for sprite in items["underwaterscooterlegs"].iter("sprite"):
                if sprite.get("sourcerect") == legs.SCOOTER_STRIP:
                    sprite.set("sourcerect", "10,238,26,60")

        problems = problems_of(game=moved)
        assert has(problems, "the motor was cut from 10,238,26,120")
        assert has(problems, f"motor sourcerect {legs.MOTOR_RECT} is not inside the scooter")

    def test_drawn_like_the_leg(self) -> None:
        """Same limb and scale attributes as the leg sprite, never hidden by it."""
        problems = problems_of(lambda e: motor(e, 0).set("scale", "1.0"))
        assert has(problems, "motor sprite scale is 1.0, the leg sprite's is 1.1")
        problems = problems_of(lambda e: motor(e, 1).attrib.pop("inheritscale"))
        assert has(problems, "motor sprite inheritscale is None")
        problems = problems_of(lambda e: motor(e, 0).set("limb", "RightThigh"))
        assert has(problems, "motor sprite is on limb RightThigh, want rightleg")
        problems = problems_of(
            lambda e: motor(e, 1).attrib.pop("canbehiddenbyotherwearables")
        )
        assert has(problems, 'needs canbehiddenbyotherwearables="false"')
        problems = problems_of(lambda e: motor(e, 0).set("hideotherwearables", "true"))
        assert has(problems, "motor sprite hides other wearables")
        problems = problems_of(
            lambda e: motor(e, 0).set("texture", "Content/Items/Tools/tools.png")
        )
        assert has(problems, "is not the scooter strip's")

    def test_motor_missing(self) -> None:
        """Without its third sprite a side is named."""
        problems = problems_of(lambda e: side(e, 0).remove(motor(e, 0)))
        assert has(problems, "Wearable rightleg: 2 sprites, want the Descendant leg's 2")


class RecipeTest(unittest.TestCase):
    """Price, store, recipe, deconstruct, loot and tint."""

    def test_price(self) -> None:
        """The two legs' base prices summed, sold nowhere."""
        problems = problems_of(lambda e: e.find("Price").set("baseprice", "1000"))
        assert has(problems, "want one Price with baseprice 1200")

        def dearer(items: dict[str, ET.Element]) -> None:
            items["underwaterscooterlegs"].find("Price").set("baseprice", "500")

        assert has(problems_of(game=dearer), "baseprice 1300")
        problems = problems_of(lambda e: e.find("Price").attrib.pop("sold"))
        assert has(problems, 'its Price needs sold="false"')

    def test_recipe(self) -> None:
        """The Medic Arm's fabricator, time and skill, both legs by identifier."""
        problems = problems_of(
            lambda e: e.find("Fabricate").set("suitablefabricators", "fabricator")
        )
        assert has(problems, "want ['descendantfabricator']")
        problems = problems_of(lambda e: e.find("Fabricate").set("requiredtime", "10"))
        assert has(problems, "requiredtime is 10.0, want 20.0")
        problems = problems_of(
            lambda e: e.find("Fabricate/RequiredSkill").set("identifier", "mechanical")
        )
        assert has(problems, "RequiredSkills are [('mechanical', 50.0)]")
        problems = problems_of(
            lambda e: e.find("Fabricate/RequiredItem").set("identifier", "prostheticbasicleg")
        )
        assert has(problems, "Fabricate takes [('prostheticbasicleg', 1)")
        problems = problems_of(lambda e: e.find("Fabricate").set("requiresrecipe", "true"))
        assert has(problems, "requiresrecipe is true")

    def test_deconstruct(self) -> None:
        """The Descendant leg's outputs, worth no more than went in."""
        problems = problems_of(
            lambda e: e.find("Deconstruct/Item").set("amount", "3")
        )
        assert has(problems, "Deconstruct gives [[('titaniumaluminiumalloy', 3)")

        def precious(items: dict[str, ET.Element]) -> None:
            items["steel"].find("Price").set("baseprice", "600")

        problems = problems_of(game=precious)
        assert has(problems, "deconstructing gives 1580 worth, more than the 1200 put in")

    def test_root_attributes(self) -> None:
        """Tags, scale, category, crate and impact sound are the Descendant leg's."""
        for name, value, want in (
            ("tags", "smallitem", "tags is 'smallitem', want 'smallitem,prosthetic'"),
            ("scale", "3", "scale is '3', want '0.55' (prostheticbasicleg_descendant)"),
            ("category", "Medical", "category is 'Medical', want 'Equipment'"),
            ("cargocontaineridentifier", "crate", "cargocontaineridentifier is 'crate'"),
            ("impactsoundtag", "impact_soft", "impactsoundtag is 'impact_soft'"),
        ):
            with self.subTest(name=name):
                problems = problems_of(lambda e, n=name, v=value: e.set(n, v))
                assert has(problems, want), problems

        def base_scale(items: dict[str, ET.Element]) -> None:
            items["prostheticbasicleg"].set("scale", "0.6")

        problems = problems_of(game=base_scale)
        assert has(problems, "want '0.6' (prostheticbasicleg_descendant)"), problems

    def test_deconstruct_time(self) -> None:
        """The Descendant leg's deconstruct time, 15 s."""
        problems = problems_of(lambda e: e.find("Deconstruct").set("time", "1"))
        want = "Deconstruct time is [1.0], want prostheticbasicleg_descendant's [15.0]"
        assert has(problems, want), problems

        def slower(items: dict[str, ET.Element]) -> None:
            items["prostheticbasicleg_descendant"].find("Deconstruct").set("time", "30")

        assert has(problems_of(game=slower), "want prostheticbasicleg_descendant's [30.0]")

    def test_loot_and_tint(self) -> None:
        """Not loot, tinted its own colour."""
        problems = problems_of(
            lambda e: e.find("PreferredContainer").set("spawnprobability", "0.2")
        )
        assert has(problems, "a PreferredContainer sets ['spawnprobability']")
        problems = problems_of(lambda e: e.attrib.pop("SpriteColor"))
        assert has(problems, "want both set, equal, not white")


@unittest.skipUnless((GAME_DIR / "Content").is_dir(), "Barotrauma is not installed")
class InstalledGameTest(unittest.TestCase):
    """The real leg against the installed game and DLC."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.index = check_xml.build_game_index(GAME_DIR)

    def test_clean_and_the_drift_checks_bite(self) -> None:
        """Clean; a changed copied part is named against the installed legs."""
        defined = {legs.LEG_ID: ("Items/legs.xml", copy.deepcopy(LEG), False)}
        part = legs.check_part(defined, GAME_DIR, PACKAGE, self.index, set())
        assert list(part) == []
        changed = copy.deepcopy(LEG)
        side(changed, 0).findall("StatValue")[1].set("value", "0.4")
        defined = {legs.LEG_ID: ("Items/legs.xml", changed, False)}
        problems = list(legs.check_part(defined, GAME_DIR, PACKAGE, self.index, set()))
        assert has(problems, "Wearable rightleg: differs from the two DLC legs' parts")

    def test_only_legs(self) -> None:
        """``--only legs`` passes a package of the leg alone, and bites."""
        with tempfile.TemporaryDirectory() as tmp:
            mod = Path(tmp) / "Legs"
            (mod / "Items").mkdir(parents=True)
            (mod / "Texts").mkdir()
            shutil.copy(PACKAGE / "Items" / "legs.xml", mod / "Items")
            shutil.copy(PACKAGE / "Texts" / "English.xml", mod / "Texts")
            (mod / "filelist.xml").write_text(
                '<contentpackage name="Legs">'
                '<Item file="%ModDir%/Items/legs.xml"/>'
                '<Text file="%ModDir%/Texts/English.xml"/></contentpackage>',
                encoding="utf-8",
            )
            args = [str(mod), "--game-dir", str(GAME_DIR), "--only", "legs"]
            with contextlib.redirect_stdout(io.StringIO()):
                assert check_xml.main(args) == 0
            path = mod / "Items" / "legs.xml"
            text = path.read_text(encoding="utf-8")
            mine = f'origin="{legs.MOTOR_ORIGIN}"'
            path.write_text(
                text.replace(mine, 'origin="0.5,0.5"', 1), encoding="utf-8"
            )
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                assert check_xml.main(args) == 1
            want = f"want {legs.MOTOR_RECT}, origin {legs.MOTOR_ORIGIN}"
            assert want in out.getvalue()


if __name__ == "__main__":
    unittest.main()
