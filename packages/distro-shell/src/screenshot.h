/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QString>
#include <QUrl>

class QAction;
class QProcess;
class ScreenRecorder;

// Screenshots with Meta+Shift+S (F2): a capture bar asks for the shape
// (area, window, full screen), Spectacle takes the picture in the
// background, the file goes to Pictures/Screenshots and the picture to the
// clipboard (so it reaches the clipboard history), and a preview in the
// corner offers Copy and Delete. Meta+Shift+3/4/5 stay Spectacle's own.
// The bar also starts a screen recording (screenrecorder.h).
class Screenshot : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    explicit Screenshot(QObject *parent = nullptr);

    bool busy() const;
    // While the screen is recorded, the shortcut ends the recording
    // instead of opening the bar.
    void setScreenRecorder(ScreenRecorder *recorder);

    // mode is "area", "window" or "screen". The bar has closed by now; the
    // picture is taken after a short wait so the bar is not in it.
    Q_INVOKABLE void capture(const QString &mode);
    // Moves a saved screenshot to the trash.
    Q_INVOKABLE bool remove(const QUrl &file);

Q_SIGNALS:
    // The global shortcut was pressed, with no screen recording to end.
    void barRequested();
    // The picture is saved at file.
    void captured(const QUrl &file);
    // Nothing was saved and the user did not cancel.
    void failed();
    void busyChanged();

private:
    void run(const QStringList &modeArguments, const QString &path);

    QAction *m_action;
    QProcess *m_process = nullptr;
    ScreenRecorder *m_recorder = nullptr;
    QString m_path;
};
