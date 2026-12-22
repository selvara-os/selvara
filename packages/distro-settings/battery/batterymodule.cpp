// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "batteryhealth.h"
#include "chargelimit.h"
#include "energytoday.h"
#include "hardware.h"
#include "hardwarepresence.h"
#include "powerprofile.h"

#include <KConfigGroup>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QFile>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace
{
// Plasma's power management profiles in powerdevilrc (PowerDevilProfileSettings.kcfg).
const QStringList profiles{u"AC"_s, u"Battery"_s, u"LowBattery"_s};
// powerdevilenums.h, PowerButtonAction.
constexpr uint noAction = 0;
constexpr uint sleepAction = 1;
// Screen brightness on battery with Energy saver on, in percent.
constexpr int saverBrightness = 60;
}

// Settings > Battery (ADR-0242): one Energy saver switch explained in plain
// words, the lid, and what the system does by itself. It writes Plasma's
// own power settings (powerdevilrc) and asks the power service to read them
// again, so KDE's Power page shows the same choices. Also how healthy the
// battery is, what used it today and the limit on how full it charges
// (ADR-0484 to ADR-0486).
class BatteryModule : public KQuickConfigModule
{
    Q_OBJECT
    // On battery: the power-saver profile and a dimmer screen.
    Q_PROPERTY(bool energySaver READ energySaver WRITE setEnergySaver NOTIFY changed)
    // Closing the lid puts the computer to sleep, unless an external
    // display is connected.
    Q_PROPERTY(bool lidSleeps READ lidSleeps WRITE setLidSleeps NOTIFY changed)
    Q_PROPERTY(bool hasBattery READ hasBattery CONSTANT)
    Q_PROPERTY(bool twoGraphicsCards READ twoGraphicsCards CONSTANT)
    Q_PROPERTY(QObject *health READ health CONSTANT)
    Q_PROPERTY(QObject *energy READ energy CONSTANT)
    Q_PROPERTY(QObject *care READ care CONSTANT)
    // The power mode now (Power saver, Balanced, Performance), from the
    // daemon (ADR-0945); the same class as the Control Center's.
    Q_PROPERTY(QObject *powerProfile READ powerProfile CONSTANT)

public:
    BatteryModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_config(KSharedConfig::openConfig(u"powerdevilrc"_s))
        , m_health(new BatteryHealth(this))
        , m_energy(new EnergyToday(this))
        , m_powerProfile(new PowerProfile(this))
        , m_care(new ChargeLimit(u"/usr/libexec/@DISTRO_ID@/battery-care"_s, QStandardPaths::findExecutable(u"pkexec"_s), this))
    {
        setButtons(NoAdditionalButton);
        m_hasBattery = HardwarePresence::sysfsHasBattery(u"/sys/class/power_supply"_s);
        m_twoGraphicsCards = Hardware::graphicsCards().size() > 1;
    }

    bool energySaver() const
    {
        return group(u"Battery"_s, u"Performance"_s).readEntry("PowerProfile", QString()) == u"power-saver"_s;
    }

    void setEnergySaver(bool on)
    {
        KConfigGroup performance = group(u"Battery"_s, u"Performance"_s);
        KConfigGroup display = group(u"Battery"_s, u"Display"_s);
        if (on) {
            performance.writeEntry("PowerProfile", u"power-saver"_s);
            display.writeEntry("UseProfileSpecificDisplayBrightness", true);
            display.writeEntry("DisplayBrightness", saverBrightness);
            display.writeEntry("DimDisplayWhenIdle", true);
        } else {
            performance.deleteEntry("PowerProfile");
            display.deleteEntry("UseProfileSpecificDisplayBrightness");
            display.deleteEntry("DisplayBrightness");
        }
        apply();
    }

    bool lidSleeps() const
    {
        const KConfigGroup lid = group(u"Battery"_s, u"SuspendAndShutdown"_s);
        return lid.readEntry("LidAction", sleepAction) == sleepAction;
    }

    void setLidSleeps(bool sleeps)
    {
        for (const QString &profile : profiles) {
            KConfigGroup lid = group(profile, u"SuspendAndShutdown"_s);
            lid.writeEntry("LidAction", sleeps ? sleepAction : noAction);
            lid.writeEntry("InhibitLidActionWhenExternalMonitorPresent", true);
        }
        apply();
    }

    bool hasBattery() const
    {
        return m_hasBattery;
    }

    bool twoGraphicsCards() const
    {
        return m_twoGraphicsCards;
    }

    QObject *health() const
    {
        return m_health;
    }

    QObject *energy() const
    {
        return m_energy;
    }

    QObject *care() const
    {
        return m_care;
    }

    QObject *powerProfile() const
    {
        return m_powerProfile;
    }

    // The page was opened: ask again, so nothing shown is older than that.
    Q_INVOKABLE void refresh()
    {
        m_health->refresh();
        m_energy->refresh();
        m_care->refresh();
    }

Q_SIGNALS:
    void changed();

private:
    KConfigGroup group(const QString &profile, const QString &name) const
    {
        return m_config->group(profile).group(name);
    }

    void apply()
    {
        m_config->sync();
        for (const QString &method : {u"reparseConfiguration"_s, u"refreshStatus"_s}) {
            QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(u"org.kde.Solid.PowerManagement"_s,
                                                                                  u"/org/kde/Solid/PowerManagement"_s,
                                                                                  u"org.kde.Solid.PowerManagement"_s,
                                                                                  method));
        }
        Q_EMIT changed();
    }

    KSharedConfig::Ptr m_config;
    bool m_hasBattery = false;
    bool m_twoGraphicsCards = false;
    BatteryHealth *m_health;
    EnergyToday *m_energy;
    PowerProfile *m_powerProfile;
    ChargeLimit *m_care;
};

K_PLUGIN_CLASS_WITH_JSON(BatteryModule, "kcm_@DISTRO_ID@_battery.json")

#include "batterymodule.moc"
