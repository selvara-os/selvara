/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "keepawake.h"

#include <KLocalizedString>

#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QSaveFile>
#include <QSettings>
#include <QStandardPaths>

#include <algorithm>
#include <utility>

using namespace Qt::StringLiterals;

namespace
{
const QString policyService = u"org.kde.Solid.PowerManagement.PolicyAgent"_s;
const QString policyPath = u"/org/kde/Solid/PowerManagement/PolicyAgent"_s;
const QString policyInterface = u"org.kde.Solid.PowerManagement.PolicyAgent"_s;
const QString screenKey = u"keepScreenOn"_s;
constexpr int longest = 24 * 60 * 60;

void notifyServer(const QString &title, const QString &body)
{
    const QString service = u"org.freedesktop.Notifications"_s;
    auto message = QDBusMessage::createMethodCall(service, u"/org/freedesktop/Notifications"_s, service, u"Notify"_s);
    message.setArguments({
        i18nc("@title the application sending the notification", "Keep Awake"),
        uint(0),
        u"caffeine-cup-full"_s,
        title,
        body,
        QStringList(),
        QVariantMap{{u"urgency"_s, QVariant::fromValue(uchar(1))}},
        int(-1),
    });
    // Asynchronous: the notification server is this process.
    QDBusConnection::sessionBus().asyncCall(message);
}
}

KeepAwake::Options KeepAwake::sessionOptions()
{
    Options options;
    const QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (!runtime.isEmpty()) {
        options.statePath = runtime + u"/@DISTRO_ID@-shell/keep-awake.json"_s;
    }
    options.preferencesPath = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/@DISTRO_ID@-keepawake.conf"_s;
    options.session = qEnvironmentVariable("XDG_SESSION_ID");
    return options;
}

KeepAwake::KeepAwake(QObject *parent, const QDBusConnection &bus, Options options)
    : QObject(parent)
    , m_bus(bus)
    , m_watcher(policyService, bus, QDBusServiceWatcher::WatchForRegistration | QDBusServiceWatcher::WatchForUnregistration)
    , m_options(std::move(options))
{
    if (!m_options.clock) {
        m_options.clock = [] {
            return QDateTime::currentMSecsSinceEpoch();
        };
    }
    if (!m_options.notifier) {
        m_options.notifier = notifyServer;
    }
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, &KeepAwake::update);
    // PowerDevil restarted: its holds are gone; take ours again.
    connect(&m_watcher, &QDBusServiceWatcher::serviceUnregistered, this, [this] {
        m_policy = 0;
        setCookie(0);
    });
    connect(&m_watcher, &QDBusServiceWatcher::serviceRegistered, this, &KeepAwake::reconcile);
    if (!m_options.preferencesPath.isEmpty()) {
        m_keepScreenOn = QSettings(m_options.preferencesPath, QSettings::IniFormat).value(screenKey, true).toBool();
    }
    restore();
}

KeepAwake::~KeepAwake()
{
    // The connection ending would release it too; say it plainly. The state
    // stays, for the shell that comes back.
    releaseCookie(m_cookie);
}

bool KeepAwake::active() const
{
    return m_active;
}

bool KeepAwake::failed() const
{
    return m_failed;
}

bool KeepAwake::timed() const
{
    return m_active && m_end != 0;
}

int KeepAwake::remaining() const
{
    return m_remaining;
}

int KeepAwake::total() const
{
    return m_total;
}

QString KeepAwake::remainingText() const
{
    return timed() ? durationText(m_remaining) : QString();
}

QString KeepAwake::endText() const
{
    return timed() ? QLocale().toString(QDateTime::fromMSecsSinceEpoch(m_end).time(), QLocale::ShortFormat) : QString();
}

bool KeepAwake::keepScreenOn() const
{
    return m_keepScreenOn;
}

uint KeepAwake::cookie() const
{
    return m_cookie;
}

uint KeepAwake::heldPolicy() const
{
    return m_policy;
}

QString KeepAwake::durationText(int seconds)
{
    const int minutes = (std::max(0, seconds) + 59) / 60;
    if (minutes < 60) {
        return i18nc("@info a length of time, %1 minutes", "%1 min", minutes);
    }
    if (minutes % 60 == 0) {
        return i18nc("@info a length of time, %1 hours", "%1 h", minutes / 60);
    }
    return i18nc("@info a length of time, %1 hours, %2 minutes", "%1 h %2 min", minutes / 60, minutes % 60);
}

void KeepAwake::setKeepScreenOn(bool on)
{
    if (m_keepScreenOn == on) {
        return;
    }
    m_keepScreenOn = on;
    if (!m_options.preferencesPath.isEmpty()) {
        QSettings(m_options.preferencesPath, QSettings::IniFormat).setValue(screenKey, on);
    }
    Q_EMIT keepScreenOnChanged();
    reconcile();
}

void KeepAwake::setActive(bool active)
{
    if (active == m_active) {
        return;
    }
    if (active) {
        startFor(0);
    } else {
        stop();
    }
}

void KeepAwake::startFor(int seconds)
{
    const bool was = m_active;
    m_total = std::clamp(seconds, 0, longest);
    m_remaining = m_total;
    m_end = m_total > 0 ? m_options.clock() + qint64(m_total) * 1000 : 0;
    m_active = true;
    setFailed(false);
    if (endForLowBattery()) {
        return;
    }
    store();
    if (!was) {
        Q_EMIT activeChanged();
    }
    Q_EMIT timeChanged();
    update();
    reconcile();
}

qint64 KeepAwake::until(int hour, int minute) const
{
    const QDateTime now = QDateTime::fromMSecsSinceEpoch(m_options.clock());
    QDateTime end(now.date(), QTime(std::clamp(hour, 0, 23), std::clamp(minute, 0, 59)));
    if (end <= now) {
        end = QDateTime(now.date().addDays(1), end.time());
    }
    return end.toMSecsSinceEpoch();
}

bool KeepAwake::isTomorrow(int hour, int minute) const
{
    return QDateTime::fromMSecsSinceEpoch(until(hour, minute)).date() != QDateTime::fromMSecsSinceEpoch(m_options.clock()).date();
}

void KeepAwake::startUntil(int hour, int minute)
{
    startFor(int((until(hour, minute) - m_options.clock() + 999) / 1000));
}

void KeepAwake::addTime(int seconds)
{
    if (!timed() || seconds <= 0) {
        return;
    }
    const qint64 left = std::max<qint64>(0, m_end - m_options.clock());
    const qint64 added = std::min<qint64>(qint64(seconds) * 1000, qint64(longest) * 1000 - left);
    m_end += added;
    m_total += int(added / 1000);
    store();
    update();
}

void KeepAwake::stop()
{
    if (m_active) {
        turnOff();
    }
}

void KeepAwake::turnOff()
{
    m_active = false;
    m_end = 0;
    m_total = 0;
    m_remaining = 0;
    m_timer.stop();
    store();
    reconcile();
    Q_EMIT activeChanged();
    Q_EMIT timeChanged();
}

void KeepAwake::update()
{
    if (!timed()) {
        m_timer.stop();
        return;
    }
    const qint64 left = m_end - m_options.clock();
    if (left <= 0) {
        turnOff();
        m_options.notifier(i18nc("@title notification", "Keep Awake has ended"),
                           i18nc("@info notification", "The computer can go to sleep again."));
        return;
    }
    const int seconds = int((left + 999) / 1000);
    if (seconds != m_remaining) {
        m_remaining = seconds;
        Q_EMIT timeChanged();
    }
    // The next change of the minute shown; never longer than half a minute,
    // so that a computer that slept is noticed soon after.
    const qint64 toMinute = (left - 1) % 60000 + 1;
    m_timer.start(int(std::min<qint64>(toMinute, 30000)));
}

void KeepAwake::setBattery(bool onBattery, int percent)
{
    m_onBattery = onBattery;
    m_percent = percent;
    if (m_active) {
        endForLowBattery();
    }
}

bool KeepAwake::endForLowBattery()
{
    if (!m_onBattery || m_percent < 0 || m_percent > lowBattery) {
        return false;
    }
    turnOff();
    m_options.notifier(i18nc("@title notification", "Keep Awake was turned off"),
                       i18nc("@info notification, %1 percent of charge",
                             "The battery is at %1%. Connect the charger, then turn it on again.",
                             m_percent));
    return true;
}

void KeepAwake::reconcile()
{
    // The answer on its way calls this again.
    if (m_asking) {
        return;
    }
    const uint wanted = !m_active ? 0 : m_keepScreenOn ? changeScreenSettings : interruptSession;
    if (wanted == 0) {
        releaseCookie(m_cookie);
        m_policy = 0;
        setCookie(0);
        return;
    }
    if (m_cookie != 0 && m_policy == wanted) {
        return;
    }
    m_asking = true;
    auto message = QDBusMessage::createMethodCall(policyService, policyPath, policyInterface, u"AddInhibition"_s);
    message << wanted << i18nc("@info the name the power settings show for what keeps the computer awake", "Keep Awake")
            << i18nc("@info why the computer does not go to sleep", "Keep Awake is on");
    auto *watcher = new QDBusPendingCallWatcher(m_bus.asyncCall(message), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, wanted](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        m_asking = false;
        const QDBusPendingReply<uint> reply = *call;
        if (reply.isError()) {
            qWarning("Keep awake: the power service did not answer: %s", qPrintable(reply.error().message()));
            if (m_active) {
                setFailed(true);
                turnOff();
            } else {
                reconcile();
            }
            return;
        }
        // The new hold is taken before the old one is let go.
        const uint old = m_cookie;
        m_policy = wanted;
        setCookie(reply.value());
        releaseCookie(old);
        // What is wanted may have changed while the answer was on its way.
        reconcile();
    });
}

void KeepAwake::releaseCookie(uint cookie)
{
    if (cookie == 0) {
        return;
    }
    auto message = QDBusMessage::createMethodCall(policyService, policyPath, policyInterface, u"ReleaseInhibition"_s);
    message << cookie;
    m_bus.asyncCall(message);
}

void KeepAwake::restore()
{
    QFile file(m_options.statePath);
    if (m_options.statePath.isEmpty() || !file.open(QIODevice::ReadOnly)) {
        return;
    }
    const QJsonObject state = QJsonDocument::fromJson(file.readAll()).object();
    file.close();
    if (state.isEmpty() || state.value(u"session"_s).toString() != m_options.session) {
        QFile::remove(m_options.statePath);
        return;
    }
    m_end = qint64(state.value(u"end"_s).toDouble());
    m_total = std::clamp(state.value(u"total"_s).toInt(), 0, longest);
    m_active = true;
    if (m_end != 0) {
        const qint64 left = m_end - m_options.clock();
        // Over while the shell was away, or a clock that moved far back.
        if (left <= 0 || left > qint64(longest) * 1000) {
            turnOff();
            m_options.notifier(i18nc("@title notification", "Keep Awake has ended"),
                               i18nc("@info notification", "The computer can go to sleep again."));
            return;
        }
        m_remaining = int((left + 999) / 1000);
        update();
    }
    reconcile();
}

void KeepAwake::store() const
{
    if (m_options.statePath.isEmpty()) {
        return;
    }
    if (!m_active) {
        QFile::remove(m_options.statePath);
        return;
    }
    QDir().mkpath(QFileInfo(m_options.statePath).absolutePath());
    QSaveFile file(m_options.statePath);
    if (!file.open(QIODevice::WriteOnly)) {
        return;
    }
    file.write(QJsonDocument(QJsonObject{{u"session"_s, m_options.session}, {u"end"_s, double(m_end)}, {u"total"_s, m_total}})
                   .toJson(QJsonDocument::Compact));
    file.commit();
}

void KeepAwake::setFailed(bool failed)
{
    if (m_failed != failed) {
        m_failed = failed;
        Q_EMIT failedChanged();
    }
}

void KeepAwake::setCookie(uint cookie)
{
    if (m_cookie != cookie) {
        m_cookie = cookie;
        Q_EMIT cookieChanged();
    }
}
