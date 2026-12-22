/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QString>
#include <QUrl>

// "Add to Desktop" of the menus of Search, the dock, the taskbar and the App
// menu: puts a symbolic link in the desktop folder, to an installed
// application's desktop entry or to a file or folder. Nothing is ever
// copied. A link that is already there is not made again; a different thing
// with the same name keeps it, and the new link is numbered " (2)". Every
// outcome is said with a notification.
class DesktopShortcuts : public QObject
{
    Q_OBJECT

public:
    explicit DesktopShortcuts(QObject *parent = nullptr);

    // Whether the application (a storage id, with or without ".desktop", or
    // a dock launcher's "applications:" url) has an installed desktop entry
    // to link to: the menu offers "Add to Desktop" only then.
    Q_INVOKABLE bool canAddApplication(const QString &storageId) const;
    // True when the link is on the desktop, made now or before.
    Q_INVOKABLE bool addApplication(const QString &storageId);
    // The same for a file or folder of this computer.
    Q_INVOKABLE bool addFile(const QUrl &url);

Q_SIGNALS:
    // A link was made.
    void added(const QUrl &link);
    // Nothing was added, with the reason in plain words.
    void failed(const QString &message);

private:
    bool place(const QString &target, const QString &name);
    void sayAlreadyThere(const QString &name);
    bool sayFailed(const QString &message);
    void notify(const QString &title, const QString &body, bool problem);
};
