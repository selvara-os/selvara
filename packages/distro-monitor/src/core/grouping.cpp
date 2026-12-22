// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "grouping.h"

#include <QRegularExpression>

using namespace Qt::StringLiterals;

namespace Monitor
{
namespace
{
QString unescapeUnit(const QString &text)
{
    QByteArray out;
    const QByteArray in = text.toUtf8();
    for (qsizetype i = 0; i < in.size(); ++i) {
        if (in[i] == '\\' && i + 3 < in.size() && in[i + 1] == 'x') {
            bool ok = false;
            const int value = in.mid(i + 2, 2).toInt(&ok, 16);
            if (ok) {
                out.append(char(value));
                i += 3;
                continue;
            }
        }
        out.append(in[i]);
    }
    return QString::fromUtf8(out);
}
}

UnitApp appOfCgroup(const QString &cgroup)
{
    // The XDG naming of application units (systemd's desktop environments
    // document), as KIO, systemd's autostart generator and Flatpak write it.
    static const QRegularExpression scope(u"^app-(.+)-[0-9a-f]+\\.scope$"_s);
    static const QRegularExpression service(u"^app-(.+?)(?:@([^@]*))?\\.service$"_s);
    const QStringList parts = cgroup.split(u'/', Qt::SkipEmptyParts);
    for (auto it = parts.crbegin(); it != parts.crend(); ++it) {
        QRegularExpressionMatch match = scope.match(*it);
        bool autostart = false;
        if (!match.hasMatch()) {
            match = service.match(*it);
            autostart = match.hasMatch() && match.captured(2) == u"autostart"_s;
        }
        if (!match.hasMatch()) {
            continue;
        }
        QString name = match.captured(1);
        // "app-<launcher>-<id>": a dash inside an id is escaped, so what is
        // before the last plain dash names the launcher.
        const qsizetype dash = name.lastIndexOf(u'-');
        if (dash >= 0) {
            name = name.mid(dash + 1);
        }
        return {unescapeUnit(name), autostart};
    }
    return {};
}

Risk riskOf(const Process &process, uint currentUser)
{
    const QString program = process.program();
    static const QStringList session{u"kwin_wayland"_s, u"kwin_wayland_wrapper"_s, u"kwin_x11"_s, u"ksmserver"_s,
                                     u"plasma_session"_s, u"startplasma-wayland"_s, u"startplasma-x11"_s, u"Xwayland"_s,
                                     u"dbus-daemon"_s, u"dbus-broker"_s, u"dbus-broker-launch"_s, u"sddm"_s, u"sddm-helper"_s};
    static const QStringList desktop{u"@DISTRO_ID@-shell"_s, u"plasmashell"_s};
    static const QStringList system{u"kded6"_s, u"kglobalacceld"_s, u"pipewire"_s, u"pipewire-pulse"_s, u"wireplumber"_s,
                                    u"kwalletd6"_s, u"org_kde_powerdevil"_s, u"polkit-kde-authentication-agent-1"_s,
                                    u"xdg-desktop-portal"_s, u"xdg-desktop-portal-kde"_s, u"kactivitymanagerd"_s};
    if (process.pid == 1 || program == u"systemd"_s || session.contains(program)) {
        return Risk::Session;
    }
    if (desktop.contains(program)) {
        return Risk::Desktop;
    }
    if (system.contains(program) || process.uid != currentUser) {
        return Risk::System;
    }
    return Risk::None;
}

QList<Group> groupProcesses(const Snapshot &snapshot, const AppCatalog &catalog, uint currentUser)
{
    QList<Group> groups;
    QHash<QString, int> byKey;
    for (int i = 0; i < snapshot.processes.size(); ++i) {
        const Process &p = snapshot.processes[i];
        if (p.coreThread) {
            continue;
        }
        const UnitApp unit = appOfCgroup(p.cgroup);
        auto entry = catalog.constFind(unit.id);
        const bool isApp = !unit.id.isEmpty() && !unit.autostart && entry != catalog.constEnd() && !entry->hidden;
        const QString key = isApp ? QString(u"app:"_s + unit.id) : QString(u"bg:"_s + p.program() + u':' + QString::number(p.uid));
        int index = byKey.value(key, -1);
        if (index < 0) {
            Group g;
            g.key = key;
            g.isApp = isApp;
            if (isApp) {
                g.name = entry->name;
                g.icon = entry->icon;
                g.cgroup = p.cgroup;
            } else {
                const auto named = catalog.constFind(p.program());
                g.name = named != catalog.constEnd() ? named->name : p.program();
                g.icon = named != catalog.constEnd() ? named->icon : QString();
            }
            if (g.icon.isEmpty()) {
                g.icon = u"application-x-executable"_s;
            }
            index = groups.size();
            byKey.insert(key, index);
            groups.append(g);
        }
        Group &g = groups[index];
        g.members.append(i);
        g.cpu += p.cpu;
        g.memory += p.memory;
        if (p.disk >= 0) {
            g.disk = qMax(g.disk, 0.0) + p.disk;
        }
        g.risk = qMax(g.risk, riskOf(p, currentUser));
    }
    return groups;
}
}
