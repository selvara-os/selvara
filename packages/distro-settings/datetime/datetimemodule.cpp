// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <KLocalizedString>
#include <KPluginFactory>
#include <KQuickConfigModule>

#include <QCollator>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QDateTime>
#include <QProcess>
#include <QTimeZone>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
const QString timedate = u"org.freedesktop.timedate1"_s;
const QString timedatePath = u"/org/freedesktop/timedate1"_s;
// The password dialog may stay open for a while.
constexpr int changeTimeout = 120000;

// The continents and oceans whose zones are places; the others in the list
// (Etc, US, SystemV, ...) are old names of the same zones.
const QStringList regionIds = {u"Africa"_s, u"America"_s, u"Antarctica"_s, u"Asia"_s, u"Atlantic"_s, u"Australia"_s, u"Europe"_s, u"Indian"_s, u"Pacific"_s};

QString regionName(const QString &id)
{
    if (id == u"Africa"_s) {
        return i18nc("@item:inlistbox region", "Africa");
    }
    if (id == u"America"_s) {
        return i18nc("@item:inlistbox region", "America");
    }
    if (id == u"Antarctica"_s) {
        return i18nc("@item:inlistbox region", "Antarctica");
    }
    if (id == u"Asia"_s) {
        return i18nc("@item:inlistbox region", "Asia");
    }
    if (id == u"Atlantic"_s) {
        return i18nc("@item:inlistbox region", "Atlantic Ocean");
    }
    if (id == u"Australia"_s) {
        return i18nc("@item:inlistbox region", "Australia");
    }
    if (id == u"Europe"_s) {
        return i18nc("@item:inlistbox region", "Europe");
    }
    if (id == u"Indian"_s) {
        return i18nc("@item:inlistbox region", "Indian Ocean");
    }
    return i18nc("@item:inlistbox region", "Pacific Ocean");
}
}

// Settings > Date & Time, on systemd's timedate1 service, which asks for the
// administrator password itself (polkit). KDE's page is a window of another
// kind, so it could not be shown inside Settings.
class DateTimeModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool networkTime READ networkTime WRITE setNetworkTime NOTIFY changed)
    Q_PROPERTY(bool networkTimeAvailable READ networkTimeAvailable NOTIFY changed)
    Q_PROPERTY(QString region READ region NOTIFY changed)
    Q_PROPERTY(QString zone READ zone NOTIFY changed)
    // [{name, value}]
    Q_PROPERTY(QVariantList regions READ regions CONSTANT)
    // What went wrong with the last change, in words.
    Q_PROPERTY(QString problem READ problem NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)

public:
    DateTimeModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
    {
        setButtons(NoAdditionalButton);
        QDBusConnection::systemBus().connect(timedate, timedatePath, u"org.freedesktop.DBus.Properties"_s, u"PropertiesChanged"_s, this, SLOT(refresh()));
        refresh();
    }

    bool networkTime() const
    {
        return m_networkTime;
    }
    void setNetworkTime(bool on)
    {
        change(u"SetNTP"_s, {on, true});
    }
    bool networkTimeAvailable() const
    {
        return m_networkTimeAvailable;
    }
    QString zone() const
    {
        return m_zone;
    }
    QString region() const
    {
        return m_zone.section(u'/', 0, 0);
    }
    QString problem() const
    {
        return m_problem;
    }
    bool busy() const
    {
        return m_busy;
    }

    QVariantList regions() const
    {
        QVariantList list;
        for (const QString &id : regionIds) {
            list.append(QVariantMap{{u"name"_s, regionName(id)}, {u"value"_s, id}});
        }
        return sorted(list);
    }
    // The places of a region, [{name, value}] with the zone's id as value.
    Q_INVOKABLE QVariantList places(const QString &region) const
    {
        QVariantList list;
        const QList<QByteArray> ids = QTimeZone::availableTimeZoneIds();
        for (const QByteArray &zoneId : ids) {
            const QString id = QString::fromLatin1(zoneId);
            if (id.section(u'/', 0, 0) != region || !id.contains(u'/')) {
                continue;
            }
            // "America/Argentina/Salta" is Salta (Argentina).
            const QString place = id.section(u'/', -1).replace(u'_', u' ');
            const QString area = id.count(u'/') > 1 ? id.section(u'/', 1, 1).replace(u'_', u' ') : QString();
            list.append(QVariantMap{{u"name"_s, area.isEmpty() ? place : u"%1 (%2)"_s.arg(place, area)}, {u"value"_s, id}});
        }
        return sorted(list);
    }
    Q_INVOKABLE void setZone(const QString &id)
    {
        if (id != m_zone && QTimeZone::isTimeZoneIdAvailable(id.toLatin1())) {
            change(u"SetTimezone"_s, {id, true});
        }
    }
    // The clock by hand, in this computer's time zone.
    Q_INVOKABLE void setClock(int year, int month, int day, int hour, int minute)
    {
        const QDate date(year, month, day);
        const QTime time(hour, minute);
        if (!date.isValid() || !time.isValid()) {
            m_problem = i18nc("@info", "That date does not exist. Choose another day.");
            Q_EMIT changed();
            return;
        }
        change(u"SetTime"_s, {QDateTime(date, time).toMSecsSinceEpoch() * 1000, false, true});
    }
    Q_INVOKABLE int daysIn(int year, int month) const
    {
        return QDate(year, month, 1).daysInMonth();
    }
    Q_INVOKABLE void openPage(const QString &id) const
    {
        QProcess::startDetached(u"@DISTRO_ID@-settings"_s, {id});
    }

public Q_SLOTS:
    void refresh()
    {
        QDBusMessage get = QDBusMessage::createMethodCall(timedate, timedatePath, u"org.freedesktop.DBus.Properties"_s, u"GetAll"_s);
        get << timedate;
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(get), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
            call->deleteLater();
            const QDBusPendingReply<QVariantMap> reply = *call;
            if (reply.isError()) {
                return;
            }
            const QVariantMap values = reply.value();
            m_networkTime = values.value(u"NTP"_s).toBool();
            m_networkTimeAvailable = values.value(u"CanNTP"_s).toBool();
            m_zone = values.value(u"Timezone"_s).toString();
            Q_EMIT changed();
        });
    }

Q_SIGNALS:
    void changed();

private:
    static QVariantList sorted(QVariantList list)
    {
        QCollator collator;
        collator.setCaseSensitivity(Qt::CaseInsensitive);
        std::sort(list.begin(), list.end(), [&collator](const QVariant &a, const QVariant &b) {
            return collator.compare(a.toMap().value(u"name"_s).toString(), b.toMap().value(u"name"_s).toString()) < 0;
        });
        return list;
    }
    void change(const QString &method, const QVariantList &arguments)
    {
        m_busy = true;
        m_problem.clear();
        Q_EMIT changed();
        QDBusMessage call = QDBusMessage::createMethodCall(timedate, timedatePath, timedate, method);
        call.setArguments(arguments);
        call.setInteractiveAuthorizationAllowed(true);
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call, changeTimeout), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *done) {
            done->deleteLater();
            const QDBusPendingReply<> reply = *done;
            m_busy = false;
            if (reply.isError()) {
                qWarning("Date & Time: %s", qPrintable(reply.error().message()));
                m_problem = i18nc("@info", "Nothing was changed. The administrator password is needed; try again.");
            }
            Q_EMIT changed();
            refresh();
        });
    }

    bool m_networkTime = false;
    bool m_networkTimeAvailable = false;
    bool m_busy = false;
    QString m_zone;
    QString m_problem;
};

K_PLUGIN_CLASS_WITH_JSON(DateTimeModule, "kcm_@DISTRO_ID@_datetime.json")

#include "datetimemodule.moc"
