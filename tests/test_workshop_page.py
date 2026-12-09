"""The Workshop page text fits Steam's description limit however it is pasted."""

from __future__ import annotations

import unittest
from pathlib import Path

PAGE = Path(__file__).resolve().parent.parent / "docs" / "workshop" / "prosthetics-plus.bbcode"
STEAM_LIMIT = 8000


class WorkshopPageTest(unittest.TestCase):
    def test_fits_with_windows_line_endings(self) -> None:
        """Steam cuts a description at 8000 bytes; a paste may turn each line break into two."""
        text = PAGE.read_bytes().replace(b"\r\n", b"\n")
        worst = len(text) + text.count(b"\n")
        assert worst <= STEAM_LIMIT, f"{worst} bytes with CRLF line endings, limit {STEAM_LIMIT}"


if __name__ == "__main__":
    unittest.main()
