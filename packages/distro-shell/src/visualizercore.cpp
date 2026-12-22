/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "visualizercore.h"

#include <QRegion>

#include <algorithm>
#include <cmath>
#include <numbers>

namespace Visualizer
{
namespace
{
constexpr double lowestHz = 50;
constexpr double highestHz = 16000;
// The amplitudes, in dB of full scale, of an empty and of a full bar.
constexpr float floorDb = -62;
constexpr float ceilingDb = -12;
constexpr float tiltPerOctave = 3;
constexpr double tiltPivotHz = 1000;
}

BarLayout barLayout(qreal room)
{
    BarLayout layout;
    if (room <= 0) {
        return layout;
    }
    layout.count = std::clamp(int(std::floor((room + barGap) / (barWidth + barGap))), minBars, maxBars);
    layout.width = barWidth;
    layout.gap = barGap;
    qreal used = layout.count * barWidth + (layout.count - 1) * barGap;
    if (used > room) {
        const qreal factor = room / used;
        layout.width *= factor;
        layout.gap *= factor;
        used = room;
    }
    layout.left = (room - used) / 2;
    return layout;
}

Analyzer::Analyzer()
{
    double sum = 0;
    for (int i = 0; i < fftSize; ++i) {
        const double value = 0.5 - 0.5 * std::cos(2 * std::numbers::pi * i / fftSize);
        m_window[i] = float(value);
        sum += value;
    }
    // Half of a real sine's energy is in the negative frequencies.
    m_scale = float(2 / sum);
    for (int i = 0; i < fftSize / 2; ++i) {
        m_cos[i] = float(std::cos(2 * std::numbers::pi * i / fftSize));
        m_sin[i] = float(-std::sin(2 * std::numbers::pi * i / fftSize));
    }
    int bits = 0;
    while ((1 << bits) < fftSize) {
        ++bits;
    }
    for (int i = 0; i < fftSize; ++i) {
        int reversed = 0;
        for (int b = 0; b < bits; ++b) {
            reversed |= ((i >> b) & 1) << (bits - 1 - b);
        }
        m_reverse[i] = quint16(reversed);
    }
}

void Analyzer::magnitudes(std::span<const float, fftSize> samples, std::span<float, binCount> out)
{
    for (int i = 0; i < fftSize; ++i) {
        m_re[m_reverse[i]] = samples[i] * m_window[i];
        m_im[i] = 0;
    }
    for (int length = 2; length <= fftSize; length *= 2) {
        const int half = length / 2;
        const int stride = fftSize / length;
        for (int start = 0; start < fftSize; start += length) {
            for (int k = 0; k < half; ++k) {
                const int a = start + k;
                const int b = a + half;
                const float c = m_cos[k * stride];
                const float s = m_sin[k * stride];
                const float re = m_re[b] * c - m_im[b] * s;
                const float im = m_re[b] * s + m_im[b] * c;
                m_re[b] = m_re[a] - re;
                m_im[b] = m_im[a] - im;
                m_re[a] += re;
                m_im[a] += im;
            }
        }
    }
    for (int i = 0; i < binCount; ++i) {
        out[i] = std::sqrt(m_re[i] * m_re[i] + m_im[i] * m_im[i]) * m_scale;
    }
}

void BandMap::build(int bars, int sampleRate)
{
    m_bars = std::clamp(bars, 0, maxBars);
    m_rate = sampleRate;
    if (m_bars == 0 || sampleRate <= 0) {
        m_bars = 0;
        return;
    }
    const double binHz = double(sampleRate) / fftSize;
    const double top = std::max(lowestHz * 2, std::min(highestHz, sampleRate / 2.0));
    const double ratio = top / lowestHz;
    for (int i = 0; i < m_bars; ++i) {
        const double from = lowestHz * std::pow(ratio, double(i) / m_bars);
        const double to = lowestHz * std::pow(ratio, double(i + 1) / m_bars);
        const double middle = std::sqrt(from * to);
        Band band;
        band.tilt = float(tiltPerOctave * std::log2(middle / tiltPivotHz));
        if (to - from < binHz) {
            const double position = std::clamp(middle / binHz, 0.0, double(binCount - 2));
            band.last = int(position);
            band.first = band.last + 1;
            band.fraction = float(position - band.last);
        } else {
            // A band at least one bin wide always holds a whole bin.
            band.first = std::clamp(int(std::ceil(from / binHz)), 0, binCount - 1);
            band.last = std::clamp(int(std::floor(to / binHz)), band.first, binCount - 1);
        }
        m_map[i] = band;
    }
}

float BandMap::level(int bar, std::span<const float, binCount> magnitudes) const
{
    if (bar < 0 || bar >= m_bars) {
        return 0;
    }
    const Band &band = m_map[bar];
    float amplitude = 0;
    if (band.first > band.last) {
        amplitude = magnitudes[band.last] * (1 - band.fraction) + magnitudes[band.first] * band.fraction;
    } else {
        for (int i = band.first; i <= band.last; ++i) {
            amplitude = std::max(amplitude, magnitudes[i]);
        }
    }
    if (amplitude <= 0) {
        return 0;
    }
    const float db = 20 * std::log10(amplitude) + band.tilt;
    return std::clamp((db - floorDb) / (ceilingDb - floorDb), 0.0f, 1.0f);
}

float decayed(float level, float target)
{
    return target >= level ? target : std::max(target, level - fallPerFrame);
}

bool streamAudible(bool corked, bool muted, quint32 device, quint32 defaultSinkIndex)
{
    return !corked && !muted && device == defaultSinkIndex;
}

bool covered(const QRect &widget, const QList<QRect> &windows)
{
    if (widget.isEmpty()) {
        return false;
    }
    QRegion left(widget);
    for (const QRect &window : windows) {
        if (!window.isEmpty()) {
            left -= window;
            if (left.isEmpty()) {
                return true;
            }
        }
    }
    return false;
}

int Gate::timerMs() const
{
    if (m_phase == Phase::Waiting) {
        return backoffMs[m_step];
    }
    return m_phase == Phase::Probing ? probeMs : -1;
}

void Gate::listen(qint64 now)
{
    m_phase = Phase::Listening;
    m_lastHeard = now;
}

void Gate::setConditions(bool visible, bool playing, qint64 now)
{
    const bool wasWanted = m_visible && m_playing;
    m_visible = visible;
    m_playing = playing;
    if (!visible) {
        // Nobody sees the bars fall.
        m_phase = Phase::Off;
    } else if (!playing) {
        if (m_phase == Phase::Listening || m_phase == Phase::Settling) {
            m_phase = Phase::Settling;
        } else {
            m_phase = Phase::Off;
        }
    } else if (!wasWanted) {
        m_step = 0;
        listen(now);
    }
}

void Gate::soundChanged(qint64 now)
{
    if (m_visible && m_playing && (m_phase == Phase::Waiting || m_phase == Phase::Probing)) {
        m_step = 0;
        listen(now);
    }
}

void Gate::frame(bool heard, bool barsAtRest, qint64 now)
{
    if (m_phase == Phase::Listening) {
        if (heard) {
            m_lastHeard = now;
            m_step = 0;
        } else if (now - m_lastHeard >= silenceMs && barsAtRest) {
            m_phase = Phase::Waiting;
        }
    } else if (m_phase == Phase::Settling && barsAtRest) {
        m_phase = Phase::Off;
    }
}

void Gate::timerOver(bool heard, qint64 now)
{
    if (m_phase == Phase::Waiting) {
        m_phase = Phase::Probing;
    } else if (m_phase == Phase::Probing) {
        if (heard) {
            m_step = 0;
            listen(now);
        } else {
            m_phase = Phase::Waiting;
            m_step = std::min(m_step + 1, backoffMs.size() - 1);
        }
    }
}
}
