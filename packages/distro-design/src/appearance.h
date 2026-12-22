// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KConfigWatcher>
#include <KSharedConfig>

#include <QColor>
#include <QStringList>
#include <QObject>
#include <QtQmlIntegration>

// The appearance settings every @DISTRO_NAME@ component follows, from
// @DISTRO_ID@rc [Appearance], updated live when the Welcome app or System
// Settings change them (they write with KConfig::Notify).
class Appearance : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(AnimationLevel animationLevel READ animationLevel NOTIFY animationLevelChanged)
    Q_PROPERTY(qreal animationScale READ animationScale NOTIFY animationLevelChanged)
    // Selvara Glass (ADR-0134): how tinted the translucent surfaces are,
    // from 0 (clear) to 1 (tinted), and whether transparency is off.
    Q_PROPERTY(qreal glassTint READ glassTint WRITE setGlassTint NOTIFY glassChanged)
    Q_PROPERTY(bool reduceTransparency READ reduceTransparency WRITE setReduceTransparency NOTIFY glassChanged)
    // Average relative luminance (0 to 1) of what lies behind the shell's
    // surfaces, set by the shell from the wallpaper; the tokens raise the
    // surfaces' opacity until text keeps a 4.5:1 contrast over it.
    Q_PROPERTY(qreal backdropLuminance READ backdropLuminance WRITE setBackdropLuminance NOTIFY backdropLuminanceChanged)
    // Whether KWin's blur effect is running; it is off on software
    // rendering, and then glass surfaces are drawn opaque.
    Q_PROPERTY(bool blurAvailable READ blurAvailable NOTIFY blurAvailableChanged)
    // Graphics drawn by a graphics card: false with Qt's software renderer
    // and with OpenGL drawn by the processor (llvmpipe, softpipe), where
    // Selvara Glass is a plain surface (docs/beta1-spec.md 5.10, ADR-0370).
    Q_PROPERTY(bool hardwareGraphics READ hardwareGraphics CONSTANT)
    // "linux" (default) or "macos" (ADR-0143).
    Q_PROPERTY(QString shortcutScheme READ shortcutScheme WRITE setShortcutScheme NOTIFY shortcutSchemeChanged)
    // The light or dark appearance, from the colour scheme in use.
    Q_PROPERTY(bool darkTheme READ darkTheme NOTIFY darkThemeChanged)
    // The system accent (ADR-0175): selections, focus rings, switches and
    // highlights in the shell, our apps and, through the colour scheme,
    // KDE's applications. The default comes from branding.env.
    Q_PROPERTY(QColor accentColor READ accentColor WRITE setAccentColor NOTIFY accentColorChanged)
    Q_PROPERTY(QColor defaultAccentColor READ defaultAccentColor CONSTANT)
    // The side of the window buttons (docs/beta1-signature-features.md 3):
    // right by default, in the order minimise, maximise, close; on the left
    // close, minimise, maximise. The decoration and GTK's header bars follow.
    Q_PROPERTY(bool buttonsOnLeft READ buttonsOnLeft WRITE setButtonsOnLeft NOTIFY buttonsOnLeftChanged)
    // The look of the window buttons: "selvara" (dot symbols, the default),
    // "circles" (coloured circles) or "classic" (icons). Kept in
    // @DISTRO_ID@rc [Appearance] WindowButtonStyle, which the window
    // decoration watches.
    Q_PROPERTY(QString windowButtonStyle READ windowButtonStyle WRITE setWindowButtonStyle NOTIFY windowButtonStyleChanged)

public:
    // docs/brief.md section 5.10. Durations scale by 1, 0.6 and 0; Reduced
    // also drops spring overshoot. Full by default on every computer; only
    // the user lowers it (ADR-0172).
    enum AnimationLevel {
        Full,
        Reduced,
        Minimal,
    };
    Q_ENUM(AnimationLevel)

    explicit Appearance(QObject *parent = nullptr);

    AnimationLevel animationLevel() const;
    // Writing the settings stores them for every component (Notify).
    Q_INVOKABLE void setAnimationLevel(AnimationLevel level);
    qreal animationScale() const;

    qreal glassTint() const;
    // KWin's blur strength for a glass tint.
    static int blurStrength(qreal tint);
    void setGlassTint(qreal tint);
    bool reduceTransparency() const;
    void setReduceTransparency(bool reduce);
    QString windowButtonStyle() const;
    void setWindowButtonStyle(const QString &style);
    qreal backdropLuminance() const;
    void setBackdropLuminance(qreal luminance);
    bool blurAvailable() const;
    bool hardwareGraphics() const;
    bool darkTheme() const;

    QColor accentColor() const;
    // Stores the accent for every component (Notify), in kdeglobals for
    // KDE's colour schemes, and applies it to the running applications.
    void setAccentColor(const QColor &color);
    QColor defaultAccentColor() const;
    QString shortcutScheme() const;
    void setShortcutScheme(const QString &scheme);
    bool buttonsOnLeft() const;
    // Writes the order into kwinrc (ButtonsOnLeft, ButtonsOnRight, Notify)
    // and asks KWin to reconfigure; writes GTK's decoration layout into
    // settings.ini of GTK 3 and 4 and GSettings
    // org.gnome.desktop.wm.preferences button-layout, which GTK reads on
    // Wayland directly or through the settings portal.
    void setButtonsOnLeft(bool left);
    // KWin's button letters for each side: {left, right}.
    static QStringList kwinButtonOrder(bool left);
    // GTK's decoration layout, for example "close,minimize,maximize:".
    static QString gtkDecorationLayout(bool left);

    // Switches the whole appearance (ADR-0132, ADR-0133): colour scheme,
    // the icon theme's matching variant, the window decoration's variant,
    // and the global theme the next session starts from.
    Q_INVOKABLE void setDarkTheme(bool dark);

Q_SIGNALS:
    void animationLevelChanged();
    void glassChanged();
    void backdropLuminanceChanged();
    void blurAvailableChanged();
    void darkThemeChanged();
    void shortcutSchemeChanged();
    void accentColorChanged();
    void buttonsOnLeftChanged();
    void windowButtonStyleChanged();

private:
    void read();

    KSharedConfig::Ptr m_config;
    KConfigWatcher::Ptr m_watcher;
    KSharedConfig::Ptr m_globals;
    KConfigWatcher::Ptr m_globalsWatcher;
    KSharedConfig::Ptr m_kwin;
    KConfigWatcher::Ptr m_kwinWatcher;
    bool m_darkTheme = true;
    QColor m_accentColor;
    void write(const char *key, const QVariant &value);
    Q_SLOT void checkBlur();
    void readTheme();
    static void writeTerminalColors(bool dark, bool create);
    // Asks the open kitty terminals to read the appearance again.
    void reloadTerminals();
    bool m_started = false;
    static void applyDarkThemeFiles(bool dark);

    AnimationLevel m_animationLevel = Full;
    qreal m_glassTint = 0.5;
    bool m_reduceTransparency = false;
    QString m_windowButtonStyle = QStringLiteral("selvara");
    qreal m_backdropLuminance = 0.1;
    bool m_blurAvailable = false;
};
