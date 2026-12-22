/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QStringList>
#include <QVariantList>

class AppsModel;

// The arrangement of the launcher (Launchpad style, ADR-0160): an ordered
// list of items, each an application or a folder of applications, kept per
// user in ~/.local/share/@DISTRO_ID@-shell/launchpad.json. New applications
// are added at the end, removed ones disappear, and a folder left with one
// application turns back into that application. The first arrangement puts
// Terminal, System Monitor, Screenshot and Disk Utility in a Utilities
// folder and the rest in name order.
class LaunchpadModel : public QObject
{
    Q_OBJECT
    // [{ type: "app", desktopId, name, iconName }
    //  | { type: "folder", name, apps: [{ desktopId, name, iconName }] }]
    Q_PROPERTY(QVariantList items READ items NOTIFY itemsChanged)

public:
    explicit LaunchpadModel(AppsModel *apps, QObject *parent = nullptr);

    QVariantList items() const;

    // Moves the item at from to the position to (indices of items).
    Q_INVOKABLE void move(int from, int to);
    // Drops the item at from onto the item at onto: two applications make a
    // folder; an application dropped on a folder joins it.
    Q_INVOKABLE void merge(int from, int onto);
    // Takes an application out of the folder at index, after the folder.
    Q_INVOKABLE void takeOut(int folderIndex, const QString &desktopId);
    Q_INVOKABLE void renameFolder(int index, const QString &name);
    // Back to the first arrangement.
    Q_INVOKABLE void reset();

Q_SIGNALS:
    void itemsChanged();

private:
    struct Entry {
        QString desktopId; // empty for a folder
        QString folderName;
        QStringList apps; // folder content
    };

    void sync();
    void save() const;
    QList<Entry> defaultLayout() const;
    QString path() const;

    AppsModel *m_apps;
    QList<Entry> m_entries;
    QHash<QString, QVariantMap> m_known;
};
