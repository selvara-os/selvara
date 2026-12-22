// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <KApplicationTrader>
#include <KConfigGroup>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KService>
#include <KLocalizedString>
#include <KSharedConfig>

#include <QCollator>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusReply>
#include <QKeySequence>
#include <QStandardPaths>
#include <QVariantMap>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
// The keys of tiled windows (ADR-0795): the shortcuts of the KWin script
// of @DISTRO_ID@-tiling (component "kwin", names from its main.qml) and the
// shell's on and off switch. The defaults are the script's own; KWin
// registers a script's shortcut without a default, so Reset uses these.
struct TilingKey {
    const char *component;
    const char *name;
    KLocalizedString text;
    QKeyCombination key;
};

QList<TilingKey> tilingKeys()
{
    const auto meta = Qt::MetaModifier;
    const auto ctrl = Qt::ControlModifier;
    const auto shift = Qt::ShiftModifier;
    const auto alt = Qt::AltModifier;
    return {
        {"@DISTRO_ID@-shell", "toggle_tiled_windows", ki18nc("@label tiled windows shortcut", "Turn tiled windows on or off"), QKeyCombination(meta | shift, Qt::Key_T)},
        {"kwin", "@DISTRO_ID@-tiling-focus-left", ki18nc("@label tiled windows shortcut", "Focus the window on the left"), QKeyCombination(meta | ctrl | alt, Qt::Key_Left)},
        {"kwin", "@DISTRO_ID@-tiling-focus-right", ki18nc("@label tiled windows shortcut", "Focus the window on the right"), QKeyCombination(meta | ctrl | alt, Qt::Key_Right)},
        {"kwin", "@DISTRO_ID@-tiling-focus-up", ki18nc("@label tiled windows shortcut", "Focus the window above"), QKeyCombination(meta | ctrl | alt, Qt::Key_Up)},
        {"kwin", "@DISTRO_ID@-tiling-focus-down", ki18nc("@label tiled windows shortcut", "Focus the window below"), QKeyCombination(meta | ctrl | alt, Qt::Key_Down)},
        {"kwin", "@DISTRO_ID@-tiling-move-left", ki18nc("@label tiled windows shortcut", "Move the window left"), QKeyCombination(meta | ctrl | alt | shift, Qt::Key_Left)},
        {"kwin", "@DISTRO_ID@-tiling-move-right", ki18nc("@label tiled windows shortcut", "Move the window right"), QKeyCombination(meta | ctrl | alt | shift, Qt::Key_Right)},
        {"kwin", "@DISTRO_ID@-tiling-move-up", ki18nc("@label tiled windows shortcut", "Move the window up"), QKeyCombination(meta | ctrl | alt | shift, Qt::Key_Up)},
        {"kwin", "@DISTRO_ID@-tiling-move-down", ki18nc("@label tiled windows shortcut", "Move the window down"), QKeyCombination(meta | ctrl | alt | shift, Qt::Key_Down)},
        {"kwin", "@DISTRO_ID@-tiling-side-left", ki18nc("@label tiled windows shortcut", "Put the window along the left side"), QKeyCombination(meta | shift, Qt::Key_H)},
        {"kwin", "@DISTRO_ID@-tiling-side-right", ki18nc("@label tiled windows shortcut", "Put the window along the right side"), QKeyCombination(meta | shift, Qt::Key_L)},
        {"kwin", "@DISTRO_ID@-tiling-side-top", ki18nc("@label tiled windows shortcut", "Put the window along the top"), QKeyCombination(meta | shift, Qt::Key_K)},
        {"kwin", "@DISTRO_ID@-tiling-side-bottom", ki18nc("@label tiled windows shortcut", "Put the window along the bottom"), QKeyCombination(meta | shift, Qt::Key_J)},
        {"kwin", "@DISTRO_ID@-tiling-narrower", ki18nc("@label tiled windows shortcut", "Make the window narrower"), QKeyCombination(meta | ctrl | alt, Qt::Key_H)},
        {"kwin", "@DISTRO_ID@-tiling-wider", ki18nc("@label tiled windows shortcut", "Make the window wider"), QKeyCombination(meta | ctrl | alt, Qt::Key_L)},
        {"kwin", "@DISTRO_ID@-tiling-shorter", ki18nc("@label tiled windows shortcut", "Make the window shorter"), QKeyCombination(meta | ctrl | alt, Qt::Key_K)},
        {"kwin", "@DISTRO_ID@-tiling-taller", ki18nc("@label tiled windows shortcut", "Make the window taller"), QKeyCombination(meta | ctrl | alt, Qt::Key_J)},
        {"kwin", "@DISTRO_ID@-tiling-float", ki18nc("@label tiled windows shortcut", "Let the window float or tile it again"), QKeyCombination(meta | shift, Qt::Key_F)},
        {"kwin", "@DISTRO_ID@-tiling-split", ki18nc("@label tiled windows shortcut", "Turn the split"), QKeyCombination(Qt::Key(0))},
        {"kwin", "@DISTRO_ID@-tiling-fullscreen", ki18nc("@label tiled windows shortcut", "Full screen"), QKeyCombination(Qt::Key(0))},
        {"kwin", "@DISTRO_ID@-tiling-monocle", ki18nc("@label tiled windows shortcut", "Show one window at a time"), QKeyCombination(Qt::Key(0))},
        {"kwin", "@DISTRO_ID@-tiling-close", ki18nc("@label tiled windows shortcut", "Close the window"), QKeyCombination(meta, Qt::Key_Q)},
        {"kwin", "@DISTRO_ID@-tiling-terminal", ki18nc("@label tiled windows shortcut", "Open the terminal"), QKeyCombination(meta, Qt::Key_Return)},
        {"kwin", "@DISTRO_ID@-tiling-scratchpad", ki18nc("@label tiled windows shortcut", "Show or hide the scratchpad"), QKeyCombination(Qt::Key(0))},
        {"kwin", "@DISTRO_ID@-tiling-to-scratchpad", ki18nc("@label tiled windows shortcut", "Move the window to the scratchpad or back"), QKeyCombination(Qt::Key(0))},
    };
}

// Hyprland's keys as keys/bindings.h of @DISTRO_ID@-tiling gives them.
struct HyprlandKey {
    KLocalizedString text;
    const char *keys;
};

QList<HyprlandKey> hyprlandKeys()
{
    return {
        {ki18nc("@label tiled windows shortcut", "Focus another window"), "Meta+Left, Meta+Right, Meta+Up, Meta+Down"},
        {ki18nc("@label tiled windows shortcut", "Move the window"), "Meta+Shift+Left, Meta+Shift+Right, Meta+Shift+Up, Meta+Shift+Down"},
        {ki18nc("@label tiled windows shortcut", "Change the size"), "Meta+Ctrl+Left, Meta+Ctrl+Right, Meta+Ctrl+Up, Meta+Ctrl+Down"},
        {ki18nc("@label tiled windows shortcut", "Let the window float or tile it again"), "Meta+V"},
        {ki18nc("@label tiled windows shortcut", "Turn the split"), "Meta+J"},
        {ki18nc("@label tiled windows shortcut", "Full screen"), "Meta+F"},
        {ki18nc("@label tiled windows shortcut", "Show one window at a time"), "Meta+Alt+F"},
        {ki18nc("@label tiled windows shortcut", "Close the window"), "Meta+Q"},
        {ki18nc("@label tiled windows shortcut", "Open the terminal"), "Meta+Enter"},
        {ki18nc("@label tiled windows shortcut", "Open the file manager"), "Meta+E"},
        {ki18nc("@label tiled windows shortcut", "Search"), "Meta+R"},
        {ki18nc("@label tiled windows shortcut", "Go to desktop 1 to 10"), "Meta+1 … Meta+0"},
        {ki18nc("@label tiled windows shortcut", "Move the window to desktop 1 to 10"), "Meta+Shift+1 … Meta+Shift+0"},
        {ki18nc("@label tiled windows shortcut", "Show or hide the scratchpad"), "Meta+S"},
        {ki18nc("@label tiled windows shortcut", "Move the window to the scratchpad or back"), "Meta+Shift+S"},
    };
}

// The global shortcuts server (KF6 kglobalaccel, interface
// org.kde.KGlobalAccel in kf6_org.kde.KGlobalAccel.xml): an action is
// [component, action, component name, action name]; keys are
// QKeyCombination::toCombined() values.
QDBusMessage accelCall(const QString &method)
{
    return QDBusMessage::createMethodCall(u"org.kde.kglobalaccel"_s, u"/kglobalaccel"_s, u"org.kde.KGlobalAccel"_s, method);
}
}

// Settings > Keyboard > Shortcut Scheme (ADR-0143). The scheme is written
// through the Appearance singleton of org.@DISTRO_ID@.design and applies at
// once. What the Super key does on its own (Nightly 2, F5) is written here,
// in @DISTRO_ID@rc [Input], which the shell reads when KWin reports the key.
class ShortcutsModule : public KQuickConfigModule
{
    Q_OBJECT
    // "search", "startmenu", "applications", "panorama", "app" or "none".
    Q_PROPERTY(QString superKey READ superKey WRITE setSuperKey NOTIFY changed)
    // The application "app" opens, by desktop id without ".desktop".
    Q_PROPERTY(QString superKeyApp READ superKeyApp WRITE setSuperKeyApp NOTIFY changed)
    // [{id, name, icon}], sorted by name.
    Q_PROPERTY(QVariantList apps READ apps CONSTANT)
    // [{index, text, shortcut, isDefault}] for tiled windows; empty
    // without @DISTRO_ID@-tiling.
    Q_PROPERTY(QVariantList tilingShortcuts READ tilingShortcuts NOTIFY tilingChanged)

    // "selvara" or "hyprland" (@DISTRO_ID@rc [Tiling] ShortcutSet); without
    // a choice, hyprland with the Linux scheme and selvara with macOS.
    Q_PROPERTY(QString tilingSet READ tilingSet WRITE setTilingSet NOTIFY tilingChanged)
    // [{text, keys}]
    Q_PROPERTY(QVariantList hyprland READ hyprland CONSTANT)
    // [{key, action}]: what gave a key up while the Hyprland set is on.
    Q_PROPERTY(QVariantList movedAside READ movedAside NOTIFY tilingChanged)

public:
    QString tilingSet() const
    {
        m_config->reparseConfiguration();
        const bool macos = m_config->group(u"Input"_s).readEntry("ShortcutScheme", u"linux"_s) == u"macos"_s;
        return m_config->group(u"Tiling"_s).readEntry("ShortcutSet", macos ? u"selvara"_s : u"hyprland"_s) == u"hyprland"_s ? u"hyprland"_s : u"selvara"_s;
    }
    void setTilingSet(const QString &set)
    {
        KConfigGroup group = m_config->group(u"Tiling"_s);
        group.writeEntry("ShortcutSet", set, KConfig::Notify);
        group.sync();
        // The keys change at once; the list is read again when they have.
        QDBusConnection::sessionBus().call(QDBusMessage::createMethodCall(u"org.@DISTRO_ID@.TilingKeys"_s, u"/TilingKeys"_s, u"org.@DISTRO_ID@.TilingKeys"_s, u"Sync"_s), QDBus::Block, 5000);
        Q_EMIT tilingChanged();
    }
    QVariantList hyprland() const
    {
        QVariantList out;
        const QList<HyprlandKey> keys = hyprlandKeys();
        for (const HyprlandKey &key : keys) {
            out.append(QVariantMap{{u"text"_s, key.text.toString()}, {u"keys"_s, QString::fromUtf8(key.keys)}});
        }
        return out;
    }
    QVariantList movedAside() const
    {
        const KConfig config(u"@DISTRO_ID@tilingrc"_s, KConfig::SimpleConfig);
        const KConfigGroup moved = config.group(u"Moved"_s);
        QVariantList out;
        const QStringList keys = moved.keyList();
        for (const QString &key : keys) {
            out.append(QVariantMap{{u"key"_s, key}, {u"action"_s, moved.readEntry(key)}});
        }
        return out;
    }

    ShortcutsModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
    {
        setButtons(NoAdditionalButton);
        const KService::List services = KApplicationTrader::query([](const KService::Ptr &service) {
            return !service->noDisplay() && !service->storageId().isEmpty();
        });
        for (const KService::Ptr &service : services) {
            QString id = service->storageId();
            id.chop(id.endsWith(u".desktop"_s) ? 8 : 0);
            m_apps.append(QVariantMap{{u"id"_s, id}, {u"name"_s, service->name()}, {u"icon"_s, service->icon()}});
        }
        QCollator collator;
        collator.setCaseSensitivity(Qt::CaseInsensitive);
        std::sort(m_apps.begin(), m_apps.end(), [&collator](const QVariant &a, const QVariant &b) {
            return collator.compare(a.toMap().value(u"name"_s).toString(), b.toMap().value(u"name"_s).toString()) < 0;
        });
    }

    QString superKey() const
    {
        m_config->reparseConfiguration();
        const KConfigGroup input = m_config->group(u"Input"_s);
        const bool macos = input.readEntry("ShortcutScheme", u"linux"_s) == u"macos"_s;
        const QString action = input.readEntry("SuperKey", macos ? u"none"_s : u"search"_s);
        return action == u"search"_s || action == u"startmenu"_s || action == u"applications"_s || action == u"panorama"_s || action == u"app"_s ? action : u"none"_s;
    }
    void setSuperKey(const QString &action)
    {
        write("SuperKey", action == u"search"_s || action == u"startmenu"_s || action == u"applications"_s || action == u"panorama"_s || action == u"app"_s ? action : u"none"_s);
    }

    QString superKeyApp() const
    {
        return m_config->group(u"Input"_s).readEntry("SuperKeyApp", QString());
    }
    void setSuperKeyApp(const QString &id)
    {
        write("SuperKeyApp", id);
    }

    QVariantList apps() const
    {
        return m_apps;
    }

    QVariantList tilingShortcuts() const
    {
        QVariantList out;
        if (QStandardPaths::locate(QStandardPaths::GenericDataLocation, u"kwin/scripts/@DISTRO_ID@_tiling/metadata.json"_s).isEmpty()) {
            return out;
        }
        const QList<TilingKey> keys = tilingKeys();
        for (int i = 0; i < keys.size(); ++i) {
            const TilingKey &key = keys.at(i);
            QDBusMessage call = accelCall(u"shortcut"_s);
            call << QStringList{QString::fromLatin1(key.component), QString::fromLatin1(key.name), QString(), QString()};
            const QDBusReply<QList<int>> reply = QDBusConnection::sessionBus().call(call, QDBus::Block, 2000);
            // Not registered yet (the session has not run the script):
            // the default applies.
            QKeySequence current(key.key);
            if (reply.isValid()) {
                const QList<int> combined = reply.value();
                current = combined.isEmpty() || combined.first() == 0 ? QKeySequence() : QKeySequence(QKeyCombination::fromCombined(combined.first()));
            }
            out.append(QVariantMap{
                {u"index"_s, i},
                {u"text"_s, key.text.toString()},
                {u"shortcut"_s, current},
                {u"isDefault"_s, current == QKeySequence(key.key)},
            });
        }
        return out;
    }

    Q_INVOKABLE void setTilingShortcut(int index, const QKeySequence &sequence)
    {
        const QList<TilingKey> keys = tilingKeys();
        if (index < 0 || index >= keys.size()) {
            return;
        }
        const TilingKey &key = keys.at(index);
        QList<int> combined;
        if (!sequence.isEmpty()) {
            combined.append(sequence[0].toCombined());
        }
        QDBusMessage call = accelCall(u"setForeignShortcut"_s);
        call << QStringList{QString::fromLatin1(key.component), QString::fromLatin1(key.name), QString(), QString()} << QVariant::fromValue(combined);
        QDBusConnection::sessionBus().call(call, QDBus::Block, 2000);
        Q_EMIT tilingChanged();
    }

    Q_INVOKABLE void resetTilingShortcut(int index)
    {
        const QList<TilingKey> keys = tilingKeys();
        if (index >= 0 && index < keys.size()) {
            setTilingShortcut(index, QKeySequence(keys.at(index).key));
        }
    }

Q_SIGNALS:
    void changed();
    void tilingChanged();

private:
    void write(const char *key, const QString &value)
    {
        KConfigGroup group = m_config->group(u"Input"_s);
        group.writeEntry(key, value, KConfig::Notify);
        group.sync();
        Q_EMIT changed();
    }

    KSharedConfig::Ptr m_config;
    QVariantList m_apps;
};

K_PLUGIN_CLASS_WITH_JSON(ShortcutsModule, "kcm_@DISTRO_ID@_shortcuts.json")

#include "shortcutsmodule.moc"
