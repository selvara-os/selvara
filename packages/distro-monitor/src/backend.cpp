// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "backend.h"

#include <KApplicationTrader>
#include <KConfig>
#include <KConfigGroup>
#include <KFormat>
#include <KIO/CommandLauncherJob>
#include <KIO/OpenUrlJob>
#include <KLocalizedString>
#include <KService>
#include <KSharedConfig>
#include <KSycoca>

#include <ksysguard/processcore/process_controller.h>

#include <QClipboard>
#include <QCollator>
#include <QDir>
#include <QExposeEvent>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QLocale>
#include <QStandardPaths>
#include <QRegularExpression>
#include <QUrl>
#include <QWindow>

#include <pwd.h>
#include <signal.h>
#include <unistd.h>

using namespace Qt::StringLiterals;

namespace Monitor
{
namespace
{
constexpr int seriesLength = 60;

QString bytes(double value)
{
    return KFormat().formatByteSize(value, value < 1048576 ? 0 : 1, KFormat::JEDECBinaryDialect);
}

QString rate(double value)
{
    return i18nc("@item an amount of data per second", "%1/s", bytes(value));
}

QString percent(double value, int decimals = 1)
{
    // Nothing is 0, not 0.0.
    return i18nc("@item a percentage", "%1%", QLocale().toString(value, 'f', value < 0.05 ? 0 : decimals));
}

QString unavailable()
{
    return i18nc("@item a value that cannot be measured", "Not available");
}

QString none()
{
    return u"—"_s;
}

// "Intel(R) Core(TM) i7-10700F CPU @ 2.90GHz" is "Intel Core i7-10700F".
QString processorName(QString model)
{
    static const QRegularExpression marks(u"\\((R|TM|tm)\\)"_s);
    static const QRegularExpression tail(u"\\s+(CPU\\s*)?@.*$|\\s+\\d+-Core Processor.*$|\\s+(CPU|Processor)$"_s);
    return model.remove(marks).remove(tail).simplified();
}

QString duration(double seconds)
{
    const qint64 s = qint64(seconds);
    return u"%1:%2:%3"_s.arg(s / 3600).arg(s / 60 % 60, 2, 10, QChar(u'0')).arg(s % 60, 2, 10, QChar(u'0'));
}

QString stateName(char state)
{
    switch (state) {
    case 'R':
        return i18nc("@item status of a process", "Running");
    case 'T':
    case 't':
        return i18nc("@item status of a process", "Paused");
    case 'Z':
        return i18nc("@item status of a process", "Ended");
    case 'D':
        return i18nc("@item status of a process", "Waiting for a device");
    default:
        return i18nc("@item status of a process", "Waiting");
    }
}

// One table cell: what is shown, what it sorts by and how strongly it is
// shaded (0 to 1).
QVariantMap cell(const QString &text, const QVariant &value = {}, double heat = 0)
{
    return {{u"text"_s, text}, {u"value"_s, value.isValid() ? value : QVariant(text)}, {u"heat"_s, qBound(0.0, heat, 1.0)}};
}

QVariantMap usageCells(double cpu, quint64 memory, double disk, quint64 total)
{
    return {{u"cpu"_s, cell(percent(cpu), cpu, cpu / 40.0)},
            {u"memory"_s, cell(bytes(double(memory)), double(memory), total ? 8.0 * double(memory) / double(total) : 0)},
            {u"disk"_s, disk < 0 ? cell(none(), -1.0) : cell(rate(disk), disk, disk / 5.0e7)},
            // Which program uses the network cannot be measured without a
            // privileged helper this system does not run.
            {u"network"_s, cell(none(), -1.0)}};
}

QVariantMap row(const QString &key, const QString &kind, const QString &name, const QString &icon, const QVariantMap &cells, int depth = 0)
{
    return {{u"key"_s, key}, {u"kind"_s, kind}, {u"name"_s, name}, {u"icon"_s, icon}, {u"cells"_s, cells}, {u"depth"_s, depth},
            {u"expandable"_s, false}, {u"expanded"_s, false}};
}

QVariantMap section(const QString &key, const QString &name)
{
    return row(key, u"section"_s, name, {}, {});
}

QVariantMap fact(const QString &label, const QString &value)
{
    return {{u"label"_s, label}, {u"value"_s, value}};
}

QByteArray slurp(const QString &path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}
}

Backend::Backend(QObject *parent)
    : QObject(parent)
    , m_sampler(new Sampler)
    , m_controller(new KSysGuard::ProcessController(this))
{
    qRegisterMetaType<SnapshotPtr>();
    m_interval = qBound(1000, KSharedConfig::openStateConfig()->group(u"View"_s).readEntry("Interval", 2000), 5000);
    m_sampler->setInterval(m_interval);
    m_sampler->moveToThread(&m_thread);
    connect(&m_thread, &QThread::finished, m_sampler, &QObject::deleteLater);
    connect(m_sampler, &Sampler::sampled, this, &Backend::receive);
    m_thread.setObjectName(u"sampler"_s);
    m_thread.start(QThread::LowPriority);

    loadCatalog();
    connect(KSycoca::self(), &KSycoca::databaseChanged, this, &Backend::loadCatalog);
    connect(&m_services, &Services::changed, this, [this] {
        if (m_page == u"services"_s) {
            rebuild();
        }
    });
    connect(&m_services, &Services::failed, this, [this](const QString &unit) {
        Q_EMIT message(i18nc("@info", "%1 could not be changed. Check that you entered the password, then try again.", unit));
    });
    m_serviceTimer.setInterval(5000);
    connect(&m_serviceTimer, &QTimer::timeout, &m_services, &Services::refresh);

    connect(&m_nvidia, &QProcess::readyReadStandardOutput, this, [this] {
        m_nvidiaBuffer += m_nvidia.readAllStandardOutput();
        const qsizetype end = m_nvidiaBuffer.lastIndexOf('\n');
        if (end < 0) {
            return;
        }
        const QByteArray line = m_nvidiaBuffer.left(end).split('\n').last();
        m_nvidiaBuffer.remove(0, end + 1);
        m_nvidiaValues = QString::fromUtf8(line).split(u", "_s);
    });
}

Backend::~Backend()
{
    if (m_nvidia.state() != QProcess::NotRunning) {
        m_nvidia.kill();
        m_nvidia.waitForFinished(500);
    }
    m_thread.quit();
    m_thread.wait();
}

void Backend::setWindow(QWindow *window)
{
    m_window = window;
    m_controller->setWindow(window);
    window->installEventFilter(this);
    connect(window, &QWindow::visibilityChanged, this, &Backend::updateActive);
    updateActive();
}

bool Backend::eventFilter(QObject *watched, QEvent *event)
{
    if (watched == m_window && event->type() == QEvent::Expose) {
        // After the window has taken the new state.
        QMetaObject::invokeMethod(this, &Backend::updateActive, Qt::QueuedConnection);
    }
    return QObject::eventFilter(watched, event);
}

// Nothing is read while nobody can see it.
void Backend::updateActive()
{
    const bool active = m_window && m_window->isExposed() && m_window->visibility() != QWindow::Minimized
        && m_window->visibility() != QWindow::Hidden;
    if (active == m_active) {
        return;
    }
    m_active = active;
    QMetaObject::invokeMethod(m_sampler, [sampler = m_sampler, active] {
        sampler->setActive(active);
    });
    if (active && m_page == u"services"_s) {
        m_services.refresh();
        m_serviceTimer.start();
    } else {
        m_serviceTimer.stop();
    }
    updateGpuHelper();
}

// NVIDIA's driver publishes its numbers only through its own tool; it runs
// only while the Performance page is on screen.
void Backend::updateGpuHelper()
{
    bool nvidia = false;
    if (m_snapshot) {
        for (const Gpu &g : m_snapshot->gpus) {
            nvidia = nvidia || g.vendor == u"0x10de"_s;
        }
    }
    const bool wanted = m_active && nvidia && m_page == u"performance"_s;
    if (wanted && m_nvidia.state() == QProcess::NotRunning) {
        const QString tool = QStandardPaths::findExecutable(u"nvidia-smi"_s);
        if (!tool.isEmpty()) {
            m_nvidia.start(tool, {u"--query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu"_s,
                                  u"--format=csv,noheader,nounits"_s, u"--loop=%1"_s.arg(qMax(1, m_interval / 1000))});
        }
    } else if (!wanted && m_nvidia.state() != QProcess::NotRunning) {
        m_nvidia.kill();
        m_nvidiaValues.clear();
    }
}

void Backend::loadCatalog()
{
    m_catalog.clear();
    const auto services = KService::allServices();
    for (const KService::Ptr &service : services) {
        if (service->isApplication()) {
            m_catalog.insert(service->desktopEntryName(), {service->name(), service->icon(), service->noDisplay()});
        }
    }
}

void Backend::setPage(const QString &page)
{
    if (page == m_page) {
        return;
    }
    m_page = page;
    QMetaObject::invokeMethod(m_sampler, [sampler = m_sampler, detailed = page == u"details"_s] {
        sampler->setDetailed(detailed);
    });
    // The heaviest first where there is something to weigh.
    m_sortKey = page == u"history"_s ? u"time"_s : page == u"startup"_s || page == u"services"_s ? u"name"_s : u"memory"_s;
    m_sortDescending = m_sortKey != u"name"_s;
    m_selected.clear();
    m_rows.setRows({});
    if (page == u"services"_s && m_active) {
        m_services.refresh();
        m_serviceTimer.start();
    } else {
        m_serviceTimer.stop();
    }
    if (page == u"startup"_s) {
        loadStartup();
    }
    updateGpuHelper();
    rebuild();
    Q_EMIT pageChanged();
    Q_EMIT viewChanged();
    Q_EMIT selectionChanged();
}

void Backend::setSearch(const QString &search)
{
    if (search != m_search) {
        m_search = search;
        rebuild();
        Q_EMIT viewChanged();
    }
}

void Backend::setInterval(int ms)
{
    if (ms == m_interval) {
        return;
    }
    m_interval = ms;
    KConfigGroup group = KSharedConfig::openStateConfig()->group(u"View"_s);
    group.writeEntry("Interval", ms);
    group.sync();
    QMetaObject::invokeMethod(m_sampler, [sampler = m_sampler, ms] {
        sampler->setInterval(ms);
    });
    Q_EMIT intervalChanged();
}

void Backend::sortBy(const QString &key)
{
    if (key == m_sortKey) {
        m_sortDescending = !m_sortDescending;
    } else {
        m_sortKey = key;
        m_sortDescending = key != u"name"_s;
    }
    rebuild();
    Q_EMIT viewChanged();
}

void Backend::toggleExpanded(const QString &key)
{
    if (!m_expanded.remove(key)) {
        m_expanded.insert(key);
    }
    rebuild();
}

void Backend::select(const QString &key)
{
    if (key != m_selected) {
        m_selected = key;
        Q_EMIT selectionChanged();
    }
}

QVariantMap Backend::selection() const
{
    const int index = m_rows.indexOfKey(m_selected);
    if (index < 0) {
        return {};
    }
    QVariantMap map = m_rows.get(index);
    const Target target = targetOf(m_selected);
    map.insert(u"canEnd"_s, !target.processes.isEmpty());
    map.insert(u"lowered"_s, target.nice > 0);
    return map;
}

void Backend::receive(const SnapshotPtr &snapshot)
{
    m_snapshot = snapshot;
    m_groups = groupProcesses(*snapshot, m_catalog, getuid());
    recordHistory(m_groups);
    buildResources();
    updateGpuHelper();
    if (m_page != u"startup"_s && m_page != u"services"_s) {
        rebuild();
    }
    Q_EMIT sampledChanged();
}

void Backend::rebuild()
{
    QList<QVariantMap> rows;
    if (m_page == u"processes"_s) {
        rows = processRows();
    } else if (m_page == u"details"_s) {
        rows = detailRows();
    } else if (m_page == u"users"_s) {
        rows = userRows();
    } else if (m_page == u"services"_s) {
        rows = serviceRows();
    } else if (m_page == u"startup"_s) {
        rows = startupRows();
    } else if (m_page == u"history"_s) {
        rows = historyRows();
    }
    m_rows.setRows(rows);
    if (!m_selected.isEmpty()) {
        Q_EMIT selectionChanged();
    }
}

bool Backend::matches(const QString &name, int pid) const
{
    return m_search.isEmpty() || name.contains(m_search, Qt::CaseInsensitive) || (pid > 0 && QString::number(pid).startsWith(m_search));
}

void Backend::sortRows(QList<QVariantMap> &rows) const
{
    QCollator collator;
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    collator.setNumericMode(true);
    const bool byName = m_sortKey == u"name"_s;
    std::stable_sort(rows.begin(), rows.end(), [&](const QVariantMap &a, const QVariantMap &b) {
        const QVariantMap &first = m_sortDescending ? b : a;
        const QVariantMap &second = m_sortDescending ? a : b;
        if (!byName) {
            const QVariant x = first.value(u"cells"_s).toMap().value(m_sortKey).toMap().value(u"value"_s);
            const QVariant y = second.value(u"cells"_s).toMap().value(m_sortKey).toMap().value(u"value"_s);
            if (x.typeId() == QMetaType::QString) {
                const int order = collator.compare(x.toString(), y.toString());
                if (order != 0) {
                    return order < 0;
                }
            } else if (x.toDouble() != y.toDouble()) {
                return x.toDouble() < y.toDouble();
            }
        }
        return collator.compare(first.value(u"name"_s).toString(), second.value(u"name"_s).toString()) < 0;
    });
}

QString Backend::userName(uint uid) const
{
    auto found = m_users.constFind(uid);
    if (found != m_users.constEnd()) {
        return *found;
    }
    QString name = QString::number(uid);
    if (const passwd *entry = getpwuid(uid)) {
        name = QString::fromLocal8Bit(entry->pw_name);
    }
    m_users.insert(uid, name);
    return name;
}

QVariantMap Backend::processRow(const Process &p, const QString &key, int depth)
{
    QVariantMap map = row(key, u"process"_s, p.program(), {}, usageCells(p.cpu, p.memory, p.disk, m_snapshot->memoryTotal), depth);
    map.insert(u"pid"_s, p.pid);
    return map;
}

QList<QVariantMap> Backend::processRows()
{
    if (!m_snapshot) {
        return {};
    }
    QList<QVariantMap> apps;
    QList<QVariantMap> background;
    QHash<QString, QList<QVariantMap>> children;
    for (const Group &g : std::as_const(m_groups)) {
        bool found = matches(g.name);
        for (int i : g.members) {
            const Process &p = m_snapshot->processes[i];
            found = found || matches(p.program(), p.pid);
        }
        if (!found) {
            continue;
        }
        const bool single = g.members.size() == 1;
        QString name = g.name;
        if (!single) {
            name = i18nc("@item a name and how many processes it has", "%1 (%2)", g.name, g.members.size());
        }
        // The same general icon on fifty rows says nothing.
        const QString icon = !g.isApp && g.icon == u"application-x-executable"_s ? QString() : g.icon;
        QVariantMap map = row(g.key, g.isApp ? u"app"_s : u"group"_s, name, icon, usageCells(g.cpu, g.memory, g.disk, m_snapshot->memoryTotal));
        map.insert(u"expandable"_s, !single);
        map.insert(u"expanded"_s, !single && m_expanded.contains(g.key));
        if (single) {
            map.insert(u"pid"_s, m_snapshot->processes[g.members.first()].pid);
        } else if (m_expanded.contains(g.key)) {
            QList<QVariantMap> list;
            for (int i : g.members) {
                const Process &p = m_snapshot->processes[i];
                list.append(processRow(p, u"pid:%1:%2"_s.arg(p.pid).arg(p.startTicks), 1));
            }
            sortRows(list);
            children.insert(g.key, list);
        }
        (g.isApp ? apps : background).append(map);
    }
    sortRows(apps);
    sortRows(background);
    QList<QVariantMap> rows;
    auto add = [&](const QString &key, const QString &title, const QList<QVariantMap> &list) {
        if (list.isEmpty()) {
            return;
        }
        rows.append(section(key, title));
        for (const QVariantMap &map : list) {
            rows.append(map);
            rows.append(children.value(map.value(u"key"_s).toString()));
        }
    };
    add(u"section:apps"_s, i18nc("@title:group", "Apps (%1)", apps.size()), apps);
    add(u"section:background"_s, i18nc("@title:group", "Background processes (%1)", background.size()), background);
    return rows;
}

QList<QVariantMap> Backend::detailRows()
{
    QList<QVariantMap> rows;
    if (!m_snapshot) {
        return rows;
    }
    for (const Process &p : m_snapshot->processes) {
        if (!matches(p.program(), p.pid)) {
            continue;
        }
        const QString command = p.arguments.isEmpty() ? none() : p.arguments.join(u' ');
        QVariantMap cells = usageCells(p.cpu, p.memory, p.disk, m_snapshot->memoryTotal);
        cells.insert(u"pid"_s, cell(QString::number(p.pid), p.pid));
        cells.insert(u"status"_s, cell(stateName(p.state)));
        cells.insert(u"user"_s, cell(userName(p.uid)));
        cells.insert(u"threads"_s, cell(QString::number(p.threads), p.threads));
        cells.insert(u"priority"_s, cell(p.nice > 0 ? i18nc("@item priority", "Lower") : p.nice < 0 ? i18nc("@item priority", "Higher") : i18nc("@item priority", "Normal"), -p.nice));
        cells.insert(u"command"_s, cell(command));
        QVariantMap map = row(u"pid:%1:%2"_s.arg(p.pid).arg(p.startTicks), u"process"_s, p.program(), {}, cells);
        map.insert(u"pid"_s, p.pid);
        rows.append(map);
    }
    sortRows(rows);
    return rows;
}

QList<QVariantMap> Backend::userRows()
{
    QList<QVariantMap> rows;
    if (!m_snapshot) {
        return rows;
    }
    QMap<uint, QList<int>> users;
    for (int i = 0; i < m_snapshot->processes.size(); ++i) {
        const Process &p = m_snapshot->processes[i];
        if (!p.coreThread) {
            // Accounts below 1000 belong to parts of the system.
            users[p.uid >= 1000 && p.uid < 60000 ? p.uid : 0].append(i);
        }
    }
    for (auto it = users.cbegin(); it != users.cend(); ++it) {
        double cpu = 0;
        double disk = -1;
        quint64 memory = 0;
        QList<QVariantMap> list;
        const QString key = u"user:%1"_s.arg(it.key());
        const QString name = it.key() == 0 ? i18nc("@item the accounts of the system itself", "System") : userName(it.key());
        bool found = matches(name);
        for (int i : it.value()) {
            const Process &p = m_snapshot->processes[i];
            cpu += p.cpu;
            memory += p.memory;
            if (p.disk >= 0) {
                disk = qMax(disk, 0.0) + p.disk;
            }
            found = found || matches(p.program(), p.pid);
            if (m_expanded.contains(key) && (matches(name) || matches(p.program(), p.pid))) {
                list.append(processRow(p, u"pid:%1:%2"_s.arg(p.pid).arg(p.startTicks), 1));
            }
        }
        if (!found) {
            continue;
        }
        QVariantMap map = row(key, u"user"_s, i18nc("@item a name and how many processes it has", "%1 (%2)", name, it.value().size()),
                              it.key() == 0 ? u"computer"_s : u"user-identity"_s, usageCells(cpu, memory, disk, m_snapshot->memoryTotal));
        map.insert(u"expandable"_s, true);
        map.insert(u"expanded"_s, m_expanded.contains(key));
        rows.append(map);
        sortRows(list);
        rows.append(list);
    }
    return rows;
}

QList<QVariantMap> Backend::serviceRows()
{
    QList<QVariantMap> rows;
    for (const Service &s : m_services.list()) {
        const QString name = s.unit.chopped(8);
        if (!matches(name) && !matches(s.description)) {
            continue;
        }
        const QString status = s.active == u"failed"_s ? i18nc("@item status of a service", "Failed")
            : s.detail == u"running"_s ? i18nc("@item status of a service", "Running")
            : s.active == u"active"_s  ? i18nc("@item status of a service", "Done")
                                       : i18nc("@item status of a service", "Stopped");
        QVariantMap map = row(u"service:%1:%2"_s.arg(s.system ? 1 : 0).arg(s.unit), u"service"_s, name, {},
                              {{u"description"_s, cell(s.description)},
                               {u"status"_s, cell(status)},
                               {u"scope"_s, cell(s.system ? i18nc("@item whom a service belongs to", "System") : i18nc("@item whom a service belongs to", "Your session"))}});
        map.insert(u"unit"_s, s.unit);
        map.insert(u"system"_s, s.system);
        map.insert(u"running"_s, s.active == u"active"_s);
        rows.append(map);
    }
    sortRows(rows);
    return rows;
}

void Backend::loadStartup()
{
    QStringList directories;
    const QStringList config = QStandardPaths::standardLocations(QStandardPaths::GenericConfigLocation);
    for (const QString &base : config) {
        directories.append(base + u"/autostart"_s);
    }
    m_startup = readStartupEntries(directories, u"KDE"_s, QLocale().name());
}

QList<QVariantMap> Backend::startupRows()
{
    QList<QVariantMap> rows;
    for (const StartupEntry &e : std::as_const(m_startup)) {
        if (!matches(e.name)) {
            continue;
        }
        QVariantMap map = row(u"startup:"_s + e.file, u"startup"_s, e.name, e.icon.isEmpty() ? u"application-x-executable"_s : e.icon,
                              {{u"description"_s, cell(e.comment.isEmpty() ? none() : e.comment)},
                               {u"source"_s, cell(e.own ? i18nc("@item who set up an app to open at sign-in", "Added by you") : i18nc("@item who set up an app to open at sign-in", "Comes with the system"))},
                               {u"status"_s, cell(e.enabled ? i18nc("@item", "On") : i18nc("@item", "Off"))}});
        map.insert(u"enabled"_s, e.enabled);
        map.insert(u"own"_s, e.own);
        rows.append(map);
    }
    sortRows(rows);
    return rows;
}

// What each application has used, from the counters the system keeps for
// the group it runs in. Kept only while this window is open: nothing records
// in the background.
void Backend::recordHistory(const QList<Group> &groups)
{
    for (Usage &usage : m_history) {
        usage.running = false;
    }
    for (const Group &g : groups) {
        if (!g.isApp) {
            continue;
        }
        const long ticks = sysconf(_SC_CLK_TCK);
        quint64 cpu = 0;
        quint64 read = 0;
        quint64 written = 0;
        for (int i : g.members) {
            const Process &p = m_snapshot->processes[i];
            cpu += p.cpuTicks * 1000000 / ticks;
            read += quint64(qMax<qint64>(0, p.readBytes));
            written += quint64(qMax<qint64>(0, p.writeBytes));
        }
        cpu = m_snapshot->appCpuUsec.value(g.cgroup, cpu);
        Usage &usage = m_history[g.key];
        // Several groups can belong to one application; each counts once.
        Usage &unit = m_historyUnits[g.key][g.cgroup];
        unit.cpuUsec = qMax(unit.cpuUsec, cpu);
        unit.readBytes = qMax(unit.readBytes, read);
        unit.writeBytes = qMax(unit.writeBytes, written);
        usage = Usage{g.name, g.icon, 0, 0, 0, qMax(usage.peak, g.memory), true};
        for (const Usage &u : std::as_const(m_historyUnits[g.key])) {
            usage.cpuUsec += u.cpuUsec;
            usage.readBytes += u.readBytes;
            usage.writeBytes += u.writeBytes;
        }
    }
}

QList<QVariantMap> Backend::historyRows()
{
    QList<QVariantMap> rows;
    for (auto it = m_history.cbegin(); it != m_history.cend(); ++it) {
        if (!matches(it->name)) {
            continue;
        }
        rows.append(row(u"history:"_s + it.key(), u"history"_s, it->name, it->icon,
                        {{u"time"_s, cell(duration(it->cpuUsec / 1.0e6), double(it->cpuUsec))},
                         {u"read"_s, cell(bytes(double(it->readBytes)), double(it->readBytes))},
                         {u"written"_s, cell(bytes(double(it->writeBytes)), double(it->writeBytes))},
                         {u"peak"_s, cell(bytes(double(it->peak)), double(it->peak))},
                         {u"network"_s, cell(none(), -1.0)},
                         {u"status"_s, cell(it->running ? i18nc("@item status of an app", "Open") : i18nc("@item status of an app", "Closed"))}}));
    }
    sortRows(rows);
    return rows;
}

void Backend::buildResources()
{
    const Snapshot &s = *m_snapshot;
    auto push = [this](const QString &key, double value) {
        QVariantList &series = m_series[key];
        series.append(value);
        while (series.size() > seriesLength) {
            series.removeFirst();
        }
        return series;
    };
    // maximum 0 lets the graph scale itself to what it holds.
    auto resource = [](const QString &key, const QString &title, const QString &summary, const QString &model, const QString &graphTitle,
                       const QVariantList &series, const QVariantList &second, double maximum, const QString &maximumText,
                       QVariantList facts) {
        // What this computer does not tell is left out.
        facts.removeIf([](const QVariant &f) {
            return f.toMap().value(u"value"_s) == unavailable();
        });
        return QVariantMap{{u"key"_s, key}, {u"title"_s, title}, {u"summary"_s, summary}, {u"model"_s, model},
                           {u"graphTitle"_s, graphTitle}, {u"series"_s, series}, {u"second"_s, second}, {u"maximum"_s, maximum},
                           {u"maximumText"_s, maximumText}, {u"facts"_s, facts}, {u"cores"_s, QVariantList()}};
    };
    QVariantList list;

    int processes = 0;
    int threads = 0;
    double disk = 0;
    for (const Process &p : s.processes) {
        processes += p.coreThread ? 0 : 1;
        threads += p.threads;
        disk += qMax(0.0, p.disk);
    }
    QVariantMap cpu = resource(u"cpu"_s, i18nc("@title the processor", "CPU"), percent(s.cpu, 0), processorName(s.cpuModel),
                               i18nc("@title:group", "Use over the last readings"), push(u"cpu"_s, s.cpu), {}, 100, percent(100, 0),
                               {fact(i18nc("@label", "Speed"), s.cpuMhz > 0 ? i18nc("@item processor speed", "%1 GHz", QLocale().toString(s.cpuMhz / 1000, 'f', 2)) : unavailable()),
                                fact(i18nc("@label", "Logical processors"), QString::number(s.cores.size())),
                                fact(i18nc("@label", "Processes"), QString::number(processes)),
                                fact(i18nc("@label processor threads", "Threads"), QString::number(threads)),
                                fact(i18nc("@label", "Running for"), duration(s.uptime)),
                                fact(i18nc("@label average number of tasks waiting", "Load (1, 5, 15 min)"), QString(s.load).replace(u' ', u"   "_s))});
    QVariantList cores;
    for (double value : s.cores) {
        cores.append(value);
    }
    cpu.insert(u"cores"_s, cores);
    list.append(cpu);

    const double used = double(s.memoryTotal - qMin(s.memoryTotal, s.memoryAvailable));
    const double share = s.memoryTotal ? 100.0 * used / double(s.memoryTotal) : 0;
    list.append(resource(u"memory"_s, i18nc("@title", "Memory"),
                         i18nc("@item used of total", "%1 of %2", bytes(used), bytes(double(s.memoryTotal))),
                         QString(), i18nc("@title:group", "Memory in use"), push(u"memory"_s, share), {}, 100,
                         bytes(double(s.memoryTotal)),
                         {fact(i18nc("@label memory", "Available"), bytes(double(s.memoryAvailable))),
                          fact(i18nc("@label memory holding recently used files", "Cached"), bytes(double(s.memoryCached))),
                          fact(i18nc("@label extra memory made by compressing or using disk", "Extra memory in use"),
                               s.swapTotal ? i18nc("@item used of total", "%1 of %2", bytes(double(s.swapUsed)), bytes(double(s.swapTotal))) : i18nc("@item", "None"))}));

    // An empty disc drive is not a disk to watch.
    QList<Disk> disks;
    std::copy_if(s.disks.cbegin(), s.disks.cend(), std::back_inserter(disks), [](const Disk &d) {
        return d.size > 0 && !d.name.startsWith(u"sr"_s);
    });
    int number = 1;
    for (const Disk &d : std::as_const(disks)) {
        const QString key = u"disk:"_s + d.name;
        list.append(resource(key, disks.size() == 1 ? i18nc("@title", "Disk") : i18nc("@title a numbered disk", "Disk %1", number++), percent(d.active, 0),
                             d.model.isEmpty() ? d.name : d.model, i18nc("@title:group", "Time busy"), push(key, d.active), {}, 100, percent(100, 0),
                             {fact(i18nc("@label", "Reading"), rate(d.readRate)),
                              fact(i18nc("@label", "Writing"), rate(d.writeRate)), fact(i18nc("@label", "Size"), bytes(double(d.size))),
                              fact(i18nc("@label", "Removable"), d.removable ? i18nc("@item", "Yes") : i18nc("@item", "No"))}));
    }

    double received = 0;
    double sent = 0;
    for (const Interface &i : s.interfaces) {
        const QString key = u"net:"_s + i.name;
        received += i.receiveRate;
        sent += i.sendRate;
        const QString title = i.wireless ? i18nc("@title a network card", "Wi-Fi") : i18nc("@title a network card", "Ethernet");
        const QVariantList in = push(key + u":in"_s, i.receiveRate);
        const QVariantList out = push(key + u":out"_s, i.sendRate);
        double peak = 1024;
        for (const QVariant &v : in + out) {
            peak = qMax(peak, v.toDouble());
        }
        list.append(resource(key, title,
                             i.up ? i18nc("@item data received and sent per second", "↓ %1  ↑ %2", rate(i.receiveRate), rate(i.sendRate)) : i18nc("@item network card", "Not connected"),
                             i.name, i18nc("@title:group", "Received (filled) and sent (line)"), in, out, peak, rate(peak),
                             {fact(i18nc("@label", "Receiving"), rate(i.receiveRate)), fact(i18nc("@label", "Sending"), rate(i.sendRate)),
                              fact(i18nc("@label", "Received since start-up"), bytes(double(i.received))),
                              fact(i18nc("@label", "Sent since start-up"), bytes(double(i.sent))),
                              fact(i18nc("@label", "Link speed"), i.linkMbit > 0 ? i18nc("@item", "%1 Mbit/s", i.linkMbit) : unavailable()),
                              fact(i18nc("@label", "Addresses"), i.addresses.isEmpty() ? none() : i.addresses.join(u'\n'))}));
    }

    number = 1;
    for (Gpu g : s.gpus) {
        QString model;
        const bool nvidia = g.vendor == u"0x10de"_s;
        if (nvidia && m_nvidiaValues.size() >= 5) {
            model = m_nvidiaValues[0];
            bool ok = false;
            double value = m_nvidiaValues[1].toDouble(&ok);
            g.busy = ok ? value : -1;
            value = m_nvidiaValues[2].toDouble(&ok);
            g.memoryUsed = ok ? value * 1048576 : -1;
            value = m_nvidiaValues[3].toDouble(&ok);
            g.memoryTotal = ok ? value * 1048576 : -1;
            value = m_nvidiaValues[4].toDouble(&ok);
            g.temperature = ok ? value : -1;
        }
        if (model.isEmpty()) {
            model = nvidia ? u"NVIDIA"_s : g.vendor == u"0x1002"_s ? u"AMD"_s : g.vendor == u"0x8086"_s ? u"Intel"_s : g.card;
        }
        const QString key = u"gpu:"_s + g.card;
        QVariantList series = m_series.value(key);
        if (g.busy >= 0) {
            series = push(key, g.busy);
        }
        list.append(resource(key, s.gpus.size() == 1 ? i18nc("@title the graphics card", "Graphics") : i18nc("@title a numbered graphics card", "Graphics %1", number++), g.busy >= 0 ? percent(g.busy, 0) : unavailable(), model,
                             g.busy >= 0 ? i18nc("@title:group", "Use over the last readings") : i18nc("@info", "The use of this graphics card cannot be measured on this computer."),
                             series, {}, 100, percent(100, 0),
                             {fact(i18nc("@label", "Graphics memory"), g.memoryUsed >= 0 && g.memoryTotal > 0 ? i18nc("@item used of total", "%1 of %2", bytes(g.memoryUsed), bytes(g.memoryTotal)) : unavailable()),
                              fact(i18nc("@label", "Temperature"), g.temperature >= 0 ? i18nc("@item degrees Celsius", "%1 °C", qRound(g.temperature)) : unavailable())}));
    }
    m_resources = list;

    double busiest = 0;
    for (const Disk &d : s.disks) {
        busiest = qMax(busiest, d.active);
    }
    m_totals = {{u"cpu"_s, percent(s.cpu, 0)}, {u"memory"_s, percent(share, 0)},
                {u"disk"_s, s.disks.isEmpty() ? none() : percent(busiest, 0)},
                {u"network"_s, s.interfaces.isEmpty() ? none() : rate(received + sent)},
                {u"sampleMs"_s, s.sampleMs}};
}

Backend::Target Backend::targetOf(const QString &key) const
{
    Target target;
    if (!m_snapshot || key.isEmpty()) {
        return target;
    }
    auto add = [&](const Process &p) {
        if (p.coreThread || p.pid == getpid()) {
            return;
        }
        target.processes.append({p.pid, p.startTicks});
        target.risk = qMax(target.risk, riskOf(p, getuid()));
        target.nice = qMax(target.nice, p.nice);
    };
    if (key.startsWith(u"pid:"_s)) {
        for (const Process &p : m_snapshot->processes) {
            if (key == u"pid:%1:%2"_s.arg(p.pid).arg(p.startTicks)) {
                target.name = p.program();
                add(p);
            }
        }
        return target;
    }
    const QString group = key.startsWith(u"history:"_s) ? key.mid(8) : key;
    for (const Group &g : m_groups) {
        if (g.key == group) {
            target.name = g.name;
            for (int i : g.members) {
                add(m_snapshot->processes[i]);
            }
        }
    }
    return target;
}

QVariantMap Backend::endQuestion() const
{
    const Target target = targetOf(m_selected);
    QString warning;
    switch (target.risk) {
    case Risk::Session:
        warning = i18nc("@info", "%1 keeps your session running. Ending it closes every window at once and signs you out. Unsaved work is lost.", target.name);
        break;
    case Risk::Desktop:
        warning = i18nc("@info", "%1 draws the desktop. Ending it removes the top bar, the taskbar, the Dock and notifications until it starts again.", target.name);
        break;
    case Risk::System:
        warning = i18nc("@info", "%1 is part of the system. Ending it can stop sound, the network or other things until you restart the computer.", target.name);
        break;
    case Risk::None:
        return {};
    }
    return {{u"title"_s, i18nc("@title:window", "End %1?", target.name)}, {u"warning"_s, warning}};
}

void Backend::endSelected(bool force)
{
    const Target target = targetOf(m_selected);
    QList<int> pids;
    for (const auto &[pid, start] : target.processes) {
        // The number may have passed to another process since the reading.
        const auto now = parseStat(slurp(u"/proc/%1/stat"_s.arg(pid)));
        if (now && now->startTicks == start) {
            pids.append(pid);
        }
    }
    if (pids.isEmpty()) {
        return;
    }
    const auto result = m_controller->sendSignal(pids, force ? SIGKILL : SIGTERM);
    using Result = KSysGuard::ProcessController::Result;
    if (result == Result::UserCancelled) {
        return;
    }
    if (result != Result::Success && result != Result::NoSuchProcess) {
        Q_EMIT message(i18nc("@info", "%1 could not be ended. You may not have permission: try again and enter the password when asked.", target.name));
        return;
    }
    if (!force) {
        const QString key = m_selected;
        QTimer::singleShot(5000, this, [this, key, target] {
            for (const auto &[pid, start] : target.processes) {
                const auto now = parseStat(slurp(u"/proc/%1/stat"_s.arg(pid)));
                if (now && now->startTicks == start && now->state != 'Z') {
                    if (m_selected == key) {
                        Q_EMIT stillRunning(target.name);
                    }
                    return;
                }
            }
        });
    }
}

void Backend::togglePriority()
{
    const Target target = targetOf(m_selected);
    QList<int> pids;
    for (const auto &process : target.processes) {
        pids.append(process.first);
    }
    if (pids.isEmpty()) {
        return;
    }
    const auto result = m_controller->setPriority(pids, target.nice > 0 ? 0 : 10);
    using Result = KSysGuard::ProcessController::Result;
    if (result != Result::Success && result != Result::UserCancelled) {
        Q_EMIT message(i18nc("@info", "The priority of %1 could not be changed. Try again and enter the password when asked.", target.name));
    }
}

void Backend::toggleStartup()
{
    const QString user = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/autostart"_s;
    for (const StartupEntry &e : std::as_const(m_startup)) {
        if (u"startup:"_s + e.file == m_selected) {
            if (!setStartupEnabled(e, user, !e.enabled)) {
                Q_EMIT message(i18nc("@info", "%1 could not be changed. Check that there is free space on the disk.", e.name));
            }
            loadStartup();
            rebuild();
            return;
        }
    }
}

void Backend::controlService(const QString &action)
{
    const QVariantMap map = m_rows.get(m_rows.indexOfKey(m_selected));
    if (map.contains(u"unit"_s)) {
        m_services.control(map.value(u"unit"_s).toString(), map.value(u"system"_s).toBool(), action);
    }
}

bool Backend::runTask(const QString &text)
{
    const QString input = text.trimmed();
    if (input.isEmpty()) {
        return false;
    }
    QString path = input.startsWith(u"~/"_s) ? QDir::homePath() + input.mid(1) : input;
    const QFileInfo info(path);
    const bool address = input.contains(u"://"_s);
    QStringList arguments = QProcess::splitCommand(input);
    const QString program = arguments.isEmpty() ? QString() : QStandardPaths::findExecutable(arguments.takeFirst());
    KJob *job = nullptr;
    if (address || (info.isAbsolute() && info.exists() && (info.isDir() || !info.isExecutable()))) {
        job = new KIO::OpenUrlJob(address ? QUrl(input) : QUrl::fromLocalFile(path));
    } else if (!program.isEmpty()) {
        job = new KIO::CommandLauncherJob(program, arguments);
    } else {
        return false;
    }
    connect(job, &KJob::result, this, [this, input](KJob *done) {
        if (done->error()) {
            Q_EMIT message(i18nc("@info", "\"%1\" could not be opened. Check the name, then try again.", input));
        }
    });
    job->start();
    return true;
}

void Backend::openStartupSettings()
{
    runTask(u"@DISTRO_ID@-settings kcm_autostart"_s);
}

void Backend::copyText(const QString &text)
{
    QGuiApplication::clipboard()->setText(text);
}
}
