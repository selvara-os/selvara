// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "crashmonitor.h"

#include "helpercrash.h"

#include "tracecollector.h"

#include <KConfigGroup>
#include <KLocalizedString>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDesktopServices>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QTimer>
#include <QQmlComponent>
#include <QSysInfo>
#include <QUrl>
#include <QUrlQuery>
#include <QWindow>

#include <Daemon>
#include <Transaction>

#include <memory>

#include <unistd.h>

using namespace Qt::StringLiterals;

namespace
{
const QString notifications = u"org.freedesktop.Notifications"_s;
const QString notificationsPath = u"/org/freedesktop/Notifications"_s;
// systemd-coredump's "process dumped core" message.
const QString coredumpMessageId = u"fc2e22bc6ee647b6b90729ab34a250b1"_s;
// GitHub accepts long issue URLs, but browsers and servers start to refuse
// them above about 8 000 characters.
constexpr int maximumUrlLength = 7500;
// How long the notification server may take to answer (see offer()).
constexpr int notifyTimeoutMs = 60'000;
constexpr int notifyAttempts = 5;
constexpr int notifyRetryMs = 3'000;

bool offerEnabled()
{
    auto config = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
    config->reparseConfiguration();
    return config->group(u"CrashReports"_s).readEntry("Offer", false);
}

QString run(const QString &program, const QStringList &arguments)
{
    QProcess process;
    process.start(program, arguments);
    process.waitForFinished(3000);
    return QString::fromUtf8(process.readAllStandardOutput()).trimmed();
}

// The Debian package that owns the program, empty when none does.
QString ownerOf(const QString &executable)
{
    const QString owner = run(u"dpkg-query"_s, {u"-S"_s, executable}).section(u':', 0, 0);
    return owner.contains(u' ') ? QString() : owner;
}

// The package and version that own the program.
QString packageOf(const QString &executable)
{
    const QString owner = ownerOf(executable);
    if (owner.isEmpty()) {
        return {};
    }
    const QString version = run(u"dpkg-query"_s, {u"-W"_s, u"-f=${Version}"_s, owner});
    return version.isEmpty() ? owner : owner + u' ' + version;
}

// The package of debug symbols that gives the program's functions their
// names, when it is not installed yet but the package lists have it
// (Debian names it <package>-dbgsym; the project's repository carries
// those of its own packages on the nightly channel).
QString missingSymbolsOf(const QString &owner)
{
    if (owner.isEmpty()) {
        return {};
    }
    const QString symbols = owner + u"-dbgsym"_s;
    if (run(u"dpkg-query"_s, {u"-W"_s, u"-f=${Status}"_s, symbols}).contains(u"install ok installed"_s)) {
        return {};
    }
    const QString candidate = run(u"apt-cache"_s, {u"policy"_s, symbols}).section(u"Candidate:"_s, 1).section(u'\n', 0, 0).trimmed();
    return candidate.isEmpty() || candidate == u"(none)"_s ? QString() : symbols;
}

// "SelvaraOS Canopy Beta 1" and the build of this installation (the
// os-release version, which carries the nightly stamp).
QString osName()
{
    QString pretty = QSysInfo::prettyProductName();
    if (pretty.isEmpty()) {
        pretty = u"@DISTRO_PRETTY_NAME@"_s;
    }
    const QString build = QSysInfo::productVersion();
    return build.isEmpty() || pretty.contains(build) ? pretty : pretty + u", build "_s + build;
}
}

CrashMonitor::CrashMonitor(QQmlEngine *engine, QObject *parent)
    : QObject(parent)
    , m_engine(engine)
    , m_journal(new QProcess(this))
{
    auto bus = QDBusConnection::sessionBus();
    bus.connect(notifications, notificationsPath, notifications, u"ActionInvoked"_s, this, SLOT(onActionInvoked(uint, QString)));
    bus.connect(notifications, notificationsPath, notifications, u"NotificationClosed"_s, this, SLOT(onNotificationClosed(uint, uint)));

    // New entries only (--lines=0), as JSON lines. The follower is started
    // again if it ever ends (the journal was rotated or restarted).
    connect(m_journal, &QProcess::readyReadStandardOutput, this, &CrashMonitor::readJournal);
    connect(m_journal, &QProcess::finished, this, [this] {
        QTimer::singleShot(5000, this, &CrashMonitor::startJournal);
    });
    startJournal();
}

CrashMonitor::~CrashMonitor()
{
    delete m_collector;
    m_journal->disconnect(this);
    m_journal->kill();
    m_journal->waitForFinished(2000);
}

void CrashMonitor::startJournal()
{
    if (m_journal->state() == QProcess::NotRunning) {
        m_journal->start(u"journalctl"_s, {u"--user"_s, u"--follow"_s, u"--lines=0"_s, u"--output=json"_s, u"--all"_s, u"MESSAGE_ID="_s + coredumpMessageId});
    }
}

QString CrashMonitor::title() const
{
    return m_title;
}

QString CrashMonitor::report() const
{
    return m_report;
}

bool CrashMonitor::busy() const
{
    return m_busy;
}

QString CrashMonitor::symbolsAvailable() const
{
    return m_symbols;
}

bool CrashMonitor::installingSymbols() const
{
    return m_installing;
}

QString CrashMonitor::symbolsError() const
{
    return m_symbolsError;
}

void CrashMonitor::readJournal()
{
    while (m_journal->canReadLine()) {
        const QJsonObject object = QJsonDocument::fromJson(m_journal->readLine()).object();
        if (object.value(u"COREDUMP_UID"_s).toString() != QString::number(::getuid())) {
            continue;
        }
        if (!offerEnabled()) {
            continue;
        }
        // Only what the report uses: the entry also holds the environment,
        // command line and memory maps.
        QVariantMap entry;
        for (const QString &key : {u"COREDUMP_EXE"_s,
                                   u"COREDUMP_SIGNAL_NAME"_s,
                                   u"COREDUMP_PID"_s,
                                   u"COREDUMP_TIMESTAMP"_s,
                                   u"COREDUMP_CGROUP"_s,
                                   u"_SYSTEMD_CGROUP"_s,
                                   u"COREDUMP_ENVIRON"_s,
                                   u"MESSAGE"_s}) {
            entry.insert(key, object.value(key).toString());
        }
        // A helper process of a browser engine that aborted while it was
        // being shut down: the application goes on, there is nothing to
        // report. It stays in the journal.
        if (HelperCrash::isTeardown(entry.value(u"COREDUMP_EXE"_s).toString(), entry.value(u"MESSAGE"_s).toString())) {
            qInfo().noquote() << "not offering a report for" << QFileInfo(entry.value(u"COREDUMP_EXE"_s).toString()).fileName() << "(pid" << entry.value(u"COREDUMP_PID"_s).toString()
                              << entry.value(u"COREDUMP_SIGNAL_NAME"_s).toString() << "): a helper process that crashed while it was shut down";
            continue;
        }
        offer(entry);
    }
}

void CrashMonitor::offer(const QVariantMap &entry, int attempt)
{
    const QString program = QFileInfo(entry.value(u"COREDUMP_EXE"_s).toString()).fileName();
    auto notify = QDBusMessage::createMethodCall(notifications, notificationsPath, notifications, u"Notify"_s);
    notify.setArguments({
        i18nc("@title application name", "Crash Reports"),
        uint(0),
        u"@DISTRO_ID@-crashreport"_s,
        i18nc("@title %1 is a program name", "%1 quit unexpectedly", program),
        i18nc("@info", "You can look at the report and decide whether to send it to the developers."),
        QStringList{u"report"_s, i18nc("@action:button", "Review Report…")},
        QVariantMap{{u"desktop-entry"_s, u"@DISTRO_ID@-crashreport"_s}},
        int(0),
    });
    // The notification server is the shell. When the shell itself crashed,
    // systemd-coredump reports the crash while the dying shell still holds
    // the server's name, so the call can fail with the old connection; the
    // new shell answers only once systemd has started it again and it has
    // loaded, several seconds later. So: no short blocking call (the
    // notification showed but "Review Report…" did nothing), and a failed
    // call is tried again a few times.
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(notify, notifyTimeoutMs), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, entry, attempt](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusPendingReply<uint> id = *call;
        if (id.isError()) {
            if (attempt < notifyAttempts) {
                QTimer::singleShot(notifyRetryMs, this, [this, entry, attempt] {
                    offer(entry, attempt + 1);
                });
            }
            return;
        }
        if (m_pending.size() >= 20) {
            m_pending.erase(m_pending.begin());
        }
        m_pending.insert(id.value(), entry);
    });
}

void CrashMonitor::onActionInvoked(uint id, const QString &action)
{
    if (action == u"report"_s && m_pending.contains(id)) {
        showReport(m_pending.take(id));
    }
}

void CrashMonitor::onNotificationClosed(uint id, uint)
{
    m_pending.remove(id);
}

// The report holds what helps the developers and nothing about the user:
// no environment, command line arguments, working directory or open
// files; only the program, its package, the signal, the system and the
// stack traces: read from the core with function names when possible,
// otherwise the one systemd-coredump wrote into the journal.
void CrashMonitor::showReport(const QVariantMap &entry)
{
    m_current = entry;
    m_symbolsError.clear();
    const QString executable = entry.value(u"COREDUMP_EXE"_s).toString();
    const QString program = QFileInfo(executable).fileName();
    const QString cgroup = entry.value(u"COREDUMP_CGROUP"_s).toString().isEmpty() ? entry.value(u"_SYSTEMD_CGROUP"_s).toString()
                                                                                  : entry.value(u"COREDUMP_CGROUP"_s).toString();
    const bool flatpakExecutable = executable.startsWith(u"/app/"_s) || cgroup.contains(u"app-flatpak-"_s);
    const QString flatpakList = flatpakExecutable ? run(u"flatpak"_s, {u"list"_s, u"--app"_s, u"--columns=application,name,version,runtime,arch,branch,installation"_s}) : QString();
    const QByteArray environment = entry.value(u"COREDUMP_ENVIRON"_s).toByteArray();
    m_flatpak = FlatpakApplication::fromCoredump(executable, cgroup, environment, flatpakList);
    const QString signal = entry.value(u"COREDUMP_SIGNAL_NAME"_s).toString();
    if (m_flatpak.isFlatpak) {
        m_package = i18nc("@info package format", "Flatpak application");
        m_symbols.clear();
    } else {
        const QString owner = ownerOf(executable);
        m_package = packageOf(executable);
        m_symbols = missingSymbolsOf(owner);
    }

    m_journalTrace.clear();
    bool inTrace = false;
    for (const QString &line : entry.value(u"MESSAGE"_s).toString().split(u'\n')) {
        if (line.startsWith(u"Stack trace of thread"_s)) {
            inTrace = true;
        }
        if (inTrace) {
            m_journalTrace += line + u'\n';
        }
    }

    const QString applicationName = m_flatpak.isFlatpak && !m_flatpak.name.isEmpty() ? m_flatpak.name : program;
    m_title = i18nc("@title %1 is a program name, %2 a signal name such as SIGSEGV", "Crash: %1 (%2)", applicationName, signal);
    Q_EMIT symbolsChanged();

    if (!m_window) {
        QQmlComponent component(m_engine, u"CrashReport"_s, u"ReportWindow"_s);
        m_window = qobject_cast<QWindow *>(component.create());
        if (!m_window) {
            qWarning("%s", qPrintable(component.errorString()));
            return;
        }
    }
    collect();
    m_window->show();
    m_window->raise();
    m_window->requestActivate();
}

void CrashMonitor::collect()
{
    delete m_collector;
    m_busy = true;
    m_report = i18nc("@info", "Reading the crash details…");
    Q_EMIT busyChanged();
    Q_EMIT reportChanged();
    m_collector = new TraceCollector(m_current.value(u"COREDUMP_EXE"_s).toString(),
                                     m_current.value(u"COREDUMP_PID"_s).toString(),
                                     m_current.value(u"COREDUMP_TIMESTAMP"_s).toString(),
                                     this);
    connect(m_collector, &TraceCollector::finished, this, [this](const QString &trace) {
        m_collector->deleteLater();
        m_collector = nullptr;
        composeReport(trace);
    });
    m_collector->start();
}

void CrashMonitor::composeReport(const QString &readTrace)
{
    QString trace = readTrace.isEmpty() ? m_journalTrace : readTrace;
    if (trace.isEmpty()) {
        trace = i18nc("@info", "No stack trace was recorded for this crash.") + u'\n';
    }
    const QString executable = m_current.value(u"COREDUMP_EXE"_s).toString();
    QString details;
    if (m_flatpak.isFlatpak) {
        details = u"**Application:** %1 (Flatpak)\n**Flatpak application ID:** %2\n**Flatpak version:** %3\n**Flatpak runtime:** %4\n**Architecture / branch / installation:** %5 / %6 / %7\n**Graphics environment:** %8\n"_s
                      .arg(m_flatpak.name.isEmpty() ? QFileInfo(executable).fileName() : m_flatpak.name,
                           m_flatpak.id.isEmpty() ? i18nc("@info", "unavailable") : m_flatpak.id,
                           m_flatpak.version.isEmpty() ? i18nc("@info", "unavailable") : m_flatpak.version,
                           m_flatpak.runtime.isEmpty() ? i18nc("@info", "unavailable") : m_flatpak.runtime,
                           m_flatpak.architecture.isEmpty() ? i18nc("@info", "unavailable") : m_flatpak.architecture,
                           m_flatpak.branch.isEmpty() ? i18nc("@info", "unavailable") : m_flatpak.branch,
                           m_flatpak.installation.isEmpty() ? i18nc("@info", "unavailable") : m_flatpak.installation,
                           m_flatpak.graphicsEnvironment.isEmpty() ? i18nc("@info", "not recorded") : m_flatpak.graphicsEnvironment);
    } else {
        details = u"**Program:** %1\n**Package:** %2\n"_s.arg(executable,
                                                                     m_package.isEmpty() ? i18nc("@info", "not from a package") : m_package);
    }
    m_report = details + u"**Signal:** %1\n**System:** %2, Linux %3 (%4)\n\n### Stack trace\n\n```\n%5```\n"_s
                   .arg(m_current.value(u"COREDUMP_SIGNAL_NAME"_s).toString(), osName(), QSysInfo::kernelVersion(), QSysInfo::currentCpuArchitecture(), trace);
    m_busy = false;
    Q_EMIT busyChanged();
    Q_EMIT reportChanged();
}

void CrashMonitor::installSymbols()
{
    if (m_symbols.isEmpty() || m_installing) {
        return;
    }
    m_installing = true;
    m_symbolsError.clear();
    Q_EMIT symbolsChanged();

    const QString name = m_symbols;
    const auto fail = [this](const QString &message) {
        m_installing = false;
        m_symbolsError = message;
        Q_EMIT symbolsChanged();
    };
    const auto generic = i18nc("@info", "The function names could not be added. Check the internet connection and try again.");

    // The user asked for this: refresh the package lists, find the symbols
    // and install them through PackageKit (it asks for the password).
    auto *refresh = PackageKit::Daemon::refreshCache(false);
    connect(refresh, &PackageKit::Transaction::finished, this, [=, this](PackageKit::Transaction::Exit status, uint) {
        if (status != PackageKit::Transaction::ExitSuccess) {
            fail(generic);
            return;
        }
        auto found = std::make_shared<QString>();
        auto *resolve = PackageKit::Daemon::resolve(name, PackageKit::Transaction::FilterNotInstalled | PackageKit::Transaction::FilterArch | PackageKit::Transaction::FilterNewest);
        connect(resolve, &PackageKit::Transaction::package, this, [found](PackageKit::Transaction::Info, const QString &id, const QString &) {
            *found = id;
        });
        connect(resolve, &PackageKit::Transaction::finished, this, [=, this](PackageKit::Transaction::Exit resolved, uint) {
            if (resolved != PackageKit::Transaction::ExitSuccess || found->isEmpty()) {
                fail(generic);
                return;
            }
            auto *install = PackageKit::Daemon::installPackage(*found);
            connect(install, &PackageKit::Transaction::finished, this, [=, this](PackageKit::Transaction::Exit installed, uint) {
                if (installed != PackageKit::Transaction::ExitSuccess) {
                    fail(generic);
                    return;
                }
                m_installing = false;
                m_symbols.clear();
                Q_EMIT symbolsChanged();
                collect();
            });
        });
    });
}

void CrashMonitor::openIssue(const QString &title, const QString &body)
{
    QUrl url(u"@DISTRO_BUG_URL@/new"_s);
    QString text = body;
    const auto build = [&url, &title](const QString &b) {
        QUrlQuery query;
        query.addQueryItem(u"title"_s, title);
        query.addQueryItem(u"body"_s, b);
        QUrl result = url;
        result.setQuery(query);
        return result;
    };
    QUrl result = build(text);
    // Too long for a URL: keep the start of the report.
    while (result.toEncoded().size() > maximumUrlLength && text.size() > 200) {
        text = text.left(text.size() * 3 / 4) + u"\n```\n"_s + i18nc("@info", "(The report was shortened to fit.)") + u'\n';
        result = build(text);
    }
    QDesktopServices::openUrl(result);
    if (m_window) {
        m_window->close();
    }
}
