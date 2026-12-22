// SPDX-License-Identifier: GPL-3.0-or-later
#include "perfprobe.h"

#include <QAbstractAnimation>
#include <QCoreApplication>
#include <QEvent>
#include <QKeyEvent>
#include <QQuickWindow>

#include <private/qsgrenderloop_p.h>

#include <chrono>
#include <csignal>
#include <execinfo.h>
#include <pthread.h>
#include <unistd.h>

namespace
{
// The main thread, for the watchdog's signal.
pthread_t s_mainThread;

// Runs on the main thread, interrupted where it is blocked: writes its
// call stack to standard error (the journal). Only async-signal-safe
// calls.
void dumpStack(int)
{
    static const char header[] = "shell.perf: main thread stack:\n";
    [[maybe_unused]] const ssize_t written = write(STDERR_FILENO, header, sizeof(header) - 1);
    void *frames[64];
    const int count = backtrace(frames, 64);
    backtrace_symbols_fd(frames, count, STDERR_FILENO);
}
}

Q_LOGGING_CATEGORY(lcShellPerf, "shell.perf", QtWarningMsg)

PerfProbe *PerfProbe::installIfEnabled(QObject *parent)
{
    if (!lcShellPerf().isDebugEnabled()) {
        return nullptr;
    }
    return new PerfProbe(parent);
}

PerfProbe::PerfProbe(QObject *parent)
    : QObject(parent)
{
    m_clock.start();
    m_lastTick.start();
    m_ticker.setTimerType(Qt::PreciseTimer);
    m_ticker.setInterval(kTickMs);
    connect(&m_ticker, &QTimer::timeout, this, &PerfProbe::tick);
    m_ticker.start();
    QCoreApplication::instance()->installEventFilter(this);
    // The render loop's animation driver runs while any animation of the
    // shell runs (Qt Quick animations and the springs' clock); frames
    // outside these periods (a blinking text cursor, a clock) are not
    // animations and do not count for the frame pacing.
    if (QAnimationDriver *driver = QSGRenderLoop::instance()->animationDriver()) {
        connect(driver, &QAnimationDriver::started, this, [] {
            qCDebug(lcShellPerf, "animations started");
        });
        connect(driver, &QAnimationDriver::stopped, this, [] {
            qCDebug(lcShellPerf, "animations stopped");
        });
    }
    // A watchdog thread: when the main thread has not ticked for
    // kWatchdogMs, it interrupts it once to write where it is.
    s_mainThread = pthread_self();
    // Resolve backtrace()'s unwinder now, not first inside the handler.
    void *warm[1];
    backtrace(warm, 1);
    struct sigaction action = {};
    action.sa_handler = dumpStack;
    sigemptyset(&action.sa_mask);
    action.sa_flags = SA_RESTART;
    sigaction(SIGRTMIN + 7, &action, nullptr);
    bool set = false;
    const int watchdogMs = qEnvironmentVariableIntValue("@DISTRO_ID@_PERF_WATCHDOG_MS", &set);
    if (set && watchdogMs > 0) {
        m_watchdogMs = watchdogMs;
    }
    m_tickNs.store(m_clock.nsecsElapsed());
    m_watchdog = std::thread([this] {
        watchdog();
    });
    qCDebug(lcShellPerf, "probe installed");
}

PerfProbe::~PerfProbe()
{
    m_quit.store(true);
    if (m_watchdog.joinable()) {
        m_watchdog.join();
    }
}

void PerfProbe::watchdog()
{
    while (!m_quit.load()) {
        std::this_thread::sleep_for(std::chrono::milliseconds(std::min(50, m_watchdogMs / 4 + 1)));
        const qint64 blockedMs = (m_clock.nsecsElapsed() - m_tickNs.load()) / 1000000;
        if (blockedMs > m_watchdogMs && !m_reported.exchange(true)) {
            pthread_kill(s_mainThread, SIGRTMIN + 7);
        }
    }
}

void PerfProbe::tick()
{
    m_tickNs.store(m_clock.nsecsElapsed());
    m_reported.store(false);
    // The timer fires every kTickMs while the main thread is free; a longer
    // gap is time the main thread spent on something else.
    const qint64 blocked = m_lastTick.restart() - kTickMs;
    if (blocked > kStallLogMs) {
        qCDebug(lcShellPerf, "main thread blocked %lld ms", static_cast<long long>(blocked));
    }
}

void PerfProbe::watchWindow(QQuickWindow *window)
{
    m_watched.insert(window);
    connect(window, &QObject::destroyed, this, [this, window] {
        m_watched.remove(window);
    });
    // Both signals come from the window's render thread.
    connect(
        window,
        &QQuickWindow::afterSynchronizing,
        this,
        [this] {
            int expected = WaitingForSync;
            m_stage.compare_exchange_strong(expected, Synchronised);
        },
        Qt::DirectConnection);
    connect(
        window,
        &QQuickWindow::frameSwapped,
        this,
        [this] {
            int expected = Synchronised;
            if (!m_stage.compare_exchange_strong(expected, Idle)) {
                return;
            }
            const double ms = (m_clock.nsecsElapsed() - m_inputNs.load()) / 1e6;
            qCDebug(lcShellPerf, "input latency %s %.1f ms", m_kind.load() == Key ? "key" : "press", ms);
        },
        Qt::DirectConnection);
}

bool PerfProbe::eventFilter(QObject *watched, QEvent *event)
{
    const QEvent::Type type = event->type();
    // Shell windows are created at start and later (popups loaded on
    // demand): each is followed from its first exposure.
    if (type == QEvent::Expose) {
        if (auto window = qobject_cast<QQuickWindow *>(watched); window && !m_watched.contains(window)) {
            watchWindow(window);
        }
        return false;
    }
    if ((type == QEvent::MouseButtonPress || type == QEvent::KeyPress) && qobject_cast<QQuickWindow *>(watched)) {
        if (type == QEvent::KeyPress && static_cast<QKeyEvent *>(event)->isAutoRepeat()) {
            return false;
        }
        // A new input replaces one still waiting for its frame.
        m_inputNs.store(m_clock.nsecsElapsed());
        m_kind.store(type == QEvent::KeyPress ? Key : Press);
        m_stage.store(WaitingForSync);
    }
    return false;
}
