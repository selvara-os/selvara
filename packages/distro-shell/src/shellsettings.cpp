/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "shellsettings.h"

#include "controllayout.h"

#include "blurredimageprovider.h"

#include <algorithm>

#include <KApplicationTrader>
#include <KService>
#include <KSycoca>

#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QImageWriter>
#include <QProcess>
#include <QColor>
#include <QTimer>
#include <QFile>
#include <QDebug>
#include <QSaveFile>
#include <QStandardPaths>

#include <cmath>
#include <QRegularExpression>

#include <limits>
#include <utility>

using namespace Qt::StringLiterals;

namespace
{
// The terminal pin follows the default terminal (kdeglobals [General]
// TerminalService): Alacritty, or Konsole where the graphics cannot run it.
QStringList defaultLaunchers()
{
    const QString terminal = KSharedConfig::openConfig(u"kdeglobals"_s)->group(u"General"_s).readEntry("TerminalService", u"org.kde.konsole.desktop"_s);
    // After the launcher button, before the Trash (ADR-0218): Files, the
    // browser chosen in the installer, Store, Settings, the terminal, Mail.
    return {
        u"applications:org.kde.dolphin.desktop"_s,
        u"preferred://browser"_s,
        u"applications:@DISTRO_ID@-store.desktop"_s,
        u"applications:@DISTRO_ID@-settings.desktop"_s,
        u"applications:"_s + terminal,
        u"applications:thunderbird.desktop"_s,
    };
}

// The system default comes from /etc/xdg/@DISTRO_ID@rc (@DISTRO_ID@-design);
// this one applies only when that file is missing.
const QString fallbackWallpaper = u"/usr/share/wallpapers/@DISTRO_ID@-rings"_s;

// The pictures a rotating wallpaper goes through, in a fixed order: the
// wallpapers of the collection (the packages named after the system in the
// wallpaper folders) or the images in the user's folder.
QStringList rotationPictures(const KConfigGroup &wallpaper)
{
    QStringList pictures;
    if (wallpaper.readEntry("RotationSource", u"collection"_s) == u"folder"_s) {
        const QDir folder(wallpaper.readEntry("RotationFolder", QString()));
        const auto files = folder.entryInfoList({u"*.jpg"_s, u"*.jpeg"_s, u"*.png"_s, u"*.webp"_s}, QDir::Files | QDir::Readable, QDir::Name | QDir::IgnoreCase);
        for (const QFileInfo &file : files) {
            pictures.append(file.absoluteFilePath());
        }
        return pictures;
    }
    const auto roots = QStandardPaths::locateAll(QStandardPaths::GenericDataLocation, u"wallpapers"_s, QStandardPaths::LocateDirectory);
    for (const QString &root : roots) {
        const auto packages = QDir(root).entryInfoList({u"@DISTRO_ID@-*"_s}, QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
        for (const QFileInfo &package : packages) {
            if (QDir(package.absoluteFilePath() + u"/contents/images"_s).exists() && !pictures.contains(package.absoluteFilePath())) {
                pictures.append(package.absoluteFilePath());
            }
        }
    }
    return pictures;
}

// The seconds between two changes, or 0 when the wallpaper stays.
qint64 rotationPeriod(const KConfigGroup &wallpaper)
{
    const QString mode = wallpaper.readEntry("Rotation", u"off"_s);
    return mode == u"hourly"_s ? 3600 : mode == u"daily"_s ? 86400 : 0;
}

QString closestImage(const QString &directory, int width, int height)
{
    static const QRegularExpression sizeName(u"^(\\d+)x(\\d+)\\.(png|jpg|jpeg|svg|webp)$"_s);
    QString best;
    qint64 bestScore = std::numeric_limits<qint64>::max();
    const auto entries = QDir(directory).entryList(QDir::Files, QDir::Name);
    for (const QString &entry : entries) {
        const auto match = sizeName.match(entry);
        if (!match.hasMatch()) {
            continue;
        }
        const qint64 w = match.captured(1).toLongLong();
        const qint64 h = match.captured(2).toLongLong();
        // Prefer images at least as large as the screen, then the closest.
        const qint64 score = qAbs(w * h - qint64(width) * height) + ((w < width || h < height) ? qint64(1) << 40 : 0);
        if (score < bestScore) {
            bestScore = score;
            best = directory + u'/' + entry;
        }
    }
    return best;
}
}

ShellSettings::ShellSettings(QObject *parent)
    : QObject(parent)
    , m_dock(KSharedConfig::openConfig(), u"Dock"_s)
    , m_shared(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
    , m_wallpaper(m_shared, u"Wallpaper"_s)
    , m_sharedWatcher(KConfigWatcher::create(m_shared))
    , m_globalsWatcher(KConfigWatcher::create(KSharedConfig::openConfig(u"kdeglobals"_s)))
{
    m_loginImagePool.setMaxThreadCount(1);
    connect(&m_sun, &SunClock::nightChanged, this, [this] {
        if (!wallpaperMatchTheme() && m_wallpaper.readEntry("Variant", u"dark"_s) == u"auto"_s) {
            Q_EMIT wallpaperChanged();
        }
    });
    // Once the session has settled, and after each change of the accent.
    QTimer::singleShot(8000, this, &ShellSettings::applyLoginAccent);
    connect(m_sharedWatcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"Appearance"_s) {
            applyLoginAccent();
        }
        if (group.name() == u"Wallpaper"_s) {
            scheduleRotation();
            Q_EMIT wallpaperChanged();
        } else if (group.name() == u"Launcher"_s) {
            Q_EMIT launcherStyleChanged();
        } else if (group.name() == u"Dock"_s) {
            Q_EMIT dockChanged();
        } else if (group.name() == u"Taskbar"_s || group.name() == u"Privacy"_s) {
            Q_EMIT taskbarChanged();
        } else if (group.name() == u"Displays"_s) {
            Q_EMIT displaysChanged();
        } else if (group.name() == u"TopBar"_s) {
            Q_EMIT clockChanged();
        } else if (group.name() == u"ControlCenter"_s) {
            Q_EMIT controlCenterChanged();
        } else if (group.name() == u"Notifications"_s) {
            Q_EMIT notificationsChanged();
        }
    });
    // A rotating wallpaper changes when its time is up.
    m_rotationTimer.setSingleShot(true);
    m_rotationTimer.setTimerType(Qt::VeryCoarseTimer);
    connect(&m_rotationTimer, &QTimer::timeout, this, &ShellSettings::rotate);
    scheduleRotation();
    // Installing or removing an application updates the dock's pins.
    connect(KSycoca::self(), &KSycoca::databaseChanged, this, &ShellSettings::launchersChanged);
    // A new default terminal moves the dock's terminal pin, unless the user
    // arranged the pins.
    connect(m_globalsWatcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group, const QByteArrayList &names) {
        if (group.name() == u"General"_s && names.contains("TerminalService") && !m_dock.hasKey("Launchers")) {
            Q_EMIT launchersChanged();
        }
    });
}

ShellSettings::~ShellSettings()
{
    // Image plugins must remain alive while a backdrop is being converted.
    // Discard requests that have not started once the shell is closing.
    m_loginImagePool.clear();
    m_loginImagePool.waitForDone();
}

QStringList ShellSettings::launchers() const
{
    // Only applications that are installed (Davide, 2026-11-12): a pin of a
    // removed application, or the browser slot with no browser, does not
    // show; it comes back when the application is installed (KSycoca).
    const QStringList stored = m_dock.readEntry("Launchers", defaultLaunchers());
    QStringList installed;
    for (const QString &launcher : stored) {
        if (launcher.startsWith(u"applications:"_s)) {
            if (!KService::serviceByStorageId(launcher.mid(13))) {
                continue;
            }
        } else if (launcher == u"preferred://browser"_s) {
            if (!KApplicationTrader::preferredService(u"x-scheme-handler/https"_s)) {
                continue;
            }
        } else if (launcher.startsWith(u"file:"_s) && !QFileInfo::exists(QUrl(launcher).toLocalFile())) {
            continue;
        }
        installed.append(launcher);
    }
    return installed;
}

void ShellSettings::setLaunchers(const QStringList &launchers)
{
    if (launchers == this->launchers()) {
        return;
    }
    m_dock.writeEntry("Launchers", launchers);
    m_dock.sync();
    Q_EMIT launchersChanged();
}

bool ShellSettings::topBarBatteryPercent() const
{
    return m_shared->group(u"TopBar"_s).readEntry("ShowBatteryPercent", true);
}

bool ShellSettings::topBarClockSeconds() const
{
    return m_shared->group(u"TopBar"_s).readEntry("ShowSeconds", false);
}

bool ShellSettings::topBarShowDate() const
{
    return m_shared->group(u"TopBar"_s).readEntry("ShowDate", true);
}

QStringList ShellSettings::notificationsHiddenOnLockScreen() const
{
    return m_shared->group(u"Notifications"_s).readEntry("HiddenOnLockScreen", QStringList());
}

namespace
{
QVariantMap controlEntry(const QString &id, const QString &size)
{
    return {{u"id"_s, id}, {u"size"_s, size}, {u"sizes"_s, ControlLayout::sizes(id)}};
}
}

QVariantList ShellSettings::controlCenterLayout() const
{
    QVariantList list;
    for (const ControlLayout::Item &item : ControlLayout::read(m_shared->group(u"ControlCenter"_s))) {
        list.append(controlEntry(item.id, item.size));
    }
    return list;
}

QVariantList ShellSettings::controlCenterHidden() const
{
    const ControlLayout::Layout shown = ControlLayout::read(m_shared->group(u"ControlCenter"_s));
    QVariantList list;
    for (const QString &id : ControlLayout::allIds()) {
        if (ControlLayout::indexOf(shown, id) < 0) {
            list.append(controlEntry(id, ControlLayout::sizes(id).constFirst()));
        }
    }
    return list;
}

template<typename Change>
void ShellSettings::changeControls(Change &&change)
{
    KConfigGroup group = m_shared->group(u"ControlCenter"_s);
    ControlLayout::Layout layout = ControlLayout::read(group);
    if (change(layout)) {
        ControlLayout::write(group, layout);
        Q_EMIT controlCenterChanged();
    }
}

void ShellSettings::moveControl(const QString &id, int to)
{
    changeControls([&](ControlLayout::Layout &layout) {
        return ControlLayout::move(layout, id, to);
    });
}

void ShellSettings::setControlSize(const QString &id, const QString &size)
{
    changeControls([&](ControlLayout::Layout &layout) {
        return ControlLayout::setSize(layout, id, size);
    });
}

void ShellSettings::addControl(const QString &id)
{
    changeControls([&](ControlLayout::Layout &layout) {
        return ControlLayout::add(layout, id);
    });
}

void ShellSettings::removeControl(const QString &id)
{
    changeControls([&](ControlLayout::Layout &layout) {
        return ControlLayout::remove(layout, id);
    });
}

void ShellSettings::resetControls()
{
    ControlLayout::reset(m_shared->group(u"ControlCenter"_s));
    Q_EMIT controlCenterChanged();
}

QVariantList ShellSettings::packControls(const QVariantList &controls, bool stretch) const
{
    ControlLayout::Layout layout;
    for (const QVariant &control : controls) {
        const QVariantMap map = control.toMap();
        layout.append({map.value(u"id"_s).toString(), map.value(u"size"_s).toString()});
    }
    QVariantList list;
    for (const ControlLayout::Place &place : ControlLayout::pack(layout, stretch)) {
        list.append(QVariantMap{{u"id"_s, place.id}, {u"size"_s, place.size}, {u"row"_s, place.row},
                                {u"column"_s, place.column}, {u"span"_s, place.span}});
    }
    return list;
}

bool ShellSettings::panelsOnAllScreens() const
{
    return m_shared->group(u"Displays"_s).readEntry("PanelsOnAllScreens", true);
}

QString ShellSettings::launcherStyle() const
{
    // "fullscreen" (default), "panel" above the dock, or "search": the
    // application grid under the search field (ADR-0220).
    const QString style = m_shared->group(u"Launcher"_s).readEntry("Style", u"fullscreen"_s);
    return (style == u"panel"_s || style == u"search"_s) ? style : u"fullscreen"_s;
}

int ShellSettings::dockIconSize() const
{
    return std::clamp(m_shared->group(u"Dock"_s).readEntry("IconSize", 60), 24, 128);
}

qreal ShellSettings::dockMagnification() const
{
    return std::clamp(m_shared->group(u"Dock"_s).readEntry("TaskbarMagnification", 1.0), 1.0, 2.0);
}

QString ShellSettings::taskbarPosition() const
{
    const QString position = m_shared->group(u"Taskbar"_s).readEntry("Position", u"bottom"_s);
    return position == u"top"_s || position == u"left"_s || position == u"right"_s ? position : u"bottom"_s;
}

QString ShellSettings::taskbarLogoOpens() const
{
    const QString opens = m_shared->group(u"Taskbar"_s).readEntry("LogoOpens", u"appmenu"_s);
    return opens == u"launcher"_s || opens == u"spotlight"_s ? opens : u"appmenu"_s;
}

bool ShellSettings::taskbarAttach() const
{
    return m_shared->group(u"Taskbar"_s).readEntry("AttachOnMaximize", true);
}

bool ShellSettings::taskbarSnap() const
{
    return m_shared->group(u"Taskbar"_s).readEntry("SnapToEdges", false);
}

bool ShellSettings::appMenuRecentFiles() const
{
    return m_shared->group(u"Privacy"_s).readEntry("AppMenuRecentFiles", true);
}

bool ShellSettings::dockTaskbarCentered() const
{
    // The icons start beside the logo unless the user centres them.
    return m_shared->group(u"Dock"_s).readEntry("TaskbarCentered", false);
}

bool ShellSettings::dockAutoHide() const
{
    return m_shared->group(u"Dock"_s).readEntry("AutoHide", m_dock.readEntry("AutoHide", false));
}

bool ShellSettings::dockMinimizeIntoApp() const
{
    return m_shared->group(u"Dock"_s).readEntry("MinimizeIntoApp", true);
}

bool ShellSettings::dockIndicators() const
{
    return m_shared->group(u"Dock"_s).readEntry("Indicators", true);
}

bool ShellSettings::dockLaunchAnimation() const
{
    return m_shared->group(u"Dock"_s).readEntry("LaunchAnimation", true);
}

bool ShellSettings::dockAppVolume() const
{
    return m_shared->group(u"Dock"_s).readEntry("AppVolume", true);
}

bool ShellSettings::dockRecentApps() const
{
    return m_shared->group(u"Dock"_s).readEntry("RecentApps", false);
}

QStringList ShellSettings::recentApps() const
{
    return m_dock.readEntry("Recent", QStringList());
}

void ShellSettings::noteOpened(const QString &appId)
{
    // Task manager ids come with and without the ".desktop" suffix.
    QString desktopId = appId;
    if (desktopId.endsWith(u".desktop"_s)) {
        desktopId.chop(8);
    }
    if (desktopId.isEmpty()) {
        return;
    }
    QStringList recent = recentApps();
    if (!recent.isEmpty() && recent.first() == desktopId) {
        return;
    }
    recent.removeAll(desktopId);
    recent.prepend(desktopId);
    // More than the three shown, for when some of them are pinned or open.
    while (recent.size() > 8) {
        recent.removeLast();
    }
    m_dock.writeEntry("Recent", recent);
    m_dock.sync();
    Q_EMIT recentAppsChanged();
}

QString ShellSettings::rotationPicture() const
{
    if (rotationPeriod(m_wallpaper) == 0) {
        return {};
    }
    const QStringList pictures = rotationPictures(m_wallpaper);
    if (pictures.isEmpty()) {
        return {};
    }
    return pictures.at(std::max(0, m_wallpaper.readEntry("RotationIndex", 0)) % pictures.size());
}

// Starts the wait for the next change, or stops it when the wallpaper stays.
// The wait is cut to a few minutes, so a computer that slept or a clock that
// was set is noticed soon.
void ShellSettings::scheduleRotation()
{
    const qint64 period = rotationPeriod(m_wallpaper);
    if (period == 0) {
        m_rotationTimer.stop();
        return;
    }
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    const qint64 changedAt = m_wallpaper.readEntry("RotationChangedAt", qint64(0));
    if (changedAt <= 0 || changedAt > now) {
        // Just turned on: this picture counts as the first of the period; a
        // picture of the list that is the current one is where it starts.
        const QStringList pictures = rotationPictures(m_wallpaper);
        const qsizetype at = pictures.indexOf(m_wallpaper.readEntry("Image", fallbackWallpaper));
        m_wallpaper.writeEntry("RotationIndex", int(std::max<qsizetype>(0, at)), KConfig::Notify);
        m_wallpaper.writeEntry("RotationChangedAt", now, KConfig::Notify);
        m_shared->sync();
        m_rotationTimer.start(int(std::min<qint64>(period, 300)) * 1000);
        return;
    }
    const qint64 wait = changedAt + period - now;
    if (wait <= 0) {
        // Due: after the time of this call, so the callers finish first.
        m_rotationTimer.start(0);
        return;
    }
    m_rotationTimer.start(int(std::min<qint64>(wait, 300)) * 1000);
}

void ShellSettings::rotate()
{
    const qint64 period = rotationPeriod(m_wallpaper);
    if (period == 0) {
        return;
    }
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    const qint64 changedAt = m_wallpaper.readEntry("RotationChangedAt", qint64(0));
    if (changedAt > 0 && changedAt <= now && now - changedAt < period) {
        scheduleRotation();
        return;
    }
    const qsizetype count = rotationPictures(m_wallpaper).size();
    if (count > 1) {
        m_wallpaper.writeEntry("RotationIndex", int((std::max(0, m_wallpaper.readEntry("RotationIndex", 0)) + 1) % count), KConfig::Notify);
    }
    m_wallpaper.writeEntry("RotationChangedAt", now, KConfig::Notify);
    m_shared->sync();
    // The watcher sees the write and tells the surfaces; this makes it sure.
    Q_EMIT wallpaperChanged();
    scheduleRotation();
}

QString ShellSettings::wallpaper() const
{
    const QString rotating = rotationPicture();
    return rotating.isEmpty() ? m_wallpaper.readEntry("Image", fallbackWallpaper) : rotating;
}

void ShellSettings::setWallpaper(const QString &wallpaper)
{
    if (wallpaper == this->wallpaper()) {
        return;
    }
    m_wallpaper.writeEntry("Image", wallpaper, KConfig::Notify);
    m_wallpaper.sync();
    Q_EMIT wallpaperChanged();
}

bool ShellSettings::wallpaperMatchTheme() const
{
    return m_wallpaper.readEntry("MatchTheme", true);
}

bool ShellSettings::wallpaperDarkVariant() const
{
    const QString variant = m_wallpaper.readEntry("Variant", u"dark"_s);
    return variant == u"dark"_s || (variant == u"auto"_s && m_sun.isNight());
}

QString ShellSettings::wallpaperFillMode() const
{
    const QString mode = m_wallpaper.readEntry("FillMode", u"Fill"_s);
    return (mode == u"Fit"_s || mode == u"Center"_s) ? mode : u"Fill"_s;
}

QUrl ShellSettings::blurredWallpaper(int width, int height, bool themeDark, int radius) const
{
    const QUrl image = wallpaperImage(width, height, themeDark);
    if (!image.isLocalFile()) {
        return {};
    }
    return QUrl(u"image://blurred/"_s + BlurredImageProvider::idFor(image.toLocalFile(), radius));
}

QUrl ShellSettings::wallpaperImage(int width, int height, bool themeDark) const
{
    const bool dark = wallpaperMatchTheme() ? themeDark : wallpaperDarkVariant();
    const QFileInfo source(wallpaper());
    if (source.isFile()) {
        return QUrl::fromLocalFile(source.absoluteFilePath());
    }
    if (!source.isDir()) {
        return {};
    }
    QString image;
    if (dark) {
        image = closestImage(source.absoluteFilePath() + u"/contents/images_dark"_s, width, height);
    }
    if (image.isEmpty()) {
        image = closestImage(source.absoluteFilePath() + u"/contents/images"_s, width, height);
    }
    return image.isEmpty() ? QUrl() : QUrl::fromLocalFile(image);
}

// The picture of a wallpaper package for the login and lock screens: the
// version without the wordmark (ADR-0216), else the closest image.
QUrl ShellSettings::loginPackageBackdrop(const QString &package) const
{
    const QDir dir(package);
    for (const QString &name : {u"greeter_dark"_s, u"greeter"_s}) {
        const QString file = dir.absoluteFilePath(u"contents/"_s + name + u"/1920x1080.jpg"_s);
        if (QFileInfo::exists(file)) {
            return QUrl::fromLocalFile(QFileInfo(file).canonicalFilePath());
        }
    }
    QString image = closestImage(dir.absoluteFilePath(u"contents/images_dark"_s), 1920, 1080);
    if (image.isEmpty()) {
        image = closestImage(dir.absoluteFilePath(u"contents/images"_s), 1920, 1080);
    }
    return image.isEmpty() ? QUrl() : QUrl::fromLocalFile(image);
}

void ShellSettings::setLockScreenWallpaper(const QUrl &image, const QString &fillMode)
{
    if (!image.isLocalFile()) {
        return;
    }
    // Qt Quick Image fill modes, as the image wallpaper plugin stores them.
    const int mode = fillMode == u"Fit"_s ? 1 : fillMode == u"Center"_s ? 6 : 2;
    // The picture of the lock and login screens: Rings unless the user chose
    // the desktop's own picture or another wallpaper.
    const QString choice = m_wallpaper.readEntry("LoginBackground", QString());
    QUrl shown = image;
    QUrl backdrop;
    bool theDefault = false;
    if (choice != u"desktop"_s) {
        QString package = choice;
        if (package.isEmpty() || !QDir(package).exists()) {
            package = fallbackWallpaper;
            theDefault = choice.isEmpty();
        }
        backdrop = loginPackageBackdrop(package);
        if (backdrop.isValid()) {
            shown = QUrl::fromLocalFile(package);
        }
    }
    if (!backdrop.isValid()) {
        // A wallpaper package's image at contents/images*/ may have a version
        // for the login and lock screens at contents/greeter*/.
        backdrop = image;
        const QFileInfo picture(image.toLocalFile());
        const QString variant = picture.dir().dirName();
        if (variant == u"images"_s || variant == u"images_dark"_s) {
            const QString greeter = picture.dir().absoluteFilePath(u"../"_s + (variant == u"images"_s ? u"greeter"_s : u"greeter_dark"_s) + u"/1920x1080.jpg"_s);
            if (QFileInfo::exists(greeter)) {
                backdrop = QUrl::fromLocalFile(QFileInfo(greeter).canonicalFilePath());
            }
        }
    }
    auto config = KSharedConfig::openConfig(u"kscreenlockerrc"_s);
    KConfigGroup general = config->group(u"Greeter"_s).group(u"Wallpaper"_s).group(u"org.kde.image"_s).group(u"General"_s);
    if (general.readEntry("Image") != shown.toString() || general.readEntry("FillMode", 2) != mode
        || config->group(u"Greeter"_s).group(u"LnF"_s).group(u"General"_s).readEntry("Background") != backdrop.toString()) {
        general.writeEntry("Image", shown.toString());
        general.writeEntry("FillMode", mode);
        // Our lock screen draws the same picture itself, blurred (ADR-0152),
        // from the package's version without the wordmark when it has one
        // (ADR-0216).
        config->group(u"Greeter"_s).group(u"LnF"_s).group(u"General"_s).writeEntry("Background", backdrop.toString());
        config->sync();
    }
    applyLoginBackdrop(backdrop, theDefault);
}

// Gives the login screen the same picture as the lock screen. A wallpaper's
// own backdrop is named to the helper; any other picture is made 1920x1080
// in the cache first, off the main thread. What was applied is remembered in
// @DISTRO_ID@rc [LoginScreen] so that nothing runs at every start.
void ShellSettings::applyLoginBackdrop(const QUrl &backdrop, bool theDefault)
{
    const QString helper = u"/usr/libexec/@DISTRO_ID@/greeter-background"_s;
    const QString path = backdrop.toLocalFile();
    if (!QFileInfo::exists(helper) || QStandardPaths::findExecutable(u"pkexec"_s).isEmpty()) {
        return;
    }
    KConfigGroup state(m_shared, u"LoginScreen"_s);
    const QString applied = state.readEntry("Applied", u"default"_s);
    if (theDefault) {
        if (applied != u"default"_s) {
            runLoginHelper({u"reset"_s}, u"default"_s);
        }
        return;
    }
    const QFileInfo info(path);
    if (path.startsWith(u"/usr/share/wallpapers/"_s) && path.endsWith(u"/1920x1080.jpg"_s)
        && info.dir().dirName().startsWith(u"greeter"_s)) {
        if (applied != path) {
            runLoginHelper({u"shipped"_s, path}, path);
        }
        return;
    }
    const QString key = path + u'|' + QString::number(info.lastModified().toSecsSinceEpoch()) + u'|' + QString::number(info.size());
    if (applied == key || !info.isFile()) {
        return;
    }
    const QString target = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + u"/login-backdrop.jpg"_s;
    m_loginImagePool.start([this, path, target, key] {
        QImageReader reader(path);
        reader.setAutoTransform(true);
        QImage picture = reader.read();
        if (picture.isNull()) {
            return;
        }
        picture = picture.scaled(1920, 1080, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB32);
        QDir().mkpath(QFileInfo(target).absolutePath());
        QSaveFile file(target);
        if (!file.open(QIODevice::WriteOnly)) {
            return;
        }
        QImageWriter writer(&file, "jpeg");
        writer.setQuality(80);
        if (!writer.write(picture) || !file.commit()) {
            return;
        }
        QMetaObject::invokeMethod(this, [this, target, key] {
            runLoginHelper({u"file"_s, target}, key);
        }, Qt::QueuedConnection);
    });
}

void ShellSettings::applyLoginAccent()
{
    const QString helper = u"/usr/libexec/@DISTRO_ID@/greeter-background"_s;
    const QString pkexec = QStandardPaths::findExecutable(u"pkexec"_s);
    if (!QFileInfo::exists(helper) || pkexec.isEmpty()) {
        return;
    }
    // One writer of the login screen's file at a time.
    if (m_loginBusy) {
        QTimer::singleShot(3000, this, &ShellSettings::applyLoginAccent);
        return;
    }
    m_shared->reparseConfiguration();
    const QStringList parts = m_shared->group(u"Appearance"_s).readEntry("AccentColor", QString()).split(u',');
    const QColor chosen = parts.size() >= 3 ? QColor(parts.at(0).toInt(), parts.at(1).toInt(), parts.at(2).toInt()) : QColor();
    const QString wanted = chosen.isValid() ? chosen.name() : QString();
    // Asked again only when what the login screen has differs.
    QString present;
    QFile conf(u"/usr/share/sddm/themes/@DISTRO_ID@/theme.conf.user"_s);
    if (conf.open(QIODevice::ReadOnly)) {
        const QList<QByteArray> lines = conf.readAll().split('\n');
        for (const QByteArray &line : lines) {
            if (line.startsWith("accent=")) {
                present = QString::fromLatin1(line.mid(7)).trimmed();
            }
        }
    }
    if (present == wanted) {
        return;
    }
    m_loginBusy = true;
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process](int code) {
        if (code != 0) {
            qWarning() << "The login screen accent was not changed:" << process->readAllStandardError().trimmed();
        }
        process->deleteLater();
        m_loginBusy = false;
        if (!m_loginPendingArguments.isEmpty()) {
            const QStringList next = std::exchange(m_loginPendingArguments, {});
            runLoginHelper(next, m_loginPending);
        }
    });
    process->start(pkexec, {helper, u"accent"_s, wanted.isEmpty() ? u"reset"_s : wanted});
}

void ShellSettings::runLoginHelper(const QStringList &arguments, const QString &applied)
{
    if (m_loginBusy) {
        // The newest request runs when the current one is done.
        m_loginPendingArguments = arguments;
        m_loginPending = applied;
        return;
    }
    m_loginBusy = true;
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process, applied](int code, QProcess::ExitStatus status) {
        if (status == QProcess::NormalExit && code == 0) {
            KConfigGroup(m_shared, u"LoginScreen"_s).writeEntry("Applied", applied);
            m_shared->sync();
        } else {
            qWarning() << "The login screen picture was not changed:" << process->readAllStandardError().trimmed();
        }
        process->deleteLater();
        m_loginBusy = false;
        if (!m_loginPendingArguments.isEmpty()) {
            const QStringList next = std::exchange(m_loginPendingArguments, {});
            runLoginHelper(next, m_loginPending);
        }
    });
    process->start(QStandardPaths::findExecutable(u"pkexec"_s), QStringList{u"/usr/libexec/@DISTRO_ID@/greeter-background"_s} + arguments);
}

qreal ShellSettings::imageLuminance(const QUrl &image) const
{
    const QString path = image.toLocalFile();
    if (path.isEmpty()) {
        return 0.1;
    }
    const auto cached = m_luminance.constFind(path);
    if (cached != m_luminance.constEnd()) {
        return *cached;
    }
    QImageReader reader(path);
    reader.setScaledSize(QSize(64, 36));
    const QImage small = reader.read().convertToFormat(QImage::Format_RGB32);
    if (small.isNull()) {
        return 0.1;
    }
    const auto linear = [](int channel) {
        const double c = channel / 255.0;
        return c <= 0.04045 ? c / 12.92 : std::pow((c + 0.055) / 1.055, 2.4);
    };
    double sum = 0;
    for (int y = 0; y < small.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(small.constScanLine(y));
        for (int x = 0; x < small.width(); ++x) {
            sum += 0.2126 * linear(qRed(line[x])) + 0.7152 * linear(qGreen(line[x])) + 0.0722 * linear(qBlue(line[x]));
        }
    }
    const qreal luminance = sum / (small.width() * small.height());
    m_luminance.insert(path, luminance);
    return luminance;
}
