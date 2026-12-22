// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KConfigWatcher>
#include <KSharedConfig>

#include <QColor>
#include <QObject>
#include <QtQml/qqmlregistration.h>

// What Panorama needs to know about the appearance of the system, read
// inside KWin. The design module (org.@DISTRO_ID@.design) is not loaded in
// the compositor: its tokens probe OpenGL with a context of their own,
// which would take KWin's context away from the compositor. This reads the
// same keys: @DISTRO_ID@rc [Appearance] AnimationLevel, AccentColor and
// ReduceTransparency, kdeglobals [General] ColorScheme and [KDE]
// AnimationDurationFactor, and follows them while KWin runs.
class PanoramaSettings : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(Level level READ level NOTIFY changed)
    Q_PROPERTY(bool reduceTransparency READ reduceTransparency NOTIFY changed)
    Q_PROPERTY(bool dark READ dark NOTIFY changed)
    Q_PROPERTY(QColor accent READ accent NOTIFY changed)
    Q_PROPERTY(int hotCorner READ hotCorner CONSTANT)
    Q_PROPERTY(qreal glassBlurRadius READ glassBlurRadius NOTIFY changed)

public:
    // The animation levels of rule 5.10.
    enum Level {
        Full,
        Reduced,
        Minimal,
    };
    Q_ENUM(Level)

    explicit PanoramaSettings(QObject *parent = nullptr);

    Level level() const;
    bool reduceTransparency() const;
    bool dark() const;
    QColor accent() const;
    // The corner that opens Panorama: a KWin ElectricBorder value (0 to 7
    // for the edges and corners, 9 for none), 7 (top left) when unset.
    // It is read from the file each time, so a corner chosen while KWin
    // runs is found when the effect is loaded again.
    int hotCorner() const;
    // How far KWin's blur reaches behind the shell's glass, in logical
    // pixels: kwinrc [Effect-blur] BlurStrength (1 to 15, KWin's default
    // 15, 9 in @DISTRO_ID@-base, moved by the Glass slider) through KWin's
    // own table of downsampling passes and offsets (KWin 6.3.6
    // plugins/blur/blur.cpp initBlurStrengthValues): the offset times the
    // downsampling factor. Panorama blurs what is behind the top bar and
    // the dock by this much while it draws them, so the glass stays glass.
    qreal glassBlurRadius() const;
    // Reads the files again: called when Panorama is about to open, so the
    // level in force is the one in the files even if a change notice was
    // missed.
    Q_INVOKABLE void refresh();

Q_SIGNALS:
    void changed();

private:
    void read();

    KSharedConfig::Ptr m_config;
    KSharedConfig::Ptr m_globals;
    KConfigWatcher::Ptr m_watcher;
    KConfigWatcher::Ptr m_globalsWatcher;
    KSharedConfig::Ptr m_kwin;
    Level m_level = Full;
    bool m_reduceTransparency = false;
    bool m_dark = true;
    QColor m_accent;
    qreal m_glassBlurRadius = 40;
};
