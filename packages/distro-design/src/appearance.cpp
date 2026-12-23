// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "appearance.h"
#include "wheelscroll.h"
#include "worddelete.h"

#include <KConfig>
#include <KConfigGroup>

#include <QByteArray>
#include <QDBusConnection>
#include <QOffscreenSurface>
#include <QOpenGLContext>
#include <QOpenGLFunctions>
#include <QSGRendererInterface>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDir>
#include <QFile>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimer>

#include <QProcess>
#include <QThreadPool>
#include <QQuickWindow>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
Appearance::AnimationLevel parseLevel(const QString &value)
{
    if (value.compare(u"Reduced"_s, Qt::CaseInsensitive) == 0) {
        return Appearance::Reduced;
    }
    if (value.compare(u"Minimal"_s, Qt::CaseInsensitive) == 0) {
        return Appearance::Minimal;
    }
    return Appearance::Full;
}

// Text in every Qt Quick window of our applications is drawn by FreeType
// with the system's hinting (fontconfig: slight, grayscale), like the rest
// of the desktop, instead of Qt's default distance-field glyphs, which come
// out soft at interface sizes (ADR-0212). Set when this module loads, which
// is before any of the importing application's text items exist.
void useNativeTextRendering()
{
    QQuickWindow::setTextRenderType(QQuickWindow::NativeTextRendering);
}
Q_CONSTRUCTOR_FUNCTION(useNativeTextRendering)

}

Appearance::Appearance(QObject *parent)
    : QObject(parent)
    , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
    , m_watcher(KConfigWatcher::create(m_config))
    , m_globals(KSharedConfig::openConfig(u"kdeglobals"_s))
    , m_globalsWatcher(KConfigWatcher::create(m_globals))
    , m_kwin(KSharedConfig::openConfig(u"kwinrc"_s))
    , m_kwinWatcher(KConfigWatcher::create(m_kwin))
{
    WheelScroll::install(this);
    WordDelete::install();
    read();
    readTheme();
    // What differs from the defaults at the start is not a change: the open
    // terminals have read it already.
    m_started = true;
    connect(m_globalsWatcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"General"_s) {
            readTheme();
        }
    });
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"Appearance"_s) {
            read();
        }
    });
    // The Welcome and Settings both write the side.
    connect(m_kwinWatcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"org.kde.kdecoration2"_s) {
            Q_EMIT buttonsOnLeftChanged();
        }
    });
    // KWin may load its effects after this process starts, and the user
    // may turn blur on or off in System Settings: check now, shortly after,
    // and whenever KWin reloads its configuration.
    checkBlur();
    QTimer::singleShot(5000, this, &Appearance::checkBlur);
    QDBusConnection::sessionBus().connect(u"org.kde.KWin"_s, u"/KWin"_s, u"org.kde.KWin"_s, u"reloadConfig"_s, this, SLOT(checkBlur()));
}

void Appearance::checkBlur()
{
    auto message = QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/Effects"_s, u"org.kde.kwin.Effects"_s, u"isEffectLoaded"_s);
    message.setArguments({u"blur"_s});
    auto watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        const QDBusPendingReply<bool> reply = *call;
        const bool available = !reply.isError() && reply.value();
        if (available != m_blurAvailable) {
            m_blurAvailable = available;
            Q_EMIT blurAvailableChanged();
        }
        call->deleteLater();
    });
}

bool Appearance::blurAvailable() const
{
    return m_blurAvailable;
}

bool Appearance::hardwareGraphics() const
{
    // Asked once per process: the renderer does not change while it runs.
    static const bool hardware = [] {
        if (QQuickWindow::graphicsApi() == QSGRendererInterface::Software) {
            return false;
        }
        QOpenGLContext context;
        if (!context.create()) {
            return true;
        }
        QOffscreenSurface surface;
        surface.setFormat(context.format());
        surface.create();
        if (!context.makeCurrent(&surface)) {
            return true;
        }
        const QByteArray renderer(reinterpret_cast<const char *>(context.functions()->glGetString(GL_RENDERER)));
        context.doneCurrent();
        return !(renderer.contains("llvmpipe") || renderer.contains("softpipe") || renderer.contains("Software Rasterizer"));
    }();
    return hardware;
}

void Appearance::readTheme()
{
    const bool dark = m_globals->group(u"General"_s).readEntry("ColorScheme", u"@DISTRO_NAME@Dark"_s).endsWith(u"Dark"_s);
    if (dark != m_darkTheme) {
        m_darkTheme = dark;
        Q_EMIT darkThemeChanged();
        // Also when something else than setDarkTheme() applied the scheme.
        writeTerminalColors(dark, false);
        reloadTerminals();
    }
}

// kitty (the Terminal, ADR-0942) reads the appearance, the accent, the glass
// and the shortcut scheme itself, each time it starts or reloads its
// configuration (/usr/libexec/@DISTRO_ID@/kitty-appearance.py); a reload is
// asked of the terminals that are open with SIGUSR1, the same signal kitty
// documents for it. A second goes by first, so that the colour scheme and
// the accent that plasma-apply-colorscheme writes are on disk. The pattern
// is the one of kitty's own check for a terminal window (not "kitty @" or
// "kitty +kitten", which would end on the signal).
void Appearance::reloadTerminals()
{
    if (!m_started) {
        return;
    }
    QProcess::startDetached(u"/bin/sh"_s,
                            {u"-c"_s, u"sleep 1; exec pkill -USR1 -u \"$(id -u)\" -f '^(/usr/bin/)?kitty( [^+@]|$)'"_s});
}

// Alacritty imports the colours of the current appearance from this file
// (/etc/xdg/alacritty/alacritty.toml, ADR-0443) and recolours its open
// windows when it changes. The session start writes it at every login
// (@DISTRO_ID@-terminal-colors.sh, same lines); without create, a
// missing file is left missing, so processes outside a user session (the
// login screen) write nothing.
void Appearance::writeTerminalColors(bool dark, bool create)
{
    const QString folder = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/@DISTRO_ID@"_s;
    const QString path = folder + u"/alacritty-colors.toml"_s;
    QByteArray content = QByteArrayLiteral("# Written by @DISTRO_NAME@: the terminal colours of the current appearance.\n[general]\n")
        + QByteArrayLiteral("import = [\"/usr/share/@DISTRO_ID@/alacritty/") + (dark ? QByteArrayLiteral("dark") : QByteArrayLiteral("light"))
        + QByteArrayLiteral(".toml\"]\n");
    // Selvara Glass: the terminal is see-through with blur (the system
    // configuration), and opaque without blur at the animation level Minimal
    // and with Reduce transparency, as the shell's glass is.
    // Read from the file, as this runs in a worker thread and in a static
    // function: whatever changed the setting has written it first.
    const KConfig appearanceConfig(u"@DISTRO_ID@rc"_s, KConfig::SimpleConfig);
    const KConfigGroup appearance = appearanceConfig.group(u"Appearance"_s);
    if (parseLevel(appearance.readEntry("AnimationLevel", u"Full"_s)) == Minimal || appearance.readEntry("ReduceTransparency", false)) {
        content += QByteArrayLiteral("[window]\nopacity = 1.0\nblur = false\n");
    }
    QFile current(path);
    if (current.open(QIODevice::ReadOnly)) {
        if (current.readAll() == content) {
            return;
        }
    } else if (!create) {
        return;
    }
    QDir().mkpath(folder);
    QSaveFile file(path);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(content);
        file.commit();
    }
}

bool Appearance::darkTheme() const
{
    return m_darkTheme;
}

QString Appearance::shortcutScheme() const
{
    // Linux is the default (Nightly 2): the Super key keeps its place.
    return m_config->group(u"Input"_s).readEntry("ShortcutScheme", u"linux"_s) == u"macos"_s ? u"macos"_s : u"linux"_s;
}

// The macOS scheme turns the key next to the space bar into Command: XKB
// makes Left Alt act as Ctrl and Left Ctrl as Alt (Option), and Super stays
// Super, for every application, without root (ADR-0143, ADR-0610). The shell adds
// Command+Space for Spotlight.
void Appearance::setShortcutScheme(const QString &scheme)
{
    const bool mac = scheme == u"macos"_s;
    if ((mac ? u"macos"_s : u"linux"_s) == shortcutScheme()) {
        return;
    }
    KConfigGroup group = m_config->group(u"Input"_s);
    group.writeEntry("ShortcutScheme", mac ? u"macos"_s : u"linux"_s, KConfig::Notify);
    m_config->sync();

    // Swaps only Left Alt and Left Ctrl; Super stays Super (ADR-0610).
    static const QString swap = u"ctrl:swap_lalt_lctl"_s;
    static const QString oldSwap = u"ctrl:swap_lalt_lctl_lwin"_s;
    const auto kxkbrc = KSharedConfig::openConfig(u"kxkbrc"_s);
    KConfigGroup layout = kxkbrc->group(u"Layout"_s);
    QStringList options = layout.readEntry("Options", QString()).split(u',', Qt::SkipEmptyParts);
    options.removeAll(swap);
    options.removeAll(oldSwap);
    if (mac) {
        options.append(swap);
    }
    layout.writeEntry("Options", options.join(u','), KConfig::Notify);
    layout.writeEntry("ResetOldOptions", !options.isEmpty(), KConfig::Notify);
    kxkbrc->sync();
    // KWin reloads the keyboard settings on this signal.
    QDBusConnection::sessionBus().send(QDBusMessage::createSignal(u"/Layouts"_s, u"org.kde.keyboard"_s, u"reloadConfig"_s));
    Q_EMIT shortcutSchemeChanged();
    reloadTerminals();
}

namespace
{
// The icon theme that matches the new appearance, for the themes that have
// a light and a dark variant; any other theme the user chose stays.
QString iconThemeFor(const QString &current, bool dark)
{
    if (current.startsWith(u"WhiteSur"_s)) {
        return dark ? u"WhiteSur-dark"_s : u"WhiteSur"_s;
    }
    if (current.startsWith(u"Papirus"_s)) {
        // Papirus-Dark with the dark tiles of our apps (@DISTRO_ID@-icons, ADR-0457).
        return dark ? u"Papirus-Dark-@DISTRO_NAME@"_s : u"Papirus"_s;
    }
    if (current.startsWith(u"breeze"_s)) {
        return dark ? u"breeze-dark"_s : u"breeze"_s;
    }
    return current;
}
}

QStringList Appearance::kwinButtonOrder(bool left)
{
    // X close, I minimize, A maximize (KWin 6.3.6's decorations/settings.cpp).
    return left ? QStringList{u"XIA"_s, QString()} : QStringList{QString(), u"IAX"_s};
}

QString Appearance::gtkDecorationLayout(bool left)
{
    return left ? u"close,minimize,maximize:"_s : u":minimize,maximize,close"_s;
}

bool Appearance::buttonsOnLeft() const
{
    // The group KWin reads its decoration settings from (still named
    // kdecoration2 in KWin 6.3); right when nothing is set.
    const KConfigGroup decoration = m_kwin->group(u"org.kde.kdecoration2"_s);
    return decoration.readEntry("ButtonsOnLeft", QString()).contains(u'X')
        || !decoration.readEntry("ButtonsOnRight", u"IAX"_s).contains(u'X');
}

void Appearance::setButtonsOnLeft(bool left)
{
    const QStringList order = kwinButtonOrder(left);
    KConfigGroup decoration = m_kwin->group(u"org.kde.kdecoration2"_s);
    decoration.writeEntry("ButtonsOnLeft", order.at(0), KConfig::Notify);
    decoration.writeEntry("ButtonsOnRight", order.at(1), KConfig::Notify);
    m_kwin->sync();
    QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/KWin"_s, u"org.kde.KWin"_s, u"reconfigure"_s));

    // GTK's header bars. kde-gtk-config's kded module writes the same
    // value when it sees the kwinrc keys change; written here as well so
    // the side holds without that module.
    const QString layout = gtkDecorationLayout(left);
    const QString configHome = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    for (const QString &version : {u"gtk-3.0"_s, u"gtk-4.0"_s}) {
        QDir().mkpath(configHome + u'/' + version);
        KConfig ini(configHome + u'/' + version + u"/settings.ini"_s, KConfig::SimpleConfig);
        ini.group(u"Settings"_s).writeEntry("gtk-decoration-layout", layout);
        ini.sync();
    }
    QProcess::startDetached(u"gsettings"_s, {u"set"_s, u"org.gnome.desktop.wm.preferences"_s, u"button-layout"_s, layout});
    Q_EMIT buttonsOnLeftChanged();
}

void Appearance::setDarkTheme(bool dark)
{
    QProcess::startDetached(u"plasma-apply-colorscheme"_s, {dark ? u"@DISTRO_NAME@Dark"_s : u"@DISTRO_NAME@Light"_s});

    // The rest writes six files (KConfig::sync() locks, writes and calls
    // fdatasync() for each) and tells KWin and the Qt applications. On the
    // main thread this held the shell for 100 ms to over a second in the
    // middle of the switch's animation (the shell's stall probe showed
    // QLockFile and fdatasync under this function); on a thread of its own
    // the animation never waits for the disk. The thread uses configurations
    // of its own: the shared ones of this object belong to the main thread.
    // One switch after the other, in the order they were asked for: two
    // quick switches never finish the wrong way round.
    static QThreadPool *const writer = [] {
        auto pool = new QThreadPool;
        pool->setMaxThreadCount(1);
        pool->setExpiryTimeout(10000);
        return pool;
    }();
    writer->start([dark] {
        applyDarkThemeFiles(dark);
    });
    // The open terminals read the colour scheme once it has been applied.
    QTimer::singleShot(2000, this, &Appearance::reloadTerminals);

    // xdg-desktop-portal-gtk 1.15.3 keeps 6 to 9 more pidfds open on every
    // colour scheme change and spins once it runs out of descriptors; a
    // restart after the change clears them. It is D-Bus activated, so
    // try-restart leaves it alone when it is not running.
    QTimer::singleShot(4000, [] {
        QProcess::startDetached(u"systemctl"_s, {u"--user"_s, u"try-restart"_s, u"xdg-desktop-portal-gtk.service"_s});
    });
}

// What follows a switch of the appearance on disk, in the order setDarkTheme()
// always did it. Runs on a worker thread.
void Appearance::applyDarkThemeFiles(bool dark)
{
    KConfig globals(u"kdeglobals"_s);
    const QString icons = globals.group(u"Icons"_s).readEntry("Theme", u"WhiteSur-dark"_s);
    const QString newIcons = iconThemeFor(icons, dark);
    if (newIcons != icons) {
        QProcess::startDetached(QStringLiteral(PLASMA_CHANGEICONS), {newIcons});
    }

    // The window decoration has a dark and a light variant; another
    // decoration the user chose stays.
    KConfig kwinrc(u"kwinrc"_s);
    KConfigGroup decoration(&kwinrc, u"org.kde.kdecoration2"_s);
    const QString decorationPrefix = u"__aurorae__svg__@DISTRO_ID@-"_s;
    if (decoration.readEntry("theme", QString()).startsWith(decorationPrefix)) {
        decoration.writeEntry("theme", QString(decorationPrefix + (dark ? u"dark"_s : u"light"_s)));
        kwinrc.sync();
        QDBusConnection::sessionBus().asyncCall(
            QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/KWin"_s, u"org.kde.KWin"_s, u"reconfigure"_s));
    }

    // The widget style of Qt applications (Kvantum, ADR-0350) has a light
    // and a dark theme; another theme the user chose stays.
    {
        const QString path = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/Kvantum/kvantum.kvconfig"_s;
        KConfig kvantum(path, KConfig::SimpleConfig);
        KConfigGroup general(&kvantum, u"General"_s);
        const QString theme = general.readEntry("theme", u"@DISTRO_NAME@-dark"_s);
        if (theme.startsWith(u"@DISTRO_NAME@"_s)) {
            general.writeEntry("theme", dark ? u"@DISTRO_NAME@-dark"_s : u"@DISTRO_NAME@"_s);
            kvantum.sync();
            // Running Qt Widgets applications (Files, the Text Editor)
            // load the style again on KGlobalSettings StyleChanged (2):
            // plasma-integration's KHintsSettings calls
            // QApplication::setStyle(), and Kvantum reads the new theme.
            auto message = QDBusMessage::createSignal(u"/KGlobalSettings"_s, u"org.kde.KGlobalSettings"_s, u"notifyChange"_s);
            message << 2 << 0;
            QDBusConnection::sessionBus().send(message);
        }
    }

    writeTerminalColors(dark, true);

    KConfigGroup kde(&globals, u"KDE"_s);
    kde.writeEntry("LookAndFeelPackage", dark ? u"org.@DISTRO_ID@.dark.desktop"_s : u"org.@DISTRO_ID@.light.desktop"_s, KConfig::Notify);
    globals.sync();
}

void Appearance::read()
{
    const KConfigGroup group = m_config->group(u"Appearance"_s);
    const auto level = parseLevel(group.readEntry("AnimationLevel", u"Full"_s));
    if (level != m_animationLevel) {
        m_animationLevel = level;
        Q_EMIT animationLevelChanged();
        writeTerminalColors(m_darkTheme, false);
    }
    const QColor accent = group.readEntry("AccentColor", defaultAccentColor());
    if (accent.isValid() && accent != m_accentColor) {
        m_accentColor = accent;
        Q_EMIT accentColorChanged();
        reloadTerminals();
    }
    const qreal tint = std::clamp(group.readEntry("GlassTint", 0.5), 0.0, 1.0);
    const bool reduce = group.readEntry("ReduceTransparency", false);
    if (!qFuzzyCompare(tint, m_glassTint) || reduce != m_reduceTransparency) {
        m_glassTint = tint;
        m_reduceTransparency = reduce;
        Q_EMIT glassChanged();
        writeTerminalColors(m_darkTheme, false);
        reloadTerminals();
    }
    QString style = group.readEntry("WindowButtonStyle", u"selvara"_s).toLower();
    if (style != u"circles"_s && style != u"classic"_s) {
        style = u"selvara"_s;
    }
    if (style != m_windowButtonStyle) {
        m_windowButtonStyle = style;
        Q_EMIT windowButtonStyleChanged();
    }
}

void Appearance::write(const char *key, const QVariant &value)
{
    KConfigGroup group = m_config->group(u"Appearance"_s);
    group.writeEntry(key, value, KConfig::Notify);
    m_config->sync();
}

void Appearance::setAnimationLevel(AnimationLevel level)
{
    if (level == m_animationLevel) {
        return;
    }
    static const QStringList names = {u"Full"_s, u"Reduced"_s, u"Minimal"_s};
    write("AnimationLevel", names.value(level, u"Full"_s));
    // KWin and KDE applications follow the global animation speed
    // (kdeglobals [KDE] AnimationDurationFactor; 0 turns animations off).
    static const QList<double> factors = {1.0, 0.5, 0.0};
    KConfigGroup kde = KSharedConfig::openConfig(u"kdeglobals"_s)->group(u"KDE"_s);
    kde.writeEntry("AnimationDurationFactor", factors.value(level, 1.0), KConfig::Notify);
    kde.sync();
    m_animationLevel = level;
    Q_EMIT animationLevelChanged();
    writeTerminalColors(m_darkTheme, false);
    reloadTerminals();
}

qreal Appearance::glassTint() const
{
    return m_glassTint;
}

void Appearance::setGlassTint(qreal tint)
{
    tint = std::clamp(tint, 0.0, 1.0);
    if (qFuzzyCompare(tint, m_glassTint)) {
        return;
    }
    write("GlassTint", tint);
    m_glassTint = tint;
    Q_EMIT glassChanged();

    // Clear glass also blurs less: KWin's blur has one strength for every
    // surface (kwinrc [Effect-blur] BlurStrength, 1 to 15), from 3 at the
    // clear end, where what is behind stays recognisable, to 15 at the
    // tinted end. The same line is in the system's kwinrc for the default.
    const auto kwinrc = KSharedConfig::openConfig(u"kwinrc"_s);
    KConfigGroup blur(kwinrc, u"Effect-blur"_s);
    const int strength = blurStrength(tint);
    if (blur.readEntry("BlurStrength", 0) != strength) {
        blur.writeEntry("BlurStrength", strength);
        kwinrc->sync();
        auto message = QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/Effects"_s, u"org.kde.kwin.Effects"_s, u"reconfigureEffect"_s);
        message.setArguments({u"blur"_s});
        QDBusConnection::sessionBus().asyncCall(message);
    }
}

int Appearance::blurStrength(qreal tint)
{
    return qRound(3 + 12 * std::clamp(tint, 0.0, 1.0));
}

bool Appearance::reduceTransparency() const
{
    return m_reduceTransparency;
}

void Appearance::setReduceTransparency(bool reduce)
{
    if (reduce == m_reduceTransparency) {
        return;
    }
    write("ReduceTransparency", reduce);
    m_reduceTransparency = reduce;
    Q_EMIT glassChanged();
    writeTerminalColors(m_darkTheme, false);
    reloadTerminals();
}

QString Appearance::windowButtonStyle() const
{
    return m_windowButtonStyle;
}

void Appearance::setWindowButtonStyle(const QString &style)
{
    if (style == m_windowButtonStyle || (style != u"selvara"_s && style != u"circles"_s && style != u"classic"_s)) {
        return;
    }
    write("WindowButtonStyle", style);
    m_windowButtonStyle = style;
    Q_EMIT windowButtonStyleChanged();
}

qreal Appearance::backdropLuminance() const
{
    return m_backdropLuminance;
}

void Appearance::setBackdropLuminance(qreal luminance)
{
    luminance = std::clamp(luminance, 0.0, 1.0);
    if (qFuzzyCompare(luminance, m_backdropLuminance)) {
        return;
    }
    m_backdropLuminance = luminance;
    Q_EMIT backdropLuminanceChanged();
}

Appearance::AnimationLevel Appearance::animationLevel() const
{
    return m_animationLevel;
}

qreal Appearance::animationScale() const
{
    switch (m_animationLevel) {
    case Full:
        return 1.0;
    case Reduced:
        return 0.6;
    case Minimal:
        return 0.0;
    }
    return 1.0;
}

QColor Appearance::accentColor() const
{
    return m_accentColor.isValid() ? m_accentColor : defaultAccentColor();
}

QColor Appearance::defaultAccentColor() const
{
    return QColor(QStringLiteral("@DISTRO_COLOR_ACCENT@"));
}

// KDE's colour schemes take the accent from kdeglobals [General]
// AccentColor whenever a scheme is applied (plasma-workspace
// colorsapplicator), also when the light or dark appearance changes; the
// tool applies it to the running applications now.
void Appearance::setAccentColor(const QColor &color)
{
    if (!color.isValid() || color == accentColor()) {
        return;
    }
    write("AccentColor", color);
    KConfigGroup general = m_globals->group(u"General"_s);
    general.writeEntry("AccentColor", color, KConfig::Notify);
    m_globals->sync();
    // The widget style (the buttons and menus of Qt applications) is drawn
    // in the accent too (distro-artwork).
    QProcess::startDetached(u"/usr/lib/@DISTRO_ID@/kvantum-accent"_s,
                            {u"--apply"_s, u"@DISTRO_NAME@"_s, u"@DISTRO_COLOR_ACCENT@"_s});
    // When the tool is done, this process rereads kdeglobals and tells
    // every application to reload its palette (KGlobalSettings
    // notifyChange, PaletteChanged): a process that has just written
    // kdeglobals itself would otherwise keep its old colours until restart.
    auto tool = new QProcess(this);
    connect(tool, &QProcess::finished, this, [this, tool] {
        m_globals->reparseConfiguration();
        auto message = QDBusMessage::createSignal(u"/KGlobalSettings"_s, u"org.kde.KGlobalSettings"_s, u"notifyChange"_s);
        message << 0 << 0;
        QDBusConnection::sessionBus().send(message);
        tool->deleteLater();
    });
    tool->start(u"plasma-apply-colorscheme"_s, {u"--accent-color"_s, color.name()});
    m_accentColor = color;
    Q_EMIT accentColorChanged();
}
