"""Tests for tests/checks/quality.py (arm quality and the gun slot) on the real item files.

Run from the repo root with ``python -m unittest discover -s tests -p "test_*.py"``
(or pytest, or ``python tests/test_quality.py``). The first classes run the checks on
the real ``Items/*.xml`` against small stand-ins for the game items (their relevant
parts copied from the installed files), then break one rule on a copy and expect that
rule's message. The last class runs against the installed game and is skipped when it
is not installed: every tool's quality stats equal its installed counterpart's, and the
numbers tests/lua/quality.lua stands in for, and Lua/quality.lua's fallback shot cost, are
the installed ones.
"""

import copy
import os
import re
import sys
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parent))

import check_xml  # noqa: E402
from checks import engine, quality  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
PACKAGE = REPO / "ProstheticsPlus"
GAME_DIR = Path(os.environ.get("BAROTRAUMA_DIR", check_xml.DEFAULT_GAME_DIR))
LUA_SUITE = REPO / "tests" / "lua" / "quality.lua"
FILES = (
    "utilityarm.xml",
    "medicarm.xml",
    "diverarm.xml",
    "securityarm.xml",
    "descendantarms.xml",
    "armlight.xml",
)
GUN = quality.GUN_ID
DLC = "%ModDir:Home &amp; Harbor Expansion%/Content"

# Stand-ins for the parts of the game items the quality checks read (weapons.xml:134-190
# harpoongun, :1820-1890 harpooncoilrifle, tools.xml divingknife).
HARPOONGUN = """<Item identifier="harpoongun">
  <Sprite texture="Content/w.png" sourcerect="0,203,181,39" depth="0.55" origin="0.5,0.5"/>
  <RangedWeapon reload="1.75">
    <Sound file="Content/Items/Weapons/HarpoonGun1.ogg" type="OnUse" range="1000" />
    <Sound file="Content/Items/Weapons/HarpoonGun2.ogg" type="OnUse" range="1000" />
    <Sound file="Content/Items/Weapons/HarpoonGun3.ogg" type="OnUse" range="1000" />
    <StatusEffect type="OnUse" target="This">
      <Explosion range="150.0" force="5" shockwave="false" smoke="false" flames="false" flash="false" sparks="false" underwaterbubble="false" camerashake="6.0" />
    </StatusEffect>
  </RangedWeapon>
  <ItemContainer capacity="1" maxstacksize="6" containedstateindicatorslot="0" containedstateindicatorstyle="spear"><Containable items="harpoonammo"/>
    <SlotIcon slotindex="0" texture="Content/UI/StatusMonitorUI.png" sourcerect="0,448,64,64" origin="0.5,0.5" />
    <SlotIcon slotindex="1" texture="Content/UI/StatusMonitorUI.png" sourcerect="320,448,64,64" origin="0.5,0.5" />
    <SubContainer capacity="1" maxstacksize="1"><Containable items="flashlight" hide="false" itempos="18,12" setactive="true"/></SubContainer>
  </ItemContainer>
  <Quality><QualityStat stattype="FirepowerMultiplier" value="0.1"/></Quality>
</Item>"""
COIL = """<Item identifier="harpooncoilrifle">
  <Sprite texture="Content/Items/Weapons/weapons_new.png" sourcerect="262,383,179,49" depth="0.55"/>
  <RangedWeapon launchimpulse="30.0" maxchargetime="0.25" reload="1.5" weapondamagemodifier="1.25" spread="0.2" unskilledspread="5" holdtrigger="true">
    <Sound file="Content/Items/Weapons/WEAPON_harpoonCoilRifleShot1.ogg" type="OnUse" range="2000" />
    <Sound file="Content/Items/Weapons/WEAPON_harpoonCoilRifleShot2.ogg" type="OnUse" range="2000" />
    <Sound file="Content/Items/Weapons/WEAPON_harpoonCoilRifleShot3.ogg" type="OnUse" range="2000" />
    <ChargeSound file="Content/Items/Weapons/WEAPON_harpoonCoilRifleChargeUp.ogg" range="500" />
  </RangedWeapon>
  <Quality><QualityStat stattype="FirepowerMultiplier" value="0.1"/></Quality>
</Item>"""
DIVINGKNIFE = """<Item identifier="divingknife">
  <Quality><QualityStat stattype="StrikingPowerMultiplier" value="0.1"/></Quality>
</Item>"""
HANDHELDSONAR = '<Item identifier="handheldsonar"><Quality/></Item>'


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


def stand_in_index() -> SimpleNamespace:
    """Return an index of the stand-ins (the checks read only ``items``)."""
    items = {}
    for text in (HARPOONGUN, COIL, DIVINGKNIFE, HANDHELDSONAR):
        element = ET.fromstring(text)
        items[element.get("identifier") or ""] = element
    return SimpleNamespace(items=items)


def has(problems: list[str], text: str) -> bool:
    """Tell whether one of the problems contains the text."""
    return any(text in problem for problem in problems)


def gun_problems(change=None) -> list[str]:
    """Return the gun's quality problems on the stand-ins, after ``change(gun)``."""
    defined = mod_items()
    if change is not None:
        change(defined[GUN][1])
    return list(quality.check_quality([GUN], defined, stand_in_index()))


class ArmQualityTest(unittest.TestCase):
    """Each arm has one Quality component with no stats and a skill in its recipe."""

    def test_every_arm_has_one(self) -> None:
        """All ten arms, as written."""
        defined = mod_items()
        for arm_id in quality.ARM_IDS:
            assert arm_id in defined, arm_id
            source, arm, _ = defined[arm_id]
            assert list(quality.check_arm_quality(arm, arm_id)) == [], arm_id

    def test_missing_or_with_stats(self) -> None:
        """No Quality, two, or one with stats: each is named."""
        arm = mod_items()["diverarmprosthetic"][1]
        bare = copy.deepcopy(arm)
        bare.remove(bare.find("Quality"))
        assert has(list(quality.check_arm_quality(bare, "arm")), "want one <Quality>")
        two = copy.deepcopy(arm)
        two.append(ET.Element("Quality"))
        assert has(list(quality.check_arm_quality(two, "arm")), "found 2")
        stats = copy.deepcopy(arm)
        ET.SubElement(stats.find("Quality"), "QualityStat", stattype="X", value="1")
        assert has(list(quality.check_arm_quality(stats, "arm")), "has stats")

    def test_recipe_without_a_skill(self) -> None:
        """Every arm's recipe has a skill; without one, or without a recipe, it is named."""
        want = "want a RequiredSkill in each Fabricate"
        for arm_id in quality.ARM_IDS:
            arm = copy.deepcopy(mod_items()[arm_id][1])
            recipe = arm.find("Fabricate")
            for skill in recipe.findall("RequiredSkill"):
                recipe.remove(skill)
            assert has(list(quality.check_arm_quality(arm, arm_id)), want), arm_id
            arm.remove(recipe)
            assert has(list(quality.check_arm_quality(arm, arm_id)), want), arm_id


class ToolQualityTest(unittest.TestCase):
    """Each tool has its counterpart's stats, or none when its counterpart has none."""

    def test_gun_and_knife_inherit_their_counterparts(self) -> None:
        """The real gun and knife pass on the stand-ins; clearing Quality is named."""
        defined = mod_items()
        ids = [GUN, "diverarm_knife"]
        assert list(quality.check_quality(ids, defined, stand_in_index())) == []
        knife = defined["diverarm_knife"][1]
        ET.SubElement(knife.find("ClearAll"), "Quality")
        problems = list(quality.check_quality(["diverarm_knife"], defined, stand_in_index()))
        assert has(problems, "quality stats [] are not the installed divingknife's")

    def test_a_tool_without_stats_stays_without(self) -> None:
        """The sonar's counterpart has none; stats on the sonar are named."""
        defined = mod_items()
        assert list(quality.check_quality(["diverarm_sonar"], defined, stand_in_index())) == []
        sonar = defined["diverarm_sonar"][1]
        ET.SubElement(
            ET.SubElement(sonar, "Quality"), "QualityStat", stattype="X", value="0.1"
        )
        problems = list(quality.check_quality(["diverarm_sonar"], defined, stand_in_index()))
        assert has(problems, "its counterpart has none")

    def test_counterpart_without_stats_is_named(self) -> None:
        """A counterpart with no stats cannot be copied from."""
        index = stand_in_index()
        index.items["divingknife"] = ET.fromstring('<Item identifier="divingknife"/>')
        problems = list(quality.check_quality(["diverarm_knife"], mod_items(), index))
        assert has(problems, "has no quality stats to copy")


class GunSlotTest(unittest.TestCase):
    """The merged gun has two slots (spears, gun slot at index 1) and no flashlight slot."""

    def slot(self, gun: ET.Element) -> ET.Element:
        found = quality.gun_slot(gun)
        assert found is not None
        return found

    def test_clean_and_merged(self) -> None:
        """The real gun passes; merged onto harpoongun it has two slots and no flashlight."""
        assert gun_problems() == []
        defined = mod_items()
        _, merged, err = quality.built(GUN, defined, stand_in_index())
        assert err is None and merged is not None
        container = merged.find("ItemContainer")
        assert container is not None
        assert container.get("capacity") == "1"
        assert container.get("maxstacksize") == "6"
        assert container.get("containedstateindicatorslot") == "0"
        assert container.get("containedstateindicatorstyle") == "spear"
        assert [c.get("items") for c in container.findall("Containable")] == ["harpoonammo"]
        subs = container.findall("SubContainer")
        assert len(subs) == 1
        assert quality.merged_gun_slot_index(merged) == 1
        assert not any(
            "flashlight" in engine.split_list(engine.attr(c, "items"))
            for c in container.iter("Containable")
        )
        direct_icons = container.findall("SlotIcon")
        assert [i.get("slotindex") for i in direct_icons] == ["0"]
        slot_icons = quality._merged_slot_icons(container, 2)
        assert slot_icons[0] is direct_icons[0]
        assert direct_icons[0].get("sourcerect") == quality.SPEAR_ICON_RECT
        assert slot_icons[1] is subs[0].find("SlotIcon")

    def test_lua_gun_slot_agrees_with_xml(self) -> None:
        """Q.GUN_SLOT in Lua/quality.lua agrees with the merged gun XML and the checker."""
        defined = mod_items()
        _, merged, err = quality.built(GUN, defined, stand_in_index())
        assert err is None and merged is not None
        xml_slot = quality.merged_gun_slot_index(merged)
        text = (PACKAGE / "Lua" / "quality.lua").read_text(encoding="utf-8")
        match = re.search(r"^Q\.GUN_SLOT\s*=\s*(\d+)\b", text, re.M)
        assert match is not None
        lua_slot = int(match.group(1))
        assert lua_slot == xml_slot == quality.GUN_SLOT == 1

    def test_items_and_exclusion(self) -> None:
        """The list, the exclusion, allowvariants and hide are each named."""
        def wider(gun: ET.Element) -> None:
            self.slot(gun).find("Containable").set("items", "harpoongun,harpooncoilrifle,revolver")

        assert has(gun_problems(wider), "must list exactly harpoongun,harpooncoilrifle")

        def open_without_lua(gun: ET.Element) -> None:
            del self.slot(gun).find("Containable").attrib["excludeditems"]

        assert has(gun_problems(open_without_lua), "takes nothing without LuaCs")

        def variants(gun: ET.Element) -> None:
            self.slot(gun).find("Containable").set("allowvariants", "true")

        assert has(gun_problems(variants), 'allowvariants="false"')

        def shown(gun: ET.Element) -> None:
            self.slot(gun).find("Containable").set("hide", "false")

        assert has(gun_problems(shown), 'hide="true"')

    def test_slot_index_and_size(self) -> None:
        """Keeping the flashlight SubContainer shifts the gun slot to 2; capacity 2 is named."""
        def keep_flashlight(gun: ET.Element) -> None:
            container = gun.find("ItemContainer")
            for sub in container.findall("SubContainer"):
                if not sub.attrib and len(sub) == 0:
                    ET.SubElement(sub, "Containable", itempos="18,0")
                    break

        problems = gun_problems(keep_flashlight)
        assert has(problems, "keeps a flashlight Containable"), problems
        assert has(problems, "the gun slot is slot 2, want 1"), problems
        assert has(problems, "has 3 slot(s) and 2 SubContainer(s), want 2 slots"), problems

        def bigger(gun: ET.Element) -> None:
            self.slot(gun).set("capacity", "2")

        assert has(gun_problems(bigger), 'capacity="1"')

    def test_flashlight_hint_and_spear_hint(self) -> None:
        """A surviving flashlight SlotIcon or missing spear SlotIcon is named."""
        def keep_flashlight_icon(gun: ET.Element) -> None:
            container = gun.find("ItemContainer")
            for icon in container.findall("SlotIcon"):
                if not icon.attrib and len(icon) == 0:
                    container.remove(icon)
                    break

        assert has(gun_problems(keep_flashlight_icon), 'direct SlotIcon slotindex="1"')

        def drop_spear_icon(gun: ET.Element) -> None:
            container = gun.find("ItemContainer")
            for icon in container.findall("SlotIcon"):
                if icon.get("slotindex") == "0":
                    icon.attrib.clear()
                    break

        assert has(gun_problems(drop_spear_icon), "lost the spear SlotIcon on slot 0")

        def swap_icons(gun: ET.Element) -> None:
            container = gun.find("ItemContainer")
            kept, empty = container.findall("SlotIcon")[:2]
            assert kept.get("slotindex") == "0" and not empty.attrib
            index = list(container).index(kept)
            container.remove(empty)
            container.insert(index, empty)

        assert has(gun_problems(swap_icons), "want the harpoon gun's spear hint")

    def test_no_slot(self) -> None:
        """Without the SubContainer the slot is missing."""
        def gone(gun: ET.Element) -> None:
            quality.undo_gun_slot(gun)

        assert has(gun_problems(gone), "no gun slot")

    def test_slot_icon(self) -> None:
        """The empty gun slot shows a hint icon."""
        def bare(gun: ET.Element) -> None:
            for slot in gun.iter("SubContainer"):
                for icon in slot.findall("SlotIcon"):
                    slot.remove(icon)

        assert has(gun_problems(bare), "wants one SlotIcon")


class GunLookTest(unittest.TestCase):
    """The coil-rifle look: overlay and slats, shown by HoldTrigger only."""

    def decoratives(self, gun: ET.Element) -> list[ET.Element]:
        return gun.findall("DecorativeSprite")

    def test_conditional(self) -> None:
        """Each sprite needs the HoldTrigger conditional on the RangedWeapon."""
        def other(gun: ET.Element) -> None:
            self.decoratives(gun)[1].find("Conditional").set("holdtrigger", "false")

        assert has(gun_problems(other), 'holdtrigger="true" targetitemcomponent="RangedWeapon"')

        def missing(gun: ET.Element) -> None:
            sprite = self.decoratives(gun)[0]
            sprite.remove(sprite.find("Conditional"))

        assert has(gun_problems(missing), "wants one Conditional")

    def test_overlay(self) -> None:
        """The overlay is the gun's sprite, tinted, just in front of it."""
        def recut(gun: ET.Element) -> None:
            self.decoratives(gun)[0].set("sourcerect", "64,360,182,28")

        assert has(gun_problems(recut), "the overlay's sourcerect is not the gun sprite's")

        def light(gun: ET.Element) -> None:
            self.decoratives(gun)[0].set("color", "1,1,1,1")

        assert has(gun_problems(light), "the overlay's color is not 0.42,0.42,0.46,1.0")

        def behind(gun: ET.Element) -> None:
            self.decoratives(gun)[0].set("depth", "0.56")

        assert has(gun_problems(behind), "is not just in front of the gun's 0.55")

    def test_slats(self) -> None:
        """The slats are the given rect, inside the coil-rifle's sprite on its texture."""
        def moved(gun: ET.Element) -> None:
            self.decoratives(gun)[1].set("sourcerect", "0,0,25,10")

        assert has(gun_problems(moved), "the slats' sourcerect is not [267, 389, 25, 10]")

        def texture(gun: ET.Element) -> None:
            self.decoratives(gun)[1].set("texture", "Content/Items/Weapons/weapons.png")

        assert has(gun_problems(texture), "not on the harpooncoilrifle's texture")
        index = stand_in_index()
        index.items["harpooncoilrifle"].find("Sprite").set("sourcerect", "0,0,10,10")
        problems = list(quality.check_quality([GUN], mod_items(), index))
        assert has(problems, "the slats are not inside the harpooncoilrifle's sprite")


class GunSoundsTest(unittest.TestCase):
    """The gun's charge sound and mutually exclusive harpoon / coil-rifle shot sounds."""

    def test_clean_and_merged(self) -> None:
        """The real gun passes; merged onto harpoongun it keeps Explosion and drops plain Sounds."""
        assert gun_problems() == []
        defined = mod_items()
        _, merged, err = quality.built(GUN, defined, stand_in_index())
        assert err is None and merged is not None
        weapon = merged.find("RangedWeapon")
        assert weapon.findall("Sound") == []
        assert len(weapon.findall("ChargeSound")) == 1
        effects = weapon.findall("StatusEffect")
        assert len(effects) == 3
        assert effects[0].find("Explosion") is not None
        assert effects[0].find("Conditional") is None
        assert effects[1].find("Conditional").get("HoldTrigger") == "false"
        assert effects[2].find("Conditional").get("HoldTrigger") == "true"

    def test_rules_bite(self) -> None:
        """Un-cleared plain Sound, bad ChargeSound, lost Explosion, bad Conditionals or files."""
        def keep_plain(gun: ET.Element) -> None:
            weapon = gun.find("RangedWeapon")
            weapon.remove(weapon.find("ClearAll"))

        assert has(gun_problems(keep_plain), "unconditional OnUse <Sound>")

        def no_charge(gun: ET.Element) -> None:
            weapon = gun.find("RangedWeapon")
            weapon.remove(weapon.find("ChargeSound"))

        assert has(gun_problems(no_charge), "ChargeSound does not match")

        def wrong_charge_range(gun: ET.Element) -> None:
            gun.find("RangedWeapon/ChargeSound").set("range", "1000")

        assert has(gun_problems(wrong_charge_range), "ChargeSound does not match")

        def lose_explosion(gun: ET.Element) -> None:
            # Dropping the index-0 placeholder merges the first conditional StatusEffect into Explosion.
            weapon = gun.find("RangedWeapon")
            weapon.remove(weapon.findall("StatusEffect")[0])

        assert has(gun_problems(lose_explosion), "unconditional OnUse StatusEffect with <Explosion>")

        def both_true(gun: ET.Element) -> None:
            gun.find("RangedWeapon").findall("StatusEffect")[1].find("Conditional").set(
                "HoldTrigger", "true"
            )

        assert has(gun_problems(both_true), "missing OnUse sound StatusEffect for plain mode")

        def no_force(gun: ET.Element) -> None:
            del gun.find("RangedWeapon").findall("StatusEffect")[2].attrib["forceplaysounds"]

        assert has(gun_problems(no_force), 'forceplaysounds="true"')

        def wrong_file(gun: ET.Element) -> None:
            gun.find("RangedWeapon").findall("StatusEffect")[2].find("Sound").set(
                "file", "Content/Items/Weapons/HarpoonGun1.ogg"
            )

        assert has(gun_problems(wrong_file), "coil OnUse sound StatusEffect sounds")

        def typed_sound(gun: ET.Element) -> None:
            gun.find("RangedWeapon").findall("StatusEffect")[1].find("Sound").set("type", "OnUse")

        assert has(gun_problems(typed_sound), "should not set type=")


def launcher_problems(change=None) -> list[str]:
    """Return the launcher's quality problems on the stand-ins, after ``change(launcher)``."""
    defined = mod_items()
    if change is not None:
        change(defined[quality.LAUNCHER_ID][1])
    return list(quality.check_quality([quality.LAUNCHER_ID], defined, stand_in_index()))


class LauncherLookTest(unittest.TestCase):
    """The flare launcher wears the gun's sprite and coil-rifle look, shown by SwingWhenUsing."""

    def decoratives(self, launcher: ET.Element) -> list[ET.Element]:
        return launcher.findall("DecorativeSprite")

    def test_clean(self) -> None:
        """The real launcher passes; it is untinted and its conditional is the Holdable's."""
        assert launcher_problems() == []
        launcher = mod_items()[quality.LAUNCHER_ID][1]
        assert launcher.get("SpriteColor") is None
        for decorative in self.decoratives(launcher):
            assert decorative.find("Conditional").attrib == {
                "SwingWhenUsing": "true", "targetitemcomponent": "Holdable"
            }
        assert launcher.find("Holdable").get("swingamount") is None

    def test_the_gun_look_is_not_changed(self) -> None:
        """The gun keeps its HoldTrigger look; the launcher's sprites equal its own."""
        assert gun_problems() == []
        gun = mod_items()[GUN][1]
        for decorative in gun.findall("DecorativeSprite"):
            assert decorative.find("Conditional").get("HoldTrigger") == "true"

    def test_rules_bite(self) -> None:
        """A different conditional, sprite, count or a swing is named."""
        def gun_conditional(launcher: ET.Element) -> None:
            conditional = self.decoratives(launcher)[0].find("Conditional")
            conditional.attrib.clear()
            conditional.attrib.update({"HoldTrigger": "true", "targetitemcomponent": "RangedWeapon"})

        assert has(launcher_problems(gun_conditional), 'SwingWhenUsing="true" targetitemcomponent')

        def missing(launcher: ET.Element) -> None:
            sprite = self.decoratives(launcher)[1]
            sprite.remove(sprite.find("Conditional"))

        assert has(launcher_problems(missing), "wants one Conditional")

        def recolour(launcher: ET.Element) -> None:
            self.decoratives(launcher)[0].set("color", "1,1,1,1")

        assert has(launcher_problems(recolour), "a DecorativeSprite differs")

        def one(launcher: ET.Element) -> None:
            launcher.remove(self.decoratives(launcher)[1])

        assert has(launcher_problems(one), "found 1")

        def resprite(launcher: ET.Element) -> None:
            launcher.find("Sprite").set("sourcerect", "0,0,1,1")

        assert has(launcher_problems(resprite), "its Sprite is not the diverarm_harpoongun's")

        def swing(launcher: ET.Element) -> None:
            launcher.find("Holdable").set("swingamount", "5,5")

        assert has(launcher_problems(swing), "SwingWhenUsing must move nothing")


class UndoTest(unittest.TestCase):
    """The drift checks undo exactly this change's Quality and slot edits."""

    def test_undo_quality(self) -> None:
        """A stat-less Quality the original lacks goes; a ClearAll Quality comes back."""
        original = ET.fromstring(
            "<Item><ClearAll><Price/><Quality/><Upgrade/></ClearAll></Item>"
        )
        changed = ET.fromstring(
            "<Item><ClearAll><Price/><Upgrade/></ClearAll><Quality/></Item>"
        )
        quality.undo_quality(changed, original)
        assert engine.diff_elements(changed, original) is None
        with_stats = ET.fromstring(
            '<Item><Quality><QualityStat stattype="X" value="1"/></Quality></Item>'
        )
        quality.undo_quality(with_stats, ET.fromstring("<Item/>"))
        assert with_stats.find("Quality") is not None

    def test_undo_gun_slot(self) -> None:
        """Without original only the gun slot goes; with DLC original the ItemContainer matches it."""
        gun = copy.deepcopy(mod_items()[GUN][1])
        quality.undo_gun_slot(gun)
        subs = gun.find("ItemContainer").findall("SubContainer")
        assert len(subs) == 1
        assert quality.gun_slot(gun) is None

        gun2 = copy.deepcopy(mod_items()[GUN][1])
        dlc = ET.fromstring(
            '<Item><ItemContainer HideItems="true"><SubContainer><Containable itempos="18,0" />'
            "</SubContainer></ItemContainer></Item>"
        )
        quality.undo_gun_slot(gun2, dlc)
        assert engine.diff_elements(gun2.find("ItemContainer"), dlc.find("ItemContainer")) is None

    def test_undo_gun_sounds(self) -> None:
        """Only the sound ClearAll, ChargeSound and sound StatusEffects go; RequiredSkill stays."""
        gun = copy.deepcopy(mod_items()[GUN][1])
        quality.undo_gun_sounds(gun)
        weapon = gun.find("RangedWeapon")
        assert [child.tag for child in weapon] == ["RequiredSkill"]


def lua_table(name: str) -> dict[str, float | bool]:
    """Return one ``local NAME = { key = value, ... }`` table of tests/lua/quality.lua."""
    text = LUA_SUITE.read_text(encoding="utf-8")
    body = re.search(r"local " + name + r" = \{(.*?)\}", text, re.S)
    assert body is not None, name
    out: dict[str, float | bool] = {}
    for key, value in re.findall(r"(\w+) = ([\w.]+)", body.group(1)):
        out[key] = value == "true" if value in ("true", "false") else float(value)
    return out


@unittest.skipUnless((GAME_DIR / "Content").is_dir(), "Barotrauma is not installed")
class InstalledGameTest(unittest.TestCase):
    """The real items against the installed game and DLC."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.index = check_xml.build_game_index(GAME_DIR)

    def test_clean(self) -> None:
        """Every arm and tool of the package passes against the installed files."""
        defined = mod_items()
        ids = (*quality.ARM_IDS, *quality.TOOL_COUNTERPARTS, *quality.NO_STATS)
        assert list(quality.check_quality(ids, defined, self.index)) == []

    def test_the_tool_table(self) -> None:
        """Each tool's stats are its installed counterpart's, as the README lists them."""
        want = {
            "diverarm_harpoongun": [("firepowermultiplier", 0.1)],
            "diverarm_knife": [("strikingpowermultiplier", 0.1)],
            "securityarm_stunbaton": [("strikingpowermultiplier", 0.25)],
            "utilityarm_weldingtool": [("repairtoolstructurerepairmultiplier", 0.1)],
            "utilityarm_plasmacutter": [
                ("repairtooldeattachtimemultiplier", 0.1),
                ("repairtoolstructuredamagemultiplier", 0.1),
            ],
            "utilityarm_crowbar": [("strikingpowermultiplier", 0.1)],
            "prosthetichmgarm_hmg": [("firepowermultiplier", 0.1)],
            "kinetichammer": [("strikingpowermultiplier", 0.1)],
            "armblade_blade": [("strikingpowermultiplier", 0.1)],
        }
        defined = mod_items()
        for tool, stats in want.items():
            counterpart = engine.resolve_item(quality.TOOL_COUNTERPARTS[tool], self.index.items)
            assert quality.quality_stats(counterpart) == stats, tool
            _, merged, problem = quality.built(tool, defined, self.index)
            assert problem is None and merged is not None, tool
            assert quality.quality_stats(merged) == stats, tool
        for tool, counterpart_id in quality.NO_STATS.items():
            if counterpart_id is not None:
                counterpart = engine.resolve_item(counterpart_id, self.index.items)
                assert not quality.quality_stats(counterpart), counterpart_id
            _, merged, _ = quality.built(tool, defined, self.index)
            assert not quality.quality_stats(merged), tool

    def test_a_cleared_tool_is_named(self) -> None:
        """Clearing the baton's Quality again is named against the installed baton."""
        defined = mod_items()
        ET.SubElement(defined["securityarm_stunbaton"][1].find("ClearAll"), "Quality")
        problems = list(quality.check_quality(["securityarm_stunbaton"], defined, self.index))
        assert has(problems, "are not the installed stunbaton's")

    def test_lua_suite_values_are_the_installed_ones(self) -> None:
        """tests/lua/quality.lua's gun and coil-rifle values are the installed XML's."""
        defined = mod_items()
        _, gun, _ = quality.built(GUN, defined, self.index)
        coil = engine.resolve_item(quality.COIL_ID, self.index.items)
        for name, element in (("GUN_XML", gun), ("COIL_XML", coil)):
            weapon = element.find("RangedWeapon")
            installed = {
                key.lower(): value for key, value in weapon.attrib.items()
            }
            for key, value in lua_table(name).items():
                if isinstance(value, bool):
                    assert engine.is_true(installed.get(key)) == value, (name, key)
                else:
                    assert engine.parse_float(installed.get(key)) == value, (name, key)
            for key in ("launchimpulse", "maxchargetime", "reload", "weapondamagemodifier",
                        "spread", "unskilledspread", "holdtrigger"):
                if key in installed:
                    assert key in lua_table(name), (name, key)

    def test_lua_suite_shot_cost_is_the_installed_one(self) -> None:
        """tests/lua/quality.lua's coil shot cost is the installed coil-rifle's battery cost."""
        coil = engine.resolve_item(quality.COIL_ID, self.index.items)
        costs = [
            engine.parse_float(effect.get("Condition") or effect.get("condition"))
            for effect in coil.find("RangedWeapon").findall("StatusEffect")
            if (effect.get("type") or "").lower() == "onuse"
            and "contained" in (effect.get("target") or "").lower()
            and (effect.get("Condition") or effect.get("condition")) is not None
        ]
        text = LUA_SUITE.read_text(encoding="utf-8")
        lua = re.search(r"local COIL_COST = (-?[\d.]+)", text)
        assert lua is not None
        assert costs == [float(lua.group(1))], costs

    def test_fallback_shot_cost_is_the_installed_one(self) -> None:
        """Lua/quality.lua's fallback coil shot cost (Q.COIL_COST) is the installed one."""
        coil = engine.resolve_item(quality.COIL_ID, self.index.items)
        costs = [
            engine.parse_float(effect.get("Condition") or effect.get("condition"))
            for effect in coil.find("RangedWeapon").findall("StatusEffect")
            if (effect.get("type") or "").lower() == "onuse"
            and "contained" in (effect.get("target") or "").lower()
            and (effect.get("Condition") or effect.get("condition")) is not None
        ]
        text = (PACKAGE / "Lua" / "quality.lua").read_text(encoding="utf-8")
        lua = re.search(r"^Q\.COIL_COST = (-?[\d.]+)$", text, re.M)
        assert lua is not None
        assert costs == [float(lua.group(1))], costs

    def test_gun_sound_files_exist_in_installed_game(self) -> None:
        """Every charge and shot sound on diverarm_harpoongun resolves to an installed file."""
        defined = mod_items()
        source, merged, problem = quality.built(GUN, defined, self.index)
        assert problem is None and merged is not None
        weapon = merged.find("RangedWeapon")
        files = [
            element.get("file")
            for element in weapon.iter()
            if element.tag.lower() in ("chargesound", "sound") and element.get("file")
        ]
        assert len(files) == 7, files
        assert list(engine.check_paths(weapon, source, GAME_DIR, PACKAGE, self.index)) == []

    def test_merged_gun_slots_against_installed_harpoongun(self) -> None:
        """Merged onto the installed harpoongun, slot 0 is spears, slot 1 is the gun slot, no flashlight."""
        defined = mod_items()
        _, merged, problem = quality.built(GUN, defined, self.index)
        assert problem is None and merged is not None
        container = merged.find("ItemContainer")
        assert container is not None
        subs = container.findall("SubContainer")
        assert len(subs) == 1
        assert quality.merged_gun_slot_index(merged) == 1
        assert not any(
            "flashlight" in engine.split_list(engine.attr(c, "items"))
            for c in container.iter("Containable")
        )
        direct_icons = container.findall("SlotIcon")
        assert [i.get("slotindex") for i in direct_icons] == ["0"]
        slot_icons = quality._merged_slot_icons(container, 2)
        assert slot_icons[0] is direct_icons[0]
        assert direct_icons[0].get("sourcerect") == quality.SPEAR_ICON_RECT
        assert slot_icons[1] is subs[0].find("SlotIcon")
        text = (PACKAGE / "Lua" / "quality.lua").read_text(encoding="utf-8")
        match = re.search(r"^Q\.GUN_SLOT\s*=\s*(\d+)\b", text, re.M)
        assert match is not None and int(match.group(1)) == quality.merged_gun_slot_index(merged)


if __name__ == "__main__":
    unittest.main()
