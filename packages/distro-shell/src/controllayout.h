/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// The arrangement of the Control Center: which controls show, in what order
// and at what size. Stored in @DISTRO_ID@rc [ControlCenter] Layout as
// "id:size" entries; a control that is not listed is hidden.
//
// This header is shared by the shell and Settings > Personalisation, which
// are separate source packages: packages/distro-shell/src/controllayout.h
// and packages/distro-settings/personalisation/controllayout.h must stay
// identical (tests/shell/check-control-center.py).

#pragma once

#include <KConfig>
#include <KConfigGroup>
#include <QList>
#include <QString>
#include <QStringList>

namespace ControlLayout
{
using namespace Qt::StringLiterals;

constexpr int Columns = 4;

struct Item {
    QString id;
    // "small" (one column), "wide" (two) or "full" (the whole row).
    QString size;
    bool operator==(const Item &) const = default;
};
using Layout = QList<Item>;

struct Place {
    QString id;
    QString size;
    int row = 0;
    int column = 0;
    int span = 1;
};

// Every control, in the default order.
inline QStringList allIds()
{
    return {u"wifi"_s, u"bluetooth"_s, u"airplane"_s, u"donotdisturb"_s, u"darkmode"_s, u"nightlight"_s, u"showdesktop"_s,
            u"tiling"_s, u"timer"_s, u"keepawake"_s, u"keyboard"_s, u"battery"_s, u"powermode"_s, u"brightness"_s, u"sound"_s, u"media"_s};
}

// The sizes a control can take, the default first. Empty for an unknown id.
inline QStringList sizes(const QString &id)
{
    if (!allIds().contains(id)) {
        return {};
    }
    if (id == u"brightness"_s || id == u"sound"_s || id == u"media"_s || id == u"powermode"_s) {
        return {u"full"_s};
    }
    if (id == u"battery"_s) {
        return {u"full"_s, u"wide"_s};
    }
    if (id == u"wifi"_s || id == u"bluetooth"_s) {
        return {u"wide"_s, u"full"_s, u"small"_s};
    }
    // Alone on its row in the default order, where it takes the whole row.
    if (id == u"keyboard"_s) {
        return {u"wide"_s, u"small"_s};
    }
    return {u"small"_s, u"wide"_s};
}

inline int span(const QString &size)
{
    return size == u"full"_s ? Columns : size == u"wide"_s ? 2 : 1;
}

inline int indexOf(const Layout &layout, const QString &id)
{
    for (int i = 0; i < layout.size(); ++i) {
        if (layout.at(i).id == id) {
            return i;
        }
    }
    return -1;
}

inline bool add(Layout &layout, const QString &id)
{
    if (sizes(id).isEmpty() || indexOf(layout, id) >= 0) {
        return false;
    }
    layout.append({id, sizes(id).constFirst()});
    return true;
}

inline bool remove(Layout &layout, const QString &id)
{
    const int at = indexOf(layout, id);
    if (at < 0) {
        return false;
    }
    layout.removeAt(at);
    return true;
}

// Puts a shown control at another place of the shown ones.
inline bool move(Layout &layout, const QString &id, int to)
{
    const int from = indexOf(layout, id);
    if (from < 0 || to < 0 || to >= layout.size() || from == to) {
        return false;
    }
    layout.move(from, to);
    return true;
}

inline bool setSize(Layout &layout, const QString &id, const QString &size)
{
    const int at = indexOf(layout, id);
    if (at < 0 || !sizes(id).contains(size) || layout.at(at).size == size) {
        return false;
    }
    layout[at].size = size;
    return true;
}

inline Layout defaultLayout()
{
    Layout layout;
    for (const QString &id : allIds()) {
        add(layout, id);
    }
    return layout;
}

// Stored entries: unknown controls and repeats are dropped, a size the
// control cannot take becomes its default.
inline Layout parse(const QStringList &entries)
{
    Layout layout;
    for (const QString &entry : entries) {
        const QString id = entry.section(u':', 0, 0);
        if (add(layout, id)) {
            setSize(layout, id, entry.section(u':', 1, 1));
        }
    }
    return layout;
}

inline QStringList serialize(const Layout &layout)
{
    QStringList entries;
    for (const Item &item : layout) {
        entries.append(item.id + u':' + item.size);
    }
    return entries;
}

// The earlier setting, [ControlCenter] Tiles: only the toggles, in the
// user's order. The panel showed the connections first, then the other
// tiles, then battery, brightness, sound and media, which could not be
// moved or hidden: the user keeps exactly what was on screen.
inline Layout fromTiles(const QStringList &tiles)
{
    const QStringList fixed{u"battery"_s, u"brightness"_s, u"sound"_s, u"media"_s};
    Layout layout;
    for (const bool connections : {true, false}) {
        for (const QString &id : tiles) {
            if (!fixed.contains(id) && (id == u"wifi"_s || id == u"bluetooth"_s) == connections) {
                add(layout, id);
            }
        }
    }
    // A connection that was alone took the whole row.
    if (layout.size() > 0 && (layout.at(0).id == u"wifi"_s || layout.at(0).id == u"bluetooth"_s)
        && (layout.size() == 1 || (layout.at(1).id != u"wifi"_s && layout.at(1).id != u"bluetooth"_s))) {
        layout[0].size = u"full"_s;
    }
    for (const QString &id : fixed) {
        add(layout, id);
    }
    return layout;
}

inline Layout read(const KConfigGroup &group)
{
    if (group.hasKey("Layout")) {
        return parse(group.readEntry("Layout", QStringList()));
    }
    if (group.hasKey("Tiles")) {
        return fromTiles(group.readEntry("Tiles", QStringList()));
    }
    return defaultLayout();
}

// Layout is the one stored value: the earlier key goes with the first change.
inline void write(KConfigGroup group, const Layout &layout)
{
    group.writeEntry("Layout", serialize(layout), KConfig::Notify);
    group.deleteEntry("Tiles", KConfig::Notify);
    group.sync();
}

inline void reset(KConfigGroup group)
{
    group.deleteEntry("Layout", KConfig::Notify);
    group.deleteEntry("Tiles", KConfig::Notify);
    group.sync();
}

// Places the controls on the grid, in order, row after row. With stretch, a
// two-column control alone on its row takes the whole row (a computer
// without Bluetooth shows one wide network pill).
inline QList<Place> pack(const Layout &layout, bool stretch)
{
    QList<Place> places;
    int row = 0;
    int column = 0;
    for (const Item &item : layout) {
        const int width = span(item.size);
        if (column + width > Columns) {
            ++row;
            column = 0;
        }
        places.append({item.id, item.size, row, column, width});
        column += width;
    }
    if (stretch) {
        for (int i = 0; i < places.size(); ++i) {
            const bool alone = (i == 0 || places.at(i - 1).row != places.at(i).row)
                && (i + 1 == places.size() || places.at(i + 1).row != places.at(i).row);
            if (alone && places.at(i).span == 2) {
                places[i].span = Columns;
            }
        }
    }
    return places;
}
}
