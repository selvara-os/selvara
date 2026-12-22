/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// The widgets of the taskbar (docs/design/taskbar-widgets.md): which show
// and in what order. Widgets are standing information only; what is going on
// (music, a timer, downloads, an agent at work) belongs to the activity pill.
// Stored in @DISTRO_ID@rc [Taskbar] Widgets as a list of
// ids; a widget that is not listed is not shown. The system widget shows what
// [TopBar] ShowCpu, ShowMemory and ShowTemperature select, so it is on the
// bar exactly while one of them is on.
//
// This header is shared by the shell and Settings > Taskbar, which are
// separate source packages: packages/distro-shell/src/taskbarwidgets.h and
// packages/distro-settings/taskbar/taskbarwidgets.h must stay identical
// (tests/shell/check-taskbar-widgets.py).

#pragma once

#include <KConfig>
#include <KConfigGroup>
#include <KSharedConfig>
#include <QString>
#include <QStringList>

namespace TaskbarWidgetList
{
using namespace Qt::StringLiterals;

// Every widget, in the order the editor offers them.
inline QStringList allIds()
{
    return {u"appointment"_s, u"system"_s, u"disk"_s, u"usage"_s, u"codex-usage"_s, u"battery"_s, u"weather"_s,
            u"network"_s, u"sound"_s, u"drives"_s, u"devices"_s, u"date"_s, u"uptime"_s};
}

// Stored entries: unknown widgets and repeats are dropped, and the system
// widget follows the three figures. With none stored for it, it comes first,
// where the figures stood before.
inline QStringList parse(const QStringList &entries, bool figures)
{
    QStringList ids;
    for (const QString &id : entries) {
        if (allIds().contains(id) && !ids.contains(id) && (figures || id != u"system"_s)) {
            ids.append(id);
        }
    }
    if (figures && !ids.contains(u"system"_s)) {
        ids.prepend(u"system"_s);
    }
    return ids;
}

inline bool figuresShown(const KSharedConfig::Ptr &config)
{
    const KConfigGroup group = config->group(u"TopBar"_s);
    return group.readEntry("ShowCpu", false) || group.readEntry("ShowMemory", false) || group.readEntry("ShowTemperature", false);
}

inline QStringList read(const KSharedConfig::Ptr &config)
{
    return parse(config->group(u"Taskbar"_s).readEntry("Widgets", QStringList()), figuresShown(config));
}

inline void write(const KSharedConfig::Ptr &config, const QStringList &ids)
{
    KConfigGroup group = config->group(u"Taskbar"_s);
    group.writeEntry("Widgets", ids, KConfig::Notify);
    group.sync();
}

inline void setFigures(const KSharedConfig::Ptr &config, bool on)
{
    KConfigGroup group = config->group(u"TopBar"_s);
    group.writeEntry("ShowCpu", on, KConfig::Notify);
    group.writeEntry("ShowMemory", on, KConfig::Notify);
    group.writeEntry("ShowTemperature", on, KConfig::Notify);
    group.sync();
}

inline void setShown(const KSharedConfig::Ptr &config, const QString &id, bool shown)
{
    QStringList ids = read(config);
    if (!allIds().contains(id) || ids.contains(id) == shown) {
        return;
    }
    if (shown) {
        ids.append(id);
    } else {
        ids.removeAll(id);
    }
    // The list first: a reader between the two writes sees the old figures
    // with the new order, never a lost order.
    write(config, ids);
    if (id == u"system"_s) {
        setFigures(config, shown);
    }
}

inline void move(const KSharedConfig::Ptr &config, int from, int to)
{
    QStringList ids = read(config);
    if (from < 0 || to < 0 || from >= ids.size() || to >= ids.size() || from == to) {
        return;
    }
    ids.move(from, to);
    write(config, ids);
}

// As on a new computer: no widgets and no figures.
inline void restoreDefaults(const KSharedConfig::Ptr &config)
{
    write(config, {});
    setFigures(config, false);
}
}
