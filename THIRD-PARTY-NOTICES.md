# Third-party notices

SelvaraOS is built on the work of many projects. The original code in this
repository is GPL-3.0-or-later (see `LICENSE`). The components below are
not ours and keep their own licenses; each package's `debian/copyright`
holds the exact notices, and Settings > About > Licenses lists them on the
installed system.

## Included in this repository

| Component | Where | Copyright | License |
|---|---|---|---|
| WhiteSur icon theme | `packages/distro-icons/upstream/` | Vince Liuice | GPL-3.0 |
| KDE Rounded Corners (KWin effect) | `packages/distro-rounded-corners/upstream/` | 2022-2026 Matin Lotfaliei; 2015 Robert Metsäranta (`Effect.cpp`, `Effect.h`) | GPL-3.0; GPL-2.0-or-later |
| Geist and Geist Mono typefaces, release 1.9.2 | `packages/distro-fonts/fonts/`; four Geist files also in `packages/distro-artwork/source/fonts/` for the boot menu and splash | 2026 The Geist Project Authors (Vercel) | SIL OFL-1.1 |
| Cursor theme | `packages/distro-artwork/cursors/` | antiden (https://antiden.ru) | MIT (Expat) |
| Installer helpers adapted from Debian's live installer scripts | `packages/distro-installer/helpers/` | 2016-2024 Jonathan Carter | ISC |
| Flathub repository description | `packages/distro-base/flatpak/flathub.flatpakrepo` | Flathub contributors | public domain |

The first nine wallpapers in `packages/distro-artwork/wallpapers/` are
original work, licensed CC-BY-SA-4.0. The Folds, Ribbons, Landscapes and
3D wallpapers and "Velo" were created by the SelvaraOS author and are
shipped with SelvaraOS; no licence is granted for them. The six wallpapers
of the Forests folder are photographs from Unsplash, shown with the
photographer's name in Settings > About: Bruma by Dejan Zakic, Sentiero di
luce by John Towner, Valle by Marita Kavelashvili, Torrente by Pine Watt,
Radura by Rafi Ahamed and Orizzonte by Roberto Shumski. They are cropped
and resized; their terms are those of Unsplash.

## Used from Debian, not included here

The ISO and the installed system are made of Debian packages under their
own licenses, including: the Linux kernel (GPL-2.0), GRUB and shim
(GPL-3.0, BSD-2-Clause), KWin, KDE Frameworks and the KDE Plasma
background services (GPL-2.0-or-later, LGPL-2.1-or-later and others),
Qt 6 (LGPL-3.0, GPL-3.0), Calamares (GPL-3.0-or-later), SDDM
(GPL-2.0-or-later), Plymouth (GPL-2.0-or-later), Papirus icon theme
(GPL-3.0), Inter and JetBrains Mono fonts (SIL OFL-1.1), kitty by Kovid
Goyal and contributors (GPL-3.0-only), the program behind the SelvaraOS
Terminal, Alacritty (Apache-2.0 or MIT), Dolphin (GPL-2.0-or-later) and Flatpak
(LGPL-2.1-or-later). The full notices are in `/usr/share/doc/*/copyright`
on the installed system.

Trademarks: macOS is a trademark of Apple Inc. SelvaraOS is not affiliated
with Apple, Debian or KDE.
