"""Tests for tests/checks/security_arm.py (the Security Arm) on the real item file.

Run from the repo root with ``python -m unittest discover -s tests -p "test_*.py"``
(or pytest, or ``python tests/test_security_arm.py``). The first classes run the arm's
own rules (Wearables, container and mount, texts) on the real ``Items/securityarm.xml``
and need no game install; the last class runs every rule against the installed game
and DLC (the look against the arm blade, the mount's weapons, the recipe and price, the
stun baton) and is skipped when the game is not installed. Each test breaks one rule on
a copy and expects that rule's message.
"""

import copy
import os
import sys
import unittest
import xml.etree.ElementTree as ET
from collections.abc import Callable
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import check_xml  # noqa: E402
from checks import engine, security_arm  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
PACKAGE = REPO / "ProstheticsPlus"
GAME_DIR = Path(os.environ.get("BAROTRAUMA_DIR", check_xml.DEFAULT_GAME_DIR))
ARM, BATON = security_arm.ARM_ID, security_arm.BATON_ID
LABEL = "securityarmprosthetic"


def mod_items(name: str) -> dict[str, ET.Element]:
    """Return the items of one of the package's Item files by identifier."""
    root = engine.parse_xml(PACKAGE / "Items" / name)
    prefabs = engine.loaded_prefabs(root)
    return {(item.get("identifier") or ""): item for item, _ in prefabs}


SECURITY = mod_items("securityarm.xml")
MEDIC = mod_items("medicarm.xml")
TEXTS = engine.parse_xml(PACKAGE / "Texts" / "English.xml")
TEXT_KEYS, _ = check_xml.text_keys([TEXTS])


def item(identifier: str) -> ET.Element:
    """Return a fresh copy of one of the Security Arm items."""
    return copy.deepcopy(SECURITY[identifier])


def own_problems(arm: ET.Element, keys: set[str] | None = None) -> list[str]:
    """Run the rules that need no game install on an arm."""
    out = list(security_arm.check_wearables(arm, LABEL))
    out += security_arm.check_container(arm, LABEL)
    out += security_arm.check_texts(TEXT_KEYS if keys is None else keys, LABEL)
    return out


def has(problems: list[str], text: str) -> bool:
    """Tell whether one of the problems contains the text."""
    return any(text in problem for problem in problems)


def container(arm: ET.Element) -> ET.Element:
    """Return the arm's one ItemContainer."""
    found = arm.find("ItemContainer")
    assert found is not None
    return found


class OwnRuleTest(unittest.TestCase):
    """The arm's own rules: clean, and each break named."""

    def broken(self, change: Callable[[ET.Element], None]) -> list[str]:
        """Return the problems of a copy of the arm after ``change``."""
        arm = item(ARM)
        change(arm)
        return own_problems(arm)

    def test_clean(self) -> None:
        """The real arm passes its own rules."""
        assert own_problems(item(ARM)) == []

    def test_unreachable_without_lua(self) -> None:
        """The container is closed in the XML: no inventory drawn, no drag and drop."""
        for name in ("drawinventory", "allowdraganddrop"):
            problems = self.broken(lambda a, n=name: container(a).set(n, "true"))
            assert has(problems, f'ItemContainer needs {name}="false"'), name

    def test_swaps_refused_and_contents_removed(self) -> None:
        """Swapping a contained item is refused; deconstruct removes the contents."""
        problems = self.broken(
            lambda a: container(a).set("allowswappingcontaineditems", "true")
        )
        assert has(problems, 'allowswappingcontaineditems="false"')

    def test_no_locked(self) -> None:
        """``locked`` is not read by the game, so it is left out."""
        problems = self.broken(lambda a: container(a).set("locked", "true"))
        assert has(problems, "sets locked")

    def test_second_container(self) -> None:
        """A second ItemContainer would hold tools the arm cannot stow."""
        problems = self.broken(lambda a: a.append(ET.Element("ItemContainer")))
        assert has(problems, "expected exactly one ItemContainer, found 2")

    def test_built_in_slots_take_only_the_two_tools(self) -> None:
        """The built-in slots take exactly the baton and the flashlight, no variants."""
        def widen(arm: ET.Element) -> None:
            containable = container(arm).find("Containable")
            assert containable is not None
            containable.set("items", "securityarm_stunbaton,armflashlight,revolver")

        assert has(self.broken(widen), "the built-in slots' Containable takes")

        def variants(arm: ET.Element) -> None:
            containable = container(arm).find("Containable")
            assert containable is not None
            del containable.attrib["allowvariants"]

        assert has(self.broken(variants), "the built-in slots' Containable takes")

    def test_weapon_before_the_built_in_tools(self) -> None:
        """The weapon slot is the SubContainer, after the built-in slots."""
        def swap(arm: ET.Element) -> None:
            box = container(arm)
            main = box.find("Containable")
            sub = box.find("SubContainer/Containable")
            assert main is not None and sub is not None
            first, second = main.get("items") or "", sub.get("items") or ""
            main.set("items", second)
            sub.set("items", first)

        problems = self.broken(swap)
        assert has(problems, "the built-in slots' Containable takes")
        assert has(problems, "the mount takes")

    def test_mount_list(self) -> None:
        """The mount takes exactly the listed weapons by identifier, no variants."""
        def add(arm: ET.Element) -> None:
            sub = container(arm).find("SubContainer/Containable")
            assert sub is not None
            sub.set("items", (sub.get("items") or "") + ",rifle")

        assert has(self.broken(add), "the mount takes")

        def variants(arm: ET.Element) -> None:
            sub = container(arm).find("SubContainer/Containable")
            assert sub is not None
            sub.set("allowvariants", "true")

        assert has(self.broken(variants), "the mount takes")

    def test_one_mount_slot(self) -> None:
        """One SubContainer of capacity 1."""
        problems = self.broken(
            lambda a: container(a).find("SubContainer").set("capacity", "2")
        )
        assert has(problems, 'the mount SubContainer needs capacity="1"')
        problems = self.broken(
            lambda a: container(a).remove(container(a).find("SubContainer"))
        )
        assert has(problems, "want one SubContainer (the mount), found 0")

    def test_built_in_tools(self) -> None:
        """Two built-in slots spawning the baton, then the flashlight."""
        problems = self.broken(
            lambda a: container(a).set(
                "spawnwithid", "armflashlight,securityarm_stunbaton"
            )
        )
        assert has(problems, "spawnwithid is armflashlight,securityarm_stunbaton")
        problems = self.broken(lambda a: container(a).set("capacity", "3"))
        assert has(problems, "capacity 3, want 2")

    def test_a_hand_sprite_for_each_mode(self) -> None:
        """Modes 0 to 3 each have one hand sprite that shows the hand."""
        def drop_weapon_mode(arm: ET.Element) -> None:
            wearable = arm.find("Wearable")
            assert wearable is not None
            wearable.remove(wearable.findall("Sprite")[4])

        problems = self.broken(drop_weapon_mode)
        assert has(problems, "hand sprites by mode {0: 1, 1: 1, 2: 1}")

        def hide(arm: ET.Element) -> None:
            wearable = arm.find("Wearable")
            assert wearable is not None
            wearable.findall("Sprite")[4].set("sourcerect", "0,0,1,1")

        problems = self.broken(hide)
        assert has(problems, "mode 3 sprite hides the hand")
        assert has(problems, "mode 3 sprite is not a copy of its mode 0 hand")

    def test_force_mode(self) -> None:
        """A forced mode would lock the arm."""
        problems = self.broken(
            lambda a: a.find("SwappableProsthetic").set("ForceMode", "1")
        )
        assert has(problems, "SwappableProsthetic sets ForceMode")

    def test_texts(self) -> None:
        """Names, descriptions and modes 1 and 2; no mode 3 name."""
        keys = set(TEXT_KEYS)
        keys.discard(f"armwheel.{ARM}.mode2")
        keys.discard(f"entitydescription.{BATON}")
        problems = own_problems(item(ARM), keys)
        assert has(problems, f"no armwheel.{ARM}.mode2 text")
        assert has(problems, f"no entitydescription.{BATON} text")
        keys = set(TEXT_KEYS) | {f"armwheel.{ARM}.mode3"}
        assert has(own_problems(item(ARM), keys), "instead of the weapon's own name")


@unittest.skipUnless((GAME_DIR / "Content").is_dir(), "Barotrauma is not installed")
class InstalledGameTest(unittest.TestCase):
    """The real arm against the installed game and DLC."""

    index: engine.GameIndex

    @classmethod
    def setUpClass(cls) -> None:
        cls.index = check_xml.build_game_index(GAME_DIR)

    def defined(self) -> dict[str, tuple[str, ET.Element, bool]]:
        """Return the package's items as check_items collects them."""
        out = {}
        files = (("Items/securityarm.xml", SECURITY), ("Items/medicarm.xml", MEDIC))
        for name, items in files:
            for identifier, element in items.items():
                out[identifier] = (name, copy.deepcopy(element), False)
        return out

    def run_part(self, defined: dict[str, tuple[str, ET.Element, bool]]) -> list[str]:
        """Run the Security Arm part as check_xml does."""
        return list(
            security_arm.check_part(defined, GAME_DIR, PACKAGE, self.index, TEXT_KEYS)
        )

    def broken(
        self, change: Callable[[ET.Element], None], identifier: str = ARM
    ) -> list[str]:
        """Return the part's problems after ``change`` on a copy of one item."""
        defined = self.defined()
        change(defined[identifier][1])
        return self.run_part(defined)

    def test_clean(self) -> None:
        """The real arm and baton pass every rule against the installed files."""
        assert self.run_part(self.defined()) == []

    def test_mount_weapons_exist_and_are_one_handed(self) -> None:
        """Each listed weapon is installed, one-handed, not thrown, cuffs or a baton."""
        label = LABEL
        assert not list(security_arm.check_mount_list(self.index, label))
        cases = {
            "rifle": "no two-handed entry",
            "nosuchweapon": "is no installed game or DLC item",
            "stunbaton": "the arm has its own stun baton",
            "fraggrenade": "want one Holdable or MeleeWeapon (no throwable)",
        }
        for identifier, want in cases.items():
            ids = (identifier,)
            problems = list(security_arm.check_mount_list(self.index, label, ids))
            assert has(problems, want), (identifier, problems)
        ids = ("handcuffs",)
        problems = list(security_arm.check_mount_list(self.index, label, ids))
        assert problems, problems

    def test_look(self) -> None:
        """Sprite, icon, body and worn sprites are the DLC arm blade's; tint pinned."""
        problems = self.broken(
            lambda a: a.find("Sprite").set("sourcerect", "121,1,22,71")
        )
        assert has(problems, "<Sprite> differs from armbladeprosthetic's")
        problems = self.broken(
            lambda a: a.find("Wearable").findall("Sprite")[0].set("scale", "1.0")
        )
        want = "Wearable[0] forearm sprite differs from armbladeprosthetic's"
        assert has(problems, want)
        problems = self.broken(
            lambda a: a.find("Wearable").findall("Sprite")[1].set("origin", "0.5,0.5")
        )
        assert has(problems, "hand sprite differs from armbladeprosthetic's")
        problems = self.broken(lambda a: a.set("SpriteColor", "185,225,195,255"))
        assert has(problems, "want 235,195,190,255 on both")
        problems = self.broken(
            lambda a: a.set("tags", "smallitem,prosthetic,multimodeprosthetic,weapon")
        )
        assert has(problems, "tags are")

    def test_recipe(self) -> None:
        """The Medic Arm's fabricator and time, weapons 50, the three ingredients."""
        def ingredient(arm: ET.Element) -> None:
            arm.find("Fabricate").findall("RequiredItem")[1].set("amount", "3")

        assert has(self.broken(ingredient), "Fabricate takes")
        problems = self.broken(
            lambda a: a.find("Fabricate/RequiredSkill").set("identifier", "medical")
        )
        assert has(problems, "RequiredSkill is [('medical', '50')]")
        problems = self.broken(
            lambda a: a.find("Fabricate").set("requiresrecipe", "true")
        )
        assert has(problems, "requiresrecipe is true")
        problems = self.broken(
            lambda a: a.find("Fabricate").set("suitablefabricators", "fabricator")
        )
        assert has(problems, "Fabricate suitablefabricators is fabricator")

        def by_tag(arm: ET.Element) -> None:
            entry = arm.find("Fabricate").findall("RequiredItem")[2]
            del entry.attrib["identifier"]
            entry.set("tag", "stunner")

        problems = self.broken(by_tag)
        assert has(problems, "a RequiredItem is not named by identifier alone")

    def test_deconstruct(self) -> None:
        """Two alloy and one steel, in the Medic Arm's time."""
        problems = self.broken(lambda a: a.find("Deconstruct/Item").set("amount", "3"))
        assert has(problems, "Deconstruct gives")
        problems = self.broken(lambda a: a.find("Deconstruct").set("time", "10"))
        assert has(problems, "Deconstruct time differs")

    def test_price_store_and_loot(self) -> None:
        """900 (Medic Arm + baton), sold nowhere, never loot."""
        problems = self.broken(lambda a: a.find("Price").set("baseprice", "1000"))
        assert has(problems, "want one Price with baseprice 900")
        problems = self.broken(lambda a: a.find("Price").set("sold", "true"))
        assert has(problems, 'its Price needs sold="false"')
        problems = self.broken(
            lambda a: a.find("Price").append(
                ET.Element("Price", storeidentifier="merchantarmory")
            )
        )
        assert has(problems, "has a store Price entry")
        problems = self.broken(
            lambda a: a.find("PreferredContainer").set("spawnprobability", "0.1")
        )
        assert has(problems, "so it spawns as loot")

    def test_baton(self) -> None:
        """The baton: one-handed, the vanilla battery and effects, hidden in menus."""
        problems = self.broken(
            lambda b: b.find("MeleeWeapon").set("slots", "Any,RightHand,LeftHand"),
            BATON,
        )
        assert has(problems, "slots=RightHand,LeftHand")
        problems = self.broken(lambda b: b.set("hideinmenus", "false"), BATON)
        assert has(problems, 'needs hideinmenus="true"')

        def no_battery(baton: ET.Element) -> None:
            clear = baton.find("ClearAll")
            assert clear is not None
            clear.append(ET.Element("ItemContainer"))

        problems = self.broken(no_battery, BATON)
        assert has(problems, "the battery ItemContainer differs")

        def weaker(baton: ET.Element) -> None:
            weapon = baton.find("MeleeWeapon")
            assert weapon is not None
            weapon.insert(0, ET.Element("Attack", targetimpulse="1"))

        problems = self.broken(weaker, BATON)
        assert has(problems, "the MeleeWeapon's attack and effects differ")
        problems = self.broken(lambda b: b.set("variantof", "divingknife"), BATON)
        assert has(problems, "variantof is divingknife, want stunbaton")


if __name__ == "__main__":
    unittest.main()
