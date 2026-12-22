/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QList>
#include <QObject>
#include <QString>
#include <QUrl>

// What the desktop's menu does to the Desktop folder: pasting the copied or
// cut files into it, making a folder or a text file there, and opening a
// terminal in it. Nothing is ever written over: what is made or pasted takes
// a free name. A failure is said in a notification.
class DesktopActions : public QObject
{
    Q_OBJECT

public:
    explicit DesktopActions(QObject *parent = nullptr);

    // Whether the clipboard has files to paste. Only the kinds of data on
    // offer are looked at, nothing is read.
    Q_INVOKABLE bool clipboardHasFiles() const;
    // Copies the files of the clipboard to the desktop, or moves them there
    // when they were cut.
    Q_INVOKABLE void paste();
    Q_INVOKABLE void newFolder();
    // Makes an empty text file and opens it in the Text Editor.
    Q_INVOKABLE void newTextFile();
    // The default terminal, in the Desktop folder.
    Q_INVOKABLE void openTerminalHere();

Q_SIGNALS:
    // A folder or file this class made; the desktop's icons select it.
    void created(const QUrl &url);

private:
    // The Desktop folder, made when it is missing; empty when that fails.
    QString desktopFolder();
    void openInTextEditor(const QUrl &url);
    void sayFailed(const QString &title, const QString &message);
};
