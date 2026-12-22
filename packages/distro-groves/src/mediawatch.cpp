/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "mediawatch.h"

#include <QLoggingCategory>

#include <pipewire/pipewire.h>
#include <spa/utils/dict.h>

#include <cerrno>
#include <cstring>

using namespace Qt::Literals::StringLiterals;

Q_LOGGING_CATEGORY(lcMedia, "groves.sleep.media", QtInfoMsg)

namespace
{
bool startsWith(const char *value, const char *prefix)
{
    return value && std::strncmp(value, prefix, std::strlen(prefix)) == 0;
}

pid_t toPid(const char *value)
{
    if (!value) {
        return 0;
    }
    bool ok = false;
    const int pid = QByteArray(value).toInt(&ok);
    return ok && pid > 0 ? pid_t(pid) : 0;
}

// How long the first picture of the graph may take before the answer goes
// out without it.
constexpr int readyTimeoutMs = 1000;
}

struct MediaWatch::Object {
    MediaWatch *watch = nullptr;
    quint32 id = 0;
    pw_proxy *proxy = nullptr;
    spa_hook listener{};
    bool isNode = false;
    // Node
    QByteArray mediaClass;
    bool running = false;
    quint32 clientId = 0;
    pid_t reportedPid = 0;
    // Client (and the same facts copied on a node by some servers)
    pid_t socketPid = 0;
    QString flatpakAppId;

    ~Object()
    {
        spa_hook_remove(&listener);
        if (proxy) {
            pw_proxy_destroy(proxy);
        }
    }
};

struct MediaWatch::Callbacks {
    static void nodeInfo(void *data, const pw_node_info *info)
    {
        auto *o = static_cast<Object *>(data);
        const bool wasRunning = o->running;
        if (info->change_mask & PW_NODE_CHANGE_MASK_STATE) {
            o->running = info->state == PW_NODE_STATE_RUNNING;
        }
        if ((info->change_mask & PW_NODE_CHANGE_MASK_PROPS) && info->props) {
            if (const char *v = spa_dict_lookup(info->props, PW_KEY_MEDIA_CLASS)) {
                o->mediaClass = v;
            }
            o->clientId = quint32(toPid(spa_dict_lookup(info->props, PW_KEY_CLIENT_ID)));
            o->reportedPid = toPid(spa_dict_lookup(info->props, PW_KEY_APP_PROCESS_ID));
            if (const char *v = spa_dict_lookup(info->props, "pipewire.access.portal.app_id")) {
                o->flatpakAppId = QString::fromUtf8(v);
            }
        }
        if (o->running != wasRunning) {
            qCDebug(lcMedia) << "stream" << o->id << o->mediaClass << (o->running ? "running" : "stopped");
            Q_EMIT o->watch->changed();
        }
    }

    static void clientInfo(void *data, const pw_client_info *info)
    {
        auto *o = static_cast<Object *>(data);
        if ((info->change_mask & PW_CLIENT_CHANGE_MASK_PROPS) && info->props) {
            o->socketPid = toPid(spa_dict_lookup(info->props, PW_KEY_SEC_PID));
            o->reportedPid = toPid(spa_dict_lookup(info->props, PW_KEY_APP_PROCESS_ID));
            if (const char *v = spa_dict_lookup(info->props, "pipewire.access.portal.app_id")) {
                o->flatpakAppId = QString::fromUtf8(v);
            }
        }
    }

    static void global(void *data, uint32_t id, uint32_t, const char *type, uint32_t, const spa_dict *props)
    {
        auto *w = static_cast<MediaWatch *>(data);
        if (std::strcmp(type, PW_TYPE_INTERFACE_Node) == 0) {
            // Only streams can belong to an app; devices and filters are the
            // system's.
            const char *mediaClass = props ? spa_dict_lookup(props, PW_KEY_MEDIA_CLASS) : nullptr;
            if (!startsWith(mediaClass, "Stream/")) {
                return;
            }
            auto *o = new Object;
            o->watch = w;
            o->id = id;
            o->isNode = true;
            o->mediaClass = mediaClass;
            o->proxy = static_cast<pw_proxy *>(pw_registry_bind(w->m_registry, id, PW_TYPE_INTERFACE_Node, PW_VERSION_NODE, 0));
            if (!o->proxy) {
                delete o;
                return;
            }
            pw_node_add_listener(reinterpret_cast<pw_node *>(o->proxy), &o->listener, &nodeEvents, o);
            w->m_nodes.insert(id, o);
        } else if (std::strcmp(type, PW_TYPE_INTERFACE_Client) == 0) {
            auto *o = new Object;
            o->watch = w;
            o->id = id;
            o->proxy = static_cast<pw_proxy *>(pw_registry_bind(w->m_registry, id, PW_TYPE_INTERFACE_Client, PW_VERSION_CLIENT, 0));
            if (!o->proxy) {
                delete o;
                return;
            }
            pw_client_add_listener(reinterpret_cast<pw_client *>(o->proxy), &o->listener, &clientEvents, o);
            w->m_clients.insert(id, o);
        }
    }

    static void globalRemove(void *data, uint32_t id)
    {
        auto *w = static_cast<MediaWatch *>(data);
        if (Object *o = w->m_nodes.take(id)) {
            const bool wasRunning = o->running;
            delete o;
            if (wasRunning) {
                Q_EMIT w->changed();
            }
        }
        delete w->m_clients.take(id);
    }

    static void coreDone(void *data, uint32_t id, int seq)
    {
        auto *w = static_cast<MediaWatch *>(data);
        if (id != PW_ID_CORE || seq != w->m_syncSeq) {
            return;
        }
        // Round one brings the globals (and binds them), round two the
        // information of every bound node and client.
        if (++w->m_syncRound < 2) {
            w->m_syncSeq = pw_core_sync(w->m_core, PW_ID_CORE, w->m_syncSeq);
            return;
        }
        w->setReady();
    }

    static void coreError(void *data, uint32_t id, int, int res, const char *message)
    {
        auto *w = static_cast<MediaWatch *>(data);
        if (id == PW_ID_CORE && res == -EPIPE) {
            qCWarning(lcMedia) << "PipeWire went away:" << message;
            // Leave the PipeWire callback before tearing the connection down.
            QMetaObject::invokeMethod(
                w,
                [w] {
                    w->disconnectFromDaemon();
                    w->m_reconnect.start();
                },
                Qt::QueuedConnection);
        }
    }

    static inline const pw_node_events nodeEvents = {
        .version = PW_VERSION_NODE_EVENTS,
        .info = nodeInfo,
        .param = nullptr,
    };
    static inline const pw_client_events clientEvents = {
        .version = PW_VERSION_CLIENT_EVENTS,
        .info = clientInfo,
        .permissions = nullptr,
    };
    static inline const pw_registry_events registryEvents = {
        .version = PW_VERSION_REGISTRY_EVENTS,
        .global = global,
        .global_remove = globalRemove,
    };
    static inline const pw_core_events coreEvents = {
        .version = PW_VERSION_CORE_EVENTS,
        .info = nullptr,
        .done = coreDone,
        .ping = nullptr,
        .error = coreError,
        .remove_id = nullptr,
        .bound_id = nullptr,
        .add_mem = nullptr,
        .remove_mem = nullptr,
        .bound_props = nullptr,
    };
};

MediaWatch::MediaWatch(QObject *parent)
    : QObject(parent)
{
    pw_init(nullptr, nullptr);
    m_reconnect.setSingleShot(true);
    m_reconnect.setInterval(2000);
    connect(&m_reconnect, &QTimer::timeout, this, &MediaWatch::connectToDaemon);
    m_loop = pw_loop_new(nullptr);
    if (!m_loop) {
        qCWarning(lcMedia) << "no PipeWire loop";
        setReady();
        return;
    }
    m_notifier = std::make_unique<QSocketNotifier>(pw_loop_get_fd(m_loop), QSocketNotifier::Read);
    connect(m_notifier.get(), &QSocketNotifier::activated, this, &MediaWatch::dispatch);
    m_context = pw_context_new(m_loop, nullptr, 0);
    connectToDaemon();
    // PipeWire not answering must not hold the decisions back for long.
    QTimer::singleShot(readyTimeoutMs, this, &MediaWatch::setReady);
}

MediaWatch::~MediaWatch()
{
    disconnectFromDaemon();
    m_notifier.reset();
    if (m_context) {
        pw_context_destroy(m_context);
    }
    if (m_loop) {
        pw_loop_destroy(m_loop);
    }
    pw_deinit();
}

void MediaWatch::connectToDaemon()
{
    if (!m_context || m_core) {
        return;
    }
    m_core = pw_context_connect(m_context, nullptr, 0);
    if (!m_core) {
        qCWarning(lcMedia) << "cannot reach PipeWire:" << strerror(errno);
        m_reconnect.start();
        return;
    }
    m_coreListener = std::make_unique<spa_hook>();
    std::memset(m_coreListener.get(), 0, sizeof(spa_hook));
    pw_core_add_listener(m_core, m_coreListener.get(), &Callbacks::coreEvents, this);
    m_registry = pw_core_get_registry(m_core, PW_VERSION_REGISTRY, 0);
    m_registryListener = std::make_unique<spa_hook>();
    std::memset(m_registryListener.get(), 0, sizeof(spa_hook));
    pw_registry_add_listener(m_registry, m_registryListener.get(), &Callbacks::registryEvents, this);
    m_syncRound = 0;
    m_syncSeq = pw_core_sync(m_core, PW_ID_CORE, 0);
    dispatch();
}

void MediaWatch::disconnectFromDaemon()
{
    const bool hadRunning = !running().isEmpty();
    qDeleteAll(m_nodes);
    m_nodes.clear();
    qDeleteAll(m_clients);
    m_clients.clear();
    if (m_registryListener) {
        spa_hook_remove(m_registryListener.get());
        m_registryListener.reset();
    }
    if (m_registry) {
        pw_proxy_destroy(reinterpret_cast<pw_proxy *>(m_registry));
        m_registry = nullptr;
    }
    if (m_coreListener) {
        spa_hook_remove(m_coreListener.get());
        m_coreListener.reset();
    }
    if (m_core) {
        pw_core_disconnect(m_core);
        m_core = nullptr;
    }
    if (hadRunning) {
        Q_EMIT changed();
    }
}

void MediaWatch::dispatch()
{
    pw_loop_enter(m_loop);
    pw_loop_iterate(m_loop, 0);
    pw_loop_leave(m_loop);
}

void MediaWatch::setReady()
{
    if (m_ready) {
        return;
    }
    m_ready = true;
    Q_EMIT readyChanged();
}

bool MediaWatch::ready() const
{
    return m_ready;
}

bool MediaWatch::connected() const
{
    return m_core != nullptr;
}

QList<MediaWatch::Stream> MediaWatch::running() const
{
    QList<Stream> result;
    for (const Object *node : m_nodes) {
        if (!node->running) {
            continue;
        }
        Stream s;
        if (node->mediaClass == "Stream/Output/Audio") {
            s.kind = Kind::Playback;
        } else if (node->mediaClass == "Stream/Input/Audio" || node->mediaClass == "Stream/Input/Video") {
            s.kind = Kind::Capture;
        } else {
            continue;
        }
        if (node->reportedPid > 0) {
            s.pids.append(node->reportedPid);
        }
        s.flatpakAppId = node->flatpakAppId;
        if (const Object *client = m_clients.value(node->clientId)) {
            if (client->socketPid > 0) {
                s.pids.append(client->socketPid);
            }
            if (client->reportedPid > 0) {
                s.pids.append(client->reportedPid);
            }
            if (s.flatpakAppId.isEmpty()) {
                s.flatpakAppId = client->flatpakAppId;
            }
        }
        result.append(s);
    }
    return result;
}

#include "moc_mediawatch.cpp"
