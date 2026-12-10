"""Validate the player-facing wiki pages and README documentation links."""

from __future__ import annotations

import re
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
WIKI_DIR = REPO_ROOT / "docs" / "wiki"
README_PATH = REPO_ROOT / "README.md"

ARM_PAGES: frozenset[str] = frozenset(
    {
        "Home.md",
        "Utility-Arm.md",
        "Medic-Arm.md",
        "Divers-Arm.md",
        "Security-Arm.md",
        "Descendant-Arms.md",
        "Tool-Wheel.md",
        "Arm-Light-and-Battery.md",
        "Quality.md",
    }
)

OTHER_PAGES: frozenset[str] = frozenset(
    {
        "Eyes.md",
        "Leg.md",
        "Chest-Implants.md",
        "Install-and-Multiplayer.md",
        "Balance.md",
    }
)

ALL_PAGES: frozenset[str] = ARM_PAGES | OTHER_PAGES
ALLOWED_WIKI_PATHS: frozenset[Path] = frozenset(
    (WIKI_DIR / name).resolve() for name in ALL_PAGES
)

_FENCED_CODE_RE = re.compile(r"```.*?```", re.DOTALL)
_MARKDOWN_LINK_RE = re.compile(r"(?<!!)\[[^\]]+\]\(([^)]+)\)")
_DRIVE_LETTER_RE = re.compile(r"(?<![A-Za-z0-9_])[A-Za-z]:[/\\]")
_EXTERNAL_PREFIXES = ("http://", "https://", "mailto:")


def _extract_relative_links(markdown_text: str) -> list[str]:
    """Return relative file targets from Markdown links outside fenced code blocks.

    Arguments:
        markdown_text: Markdown source text to scan.

    Returns:
        List of relative file path targets with fragments and optional titles removed.
    """
    cleaned = _FENCED_CODE_RE.sub("", markdown_text)
    targets: list[str] = []
    for match in _MARKDOWN_LINK_RE.finditer(cleaned):
        raw_target = match.group(1).strip()
        if not raw_target or raw_target.startswith("#"):
            continue
        if raw_target.startswith("<") and ">" in raw_target:
            target = raw_target[1 : raw_target.index(">")].strip()
        else:
            target = raw_target.split(maxsplit=1)[0]
        if target.startswith(_EXTERNAL_PREFIXES):
            continue
        file_part = target.split("#", maxsplit=1)[0].strip()
        if file_part:
            targets.append(file_part)
    return targets


def _readme_documentation_section(readme_text: str) -> str:
    """Return the body of the ``## Documentation`` section in README text.

    Arguments:
        readme_text: Full text of ``README.md``.

    Returns:
        Text between ``## Documentation`` and the next level-2 heading.

    Raises:
        AssertionError: If ``## Documentation`` is absent from ``readme_text``.
    """
    lines = readme_text.splitlines()
    start_index: int | None = None
    for index, line in enumerate(lines):
        if line.strip() == "## Documentation":
            start_index = index + 1
            break
    if start_index is None:
        raise AssertionError("README.md is missing a '## Documentation' section")

    body: list[str] = []
    for line in lines[start_index:]:
        if line.startswith("## "):
            break
        body.append(line)
    return "\n".join(body)


class WikiTest(unittest.TestCase):
    """Check wiki page presence, relative links, Home index, and drive paths."""

    def test_expected_pages_exist(self) -> None:
        """Verify every wiki page exists on disk."""
        for page in sorted(ALL_PAGES):
            with self.subTest(page=page):
                page_path = WIKI_DIR / page
                if not page_path.is_file():
                    self.fail(f"Missing required wiki page: {page_path}")

    def test_wiki_relative_links_resolve_to_known_pages(self) -> None:
        """Verify every relative Markdown link in docs/wiki/*.md targets a listed page."""
        wiki_files = sorted(WIKI_DIR.glob("*.md"))
        self.assertTrue(wiki_files, f"No wiki pages found under {WIKI_DIR}")
        for page_path in wiki_files:
            text = page_path.read_text(encoding="utf-8")
            for target in _extract_relative_links(text):
                resolved = (page_path.parent / target).resolve()
                with self.subTest(source=page_path.name, target=target):
                    self.assertIn(
                        resolved,
                        ALLOWED_WIKI_PATHS,
                        f"{page_path.name} links to unknown target '{target}'",
                    )

    def test_readme_documentation_links_resolve_to_known_pages(self) -> None:
        """Verify README Documentation links resolve to listed wiki pages and cover all."""
        section = _readme_documentation_section(
            README_PATH.read_text(encoding="utf-8")
        )
        targets = _extract_relative_links(section)
        self.assertTrue(targets, "README Documentation section contains no links")
        resolved_targets: set[Path] = set()
        for target in targets:
            resolved = (REPO_ROOT / target).resolve()
            with self.subTest(target=target):
                self.assertIn(
                    resolved,
                    ALLOWED_WIKI_PATHS,
                    f"README Documentation links to unknown target '{target}'",
                )
            resolved_targets.add(resolved)
        missing = sorted(
            path.name for path in ALLOWED_WIKI_PATHS - resolved_targets
        )
        self.assertFalse(
            missing,
            f"README Documentation is missing links to: {', '.join(missing)}",
        )

    def test_home_links_every_other_page(self) -> None:
        """Verify Home.md links every other wiki page."""
        home_path = WIKI_DIR / "Home.md"
        targets = _extract_relative_links(home_path.read_text(encoding="utf-8"))
        linked = {(home_path.parent / target).resolve() for target in targets}
        expected = {
            (WIKI_DIR / name).resolve()
            for name in ALL_PAGES
            if name != "Home.md"
        }
        missing = sorted(path.name for path in expected - linked)
        self.assertFalse(
            missing,
            f"Home.md is missing links to: {', '.join(missing)}",
        )

    def test_no_drive_letter_paths_in_wiki_pages(self) -> None:
        """Verify no wiki page contains a Windows drive-letter path."""
        wiki_files = sorted(WIKI_DIR.glob("*.md"))
        self.assertTrue(wiki_files, f"No wiki pages found under {WIKI_DIR}")
        for page_path in wiki_files:
            text = page_path.read_text(encoding="utf-8")
            matches = _DRIVE_LETTER_RE.findall(text)
            with self.subTest(page=page_path.name):
                self.assertFalse(
                    matches,
                    f"{page_path.name} contains drive-letter path(s): {matches}",
                )


if __name__ == "__main__":
    unittest.main()
