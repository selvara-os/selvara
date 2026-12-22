// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KSharedConfig>
#include <QString>

// The default terminal: kdeglobals [General] TerminalService (the desktop
// file) and TerminalApplication (its command). The system's file chooses the
// @DISTRO_BRAND@ Terminal, which is kitty (ADR-0942); the person's own file
// holds only what they chose (Default Applications in Settings).
namespace TerminalChoice
{
inline constexpr auto kittyService = "kitty.desktop";
inline constexpr auto alacrittyService = "Alacritty.desktop";
inline constexpr auto konsoleService = "org.kde.konsole.desktop";

// What the graphics can run: desktop OpenGL 3.3 (kitty: "version >= 3.3
// required"), or OpenGL ES 2.0 on top of that (Alacritty runs on 3.3 or on
// ES 2.0, docs/brief.md section 3.3).
struct Graphics {
    bool openGL33 = false;
    bool openGLES2 = false;
};

// Until ADR-0942 the system chose Alacritty. Once for each person, an
// Alacritty found in their own settings (the old default, or a choice made
// when it was the only one on offer) is removed, so that the system's choice
// applies; any other terminal they chose stays. @p shared holds the mark that
// it was done. Returns true when the choice was changed.
bool migrate(const KSharedConfig::Ptr &globals, const KSharedConfig::Ptr &shared);

// The pins of the dock and the launcher folders that name Alacritty name the
// new terminal (a file that is missing is left alone). Only after migrate()
// returned true.
void renamePins(const QString &file);

// When the graphics cannot run kitty, the person gets the terminal that they
// can run: Alacritty where it runs, else Konsole. Nothing changes for a
// person who chose another terminal. Returns true when the choice was changed.
bool applyFallback(const KSharedConfig::Ptr &globals, const Graphics &graphics, bool alacrittyInstalled, bool konsoleInstalled);
}
