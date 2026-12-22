/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QByteArray>

#include <spa/utils/hook.h>

#include <array>
#include <atomic>
#include <span>

struct pw_context;
struct pw_core;
struct pw_stream;
struct pw_thread_loop;
struct spa_pod;
struct spa_source;

// Listens to the monitor of the default PipeWire output: what the user hears,
// never a microphone. PipeWire's own threads do all the work: the stream is
// made and destroyed on the thread loop, and its samples arrive on the data
// thread, which only writes them into a fixed ring in memory. Nothing is
// written anywhere else. Without capturing there is no stream; the idle
// connection and its sleeping threads stay until the object goes.
class MonitorCapture
{
public:
    explicit MonitorCapture(const QByteArray &applicationName);
    ~MonitorCapture();

    MonitorCapture(const MonitorCapture &) = delete;
    MonitorCapture &operator=(const MonitorCapture &) = delete;

    // From the caller's thread; returns at once.
    void setCapturing(bool capturing);

    // Mono samples received since the object was made.
    quint64 written() const;
    // The last samples.size() samples; false before that many arrived.
    bool latest(std::span<float> samples) const;
    // The largest sample since the last call, as an absolute value.
    float takePeak();
    // 0 until the stream has told its format.
    int sampleRate() const;

private:
    static constexpr std::size_t ringSize = 8192;

    static void onWanted(void *data, uint64_t count);
    static void onCoreError(void *data, uint32_t id, int seq, int res, const char *message);
    static void onStateChanged(void *data, int old, int state, const char *error);
    static void onFormat(void *data, uint32_t id, const spa_pod *param);
    static void onProcess(void *data);

    // On the thread loop, or with its lock held.
    void reconcile();
    void openStream();
    void closeStream();
    void closeConnection();

    const QByteArray m_applicationName;
    pw_thread_loop *m_loop = nullptr;
    spa_source *m_event = nullptr;
    pw_context *m_context = nullptr;
    pw_core *m_core = nullptr;
    pw_stream *m_stream = nullptr;
    spa_hook m_coreHook{};
    spa_hook m_streamHook{};
    // The connection or the stream failed: made anew at the next change.
    bool m_broken = false;

    std::atomic<bool> m_wanted{false};
    std::array<std::atomic<float>, ringSize> m_ring{};
    std::atomic<quint64> m_written{0};
    std::atomic<float> m_peak{0};
    std::atomic<int> m_rate{0};
};
