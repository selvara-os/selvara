// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "nightlightconfig.h"

#include <KConfigWatcher>
#include <KLocalizedString>
#include <KPluginFactory>
#include <KQuickConfigModule>

#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDateTime>
#include <QLocale>
#include <QTimeZone>

using namespace Qt::StringLiterals;

namespace
{
const QString kwin = u"org.kde.KWin"_s;
const QString nightPath = u"/org/kde/KWin/NightLight"_s;
const QString nightInterface = u"org.kde.KWin.NightLight"_s;
}

// Settings > Night Light. KWin does the colours and keeps the choice in
// kwinrc [NightColor] (nightlightconfig.h), the same KDE's page reads; its
// org.kde.KWin.NightLight object shows a warmth while it is being chosen and
// says when the next change comes. Nothing is asked of the network.
class NightLightModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(bool on READ on WRITE setOn NOTIFY changed)
    Q_PROPERTY(int warmth READ warmth NOTIFY changed)
    // 0 sunset to sunrise, 1 own hours, 2 always.
    Q_PROPERTY(int schedule READ schedule WRITE setSchedule NOTIFY changed)
    Q_PROPERTY(bool ownPlace READ ownPlace WRITE setOwnPlace NOTIFY changed)
    Q_PROPERTY(QString zoneCity READ zoneCity CONSTANT)
    Q_PROPERTY(QString latitude READ latitude NOTIFY changed)
    Q_PROPERTY(QString longitude READ longitude NOTIFY changed)
    Q_PROPERTY(int eveningHour READ eveningHour NOTIFY changed)
    Q_PROPERTY(int eveningMinute READ eveningMinute NOTIFY changed)
    Q_PROPERTY(int morningHour READ morningHour NOTIFY changed)
    Q_PROPERTY(int morningMinute READ morningMinute NOTIFY changed)
    // When the colours change next; empty when they do not.
    Q_PROPERTY(QString next READ next NOTIFY nextChanged)
    // What was wrong with the last thing typed.
    Q_PROPERTY(QString problem READ problem NOTIFY changed)

public:
    NightLightModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_config(KSharedConfig::openConfig(u"kwinrc"_s))
        , m_watcher(KConfigWatcher::create(m_config))
    {
        setButtons(NoAdditionalButton);
        // The Control Center and the Displays page change the same keys.
        connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this] {
            Q_EMIT changed();
            Q_EMIT nextChanged();
        });
        QDBusConnection::sessionBus().connect(kwin, nightPath, u"org.freedesktop.DBus.Properties"_s, u"PropertiesChanged"_s, this,
                                              SIGNAL(nextChanged()));
    }

    ~NightLightModule() override
    {
        stopPreview();
    }

    bool available() const
    {
        return nightProperty("available").toBool();
    }
    bool on() const
    {
        return state().active;
    }
    void setOn(bool on)
    {
        NightLightConfig::setActive(m_config, on);
        // Sunset to sunrise needs a place: the time zone's, unless one is set.
        if (on && !m_config->group(u"NightColor"_s).hasKey("LatitudeFixed")) {
            useZonePlace();
        }
        apply();
    }
    int warmth() const
    {
        return NightLightConfig::warmthForTemperature(state().temperature);
    }
    Q_INVOKABLE void setWarmth(int warmth)
    {
        stopPreview();
        NightLightConfig::setTemperature(m_config, NightLightConfig::temperatureForWarmth(warmth));
        apply();
    }
    // The screen in this warmth while the slider is held.
    Q_INVOKABLE void preview(int warmth)
    {
        QDBusMessage call = QDBusMessage::createMethodCall(kwin, nightPath, nightInterface, u"preview"_s);
        call << uint(NightLightConfig::temperatureForWarmth(warmth));
        QDBusConnection::sessionBus().asyncCall(call);
        m_previewing = true;
    }
    Q_INVOKABLE void stopPreview()
    {
        if (m_previewing) {
            m_previewing = false;
            QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(kwin, nightPath, nightInterface, u"stopPreview"_s));
        }
    }
    int schedule() const
    {
        switch (state().schedule) {
        case NightLightConfig::Schedule::Sun:
            return 0;
        case NightLightConfig::Schedule::Hours:
            return 1;
        case NightLightConfig::Schedule::Always:
            break;
        }
        return 2;
    }
    void setSchedule(int schedule)
    {
        using NightLightConfig::Schedule;
        m_problem.clear();
        NightLightConfig::setSchedule(m_config, schedule == 1 ? Schedule::Hours : schedule == 2 ? Schedule::Always : Schedule::Sun);
        if (schedule == 0 && !state().ownPlace) {
            useZonePlace();
        }
        apply();
    }
    bool ownPlace() const
    {
        return state().ownPlace;
    }
    void setOwnPlace(bool own)
    {
        m_problem.clear();
        if (own) {
            const auto now = state();
            NightLightConfig::setOwnPlace(m_config, now.latitude, now.longitude);
        } else {
            useZonePlace();
        }
        apply();
    }
    // "Europe/Rome" as "Rome".
    QString zoneCity() const
    {
        return QString::fromLatin1(QTimeZone::systemTimeZoneId()).section(u'/', -1).replace(u'_', u' ');
    }
    QString latitude() const
    {
        return degrees(state().latitude);
    }
    QString longitude() const
    {
        return degrees(state().longitude);
    }
    Q_INVOKABLE void setPlace(const QString &latitude, const QString &longitude)
    {
        bool latitudeRead = false;
        bool longitudeRead = false;
        const double north = number(latitude, &latitudeRead);
        const double east = number(longitude, &longitudeRead);
        if (latitudeRead && longitudeRead && NightLightConfig::setOwnPlace(m_config, north, east)) {
            m_problem.clear();
            apply();
        } else {
            m_problem = i18nc("@info", "Latitude goes from -90 to 90 and longitude from -180 to 180.");
            Q_EMIT changed();
        }
    }
    int eveningHour() const
    {
        return state().evening.hour();
    }
    int eveningMinute() const
    {
        return state().evening.minute();
    }
    int morningHour() const
    {
        return state().morning.hour();
    }
    int morningMinute() const
    {
        return state().morning.minute();
    }
    Q_INVOKABLE void setHours(int eveningHour, int eveningMinute, int morningHour, int morningMinute)
    {
        if (NightLightConfig::setHours(m_config, QTime(eveningHour, eveningMinute), QTime(morningHour, morningMinute))) {
            m_problem.clear();
            apply();
        } else {
            m_problem = i18nc("@info", "Leave more than %1 minutes between the two times.", state().transition);
            Q_EMIT changed();
        }
    }
    QString next() const
    {
        const auto now = state();
        if (!now.active || now.schedule == NightLightConfig::Schedule::Always) {
            return {};
        }
        const qulonglong seconds = nightProperty("scheduledTransitionDateTime").toULongLong();
        if (seconds == 0) {
            return {};
        }
        const QString time = QLocale().toString(QDateTime::fromSecsSinceEpoch(qint64(seconds)).time(), QLocale::ShortFormat);
        return nightProperty("daylight").toBool() ? i18nc("@info", "The screen gets warmer at %1.", time) : i18nc("@info", "The usual colors come back at %1.", time);
    }
    QString problem() const
    {
        return m_problem;
    }

    Q_INVOKABLE void restoreDefaults()
    {
        m_problem.clear();
        stopPreview();
        NightLightConfig::reset(m_config);
        useZonePlace();
        apply();
    }

Q_SIGNALS:
    void changed();
    void nextChanged();

private:
    NightLightConfig::State state() const
    {
        return NightLightConfig::read(m_config);
    }
    static QVariant nightProperty(const char *name)
    {
        return QDBusInterface(kwin, nightPath, nightInterface, QDBusConnection::sessionBus()).property(name);
    }
    void useZonePlace()
    {
        double latitude = 0;
        double longitude = 0;
        if (NightLightConfig::zoneCoordinates(QTimeZone::systemTimeZoneId(), &latitude, &longitude)) {
            NightLightConfig::setZonePlace(m_config, latitude, longitude);
        }
    }
    // Has KWin read its settings again.
    void apply()
    {
        QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(kwin, u"/KWin"_s, kwin, u"reconfigure"_s));
        Q_EMIT changed();
        Q_EMIT nextChanged();
    }
    static QString degrees(double value)
    {
        return QLocale().toString(value, 'f', 2);
    }
    // With a comma or with a point.
    static double number(const QString &text, bool *ok)
    {
        return QString(text).trimmed().replace(u',', u'.').toDouble(ok);
    }

    KSharedConfig::Ptr m_config;
    KConfigWatcher::Ptr m_watcher;
    QString m_problem;
    bool m_previewing = false;
};

K_PLUGIN_CLASS_WITH_JSON(NightLightModule, "kcm_@DISTRO_ID@_nightlight.json")

#include "nightlightmodule.moc"
