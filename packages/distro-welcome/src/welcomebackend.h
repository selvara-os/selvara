// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "terminalchoice.h"

#include <KConfigWatcher>
#include <KSharedConfig>

#include <QHash>
#include <QObject>
#include <QPointer>
#include <QQmlEngine>
#include <QVariantList>
#include <QVariantMap>

#include <memory>

class QQuickItem;

// The settings the Welcome app changes that have no shared QML API
// (ADR-0138). Appearance, glass and animations go through the Appearance
// singleton of org.@DISTRO_ID@.design; the wallpaper through the embedded
// Wallpaper module of System Settings.
class BatteryCare;

class WelcomeBackend : public QObject
{
    Q_OBJECT
    // The window buttons are on the left (macOS order) or the right.
    // "fullscreen" (default), "panel" (above the dock) or "search" (under
    // the search field), ADR-0161 and ADR-0236.
    Q_PROPERTY(QString launcherStyle READ launcherStyle WRITE setLauncherStyle NOTIFY changed)
    // Taskbar icons grow under the pointer (@DISTRO_ID@rc [Dock]
    // TaskbarMagnification above 1).
    Q_PROPERTY(bool dockMagnification READ dockMagnification WRITE setDockMagnification NOTIFY changed)
    // @DISTRO_ID@rc [Dock] AutoHide.
    Q_PROPERTY(bool dockAutoHide READ dockAutoHide WRITE setDockAutoHide NOTIFY changed)
    // The edge of the screen the taskbar is on: "bottom" (the default),
    // "top", "left" or "right" (@DISTRO_ID@rc [Taskbar] Position).
    Q_PROPERTY(QString taskbarPosition READ taskbarPosition WRITE setTaskbarPosition NOTIFY changed)
    // "WhiteSur" or "Papirus" (the light or dark variant follows the theme).
    Q_PROPERTY(QString iconFamily READ iconFamily WRITE setIconFamily NOTIFY changed)
    // Motion and glass were reduced on their own for weak graphics:
    // @DISTRO_ID@rc [Graphics] AutoReduced and Reason (ADR-0234).
    Q_PROPERTY(bool autoReduced READ autoReduced NOTIFY changed)
    Q_PROPERTY(QString autoReducedReason READ autoReducedReason NOTIFY changed)
    // The daily check (@DISTRO_ID@rc [Updates] CheckDaily, default off) and
    // automatic security updates (the auto-updates helper of
    // @DISTRO_ID@-base, default on), ADR-0237.
    Q_PROPERTY(bool checkUpdates READ checkUpdates WRITE setCheckUpdates NOTIFY changed)
    Q_PROPERTY(bool autoSecurityUpdates READ autoSecurityUpdates WRITE setAutoSecurityUpdates NOTIFY changed)
    // The auto-updates helper and pkexec are installed.
    Q_PROPERTY(bool autoSecurityAvailable READ autoSecurityAvailable CONSTANT)
    // Whether Settings has an Accounts page to open.
    Q_PROPERTY(bool accountsPageAvailable READ accountsPageAvailable CONSTANT)
    Q_PROPERTY(bool offerCrashReports READ offerCrashReports WRITE setOfferCrashReports NOTIFY changed)
    // Automatic date and time (systemd-timesyncd through timedated).
    Q_PROPERTY(bool networkTime READ networkTime WRITE setNetworkTime NOTIFY changed)
    // The feature pages, in the order of the shared feature list (ADR-0425):
    // id, title, line, videoUrl (empty when the file is missing) and the
    // settings of the feature that can be offered now.
    Q_PROPERTY(QVariantList features READ features CONSTANT)
    // The current value of each offered feature setting, by setting id.
    Q_PROPERTY(QVariantMap featureValues READ featureValues NOTIFY changed)
    // The charge limit of the battery page (ADR-0484).
    Q_PROPERTY(QObject *batteryCare READ batteryCare CONSTANT)
    // Another Linux disk on this computer, for the page that offers to bring
    // things from it: found, label, size. Only the list of disks is read.
    Q_PROPERTY(QVariantMap otherSystem READ otherSystem NOTIFY otherSystemChanged)

public:
    WelcomeBackend(std::shared_ptr<QQmlEngine> engine, QObject *parent = nullptr);

    // True once the user has finished the Welcome app.
    static bool finished();
    // At every login: the default terminal moves from Alacritty to kitty
    // once (ADR-0942), and where the graphics cannot run kitty it is
    // Alacritty or Konsole.
    static void applyTerminalFallback();

    QString launcherStyle() const;
    void setLauncherStyle(const QString &style);
    bool dockMagnification() const;
    void setDockMagnification(bool on);
    bool dockAutoHide() const;
    void setDockAutoHide(bool hide);
    bool checkUpdates() const;
    void setCheckUpdates(bool check);
    bool autoSecurityUpdates() const;
    void setAutoSecurityUpdates(bool automatic);
    bool autoSecurityAvailable() const;
    bool accountsPageAvailable() const;
    QString taskbarPosition() const;
    void setTaskbarPosition(const QString &position);
    QString iconFamily() const;
    void setIconFamily(const QString &family);
    // What the graphics can run: kitty needs desktop OpenGL 3.3; Alacritty
    // OpenGL 3.3 or OpenGL ES 2.0 (docs/brief.md section 3.3).
    static TerminalChoice::Graphics terminalGraphics();
    bool autoReduced() const;
    QString autoReducedReason() const;
    bool offerCrashReports() const;
    void setOfferCrashReports(bool offer);
    bool networkTime() const;
    void setNetworkTime(bool enabled);

    QVariantList features() const;
    QVariantMap featureValues() const;
    QObject *batteryCare() const;
    // This computer has a battery of its own (not a mouse's or a phone's).
    static bool hasBattery();

    // Writes the setting of a feature. Only settings the feature list marks
    // as ready can be written; others are refused.
    Q_INVOKABLE void setFeatureSetting(const QString &id, const QVariant &value);
    // The page of a System Settings module, to show inside the app.
    Q_INVOKABLE QQuickItem *modulePage(const QString &pluginId);
    Q_INVOKABLE void finish();
    Q_INVOKABLE void openAccountsPage();
    // Opens one of the apps of the overview page by its id; any other id
    // is refused.
    Q_INVOKABLE void openApp(const QString &id);
    QVariantMap otherSystem() const;
    // Looks at the list of disks again, for one connected in the meantime.
    Q_INVOKABLE void lookForOtherSystem();
    // The user chose full effects over the automatic reduction: it is not
    // applied again.
    Q_INVOKABLE void keepFullEffects();

Q_SIGNALS:
    void otherSystemChanged();
    void changed();

private:
    // One offered feature setting: where it is kept.
    struct FeatureSetting {
        QString file;
        QString group;
        QString key;
        QVariant fallback;
        bool toggle = true;
        QVariantList choices;
    };

    void readAutoSecurity();
    void loadFeatures();
    QVariant readFeatureSetting(const FeatureSetting &setting) const;

    std::shared_ptr<QQmlEngine> m_engine;
    KSharedConfig::Ptr m_globals;
    KSharedConfig::Ptr m_shared;
    KConfigWatcher::Ptr m_sharedWatcher;
    bool m_networkTime = false;
    bool m_autoSecurity = true;
    QVariantList m_features;
    QHash<QString, FeatureSetting> m_featureSettings;
    BatteryCare *m_batteryCare;
    QVariantMap m_otherSystem{{QStringLiteral("found"), false}, {QStringLiteral("label"), QString()}, {QStringLiteral("size"), QString()}};
};
