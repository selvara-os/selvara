/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "memoryguard.h"

#include <KConfigGroup>
#include <KGlobalAccel>
#include <KLocalizedString>
#include <KService>
#include <KSharedConfig>

#include <QAction>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QThreadPool>
#include <QFile>
#include <QKeySequence>
#include <QLocale>
#include <QRegularExpression>
#include <QSocketNotifier>

#include <algorithm>

#include <fcntl.h>
#include <unistd.h>

using namespace Qt::StringLiterals;

namespace
{
const QString notifications = u"org.freedesktop.Notifications"_s;
const QString notificationsPath = u"/org/freedesktop/Notifications"_s;
const QString cgroupRoot = u"/sys/fs/cgroup"_s;
// The fallback notification when the window did not open (nobody shows it
// was drawn within this time).
constexpr int fallbackNoticeMs = 4000;
// Polling while the pressure is high, and when the kernel's trigger cannot
// be used.
constexpr int busyIntervalMs = 1000;
constexpr int fallbackIntervalMs = 5000;
constexpr qint64 calmBeforeSleepMs = 10000;

QByteArray readFile(const QString &path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

// "full avg10=1.23 ..." -> 1.23; -1 when the line is not there.
double pressureAvg10(const QByteArray &text, const QByteArray &kind)
{
    QByteArray prefix = kind;
    prefix += ' ';
    for (const QByteArray &line : text.split('\n')) {
        if (!line.startsWith(prefix)) {
            continue;
        }
        const int at = line.indexOf("avg10=");
        if (at < 0) {
            return -1;
        }
        return line.mid(at + 6, line.indexOf(' ', at) - at - 6).toDouble();
    }
    return -1;
}

// A key of a "name value" file such as memory.stat or /proc/meminfo, in bytes
// (meminfo is in kB: SCALE).
qint64 keyValue(const QByteArray &text, const QByteArray &key, qint64 scale = 1)
{
    for (const QByteArray &line : text.split('\n')) {
        if (line.startsWith(key)) {
            const QList<QByteArray> parts = line.simplified().split(' ');
            if (parts.size() >= 2) {
                return parts.at(1).toLongLong() * scale;
            }
        }
    }
    return 0;
}

// What a cgroup directory holds that only a closed application gives back:
// anonymous and shared memory, and what went to swap (zram counts: it
// is memory too).
qint64 cgroupBytes(const QString &dir)
{
    const QByteArray stat = readFile(dir + u"/memory.stat"_s);
    if (stat.isEmpty()) {
        return 0;
    }
    return keyValue(stat, "anon ") + keyValue(stat, "shmem ") + readFile(dir + u"/memory.swap.current"_s).trimmed().toLongLong();
}

// The line of /proc/PID/cgroup for cgroup v2: "0::/path".
QString cgroupLine(int pid)
{
    const QByteArray text = readFile(u"/proc/%1/cgroup"_s.arg(pid));
    for (const QByteArray &line : text.split('\n')) {
        if (line.startsWith("0::")) {
            return QString::fromUtf8(line);
        }
    }
    return {};
}

// The desktop id in the name of an application unit:
// app-org.kde.dolphin@1234.service, app-flatpak-org.mozilla.firefox-5678.scope.
QString desktopIdOf(QString unit)
{
    unit.replace(u"\\x2d"_s, u"-"_s);
    static const QRegularExpression pattern(u"^app-(?:flatpak-)?(.+?)(?:@[^@]*|-[0-9]+)?\\.(?:service|scope)$"_s);
    const auto match = pattern.match(unit);
    return match.hasMatch() ? match.captured(1) : unit;
}

QString sizeText(qint64 bytes)
{
    return QLocale().formattedDataSize(bytes, 1, QLocale::DataSizeSIFormat);
}
}

MemoryGuard::MemoryGuard(QObject *parent)
    : QObject(parent)
{
    m_clock.start();
    m_manager = managerCgroup(cgroupLine(int(getpid())));
    m_poll.setTimerType(Qt::CoarseTimer);
    connect(&m_poll, &QTimer::timeout, this, &MemoryGuard::sample);
    // Not at the very start: the session is still being built.
    QTimer::singleShot(10000, this, &MemoryGuard::startTrigger);
}

MemoryGuard::~MemoryGuard()
{
    if (m_triggerFd >= 0) {
        ::close(m_triggerFd);
    }
}

QString MemoryGuard::managerCgroup(const QString &line)
{
    QString path = line;
    if (path.startsWith(u"0::"_s)) {
        path.remove(0, 3);
    }
    const QStringList parts = path.split(u'/', Qt::SkipEmptyParts);
    for (qsizetype i = 0; i < parts.size(); ++i) {
        if (parts.at(i).startsWith(u"user@"_s) && parts.at(i).endsWith(u".service"_s)) {
            return u"/"_s + parts.mid(0, i + 1).join(u'/');
        }
    }
    return {};
}

QString MemoryGuard::appUnit(const QString &line)
{
    const QStringList parts = line.split(u'/', Qt::SkipEmptyParts);
    for (qsizetype i = 0; i + 1 < parts.size(); ++i) {
        if (parts.at(i) == u"app.slice"_s) {
            return parts.at(i + 1);
        }
    }
    return {};
}

bool MemoryGuard::isProtectedUnit(const QString &unit)
{
    // The desktop and its plumbing. Application units are named
    // app-<desktop id>...; these desktop ids are never closed by the shell.
    static const QStringList protectedIds = {
        u"@DISTRO_ID@-shell"_s, u"org.kde.kwin"_s, u"org.kde.plasmashell"_s, u"org.kde.kded"_s, u"org.kde.ksmserver"_s,
        u"org.kde.kglobalacceld"_s, u"org.kde.polkit"_s, u"org.freedesktop.impl.portal"_s, u"org.freedesktop.portal"_s,
        u"xdg-"_s, u"pipewire"_s, u"wireplumber"_s, u"filter-chain"_s, u"at-spi"_s, u"dbus"_s, u"dconf"_s, u"polkit"_s,
        u"plasma-"_s, u"kwin"_s, u"kded"_s, u"ksmserver"_s, u"ssh-agent"_s, u"gpg-agent"_s, u"mpris-proxy"_s, u"obex"_s,
        u"@DISTRO_ID@-crashreport"_s, u"gvfs"_s,
    };
    const QString id = desktopIdOf(unit);
    return std::any_of(protectedIds.cbegin(), protectedIds.cend(), [&id](const QString &prefix) {
        return id.startsWith(prefix);
    });
}

QVariantMap MemoryGuard::footprint(int pid) const
{
    QVariantMap result{{u"key"_s, u"pid:%1"_s.arg(pid)}, {u"bytes"_s, qint64(0)}, {u"text"_s, QString()}, {u"canQuit"_s, false}};
    if (pid <= 1 || pid == int(getpid())) {
        return result;
    }
    const QString line = cgroupLine(pid);
    if (line.isEmpty()) {
        return result;
    }
    const QString unit = appUnit(line);
    const QString manager = managerCgroup(line);
    qint64 bytes = 0;
    bool canQuit = false;
    if (!unit.isEmpty() && !manager.isEmpty()) {
        bytes = cgroupBytes(cgroupRoot + manager + u"/app.slice/"_s + unit);
        canQuit = !isProtectedUnit(unit);
        result.insert(u"key"_s, unit);
    } else {
        // No unit of its own: the process alone, and only when it is not a
        // part of the session (session.slice, background.slice, a login).
        const QByteArray rollup = readFile(u"/proc/%1/smaps_rollup"_s.arg(pid));
        bytes = keyValue(rollup, "Pss_Anon:", 1024) + keyValue(rollup, "Pss_Shmem:", 1024) + keyValue(rollup, "SwapPss:", 1024);
        canQuit = !rollup.isEmpty() && !line.contains(u"/session.slice/"_s) && !line.contains(u"/background.slice/"_s) && !line.contains(u"/system.slice/"_s);
    }
    result.insert(u"bytes"_s, bytes);
    result.insert(u"text"_s, bytes > 0 ? sizeText(bytes) : QString());
    result.insert(u"canQuit"_s, canQuit);
    return result;
}

// Ctrl+Alt+Esc, Meta+Alt+Esc, and Meta+Ctrl+Esc, which Plasma 6 gives to "Kill Window"
// (KWin's xkill-style pointer, checked in kglobalshortcutsrc of the 2.2.1
// system): the Force Quit window replaces it. The Kill Window binding is
// cleared once, so a user who sets it again keeps the choice; the action
// itself stays in Settings > Shortcuts.
void MemoryGuard::registerShortcut()
{
    KConfigGroup group(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"Input"_s);
    if (!group.readEntry("ForceQuitDefaultApplied", false)) {
        QDBusMessage call = QDBusMessage::createMethodCall(u"org.kde.kglobalaccel"_s, u"/kglobalaccel"_s, u"org.kde.KGlobalAccel"_s, u"setForeignShortcut"_s);
        call << QStringList{u"kwin"_s, u"Kill Window"_s, u"KWin"_s, u"Kill Window"_s} << QVariant::fromValue(QList<int>{});
        // Blocking: the key must be free before it is taken below.
        const QDBusMessage reply = QDBusConnection::sessionBus().call(call, QDBus::Block, 3000);
        if (reply.type() != QDBusMessage::ErrorMessage) {
            group.writeEntry("ForceQuitDefaultApplied", true);
            group.sync();
        }
    }
    m_action = new QAction(this);
    m_action->setObjectName(u"force-quit-window"_s);
    m_action->setText(i18nc("@action global shortcut", "Show the applications using the most memory"));
    const QList<QKeySequence> keys = {QKeySequence(Qt::CTRL | Qt::ALT | Qt::Key_Escape), QKeySequence(Qt::META | Qt::CTRL | Qt::Key_Escape), QKeySequence(Qt::META | Qt::ALT | Qt::Key_Escape)};
    KGlobalAccel::self()->setDefaultShortcut(m_action, keys, KGlobalAccel::NoAutoloading);
    // The user's own choice in Settings > Keyboard wins over the default.
    KGlobalAccel::self()->setShortcut(m_action, keys);
    connect(m_action, &QAction::triggered, this, &MemoryGuard::forceQuitRequested);
}

// The kernel wakes the shell when the memory stall is high (psi.rst: a
// trigger is a threshold of stall time in a window; poll() reports it as
// POLLPRI). Unprivileged writers may use windows of whole multiples of 2 s.
void MemoryGuard::startTrigger()
{
    m_triggerFd = ::open("/proc/pressure/memory", O_RDWR | O_NONBLOCK | O_CLOEXEC);
    // "some 250 ms in 2 s": about an eighth of the time. It only starts the
    // faster look; the policy decides on the session's own figures.
    static const char trigger[] = "some 250000 2000000";
    if (m_triggerFd >= 0 && ::write(m_triggerFd, trigger, sizeof(trigger)) == ssize_t(sizeof(trigger))) {
        qInfo("memory guard: PSI trigger on, manager cgroup %s", qPrintable(m_manager));
        m_trigger = new QSocketNotifier(m_triggerFd, QSocketNotifier::Exception, this);
        connect(m_trigger, &QSocketNotifier::activated, this, &MemoryGuard::onTrigger);
        return;
    }
    if (m_triggerFd >= 0) {
        ::close(m_triggerFd);
        m_triggerFd = -1;
    }
    // Not allowed: look every 5 s, one small read.
    qInfo("memory guard: PSI trigger refused, polling every 5 s, manager cgroup %s", qPrintable(m_manager));
    schedule(fallbackIntervalMs);
}

void MemoryGuard::onTrigger()
{
    qInfo("memory guard: PSI trigger fired");
    // The event stays set until the stall window has passed; looking now
    // and every second while the pressure is high is enough.
    sample();
    schedule(busyIntervalMs);
}

void MemoryGuard::schedule(int intervalMs)
{
    m_poll.start(intervalMs);
}

MemorySample MemoryGuard::parseSample(qint64 nowMs, const QByteArray &pressure, const QByteArray &meminfo)
{
    MemorySample sample;
    sample.timeMs = nowMs;
    sample.someAvg10 = std::max(0.0, pressureAvg10(pressure, "some"));
    sample.fullAvg10 = std::max(0.0, pressureAvg10(pressure, "full"));
    const qint64 total = keyValue(meminfo, "MemTotal:", 1024);
    const qint64 swapTotal = keyValue(meminfo, "SwapTotal:", 1024);
    if (total > 0) {
        sample.available = double(keyValue(meminfo, "MemAvailable:", 1024)) / double(total);
    }
    if (swapTotal > 0) {
        sample.swapUsed = double(swapTotal - keyValue(meminfo, "SwapFree:", 1024)) / double(swapTotal);
    }
    return sample;
}

MemorySample MemoryGuard::readSample(qint64 nowMs, const QString &manager)
{
    QByteArray pressure;
    if (!manager.isEmpty()) {
        pressure = readFile(cgroupRoot + manager + u"/memory.pressure"_s);
    }
    if (pressure.isEmpty()) {
        pressure = readFile(u"/proc/pressure/memory"_s);
    }
    return parseSample(nowMs, pressure, readFile(u"/proc/meminfo"_s));
}

void MemoryGuard::sample()
{
    const MemorySample now = readSample(m_clock.elapsed(), m_manager);
    const MemoryPolicy::Action action = m_policy.update(now);
    if (now.fullAvg10 >= 5 || now.someAvg10 >= 20 || now.available < 0.2 || action != MemoryPolicy::Action::None) {
        qInfo("memory guard: full avg10 %.1f, available %.0f%%, swap used %.0f%%, action %d", now.fullAvg10, now.available * 100, now.swapUsed * 100, int(action));
    }
    if (m_lastLow != m_policy.warned()) {
        m_lastLow = m_policy.warned();
        Q_EMIT lowMemoryChanged();
    }
    if (action == MemoryPolicy::Action::Warn) {
        warn();
    }
    // With the kernel's trigger the poll sleeps again once the pressure has
    // been gone for a while: an idle desktop wakes for nothing here.
    if (m_trigger) {
        if (m_policy.idle(now)) {
            m_calmFor += m_poll.interval();
            if (m_calmFor >= calmBeforeSleepMs) {
                m_poll.stop();
                m_calmFor = 0;
            }
        } else {
            m_calmFor = 0;
        }
    } else {
        m_poll.setInterval(m_policy.warned() || now.fullAvg10 >= 10 ? busyIntervalMs : fallbackIntervalMs);
    }
}

// As on a Mac when memory runs out, the window "Your computer is running out
// of memory" opens by itself, with the applications and what each uses. The
// shell never closes anything on its own: the user chooses. When the window
// does not come up within a few seconds (the shell is stuck, or QML failed
// to load it), a notification says the same and gives the shortcut.
void MemoryGuard::warn()
{
    qInfo("memory guard: low on memory, opening the memory window");
    m_dialogShown = false;
    Q_EMIT lowMemoryWarning();
    QPointer<MemoryGuard> self(this);
    QTimer::singleShot(fallbackNoticeMs, this, [self] {
        if (!self || self->m_dialogShown) {
            return;
        }
        qWarning("memory guard: the memory window did not open, notifying instead");
        self->notify(i18nc("@title notification", "Your computer is running out of memory"),
                     i18nc("@info notification", "Close an application you do not need to keep things running smoothly. Press Meta+Alt+Esc to see which applications use the most."),
                     2);
    });
}

void MemoryGuard::dialogShown()
{
    m_dialogShown = true;
}

QString MemoryGuard::desktopId(const QString &unit)
{
    return desktopIdOf(unit);
}

qint64 MemoryGuard::unitBytes(const QString &cgroupDir)
{
    return cgroupBytes(cgroupDir);
}

// The memory of each process's application, in a pool thread: reading the
// control files of a cgroup can wait on the very memory that is short, and
// the shell's main thread never waits on files (ADR-0172).
void MemoryGuard::requestApps(const QVariantList &pids)
{
    QList<int> list;
    for (const QVariant &pid : pids) {
        list.append(pid.toInt());
    }
    QPointer<MemoryGuard> self(this);
    QThreadPool::globalInstance()->start([self, list] {
        QVariantList result;
        if (self) {
            for (int pid : list) {
                QVariantMap info = self->footprint(pid);
                info.insert(u"pid"_s, pid);
                result.append(info);
            }
        }
        if (self) {
            QMetaObject::invokeMethod(self, [self, result] {
                if (self) {
                    Q_EMIT self->appsReady(result);
                }
            }, Qt::QueuedConnection);
        }
    });
}

// A test hook: FORCEQUIT_FAKE_APPS names a JSON file with [{name, icon, bytes,
// unresponsive}] shown instead of the real windows, for pictures of the
// window with data that no real session has.
QVariantList MemoryGuard::fakeApps() const
{
    const QByteArray path = qgetenv("FORCEQUIT_FAKE_APPS");
    if (path.isEmpty()) {
        return {};
    }
    QVariantList list;
    const QJsonArray array = QJsonDocument::fromJson(readFile(QString::fromLocal8Bit(path))).array();
    int n = 0;
    for (const QJsonValue &value : array) {
        const QJsonObject o = value.toObject();
        const qint64 bytes = o.value(u"bytes"_s).toDouble();
        list.append(QVariantMap{{u"key"_s, u"fake-%1"_s.arg(n++)}, {u"name"_s, o.value(u"name"_s).toString()}, {u"icon"_s, o.value(u"icon"_s).toString()},
                                {u"pid"_s, 0}, {u"bytes"_s, bytes}, {u"text"_s, sizeText(bytes)}, {u"unresponsive"_s, o.value(u"unresponsive"_s).toBool()}});
    }
    return list;
}

void MemoryGuard::notify(const QString &title, const QString &body, int urgency)
{
    auto message = QDBusMessage::createMethodCall(notifications, notificationsPath, notifications, u"Notify"_s);
    message.setArguments({
        i18nc("@title the part of the system that sends the notification", "Memory"),
        uint(0),
        u"dialog-warning"_s,
        title,
        body,
        QStringList{},
        QVariantMap{{u"urgency"_s, QVariant::fromValue(uchar(urgency))}, {u"category"_s, u"device"_s}},
        -1,
    });
    // Asynchronous: the notification server is this process.
    QDBusConnection::sessionBus().asyncCall(message);
}
