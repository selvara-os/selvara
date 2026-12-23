/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// The @DISTRO_NAME@ desktop shell: one process that draws every shell
// surface as a layer-shell surface on KWin (docs/decisions.md, ADR-0109).
// Shell.qml creates the surfaces; their layer-shell placement is declared in
// QML through the org.kde.layershell module.

#include <KLocalizedQmlContext>
#include <KLocalizedString>
#include <KRunner/ResultsModel>
#include <KRunner/RunnerManager>
#include <KSycoca>

#include <QDBusConnection>
#include <QDBusMessage>
#include <KConfigGroup>
#include <KSharedConfig>
#include <QDBusObjectPath>
#include <QDBusPendingCall>
#include <QDBusReply>
#include <QDBusVariant>
#include <algorithm>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFont>
#include <QGuiApplication>
#include <QImage>
#include <QPainter>
#include <QPixmapCache>
#include <QQuickWindow>
#include <QStandardPaths>
#include <QTimer>
#include <QImage>
#include <QPainter>
#include <QThreadPool>
#include <QApplication>
#include <QCommandLineParser>
#include <QCoreApplication>
#include <QEventLoop>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QtQml>

#include "actionregistry.h"
#include "agentactivity.h"
#include "appsmodel.h"
#include "clipboardhistory.h"
#include "emojimodel.h"
#include "appaudio.h"
#include "appmixer.h"
#include "powerdevices.h"
#include "powerprofile.h"
#include "controls.h"
#include "artworkaccent.h"
#include "islandtimer.h"
#include "fileshelf.h"
#include "stopwatch.h"
#include "taskbarplace.h"
#include "taskbarwidgetstore.h"
#include "timezonewatcher.h"
#include "keepawake.h"
#include "showdesktop.h"
#include "keyboardcontrol.h"
#include "localonlynetwork.h"
#include "mediaplayer.h"
#include "shellapplication.h"
#include "shellsettings.h"
#include <malloc.h>
#include <memory>

#include "glassarea.h"
#include "islandservice.h"
#include "trayhost.h"
#include "canopylight.h"
#include "dndschedule.h"
#include "lockstate.h"
#include "nightlight.h"
#include "tiling.h"
#include "sessioncontrol.h"
#include "screenguard.h"
#include "shellsurface.h"
#include "spectrumbars.h"
#include "x11shellwindows.h"
#include "desktopmodel.h"
#include "desktopfiles.h"
#include "desktopprefs.h"
#include "desktopactions.h"
#include "desktopshortcuts.h"
#include "bluetoothbattery.h"
#include "desktopwidgets.h"
#include "islandsources.h"
#include "notificationlog.h"
#include "updatesnotifier.h"
#include "updatesstatus.h"
#include "screenrecorder.h"
#include "screenshot.h"
#include "spotlightengine.h"
#include "dockshortcuts.h"
#include "activewindow.h"
#include "superkey.h"
#ifdef BUILD_ASSISTANT
#include "askclient.h"
#endif
#include "launchpadmodel.h"
#include "othersystems.h"
#include "displayscale.h"
#include "traymenus.h"
#include "backdropband.h"
#include "blurredimageprovider.h"
#include "roundedimageprovider.h"
#include "memoryguard.h"
#include "unresponsivewindows.h"
#include "perfprobe.h"
#include "spotlightfilter.h"
#include "batteryalert.h"
#include "webdownloads.h"
#include "systemsounds.h"
#include "systemstats.h"
#include "systemstatus.h"
#include "unitybadges.h"

using namespace Qt::StringLiterals;

namespace
{
// ksplash waits for the "desktop" stage, which plasmashell reports in a
// stock Plasma session.
void reportDesktopReady()
{
    auto message = QDBusMessage::createMethodCall(u"org.kde.KSplash"_s, u"/KSplash"_s, u"org.kde.KSplash"_s, u"setStage"_s);
    message.setArguments({u"desktop"_s});
    // Only when ksplash is running (at login), never start it.
    message.setAutoStartService(false);
    QDBusConnection::sessionBus().asyncCall(message);
}

// The start of the computer reached the desktop: @DISTRO_ID@-boot-ok.service
// (ADR-0570) waits for this file and then tells the boot menu that the start
// went well, so the next start is the normal one. The folder is the
// session's own, in memory, and empty again at the next start.
void noteDesktopStarted()
{
    const QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (runtime.isEmpty()) {
        return;
    }
    QFile note(runtime + u"/@DISTRO_ID@-desktop-started"_s);
    if (!note.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        qWarning("Could not note that the desktop started: %s", qPrintable(note.errorString()));
    }
}

// The picture of a user without one: the first letter of their name on one of
// the system's colours, the same as Settings > Users draws (its
// UsersPlan::initialOf and colorFor; keep them alike). Never one of KDE's
// stock avatars.
QImage initialAvatar(const QString &realName, const QString &userName)
{
    static const QList<QColor> palette = {
        QColor(u"#3F7F63"_s), QColor(u"#4F6F96"_s), QColor(u"#7A6399"_s), QColor(u"#9E5872"_s),
        QColor(u"#B04F38"_s), QColor(u"#A0602C"_s), QColor(u"#6F7338"_s),
    };
    quint32 hash = 5381;
    for (const QChar c : userName) {
        hash = hash * 33 + c.unicode();
    }
    QString letter = u"?"_s;
    for (const QString &text : {realName, userName}) {
        const auto it = std::find_if(text.cbegin(), text.cend(), [](QChar c) {
            return c.isLetterOrNumber();
        });
        if (it != text.cend()) {
            letter = QString(*it).toUpper();
            break;
        }
    }
    QImage image(512, 512, QImage::Format_ARGB32);
    QPainter painter(&image);
    painter.setRenderHint(QPainter::Antialiasing);
    painter.setRenderHint(QPainter::TextAntialiasing);
    painter.fillRect(image.rect(), palette.at(hash % palette.size()));
    QFont font(u"Source Sans 3"_s);
    font.setPixelSize(266);
    font.setWeight(QFont::DemiBold);
    painter.setFont(font);
    painter.setPen(QColor(0xF6, 0xEF, 0xE2));
    painter.drawText(image.rect(), Qt::AlignCenter, letter);
    painter.end();
    return image;
}

// Whether a picture is the initial-letter one earlier versions made, on a
// gradient: 512 by 512, with two opposite corners in one of these pairs.
bool isGradientInitial(const QString &path)
{
    static const QList<QPair<QColor, QColor>> pairs = {
        {QColor(u"#46D3A2"_s), QColor(u"#1F7F60"_s)},
        {QColor(u"#58A6F0"_s), QColor(u"#1C5BA8"_s)},
        {QColor(u"#AE8DF0"_s), QColor(u"#5E3AA8"_s)},
        {QColor(u"#F083B0"_s), QColor(u"#B03A6C"_s)},
        {QColor(u"#EE746F"_s), QColor(u"#A52E2A"_s)},
        {QColor(u"#F7A35E"_s), QColor(u"#B85A16"_s)},
        {QColor(u"#EFCB6A"_s), QColor(u"#A87E12"_s)},
    };
    const QImage image(path);
    if (image.size() != QSize(512, 512)) {
        return false;
    }
    const auto near = [](const QColor &a, const QColor &b) {
        return qAbs(a.red() - b.red()) < 4 && qAbs(a.green() - b.green()) < 4 && qAbs(a.blue() - b.blue()) < 4;
    };
    return std::any_of(pairs.cbegin(), pairs.cend(), [&](const auto &pair) {
        return near(image.pixelColor(0, 0), pair.first) && near(image.pixelColor(511, 511), pair.second);
    });
}

// A user without an avatar gets an initial-letter one: ~/.face and
// ~/.face.icon for KDE components, and the AccountsService icon for the login
// screen, which cannot read the home directory. An avatar the user already has
// is never touched, except the letter an earlier version drew.
void ensureDefaultAvatar()
{
    const QString face = QDir::homePath() + u"/.face"_s;
    const QString faceIcon = QDir::homePath() + u"/.face.icon"_s;
    if (!isGradientInitial(face) && (QFileInfo::exists(face) || QFileInfo(faceIcon).exists() || QFileInfo(faceIcon).isSymLink())) {
        return;
    }
    const QString userName = QString::fromLocal8Bit(qgetenv("USER"));

    auto bus = QDBusConnection::systemBus();
    auto find = QDBusMessage::createMethodCall(u"org.freedesktop.Accounts"_s,
                                               u"/org/freedesktop/Accounts"_s,
                                               u"org.freedesktop.Accounts"_s,
                                               u"FindUserByName"_s);
    find.setArguments({userName});
    const QDBusReply<QDBusObjectPath> user = bus.call(find, QDBus::Block, 2000);
    QString realName;
    if (user.isValid()) {
        auto get = QDBusMessage::createMethodCall(u"org.freedesktop.Accounts"_s,
                                                  user.value().path(),
                                                  u"org.freedesktop.DBus.Properties"_s,
                                                  u"Get"_s);
        get.setArguments({u"org.freedesktop.Accounts.User"_s, u"RealName"_s});
        const QDBusReply<QDBusVariant> name = bus.call(get, QDBus::Block, 2000);
        if (name.isValid()) {
            realName = name.value().variant().toString();
        }
    }
    if (!initialAvatar(realName, userName).save(face, "PNG")) {
        qWarning("Cannot write the default avatar to %s", qPrintable(face));
        return;
    }
    QFile::setPermissions(face, QFile::ReadOwner | QFile::WriteOwner | QFile::ReadGroup | QFile::ReadOther);
    QFile::link(u".face"_s, faceIcon);

    if (!user.isValid()) {
        qWarning("AccountsService: %s", qPrintable(user.error().message()));
        return;
    }
    auto setIcon = QDBusMessage::createMethodCall(u"org.freedesktop.Accounts"_s,
                                                  user.value().path(),
                                                  u"org.freedesktop.Accounts.User"_s,
                                                  u"SetIconFile"_s);
    setIcon.setArguments({face});
    bus.asyncCall(setIcon);
}

// Takes KWin's application menu button ("N") out of the window decorations'
// buttons, where an earlier shell put it. Nothing publishes menus any more.
void removeApplicationMenuButton()
{
    const auto config = KSharedConfig::openConfig(u"kwinrc"_s);
    KConfigGroup decoration = config->group(u"org.kde.kdecoration2"_s);
    bool changed = false;
    for (const char *key : {"ButtonsOnLeft", "ButtonsOnRight"}) {
        QString buttons = decoration.readEntry(key, QString());
        if (buttons.contains(u'N')) {
            decoration.writeEntry(key, buttons.remove(u'N'), KConfig::Notify);
            changed = true;
        }
    }
    if (changed) {
        decoration.sync();
        QDBusConnection::sessionBus().send(QDBusMessage::createSignal(u"/KWin"_s, u"org.kde.KWin"_s, u"reloadConfig"_s));
    }
}
}

int main(int argc, char **argv)
{
    // --help and --version answer without a display: a QApplication cannot
    // be created without one (Nightly 4, item 10), a QCoreApplication can.
    for (int i = 1; i < argc; ++i) {
        const QByteArray arg = argv[i];
        if (arg == "--help" || arg == "-h" || arg == "--version" || arg == "-v") {
            QCoreApplication info(argc, argv);
            info.setApplicationName(u"@DISTRO_ID@-shell"_s);
            info.setApplicationVersion(u"@DISTRO_VERSION@"_s);
            QCommandLineParser parser;
            parser.setApplicationDescription(u"@DISTRO_NAME@ desktop shell"_s);
            parser.addHelpOption();
            parser.addVersionOption();
            parser.process(info);
            return 0;
        }
    }
    // The shell's controls use the @DISTRO_NAME@ Quick Controls style of
    // the design module, as Settings does (ADR-0346, ADR-0350); set before
    // the QApplication, KDE's platform theme leaves it alone
    // (plasma-integration 6.3).
    QQuickStyle::setStyle(u"org.@DISTRO_ID@.controls"_s);
    // No Wayland reconnection for the shell (P0-7): when KWin restarts,
    // Qt 6.8 brings the windows back on a new connection, and the layer
    // surfaces sometimes come back with a buffer before their first
    // configure (a protocol error that ends the shell anyway), or with
    // objects of the old connection still in use (the render-thread crash
    // in wl_proxy_marshal_flags). The shell exits instead and systemd
    // starts it again on the new KWin within a second. The variable is
    // read once, while the application is created, and is put back for
    // the apps the shell starts.
    const QByteArray reconnect = qgetenv("QT_WAYLAND_RECONNECT");
    qunsetenv("QT_WAYLAND_RECONNECT");
    // A QApplication, not a QGuiApplication: the tray's menus are the
    // applications' menus as QMenu (ADR-0166).
    ShellApplication app(argc, argv);
    if (!reconnect.isNull()) {
        qputenv("QT_WAYLAND_RECONNECT", reconnect);
    }
    app.setApplicationName(u"@DISTRO_ID@-shell"_s);
    app.setDesktopFileName(u"@DISTRO_ID@-shell"_s);
    app.setQuitOnLastWindowClosed(false);
    KLocalizedString::setApplicationDomain("@DISTRO_ID@-shell");
    app.setApplicationVersion(u"@DISTRO_VERSION@"_s);
    // Every way out of main waits for the font warm-up below: the fonts
    // and the font database it uses go away with the application.
    struct WarmupWait {
        ~WarmupWait()
        {
            QThreadPool::globalInstance()->waitForDone();
        }
    } warmupWait;
    // libnotificationmanager gives the notification and job server names to
    // the process marked as D-Bus master (plasmashell in a Plasma session).
    app.setProperty("_plasma_dbus_master", true);

    // The systemd unit waits for this name (Type=dbus). It is also the name
    // KWin, powerdevil and plasma-pa call for on-screen displays.
    if (!QDBusConnection::sessionBus().registerService(u"org.kde.plasmashell"_s)) {
        qCritical("Cannot own org.kde.plasmashell: is plasmashell running?");
        return 1;
    }

    // Only the shell that runs (it owns the name above). The first text the
    // QML draws loads the fonts (FreeType, HarfBuzz):
    // the shell's probe caught 245 to 582 ms of main thread blocks there on
    // the first start after login (docs/research/nightly3-foundations-perf.md
    // 3.2). A worker thread draws the shell's two families in their weights
    // while the main thread sets up D-Bus, KRunner and the models, so the
    // font files and the font database are warm when the first frame is laid
    // out. Text drawn on a QImage is supported off the GUI thread.
    QThreadPool::globalInstance()->start([] {
        QImage canvas(64, 64, QImage::Format_ARGB32_Premultiplied);
        QPainter painter(&canvas);
        const QString sample = u"AaBbCcDdEeFfGgHhIiJjKkLlMmNnOoPpQqRrSsTtUuVvWwXxYyZz 0123456789:.,%/-\u00e0\u00e8\u00e9\u00ec\u00f2\u00f9"_s;
        for (const QString &family : {u"Source Sans 3"_s, u"Geist Mono"_s}) {
            for (const QFont::Weight weight : {QFont::Normal, QFont::Medium, QFont::DemiBold}) {
                QFont font(family);
                font.setWeight(weight);
                font.setPixelSize(13);
                painter.setFont(font);
                painter.drawText(0, 32, sample);
            }
        }
    });
    // Our own name, for the services Settings calls (the clipboard history).
    QDBusConnection::sessionBus().registerService(u"org.@DISTRO_ID@.Shell"_s);

    ensureDefaultAvatar();

    // In the X11 session the layer-shell surfaces become EWMH windows
    // (ADR-0219).
    std::unique_ptr<X11ShellWindows> x11Windows;
    if (X11ShellWindows::isActive()) {
        x11Windows = std::make_unique<X11ShellWindows>();
    }

    ShellSettings settings;
    ShellSurface shellSurface;
    ScreenGuard screenGuard;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "Settings", &settings);
    TrayMenus trayMenus;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "TrayMenus", &trayMenus);
    // The taskbar has no global menu (ADR-0898): earlier shells added the
    // application menu button to the window decorations.
    removeApplicationMenuButton();
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "ShellSurface", &shellSurface);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "ScreenGuard", &screenGuard);
    NetworkStatus networkStatus;
    // The power mode (Power saver, Balanced, Performance) from the daemon on
    // the system bus (ADR-0945).
    PowerProfile powerProfile;
    BatteryStatus batteryStatus(&powerProfile);
    BluetoothBattery bluetoothBattery;
    // The batteries of mice, keyboards, controllers, headsets and phones
    // (ADR-0937), from UPower, listed with the Bluetooth levels.
    PowerDevices powerDevices;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "NetworkStatus", &networkStatus);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "BatteryStatus", &batteryStatus);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "PowerProfile", &powerProfile);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "BluetoothBatteries", &bluetoothBattery);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "PowerDevices", &powerDevices);
    // Each display gets a 100/125/150/200% default scale once (ADR-0163).
    DisplayScale displayScale;
    SystemStats systemStats;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "SystemStats", &systemStats);
#ifdef BUILD_ASSISTANT
    AskClient askClient;
#endif
    AudioControl audioControl;
    AppAudio appAudio;
    AppMixer appMixer(&appAudio);
    BrightnessControl brightnessControl;
    MediaPlayer mediaPlayer;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "AudioControl", &audioControl);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "AppAudio", &appAudio);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "AppMixer", &appMixer);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "BrightnessControl", &brightnessControl);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "MediaPlayer", &mediaPlayer);
    // Island v2 (ADR-0498 to ADR-0500): the queue of the player, Keep
    // awake, the timer and the artwork's accent.
    MediaQueue mediaQueue(&mediaPlayer);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "MediaQueue", &mediaQueue);
    KeepAwake keepAwake(nullptr, QDBusConnection::sessionBus(), KeepAwake::sessionOptions());
    const auto tellBattery = [&batteryStatus, &keepAwake] {
        keepAwake.setBattery(batteryStatus.present() && !batteryStatus.pluggedIn(), batteryStatus.percent());
    };
    QObject::connect(&batteryStatus, &BatteryStatus::changed, &keepAwake, tellBattery);
    tellBattery();
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "KeepAwake", &keepAwake);
    ShowDesktop showDesktop;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "ShowDesktop", &showDesktop);
    // The short sounds: devices, the charger.
    SystemSounds systemSounds;
    KeyboardControl keyboardControl;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "KeyboardControl", &keyboardControl);
    IslandTimer islandTimer;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "IslandTimer", &islandTimer);
    // The stopwatch and the files kept, shared by the Island and the taskbar.
    AgentActivity agentActivity(AgentActivity::sessionOptions());
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "Agents", &agentActivity);
    Stopwatch stopwatch;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "Stopwatch", &stopwatch);
    FileShelf fileShelf;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "FileShelf", &fileShelf);
    TaskbarPlace taskbarPlace;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "TaskbarPlace", &taskbarPlace);
    TimeZoneWatcher timeZoneWatcher;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "TimeZoneWatcher", &timeZoneWatcher);
    qmlRegisterType<ArtworkAccent>("ShellPrivate", 1, 0, "ArtworkAccent");
    qmlRegisterType<KRunner::ResultsModel>("ShellPrivate", 1, 0, "ResultsModel");
    qmlRegisterType<GlassArea>("ShellPrivate", 1, 0, "GlassArea");
    qmlRegisterType<PointerWatcher>("ShellPrivate", 1, 0, "PointerWatcher");
    qmlRegisterType<DesktopModel>("ShellPrivate", 1, 0, "DesktopModel");
    qmlRegisterType<SpotlightFilter>("ShellPrivate", 1, 0, "SpotlightFilter");
    qmlRegisterType<BackdropBand>("ShellPrivate", 1, 0, "BackdropBand");
    qmlRegisterType<SpectrumBars>("ShellPrivate", 1, 0, "SpectrumBars");
    DesktopFiles desktopFiles;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "DesktopFiles", &desktopFiles);
    DesktopPrefs desktopPrefs;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "DesktopPrefs", &desktopPrefs);
    DesktopActions desktopActions;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "DesktopActions", &desktopActions);
    DesktopShortcuts desktopShortcuts;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "DesktopShortcuts", &desktopShortcuts);
    SessionControl sessionControl;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "SessionControl", &sessionControl);
    // Ctrl+Alt+Esc and the memory pressure policy (Nightly 3, Block 2 items 3, 4).
    MemoryGuard memoryGuard;
    memoryGuard.registerShortcut();
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "MemoryGuard", &memoryGuard);
    UnresponsiveWindows unresponsiveWindows;
    unresponsiveWindows.start();
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "Unresponsive", &unresponsiveWindows);
    IslandService islandService;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "IslandService", &islandService);
    BatteryAlert batteryAlert;
    WebDownloads webDownloads(QStandardPaths::writableLocation(QStandardPaths::DownloadLocation));
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "WebDownloads", &webDownloads);
    const auto warnBattery = [&batteryStatus, &batteryAlert, &islandService] {
        batteryAlert.update(batteryStatus.percent(), batteryStatus.present() && !batteryStatus.pluggedIn(), batteryStatus.health(), islandService.lowBatteryLevel());
    };
    QObject::connect(&batteryStatus, &BatteryStatus::changed, &batteryAlert, warnBattery);
    // Status icons of applications (ADR-0355).
    TrayHost trayHost;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "Tray", &trayHost);
    LockState lockState;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "LockState", &lockState);
    DndSchedule dndSchedule;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "DndSchedule", &dndSchedule);
    CanopyLight canopyLight;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "CanopyLight", &canopyLight);
    NightLight nightLight;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "NightLight", &nightLight);
    Tiling tiling;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "Tiling", &tiling);
    DesktopWidgets desktopWidgets;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "DesktopWidgets", &desktopWidgets);
    CalendarEvents calendarEvents;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "Calendar", &calendarEvents);
    TaskbarWidgetStore taskbarWidgets(TaskbarWidgetStore::sessionOptions());
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "TaskbarWidgets", &taskbarWidgets);
    // A weather widget taken off the bar leaves the weather off, unless a
    // desktop still shows it.
    QObject::connect(&taskbarWidgets, &TaskbarWidgetStore::idsChanged, &desktopWidgets,
                     [&desktopWidgets, &taskbarWidgets, had = taskbarWidgets.ids().contains(u"weather"_s)]() mutable {
                         const bool has = taskbarWidgets.ids().contains(u"weather"_s);
                         if (had && !has) {
                             desktopWidgets.pruneWeather();
                         }
                         had = has;
                     });
    NotificationLog notificationLog;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "NotificationLog", &notificationLog);
    UpdatesStatus updatesStatus;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "UpdatesStatus", &updatesStatus);
    UpdatesNotifier updatesNotifier(&updatesStatus);
    qmlRegisterUncreatableType<KRunner::RunnerManager>("ShellPrivate", 1, 0, "RunnerManager", u"Created by the shell"_s);
    SpotlightEngine spotlightEngine;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "SpotlightEngine", &spotlightEngine);
    Screenshot screenshot;
    QObject::connect(&screenshot, &Screenshot::captured, &systemSounds, [] {
        SystemSounds::play(u"screen-capture"_s);
    });
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "Screenshot", &screenshot);
    // The Record side of the capture bar.
    ScreenRecorder screenRecorder(islandService.captureWatcher(), [&islandService] {
        return islandService.defaultMicrophone();
    });
    islandService.setScreenRecorder(&screenRecorder);
    screenshot.setScreenRecorder(&screenRecorder);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "ScreenRecorder", &screenRecorder);
    // The steps the video program announces while the shell records.
    notificationLog.setIgnored([&screenRecorder](const QString &desktopEntry) {
        return screenRecorder.busy() && desktopEntry == u"org.kde.spectacle"_s;
    });
    // The Super key on its own (the global shortcut daemon reports it).
    SuperKey superKey;
    superKey.exportOnBus();
    superKey.registerShortcut();
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "SuperKey", &superKey);
    // Where the active window is, for Quick Look (item 12).
    ActiveWindow activeWindow;
    activeWindow.exportOnBus();
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "ActiveWindow", &activeWindow);
    // Super+1 to Super+9: the applications of the dock by position.
    DockShortcuts dockShortcuts;
    dockShortcuts.registerShortcuts();
    dockShortcuts.applySwitcherDefaults();
    dockShortcuts.applyMinimizeDefault();
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "DockShortcuts", &dockShortcuts);
    ClipboardHistory clipboardHistory;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "ClipboardHistory", &clipboardHistory);
    EmojiModel emojiModel;
    QDBusConnection::sessionBus().registerObject(u"/Emoji"_s, &emojiModel, QDBusConnection::ExportScriptableInvokables);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "EmojiModel", &emojiModel);
    AppsModel appsModel;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "AppsModel", &appsModel);
    LaunchpadModel launchpadModel(&appsModel);
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "LaunchpadModel", &launchpadModel);
    UnityBadges unityBadges;
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "UnityBadges", &unityBadges);
    // The actions menu: what the features offer, in the user's order
    // (ADR-0461). Other processes reach it as org.@DISTRO_ID@.Shell /Actions.
    ActionRegistry actionRegistry;
    actionRegistry.exportOnBus();
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "Actions", &actionRegistry);
    // "Restart into Windows" (ADR-0481): the system menu, Search and the
    // action "restart-other-system", shown only when another system is
    // found.
    OtherSystems otherSystems;
    otherSystems.exportOnBus();
    qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "OtherSystems", &otherSystems);
    const auto otherSystemAction = [&actionRegistry, &otherSystems] {
        const QVariantList systems = otherSystems.systems();
        const QString name = systems.isEmpty() ? QString() : systems.constFirst().toMap().value(u"name"_s).toString();
        actionRegistry.setStateFrom(u"restart-other-system"_s,
                                    !name.isEmpty(),
                                    name.isEmpty() ? QString() : i18nc("@action:inmenu %1 is another operating system, e.g. Windows", "Restart into %1…", name),
                                    QString());
    };
    otherSystemAction();
    QObject::connect(&otherSystems, &OtherSystems::systemsChanged, &actionRegistry, otherSystemAction);

    // make perf's main thread and input latency probe (ADR-0172), off
    // unless the shell.perf logging category is enabled.
    PerfProbe::installIfEnabled(&app);

    // The list of installed applications is made current before anything
    // reads it: after an update the shell started while it was being rebuilt
    // and did not know that open windows belong to the pinned icons, which
    // then stood twice in the bar.
    KSycoca::self()->ensureCacheValid();

    QQmlApplicationEngine engine;
    // Memory runs short: what the shell can make again is let go (the
    // pictures it cached, unused graphics of its windows, compiled QML no
    // surface uses any more) and the freed heap goes back to the system.
    QObject::connect(&memoryGuard, &MemoryGuard::lowMemoryChanged, &engine, [&memoryGuard, &engine] {
        if (!memoryGuard.lowMemory()) {
            return;
        }
        QPixmapCache::clear();
        for (QWindow *window : QGuiApplication::topLevelWindows()) {
            if (auto *quick = qobject_cast<QQuickWindow *>(window)) {
                quick->releaseResources();
            }
        }
        engine.collectGarbage();
        engine.trimComponentCache();
        malloc_trim(0);
        qInfo("memory guard: caches of the shell released");
    });
#ifdef BUILD_ASSISTANT
    engine.rootContext()->setContextProperty(u"ShellAskClient"_s, &askClient);
#else
    engine.rootContext()->setContextProperty(u"ShellAskClient"_s, static_cast<QObject *>(nullptr));
#endif
    // QML reaches local files only: no picture named by an application
    // makes the shell connect anywhere (ADR-0500).
    LocalOnlyNetworkFactory localOnlyNetwork;
    engine.setNetworkAccessManagerFactory(&localOnlyNetwork);
    KLocalization::setupLocalizedContext(&engine);
    engine.addImageProvider(u"blurred"_s, new BlurredImageProvider);
    engine.addImageProvider(u"rounded"_s, new RoundedImageProvider);
    engine.addImageProvider(u"tray"_s, trayHost.imageProvider());
    // The black curtain of the session start goes on screen before any
    // other surface, so the desktop appears out of black in one piece
    // (ADR-0164). Without animations there is no curtain and no wait.
    engine.loadFromModule("ShellQml", "StartupCurtains");
    const qsizetype curtainRoots = engine.rootObjects().size();
    {
        QEventLoop loop;
        auto pending = std::make_shared<int>(0);
        for (QWindow *window : QGuiApplication::topLevelWindows()) {
            auto quickWindow = qobject_cast<QQuickWindow *>(window);
            if (!quickWindow || !quickWindow->isVisible()) {
                continue;
            }
            ++*pending;
            QObject::connect(
                quickWindow,
                &QQuickWindow::frameSwapped,
                &loop,
                [pending, &loop] {
                    if (--*pending == 0) {
                        loop.quit();
                    }
                },
                Qt::SingleShotConnection);
        }
        if (*pending > 0) {
            QTimer::singleShot(500, &loop, &QEventLoop::quit);
            loop.exec();
        }
    }
    engine.loadFromModule("ShellQml", "Shell");
    if (engine.rootObjects().size() <= curtainRoots) {
        qCritical("The shell failed to load");
        return 1;
    }
    reportDesktopReady();

    // The start-up time of make smoke's performance check (ADR-0158) ends
    // when every surface shown at start has put its first frame on screen.
    {
        auto pending = std::make_shared<int>(0);
        for (QWindow *window : QGuiApplication::topLevelWindows()) {
            auto quickWindow = qobject_cast<QQuickWindow *>(window);
            if (!quickWindow || !quickWindow->isVisible() || quickWindow->objectName() == QLatin1String("startupCurtain")) {
                continue;
            }
            ++*pending;
            auto connection = std::make_shared<QMetaObject::Connection>();
            *connection = QObject::connect(quickWindow, &QQuickWindow::frameSwapped, quickWindow, [pending, connection] {
                QObject::disconnect(*connection);
                if (--*pending == 0) {
                    qInfo("desktop shown");
                    noteDesktopStarted();
                    for (QWindow *window : QGuiApplication::topLevelWindows()) {
                        if (window->objectName() == QLatin1String("startupCurtain")) {
                            QMetaObject::invokeMethod(window, "lift");
                        }
                    }
                }
            });
        }
        if (*pending == 0) {
            noteDesktopStarted();
        }
    }

    // Start-up allocates and frees a lot (QML, icons, runners): give the
    // freed memory back once the surfaces are up (ADR-0137).
    QTimer::singleShot(10000, [] {
        malloc_trim(0);
    });

    return app.exec();
}
