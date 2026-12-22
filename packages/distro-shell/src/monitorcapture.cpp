/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "monitorcapture.h"

#include <pipewire/pipewire.h>
#include <spa/param/audio/format-utils.h>

#include <QLoggingCategory>

#include <algorithm>
#include <cmath>

Q_LOGGING_CATEGORY(lcCapture, "shell.visualizer.capture", QtWarningMsg)

MonitorCapture::MonitorCapture(const QByteArray &applicationName)
    : m_applicationName(applicationName)
{
    pw_init(nullptr, nullptr);
    m_loop = pw_thread_loop_new("visualizer", nullptr);
    if (!m_loop) {
        qCWarning(lcCapture, "Cannot make the PipeWire thread loop");
        return;
    }
    m_event = pw_loop_add_event(pw_thread_loop_get_loop(m_loop), &MonitorCapture::onWanted, this);
    if (!m_event || pw_thread_loop_start(m_loop) < 0) {
        qCWarning(lcCapture, "Cannot start the PipeWire thread loop");
        if (m_event) {
            pw_loop_destroy_source(pw_thread_loop_get_loop(m_loop), m_event);
            m_event = nullptr;
        }
        pw_thread_loop_destroy(m_loop);
        m_loop = nullptr;
    }
}

MonitorCapture::~MonitorCapture()
{
    if (!m_loop) {
        return;
    }
    m_wanted.store(false);
    pw_thread_loop_lock(m_loop);
    closeStream();
    closeConnection();
    pw_loop_destroy_source(pw_thread_loop_get_loop(m_loop), m_event);
    pw_thread_loop_unlock(m_loop);
    pw_thread_loop_stop(m_loop);
    pw_thread_loop_destroy(m_loop);
}

void MonitorCapture::setCapturing(bool capturing)
{
    if (m_wanted.exchange(capturing) != capturing && m_loop) {
        pw_loop_signal_event(pw_thread_loop_get_loop(m_loop), m_event);
    }
}

quint64 MonitorCapture::written() const
{
    return m_written.load(std::memory_order_acquire);
}

bool MonitorCapture::latest(std::span<float> samples) const
{
    const quint64 end = written();
    if (samples.size() > ringSize / 2 || end < samples.size()) {
        return false;
    }
    const quint64 start = end - samples.size();
    for (std::size_t i = 0; i < samples.size(); ++i) {
        samples[i] = m_ring[(start + i) % ringSize].load(std::memory_order_relaxed);
    }
    return true;
}

float MonitorCapture::takePeak()
{
    return m_peak.exchange(0);
}

int MonitorCapture::sampleRate() const
{
    return m_rate.load();
}

void MonitorCapture::onWanted(void *data, uint64_t)
{
    static_cast<MonitorCapture *>(data)->reconcile();
}

void MonitorCapture::reconcile()
{
    if (m_broken) {
        closeStream();
        closeConnection();
        m_broken = false;
    }
    if (!m_wanted.load()) {
        closeStream();
    } else if (!m_stream) {
        openStream();
    }
}

void MonitorCapture::openStream()
{
    if (!m_core) {
        // The name keeps the shell's own capture out of its "a microphone is
        // in use" warning (IslandService::checkPrivacy).
        m_context = pw_context_new(pw_thread_loop_get_loop(m_loop), pw_properties_new(PW_KEY_APP_NAME, m_applicationName.constData(), nullptr), 0);
        m_core = m_context ? pw_context_connect(m_context, nullptr, 0) : nullptr;
        if (!m_core) {
            qCWarning(lcCapture, "Cannot connect to PipeWire");
            closeConnection();
            return;
        }
        static const pw_core_events coreEvents = [] {
            pw_core_events events{};
            events.version = PW_VERSION_CORE_EVENTS;
            events.error = &MonitorCapture::onCoreError;
            return events;
        }();
        pw_core_add_listener(m_core, &m_coreHook, &coreEvents, this);
    }

    // stream.capture.sink: the monitor of an output, which WirePlumber picks
    // among the sinks only, and follows when the default changes.
    // stream.monitor: a level display, so a Bluetooth headset is not switched
    // to its call profile for it (autoswitch-bluetooth-profile.lua).
    // node.passive: the capture does not keep the output awake.
    pw_properties *properties = pw_properties_new(PW_KEY_MEDIA_TYPE, "Audio",
                                                  PW_KEY_MEDIA_CATEGORY, "Capture",
                                                  PW_KEY_APP_NAME, m_applicationName.constData(),
                                                  PW_KEY_NODE_NAME, "@DISTRO_ID@-visualizer",
                                                  PW_KEY_STREAM_CAPTURE_SINK, "true",
                                                  PW_KEY_STREAM_MONITOR, "true",
                                                  PW_KEY_NODE_PASSIVE, "true",
                                                  PW_KEY_NODE_LATENCY, "1024/48000",
                                                  "state.restore-target", "false",
                                                  "state.restore-props", "false",
                                                  nullptr);
    m_stream = pw_stream_new(m_core, "@DISTRO_ID@-visualizer", properties);
    if (!m_stream) {
        qCWarning(lcCapture, "Cannot make the capture stream");
        m_broken = true;
        return;
    }
    static const pw_stream_events streamEvents = [] {
        pw_stream_events events{};
        events.version = PW_VERSION_STREAM_EVENTS;
        events.state_changed = [](void *data, pw_stream_state old, pw_stream_state state, const char *error) {
            MonitorCapture::onStateChanged(data, old, state, error);
        };
        events.param_changed = &MonitorCapture::onFormat;
        events.process = &MonitorCapture::onProcess;
        return events;
    }();
    pw_stream_add_listener(m_stream, &m_streamHook, &streamEvents, this);

    // One channel of floats at the output's own rate: nothing is resampled.
    std::array<uint8_t, 1024> buffer;
    spa_pod_builder builder;
    spa_pod_builder_init(&builder, buffer.data(), buffer.size());
    spa_audio_info_raw info{};
    info.format = SPA_AUDIO_FORMAT_F32;
    info.channels = 1;
    info.position[0] = SPA_AUDIO_CHANNEL_MONO;
    const spa_pod *params[1] = {spa_format_audio_raw_build(&builder, SPA_PARAM_EnumFormat, &info)};
    const auto flags = static_cast<pw_stream_flags>(PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS | PW_STREAM_FLAG_RT_PROCESS);
    const int result = pw_stream_connect(m_stream, PW_DIRECTION_INPUT, PW_ID_ANY, flags, params, 1);
    if (result < 0) {
        qCWarning(lcCapture, "Cannot connect the capture stream: %d", result);
        m_broken = true;
    }
    qCDebug(lcCapture, "stream opened");
}

void MonitorCapture::closeStream()
{
    if (m_stream) {
        spa_hook_remove(&m_streamHook);
        pw_stream_destroy(m_stream);
        m_stream = nullptr;
        qCDebug(lcCapture, "stream destroyed");
    }
}

void MonitorCapture::closeConnection()
{
    if (m_core) {
        spa_hook_remove(&m_coreHook);
        pw_core_disconnect(m_core);
        m_core = nullptr;
    }
    if (m_context) {
        pw_context_destroy(m_context);
        m_context = nullptr;
    }
}

void MonitorCapture::onCoreError(void *data, uint32_t id, int, int res, const char *message)
{
    qCWarning(lcCapture, "PipeWire error on object %u: %d %s", id, res, message);
    if (id == PW_ID_CORE) {
        // Not from inside the core's own callback: at the next change.
        static_cast<MonitorCapture *>(data)->m_broken = true;
    }
}

void MonitorCapture::onStateChanged(void *data, int, int state, const char *error)
{
    if (state == PW_STREAM_STATE_ERROR) {
        qCWarning(lcCapture, "The capture stream failed: %s", error ? error : "");
        static_cast<MonitorCapture *>(data)->m_broken = true;
    }
}

void MonitorCapture::onFormat(void *data, uint32_t id, const spa_pod *param)
{
    if (!param || id != SPA_PARAM_Format) {
        return;
    }
    uint32_t type = 0;
    uint32_t subtype = 0;
    if (spa_format_parse(param, &type, &subtype) < 0 || type != SPA_MEDIA_TYPE_audio || subtype != SPA_MEDIA_SUBTYPE_raw) {
        return;
    }
    spa_audio_info_raw info{};
    if (spa_format_audio_raw_parse(param, &info) >= 0) {
        static_cast<MonitorCapture *>(data)->m_rate.store(int(info.rate));
    }
}

// On the real-time data thread: no allocation, no lock, no log.
void MonitorCapture::onProcess(void *data)
{
    auto *self = static_cast<MonitorCapture *>(data);
    pw_buffer *buffer = pw_stream_dequeue_buffer(self->m_stream);
    if (!buffer) {
        return;
    }
    const spa_data &block = buffer->buffer->datas[0];
    if (block.data && block.chunk && block.maxsize > 0) {
        const uint32_t offset = std::min(block.chunk->offset, block.maxsize);
        const uint32_t bytes = std::min(block.chunk->size, block.maxsize - offset);
        const auto *samples = reinterpret_cast<const float *>(static_cast<const uint8_t *>(block.data) + offset);
        const std::size_t count = bytes / sizeof(float);
        const quint64 start = self->m_written.load(std::memory_order_relaxed);
        float peak = 0;
        for (std::size_t i = 0; i < count; ++i) {
            const float sample = std::isfinite(samples[i]) ? samples[i] : 0.0f;
            peak = std::max(peak, std::fabs(sample));
            self->m_ring[(start + i) % ringSize].store(sample, std::memory_order_relaxed);
        }
        self->m_written.store(start + count, std::memory_order_release);
        if (peak > self->m_peak.load()) {
            self->m_peak.store(peak);
        }
    }
    pw_stream_queue_buffer(self->m_stream, buffer);
}
