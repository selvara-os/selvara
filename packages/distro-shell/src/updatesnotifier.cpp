/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "updatesnotifier.h"

#include "updatesstatus.h"

#include <KConfigGroup>
#include <KIO/CommandLauncherJob>
#include <KLocalizedString>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QDate>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QTime>

using namespace Qt::StringLiterals;

namespace
{
const QString service = u"org.freedesktop.Notifications"_s;
const QString path = u"/org/freedesktop/Notifications"_s;
// Written by the offline update helper of @DISTRO_ID@-base.
const QString resultFile = u"/var/lib/@DISTRO_ID@/update-result"_s;
// PackageKit's trigger: an update is downloaded and waits for a restart.
const QString triggerFile = u"/system-update"_s;

// The switch in Settings and the Welcome app, which is in the user's shared
// settings, not the shell's own.
bool dailyCheckOn()
{
    const auto config = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
    config->reparseConfiguration();
    return config->group(u"Updates"_s).readEntry("CheckDaily", false);
}

QHash<QString, QString> keyValues(const QString &fileName)
{
    QHash<QString, QString> values;
    QFile file(fileName);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return values;
    }
    const auto lines = QString::fromUtf8(file.readAll()).split(u'\n');
    for (const QString &line : lines) {
        const qsizetype equals = line.indexOf(u'=');
        if (equals > 0) {
            QString value = line.mid(equals + 1).trimmed();
            if (value.size() >= 2 && value.startsWith(u'"') && value.endsWith(u'"')) {
                value = value.mid(1, value.size() - 2);
            }
            values.insert(line.left(equals).trimmed(), value);
        }
    }
    return values;
}

// Plugged in, or no battery at all (a desktop computer).
bool onMainsPower()
{
    const QDir supplies(u"/sys/class/power_supply"_s);
    bool battery = false;
    bool mains = false;
    const auto entries = supplies.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &entry : entries) {
        const auto read = [&](const QString &name) {
            QFile file(supplies.filePath(entry + u'/' + name));
            return file.open(QIODevice::ReadOnly) ? QString::fromLatin1(file.readAll()).trimmed() : QString();
        };
        const QString type = read(u"type"_s);
        if (type == u"Battery"_s && read(u"scope"_s) != u"Device"_s) {
            battery = true;
        } else if (type == u"Mains"_s && read(u"online"_s) == u"1"_s) {
            mains = true;
        }
    }
    return mains || !battery;
}
}

UpdatesNotifier::UpdatesNotifier(UpdatesStatus *status, QObject *parent)
    : QObject(parent)
    , m_status(status)
{
    connect(status, &UpdatesStatus::appeared, this, &UpdatesNotifier::updateAppeared);
    QDBusConnection::sessionBus().connect(service, path, service, u"ActionInvoked"_s, this, SLOT(onActionInvoked(uint, QString)));
    // After the desktop has settled.
    QTimer::singleShot(8000, this, &UpdatesNotifier::reportLastUpdate);
    // Two file checks every ten minutes; nothing else runs.
    m_night.setInterval(10 * 60 * 1000);
    connect(&m_night, &QTimer::timeout, this, &UpdatesNotifier::checkTonight);
    m_night.start();
}

bool UpdatesNotifier::isNight(int hour)
{
    return hour >= 2 && hour < 5;
}

QStringList UpdatesNotifier::resultTexts(const QString &result, const QString &name, const QString &version, const QString &reason)
{
    if (result == u"installed"_s) {
        return {i18nc("@title notification, %1 is the system's name, %2 its version", "%1 was updated to %2", name, version), QString()};
    }
    // "no-ring": the update was not installed because its ring could not be
    // made; Software Update says why.
    if (result == u"rolled-back"_s || result == u"failed"_s || result == u"no-ring"_s) {
        return {i18nc("@title notification", "The update couldn't be installed"), UpdatesStatus::reasonFor(result, reason)};
    }
    return {};
}

void UpdatesNotifier::notify(const QString &title, const QString &body, bool withShow, uint *id)
{
    auto message = QDBusMessage::createMethodCall(service, path, service, u"Notify"_s);
    message.setArguments({
        i18nc("@title the application sending the notification", "Software Update"),
        uint(0),
        u"system-software-update"_s,
        title,
        body,
        withShow ? QStringList{u"default"_s, i18nc("@action:button", "Show"), u"show"_s, i18nc("@action:button", "Show")} : QStringList{},
        QVariantMap{{u"desktop-entry"_s, u"@DISTRO_ID@-settings"_s}, {u"urgency"_s, QVariant::fromValue(uchar(0))}},
        int(-1),
    });
    // Asynchronous: the notification server is this process.
    auto watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [id](QDBusPendingCallWatcher *call) {
        const QDBusPendingReply<uint> reply = *call;
        if (!reply.isError() && id) {
            *id = reply.value();
        }
        call->deleteLater();
    });
}

void UpdatesNotifier::updateAppeared()
{
    // "Check for updates once a day" is also the choice to be told: without
    // it the update is only shown, in the Activity Island and in Settings
    // (ADR-0455). Nothing is said while it is dismissed or chosen for
    // tonight: the status only says "appeared" for an update that shows.
    if (!dailyCheckOn()) {
        return;
    }
    // Once for each update, kept in the shell's own settings.
    KConfigGroup group(KSharedConfig::openConfig(), u"Updates"_s);
    if (group.readEntry("LastNotified", QString()) == m_status->signature()) {
        return;
    }
    group.writeEntry("LastNotified", m_status->signature());
    group.sync();
    notify(m_status->title(), i18nc("@info notification", "Open Software Update to install it when you choose."), true, &m_notification);
}

void UpdatesNotifier::reportLastUpdate()
{
    const auto result = keyValues(resultFile);
    const QString time = result.value(u"Time"_s);
    if (time.isEmpty()) {
        return;
    }
    KConfigGroup group(KSharedConfig::openConfig(), u"Updates"_s);
    if (group.readEntry("LastResultSeen", QString()) == time) {
        return;
    }
    group.writeEntry("LastResultSeen", time);
    group.sync();
    // The update is no longer waiting for tonight.
    if (!QFileInfo(triggerFile).isSymLink()) {
        KConfigGroup settings(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"Updates"_s);
        if (settings.readEntry("Tonight", false)) {
            settings.deleteEntry("Tonight", KConfig::Notify);
            settings.sync();
        }
    }
    const auto release = keyValues(u"/etc/os-release"_s);
    const QString name = release.value(u"NAME"_s, u"@DISTRO_NAME@"_s);
    const QString version = release.value(u"VERSION"_s, release.value(u"VERSION_ID"_s));
    const QStringList texts = resultTexts(result.value(u"Result"_s), name, version, result.value(u"Reason"_s));
    if (texts.size() == 2) {
        notify(texts.at(0), texts.at(1), result.value(u"Result"_s) != u"installed"_s, &m_resultNotification);
    }
}

void UpdatesNotifier::checkTonight()
{
    if (!isNight(QTime::currentTime().hour()) || !QFileInfo(triggerFile).isSymLink()) {
        return;
    }
    const auto config = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
    config->reparseConfiguration();
    if (!KConfigGroup(config, u"Updates"_s).readEntry("Tonight", false) || !onMainsPower()) {
        return;
    }
    // Only while nobody is using the computer: the screen is locked.
    auto locked = QDBusMessage::createMethodCall(u"org.freedesktop.ScreenSaver"_s, u"/ScreenSaver"_s, u"org.freedesktop.ScreenSaver"_s, u"GetActive"_s);
    auto watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(locked), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusPendingReply<bool> reply = *call;
        if (reply.isError() || !reply.value()) {
            return;
        }
        // The normal logout: apps with unsaved documents ask first, and
        // nothing restarts while one of them waits for an answer.
        QDBusConnection::sessionBus().asyncCall(
            QDBusMessage::createMethodCall(u"org.kde.Shutdown"_s, u"/Shutdown"_s, u"org.kde.Shutdown"_s, u"logoutAndReboot"_s));
    });
}

void UpdatesNotifier::onActionInvoked(uint id, const QString &action)
{
    if (id == 0 || (id != m_notification && id != m_resultNotification) || (action != u"show"_s && action != u"default"_s)) {
        return;
    }
    // The launcher brings an activation token, so a Settings window that
    // is already open comes to the front on the updates page.
    auto job = new KIO::CommandLauncherJob(u"@DISTRO_ID@-settings"_s, {u"kcm_@DISTRO_ID@_updates"_s});
    job->setDesktopName(u"@DISTRO_ID@-settings"_s);
    job->start();
}
