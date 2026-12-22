/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "memorypolicy.h"

#include <QElapsedTimer>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QVariantMap>

class QAction;
class QSocketNotifier;

// Memory pressure and the memory window (Nightly 3, Block 2 items 3 and 4;
// Canopy Beta 1: the shell only asks, it never closes anything by itself).
//
// - Ctrl+Alt+Esc and Meta+Alt+Esc open the window from anywhere, and so does
//   Meta+Ctrl+Esc, which Plasma 6 binds to "Kill Window" (the xkill-style
//   pointer that picks a window): the window replaces it. The macOS scheme
//   needs no binding of its own: it swaps Left Alt and Left Ctrl in XKB
//   (ADR-0143, ADR-0610), so Command+Option+Esc arrives as Ctrl+Alt+Esc.
// - The session's memory pressure (PSI) wakes the shell only when it is
//   high: the kernel's trigger on /proc/pressure/memory fires an event, and
//   only then a once-a-second poll starts, until the pressure is gone. When
//   the trigger is not allowed, a poll every 5 s stands in.
// - MemoryPolicy decides when memory is really short; the window then opens
//   by itself and the user chooses what to close. A notification stands in
//   when the window does not open. systemd-oomd stays below as the last
//   resort for a frozen machine (ADR-0173).
class MemoryGuard : public QObject
{
    Q_OBJECT
    // Memory is short now: the window says so and lists the heaviest first.
    Q_PROPERTY(bool lowMemory READ lowMemory NOTIFY lowMemoryChanged)

public:
    explicit MemoryGuard(QObject *parent = nullptr);
    ~MemoryGuard() override;

    // Takes the shortcuts above as global shortcuts, after freeing the
    // third from KWin's Kill Window.
    void registerShortcut();

    bool lowMemory() const
    {
        return m_policy.warned();
    }

    // What the application of process PID holds, for the window:
    //   key      the same for every process of one application
    //   bytes    anonymous memory, shared memory and swap of its unit (an
    //            application's own unit under app.slice), or the process's
    //            proportional memory and swap when it has no unit
    //   text     bytes as a size in the user's language
    //   canQuit  false for the shell, KWin and the session's services
    Q_INVOKABLE QVariantMap footprint(int pid) const;
    // footprint() for each of PIDS, read in a pool thread; the result comes
    // as appsReady, [{pid, key, bytes, text, canQuit}] in the order given.
    Q_INVOKABLE void requestApps(const QVariantList &pids);
    // The window is on screen: no notification is needed.
    Q_INVOKABLE void dialogShown();
    // Applications of a test file (FORCEQUIT_FAKE_APPS), empty otherwise.
    Q_INVOKABLE QVariantList fakeApps() const;

    // The cgroup of the user's service manager ("/user.slice/.../user@1000.service")
    // for the first line of /proc/<pid>/cgroup, empty when it is not inside one.
    static QString managerCgroup(const QString &cgroupLine);
    // The unit directly under app.slice in that line ("app-firefox-1.scope"), empty otherwise.
    static QString appUnit(const QString &cgroupLine);
    // Units the shell never closes, by name.
    static bool isProtectedUnit(const QString &unit);
    // The desktop id of an application unit ("app-org.kde.dolphin@1.service"
    // gives "org.kde.dolphin"), for its name and icon.
    static QString desktopId(const QString &unit);
    // Anonymous memory, shared memory and swap of a cgroup directory, in bytes.
    static qint64 unitBytes(const QString &cgroupDir);
    // A sample from the text of a memory.pressure file and of /proc/meminfo.
    static MemorySample parseSample(qint64 nowMs, const QByteArray &pressure, const QByteArray &meminfo);

Q_SIGNALS:
    void forceQuitRequested();
    // Memory is short and nobody was asked yet: open the window without
    // waiting for the user.
    void lowMemoryWarning();
    void lowMemoryChanged();
    void appsReady(const QVariantList &apps);

private:
    void startTrigger();
    void onTrigger();
    void sample();
    void warn();
    void notify(const QString &title, const QString &body, int urgency);
    void schedule(int intervalMs);
    static MemorySample readSample(qint64 nowMs, const QString &managerCgroup);

    MemoryPolicy m_policy;
    QElapsedTimer m_clock;
    QTimer m_poll;
    QSocketNotifier *m_trigger = nullptr;
    int m_triggerFd = -1;
    QString m_manager; // the cgroup directory of user@UID.service
    QAction *m_action = nullptr;
    bool m_lastLow = false;
    bool m_dialogShown = false;
    qint64 m_calmFor = 0; // ms the pressure stayed low while polling
};
