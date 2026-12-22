/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QList>
#include <QRect>
#include <QtGlobal>

#include <array>
#include <span>

// The parts of the Audio Visualizer widget that need no sound server and no
// screen: the transform, how its bins become bars, how bars fall, when the
// sound may be captured and whether windows cover the widget. Audio only ever
// becomes bar heights here; nothing keeps or sends it.
namespace Visualizer
{
constexpr int fftSize = 1024;
// From 0 Hz to half the sample rate, both ends included.
constexpr int binCount = fftSize / 2 + 1;

constexpr int minBars = 8;
constexpr int maxBars = 64;
constexpr qreal barWidth = 6;
constexpr qreal barGap = 4;

// 30 updates a second.
constexpr int frameMs = 33;
// How much of its full height a bar loses in one update at most.
constexpr float fallPerFrame = 0.08f;

// A block whose largest sample stays under this (-80 dB of full scale) is
// silence.
constexpr float silencePeak = 1e-4f;
constexpr qint64 silenceMs = 2000;
// While something is unpaused but silent: how long each new listen lasts, and
// the waits between them (the last one repeats).
constexpr int probeMs = 400;
constexpr std::array<int, 3> backoffMs{1000, 2000, 4000};

struct BarLayout {
    int count = 0;
    qreal width = 0;
    qreal gap = 0;
    // Where the first bar starts.
    qreal left = 0;
};

// As many bars of the fixed width and gap as fit, from minBars to maxBars. A
// room too narrow for minBars makes them thinner.
BarLayout barLayout(qreal room);

// A radix-2 transform of fftSize samples under a Hann window. The tables are
// made once; a transform allocates nothing.
class Analyzer
{
public:
    Analyzer();
    // The amplitude of each bin: a full-scale sine on a bin gives 1.
    void magnitudes(std::span<const float, fftSize> samples, std::span<float, binCount> out);

private:
    std::array<float, fftSize> m_window;
    std::array<float, fftSize / 2> m_cos;
    std::array<float, fftSize / 2> m_sin;
    std::array<quint16, fftSize> m_reverse;
    std::array<float, fftSize> m_re;
    std::array<float, fftSize> m_im;
    float m_scale = 1;
};

struct Band {
    // The loudest of first..last; with first > last, the value between bin
    // "last" and bin "first" at "fraction".
    int first = 0;
    int last = 0;
    float fraction = 0;
    // In dB: music has less in each higher octave, so the high bars are
    // raised to move like the low ones.
    float tilt = 0;
};

// Which bins each bar shows: bands that grow by the same ratio from 50 Hz to
// 16 kHz. A band narrower than one bin reads between the two bins around its
// middle, so the low bars do not move in blocks.
class BandMap
{
public:
    void build(int bars, int sampleRate);
    int bars() const
    {
        return m_bars;
    }
    int sampleRate() const
    {
        return m_rate;
    }
    // The height of a bar, 0 to 1, from the amplitudes of the bins.
    float level(int bar, std::span<const float, binCount> magnitudes) const;
    const Band &band(int bar) const
    {
        return m_map[bar];
    }

private:
    std::array<Band, maxBars> m_map{};
    int m_bars = 0;
    int m_rate = 0;
};

// A bar rises at once and falls by at most fallPerFrame.
float decayed(float level, float target);

// A stream of sound is heard on the default output.
bool streamAudible(bool corked, bool muted, quint32 device, quint32 defaultSinkIndex);

// Whether the windows together hide every pixel of the widget.
bool covered(const QRect &widget, const QList<QRect> &windows);

// When the sound is captured and when timers run. Time is given by the
// caller, in milliseconds.
//
// - Off: nothing runs.
// - Listening: capturing, 30 updates a second.
// - Settling: nothing plays any more; no capture, the bars fall, then Off.
// - Waiting: something is unpaused but was silent for silenceMs; no capture,
//   one timer until the next listen.
// - Probing: capturing for probeMs with one timer, no updates.
//
// No sound server reports that an unpaused, silent stream became audible, so
// Waiting and Probing alternate until it does, or something changes.
class Gate
{
public:
    enum class Phase { Off, Listening, Settling, Waiting, Probing };

    Phase phase() const
    {
        return m_phase;
    }
    bool captures() const
    {
        return m_phase == Phase::Listening || m_phase == Phase::Probing;
    }
    bool updates() const
    {
        return m_phase == Phase::Listening || m_phase == Phase::Settling;
    }
    // The length of the one-shot timer of this phase, or -1 without one.
    int timerMs() const;

    // visible: some widget can be seen. playing: the sound server has an
    // unpaused, unmuted stream on the default output, which is not muted.
    void setConditions(bool visible, bool playing, qint64 now);
    // A stream, the output or the player changed: listen again at once.
    void soundChanged(qint64 now);
    // One update. heard: sound above silence since the last one.
    void frame(bool heard, bool barsAtRest, qint64 now);
    // The one-shot timer of Waiting or Probing ended.
    void timerOver(bool heard, qint64 now);

private:
    void listen(qint64 now);

    Phase m_phase = Phase::Off;
    bool m_visible = false;
    bool m_playing = false;
    qint64 m_lastHeard = 0;
    std::size_t m_step = 0;
};
}
