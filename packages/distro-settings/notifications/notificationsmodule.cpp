// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <KConfigGroup>
#include <KConfigWatcher>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KService>
#include <KSharedConfig>

#include <QProcess>
#include <QTime>

#include <algorithm>

using namespace Qt::StringLiterals;

// Settings > Notifications: which applications may notify, how, and when Do
// Not Disturb turns on by itself. The choice per application is kept by
// libnotificationmanager (the page uses its Settings type), which the shell
// reads for its popups and its history; this module keeps what that library
// has no place for in @DISTRO_ID@rc: the hours of the schedule
// ([DoNotDisturbSchedule], read by the shell) and the applications that
// stay off the lock screen ([Notifications] HiddenOnLockScreen).
class NotificationsModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool scheduleEnabled READ scheduleEnabled WRITE setScheduleEnabled NOTIFY changed)
    // Minutes after midnight.
    Q_PROPERTY(int scheduleFrom READ scheduleFrom WRITE setScheduleFrom NOTIFY changed)
    Q_PROPERTY(int scheduleTo READ scheduleTo WRITE setScheduleTo NOTIFY changed)
    // 1 Monday to 7 Sunday.
    Q_PROPERTY(QList<int> scheduleDays READ scheduleDays NOTIFY changed)
    Q_PROPERTY(QStringList hiddenOnLockScreen READ hiddenOnLockScreen NOTIFY changed)

public:
    NotificationsModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
        , m_watcher(KConfigWatcher::create(m_config))
    {
        setButtons(NoAdditionalButton);
        connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
            if (group.name() == u"DoNotDisturbSchedule"_s || group.name() == u"Notifications"_s) {
                Q_EMIT changed();
            }
        });
    }

    bool scheduleEnabled() const
    {
        return schedule().readEntry("Enabled", false);
    }
    void setScheduleEnabled(bool enabled)
    {
        write("Enabled", enabled);
    }
    int scheduleFrom() const
    {
        return minutes("From", u"22:00"_s);
    }
    void setScheduleFrom(int from)
    {
        write("From", time(from));
    }
    int scheduleTo() const
    {
        return minutes("To", u"07:00"_s);
    }
    void setScheduleTo(int to)
    {
        write("To", time(to));
    }
    QList<int> scheduleDays() const
    {
        if (!schedule().hasKey("Days")) {
            return {1, 2, 3, 4, 5, 6, 7};
        }
        QList<int> days = schedule().readEntry("Days", QList<int>());
        days.erase(std::remove_if(days.begin(), days.end(), [](int day) { return day < 1 || day > 7; }), days.end());
        return days;
    }
    Q_INVOKABLE void setScheduleDay(int day, bool on)
    {
        QList<int> days = scheduleDays();
        if (day < 1 || day > 7 || days.contains(day) == on) {
            return;
        }
        if (on) {
            days.append(day);
            std::sort(days.begin(), days.end());
        } else {
            days.removeAll(day);
        }
        write("Days", days);
    }

    QStringList hiddenOnLockScreen() const
    {
        return m_config->group(u"Notifications"_s).readEntry("HiddenOnLockScreen", QStringList());
    }
    Q_INVOKABLE void setShownOnLockScreen(const QString &desktopEntry, bool shown)
    {
        QStringList hidden = hiddenOnLockScreen();
        if (hidden.contains(desktopEntry) == !shown) {
            return;
        }
        if (shown) {
            hidden.removeAll(desktopEntry);
        } else {
            hidden.append(desktopEntry);
        }
        KConfigGroup group = m_config->group(u"Notifications"_s);
        group.writeEntry("HiddenOnLockScreen", hidden, KConfig::Notify);
        m_config->sync();
        Q_EMIT changed();
    }

    // The name and the icon of an application that notified, by its desktop
    // entry; the entry itself when it is not installed (any more).
    Q_INVOKABLE QVariantMap appInfo(const QString &desktopEntry) const
    {
        KService::Ptr service = KService::serviceByDesktopName(desktopEntry);
        if (!service) {
            service = KService::serviceByStorageId(desktopEntry);
        }
        if (!service) {
            return {{u"name"_s, desktopEntry}, {u"icon"_s, u"application-x-executable"_s}, {u"installed"_s, false}};
        }
        return {{u"name"_s, service->name()}, {u"icon"_s, service->icon().isEmpty() ? u"application-x-executable"_s : service->icon()}, {u"installed"_s, true}};
    }

    // The page of the KDE module with the finer choices (sounds of single
    // events, popup position).
    Q_INVOKABLE void openDetails() const
    {
        QProcess::startDetached(u"@DISTRO_ID@-settings"_s, {u"kcm_notifications"_s});
    }

Q_SIGNALS:
    void changed();

private:
    KConfigGroup schedule() const
    {
        return m_config->group(u"DoNotDisturbSchedule"_s);
    }
    int minutes(const char *key, const QString &fallback) const
    {
        QTime time = QTime::fromString(schedule().readEntry(key, fallback), u"HH:mm"_s);
        if (!time.isValid()) {
            time = QTime::fromString(fallback, u"HH:mm"_s);
        }
        return time.hour() * 60 + time.minute();
    }
    static QString time(int minutes)
    {
        minutes = std::clamp(minutes, 0, 24 * 60 - 1);
        return QTime(minutes / 60, minutes % 60).toString(u"HH:mm"_s);
    }
    template<typename T>
    void write(const char *key, const T &value)
    {
        KConfigGroup group = schedule();
        group.writeEntry(key, value, KConfig::Notify);
        m_config->sync();
        Q_EMIT changed();
    }

    KSharedConfig::Ptr m_config;
    KConfigWatcher::Ptr m_watcher;
};

K_PLUGIN_CLASS_WITH_JSON(NotificationsModule, "kcm_@DISTRO_ID@_notifications.json")

#include "notificationsmodule.moc"
