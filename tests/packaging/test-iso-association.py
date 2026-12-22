#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 SelvaraOS contributors
# SPDX-License-Identifier: GPL-3.0-or-later

"""Guard the ISO image default against being routed to a media player."""

from configparser import ConfigParser
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]


class IsoAssociationTest(unittest.TestCase):
    def test_iso_images_open_in_ark(self):
        mimeapps = ConfigParser(interpolation=None, strict=False)
        mimeapps.read(ROOT / "packages/distro-base/xdg/kde-mimeapps.list")

        self.assertEqual(
            mimeapps["Default Applications"]["application/vnd.efi.iso"],
            "org.kde.ark.desktop",
        )

    def test_iso_mime_aliases_resolve_to_default(self):
        aliases = Path("/usr/share/mime/aliases").read_text(encoding="utf-8").splitlines()
        alias_map = {parts[0]: parts[1] for line in aliases if (parts := line.split())}

        for alias in ("application/x-iso9660-image", "application/x-cd-image"):
            with self.subTest(alias=alias):
                self.assertEqual(alias_map.get(alias), "application/vnd.efi.iso")

    def test_desktop_package_installs_ark(self):
        control = (ROOT / "packages/distro-base/debian/control").read_text(encoding="utf-8")
        desktop_stanza = next(
            stanza for stanza in control.split("\n\n") if "Package: @DISTRO_ID@-desktop" in stanza
        )
        self.assertRegex(desktop_stanza, r"(?m)^\s+ark,\s*$")


if __name__ == "__main__":
    unittest.main()
