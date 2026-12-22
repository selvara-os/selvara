/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QHash>
#include <QObject>
#include <QString>
#include <QThreadPool>
#include <QTimer>

class QSocketNotifier;

// Which of this user's processes has a camera device open (F54).
//
// Camera devices have no change notification of their own, and finding the
// process that holds one means reading every open file of every process of
// the user: several thousand links on a desktop with a browser and a few
// Electron apps, more than 100 ms of file system calls. That scan used to
// run on the shell's main thread every three seconds, so the shell missed
// frames every three seconds.
//
// The device files are watched with inotify instead: opening and closing a
// camera (by any process, also inside a Flatpak, which sees the same device
// files) is an event, and only an event starts a scan. The scan runs on a
// worker thread and reports back to the thread of this object. When the
// devices cannot be watched (no permission to read them), the scan falls
// back to the old interval, still off the main thread.
class CameraWatcher : public QObject
{
    Q_OBJECT

public:
    // What a scan found: a process holding a camera that is not the media
    // server (pid > 0, its program), else only whether any process does.
    struct Holder {
        bool inUse = false;
        uint pid = 0;
        QString program;
    };

    // deviceDirectory and processDirectory are /dev and /proc; the tests
    // give a folder of their own and the real /proc.
    explicit CameraWatcher(QObject *parent = nullptr, const QString &deviceDirectory = QStringLiteral("/dev"),
                           const QString &processDirectory = QStringLiteral("/proc"));
    ~CameraWatcher() override;

    Holder holder() const;
    // The device files are watched (false: the fallback interval is used).
    bool watching() const;
    // The number of scans started, for the tests.
    int scans() const;

    // One scan of every process of this user, on the calling thread.
    static Holder scan(const QString &deviceDirectory, const QString &processDirectory, uint uid);
    static bool isMediaServer(const QString &program);

Q_SIGNALS:
    void changed();

private:
    void watchDevices();
    void readEvents();
    void requestScan();
    void startScan();
    void finishScan(const Holder &holder);

    QString m_deviceDirectory;
    QString m_processDirectory;
    int m_inotify = -1;
    QSocketNotifier *m_notifier = nullptr;
    int m_directoryWatch = -1;
    QHash<int, QString> m_deviceWatches;
    QTimer m_settle;
    QTimer m_fallback;
    // One worker of its own, so the destructor waits only for its scan.
    QThreadPool m_pool;
    bool m_scanning = false;
    bool m_scanAgain = false;
    int m_scans = 0;
    Holder m_holder;
};
