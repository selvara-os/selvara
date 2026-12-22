/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "visualizercore.h"

#include <QElapsedTimer>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QTimer>

#include <array>
#include <memory>

class MonitorCapture;
class SpectrumBars;

namespace PulseAudioQt
{
class Sink;
class SinkInput;
}

// The one capture and the one 30 Hz clock behind every Audio Visualizer
// widget. It captures only while a widget can be seen and the sound server
// has an unpaused, unmuted stream on the default output (from the server's
// events through PulseAudioQt: nothing is polled), and Visualizer::Gate
// decides the rest. It is made with the first widget; without widgets it
// holds no capture and runs no timer.
class SpectrumSource : public QObject
{
    Q_OBJECT

public:
    static SpectrumSource *instance();
    ~SpectrumSource() override;

    void addView(SpectrumBars *view);
    void removeView(SpectrumBars *view);
    // A view became visible or stopped being so.
    void viewChanged();
    // A stream, the output or the player changed.
    void soundChanged();

private:
    explicit SpectrumSource(QObject *parent);

    void watchSinkInput(PulseAudioQt::SinkInput *input);
    void watchDefaultSink();
    bool soundPlaying() const;
    bool anyViewLive() const;
    // Reads the conditions again; changed: also listen again at once.
    void evaluate(bool changed);
    // Makes the capture and the timers what the gate says.
    void apply();
    void tick();
    void timerOver();

    QList<SpectrumBars *> m_views;
    QPointer<PulseAudioQt::Sink> m_sink;
    Visualizer::Gate m_gate;
    Visualizer::Gate::Phase m_applied = Visualizer::Gate::Phase::Off;
    std::unique_ptr<MonitorCapture> m_capture;
    bool m_capturing = false;
    QTimer m_frameTimer;
    QTimer m_phaseTimer;
    QElapsedTimer m_clock;

    Visualizer::Analyzer m_analyzer;
    std::array<float, Visualizer::fftSize> m_samples{};
    std::array<float, Visualizer::binCount> m_magnitudes{};
    // The samples counted when the capture started, and at the last update.
    quint64 m_startCount = 0;
    quint64 m_seenCount = 0;
    qint64 m_seenAt = 0;
};
