/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QUrl>
#include <QVariantList>

// The actions of the system menu behind the logo in the top bar
// (ADR-0135): opening system applications, recent documents, ending
// unresponsive applications, and the session and power actions. Power and
// session actions go to the services that own them: logind for sleep,
// ksmserver for restart, shut down and log out (it saves the session and
// closes applications first), the screen saver service for locking.
class SessionControl : public QObject
{
    Q_OBJECT
    // The kind of graphical session: "wayland" or "x11", from
    // XDG_SESSION_TYPE.
    Q_PROPERTY(QString sessionType READ sessionType CONSTANT)
    // The user of the session, for the App menu: the full name (the login
    // name when there is none) and the picture chosen in Settings > Users
    // (~/.face.icon), empty when none was chosen.
    Q_PROPERTY(QString userName READ userName CONSTANT)
    Q_PROPERTY(QUrl userPicture READ userPicture CONSTANT)

public:
    explicit SessionControl(QObject *parent = nullptr);

    // The modifier keys held down right now, as a Qt::KeyboardModifiers
    // value. A drag's own event does not always carry them (a drop from
    // another window, the release of a pointer handler), while Shift and
    // Ctrl decide between moving and copying. Public: QML does not see a
    // private invokable method.
    Q_INVOKABLE int activeModifiers() const;

    QString sessionType() const;
    QString userName() const;
    QUrl userPicture() const;
    // The icon of a file's type, for a file URL.
    Q_INVOKABLE QString iconForUrl(const QUrl &url) const;
    using QObject::QObject;

    // Starts the application of a desktop entry, e.g. "@DISTRO_ID@-store".
    Q_INVOKABLE void launch(const QString &desktopId);
    Q_INVOKABLE void openUrl(const QUrl &url);
    // A page of @DISTRO_BRAND@ Settings by its module id (ADR-0167).
    Q_INVOKABLE void openSettings(const QString &page);
    // The most recently used documents that still exist, newest first:
    // [{ name, url, iconName, modified (a date), suffix }]. Read from this
    // computer only (recently-used.xbel); nothing goes to the network.
    Q_INVOKABLE QVariantList recentDocuments(int limit = 10) const;
    // "Open at Login" and "Show in Files" of an application's menu in the
    // dock (ADR-0438); the desktop entry's id with or without ".desktop".
    Q_INVOKABLE bool autostartEnabled(const QString &desktopId) const;
    Q_INVOKABLE void setAutostart(const QString &desktopId, bool enabled);
    // False for an application with no desktop entry file, and for Files
    // itself.
    Q_INVOKABLE bool canShowInFiles(const QString &desktopId) const;
    Q_INVOKABLE void showInFiles(const QString &desktopId);
    // Shows a file in Files, selected in its folder (a finished download).
    Q_INVOKABLE void showFile(const QUrl &url);
    // Files' list of the recently used files (the App menu's More).
    Q_INVOKABLE void openRecentFiles();
    // Ends an application at once (SIGKILL), only if it belongs to this user.
    // Asynchronous: true when the request was started.
    Q_INVOKABLE bool forceQuit(int pid);
    // The polite way first (the caller has asked the windows to close): after
    // DELAYMS the process is still there, it is ended as forceQuit() does. The
    // start time of the process is compared, so a new process that took the
    // number is never touched.
    Q_INVOKABLE void forceQuitAfter(int pid, int delayMs);

    // "Reopen windows when logging back in", the checkbox of the question
    // before restarting, shutting down or logging out: the session
    // manager's own setting (ksmserverrc, [General] loginMode), on by
    // default.
    Q_INVOKABLE bool reopenWindows() const;
    Q_INVOKABLE void setReopenWindows(bool reopen);

    Q_INVOKABLE void lockScreen();
    Q_INVOKABLE void sleep();
    Q_INVOKABLE void restart();
    Q_INVOKABLE void shutDown();
    Q_INVOKABLE void logOut();

private:
    void resetFailedUnits(const QString &base);
};
