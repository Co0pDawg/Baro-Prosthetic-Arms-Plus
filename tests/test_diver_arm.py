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
  <RangedWeapon reload="1.75">
    <Sound file="Content/Items/Weapons/HarpoonGun1.ogg" type="OnUse" range="1000" />
    <Sound file="Content/Items/Weapons/HarpoonGun2.ogg" type="OnUse" range="1000" />
    <Sound file="Content/Items/Weapons/HarpoonGun3.ogg" type="OnUse" range="1000" />
    <StatusEffect type="OnUse" target="This"><Explosion range="150.0" force="5"/></StatusEffect>
    <RequiredItems items="harpoonammo" type="Contained"/>
    <RequiredSkill identifier="weapons" level="30"/></RangedWeapon>
  <ItemContainer capacity="1" maxstacksize="6" containedstateindicatorslot="0" containedstateindicatorstyle="spear"><Containable items="harpoonammo"/>
    <SlotIcon slotindex="0" texture="Content/UI/StatusMonitorUI.png" sourcerect="0,448,64,64" origin="0.5,0.5" />
    <SlotIcon slotindex="1" texture="Content/UI/StatusMonitorUI.png" sourcerect="320,448,64,64" origin="0.5,0.5" />
    <SubContainer capacity="1" maxstacksize="1"><Containable items="flashlight" hide="false" itempos="18,12" setactive="true"/></SubContainer>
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
  <Sprite texture="Content/Items/Tools/tools.png" sourcerect="227,163,48,24" origin="0.5,0.5"/>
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
# The launcher's vanilla load (tools.xml, alienflare and glowstick alike): stack sizes and
# the LightComponent the launch switches on.
FLARE = """<Item identifier="flare" maxstacksize="32" maxstacksizecharacterinventory="8">
  <Throwable slots="Any,RightHand,LeftHand" throwforce="2.0"/>
  <LightComponent LightColor="255,0.0,0.0,255" range="600" IsOn="false">
    <StatusEffect type="OnActive" targettype="This">
      <Conditional PhysicsBodyActive="eq true" />
      <ParticleEmitter particle="flare" emitinterval="2.1" particleamount="10" particlespersecond="60" anglemin="70" anglemax="100" velocitymin="100" velocitymax="200" />
      <ParticleEmitter particle="FlareBubbles" particlespersecond="40" anglemin="70" anglemax="100" velocitymin="100" velocitymax="200" scalemin="0.8" scalemax="1.2" />
    </StatusEffect>
  </LightComponent>
</Item>"""
ALIENFLARE = """<Item identifier="alienflare" maxstacksize="32" maxstacksizecharacterinventory="8">
  <Throwable slots="Any,RightHand,LeftHand" throwforce="2.0"/>
  <LightComponent LightColor="0,162,232,255" range="1000" IsOn="false">
    <StatusEffect type="OnActive" targettype="This" Condition="-0.125">
      <Conditional PhysicsBodyActive="eq true" />
      <ParticleEmitter particle="flare" particlespersecond="30" ColorMultiplier="0,162,232,255" />
      <ParticleEmitter particle="bubbles" particlespersecond="30" />
    </StatusEffect>
  </LightComponent>
</Item>"""
GLOWSTICK = """<Item identifier="glowstick" maxstacksize="32" maxstacksizecharacterinventory="8">
  <Throwable slots="Any,RightHand,LeftHand" throwforce="2.0"/>
  <LightComponent LightColor="50,255,50,255" range="400" IsOn="false"/>
</Item>"""
LOADS = (FLARE, ALIENFLARE, GLOWSTICK)
# EK Utility ("EK Utility - H&H Updated", Workshop 3852993151), when installed beside the game: its chemlights
# (tag ek_chemlight) and electro flare are in this file.
EK_FILE = Path(
    os.environ.get(
        "EK_DIR", GAME_DIR.parent.parent / "workshop" / "content" / "602960" / "3852993151"
    )
) / "Items" / "Tools" / "ekutility_tools.xml"


def stand_ins() -> dict[str, ET.Element]:
    """Return the stand-in game items by identifier."""
    items = [HARPOONGUN, DIVINGKNIFE, HANDHELDSONAR, DLC_ARM, DLC_GUN, FLASHLIGHT, *LOADS]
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
    bare = diver_arm.without_mounts(arm)
    out += medic_arm.check_arm(bare, label, diver_arm.ARM_TOOLS, hidden)
    out += diver_arm.check_arm_extras(arm, label)
    out += diver_arm.check_look(arm, game.items["prostheticharpoongun"], label)
    out += diver_arm.check_mount(arm, game.items["handheldsonar"], label)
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
        out += diver_arm.check_sonar(whole, stand_ins()["handheldsonar"], "sonar")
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
        problems = self.broken(lambda a: a.find("ItemContainer").set("capacity", "4"))
        assert has(problems, "capacity 4 but 5 spawnwithid ids")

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
        """The item sprite, body and forearm sprites are the DLC arm's."""
        problems = self.broken(
            lambda a: a.find("Sprite").set("sourcerect", "64,330,182,27")
        )
        assert has(problems, "<Sprite> differs from prostheticharpoongun's")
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

    def test_icon_is_the_arm(self) -> None:
        """The icon is the worn forearm on the DLC atlas, not the spear gun icon."""
        def spear_gun(arm: ET.Element) -> None:
            icon = arm.find("InventoryIcon")
            icon.attrib.clear()
            icon.attrib.update({
                "texture": f"{engine.DLC_MOD_DIR}Content/UI/InventoryIconAtlas.png",
                "sheetelementsize": "64,64",
                "sheetindex": "7,2",
            })

        want = "want the arm itself: %ModDir%/Content/Items/Prosthetics/Prosthetics.png"
        for change in (
            spear_gun,
            lambda a: a.find("InventoryIcon").set("sourcerect", "321,99,21,73"),
            lambda a: a.find("InventoryIcon").set("origin", "0.48,0.54"),
            lambda a: a.find("InventoryIcon").set(
                "texture", f"{engine.DLC_MOD_DIR}Content/UI/InventoryIconAtlas.png"
            ),
            lambda a: a.find("InventoryIcon").set("sheetindex", "7,2"),
        ):
            problems = self.broken(change)
            assert has(problems, want), problems
            assert len(problems) == 1, problems
        problems = self.broken(lambda a: a.remove(a.find("InventoryIcon")))
        assert has(problems, "cannot compare its InventoryIcon (0)"), problems

    def test_icon_follows_the_installed_atlas(self) -> None:
        """A DLC forearm moved to another atlas no longer matches the icon's."""
        game = index()
        for sprite in game.items[diver_arm.DLC_ARM_ID].iter("sprite"):
            sprite.set("texture", f"{DLC}/Items/Prosthetics/Other.png")
        problems = arm_problems(item(diver_arm.ARM_ID), game)
        assert has(problems, "want the arm itself: %ModDir%/Content/Items/Prosthe"
                   "tics/Other.png"), problems

    def test_hand_shown_in_sonar_mode(self) -> None:
        """The bare hand shows in sonar mode, on both sides."""
        for side in (0, 1):
            def hide(arm: ET.Element, s: int = side) -> None:
                arm.findall("Wearable")[s].findall("Sprite")[4].set(
                    "sourcerect", "0,0,1,1"
                )

            want = f'Wearable[{side}] mode 3 sprite has sourcerect "0,0,1,1"; the hand'
            assert has(self.broken(hide), want), side

    def mount(self, arm: ET.Element, side: int) -> ET.Element:
        """Return one Wearable's wrist sonar sprite."""
        return diver_arm.mount_sprites(arm.findall("Wearable")[side])[0]

    def test_wrist_sonar_in_every_mode(self) -> None:
        """No Conditional of any kind, on both sides; the hand sprites keep theirs."""
        for side in (0, 1):
            for conditional in (
                {"mode": "3", "targetitemcomponent": "SwappableProsthetic"},
                {"mode": "0", "targetitemcomponent": "SwappableProsthetic"},
                {"IsActive": "true"},
            ):
                def conditioned(
                    arm: ET.Element, s: int = side, c: dict[str, str] = conditional
                ) -> None:
                    ET.SubElement(self.mount(arm, s), "Conditional", c)

                problems = self.broken(conditioned)
                want = f"Wearable[{side}] wrist sonar has 1 Conditional(s); want none"
                assert has(problems, want), (side, conditional, problems)
                assert len(problems) == 1, (side, conditional, problems)
        for wearable in item(diver_arm.ARM_ID).findall("Wearable"):
            mounts = diver_arm.mount_sprites(wearable)
            assert len(mounts) == 1 and mounts[0].find("Conditional") is None
            assert mounts[0].get("name") == "Diver's Arm Wrist Sonar"

    def test_wrist_sonar_found_by_its_texture(self) -> None:
        """A forearm sprite off the vanilla atlas is no wrist sonar."""
        def moved(arm: ET.Element) -> None:
            self.mount(arm, 0).set("texture", f"{DLC}/Items/Tools/tools.png")

        problems = self.broken(moved)
        assert has(problems, "Wearable[0] has 0 wrist sonar sprite(s)"), problems
        assert has(problems, "Wearable[0] has 2 forearm sprites"), problems

    def test_wrist_sonar_missing_or_doubled(self) -> None:
        """One wrist sonar per Wearable."""
        def gone(arm: ET.Element) -> None:
            wearable = arm.find("Wearable")
            wearable.remove(self.mount(arm, 0))

        assert has(self.broken(gone), "Wearable[0] has 0 wrist sonar sprite(s)")

        def doubled(arm: ET.Element) -> None:
            arm.find("Wearable").append(copy.deepcopy(self.mount(arm, 0)))

        assert has(self.broken(doubled), "Wearable[0] has 2 wrist sonar sprite(s)")

    def test_wrist_sonar_drawn_in_front(self) -> None:
        """After the forearm sprite, and not hidden by it."""
        def first(arm: ET.Element) -> None:
            wearable = arm.find("Wearable")
            sprite = self.mount(arm, 0)
            wearable.remove(sprite)
            wearable.insert(0, sprite)

        assert has(self.broken(first), "comes before the forearm sprite")
        for value in (None, "true"):
            def hideable(arm: ET.Element, v: str | None = value) -> None:
                sprite = self.mount(arm, 1)
                if v is None:
                    del sprite.attrib["canbehiddenbyotherwearables"]
                else:
                    sprite.set("canbehiddenbyotherwearables", v)

            want = 'Wearable[1] wrist sonar needs canbehiddenbyotherwearables="false"'
            assert has(self.broken(hideable), want), value
        for name in ("hidelimb", "hideotherwearables"):
            problems = self.broken(lambda a, n=name: self.mount(a, 0).set(n, "true"))
            assert has(problems, f'wrist sonar sets {name}="true"'), name

    def test_wrist_sonar_art_and_size(self) -> None:
        """A crop of the sonar's sprite, scaled like the forearm, no wider than it."""
        cases = (
            ("sourcerect", "226,163,48,24", "want a crop of the installed handheld"),
            ("sourcerect", "227,163,49,24", "want a crop of the installed handheld"),
            ("texture", "Content/Items/Tools/x.png", "want a crop of the installed"),
            ("scale", "0.6", "wrist sonar is 28.8 px at its longest, wider than the "
             "forearm's 23.1"),
            ("inheritscale", "false", "wrist sonar has inheritscale=false"),
            ("ignorelimbscale", "false", "wrist sonar has ignorelimbscale=false"),
            ("inheritlimbdepth", "false", "wrist sonar has inheritlimbdepth=false"),
        )
        for name, value, want in cases:
            problems = self.broken(
                lambda a, n=name, v=value: self.mount(a, 0).set(n, v)
            )
            assert has(problems, want), (name, value, problems)
        problems = self.broken(
            lambda a: self.mount(a, 0).set("sourcerect", "240,165,20,20")
        )
        assert has(problems, "the two wrist sonars differ beyond their limb"), problems
        assert not has(problems, "want a crop"), problems
        problems = self.broken(lambda a: self.mount(a, 1).set("origin", "0.5,0.5"))
        assert has(problems, "the two wrist sonars differ beyond their limb"), problems

    def test_wrist_sonar_needs_the_installed_sonar(self) -> None:
        """No handheld sonar sprite to cut from is named."""
        game = index()
        sonar = game.items["handheldsonar"]
        sonar.remove(sonar.find("Sprite"))
        problems = arm_problems(item(diver_arm.ARM_ID), game)
        assert has(problems, "cannot read the installed handheldsonar's Sprite")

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
        """Regular fabricator, no recipe unlock, weapons 50, the three ingredients."""
        def at(fabricator: str) -> Callable[[ET.Element], None]:
            return lambda a: a.find("Fabricate").set("suitablefabricators", fabricator)

        assert has(self.broken(at("descendantfabricator")), "want ['fabricator']")
        problems = self.broken(
            lambda a: a.find("Fabricate").set("requiresrecipe", "true")
        )
        assert has(problems, "requiresrecipe is true")

        def unskilled(arm: ET.Element) -> None:
            arm.find("Fabricate").remove(arm.find("Fabricate/RequiredSkill"))

        assert has(self.broken(unskilled), "RequiredSkill is [], want [('weapons', '50')]")
        problems = self.broken(
            lambda a: a.find("Fabricate/RequiredSkill").set("level", "30")
        )
        assert has(problems, "RequiredSkill is [('weapons', '30')]")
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
        """The grip is on the sprite: the sonar's vanilla handle is off its 1x1 one."""
        problems = self.broken(
            SONAR, lambda t: t.find("Holdable").set("handle1", "-25,0")
        )
        assert has(problems, "grips sprite point (-24.5, 0.5), outside the 1x1 sprite")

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
            GUN, lambda t: t.find("ClearAll").remove(t.find("ClearAll/Upgrade"))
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
        sonar = stand_ins()["handheldsonar"]
        problems = list(diver_arm.check_sonar(whole, sonar, "sonar"))
        assert has(problems, "accepts mobilebattery")
        interface = ET.Element("CustomInterface")
        problems = self.broken(SONAR, lambda t: t.append(interface))
        assert has(problems, "has a CustomInterface")
        problems = self.broken(SONAR, lambda t: t.attrib.pop("damagedbymonsters"))
        assert has(problems, 'needs damagedbymonsters="false"')
        hidden = ET.Element("Sonar", drawhudwhenequipped="false")
        problems = self.broken(SONAR, lambda t: t.append(hidden))
        assert has(problems, 'the Sonar needs drawhudwhenequipped="true"')

    def test_sonar_draws_nothing_in_the_hand(self) -> None:
        """The held sonar's sprite is the 1x1 one; the vanilla sprite is named."""
        problems = self.broken(SONAR, lambda t: t.remove(t.find("Sprite")))
        assert has(problems, "want one Sprite, the 1x1 sprite [0, 0, 1, 1]"), problems
        problems = self.broken(
            SONAR, lambda t: t.find("Sprite").set("sourcerect", "0,0,2,1")
        )
        assert has(problems, "want one Sprite, the 1x1 sprite"), problems

    def test_sonar_does_not_pose_the_arm(self) -> None:
        """A holdpos, aimpos or swing restored is named; 0,0 or absent is not."""
        for name in diver_arm.POSE_ATTRIBUTES:
            problems = self.broken(
                SONAR, lambda t, n=name: t.find("Holdable").set(n, "20,-40")
            )
            assert has(problems, f"Holdable {name} is 20,-40; want it absent"), name
            problems = self.broken(
                SONAR, lambda t, n=name: t.find("Holdable").attrib.pop(n, None)
            )
            assert problems == [], (name, problems)
        whole = merged(item(SONAR))
        whole.find("Holdable").set("holdpos", "0")
        problems = list(
            diver_arm.check_sonar(whole, stand_ins()["handheldsonar"], "sonar")
        )
        assert has(problems, "Holdable holdpos is 0; want it absent or 0,0"), problems

    def test_sonar_pose_from_a_base_is_named(self) -> None:
        """A parent sonar's hold pose is overridden; without the pins it is named."""
        base = stand_ins()["handheldsonar"]
        base.find("Holdable").set("holdpos", "30,-60")
        base.find("Holdable").set("aimpos", "60,0")
        assert list(diver_arm.check_sonar_on(item(SONAR), base, "msp")) == []
        sonar = item(SONAR)
        for name in ("holdpos", "aimpos"):
            del sonar.find("Holdable").attrib[name]
        problems = list(diver_arm.check_sonar_on(sonar, base, "msp"))
        assert has(problems, "Holdable holdpos is 30,-60"), problems
        assert has(problems, "Holdable aimpos is 60,0"), problems

    def test_sonar_keeps_its_icon(self) -> None:
        """The wheel and hand slot show the sonar: its icon is the parent's."""
        icon = ET.Element(
            "InventoryIcon", texture="Content/i.png", sourcerect="0,0,64,64"
        )
        problems = self.broken(SONAR, lambda t: t.append(icon))
        assert has(problems, "its InventoryIcon is not handheldsonar's"), problems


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


LAUNCHER = diver_arm.LAUNCHER_ID


def launcher_problems(launcher: ET.Element, game: engine.GameIndex | None = None) -> list[str]:
    """Run the launcher's checks against the stand-ins."""
    return list(diver_arm.check_launcher(launcher, game or index(), "launcher"))


class LauncherTest(unittest.TestCase):
    """The flare launcher: a shootable holdable that loads lights and fires nothing itself."""

    def test_clean(self) -> None:
        """The real launcher passes against the stand-ins."""
        assert launcher_problems(item(LAUNCHER)) == []

    def test_it_is_the_arms_last_mode_and_hides_the_hand(self) -> None:
        """Mode 5, after the flashlight; showing the hand in mode 5 is named."""
        assert diver_arm.ARM_TOOLS[-2:] == ("armflashlight", LAUNCHER)
        assert 5 in diver_arm.HIDDEN_HAND_MODES

        def show(arm: ET.Element) -> None:
            arm.find("Wearable").findall("Sprite")[6].set("sourcerect", "124,49,19,24")

        problems = ArmRuleTest().broken(show)
        assert has(problems, 'mode 5 sprite has sourcerect "124,49,19,24"; the hand hides')

    def test_the_load_list_is_pinned(self) -> None:
        """Two slots of eight; vanilla's three lights, EK's chemlights and electro flare."""
        assert diver_arm.LAUNCHER_LOAD == (
            "flare", "alienflare", "glowstick", "ek_chemlight", "ekutility_electroflare"
        )
        assert (diver_arm.LAUNCHER_SLOTS, diver_arm.LAUNCHER_STACK) == (2, 8)

    def test_rules_bite(self) -> None:
        """Each launcher rule names its break."""
        def broken(change: Callable[[ET.Element], None]) -> list[str]:
            launcher = item(LAUNCHER)
            change(launcher)
            return launcher_problems(launcher)

        assert has(
            broken(lambda a: a.find("ItemContainer/Containable").set("items", "flare")),
            "Containable items [['flare'], ",
        )
        assert has(
            broken(lambda a: a.find("ItemContainer").set("maxstacksize", "4")),
            "want 2 slots of 8",
        )
        assert has(
            broken(lambda a: a.find("ItemContainer").set("capacity", "3")),
            "capacity 3, maxstacksize 8",
        )
        assert has(
            broken(lambda a: a.append(ET.Element("RangedWeapon"))),
            "has a RangedWeapon; the game would fire or throw it itself",
        )
        assert has(
            broken(lambda a: a.append(ET.Element("Throwable"))),
            "has a Throwable",
        )
        assert has(
            broken(lambda a: a.attrib.pop("requireaimtouse")),
            'needs requireaimtouse="true"',
        )
        assert has(broken(lambda a: a.attrib.pop("isshootable")), 'needs isshootable="true"')
        assert has(broken(lambda a: a.attrib.pop("hideinmenus")), 'needs hideinmenus="true"')
        assert has(broken(lambda a: a.set("variantof", "flare")), "is a variant")
        assert has(
            broken(lambda a: a.remove(a.find("ItemComponent"))),
            "no OnNotContained StatusEffect with <Remove/>",
        )
        assert has(
            broken(lambda a: a.find("Holdable").set("slots", "Any,RightHand,LeftHand")),
            "slots=RightHand,LeftHand",
        )

    def test_the_loaded_item_is_drawn_at_the_muzzle(self) -> None:
        """One place, no interval, the first slot in front, both behind; untinted."""
        launcher = item(LAUNCHER)
        container = launcher.find("ItemContainer")
        assert container.get("hideitems") == "false"
        assert diver_arm.LAUNCHER_ITEMPOS == (80.0, 4.0)
        assert container.get("itempos") == "80,4"
        assert container.get("iteminterval") is None
        assert container.get("itemsuseinventoryplacement") == "true"
        assert container.get("containedspritedepths") == "0.551,0.552"
        assert launcher.find("Sprite").get("depth") == "0.55"
        containables = container.findall("Containable")
        assert [c.get("rotation") for c in containables] == [None, "90"]
        assert launcher.get("SpriteColor") is None

    def test_draw_rules_bite(self) -> None:
        """Each drawing rule names its break."""
        def broken(change: Callable[[ET.Element], None]) -> list[str]:
            launcher = item(LAUNCHER)
            change(launcher)
            return launcher_problems(launcher)

        def container(launcher: ET.Element) -> ET.Element:
            return launcher.find("ItemContainer")

        assert has(
            broken(lambda a: container(a).set("hideitems", "true")), 'needs hideitems="false"'
        )
        assert has(
            broken(lambda a: container(a).attrib.pop("hideitems")), 'needs hideitems="false"'
        )
        assert has(broken(lambda a: container(a).set("itempos", "27,10")), "itempos 27,10")
        assert has(
            broken(lambda a: container(a).set("iteminterval", "0,-4")), "spreads a stack"
        )
        assert has(
            broken(lambda a: container(a).attrib.pop("itemsuseinventoryplacement")),
            'needs itemsuseinventoryplacement="true"',
        )
        for depths in ("0.552,0.551", "0.54,0.552", "0.551", "0.551,0.551"):
            assert has(
                broken(lambda a: container(a).set("containedspritedepths", depths)),
                "containedspritedepths",
            ), depths
        assert has(
            broken(lambda a: container(a).findall("Containable")[1].attrib.pop("rotation")),
            "rotation 0.0",
        )
        assert has(
            broken(lambda a: container(a).findall("Containable")[0].set("rotation", "90")),
            "rotation 90.0",
        )
        assert has(
            broken(lambda a: container(a).findall("Containable")[0].set("hide", "true")),
            "sets hide",
        )
        assert has(
            broken(lambda a: a.set("SpriteColor", "255,180,120,255")), "has a SpriteColor"
        )

    def test_the_load_must_light_and_stack(self) -> None:
        """A load item missing, without a light or stacking under eight is named."""
        game = index()
        del game.items["alienflare"]
        assert has(launcher_problems(item(LAUNCHER), game), "loads alienflare, which the")
        game = index()
        glowstick = game.items["glowstick"]
        glowstick.remove(glowstick.find("LightComponent"))
        assert has(launcher_problems(item(LAUNCHER), game), "glowstick, which has no LightComponent")
        game = index()
        game.items["flare"].set("maxstacksize", "4")
        assert has(launcher_problems(item(LAUNCHER), game), "flare, which stacks to 4 in a container")
        # The character-inventory limit is not the container's.
        game = index()
        game.items["flare"].attrib.pop("maxstacksize")
        assert has(launcher_problems(item(LAUNCHER), game), "flare, which stacks to 1 in a container")

    def test_smoke_on_shown_lit_flare(self) -> None:
        """Holdable OnActive smoke covers flare and alienflare across both slots, and bites."""
        launcher = item(LAUNCHER)
        effects = [
            effect
            for effect in launcher.find("Holdable").findall("StatusEffect")
            if effect.findall("ParticleEmitter")
        ]
        assert len(effects) == 4
        assert [(e.get("targets"), e.get("targetslot")) for e in effects] == [
            ("flare", "0"), ("flare", "1"), ("alienflare", "0"), ("alienflare", "1")
        ]

        def broken(change: Callable[[ET.Element], None]) -> list[str]:
            copy_launcher = item(LAUNCHER)
            change(copy_launcher)
            return launcher_problems(copy_launcher)

        # Missing one slot effect.
        assert has(
            broken(lambda a: a.find("Holdable").remove(a.find("Holdable").findall("StatusEffect")[1])),
            "missing Holdable OnActive smoke StatusEffect for flare slot 1",
        )
        # Slot 1 without requireempty on slot 0 would emit even when slot 0 hides it.
        assert has(
            broken(
                lambda a: a.find("Holdable").findall("StatusEffect")[1].remove(
                    a.find("Holdable").findall("StatusEffect")[1].find("RequiredItem")
                )
            ),
            "slot 1 wants RequiredItem",
        )
        # Missing Condition gt 0 would allow a spent flare.
        assert has(
            broken(
                lambda a: a.find("Holdable").findall("StatusEffect")[0].remove(
                    a.find("Holdable").findall("StatusEffect")[0].findall("Conditional")[1]
                )
            ),
            "missing Conditional {'condition': 'gt 0'}",
        )
        # Missing IsOn true would allow an unlit flare.
        assert has(
            broken(
                lambda a: a.find("Holdable").findall("StatusEffect")[0].remove(
                    a.find("Holdable").findall("StatusEffect")[0].findall("Conditional")[0]
                )
            ),
            "missing Conditional {'ison': 'true', 'targetitemcomponent': 'lightcomponent'}",
        )
        # Or instead of And would smoke on unlit full-condition flares.
        assert has(
            broken(lambda a: a.find("Holdable").findall("StatusEffect")[0].set("comparison", "Or")),
            'wants comparison="And"',
        )
        # Always instead of OnActive would smoke while stowed in the arm.
        assert has(
            broken(lambda a: a.find("Holdable").findall("StatusEffect")[0].set("type", "Always")),
            'type="always", want "OnActive"',
        )
        # Wrong particle emitter compared with vanilla flare.
        assert has(
            broken(
                lambda a: a.find("Holdable").findall("StatusEffect")[0].find("ParticleEmitter").set(
                    "particle", "smoke"
                )
            ),
            "do not match installed flare's",
        )
        # Glowstick / EK items must not get a smoke effect.
        def add_glowstick(a: ET.Element) -> None:
            extra = ET.SubElement(
                a.find("Holdable"), "StatusEffect",
                type="OnActive", target="Contained", targets="glowstick", targetslot="0", comparison="And",
            )
            ET.SubElement(extra, "ParticleEmitter", particle="flare")

        assert has(broken(add_glowstick), "targets ['glowstick']; want one of ['flare', 'alienflare']")
        # Smoke placed outside Holdable (e.g. on ItemComponent) would not be gated on held.
        def on_item_component(a: ET.Element) -> None:
            extra = ET.SubElement(a.find("ItemComponent"), "StatusEffect", type="Always", target="Contained")
            ET.SubElement(extra, "ParticleEmitter", particle="flare")

        assert has(broken(on_item_component), "belongs in <Holdable> OnActive")

    def test_smoke_slot1_names_everything_the_launcher_takes(self) -> None:
        """Slot 1's RequiredItem names the launcher's whole load; without it the game drops it."""
        launcher = item(LAUNCHER)
        takes = {
            name
            for container in launcher.findall("ItemContainer")
            for name in medic_arm.accepted(container)
        }
        assert takes == set(diver_arm.LAUNCHER_LOAD)
        for effect in launcher.find("Holdable").findall("StatusEffect"):
            if effect.get("targetslot") == "1":
                required = effect.findall("RequiredItem")
                assert len(required) == 1
                assert set(engine.split_list(required[0].get("items"))) == takes

        def slot1_required(a: ET.Element) -> list[ET.Element]:
            return [
                effect.find("RequiredItem")
                for effect in a.find("Holdable").findall("StatusEffect")
                if effect.get("targetslot") == "1"
            ]

        for change, why in (
            (lambda r: r.attrib.pop("items"), "no identifiers: dropped at load"),
            (lambda r: r.set("items", "flare,alienflare,glowstick,ek_chemlight"), "one load missing"),
            (lambda r: r.set("requireempty", "false"), "not an empty-slot test"),
        ):
            copy_launcher = item(LAUNCHER)
            change(slot1_required(copy_launcher)[0])
            assert has(launcher_problems(copy_launcher), "slot 1 wants RequiredItem"), why

    def test_every_statuseffect_required_item_names_identifiers(self) -> None:
        """No StatusEffect RequiredItem in the package names nothing; one that does is named."""
        defined = {
            identifier: (path.name, element, False)
            for path in sorted((PACKAGE / "Items").glob("*.xml"))
            for identifier, element in mod_items(path.name).items()
        }
        assert LAUNCHER in defined
        assert list(diver_arm.check_required_items(defined)) == []
        for attribute in diver_arm.RELATED_ITEM_IDS:
            alone = ET.fromstring(
                f'<Item identifier="x"><Holdable><StatusEffect type="OnActive">'
                f'<RequiredItem {attribute}="flare" type="Contained" /></StatusEffect></Holdable></Item>'
            )
            assert list(diver_arm.check_required_items({"x": ("t.xml", alone, False)})) == [], attribute
        broken = copy.deepcopy(defined[LAUNCHER][1])
        for required in broken.iter("RequiredItem"):
            required.attrib.pop("items")
        problems = list(diver_arm.check_required_items({LAUNCHER: ("diverarm.xml", broken, False)}))
        assert len(problems) == 2, problems
        assert has(problems, "names no items, identifiers or tags")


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

    def test_wrist_sonar_and_sonar_icon_checks_run(self) -> None:
        """The wrist sonar and the sonar's icon are checked by the part itself."""
        defined = self.defined()
        arm = defined[diver_arm.ARM_ID][1]
        mount = diver_arm.mount_sprites(arm.find("Wearable"))[0]
        ET.SubElement(
            mount,
            "Conditional",
            {"mode": "3", "targetitemcomponent": "SwappableProsthetic"},
        )
        ET.SubElement(defined[SONAR][1], "InventoryIcon", {"sheetindex": "0,0"})
        problems = self.run_part(defined)
        assert has(problems, "wrist sonar has 1 Conditional(s); want none")
        assert has(problems, "InventoryIcon")

    def test_the_launcher_loads_the_installed_lights(self) -> None:
        """Vanilla's flare, alien flare and glowstick each light and stack to eight."""
        load = diver_arm.VANILLA_LOAD
        assert list(diver_arm.check_load(self.index.items, load, "launcher")) == []
        defined = self.defined()
        containable = defined[LAUNCHER][1].find("ItemContainer/Containable")
        containable.set("items", containable.get("items", "") + ",oxygentank")
        assert has(self.run_part(defined), "Containable items")
        problems = list(diver_arm.check_load(self.index.items, ("oxygentank",), "launcher"))
        assert has(problems, "oxygentank, which has no LightComponent"), problems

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
            # The shared flashlight comes with it.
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


@unittest.skipUnless(EK_FILE.is_file(), "EK Utility is not installed beside the game")
class EKUtilityLoadTest(unittest.TestCase):
    """The launcher's EK entries name the installed EK lights (read only, never changed)."""

    def test_ek_lights_light_and_stack(self) -> None:
        """Each ek_chemlight and the electro flare has a light and stacks to eight."""
        items: dict[str, ET.Element] = {}
        tagged: list[str] = []
        for element, _ in engine.loaded_prefabs(engine.parse_xml(EK_FILE)):
            identifier = (element.get("identifier") or "").lower()
            items[identifier] = element
            if "ek_chemlight" in engine.split_list(element.get("tags")):
                tagged.append(identifier)
        assert tagged, "no item tagged ek_chemlight"
        ids = (*tagged, "ekutility_electroflare")
        assert list(diver_arm.check_load(items, ids, "launcher")) == []


if __name__ == "__main__":
    unittest.main()
