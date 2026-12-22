/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QHash>
#include <QList>
#include <QObject>
#include <QSocketNotifier>
#include <QString>
#include <QTimer>

#include <memory>
#include <sys/types.h>

struct pw_loop;
struct pw_context;
struct pw_core;
struct pw_registry;
struct spa_hook;

// The PipeWire streams that are running, and whose they are. Listens to the
// PipeWire registry (one connection, event driven: nothing is polled) and
// keeps, for every stream node, its media class, its state and the client
// that made it.
class MediaWatch : public QObject
{
    Q_OBJECT

public:
    enum class Kind {
        Playback, // Stream/Output/Audio
        Capture, // Stream/Input/Audio, Stream/Input/Video: microphone, camera, screen sharing
    };

    // A running stream. Its owner is known by up to three facts: the process
    // id the PipeWire daemon took from the socket (pipewire.sec.pid; for
    // streams of the PulseAudio server that is the server itself), the
    // process id the client reported (application.process.id) and, for
    // sandboxed clients, the Flatpak application id
    // (pipewire.access.portal.app_id).
    struct Stream {
        Kind kind = Kind::Playback;
        QList<pid_t> pids;
        QString flatpakAppId;
    };

    explicit MediaWatch(QObject *parent = nullptr);
    ~MediaWatch() override;

    // True once the first full picture of the graph has arrived, or PipeWire
    // could not be reached (then nothing is running).
    bool ready() const;
    bool connected() const;

    QList<Stream> running() const;

Q_SIGNALS:
    void readyChanged();
    // A stream started or stopped running, or went away.
    void changed();

private:
    struct Object;
    struct Callbacks;
    friend struct Callbacks;

    void connectToDaemon();
    void disconnectFromDaemon();
    void dispatch();
    void setReady();

    pw_loop *m_loop = nullptr;
    pw_context *m_context = nullptr;
    pw_core *m_core = nullptr;
    pw_registry *m_registry = nullptr;
    std::unique_ptr<spa_hook> m_coreListener;
    std::unique_ptr<spa_hook> m_registryListener;
    std::unique_ptr<QSocketNotifier> m_notifier;
    QHash<quint32, Object *> m_nodes;
    QHash<quint32, Object *> m_clients;
    QTimer m_reconnect;
    int m_syncSeq = -1;
    int m_syncRound = 0;
    bool m_ready = false;
};
