// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <KConfigGroup>
#include <KLocalizedString>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusReply>
#include <QDBusVariant>

using namespace Qt::StringLiterals;

namespace
{
const QString timedate = u"org.freedesktop.timedate1"_s;
const QString timedatePath = u"/org/freedesktop/timedate1"_s;
}

// Settings > Privacy (ADR-0147): what @DISTRO_NAME@ collects (nothing) and
// every part that can use the internet, with the switches that exist.
// Changes apply at once.
class PrivacyModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool networkTime READ networkTime WRITE setNetworkTime NOTIFY changed)
    // Why the last change of network time failed, in plain words, with the
    // real reason on a second line; empty when it worked or was cancelled.
    Q_PROPERTY(QString networkTimeError READ networkTimeError NOTIFY changed)
    Q_PROPERTY(bool offerCrashReports READ offerCrashReports WRITE setOfferCrashReports NOTIFY changed)
    // The recent files in the taskbar layout's App menu (@DISTRO_ID@rc
    // [Privacy] AppMenuRecentFiles, on by default).
    Q_PROPERTY(bool appMenuRecentFiles READ appMenuRecentFiles WRITE setAppMenuRecentFiles NOTIFY changed)
    // Coding agents (@DISTRO_ID@rc [Agents], both on by default): the state
    // of their work in the taskbar, read on this computer, and their usage
    // limits, asked of the person's own command.
    Q_PROPERTY(bool agentWork READ agentWork WRITE setAgentWork NOTIFY changed)
    Q_PROPERTY(bool agentUsage READ agentUsage WRITE setAgentUsage NOTIFY changed)

public:
    PrivacyModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
    {
        setButtons(NoAdditionalButton);
        auto get = QDBusMessage::createMethodCall(timedate, timedatePath, u"org.freedesktop.DBus.Properties"_s, u"Get"_s);
        get.setArguments({timedate, u"NTP"_s});
        const QDBusReply<QDBusVariant> ntp = QDBusConnection::systemBus().call(get, QDBus::Block, 2000);
        m_networkTime = ntp.isValid() && ntp.value().variant().toBool();
    }

    bool networkTime() const
    {
        return m_networkTime;
    }

    QString networkTimeError() const
    {
        return m_networkTimeError;
    }

    // timedated asks for the administrator password through polkit; the
    // switch follows the answer, and a failure is shown, never swallowed.
    void setNetworkTime(bool enabled)
    {
        m_networkTimeError.clear();
        auto set = QDBusMessage::createMethodCall(timedate, timedatePath, timedate, u"SetNTP"_s);
        set.setArguments({enabled, true});
        set.setInteractiveAuthorizationAllowed(true);
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(set, 120000), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, enabled] {
            watcher->deleteLater();
            if (!watcher->isError()) {
                m_networkTime = enabled;
            } else {
                const QString name = watcher->error().name();
                const QString reason = watcher->error().message();
                // Closing the password window is a choice, not a failure.
                const bool cancelled = name == u"org.freedesktop.DBus.Error.AccessDenied"_s && reason.contains(u"cancel"_s, Qt::CaseInsensitive);
                if (!cancelled) {
                    const QString what = name == u"org.freedesktop.DBus.Error.AccessDenied"_s
                        ? i18nc("@info", "The password wasn't accepted, so the setting wasn't changed.")
                        : name == u"org.freedesktop.DBus.Error.NotSupported"_s
                        ? i18nc("@info", "This computer can't set the time from the internet because the time service is missing.")
                        : i18nc("@info", "The setting couldn't be changed. Try again.");
                    m_networkTimeError = reason.isEmpty() ? what : what + u'\n' + i18nc("@info %1 is the reason reported by the system", "Details: %1", reason);
                }
            }
            Q_EMIT changed();
        });
    }

    bool offerCrashReports() const
    {
        return m_config->group(u"CrashReports"_s).readEntry("Offer", false);
    }

    void setOfferCrashReports(bool offer)
    {
        KConfigGroup group = m_config->group(u"CrashReports"_s);
        group.writeEntry("Offer", offer, KConfig::Notify);
        m_config->sync();
        Q_EMIT changed();
    }

    bool appMenuRecentFiles() const
    {
        return m_config->group(u"Privacy"_s).readEntry("AppMenuRecentFiles", true);
    }

    void setAppMenuRecentFiles(bool shown)
    {
        KConfigGroup group = m_config->group(u"Privacy"_s);
        group.writeEntry("AppMenuRecentFiles", shown, KConfig::Notify);
        m_config->sync();
        Q_EMIT changed();
    }

    bool agentWork() const
    {
        return m_config->group(u"Agents"_s).readEntry("ShowWork", true);
    }

    void setAgentWork(bool shown)
    {
        writeAgents("ShowWork", shown);
    }

    bool agentUsage() const
    {
        return m_config->group(u"Agents"_s).readEntry("ShowUsage", true);
    }

    void setAgentUsage(bool shown)
    {
        writeAgents("ShowUsage", shown);
    }

Q_SIGNALS:
    void changed();

private:
    void writeAgents(const char *key, bool on)
    {
        KConfigGroup group = m_config->group(u"Agents"_s);
        group.writeEntry(key, on, KConfig::Notify);
        m_config->sync();
        Q_EMIT changed();
    }

    KSharedConfig::Ptr m_config;
    bool m_networkTime = false;
    QString m_networkTimeError;
};

K_PLUGIN_CLASS_WITH_JSON(PrivacyModule, "kcm_@DISTRO_ID@_privacy.json")

#include "privacymodule.moc"
