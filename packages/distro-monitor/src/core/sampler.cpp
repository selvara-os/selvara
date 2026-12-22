// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "sampler.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QNetworkInterface>
#include <QSet>
#include <QTimer>

#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <cstdlib>

using namespace Qt::StringLiterals;

namespace Monitor
{
namespace
{
// Plain system calls: hundreds of small files are read on every reading.
QByteArray slurp(const QString &path, bool *ok = nullptr)
{
    const int fd = ::open(QFile::encodeName(path).constData(), O_RDONLY | O_CLOEXEC);
    QByteArray data;
    bool good = fd >= 0;
    if (good) {
        char buffer[4096];
        ssize_t got = 0;
        while ((got = ::read(fd, buffer, sizeof buffer)) > 0) {
            data.append(buffer, got);
        }
        good = got == 0;
        ::close(fd);
    }
    if (ok) {
        *ok = good;
    }
    return data;
}

// The numbered folders of /proc, without asking about each of them.
QList<int> processNumbers(const QString &proc)
{
    QList<int> numbers;
    if (DIR *dir = ::opendir(QFile::encodeName(proc).constData())) {
        while (const dirent *entry = ::readdir(dir)) {
            char *end = nullptr;
            const long pid = std::strtol(entry->d_name, &end, 10);
            if (pid > 0 && end && *end == '\0') {
                numbers.append(int(pid));
            }
        }
        ::closedir(dir);
    }
    return numbers;
}

double number(const QString &path, double missing = -1)
{
    bool ok = false;
    const double value = slurp(path).trimmed().toDouble(&ok);
    return ok ? value : missing;
}

double perSecond(quint64 before, quint64 after, qint64 elapsedMs)
{
    return elapsedMs > 0 && after >= before ? double(after - before) * 1000.0 / double(elapsedMs) : 0.0;
}
}

Sampler::Sampler(const QString &procRoot, const QString &sysRoot)
    : m_proc(procRoot)
    , m_sys(sysRoot)
{
}

void Sampler::setActive(bool active)
{
    if (!m_timer) {
        m_timer = new QTimer(this);
        connect(m_timer, &QTimer::timeout, this, &Sampler::tick);
    }
    if (active == m_timer->isActive()) {
        return;
    }
    if (active) {
        // A first reading at once, and a second one soon after so the rates
        // appear without waiting a whole interval.
        m_clock.invalidate();
        tick();
        m_timer->start(m_interval);
        QTimer::singleShot(600, this, [this] {
            if (m_timer->isActive()) {
                tick();
            }
        });
    } else {
        m_timer->stop();
    }
}

void Sampler::setInterval(int ms)
{
    m_interval = ms;
    if (m_timer && m_timer->isActive()) {
        m_timer->start(m_interval);
    }
}

void Sampler::setDetailed(bool detailed)
{
    m_detailed = detailed;
}

void Sampler::tick()
{
    // After a pause the old counters would average the whole pause: start
    // the rates again.
    qint64 elapsed = 0;
    if (m_clock.isValid()) {
        elapsed = m_clock.restart();
    } else {
        m_clock.start();
        m_cpu.clear();
        m_known.clear();
        m_disks.clear();
        m_net.clear();
    }
    QElapsedTimer cost;
    cost.start();
    Snapshot s = read(elapsed);
    s.sampleMs = cost.nsecsElapsed() / 1.0e6;
    Q_EMIT sampled(SnapshotPtr::create(std::move(s)));
}

Snapshot Sampler::read(qint64 elapsedMs)
{
    Snapshot s;
    const QList<CpuTimes> cpu = parseCpuTimes(slurp(m_proc + u"/stat"_s));
    quint64 cpuDelta = 0;
    if (!cpu.isEmpty() && cpu.size() == m_cpu.size()) {
        s.cpu = busyPercent(m_cpu[0], cpu[0]);
        cpuDelta = cpu[0].total - m_cpu[0].total;
        for (int i = 1; i < cpu.size(); ++i) {
            s.cores.append(busyPercent(m_cpu[i], cpu[i]));
        }
    } else {
        s.cores = QList<double>(qMax(0, cpu.size() - 1), 0.0);
    }
    m_cpu = cpu;

    if (m_cpuModel.isEmpty()) {
        for (const QByteArray &line : slurp(m_proc + u"/cpuinfo"_s).split('\n')) {
            if (line.startsWith("model name")) {
                m_cpuModel = QString::fromUtf8(line.mid(line.indexOf(':') + 1).trimmed());
                break;
            }
        }
    }
    s.cpuModel = m_cpuModel;
    const double khz = number(m_sys + u"/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq"_s);
    s.cpuMhz = khz > 0 ? khz / 1000.0 : -1;
    s.uptime = slurp(m_proc + u"/uptime"_s).split(' ').value(0).toDouble();
    s.load = QString::fromLatin1(slurp(m_proc + u"/loadavg"_s).split(' ').mid(0, 3).join(' '));

    const MemInfo memory = parseMemInfo(slurp(m_proc + u"/meminfo"_s));
    s.memoryTotal = memory.total;
    s.memoryAvailable = memory.available;
    s.memoryCached = memory.cached;
    s.swapTotal = memory.swapTotal;
    s.swapUsed = memory.swapTotal - qMin(memory.swapTotal, memory.swapFree);

    readProcesses(s, elapsedMs, cpuDelta);
    readDisks(s, elapsedMs);
    readInterfaces(s, elapsedMs);
    readGpus(s);
    return s;
}

void Sampler::readProcesses(Snapshot &s, qint64 elapsedMs, quint64 cpuDelta)
{
    const QList<int> numbers = processNumbers(m_proc);
    QSet<int> seen;
    s.processes.reserve(numbers.size());
    for (const int pid : numbers) {
        const QString dir = m_proc + u'/' + QString::number(pid);
        const auto cached = m_known.constFind(pid);
        const bool idle = !m_detailed && cached != m_known.constEnd() && cached->core;
        const auto stat = idle ? cached->core : parseStat(slurp(dir + u"/stat"_s));
        if (!stat) {
            continue; // it ended while we were reading
        }
        Known &known = m_known[pid];
        const bool fresh = known.startTicks != stat->startTicks;
        if (fresh) {
            known = Known();
            known.startTicks = stat->startTicks;
        }
        // Kernel threads are children of kthreadd (pid 2).
        const bool coreThread = pid == 2 || stat->ppid == 2;
        if (coreThread) {
            known.core = stat;
        }
        // The command line, owner and group of a process settle soon after
        // it starts; they are read again only while it is young.
        if (known.age < 4) {
            known.arguments = parseCmdline(slurp(dir + u"/cmdline"_s));
            known.cgroup = parseCgroup(slurp(dir + u"/cgroup"_s));
            struct ::stat info;
            if (::stat(QFile::encodeName(dir).constData(), &info) == 0) {
                known.uid = info.st_uid;
            }
        }
        ++known.age;

        Process p;
        p.pid = pid;
        p.ppid = stat->ppid;
        p.uid = known.uid;
        p.startTicks = stat->startTicks;
        p.comm = stat->comm;
        p.arguments = known.arguments;
        p.cgroup = known.cgroup;
        p.state = stat->state;
        p.nice = stat->nice;
        p.threads = stat->threads;
        p.coreThread = coreThread;
        p.cpuTicks = stat->userTicks + stat->systemTicks;
        if (!fresh && cpuDelta > 0 && p.cpuTicks >= known.ticks) {
            p.cpu = qMin(100.0, 100.0 * double(p.cpuTicks - known.ticks) / double(cpuDelta));
        }
        known.ticks = p.cpuTicks;

        // The full account is much dearer to read than the short one: it is
        // read when the short one changed, and now and then besides.
        if (!coreThread) {
            const QByteArray statm = slurp(dir + u"/statm"_s);
            if (fresh || statm != known.statm || ++known.memoryAge >= 5) {
                known.statm = statm;
                known.memory = parseOwnMemory(slurp(dir + u"/status"_s));
                known.memoryAge = 0;
            }
            p.memory = known.memory;
        }

        // Only the owner of a process may read what it reads and writes.
        bool readable = false;
        const QByteArray io = p.coreThread ? QByteArray() : slurp(dir + u"/io"_s, &readable);
        const auto counters = readable ? parseIo(io) : std::nullopt;
        if (counters) {
            p.disk = known.read < 0 ? 0.0
                                    : perSecond(quint64(known.read + known.written), counters->readBytes + counters->writeBytes, elapsedMs);
            known.read = qint64(counters->readBytes);
            known.written = qint64(counters->writeBytes);
            p.readBytes = known.read;
            p.writeBytes = known.written;
        }
        seen.insert(pid);
        // The group of an application also counts its processes that ended.
        if (p.cgroup.contains(u"/app-"_s) && !s.appCpuUsec.contains(p.cgroup)) {
            if (const auto used = parseKeyedValue(slurp(m_sys + u"/fs/cgroup"_s + p.cgroup + u"/cpu.stat"_s), "usage_usec")) {
                s.appCpuUsec.insert(p.cgroup, *used);
            }
        }
        s.processes.append(std::move(p));
    }
    m_known.removeIf([&seen](const auto &it) {
        return !seen.contains(it.key());
    });
}

void Sampler::readDisks(Snapshot &s, qint64 elapsedMs)
{
    const QList<DiskCounters> all = parseDiskStats(slurp(m_proc + u"/diskstats"_s));
    for (const DiskCounters &c : all) {
        const QString block = m_sys + u"/block/"_s + c.name;
        // Whole physical disks only: partitions have no directory here, and
        // virtual ones (zram, loop, mapped) have no device behind them.
        if (!QFileInfo::exists(block + u"/device"_s)) {
            continue;
        }
        Disk d;
        d.name = c.name;
        d.model = QString::fromUtf8(slurp(block + u"/device/model"_s).trimmed());
        d.size = quint64(qMax(0.0, number(block + u"/size"_s, 0))) * 512;
        d.removable = number(block + u"/removable"_s, 0) > 0;
        if (d.size == 0) {
            continue; // an empty card reader or optical drive
        }
        const auto before = m_disks.constFind(c.name);
        if (before != m_disks.constEnd()) {
            d.readRate = perSecond(before->readBytes, c.readBytes, elapsedMs);
            d.writeRate = perSecond(before->writeBytes, c.writeBytes, elapsedMs);
            d.active = qMin(100.0, perSecond(before->busyMs, c.busyMs, elapsedMs) / 10.0);
        }
        m_disks.insert(c.name, c);
        s.disks.append(d);
    }
}

void Sampler::readInterfaces(Snapshot &s, qint64 elapsedMs)
{
    const QList<NetCounters> all = parseNetDev(slurp(m_proc + u"/net/dev"_s));
    for (const NetCounters &c : all) {
        const QString dir = m_sys + u"/class/net/"_s + c.name;
        if (!QFileInfo::exists(dir + u"/device"_s)) {
            continue; // loopback, bridges, tunnels: not a card
        }
        Interface i;
        i.name = c.name;
        i.wireless = QFileInfo::exists(dir + u"/wireless"_s) || QFileInfo::exists(dir + u"/phy80211"_s);
        i.up = slurp(dir + u"/operstate"_s).trimmed() == "up";
        i.received = c.received;
        i.sent = c.sent;
        const double speed = i.up ? number(dir + u"/speed"_s) : -1;
        i.linkMbit = speed > 0 ? int(speed) : -1;
        const auto entries = QNetworkInterface::interfaceFromName(c.name).addressEntries();
        for (const QNetworkAddressEntry &entry : entries) {
            if (!entry.ip().isLinkLocal()) {
                i.addresses.append(entry.ip().toString());
            }
        }
        const auto before = m_net.constFind(c.name);
        if (before != m_net.constEnd()) {
            i.receiveRate = perSecond(before->received, c.received, elapsedMs);
            i.sendRate = perSecond(before->sent, c.sent, elapsedMs);
        }
        m_net.insert(c.name, c);
        s.interfaces.append(i);
    }
}

void Sampler::readGpus(Snapshot &s)
{
    const QDir drm(m_sys + u"/class/drm"_s);
    for (const QString &card : drm.entryList({u"card*"_s}, QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
        if (card.contains(u'-')) {
            continue; // a connector of a card
        }
        const QString device = drm.filePath(card) + u"/device"_s;
        Gpu g;
        g.card = card;
        g.vendor = QString::fromLatin1(slurp(device + u"/vendor"_s).trimmed());
        if (g.vendor.isEmpty()) {
            continue;
        }
        // amdgpu publishes these; other drivers leave them unreadable here.
        g.busy = number(device + u"/gpu_busy_percent"_s);
        g.memoryUsed = number(device + u"/mem_info_vram_used"_s);
        g.memoryTotal = number(device + u"/mem_info_vram_total"_s);
        const QDir hwmon(device + u"/hwmon"_s);
        for (const QString &monitor : hwmon.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
            const double milli = number(hwmon.filePath(monitor) + u"/temp1_input"_s);
            if (milli > 0) {
                g.temperature = milli / 1000.0;
            }
        }
        s.gpus.append(g);
    }
}
}
