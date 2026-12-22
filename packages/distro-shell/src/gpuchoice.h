/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigWatcher>
#include <KSharedConfig>

#include <QObject>
#include <QStringList>
#include <QVariantMap>

// Which graphics card an application starts on, on a computer with two
// (spec 19.2, ADR-0313). The integrated card runs the desktop and ordinary
// applications; an application starts on the dedicated card when the
// user's choice for it says so, or, with the choice "Automatic", when its
// desktop file has PrefersNonDefaultGPU=true or it is on the list in
// /usr/share/@DISTRO_ID@/dedicated-gpu-apps.
//
// The user's choice per application is in @DISTRO_ID@rc, group
// [Graphics][Apps]: the key is the desktop file id
// ("org.blender.Blender.desktop"; an id without ".desktop" is read too),
// the value auto, powersave or performance. A missing key or another value
// is auto. Writers notify (KConfig::Notify) so the change applies at the
// next start without restarting the shell.
//
// The dedicated card's environment comes from switcheroo-control
// (net.hadess.SwitcherooControl, asked once without waiting), and until it
// answers, or without it, from the display controllers in /sys: NVIDIA's
// driver gets its PRIME render offload variables, Mesa drivers DRI_PRIME.
// Nothing here waits on D-Bus or the disk while an application starts.
class GpuChoice : public QObject
{
    Q_OBJECT

public:
    enum class Mode {
        Automatic,
        PowerSaving,
        HighPerformance,
    };
    Q_ENUM(Mode)

    // What starting an application changes in its environment. Empty when
    // it starts on the integrated card the usual way.
    struct Environment {
        // "NAME=value" pairs to set.
        QStringList set;
        // Names to remove, so an application whose desktop file prefers
        // the dedicated card stays on the integrated one ("powersave").
        QStringList unset;
        bool isEmpty() const
        {
            return set.isEmpty() && unset.isEmpty();
        }
        bool operator==(const Environment &other) const = default;
    };

    static GpuChoice *instance();

    // The environment for starting desktopId with the user's choice, or
    // with `forced` instead of it (the "Run with dedicated graphics" menu
    // item passes HighPerformance). Empty on a computer with one card.
    Environment environmentFor(const QString &desktopId) const;
    Environment environmentFor(const QString &desktopId, Mode forced) const;

    // True on a computer with a second, dedicated card to start
    // applications on.
    bool hasDedicatedGpu() const;
    // The user's choice for desktopId.
    Mode modeFor(const QString &desktopId) const;
    // True when "Automatic" puts desktopId on the dedicated card.
    bool automaticChoosesDedicated(const QString &desktopId) const;

    // The parts below are pure, for the unit test.
    static Environment decide(Mode mode, bool automaticDedicated, bool desktopFilePrefersDedicated, const QStringList &dedicatedEnvironment);
    static Mode parseMode(const QString &value);
    // Desktop file ids of the list file's text; comments and blank lines
    // skipped.
    static QStringList parseList(const QString &text);
    // The dedicated card's environment from switcheroo-control's GPUs
    // property: the first card that is not the default one.
    static QStringList fromSwitcheroo(const QList<QVariantMap> &gpus);
    // The same from the display controllers under sysRoot ("/sys"): empty
    // with fewer than two, else the variables for the card the computer
    // does not start on.
    static QStringList fromSysfs(const QString &sysRoot);
    // "org.kde.krita" for "org.kde.krita.desktop" and "org.kde.krita".
    static QString baseId(const QString &desktopId);

private:
    explicit GpuChoice(QObject *parent = nullptr);
    void askSwitcheroo();

    KSharedConfig::Ptr m_config;
    KConfigWatcher::Ptr m_watcher;
    QStringList m_list;
    QStringList m_dedicatedEnvironment;
};
