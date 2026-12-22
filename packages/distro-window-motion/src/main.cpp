// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "windowmotion.h"

namespace KWin
{

// Loaded only with OpenGL compositing: without it (the software QPainter
// renderer) KWin keeps its own behaviour for opening and closing windows.
KWIN_EFFECT_FACTORY_SUPPORTED(WindowMotionEffect, "metadata.json", return WindowMotionEffect::supported();)

} // namespace KWin

#include "main.moc"
