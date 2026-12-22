/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "spectrumsource.h"

#include "monitorcapture.h"
#include "spectrumbars.h"

#include <PulseAudioQt/Context>
#include <PulseAudioQt/Server>
#include <PulseAudioQt/Sink>
#include <PulseAudioQt/SinkInput>
#include <PulseAudioQt/Stream>
#include <PulseAudioQt/VolumeObject>

#include <QCoreApplication>
#include <QDebug>
#include <QLoggingCategory>

#include <algorithm>

// On with QT_LOGGING_RULES="shell.visualizer*.debug=true": every change of
// what runs.
Q_LOGGING_CATEGORY(lcVisualizer, "shell.visualizer", QtWarningMsg)

namespace
{
// No new samples for this long: the output stopped giving any, and what is in
// the ring is old.
constexpr qint64 staleMs = 250;
constexpr int usualRate = 48000;
}

SpectrumSource *SpectrumSource::instance()
{
    static QPointer<SpectrumSource> source;
    if (!source) {
        source = new SpectrumSource(QCoreApplication::instance());
    }
    return source;
}

SpectrumSource::SpectrumSource(QObject *parent)
    : QObject(parent)
{
    m_clock.start();
    m_frameTimer.setTimerType(Qt::PreciseTimer);
    m_frameTimer.setInterval(Visualizer::frameMs);
    connect(&m_frameTimer, &QTimer::timeout, this, &SpectrumSource::tick);
    m_phaseTimer.setSingleShot(true);
    connect(&m_phaseTimer, &QTimer::timeout, this, &SpectrumSource::timerOver);

    auto context = PulseAudioQt::Context::instance();
    connect(context, &PulseAudioQt::Context::sinkInputAdded, this, [this](PulseAudioQt::SinkInput *input) {
        watchSinkInput(input);
        soundChanged();
    });
    connect(context, &PulseAudioQt::Context::sinkInputRemoved, this, [this](PulseAudioQt::SinkInput *input) {
        disconnect(input, nullptr, this, nullptr);
        soundChanged();
    });
    connect(context->server(), &PulseAudioQt::Server::defaultSinkChanged, this, [this]() {
        watchDefaultSink();
        soundChanged();
    });
    const auto inputs = context->sinkInputs();
    for (PulseAudioQt::SinkInput *input : inputs) {
        watchSinkInput(input);
    }
    watchDefaultSink();
}

SpectrumSource::~SpectrumSource() = default;

void SpectrumSource::watchSinkInput(PulseAudioQt::SinkInput *input)
{
    connect(input, &PulseAudioQt::Stream::corkedChanged, this, &SpectrumSource::soundChanged);
    connect(input, &PulseAudioQt::Stream::deviceIndexChanged, this, &SpectrumSource::soundChanged);
    connect(input, &PulseAudioQt::VolumeObject::mutedChanged, this, &SpectrumSource::soundChanged);
}

void SpectrumSource::watchDefaultSink()
{
    auto server = PulseAudioQt::Context::instance()->server();
    PulseAudioQt::Sink *sink = server ? server->defaultSink() : nullptr;
    if (sink == m_sink) {
        return;
    }
    if (m_sink) {
        disconnect(m_sink, nullptr, this, nullptr);
    }
    m_sink = sink;
    if (m_sink) {
        connect(m_sink, &PulseAudioQt::VolumeObject::mutedChanged, this, &SpectrumSource::soundChanged);
        // Not "listen again": a turn of the volume only matters at zero.
        connect(m_sink, &PulseAudioQt::VolumeObject::volumeChanged, this, &SpectrumSource::viewChanged);
    }
}

bool SpectrumSource::soundPlaying() const
{
    auto context = PulseAudioQt::Context::instance();
    auto server = context->server();
    const PulseAudioQt::Sink *sink = server ? server->defaultSink() : nullptr;
    // The monitor carries the sound from before the output's own volume, so a
    // muted output or one at zero is silence for the user.
    if (!sink || sink->isMuted() || sink->volume() <= 0) {
        return false;
    }
    const auto inputs = context->sinkInputs();
    return std::any_of(inputs.cbegin(), inputs.cend(), [sink](const PulseAudioQt::SinkInput *input) {
        return Visualizer::streamAudible(input->isCorked(), input->isMuted(), input->deviceIndex(), sink->index());
    });
}

bool SpectrumSource::anyViewLive() const
{
    return std::any_of(m_views.cbegin(), m_views.cend(), [](const SpectrumBars *view) {
        return view->live();
    });
}

void SpectrumSource::addView(SpectrumBars *view)
{
    if (!m_views.contains(view)) {
        m_views.append(view);
        evaluate(false);
    }
}

void SpectrumSource::removeView(SpectrumBars *view)
{
    if (m_views.removeAll(view) > 0) {
        evaluate(false);
    }
}

void SpectrumSource::viewChanged()
{
    evaluate(false);
}

void SpectrumSource::soundChanged()
{
    evaluate(true);
}

void SpectrumSource::evaluate(bool changed)
{
    const bool visible = anyViewLive();
    const qint64 now = m_clock.elapsed();
    m_gate.setConditions(visible, visible && soundPlaying(), now);
    if (changed) {
        m_gate.soundChanged(now);
    }
    apply();
}

void SpectrumSource::apply()
{
    const bool captures = m_gate.captures();
    if (captures && !m_capture) {
        m_capture = std::make_unique<MonitorCapture>(QCoreApplication::applicationName().toUtf8());
    }
    if (captures != m_capturing) {
        m_capturing = captures;
        if (captures) {
            m_startCount = m_seenCount = m_capture->written();
            m_seenAt = m_clock.elapsed();
            m_capture->takePeak();
        }
        if (m_capture) {
            m_capture->setCapturing(captures);
        }
    }
    if (m_gate.updates()) {
        if (!m_frameTimer.isActive()) {
            m_frameTimer.start();
        }
    } else {
        m_frameTimer.stop();
    }
    // Only when the phase changes: an event in between does not put off the
    // next listen.
    if (m_gate.phase() != m_applied) {
        m_applied = m_gate.phase();
        qCDebug(lcVisualizer) << "phase" << int(m_applied) << "(0 off, 1 listening, 2 settling, 3 waiting, 4 probing)";
        const int wait = m_gate.timerMs();
        if (wait >= 0) {
            m_phaseTimer.start(wait);
        } else {
            m_phaseTimer.stop();
        }
    }
    // The last widget is gone: the connection to PipeWire goes too.
    if (m_views.isEmpty()) {
        m_capture.reset();
    }
}

void SpectrumSource::tick()
{
    const qint64 now = m_clock.elapsed();
    bool heard = false;
    bool fresh = false;
    int rate = usualRate;
    if (m_capturing && m_capture) {
        const quint64 count = m_capture->written();
        if (count != m_seenCount) {
            m_seenCount = count;
            m_seenAt = now;
        }
        heard = m_capture->takePeak() >= Visualizer::silencePeak;
        fresh = now - m_seenAt < staleMs && count - m_startCount >= Visualizer::fftSize && m_capture->latest(m_samples);
        if (m_capture->sampleRate() > 0) {
            rate = m_capture->sampleRate();
        }
    }
    if (fresh) {
        m_analyzer.magnitudes(m_samples, m_magnitudes);
    } else {
        m_magnitudes.fill(0);
    }
    bool atRest = true;
    for (SpectrumBars *view : std::as_const(m_views)) {
        atRest = view->advance(m_magnitudes, rate) && atRest;
    }
    m_gate.frame(heard, atRest, now);
    apply();
}

void SpectrumSource::timerOver()
{
    const bool heard = m_capturing && m_capture && m_capture->takePeak() >= Visualizer::silencePeak;
    m_gate.timerOver(heard, m_clock.elapsed());
    apply();
}
