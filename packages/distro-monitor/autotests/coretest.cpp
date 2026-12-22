// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "core/autostart.h"
#include "core/grouping.h"
#include "core/procparse.h"
#include "core/sampler.h"

#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;
using namespace Monitor;

static void write(const QString &path, const QByteArray &data)
{
    QVERIFY(QDir().mkpath(path.left(path.lastIndexOf(u'/'))));
    QFile file(path);
    QVERIFY(file.open(QIODevice::WriteOnly));
    file.write(data);
}

static QByteArray statLine(int pid, const char *comm, int ppid, int ticks)
{
    return QByteArray::number(pid) + " (" + comm + ") S " + QByteArray::number(ppid) + " 1 1 0 -1 0 0 0 0 0 " + QByteArray::number(ticks)
        + " 0 0 0 20 0 3 0 500 1000 10 0\n";
}

class CoreTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void statWithOddName()
    {
        const auto s = parseStat(statLine(42, "a ) (b", 7, 90));
        QVERIFY(s.has_value());
        QCOMPARE(s->pid, 42);
        QCOMPARE(s->comm, u"a ) (b"_s);
        QCOMPARE(s->ppid, 7);
        QCOMPARE(s->userTicks, 90u);
        QCOMPARE(s->threads, 3);
        QCOMPARE(s->startTicks, 500u);
        QVERIFY(!parseStat("garbage").has_value());
        QVERIFY(!parseStat("1 (x) S 0").has_value());
    }

    void counters()
    {
        const auto cpu = parseCpuTimes("cpu  10 0 10 70 10 0 0 0 0 0\ncpu0 10 0 10 70 10 0 0 0 0 0\nintr 1\n");
        QCOMPARE(cpu.size(), 2);
        QCOMPARE(cpu[0].total, 100u);
        QCOMPARE(cpu[0].busy, 20u);
        QCOMPARE(busyPercent({20, 100}, {70, 200}), 50.0);
        QCOMPARE(busyPercent({20, 100}, {20, 100}), 0.0);
        const auto memory = parseMemInfo("MemTotal: 100 kB\nMemFree: 10 kB\nMemAvailable: 40 kB\nBuffers: 1 kB\nCached: 20 kB\nSwapTotal: 8 kB\nSwapFree: 6 kB\n");
        QCOMPARE(memory.total, 102400u);
        QCOMPARE(memory.available, 40960u);
        QCOMPARE(memory.cached, 21504u);
        const auto io = parseIo("rchar: 9\nread_bytes: 5\nwrite_bytes: 6\ncancelled_write_bytes: 0\n");
        QVERIFY(io);
        QCOMPARE(io->writeBytes, 6u);
        QVERIFY(!parseIo("").has_value());
        const auto disk = parseDiskStats(" 8 0 sda 1 0 2 0 1 0 4 0 0 33 0\n");
        QCOMPARE(disk.size(), 1);
        QCOMPARE(disk[0].readBytes, 1024u);
        QCOMPARE(disk[0].writeBytes, 2048u);
        QCOMPARE(disk[0].busyMs, 33u);
        const auto net = parseNetDev("h\nh\n  eth0: 100 1 0 0 0 0 0 0 200 1 0 0 0 0 0 0\n");
        QCOMPARE(net.size(), 1);
        QCOMPARE(net[0].sent, 200u);
        QCOMPARE(parseCgroup("0::/user.slice/x.scope\n"), u"/user.slice/x.scope"_s);
        QCOMPARE(parseCmdline(QByteArray("a\0-b\0", 5)), (QStringList{u"a"_s, u"-b"_s}));
    }

    void unitNames()
    {
        QCOMPARE(appOfCgroup(u"/u/app.slice/app-org.kde.dolphin@128d.service"_s).id, u"org.kde.dolphin"_s);
        QCOMPARE(appOfCgroup(u"/u/app.slice/app-flatpak-org.mozilla.firefox-2546.scope"_s).id, u"org.mozilla.firefox"_s);
        QCOMPARE(appOfCgroup(u"/u/app.slice/app-selvara\\x2dsettings@59b5.service"_s).id, u"selvara-settings"_s);
        QCOMPARE(appOfCgroup(u"/u/app-discord-4223.scope/child"_s).id, u"discord"_s);
        QVERIFY(appOfCgroup(u"/u/app-agent@autostart.service"_s).autostart);
        QVERIFY(appOfCgroup(u"/system.slice/cron.service"_s).id.isEmpty());
    }

    void grouping()
    {
        auto process = [](int pid, const QString &program, const QString &unit, uint uid = 1000) {
            Process p;
            p.pid = pid;
            p.uid = uid;
            p.comm = program;
            p.arguments = {u"/usr/bin/"_s + program};
            p.cgroup = unit;
            p.cpu = 1;
            p.memory = 10;
            return p;
        };
        Snapshot s;
        s.processes = {process(10, u"browser"_s, u"/app-web@1.service"_s), process(11, u"helper"_s, u"/app-web@1.service"_s),
                       process(12, u"tray"_s, u"/app-tray@autostart.service"_s), process(13, u"@DISTRO_ID@-shell"_s, u"/s.service"_s),
                       process(14, u"cron"_s, u"/system.slice/cron.service"_s, 0)};
        s.processes[0].disk = 5;
        Process thread;
        thread.pid = 3;
        thread.coreThread = true;
        s.processes.append(thread);
        const AppCatalog catalog{{u"web"_s, {u"Web"_s, u"web"_s, false}}, {u"tray"_s, {u"Tray"_s, u"t"_s, false}}};
        const auto groups = groupProcesses(s, catalog, 1000);
        QCOMPARE(groups.size(), 4);
        QVERIFY(groups[0].isApp);
        QCOMPARE(groups[0].members.size(), 2);
        QCOMPARE(groups[0].memory, 20u);
        QCOMPARE(groups[0].disk, 5.0);
        QCOMPARE(groups[0].risk, Risk::None);
        QVERIFY(!groups[1].isApp);
        QCOMPARE(groups[1].disk, -1.0);
        QCOMPARE(groups[2].risk, Risk::Desktop);
        QCOMPARE(groups[3].risk, Risk::System);
        QCOMPARE(riskOf(process(20, u"kwin_wayland"_s, {}), 1000), Risk::Session);
        QCOMPARE(riskOf(process(1, u"init"_s, {}, 0), 1000), Risk::Session);
    }

    void samplerReadsATree()
    {
        QTemporaryDir root;
        const QString proc = root.filePath(u"proc"_s);
        write(proc + u"/stat"_s, "cpu 0 0 0 100\ncpu0 0 0 0 100\n");
        write(proc + u"/50/stat"_s, statLine(50, "job", 1, 10));
        write(proc + u"/50/cmdline"_s, QByteArray("/bin/job\0", 9));
        write(proc + u"/50/status"_s, "Name:\tjob\nVmSwap:\t  4 kB\nRssAnon:\t 20 kB\nRssFile:\t 90 kB\n");
        write(proc + u"/50/io"_s, "read_bytes: 0\nwrite_bytes: 0\n");
        Sampler sampler(proc, root.filePath(u"sys"_s));
        sampler.read(0);
        write(proc + u"/stat"_s, "cpu 50 0 0 150\ncpu0 50 0 0 150\n");
        write(proc + u"/50/stat"_s, statLine(50, "job", 1, 35));
        write(proc + u"/50/io"_s, "read_bytes: 1000\nwrite_bytes: 1000\n");
        const Snapshot s = sampler.read(1000);
        QCOMPARE(s.cpu, 50.0);
        QCOMPARE(s.processes.size(), 1);
        QCOMPARE(s.processes[0].cpu, 25.0);
        QCOMPARE(s.processes[0].memory, quint64(24 * 1024));
        QCOMPARE(s.processes[0].disk, 2000.0);
        QCOMPARE(s.processes[0].program(), u"job"_s);
    }

    void startupEntries()
    {
        QTemporaryDir root;
        const QString user = root.filePath(u"user"_s);
        const QString system = root.filePath(u"system"_s);
        write(system + u"/a.desktop"_s, "[Desktop Entry]\nName=Alpha\nName[it]=Alfa\n");
        write(system + u"/b.desktop"_s, "[Desktop Entry]\nName=Part\nNoDisplay=true\n");
        write(system + u"/c.desktop"_s, "[Desktop Entry]\nName=Other\nOnlyShowIn=GNOME;\n");
        auto entries = readStartupEntries({user, system}, u"KDE"_s, u"it_IT"_s);
        QCOMPARE(entries.size(), 1);
        QCOMPARE(entries[0].name, u"Alfa"_s);
        QVERIFY(entries[0].enabled);
        QVERIFY(setStartupEnabled(entries[0], user, false));
        entries = readStartupEntries({user, system}, u"KDE"_s, u"en_US"_s);
        QVERIFY(!entries[0].enabled);
        QVERIFY(!entries[0].own);
        QVERIFY(setStartupEnabled(entries[0], user, true));
        QVERIFY(readStartupEntries({user, system}, u"KDE"_s, u"en_US"_s)[0].enabled);
    }
};

QTEST_GUILESS_MAIN(CoreTest)
#include "coretest.moc"
