/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// The shortcut sets of tiled windows (ADR-0906). A KWin script cannot take
// a key away from another action, so this small program does it through
// kglobalaccel. It is started by D-Bus when needed (the script calls Sync
// whenever KWin reads its settings, Settings after the set is changed)
// and ends on its own.
//
// While tiled windows are on and the chosen set is "hyprland", Hyprland's
// default keys are added to the tiling actions. An action that held one
// of those keys gives it up for that time; what it had is written to
// @DISTRO_ID@tilingrc and given back when the set or tiling is turned off.

#include <KConfigGroup>
#include <KIO/ApplicationLauncherJob>
#include <KSharedConfig>
#include <KService>
#include <KApplicationTrader>
#include <KTerminalLauncherJob>

#include <QApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusReply>
#include <QKeySequence>
#include <QStandardPaths>
#include <QTimer>

#include "bindings.h"

using namespace Qt::StringLiterals;

namespace
{
QDBusMessage accel(const QString &method, const QVariantList &arguments)
{
    QDBusMessage call = QDBusMessage::createMethodCall(u"org.kde.kglobalaccel"_s, u"/kglobalaccel"_s, u"org.kde.KGlobalAccel"_s, method);
    call.setArguments(arguments);
    return QDBusConnection::sessionBus().call(call, QDBus::Block, 3000);
}

QStringList actionId(const QString &component, const QString &action)
{
    return {component, action, QString(), QString()};
}

// Whether kglobalaccel knows the action; keys are set only on known ones.
bool known(const QString &component, const QString &action)
{
    QString path = component;
    for (QChar &c : path) {
        if (!c.isLetterOrNumber()) {
            c = u'_';
        }
    }
    QDBusMessage call = QDBusMessage::createMethodCall(u"org.kde.kglobalaccel"_s, u"/component/"_s + path, u"org.kde.kglobalaccel.Component"_s, u"shortcutNames"_s);
    const QDBusReply<QStringList> reply = QDBusConnection::sessionBus().call(call, QDBus::Block, 3000);
    return reply.isValid() && reply.value().contains(action);
}

QList<int> keysOf(const QStringList &id)
{
    const QDBusReply<QList<int>> reply = accel(u"shortcut"_s, {id});
    QList<int> keys = reply.value();
    keys.removeAll(0);
    return keys;
}

void setKeys(const QStringList &id, const QList<int> &keys)
{
    accel(u"setForeignShortcut"_s, {id, QVariant::fromValue(keys)});
}

QStringList ownerOf(int key)
{
    const QDBusReply<QStringList> reply = accel(u"action"_s, {key});
    return reply.value();
}

QString toText(const QList<int> &keys)
{
    QStringList out;
    for (int key : keys) {
        out << QString::number(key);
    }
    return out.join(u',');
}

QList<int> fromText(const QString &text)
{
    QList<int> out;
    const QStringList parts = text.split(u',', Qt::SkipEmptyParts);
    for (const QString &part : parts) {
        out << part.toInt();
    }
    return out;
}
}

class TilingKeys : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.@DISTRO_ID@.TilingKeys")

public:
    TilingKeys()
    {
        m_quit.setSingleShot(true);
        m_quit.setInterval(30000);
        connect(&m_quit, &QTimer::timeout, qApp, &QCoreApplication::quit);
        m_quit.start();
    }

public Q_SLOTS:
    // Brings the keys in line with the settings. Safe to call at any time.
    void Sync()
    {
        m_quit.start();
        KSharedConfig::Ptr kwinrc = KSharedConfig::openConfig(u"kwinrc"_s);
        KSharedConfig::Ptr distro = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
        kwinrc->reparseConfiguration();
        distro->reparseConfiguration();
        const bool on = kwinrc->group(u"Script-@DISTRO_ID@_tiling"_s).readEntry("Enabled", false);
        // Without a choice: Hyprland's keys with the Linux scheme. With the
        // macOS scheme Super is Command, so they stay off.
        const bool macos = distro->group(u"Input"_s).readEntry("ShortcutScheme", u"linux"_s) == u"macos"_s;
        const QString set = distro->group(u"Tiling"_s).readEntry("ShortcutSet", macos ? u"selvara"_s : u"hyprland"_s);
        if (on && set == u"hyprland"_s) {
            apply();
        } else {
            restore();
        }
    }

    void OpenTerminal()
    {
        m_quit.start();
        auto *job = new KTerminalLauncherJob(QString(), this);
        job->start();
    }

    void OpenFiles()
    {
        m_quit.start();
        const KService::Ptr service = KApplicationTrader::preferredService(u"inode/directory"_s);
        if (service) {
            auto *job = new KIO::ApplicationLauncherJob(service, this);
            job->start();
        }
    }

private:
    // [Taken][component|action] before=..., after=...: every action whose
    // keys this program changed, with what it had and what it was left with.
    void change(KConfigGroup &state, const QStringList &id, const QList<int> &keys)
    {
        KConfigGroup entry = state.group(id.at(0) + u'|' + id.at(1));
        if (!entry.hasKey("before")) {
            entry.writeEntry("before", toText(keysOf(id)));
            entry.writeEntry("component", id.at(0));
            entry.writeEntry("action", id.at(1));
            entry.writeEntry("name", id.value(3));
            entry.writeEntry("componentName", id.value(2));
        }
        setKeys(id, keys);
        entry.writeEntry("after", toText(keysOf(id)));
        state.sync();
    }

    void apply()
    {
        KConfig config(u"@DISTRO_ID@tilingrc"_s, KConfig::SimpleConfig);
        KConfigGroup state = config.group(u"Taken"_s);
        KConfigGroup moved = config.group(u"Moved"_s);
        // The first keyboard layout of the session, else the system's.
        const KConfigGroup keyboard = KSharedConfig::openConfig(u"kxkbrc"_s)->group(u"Layout"_s);
        QString layout = keyboard.readEntry("LayoutList", QString()).section(u',', 0, 0);
        QString variant = keyboard.readEntry("VariantList", QString()).section(u',', 0, 0);
        if (layout.isEmpty()) {
            const KConfig system(u"/etc/default/keyboard"_s, KConfig::SimpleConfig);
            const KConfigGroup values = system.group(QString());
            layout = values.readEntry("XKBLAYOUT", u"us"_s).remove(u'"').section(u',', 0, 0);
            variant = values.readEntry("XKBVARIANT", QString()).remove(u'"').section(u',', 0, 0);
        }
        const QList<Binding> bindings = hyprlandBindings(layout.toLatin1(), variant.toLatin1());
        for (const Binding &binding : bindings) {
            if (!known(binding.component, binding.action)) {
                continue;
            }
            const QStringList mine = actionId(binding.component, binding.action);
            for (const QKeyCombination combination : binding.keys) {
                const int key = combination.toCombined();
                if (keysOf(mine).contains(key)) {
                    continue;
                }
                const QStringList owner = ownerOf(key);
                if (owner.size() >= 2 && !owner.at(0).isEmpty()) {
                    QList<int> rest = keysOf(owner);
                    rest.removeAll(key);
                    change(state, owner, rest);
                    if (keysOf(owner).contains(key)) {
                        continue;
                    }
                    // What moved aside, for Settings to show.
                    moved.writeEntry(QKeySequence(combination).toString(QKeySequence::PortableText), QString(owner.value(2) + u": "_s + owner.value(3)));
                }
                QList<int> keys = keysOf(mine);
                keys.append(key);
                change(state, mine, keys);
            }
        }
        config.sync();
    }

    void restore()
    {
        KConfig config(u"@DISTRO_ID@tilingrc"_s, KConfig::SimpleConfig);
        KConfigGroup state = config.group(u"Taken"_s);
        const QStringList names = state.groupList();
        if (names.isEmpty()) {
            return;
        }
        const QList<Binding> bindings = hyprlandBindings();
        auto ownAction = [&bindings](const QString &component, const QString &action) {
            for (const Binding &b : bindings) {
                if (b.component == component && b.action == action) {
                    return true;
                }
            }
            return false;
        };
        // First our actions let the keys go, then the others take theirs back.
        for (const bool own : {true, false}) {
            for (const QString &name : names) {
                KConfigGroup entry = state.group(name);
                const QString component = entry.readEntry("component");
                const QString action = entry.readEntry("action");
                if (ownAction(component, action) != own) {
                    continue;
                }
                const QStringList id{component, action, entry.readEntry("componentName"), entry.readEntry("name")};
                const QList<int> before = fromText(entry.readEntry("before"));
                const QList<int> after = fromText(entry.readEntry("after"));
                QList<int> now = keysOf(id);
                if (now == after) {
                    now = before;
                } else {
                    // Changed by the user meanwhile: only what this program
                    // did is undone.
                    for (int key : after) {
                        if (!before.contains(key)) {
                            now.removeAll(key);
                        }
                    }
                    for (int key : before) {
                        if (!after.contains(key) && !now.contains(key)) {
                            now.append(key);
                        }
                    }
                }
                setKeys(id, now);
                entry.deleteGroup();
            }
        }
        config.deleteGroup(u"Moved"_s);
        config.sync();
    }

    QTimer m_quit;
};

int main(int argc, char **argv)
{
    // The login screen's KWin loads the tiling script too, and its message bus
    // starts this program with no display to connect to: leave quietly instead
    // of aborting at every start of the computer.
    if (qEnvironmentVariableIsEmpty("WAYLAND_DISPLAY") && qEnvironmentVariableIsEmpty("DISPLAY")
        && qEnvironmentVariableIsEmpty("QT_QPA_PLATFORM")) {
        return 0;
    }
    QApplication app(argc, argv);
    app.setQuitOnLastWindowClosed(false);
    qDBusRegisterMetaType<QList<int>>();
    TilingKeys keys;
    auto bus = QDBusConnection::sessionBus();
    if (!bus.registerObject(u"/TilingKeys"_s, &keys, QDBusConnection::ExportAllSlots) || !bus.registerService(u"org.@DISTRO_ID@.TilingKeys"_s)) {
        return 1;
    }
    return app.exec();
}

#include "main.moc"
