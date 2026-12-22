// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QLoggingCategory>
#include <QObject>
#include <QSet>
#include <QTimer>

#include <atomic>
#include <thread>

Q_DECLARE_LOGGING_CATEGORY(lcShellPerf)

class QQuickWindow;

// Measurements for make perf (ADR-0172), installed only when the
// "shell.perf" logging category is enabled (QT_LOGGING_RULES), so a normal
// session pays nothing for them. Writes to the journal:
//   "main thread blocked N ms"  whenever the main thread could not run its
//                               event loop for longer than kStallLogMs;
//   "input latency press N ms"  from a mouse button or key press reaching
//   "input latency key N ms"    the shell to the first frame that a shell
//                               window synchronised after it and put on
//                               screen. The way from the device through
//                               the compositor and the display's own
//                               delay are not included;
//   "animations started"        when the render loop's animation driver
//   "animations stopped"        starts and stops, the periods in which
//                               frames are animation frames;
//   "main thread stack"         the main thread's call stack when it has
//                               not run its event loop for kWatchdogMs,
//                               once per block, to find what blocks it.
class PerfProbe : public QObject
{
    Q_OBJECT

public:
    static constexpr int kTickMs = 5;
    static constexpr int kStallLogMs = 20;
    // The block that makes the watchdog write the main thread's stack;
    // <id>_PERF_WATCHDOG_MS overrides it, to look into shorter blocks.
    static constexpr int kWatchdogMs = 400;

    // Installs the probe on the application when the category is enabled
    // and returns it, or returns nullptr.
    static PerfProbe *installIfEnabled(QObject *parent);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    enum Stage : int {
        Idle,
        WaitingForSync,
        Synchronised,
    };
    enum Kind : int {
        Press,
        Key,
    };

    explicit PerfProbe(QObject *parent);
    ~PerfProbe() override;
    void watchdog();
    void tick();
    // Follows a window's frames for the input latency measurement.
    void watchWindow(QQuickWindow *window);

    QTimer m_ticker;
    QElapsedTimer m_lastTick;
    QElapsedTimer m_clock;
    QSet<QQuickWindow *> m_watched;
    // Written on the main thread, read on the windows' render threads.
    std::atomic<qint64> m_inputNs{0};
    std::atomic<int> m_kind{Press};
    std::atomic<int> m_stage{Idle};
    // Main thread liveness for the watchdog: the clock's time of the last
    // tick, and whether the current block has been reported.
    std::atomic<qint64> m_tickNs{0};
    std::atomic<bool> m_reported{false};
    std::atomic<bool> m_quit{false};
    int m_watchdogMs = kWatchdogMs;
    std::thread m_watchdog;
};
