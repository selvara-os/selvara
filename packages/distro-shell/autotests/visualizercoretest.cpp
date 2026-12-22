/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "visualizercore.h"

#include <QTest>

#include <algorithm>
#include <array>
#include <cmath>
#include <numbers>

using namespace Visualizer;
using Phase = Gate::Phase;

namespace
{
std::array<float, fftSize> sine(double bin, float amplitude)
{
    std::array<float, fftSize> samples;
    for (int i = 0; i < fftSize; ++i) {
        samples[i] = amplitude * float(std::sin(2 * std::numbers::pi * bin * i / fftSize));
    }
    return samples;
}

int loudestBar(const BandMap &map, std::span<const float, binCount> magnitudes)
{
    int best = 0;
    for (int i = 1; i < map.bars(); ++i) {
        if (map.level(i, magnitudes) > map.level(best, magnitudes)) {
            best = i;
        }
    }
    return best;
}
}

class VisualizerCoreTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void barsFollowTheWidth()
    {
        // The widget's widths in cells of 40, less 12 on each side.
        for (int columns = 3; columns <= 16; ++columns) {
            const qreal room = columns * 40 - 24;
            const BarLayout layout = barLayout(room);
            QCOMPARE(layout.count, columns * 4 - 2);
            QCOMPARE(layout.width, barWidth);
            QCOMPARE(layout.gap, barGap);
            // The same padding at every size: nothing left over.
            QCOMPARE(layout.left, 0.0);
        }
        QCOMPARE(barLayout(2000).count, maxBars);
        const BarLayout narrow = barLayout(40);
        QCOMPARE(narrow.count, minBars);
        QVERIFY(narrow.width < barWidth);
        QVERIFY(std::abs(narrow.count * narrow.width + (narrow.count - 1) * narrow.gap - 40) < 1e-6);
        QCOMPARE(barLayout(0).count, 0);
        QCOMPARE(barLayout(-5).count, 0);
    }

    void transformFindsASine()
    {
        Analyzer analyzer;
        std::array<float, binCount> magnitudes;
        analyzer.magnitudes(sine(64, 1.0f), magnitudes);
        const auto peak = std::max_element(magnitudes.begin(), magnitudes.end());
        QCOMPARE(int(peak - magnitudes.begin()), 64);
        QVERIFY(std::abs(*peak - 1.0f) < 0.01f);
        QVERIFY(magnitudes[200] < 1e-4f);

        std::array<float, fftSize> silence{};
        analyzer.magnitudes(silence, magnitudes);
        QCOMPARE(*std::max_element(magnitudes.begin(), magnitudes.end()), 0.0f);
    }

    void bandsCoverTheRange_data()
    {
        QTest::addColumn<int>("bars");
        QTest::addColumn<int>("rate");
        for (int bars : {minBars, 10, 30, 62, maxBars}) {
            for (int rate : {8000, 44100, 48000, 96000, 192000}) {
                QTest::addRow("%d bars at %d Hz", bars, rate) << bars << rate;
            }
        }
    }

    void bandsCoverTheRange()
    {
        QFETCH(int, bars);
        QFETCH(int, rate);
        BandMap map;
        map.build(bars, rate);
        QCOMPARE(map.bars(), bars);
        float previous = 0;
        for (int i = 0; i < bars; ++i) {
            const Band &band = map.band(i);
            QVERIFY(band.first >= 0 && band.first < binCount);
            QVERIFY(band.last >= 0 && band.last < binCount);
            QVERIFY(band.fraction >= 0 && band.fraction <= 1);
            // Never going down in frequency.
            const float position = band.first > band.last ? band.last + band.fraction : float(band.first);
            QVERIFY(position >= previous - 1.0f);
            previous = position;
        }
    }

    void tonesLandInTheirBars()
    {
        Analyzer analyzer;
        BandMap map;
        map.build(30, 48000);
        std::array<float, binCount> magnitudes;
        // About 190 Hz, 940 Hz and 7.5 kHz.
        int previous = -1;
        for (int bin : {4, 20, 160}) {
            analyzer.magnitudes(sine(bin, 0.1f), magnitudes);
            const int bar = loudestBar(map, magnitudes);
            QVERIFY(bar > previous);
            previous = bar;
        }
        magnitudes.fill(0);
        for (int i = 0; i < map.bars(); ++i) {
            QCOMPARE(map.level(i, magnitudes), 0.0f);
        }
        magnitudes.fill(1);
        QCOMPARE(map.level(15, magnitudes), 1.0f);
        QCOMPARE(map.level(-1, magnitudes), 0.0f);
        QCOMPARE(map.level(30, magnitudes), 0.0f);
    }

    void barsRiseAtOnceAndDecay()
    {
        QCOMPARE(decayed(0.2f, 0.9f), 0.9f);
        QCOMPARE(decayed(0.9f, 0.0f), 0.9f - fallPerFrame);
        QCOMPARE(decayed(0.9f, 0.87f), 0.87f);
        float level = 1;
        int frames = 0;
        while (level > 0 && frames < 100) {
            level = decayed(level, 0);
            ++frames;
        }
        QCOMPARE(level, 0.0f);
        // A full bar rests long before the silence ends the capture.
        QVERIFY(frames * frameMs < silenceMs);
    }

    void onlySoundOnTheDefaultOutputCounts()
    {
        QVERIFY(streamAudible(false, false, 3, 3));
        QVERIFY(!streamAudible(true, false, 3, 3));
        QVERIFY(!streamAudible(false, true, 3, 3));
        QVERIFY(!streamAudible(false, false, 4, 3));
    }

    void coveredOnlyWhenEveryPixelIs()
    {
        const QRect widget(100, 100, 300, 200);
        QVERIFY(!covered(widget, {}));
        QVERIFY(covered(widget, {QRect(0, 0, 1920, 1080)}));
        QVERIFY(covered(widget, {widget}));
        QVERIFY(!covered(widget, {QRect(0, 0, 399, 1080)}));
        // Two windows side by side, and with a gap between them.
        QVERIFY(covered(widget, {QRect(0, 0, 250, 1080), QRect(250, 0, 600, 1080)}));
        QVERIFY(!covered(widget, {QRect(0, 0, 246, 1080), QRect(254, 0, 600, 1080)}));
        // A window on another screen.
        QVERIFY(!covered(widget, {QRect(1920, 0, 1920, 1080)}));
        QVERIFY(!covered(QRect(), {QRect(0, 0, 10, 10)}));
    }

    void hiddenOrNothingPlayingRunsNothing()
    {
        Gate gate;
        gate.setConditions(false, true, 0);
        QCOMPARE(gate.phase(), Phase::Off);
        gate.setConditions(true, false, 0);
        QCOMPARE(gate.phase(), Phase::Off);
        QVERIFY(!gate.captures() && !gate.updates());
        QCOMPARE(gate.timerMs(), -1);
        gate.soundChanged(10);
        QCOMPARE(gate.phase(), Phase::Off);

        gate.setConditions(true, true, 20);
        QCOMPARE(gate.phase(), Phase::Listening);
        QVERIFY(gate.captures() && gate.updates());
        // Hidden: everything stops at once.
        gate.setConditions(false, true, 30);
        QCOMPARE(gate.phase(), Phase::Off);
        QVERIFY(!gate.captures() && !gate.updates());
        QCOMPARE(gate.timerMs(), -1);
    }

    void pausingLetsTheBarsFallThenStops()
    {
        Gate gate;
        gate.setConditions(true, true, 0);
        gate.setConditions(true, false, 100);
        QCOMPARE(gate.phase(), Phase::Settling);
        QVERIFY(!gate.captures());
        QVERIFY(gate.updates());
        gate.frame(false, false, 133);
        QCOMPARE(gate.phase(), Phase::Settling);
        gate.frame(false, true, 166);
        QCOMPARE(gate.phase(), Phase::Off);
        QVERIFY(!gate.updates());

        gate.setConditions(true, true, 200);
        gate.setConditions(true, false, 300);
        gate.setConditions(true, true, 333);
        QCOMPARE(gate.phase(), Phase::Listening);
    }

    void twoSecondsOfSilenceStopTheCapture()
    {
        Gate gate;
        gate.setConditions(true, true, 0);
        gate.frame(true, false, 500);
        gate.frame(false, true, 500 + silenceMs - 1);
        QCOMPARE(gate.phase(), Phase::Listening);
        // The same conditions again do not restart the count.
        gate.setConditions(true, true, 500 + silenceMs - 1);
        // Not while a bar is still falling.
        gate.frame(false, false, 500 + silenceMs);
        QCOMPARE(gate.phase(), Phase::Listening);
        gate.frame(false, true, 500 + silenceMs);
        QCOMPARE(gate.phase(), Phase::Waiting);
        QVERIFY(!gate.captures() && !gate.updates());
        QCOMPARE(gate.timerMs(), backoffMs[0]);
    }

    void probesBackOffAndFindTheSoundAgain()
    {
        Gate gate;
        gate.setConditions(true, true, 0);
        gate.frame(false, true, silenceMs);
        for (int wait : {backoffMs[0], backoffMs[1], backoffMs[2], backoffMs[2]}) {
            QCOMPARE(gate.phase(), Phase::Waiting);
            QCOMPARE(gate.timerMs(), wait);
            gate.timerOver(false, 0);
            QCOMPARE(gate.phase(), Phase::Probing);
            QVERIFY(gate.captures() && !gate.updates());
            QCOMPARE(gate.timerMs(), probeMs);
            gate.timerOver(false, 0);
        }
        gate.timerOver(false, 20000);
        gate.timerOver(true, 20400);
        QCOMPARE(gate.phase(), Phase::Listening);
        // The back-off starts again.
        gate.frame(false, true, 20400 + silenceMs);
        QCOMPARE(gate.timerMs(), backoffMs[0]);
    }

    void aChangeListensAgainAtOnce()
    {
        Gate gate;
        gate.setConditions(true, true, 0);
        gate.frame(false, true, silenceMs);
        gate.soundChanged(5000);
        QCOMPARE(gate.phase(), Phase::Listening);
        gate.frame(false, true, 5000 + silenceMs - 1);
        QCOMPARE(gate.phase(), Phase::Listening);
        gate.frame(false, true, 5000 + silenceMs);
        QCOMPARE(gate.phase(), Phase::Waiting);
        // Pausing or hiding ends the waiting with nothing left running.
        gate.setConditions(true, false, 8000);
        QCOMPARE(gate.phase(), Phase::Off);
        QCOMPARE(gate.timerMs(), -1);
    }
};

QTEST_GUILESS_MAIN(VisualizerCoreTest)

#include "visualizercoretest.moc"
