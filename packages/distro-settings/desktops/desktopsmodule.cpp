// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "desktopsconfig.h"

#include <KLocalizedString>
#include <KPluginFactory>
#include <KQuickConfigModule>

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusVariant>
#include <QProcess>

using namespace Qt::StringLiterals;

namespace
{
const QString kwin = u"org.kde.KWin"_s;
const QString managerPath = u"/VirtualDesktopManager"_s;
const QString managerInterface = u"org.kde.KWin.VirtualDesktopManager"_s;
// KWin 6.3.6 keeps no more than this.
constexpr int mostDesktops = 20;
}

// Settings > Desktops. KWin owns the desktops and saves them itself; the
// page asks it to add, rename and remove them and shows what it answers.
// How they change is kwinrc (desktopsconfig.h), the same KDE's page reads.
class DesktopsModule : public KQuickConfigModule
{
    Q_OBJECT
    // [{id, name}], in order.
    Q_PROPERTY(QVariantList desktops READ desktops NOTIFY desktopsChanged)
    Q_PROPERTY(bool canAdd READ canAdd NOTIFY desktopsChanged)
    // 0 slide, 1 fade, 2 none.
    Q_PROPERTY(int animation READ animation WRITE setAnimation NOTIFY changed)
    Q_PROPERTY(bool wraps READ wraps WRITE setWraps NOTIFY changed)

public:
    DesktopsModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_config(KSharedConfig::openConfig(u"kwinrc"_s))
    {
        setButtons(NoAdditionalButton);
        QDBusConnection bus = QDBusConnection::sessionBus();
        for (const QString &signal : {u"desktopCreated"_s, u"desktopRemoved"_s, u"desktopDataChanged"_s}) {
            bus.connect(kwin, managerPath, managerInterface, signal, this, SLOT(reload()));
        }
        reload();
    }

    QVariantList desktops() const
    {
        return m_desktops;
    }
    bool canAdd() const
    {
        return !m_desktops.isEmpty() && m_desktops.size() < mostDesktops;
    }
    Q_INVOKABLE void addDesktop()
    {
        if (canAdd()) {
            const int position = int(m_desktops.size());
            call(u"createDesktop"_s, {uint(position), i18nc("@item the name of a new desktop, %1 is its number", "Desktop %1", position + 1)});
        }
    }
    Q_INVOKABLE void renameDesktop(const QString &id, const QString &name)
    {
        const QString trimmed = name.trimmed();
        if (trimmed.isEmpty()) {
            // Back to the name it had.
            Q_EMIT desktopsChanged();
            return;
        }
        call(u"setDesktopName"_s, {id, trimmed});
    }
    Q_INVOKABLE void removeDesktop(const QString &id)
    {
        if (m_desktops.size() > 1) {
            call(u"removeDesktop"_s, {id});
        }
    }

    int animation() const
    {
        return int(DesktopsConfig::animation(m_config));
    }
    void setAnimation(int animation)
    {
        DesktopsConfig::setAnimation(m_config, DesktopsConfig::Animation(std::clamp(animation, 0, 2)));
        apply();
    }
    bool wraps() const
    {
        return DesktopsConfig::wraps(m_config);
    }
    void setWraps(bool wraps)
    {
        DesktopsConfig::setWraps(m_config, wraps);
        apply();
    }
    // How desktops change; the desktops themselves stay.
    Q_INVOKABLE void restoreDefaults()
    {
        DesktopsConfig::reset(m_config);
        apply();
    }

    // Another page of Settings.
    Q_INVOKABLE void openPage(const QString &id) const
    {
        QProcess::startDetached(u"@DISTRO_ID@-settings"_s, {id});
    }

Q_SIGNALS:
    void changed();
    void desktopsChanged();

private Q_SLOTS:
    // a(uss): position, id, name.
    void reload()
    {
        QDBusMessage get = QDBusMessage::createMethodCall(kwin, managerPath, u"org.freedesktop.DBus.Properties"_s, u"Get"_s);
        get << managerInterface << u"desktops"_s;
        const QDBusMessage reply = QDBusConnection::sessionBus().call(get, QDBus::Block, 2000);
        m_desktops.clear();
        if (reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()) {
            const auto list = reply.arguments().constFirst().value<QDBusVariant>().variant().value<QDBusArgument>();
            list.beginArray();
            while (!list.atEnd()) {
                uint position = 0;
                QString id;
                QString name;
                list.beginStructure();
                list >> position >> id >> name;
                list.endStructure();
                m_desktops.append(QVariantMap{{u"id"_s, id}, {u"name"_s, name}});
            }
            list.endArray();
        }
        Q_EMIT desktopsChanged();
    }

private:
    // Never waits for the answer: the list changes later, from the event
    // loop, and not inside the handler of the row that asked (which the new
    // list may destroy).
    void call(const QString &method, const QVariantList &arguments)
    {
        QDBusMessage message = QDBusMessage::createMethodCall(kwin, managerPath, managerInterface, method);
        message.setArguments(arguments);
        auto watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher] {
            watcher->deleteLater();
            reload();
        });
    }
    // Loads and unloads the two effects and has KWin read its settings
    // again.
    void apply()
    {
        const auto chosen = DesktopsConfig::animation(m_config);
        const std::pair<QString, bool> effects[] = {{u"slide"_s, chosen == DesktopsConfig::Animation::Slide},
                                                    {u"fadedesktop"_s, chosen == DesktopsConfig::Animation::Fade}};
        QDBusConnection bus = QDBusConnection::sessionBus();
        // The unused one first: both at once would draw over each other.
        for (const bool load : {false, true}) {
            for (const auto &[name, wanted] : effects) {
                if (wanted == load) {
                    QDBusMessage message = QDBusMessage::createMethodCall(kwin, u"/Effects"_s, u"org.kde.kwin.Effects"_s,
                                                                          load ? u"loadEffect"_s : u"unloadEffect"_s);
                    message << name;
                    bus.asyncCall(message);
                }
            }
        }
        bus.asyncCall(QDBusMessage::createMethodCall(kwin, u"/KWin"_s, kwin, u"reconfigure"_s));
        Q_EMIT changed();
    }

    KSharedConfig::Ptr m_config;
    QVariantList m_desktops;
};

K_PLUGIN_CLASS_WITH_JSON(DesktopsModule, "kcm_@DISTRO_ID@_desktops.json")

#include "desktopsmodule.moc"
