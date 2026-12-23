// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <KConfigGroup>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QProcess>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

// Settings > Accessibility (ADR-0168). Every switch writes the key the KDE
// component reads, with change notification, so it applies at once
// (verified in plasma-desktop, kwin 6.3.6):
// - screen reader: kaccessrc [ScreenReader] Enabled, then kaccess reloads
//   and starts Orca;
// - zoom: kwinrc [Plugins] zoomEnabled and KWin's zoom effect loaded or
//   unloaded over D-Bus;
// - sticky and bounce keys: kaccessrc [Keyboard], KWin's StickyKeys and
//   BounceKeys plugins watch it;
// - screen flash for alerts: kaccessrc [Bell] VisibleBell, KWin's system
//   bell effect watches it.
// Reduce motion and reduce transparency are @DISTRO_NAME@'s own settings
// (Appearance in the design module) and live in the page's QML.
class AccessibilityModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool screenReaderInstalled READ screenReaderInstalled CONSTANT)
    Q_PROPERTY(bool screenReader READ screenReader WRITE setScreenReader NOTIFY changed)
    Q_PROPERTY(bool zoom READ zoom WRITE setZoom NOTIFY changed)
    Q_PROPERTY(bool stickyKeys READ stickyKeys WRITE setStickyKeys NOTIFY changed)
    Q_PROPERTY(bool bounceKeys READ bounceKeys WRITE setBounceKeys NOTIFY changed)
    Q_PROPERTY(bool keyboardInstalled READ keyboardInstalled CONSTANT)
    Q_PROPERTY(bool keyboardAtLogin READ keyboardAtLogin WRITE setKeyboardAtLogin NOTIFY changed)
    Q_PROPERTY(bool flashScreen READ flashScreen WRITE setFlashScreen NOTIFY changed)

public:
    AccessibilityModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_access(KSharedConfig::openConfig(u"kaccessrc"_s, KConfig::NoGlobals))
        , m_kwin(KSharedConfig::openConfig(u"kwinrc"_s, KConfig::NoGlobals))
        , m_own(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s, KConfig::NoGlobals))
    {
        setButtons(NoAdditionalButton);
    }

    bool screenReaderInstalled() const
    {
        return !QStandardPaths::findExecutable(u"orca"_s).isEmpty();
    }

    bool screenReader() const
    {
        return m_access->group(u"ScreenReader"_s).readEntry("Enabled", false);
    }
    void setScreenReader(bool on)
    {
        write(m_access, u"ScreenReader"_s, "Enabled", on);
        // kaccess is unique: starting it again makes the running one read
        // the setting and start or stop Orca.
        QProcess::startDetached(u"kaccess"_s, {});
    }

    bool zoom() const
    {
        return m_kwin->group(u"Plugins"_s).readEntry("zoomEnabled", true);
    }
    void setZoom(bool on)
    {
        write(m_kwin, u"Plugins"_s, "zoomEnabled", on);
        auto message = QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/Effects"_s, u"org.kde.kwin.Effects"_s,
                                                      on ? u"loadEffect"_s : u"unloadEffect"_s);
        message << u"zoom"_s;
        QDBusConnection::sessionBus().asyncCall(message);
    }

    bool stickyKeys() const
    {
        return m_access->group(u"Keyboard"_s).readEntry("StickyKeys", false);
    }
    void setStickyKeys(bool on)
    {
        write(m_access, u"Keyboard"_s, "StickyKeys", on);
    }

    bool bounceKeys() const
    {
        return m_access->group(u"Keyboard"_s).readEntry("BounceKeys", false);
    }
    void setBounceKeys(bool on)
    {
        write(m_access, u"Keyboard"_s, "BounceKeys", on);
    }

    bool keyboardInstalled() const
    {
        return !QStandardPaths::findExecutable(u"@DISTRO_ID@-keyboard"_s).isEmpty();
    }

    // Read by the keyboard's autostart entry (distro-keyboard).
    bool keyboardAtLogin() const
    {
        return m_own->group(u"Keyboard"_s).readEntry("OpenAtLogin", false);
    }
    void setKeyboardAtLogin(bool on)
    {
        write(m_own, u"Keyboard"_s, "OpenAtLogin", on);
        if (on) {
            openKeyboard();
        }
    }

    Q_INVOKABLE void openKeyboard()
    {
        // A second start shows the one that runs.
        QProcess::startDetached(u"/usr/bin/@DISTRO_ID@-keyboard"_s, {});
    }

    bool flashScreen() const
    {
        return m_access->group(u"Bell"_s).readEntry("VisibleBell", false);
    }
    void setFlashScreen(bool on)
    {
        write(m_access, u"Bell"_s, "VisibleBell", on);
    }

Q_SIGNALS:
    void changed();

private:
    void write(const KSharedConfig::Ptr &config, const QString &group, const char *key, bool value)
    {
        KConfigGroup g = config->group(group);
        g.writeEntry(key, value, KConfig::Notify);
        config->sync();
        Q_EMIT changed();
    }

    KSharedConfig::Ptr m_access;
    KSharedConfig::Ptr m_kwin;
    KSharedConfig::Ptr m_own;
};

K_PLUGIN_CLASS_WITH_JSON(AccessibilityModule, "kcm_@DISTRO_ID@_accessibility.json")

#include "accessibilitymodule.moc"
