// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "controllayout.h"
#include "lockclockconfig.h"

#include <KConfigGroup>
#include <KConfigWatcher>
#include <KLocalizedString>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KSharedConfig>

#include <QDir>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QUrl>

#include <algorithm>
#include <limits>

using namespace Qt::StringLiterals;

// Settings > Personalisation: the choices that make the desktop one's own, in
// one place with a live preview. Accent, glass and window buttons are
// written through the Appearance singleton of the design module by the page;
// this module holds the Control Center, and leads to the Taskbar page.
class PersonalisationModule : public KQuickConfigModule
{
    Q_OBJECT
    // @DISTRO_ID@rc [ControlCenter] Layout (controllayout.h): the controls
    // shown, in order, as [{ id, name, icon }]; the others are in
    // hiddenTiles. The Control Center arranges and resizes the same ones.
    Q_PROPERTY(QVariantList shownTiles READ shownTiles NOTIFY changed)
    Q_PROPERTY(QVariantList hiddenTiles READ hiddenTiles NOTIFY changed)
    // The clock of the login and lock screens (LockClockSettings.qml).
    Q_PROPERTY(QObject *lockClock READ lockClock CONSTANT)

public:
    PersonalisationModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
        , m_watcher(KConfigWatcher::create(m_config))
        , m_lockClock(new LockClockConfig(this))
    {
        setButtons(NoAdditionalButton);
        connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
            if (group.name() == u"ControlCenter"_s) {
                Q_EMIT changed();
            }
        });
    }

    QObject *lockClock() const
    {
        return m_lockClock;
    }

    // Another page of Settings.
    Q_INVOKABLE void openPage(const QString &id) const
    {
        QProcess::startDetached(u"@DISTRO_ID@-settings"_s, {id});
    }

    QVariantList shownTiles() const
    {
        QVariantList list;
        for (const ControlLayout::Item &item : controls()) {
            list.append(tile(item.id));
        }
        return list;
    }
    QVariantList hiddenTiles() const
    {
        const ControlLayout::Layout shown = controls();
        QVariantList list;
        for (const QString &id : ControlLayout::allIds()) {
            if (ControlLayout::indexOf(shown, id) < 0) {
                list.append(tile(id));
            }
        }
        return list;
    }
    // Shows a control at the end, or hides it.
    Q_INVOKABLE void setTileShown(const QString &id, bool shown)
    {
        ControlLayout::Layout layout = controls();
        if (shown ? ControlLayout::add(layout, id) : ControlLayout::remove(layout, id)) {
            writeControls(layout);
        }
    }
    // Moves the control at one place of the shown ones to another.
    Q_INVOKABLE void moveTile(int from, int to)
    {
        ControlLayout::Layout layout = controls();
        if (from >= 0 && from < layout.size() && ControlLayout::move(layout, layout.at(from).id, to)) {
            writeControls(layout);
        }
    }
    Q_INVOKABLE void resetTiles()
    {
        ControlLayout::reset(m_config->group(u"ControlCenter"_s));
        Q_EMIT changed();
    }

Q_SIGNALS:
    void changed();

private:
    ControlLayout::Layout controls() const
    {
        return ControlLayout::read(m_config->group(u"ControlCenter"_s));
    }
    void writeControls(const ControlLayout::Layout &layout)
    {
        ControlLayout::write(m_config->group(u"ControlCenter"_s), layout);
        Q_EMIT changed();
    }
    static QVariantMap tile(const QString &id)
    {
        QString name;
        QString icon;
        if (id == u"wifi"_s) {
            name = i18nc("@item Control Center tile", "Wi-Fi");
            icon = u"network-wireless-symbolic"_s;
        } else if (id == u"bluetooth"_s) {
            name = i18nc("@item Control Center tile", "Bluetooth");
            icon = u"network-bluetooth-symbolic"_s;
        } else if (id == u"airplane"_s) {
            name = i18nc("@item Control Center tile", "Airplane Mode");
            icon = u"flightmode-on"_s;
        } else if (id == u"donotdisturb"_s) {
            name = i18nc("@item Control Center tile", "Do Not Disturb");
            icon = u"notifications-disabled-symbolic"_s;
        } else if (id == u"darkmode"_s) {
            name = i18nc("@item Control Center tile", "Dark Mode");
            icon = u"weather-clear-night"_s;
        } else if (id == u"showdesktop"_s) {
            name = i18nc("@item Control Center tile", "Show Desktop");
            icon = u"user-desktop-symbolic"_s;
        } else if (id == u"tiling"_s) {
            name = i18nc("@item Control Center tile", "Tiled Windows");
            icon = u"view-split-left-right-symbolic"_s;
        } else if (id == u"timer"_s) {
            name = i18nc("@item Control Center tile", "Timer");
            icon = u"timer-symbolic"_s;
        } else if (id == u"keepawake"_s) {
            name = i18nc("@item Control Center tile", "Keep Awake");
            icon = u"system-suspend-hibernate-symbolic"_s;
        } else if (id == u"battery"_s) {
            name = i18nc("@item Control Center tile", "Battery");
            icon = u"battery-good-symbolic"_s;
        } else if (id == u"powermode"_s) {
            name = i18nc("@item Control Center tile", "Power Mode");
            icon = u"power-profile-balanced-symbolic"_s;
        } else if (id == u"brightness"_s) {
            name = i18nc("@item Control Center tile", "Display");
            icon = u"brightness-high"_s;
        } else if (id == u"sound"_s) {
            name = i18nc("@item Control Center tile", "Sound");
            icon = u"audio-volume-high"_s;
        } else if (id == u"media"_s) {
            name = i18nc("@item Control Center tile", "Now Playing");
            icon = u"multimedia-player-symbolic"_s;
        } else {
            name = i18nc("@item Control Center tile", "Night Light");
            icon = u"night-light-symbolic"_s;
        }
        return {{u"id"_s, id}, {u"name"_s, name}, {u"icon"_s, icon}};
    }

    KSharedConfig::Ptr m_config;
    KConfigWatcher::Ptr m_watcher;
    LockClockConfig *m_lockClock;
};

K_PLUGIN_CLASS_WITH_JSON(PersonalisationModule, "kcm_@DISTRO_ID@_personalisation.json")

#include "personalisationmodule.moc"
