/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KSharedConfig>
#include <QObject>

#include <functional>

// What the Super key does when it is pressed and released on its own
// (Nightly 2, F5). The global shortcut daemon reports the key (the
// shortcut Qt::Key_Meta); Activate() is also on the session bus. The choice is the user's, in
// Settings > Keyboard, in @DISTRO_ID@rc [Input]:
//   SuperKey = search (the default), startmenu, applications, panorama, app, none
//   SuperKeyApp = the desktop file id of the application, for "app".
// The macOS scheme leaves the key without an action by default: there the
// key next to the space bar is Command, and Command alone does nothing.
class QAction;

class SuperKey : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.@DISTRO_ID@.SuperKey")

public:
    explicit SuperKey(QObject *parent = nullptr);
    SuperKey(const KSharedConfig::Ptr &config, QObject *parent = nullptr);

    // Takes the Super key on its own as a global shortcut.
    void registerShortcut();
    // Puts the object on the session bus as /SuperKey.
    void exportOnBus();

    // The action now: "search", "startmenu", "applications", "panorama", "app" or "none".
    QString action() const;
    QString appId() const;

    // How the actions that are not the shell's are done (tests replace them).
    using Panorama = std::function<void()>;
    void setPanoramaHandler(const Panorama &handler);

    // D-Bus: org.@DISTRO_ID@.SuperKey on /SuperKey.
    Q_INVOKABLE Q_SCRIPTABLE void activate();

Q_SIGNALS:
    void searchRequested();
    void startMenuRequested();
    void applicationsRequested();
    void appRequested(const QString &desktopId);

private:
    KSharedConfig::Ptr m_config;
    QAction *m_action = nullptr;
    Panorama m_panorama;
};
