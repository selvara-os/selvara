/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "updatesstatus.h"

#include <KConfigGroup>
#include <KLocalizedString>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace
{
// PackageKit's trigger: an update is downloaded and waits for a restart.
const QString triggerFile = u"/system-update"_s;
// Written by the offline update helper of @DISTRO_ID@-base.
const QString resultFile = u"/var/lib/@DISTRO_ID@/update-result"_s;

KSharedConfig::Ptr settingsConfig()
{
    // The switches of Settings and the Welcome app, not the shell's own.
    return KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
}

QHash<QString, QString> readKeyValues(const QString &text)
{
    QHash<QString, QString> values;
    const auto lines = text.split(u'\n');
    for (const QString &line : lines) {
        const qsizetype equals = line.indexOf(u'=');
        if (equals > 0) {
            values.insert(line.left(equals).trimmed(), line.mid(equals + 1).trimmed());
        }
    }
    return values;
}

QHash<QString, QString> readFile(const QString &name)
{
    QFile file(name);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    return readKeyValues(QString::fromUtf8(file.readAll()));
}
}

UpdatesStatus::UpdatesStatus(QObject *parent)
    : QObject(parent)
{
    m_settle.setSingleShot(true);
    m_settle.setInterval(5000);
    connect(&m_settle, &QTimer::timeout, this, &UpdatesStatus::recount);
    // The package lists (refreshed by the daily check or a manual one) and
    // the installed packages.
    m_watcher.addPaths({u"/var/lib/apt/lists"_s, u"/var/lib/dpkg"_s});
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_settle, qOverload<>(&QTimer::start));
    // A check of the Store or of the daily check touches this file when it
    // has looked at Flatpak's side too.
    const QString stamp = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + u"/@DISTRO_ID@/updates-stamp"_s;
    QDir().mkpath(QFileInfo(stamp).path());
    QFile(stamp).open(QIODevice::WriteOnly | QIODevice::Append);
    m_watcher.addPath(stamp);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this, stamp] {
        if (!m_watcher.files().contains(stamp)) {
            m_watcher.addPath(stamp);
        }
        m_settle.start();
    });
    // "Update Tonight" and its cancelling are written by Settings; the
    // result of an install by the offline helper, read at login and when
    // the lists change.
    m_configWatcher = KConfigWatcher::create(settingsConfig());
    connect(m_configWatcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"Updates"_s) {
            reread();
        }
    });
    reread();
    m_settle.start();
}

int UpdatesStatus::systemCount() const
{
    return m_status.value(u"system"_s).toInt();
}

int UpdatesStatus::appCount() const
{
    return m_status.value(u"apps"_s).toInt();
}

QString UpdatesStatus::kind() const
{
    return m_status.value(u"kind"_s, u"none"_s);
}

QString UpdatesStatus::signature() const
{
    return m_status.value(u"signature"_s);
}

QString UpdatesStatus::title() const
{
    return systemCount() > 0 ? titleFor(kind(), m_status.value(u"label"_s)) : QString();
}

QString UpdatesStatus::shortTitle() const
{
    if (m_failed) {
        return i18nc("@info:status the dock's few words: the update could not be installed", "Update failed");
    }
    return systemCount() > 0 ? titleFor(kind(), m_status.value(u"label"_s), true) : QString();
}

bool UpdatesStatus::visible() const
{
    return m_visible;
}

bool UpdatesStatus::scheduled() const
{
    return m_scheduled;
}

bool UpdatesStatus::failed() const
{
    return m_failed;
}

QString UpdatesStatus::failureTitle() const
{
    return m_failed ? i18nc("@info:status the update could not be installed", "The update couldn't be installed") : QString();
}

QString UpdatesStatus::failureReason() const
{
    return m_failed ? reasonFor(m_failureResult, m_failureReason) : QString();
}

QHash<QString, QString> UpdatesStatus::parseStatus(const QString &text)
{
    return readKeyValues(text);
}

QString UpdatesStatus::titleFor(const QString &kind, const QString &label, bool shortForm)
{
    if (shortForm) {
        if (kind == u"security"_s) {
            return i18nc("@info:status the dock's few words: Debian's updates in one", "Security Update");
        }
        const qsizetype name = label.indexOf(u"Nightly"_s);
        return name >= 0 ? label.mid(name) : i18nc("@info:status the dock's few words: a new version of the system", "@DISTRO_NAME@ Update");
    }
    if (kind == u"security"_s) {
        return i18nc("@info:status the kind of update waiting: Debian's updates in one", "Security Update available");
    }
    // "Canopy Beta 1 Nightly 3" is told as "Nightly 3".
    const qsizetype nightly = label.indexOf(u"Nightly"_s);
    const QString name = nightly >= 0 ? label.mid(nightly) : label;
    if (!name.isEmpty()) {
        return i18nc("@info:status %1 is the name of a release, as Nightly 3", "%1 available", name);
    }
    return i18nc("@info:status the kind of update waiting: a new version of the system", "@DISTRO_NAME@ Update available");
}

QString UpdatesStatus::reasonFor(const QString &result, const QString &written)
{
    if (!written.isEmpty()) {
        return written;
    }
    if (result == u"no-ring"_s) {
        return i18nc("@info:status", "A Ring could not be made first, so nothing was changed. Free some disk space; it will try again later.");
    }
    if (result == u"rolled-back"_s) {
        return i18nc("@info:status", "Your computer wasn't changed. It will try again later.");
    }
    return i18nc("@info:status", "It will try again later.");
}

bool UpdatesStatus::pending() const
{
    return QFileInfo(triggerFile).isSymLink();
}

void UpdatesStatus::reread()
{
    KConfigGroup choices(settingsConfig(), u"Updates"_s);
    settingsConfig()->reparseConfiguration();
    const bool scheduled = pending() && choices.readEntry("Tonight", false);

    const auto result = readFile(resultFile);
    const QString time = result.value(u"Time"_s);
    const QString what = result.value(u"Result"_s);
    KConfigGroup own(KSharedConfig::openConfig(), u"Updates"_s);
    const bool failed = systemCount() > 0 && (what == u"failed"_s || what == u"rolled-back"_s || what == u"no-ring"_s) && !time.isEmpty() && own.readEntry("FailureDismissed", QString()) != time;
    m_failureResult = what;
    m_failureReason = result.value(u"Reason"_s);
    m_failureTime = time;

    // Tonight's update shows again only when it failed to install: the
    // failure replaces the hidden update.
    const bool dismissed = !signature().isEmpty() && own.readEntry("Dismissed", QString()) == signature();
    const bool visible = systemCount() > 0 && !dismissed && !scheduled && !failed;
    const bool different = scheduled != m_scheduled || visible != m_visible || failed != m_failed;
    const bool becameVisible = visible && !m_visible;
    m_scheduled = scheduled;
    m_visible = visible;
    m_failed = failed;
    if (different) {
        Q_EMIT changed();
    }
    if (becameVisible) {
        Q_EMIT appeared();
    }
}

void UpdatesStatus::dismiss()
{
    KConfigGroup own(KSharedConfig::openConfig(), u"Updates"_s);
    own.writeEntry("Dismissed", signature());
    own.sync();
    reread();
}

void UpdatesStatus::dismissFailure()
{
    KConfigGroup own(KSharedConfig::openConfig(), u"Updates"_s);
    own.writeEntry("FailureDismissed", m_failureTime);
    own.sync();
    reread();
}

void UpdatesStatus::cancelTonight()
{
    KConfigGroup choices(settingsConfig(), u"Updates"_s);
    choices.deleteEntry("Tonight", KConfig::Notify);
    choices.sync();
    reread();
}

void UpdatesStatus::updateNow()
{
    if (!pending()) {
        return;
    }
    QDBusConnection::sessionBus().asyncCall(
        QDBusMessage::createMethodCall(u"org.kde.Shutdown"_s, u"/Shutdown"_s, u"org.kde.Shutdown"_s, u"logoutAndReboot"_s));
}

void UpdatesStatus::recount()
{
    if (m_running) {
        m_settle.start();
        return;
    }
    m_running = true;
    auto process = new QProcess(this);
    process->setProgram(u"/usr/libexec/@DISTRO_ID@/updates-count"_s);
    process->setArguments({u"status"_s});
    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            process->deleteLater();
            m_running = false;
        }
    });
    connect(process, &QProcess::finished, this, [this, process](int exitCode) {
        process->deleteLater();
        m_running = false;
        const auto status = readKeyValues(QString::fromUtf8(process->readAllStandardOutput()));
        if (exitCode != 0 || !status.contains(u"system"_s)) {
            return;
        }
        const bool differs = status != m_status;
        m_status = status;
        reread();
        if (differs) {
            Q_EMIT changed();
        }
    });
    process->start();
}
