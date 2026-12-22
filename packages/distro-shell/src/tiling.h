/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigWatcher>

#include <QObject>

class QAction;

// Tiled windows (ADR-0795) for the Control Center and the keyboard: on or
// off, as Settings > General sets it. The layout itself is the KWin script
// of @DISTRO_ID@-tiling, which reads kwinrc [Script-@DISTRO_ID@_tiling]
// Enabled when KWin reconfigures; its motion effect is loaded and
// unloaded with it. Off by default. Meta+Shift+T (a global shortcut of
// the shell, listed in Settings > Keyboard Shortcuts) turns it on and off.
class Tiling : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool on READ isOn WRITE setOn NOTIFY onChanged)
    // False without @DISTRO_ID@-tiling installed: the tile is not offered.
    Q_PROPERTY(bool available READ isAvailable CONSTANT)

public:
    explicit Tiling(QObject *parent = nullptr);

    bool isOn() const;
    void setOn(bool on);
    bool isAvailable() const;

    // Writes the setting and tells KWin, the same steps Settings takes.
    static void apply(bool on);

Q_SIGNALS:
    void onChanged();

private:
    KConfigWatcher::Ptr m_watcher;
    QAction *m_toggle = nullptr;
    bool m_available = false;
};
