/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KScreen/Types>
#include <QObject>
#include <QSize>

// The default scale of each display, from its density (ADR-0163). KWin
// gives a new display a scale from its DPI in 5% steps; @DISTRO_NAME@ uses
// the steps of the Settings page instead, 100, 125, 150 or 200%, chosen
// once per display (by its EDID) the first time the shell sees it. A scale
// the user picks later is never changed.
class DisplayScale : public QObject
{
    Q_OBJECT

public:
    explicit DisplayScale(QObject *parent = nullptr);

    // The scale for a mode of pixelSize on a display of physicalSizeMm;
    // internal is a laptop's own panel, which sits closer to the eyes.
    static qreal defaultScale(const QSize &pixelSize, const QSize &physicalSizeMm, bool internal);

private:
    void apply();

    KScreen::ConfigPtr m_config;
};
