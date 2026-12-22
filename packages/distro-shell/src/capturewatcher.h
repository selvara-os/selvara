/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QDBusConnection>
#include <QList>
#include <QObject>
#include <QString>

#include <functional>

class CaptureItem;

// What the system itself says about captures of the screen, read from the
// status items registered with org.kde.StatusNotifierWatcher:
// - Spectacle 6.3 has a status item only for a screen recording ("Spectacle
//   is Recording", "Click to finish recording"); activating it finishes the
//   recording. It records through KWin directly, not through the portal.
// - xdg-desktop-portal-kde has one while an application shares or records
//   the screen through the portal; its tooltip says to which application.
// An item is told apart by the program of the process that owns it.
class CaptureWatcher : public QObject
{
    Q_OBJECT

public:
    // The file name of the program a process runs, empty when unknown.
    using ProgramOf = std::function<QString(uint pid)>;

    explicit CaptureWatcher(QObject *parent = nullptr, const QDBusConnection &bus = QDBusConnection::sessionBus(), ProgramOf programOf = {});

    bool recording() const;
    // Milliseconds since the epoch when the recording was seen to start; 0
    // while nothing records, and when it was already running when the
    // watcher started (the time it started is then unknown).
    qint64 recordingSince() const;
    // The portal's own words about what is shared and with whom, empty
    // when it says nothing.
    QString sharingText() const;

    // Finishes the recording, as a click on Spectacle's status item does.
    void stopRecording();

    // The default ProgramOf, from /proc.
    static QString programOfProcess(uint pid);

Q_SIGNALS:
    void changed();

private Q_SLOTS:
    void onRegistered(const QString &address);
    void onUnregistered(const QString &address);

private:
    void listItems();
    void addItem(const QString &address, bool seenStarting);
    void removeItem(const QString &address);
    void follow(CaptureItem *item);
    void read(CaptureItem *item);
    void update();

    QDBusConnection m_bus;
    ProgramOf m_programOf;
    QList<CaptureItem *> m_items;
    bool m_recording = false;
    qint64 m_recordingSince = 0;
    QString m_sharingText;
};
