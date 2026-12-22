// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <KConfigGroup>
#include <KConfigWatcher>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QStandardPaths>
#include <QVariantMap>

#include <algorithm>

using namespace Qt::StringLiterals;

// Settings > General, also the start page of System Settings (ADR-0154):
// the everyday options of KDE's General Behavior page, which @DISTRO_NAME@
// hides, under plain names. Same keys as that page (plasma-desktop 6.3
// workspaceoptions): kdeglobals [KDE] SingleClick,
// ScrollbarLeftClickNavigatesByPage, SmoothScroll; kwinrc [Wayland]
// EnablePrimarySelection; and, moved here from the Dock page, the screen
// corners and the title bar double click of KWin. Changes apply at once.
class GeneralModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool singleClick READ singleClick WRITE setSingleClick NOTIFY changed)
    Q_PROPERTY(bool scrollByPage READ scrollByPage WRITE setScrollByPage NOTIFY changed)
    Q_PROPERTY(bool smoothScroll READ smoothScroll WRITE setSmoothScroll NOTIFY changed)
    Q_PROPERTY(bool middleClickPaste READ middleClickPaste WRITE setMiddleClickPaste NOTIFY changed)
    // What the pointer does in each corner of the screen (Nightly 2, F4):
    // {"topleft": "overview", "topright": "off", ...}; the actions are
    // "off", "overview" (all windows: Panorama, or KWin's overview without
    // it), "desktop" (shows the desktop) and "lock" (locks the screen).
    Q_PROPERTY(QVariantMap hotCorners READ hotCorners NOTIFY changed)
    // "Maximize", "Minimize" or "Nothing": KWin's title bar double click.
    Q_PROPERTY(QString titleBarDoubleClick READ titleBarDoubleClick WRITE setTitleBarDoubleClick NOTIFY changed)
    // Tiled windows (ADR-0795): kwinrc [Script-@DISTRO_ID@_tiling] Enabled,
    // read by the KWin script of @DISTRO_ID@-tiling; the Control Center
    // tile and Meta+Shift+T write the same key. False when the package is
    // missing, and tilingAvailable hides the row.
    Q_PROPERTY(bool tiling READ tiling WRITE setTiling NOTIFY changed)
    Q_PROPERTY(bool tilingAvailable READ tilingAvailable CONSTANT)


public:
    GeneralModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_globals(KSharedConfig::openConfig(u"kdeglobals"_s), u"KDE"_s)
        , m_kwinrc(KSharedConfig::openConfig(u"kwinrc"_s))
        , m_kwin(m_kwinrc, u"Wayland"_s)
        , m_kwinWatcher(KConfigWatcher::create(m_kwinrc))
    {
        setButtons(NoAdditionalButton);
        connect(m_kwinWatcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
            if (group.name() == tilingGroup()) {
                Q_EMIT changed();
            }
        });
    }

    bool tilingAvailable() const
    {
        return !QStandardPaths::locate(QStandardPaths::GenericDataLocation, u"kwin/scripts/@DISTRO_ID@_tiling/metadata.json"_s).isEmpty();
    }
    bool tiling() const
    {
        return tilingAvailable() && m_kwinrc->group(tilingGroup()).readEntry("Enabled", false);
    }
    // The same steps as the shell's Tiling::apply: the setting, the
    // motion effect with it, and KWin reads its settings again.
    void setTiling(bool on)
    {
        if (on == tiling() || !tilingAvailable()) {
            return;
        }
        m_kwinrc->group(tilingGroup()).writeEntry("Enabled", on, KConfig::Notify);
        m_kwinrc->group(u"Plugins"_s).writeEntry("@DISTRO_ID@_tiling_motionEnabled", on);
        m_kwinrc->sync();
        callEffects(on ? u"loadEffect"_s : u"unloadEffect"_s, u"@DISTRO_ID@_tiling_motion"_s);
        QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/KWin"_s, u"org.kde.KWin"_s, u"reconfigure"_s));
        Q_EMIT changed();
    }

    bool singleClick() const
    {
        return m_globals.readEntry("SingleClick", false);
    }
    void setSingleClick(bool value)
    {
        write(m_globals, "SingleClick", value);
    }
    bool scrollByPage() const
    {
        return m_globals.readEntry("ScrollbarLeftClickNavigatesByPage", false);
    }
    void setScrollByPage(bool value)
    {
        write(m_globals, "ScrollbarLeftClickNavigatesByPage", value);
    }
    bool smoothScroll() const
    {
        return m_globals.readEntry("SmoothScroll", true);
    }
    void setSmoothScroll(bool value)
    {
        write(m_globals, "SmoothScroll", value);
    }
    bool middleClickPaste() const
    {
        return m_kwin.readEntry("EnablePrimarySelection", true);
    }
    void setMiddleClickPaste(bool value)
    {
        write(m_kwin, "EnablePrimarySelection", value);
    }

    // KWin's ElectricBorder values (src/effect/globals.h, KWin 6.3.6).
    static constexpr int BorderBottomRight = 3;
    static constexpr int BorderBottomLeft = 5;
    static constexpr int BorderTopLeft = 7;
    static constexpr int BorderTopRight = 1;
    static constexpr int BorderNone = 9;

    struct Corner {
        QString name;
        QString key; // the key of kwinrc [ElectricBorders]
        int border;
    };
    static QList<Corner> corners()
    {
        return {{u"topleft"_s, u"TopLeft"_s, BorderTopLeft},
                {u"topright"_s, u"TopRight"_s, BorderTopRight},
                {u"bottomleft"_s, u"BottomLeft"_s, BorderBottomLeft},
                {u"bottomright"_s, u"BottomRight"_s, BorderBottomRight}};
    }
    static QString panoramaGroup()
    {
        return u"Effect-@DISTRO_ID@_panorama"_s;
    }

    // The overview effects take the corners that open them: KWin's as a
    // list, Panorama's as the one corner it reads.
    QList<int> overviewBorders() const
    {
        return m_kwinrc->group(u"Effect-overview"_s).readEntry("BorderActivate", QList<int>());
    }

    QString cornerAction(const Corner &corner) const
    {
        const QString action = m_kwinrc->group(u"ElectricBorders"_s).readEntry(corner.key, u"None"_s);
        if (action == u"ShowDesktop"_s) {
            return u"desktop"_s;
        }
        if (action == u"LockScreen"_s) {
            return u"lock"_s;
        }
        return overviewBorders().contains(corner.border) ? u"overview"_s : u"off"_s;
    }

    QVariantMap hotCorners() const
    {
        QVariantMap map;
        for (const Corner &corner : corners()) {
            map.insert(corner.name, cornerAction(corner));
        }
        return map;
    }

    // Panorama (or the overview) can open from one corner at a time: choosing
    // it for another corner takes it off the first.
    Q_INVOKABLE void setHotCorner(const QString &name, const QString &action)
    {
        const QList<Corner> all = corners();
        const auto it = std::find_if(all.cbegin(), all.cend(), [&name](const Corner &corner) {
            return corner.name == name;
        });
        if (it == all.cend() || (action != u"off"_s && action != u"overview"_s && action != u"desktop"_s && action != u"lock"_s)) {
            return;
        }
        KConfigGroup borders = m_kwinrc->group(u"ElectricBorders"_s);
        borders.writeEntry(it->key, action == u"desktop"_s ? u"ShowDesktop"_s : action == u"lock"_s ? u"LockScreen"_s : u"None"_s);
        // The overview corner: the one chosen, or none.
        int overview = overviewBorders().value(0, BorderNone);
        if (action == u"overview"_s) {
            overview = it->border;
        } else if (overview == it->border) {
            overview = BorderNone;
        }
        m_kwinrc->group(u"Effect-overview"_s).writeEntry("BorderActivate", QList<int>{overview});
        m_kwinrc->group(panoramaGroup()).writeEntry("BorderActivate", overview);
        m_kwinrc->sync();
        QDBusConnection::sessionBus().send(QDBusMessage::createSignal(u"/KWin"_s, u"org.kde.KWin"_s, u"reloadConfig"_s));
        callEffects(u"reconfigureEffect"_s, u"overview"_s);
        // Panorama's corner is read when it is loaded (its main.qml): load it
        // again so the new corner is the one that answers.
        callEffects(u"unloadEffect"_s, u"@DISTRO_ID@_panorama"_s);
        callEffects(u"loadEffect"_s, u"@DISTRO_ID@_panorama"_s);
        Q_EMIT changed();
    }

    QString titleBarDoubleClick() const
    {
        const QString command = m_kwinrc->group(u"Windows"_s).readEntry("TitlebarDoubleClickCommand", u"Maximize"_s);
        return command == u"Minimize"_s || command == u"Nothing"_s ? command : u"Maximize"_s;
    }
    void setTitleBarDoubleClick(const QString &command)
    {
        KConfigGroup windows = m_kwinrc->group(u"Windows"_s);
        windows.writeEntry("TitlebarDoubleClickCommand", command);
        m_kwinrc->sync();
        QDBusConnection::sessionBus().send(QDBusMessage::createSignal(u"/KWin"_s, u"org.kde.KWin"_s, u"reloadConfig"_s));
        Q_EMIT changed();
    }

Q_SIGNALS:
    void changed();

private:
    void write(KConfigGroup &group, const char *key, bool value)
    {
        group.writeEntry(key, value, KConfig::Notify);
        group.sync();
        Q_EMIT changed();
    }

    static QString tilingGroup()
    {
        return u"Script-@DISTRO_ID@_tiling"_s;
    }

    static void callEffects(const QString &method, const QString &effect)
    {
        QDBusMessage call = QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/Effects"_s, u"org.kde.kwin.Effects"_s, method);
        call << effect;
        QDBusConnection::sessionBus().asyncCall(call);
    }

    KConfigGroup m_globals;
    KSharedConfig::Ptr m_kwinrc;
    KConfigGroup m_kwin;
    KConfigWatcher::Ptr m_kwinWatcher;
};

K_PLUGIN_CLASS_WITH_JSON(GeneralModule, "kcm_landingpage.json")

#include "generalmodule.moc"
