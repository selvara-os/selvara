// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "hardwarepresence.h"
#include "taskbarwidgets.h"

#include <KConfigGroup>
#include <KConfigWatcher>
#include <KLocalizedString>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KSharedConfig>

#include <QDir>
#include <QFile>

#include <algorithm>

using namespace Qt::StringLiterals;

// Settings > Taskbar (ADR-0898): where the taskbar stands, its look and
// behaviour, what its logo opens, its status area and the launcher. All in
// @DISTRO_ID@rc, which the shell watches and applies at once. The screen
// corners and the title bar double click, which are KWin's, are on the
// General page.
class TaskbarModule : public KQuickConfigModule
{
    Q_OBJECT
    // [Taskbar] Position: "bottom" (the default), "top", "left" or "right".
    Q_PROPERTY(QString position READ position WRITE setPosition NOTIFY changed)
    // "appmenu" (the default), "launcher" or "spotlight".
    Q_PROPERTY(QString logoOpens READ logoOpens WRITE setLogoOpens NOTIFY changed)
    Q_PROPERTY(bool attachOnMaximize READ attachOnMaximize WRITE setAttachOnMaximize NOTIFY changed)
    Q_PROPERTY(bool snapToEdges READ snapToEdges WRITE setSnapToEdges NOTIFY changed)
    // [Dock]: the keys keep the names they had.
    Q_PROPERTY(bool autoHide READ autoHide WRITE setAutoHide NOTIFY changed)
    Q_PROPERTY(bool iconsCentered READ iconsCentered WRITE setIconsCentered NOTIFY changed)
    // Icon size in logical pixels, 24 to 128.
    Q_PROPERTY(int iconSize READ iconSize WRITE setIconSize NOTIFY changed)
    // How much icons grow under the pointer, 1 (off) to 2.
    Q_PROPERTY(qreal magnification READ magnification WRITE setMagnification NOTIFY changed)
    // Minimized windows go into their application's icon, otherwise into
    // tiles of their own (ADR-0377).
    Q_PROPERTY(bool minimizeIntoApp READ minimizeIntoApp WRITE setMinimizeIntoApp NOTIFY changed)
    Q_PROPERTY(bool indicators READ indicators WRITE setIndicators NOTIFY changed)
    Q_PROPERTY(bool launchAnimation READ launchAnimation WRITE setLaunchAnimation NOTIFY changed)
    // The wheel over an icon changes that application's volume, the middle
    // button mutes it (Whisper, ADR-0475).
    Q_PROPERTY(bool appVolume READ appVolume WRITE setAppVolume NOTIFY changed)
    Q_PROPERTY(bool recentApps READ recentApps WRITE setRecentApps NOTIFY changed)
    // "fullscreen", "panel" or "search" (ADR-0236).
    Q_PROPERTY(QString launcherStyle READ launcherStyle WRITE setLauncherStyle NOTIFY changed)
    // The taskbar on every display, or on the main one only (ADR-0241).
    Q_PROPERTY(bool panelsOnAllScreens READ panelsOnAllScreens WRITE setPanelsOnAllScreens NOTIFY changed)
    // The status area; the keys keep their first group, [TopBar].
    Q_PROPERTY(bool showBatteryPercent READ showBatteryPercent WRITE setShowBatteryPercent NOTIFY changed)
    Q_PROPERTY(bool showSeconds READ showSeconds WRITE setShowSeconds NOTIFY changed)
    Q_PROPERTY(bool showDate READ showDate WRITE setShowDate NOTIFY changed)
    Q_PROPERTY(bool showCpu READ showCpu WRITE setShowCpu NOTIFY changed)
    Q_PROPERTY(bool showMemory READ showMemory WRITE setShowMemory NOTIFY changed)
    Q_PROPERTY(bool showTemperature READ showTemperature WRITE setShowTemperature NOTIFY changed)
    Q_PROPERTY(bool temperatureAvailable READ temperatureAvailable CONSTANT)
    Q_PROPERTY(bool hasBattery READ hasBattery NOTIFY changed)
    // The taskbar's widgets (ADR-0918), each with "id", "name", "icon" and
    // "note" (why it does not show on this computer, or empty).
    Q_PROPERTY(QVariantList shownWidgets READ shownWidgets NOTIFY changed)
    Q_PROPERTY(QVariantList hiddenWidgets READ hiddenWidgets NOTIFY changed)

public:
    TaskbarModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
        , m_watcher(KConfigWatcher::create(m_config))
        , m_hardware(new HardwarePresence(this))
    {
        setButtons(NoAdditionalButton);
        // The Welcome app writes some of these too.
        connect(m_watcher.data(), &KConfigWatcher::configChanged, this, &TaskbarModule::changed);
        connect(m_hardware, &HardwarePresence::changed, this, &TaskbarModule::changed);
        // The same test the shell makes: a thermal zone that reads a value.
        const QDir zones(u"/sys/class/thermal"_s);
        for (const QString &zone : zones.entryList({u"thermal_zone*"_s}, QDir::Dirs | QDir::NoDotAndDotDot)) {
            QFile file(zones.filePath(zone) + u"/temp"_s);
            bool ok = false;
            const int milli = file.open(QIODevice::ReadOnly) ? file.readAll().trimmed().toInt(&ok) : 0;
            if (ok && milli > 0 && milli <= 150000) {
                m_temperatureAvailable = true;
                break;
            }
        }
    }

    QString position() const
    {
        return validPosition(read(u"Taskbar"_s, "Position", u"bottom"_s));
    }
    void setPosition(const QString &position)
    {
        write(u"Taskbar"_s, "Position", validPosition(position));
    }
    QString logoOpens() const
    {
        return validLogo(read(u"Taskbar"_s, "LogoOpens", u"appmenu"_s));
    }
    void setLogoOpens(const QString &opens)
    {
        write(u"Taskbar"_s, "LogoOpens", validLogo(opens));
    }
    bool attachOnMaximize() const
    {
        return read(u"Taskbar"_s, "AttachOnMaximize", true);
    }
    void setAttachOnMaximize(bool on)
    {
        write(u"Taskbar"_s, "AttachOnMaximize", on);
    }
    // Off by default: the bar floats. On: it spans the screen against its edge.
    bool snapToEdges() const
    {
        return read(u"Taskbar"_s, "SnapToEdges", false);
    }
    void setSnapToEdges(bool on)
    {
        write(u"Taskbar"_s, "SnapToEdges", on);
    }
    bool autoHide() const
    {
        return read(u"Dock"_s, "AutoHide", false);
    }
    void setAutoHide(bool on)
    {
        write(u"Dock"_s, "AutoHide", on);
    }
    bool iconsCentered() const
    {
        return read(u"Dock"_s, "TaskbarCentered", false);
    }
    void setIconsCentered(bool on)
    {
        write(u"Dock"_s, "TaskbarCentered", on);
    }
    int iconSize() const
    {
        return std::clamp(read(u"Dock"_s, "IconSize", 60), 24, 128);
    }
    void setIconSize(int size)
    {
        write(u"Dock"_s, "IconSize", std::clamp(size, 24, 128));
    }
    qreal magnification() const
    {
        return std::clamp(read(u"Dock"_s, "TaskbarMagnification", 1.0), 1.0, 2.0);
    }
    void setMagnification(qreal magnification)
    {
        write(u"Dock"_s, "TaskbarMagnification", std::clamp(magnification, 1.0, 2.0));
    }
    bool minimizeIntoApp() const
    {
        return read(u"Dock"_s, "MinimizeIntoApp", true);
    }
    void setMinimizeIntoApp(bool on)
    {
        write(u"Dock"_s, "MinimizeIntoApp", on);
    }
    bool indicators() const
    {
        return read(u"Dock"_s, "Indicators", true);
    }
    void setIndicators(bool on)
    {
        write(u"Dock"_s, "Indicators", on);
    }
    bool launchAnimation() const
    {
        return read(u"Dock"_s, "LaunchAnimation", true);
    }
    void setLaunchAnimation(bool on)
    {
        write(u"Dock"_s, "LaunchAnimation", on);
    }
    bool appVolume() const
    {
        return read(u"Dock"_s, "AppVolume", true);
    }
    void setAppVolume(bool on)
    {
        write(u"Dock"_s, "AppVolume", on);
    }
    bool recentApps() const
    {
        return read(u"Dock"_s, "RecentApps", false);
    }
    void setRecentApps(bool on)
    {
        write(u"Dock"_s, "RecentApps", on);
    }
    QString launcherStyle() const
    {
        return validStyle(read(u"Launcher"_s, "Style", u"fullscreen"_s));
    }
    void setLauncherStyle(const QString &style)
    {
        write(u"Launcher"_s, "Style", validStyle(style));
    }
    bool panelsOnAllScreens() const
    {
        return read(u"Displays"_s, "PanelsOnAllScreens", true);
    }
    void setPanelsOnAllScreens(bool all)
    {
        write(u"Displays"_s, "PanelsOnAllScreens", all);
    }
    bool showBatteryPercent() const
    {
        return read(u"TopBar"_s, "ShowBatteryPercent", true);
    }
    void setShowBatteryPercent(bool show)
    {
        write(u"TopBar"_s, "ShowBatteryPercent", show);
    }
    bool showSeconds() const
    {
        return read(u"TopBar"_s, "ShowSeconds", false);
    }
    void setShowSeconds(bool show)
    {
        write(u"TopBar"_s, "ShowSeconds", show);
    }
    bool showDate() const
    {
        return read(u"TopBar"_s, "ShowDate", true);
    }
    void setShowDate(bool show)
    {
        write(u"TopBar"_s, "ShowDate", show);
    }
    bool showCpu() const
    {
        return read(u"TopBar"_s, "ShowCpu", false);
    }
    void setShowCpu(bool show)
    {
        write(u"TopBar"_s, "ShowCpu", show);
    }
    bool showMemory() const
    {
        return read(u"TopBar"_s, "ShowMemory", false);
    }
    void setShowMemory(bool show)
    {
        write(u"TopBar"_s, "ShowMemory", show);
    }
    bool showTemperature() const
    {
        return read(u"TopBar"_s, "ShowTemperature", false);
    }
    void setShowTemperature(bool show)
    {
        write(u"TopBar"_s, "ShowTemperature", show);
    }
    bool temperatureAvailable() const
    {
        return m_temperatureAvailable;
    }
    bool hasBattery() const
    {
        return m_hardware->battery();
    }

    QVariantList shownWidgets() const
    {
        QVariantList list;
        const QStringList ids = TaskbarWidgetList::read(m_config);
        for (const QString &id : ids) {
            list.append(widget(id));
        }
        return list;
    }
    QVariantList hiddenWidgets() const
    {
        QVariantList list;
        const QStringList ids = TaskbarWidgetList::read(m_config);
        for (const QString &id : TaskbarWidgetList::allIds()) {
            // A computer without a battery is not offered one.
            if (!ids.contains(id) && (id != u"battery"_s || m_hardware->battery())) {
                list.append(widget(id));
            }
        }
        return list;
    }
    Q_INVOKABLE void setWidgetShown(const QString &id, bool shown)
    {
        TaskbarWidgetList::setShown(m_config, id, shown);
        Q_EMIT changed();
    }
    Q_INVOKABLE void moveWidget(int from, int to)
    {
        TaskbarWidgetList::move(m_config, from, to);
        Q_EMIT changed();
    }
    Q_INVOKABLE void resetWidgets()
    {
        TaskbarWidgetList::restoreDefaults(m_config);
        Q_EMIT changed();
    }

Q_SIGNALS:
    void changed();

private:
    static QString validPosition(const QString &position)
    {
        return position == u"top"_s || position == u"left"_s || position == u"right"_s ? position : u"bottom"_s;
    }
    static QString validLogo(const QString &opens)
    {
        return opens == u"launcher"_s || opens == u"spotlight"_s ? opens : u"appmenu"_s;
    }
    static QString validStyle(const QString &style)
    {
        return style == u"panel"_s || style == u"search"_s ? style : u"fullscreen"_s;
    }
    QVariantMap widget(const QString &id) const
    {
        QString name;
        QString icon;
        QString note;
        if (id == u"appointment"_s) {
            name = i18nc("@title a taskbar widget", "Next Appointment");
            icon = u"view-calendar-symbolic"_s;
            note = i18nc("@info", "From the calendar files (.ics) kept on this computer.");
        } else if (id == u"system"_s) {
            name = i18nc("@title a taskbar widget", "Computer Activity");
            icon = u"utilities-system-monitor-symbolic"_s;
        } else if (id == u"disk"_s) {
            name = i18nc("@title a taskbar widget", "Disk Space");
            icon = u"drive-harddisk-symbolic"_s;
        } else if (id == u"usage"_s || id == u"codex-usage"_s) {
            name = id == u"codex-usage"_s ? i18nc("@title a taskbar widget", "Codex Usage")
                                          : i18nc("@title a taskbar widget", "AI Usage");
            icon = u"utilities-terminal-symbolic"_s;
            note = i18nc("@info", "Needs a coding assistant. While shown, asks it for your limits.");
        } else if (id == u"battery"_s) {
            name = i18nc("@title a taskbar widget", "Battery");
            icon = u"battery-good-symbolic"_s;
        } else if (id == u"weather"_s) {
            name = i18nc("@title a taskbar widget", "Weather");
            icon = u"weather-few-clouds-symbolic"_s;
            // The shell's own file, where the desktop's Weather widget keeps
            // the agreement.
            const auto shell = KSharedConfig::openConfig(u"@DISTRO_ID@-shellrc"_s, KConfig::SimpleConfig);
            shell->reparseConfiguration();
            if (!shell->group(u"Widgets"_s).readEntry("WeatherEnabled", false)) {
                note = i18nc("@info", "Off. To turn it on, add the Weather widget to the desktop and agree to what it sends.");
            }
        } else if (id == u"network"_s) {
            name = i18nc("@title a taskbar widget", "Network Speed");
            icon = u"network-wired-symbolic"_s;
        } else if (id == u"sound"_s) {
            name = i18nc("@title a taskbar widget", "Sound Output");
            icon = u"audio-speakers-symbolic"_s;
        } else if (id == u"drives"_s) {
            name = i18nc("@title a taskbar widget", "External Drives");
            icon = u"drive-removable-media-symbolic"_s;
        } else if (id == u"devices"_s) {
            name = i18nc("@title a taskbar widget", "Device Batteries");
            icon = u"bluetooth-symbolic"_s;
            note = i18nc("@info", "Shows while a connected Bluetooth device reports its battery.");
        } else if (id == u"date"_s) {
            name = i18nc("@title a taskbar widget", "Week Number");
            icon = u"view-calendar-symbolic"_s;
        } else if (id == u"uptime"_s) {
            name = i18nc("@title a taskbar widget", "Time Since Start");
            icon = u"preferences-system-time-symbolic"_s;
        }
        return {{u"id"_s, id}, {u"name"_s, name}, {u"icon"_s, icon}, {u"note"_s, note}};
    }
    template<typename T>
    T read(const QString &group, const char *key, const T &fallback) const
    {
        return m_config->group(group).readEntry(key, fallback);
    }
    template<typename T>
    void write(const QString &groupName, const char *key, const T &value)
    {
        KConfigGroup group = m_config->group(groupName);
        group.writeEntry(key, value, KConfig::Notify);
        group.sync();
        Q_EMIT changed();
    }

    KSharedConfig::Ptr m_config;
    KConfigWatcher::Ptr m_watcher;
    HardwarePresence *m_hardware;
    bool m_temperatureAvailable = false;
};

K_PLUGIN_CLASS_WITH_JSON(TaskbarModule, "kcm_@DISTRO_ID@_taskbar.json")

#include "taskbarmodule.moc"
