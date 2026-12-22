/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigGroup>
#include <KConfigWatcher>
#include <KSharedConfig>
#include <QHash>
#include <QObject>
#include <QStringList>
#include <QThreadPool>
#include <QTimer>
#include <QUrl>
#include <QVariant>

#include "sunclock.h"

// Persistent shell settings. The dock's are stored in the shell's KConfig
// file (~/.config/@DISTRO_ID@-shellrc); the wallpaper's in the shared
// @DISTRO_ID@rc [Wallpaper], which System Settings and the Welcome app
// write with change notification, so a change there shows at once
// (ADR-0130).
class ShellSettings : public QObject
{
    Q_OBJECT
    // Pinned applications in dock order, as TasksModel launcher URLs.
    Q_PROPERTY(QStringList launchers READ launchers WRITE setLaunchers NOTIFY launchersChanged)
    // The dock's settings (ADR-0188), from @DISTRO_ID@rc [Dock], which
    // Settings and the Welcome app write with change notification:
    // icon size in logical pixels (IconSize, 40 to 96); how much icons grow
    // under the pointer (Magnification, 1 is off, up to 2); the dock hides
    // until the pointer touches its edge (AutoHide); a dot under running
    // applications (Indicators); a launching application's icon bounces
    // (LaunchAnimation).
    Q_PROPERTY(int dockIconSize READ dockIconSize NOTIFY dockChanged)
    // How much icons grow under the pointer, 1 (off, the default) to 2.
    Q_PROPERTY(qreal dockMagnification READ dockMagnification NOTIFY dockChanged)
    Q_PROPERTY(bool dockAutoHide READ dockAutoHide NOTIFY dockChanged)
    // The edge of the screen the taskbar is on: "bottom" (the default),
    // "top", "left" or "right" (@DISTRO_ID@rc [Taskbar] Position, ADR-0898).
    Q_PROPERTY(QString taskbarPosition READ taskbarPosition NOTIFY taskbarChanged)
    // The taskbar's choices (Settings > Taskbar, @DISTRO_ID@rc [Taskbar]):
    // what the logo at the start of the bar opens ("appmenu", the default,
    // "launcher" or "spotlight"); whether the bar joins its edge under a
    // maximized or full-screen window.
    Q_PROPERTY(QString taskbarLogoOpens READ taskbarLogoOpens NOTIFY taskbarChanged)
    Q_PROPERTY(bool taskbarAttach READ taskbarAttach NOTIFY taskbarChanged)
    // The taskbar always spans the screen, against its edges (Settings > Taskbar > Snap to screen edges).
    Q_PROPERTY(bool taskbarSnap READ taskbarSnap NOTIFY taskbarChanged)
    // Recent files in the App menu, from Settings > Privacy (@DISTRO_ID@rc
    // [Privacy] AppMenuRecentFiles, on by default). The list is read from
    // this computer only (recently-used.xbel).
    Q_PROPERTY(bool appMenuRecentFiles READ appMenuRecentFiles NOTIFY taskbarChanged)
    // The applications' icons in the centre, or at the start of the bar.
    Q_PROPERTY(bool dockTaskbarCentered READ dockTaskbarCentered NOTIFY dockChanged)
    // Minimized windows go into their application's icon; otherwise they
    // get tiles of their own before the Trash (ADR-0377).
    Q_PROPERTY(bool dockMinimizeIntoApp READ dockMinimizeIntoApp NOTIFY dockChanged)
    Q_PROPERTY(bool dockIndicators READ dockIndicators NOTIFY dockChanged)
    Q_PROPERTY(bool dockLaunchAnimation READ dockLaunchAnimation NOTIFY dockChanged)
    // The wheel over an icon changes that application's volume and the
    // middle button mutes it (AppVolume, on by default; Whisper, ADR-0475).
    Q_PROPERTY(bool dockAppVolume READ dockAppVolume NOTIFY dockChanged)
    // Recently opened applications that are neither pinned nor running
    // show in their own section (RecentApps, off as on macOS); the list of
    // the last opened ones, newest first, is kept in the shell's own file.
    Q_PROPERTY(bool dockRecentApps READ dockRecentApps NOTIFY dockChanged)
    Q_PROPERTY(QStringList recentApps READ recentApps NOTIFY recentAppsChanged)
    // "fullscreen" (the default) or "panel", the dock panel (ADR-0176),
    // from @DISTRO_ID@rc [Launcher] Style.
    Q_PROPERTY(QString launcherStyle READ launcherStyle NOTIFY launcherStyleChanged)
    // The taskbar on every screen (default) or only on the main one
    // (@DISTRO_ID@rc [Displays] PanelsOnAllScreens, ADR-0225).
    Q_PROPERTY(bool panelsOnAllScreens READ panelsOnAllScreens NOTIFY displaysChanged)
    // The taskbar's status area (Settings > Taskbar; the keys keep their
    // first group, @DISTRO_ID@rc [TopBar]): the battery's percentage
    // (ShowBatteryPercent, on), the seconds in the clock (ShowSeconds, off)
    // and the date beside the time (ShowDate, on).
    Q_PROPERTY(bool topBarBatteryPercent READ topBarBatteryPercent NOTIFY clockChanged)
    Q_PROPERTY(bool topBarClockSeconds READ topBarClockSeconds NOTIFY clockChanged)
    Q_PROPERTY(bool topBarShowDate READ topBarShowDate NOTIFY clockChanged)
    // Applications whose notifications stay off the lock screen
    // (@DISTRO_ID@rc [Notifications] HiddenOnLockScreen, desktop entries).
    Q_PROPERTY(QStringList notificationsHiddenOnLockScreen READ notificationsHiddenOnLockScreen NOTIFY notificationsChanged)
    // The controls of the Control Center that show, in order, as
    // [{ id, size, sizes }], and the hidden ones (@DISTRO_ID@rc
    // [ControlCenter] Layout, controllayout.h).
    Q_PROPERTY(QVariantList controlCenterLayout READ controlCenterLayout NOTIFY controlCenterChanged)
    Q_PROPERTY(QVariantList controlCenterHidden READ controlCenterHidden NOTIFY controlCenterChanged)
    // Wallpaper: an image file or a wallpaper package directory.
    Q_PROPERTY(QString wallpaper READ wallpaper WRITE setWallpaper NOTIFY wallpaperChanged)
    // Follow the light or dark theme, or show wallpaperDarkVariant: the
    // light or dark version, or by the time of day ("auto": dark from
    // sunset to sunrise where the computer is).
    Q_PROPERTY(bool wallpaperMatchTheme READ wallpaperMatchTheme NOTIFY wallpaperChanged)
    Q_PROPERTY(bool wallpaperDarkVariant READ wallpaperDarkVariant NOTIFY wallpaperChanged)
    // Fill, Fit or Center.
    Q_PROPERTY(QString wallpaperFillMode READ wallpaperFillMode NOTIFY wallpaperChanged)

public:
    explicit ShellSettings(QObject *parent = nullptr);
    ~ShellSettings() override;

    QStringList launchers() const;
    void setLaunchers(const QStringList &launchers);

    int dockIconSize() const;
    qreal dockMagnification() const;
    bool dockAutoHide() const;
    QString taskbarPosition() const;
    QString taskbarLogoOpens() const;
    bool taskbarAttach() const;
    bool taskbarSnap() const;
    bool appMenuRecentFiles() const;
    bool dockTaskbarCentered() const;
    bool dockMinimizeIntoApp() const;
    bool dockIndicators() const;
    bool dockLaunchAnimation() const;
    bool dockAppVolume() const;
    bool dockRecentApps() const;
    QStringList recentApps() const;
    // Records that an application, by desktop id with or without
    // ".desktop", was opened.
    Q_INVOKABLE void noteOpened(const QString &appId);
    QString launcherStyle() const;
    bool panelsOnAllScreens() const;
    bool topBarBatteryPercent() const;
    bool topBarClockSeconds() const;
    bool topBarShowDate() const;
    QVariantList controlCenterLayout() const;
    QVariantList controlCenterHidden() const;
    // The editor of the Control Center; each change is saved at once.
    Q_INVOKABLE void moveControl(const QString &id, int to);
    Q_INVOKABLE void setControlSize(const QString &id, const QString &size);
    Q_INVOKABLE void addControl(const QString &id);
    Q_INVOKABLE void removeControl(const QString &id);
    Q_INVOKABLE void resetControls();
    // Where controls of the given order and sizes stand on the four-column
    // grid, as [{ id, size, row, column, span }].
    Q_INVOKABLE QVariantList packControls(const QVariantList &controls, bool stretch) const;
    QStringList notificationsHiddenOnLockScreen() const;

    QString wallpaper() const;
    void setWallpaper(const QString &wallpaper);
    bool wallpaperMatchTheme() const;
    bool wallpaperDarkVariant() const;
    QString wallpaperFillMode() const;

    // The image to show on a screen of the given size. For a wallpaper
    // package, picks the image whose size is closest to the screen, from
    // the dark variant when the theme is dark (themeDark) and the wallpaper
    // follows it, or when the dark variant is chosen, and it exists.
    Q_INVOKABLE QUrl wallpaperImage(int width, int height, bool themeDark) const;
    // The same picture blurred by a radius in screen pixels, small, for an
    // Image that scales it up (BlurredImageProvider); empty without one.
    Q_INVOKABLE QUrl blurredWallpaper(int width, int height, bool themeDark, int radius) const;

    // The lock screen (kscreenlocker's image wallpaper plugin, drawn under
    // our lock screen QML) shows the picture chosen in Settings > Wallpaper
    // (@DISTRO_ID@rc [Wallpaper] LoginBackground: Rings when unset, "desktop"
    // for the desktop's picture, or a wallpaper package): the shell writes
    // the image it shows to kscreenlockerrc (ADR-0148) and gives the same
    // picture to the login screen through a polkit helper (ADR-0611).
    Q_INVOKABLE void setLockScreenWallpaper(const QUrl &image, const QString &fillMode);

    // Average relative luminance (0 to 1) of an image, for the contrast of
    // Selvara Glass over the wallpaper (ADR-0134). Cached per file.
    Q_INVOKABLE qreal imageLuminance(const QUrl &image) const;

Q_SIGNALS:
    void launchersChanged();
    void dockChanged();
    void taskbarChanged();
    void recentAppsChanged();
    void launcherStyleChanged();
    void displaysChanged();
    void clockChanged();
    void controlCenterChanged();
    void notificationsChanged();
    void wallpaperChanged();

private:
    KConfigGroup m_dock;
    KSharedConfig::Ptr m_shared;
    // Applies a change of the Control Center's arrangement and saves it.
    template<typename Change>
    void changeControls(Change &&change);
    KConfigGroup m_wallpaper;
    // Day and night for the "day and night" wallpaper.
    SunClock m_sun;
    KConfigWatcher::Ptr m_sharedWatcher;
    KConfigWatcher::Ptr m_globalsWatcher;
    mutable QHash<QString, qreal> m_luminance;

    // A rotating wallpaper (Settings > Wallpaper, @DISTRO_ID@rc [Wallpaper]):
    // Rotation is "off", "hourly" or "daily"; RotationSource is "collection"
    // (the wallpapers @DISTRO_NAME@ ships) or "folder" (RotationFolder, the
    // pictures in it); RotationIndex and RotationChangedAt (seconds since
    // the epoch) remember where the rotation is, across restarts. The picture
    // that is up is wallpaper(); each change is the cross-fade of the
    // wallpaper surface.
    QString rotationPicture() const;
    void scheduleRotation();
    void rotate();
    QTimer m_rotationTimer;

    // The login screen's picture (ADR-0611): handed to the privileged helper
    // when it is not the one already applied.
    void applyLoginBackdrop(const QUrl &backdrop, bool theDefault);
    void runLoginHelper(const QStringList &arguments, const QString &applied);
    // Gives the login screen, which runs before anyone's settings can be
    // read, the accent chosen here.
    void applyLoginAccent();
    QUrl loginPackageBackdrop(const QString &package) const;
    QString m_loginPending;
    QStringList m_loginPendingArguments;
    bool m_loginBusy = false;
    QThreadPool m_loginImagePool;
};
