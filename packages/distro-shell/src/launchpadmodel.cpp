/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "launchpadmodel.h"

#include "appsmodel.h"

#include <KConfigGroup>
#include <KLocalizedString>
#include <KSharedConfig>

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>

#include <algorithm>

using namespace Qt::StringLiterals;

LaunchpadModel::LaunchpadModel(AppsModel *apps, QObject *parent)
    : QObject(parent)
    , m_apps(apps)
{
    QFile file(path());
    if (file.open(QIODevice::ReadOnly)) {
        const QJsonArray items = QJsonDocument::fromJson(file.readAll()).object().value(u"items"_s).toArray();
        for (const QJsonValue &value : items) {
            const QJsonObject item = value.toObject();
            if (item.contains(u"folder"_s)) {
                QStringList apps;
                for (const QJsonValue &app : item.value(u"apps"_s).toArray()) {
                    apps.append(app.toString());
                }
                m_entries.append({QString(), item.value(u"folder"_s).toString(), apps});
            } else {
                m_entries.append({item.value(u"app"_s).toString(), QString(), {}});
            }
        }
    }
    connect(m_apps, &AppsModel::applicationsChanged, this, &LaunchpadModel::sync);
    sync();
}

QString LaunchpadModel::path() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@-shell/launchpad.json"_s;
}

QList<LaunchpadModel::Entry> LaunchpadModel::defaultLayout() const
{
    const QString terminal = KSharedConfig::openConfig(u"kdeglobals"_s)->group(u"General"_s).readEntry("TerminalService", u"Alacritty.desktop"_s);
    const QStringList utilities{terminal, u"@DISTRO_ID@-monitor.desktop"_s, u"org.kde.spectacle.desktop"_s, u"org.kde.partitionmanager.desktop"_s};
    QList<Entry> entries;
    Entry folder{QString(), i18nc("@title launcher folder", "Utilities"), {}};
    for (const QVariant &app : m_apps->allApplications()) {
        const QString id = app.toMap().value(u"desktopId"_s).toString();
        if (utilities.contains(id)) {
            folder.apps.append(id);
        } else {
            entries.append({id, QString(), {}});
        }
    }
    if (folder.apps.size() > 1) {
        entries.append(folder);
    } else {
        for (const QString &id : std::as_const(folder.apps)) {
            entries.append({id, QString(), {}});
        }
    }
    return entries;
}

void LaunchpadModel::sync()
{
    m_known.clear();
    QStringList installed;
    for (const QVariant &value : m_apps->allApplications()) {
        const QVariantMap app = value.toMap();
        m_known.insert(app.value(u"desktopId"_s).toString(), app);
        installed.append(app.value(u"desktopId"_s).toString());
    }
    if (m_entries.isEmpty()) {
        m_entries = defaultLayout();
    }
    // Drop what is gone, then add what is new at the end.
    QSet<QString> placed;
    QList<Entry> entries;
    for (Entry entry : std::as_const(m_entries)) {
        if (entry.desktopId.isEmpty()) {
            entry.apps.erase(std::remove_if(entry.apps.begin(), entry.apps.end(),
                                            [this, &placed](const QString &id) {
                                                return !m_known.contains(id) || placed.contains(id);
                                            }),
                             entry.apps.end());
            for (const QString &id : std::as_const(entry.apps)) {
                placed.insert(id);
            }
            if (entry.apps.size() == 1) {
                entries.append({entry.apps.first(), QString(), {}});
            } else if (entry.apps.size() > 1) {
                entries.append(entry);
            }
        } else if (m_known.contains(entry.desktopId) && !placed.contains(entry.desktopId)) {
            placed.insert(entry.desktopId);
            entries.append(entry);
        }
    }
    for (const QString &id : std::as_const(installed)) {
        if (!placed.contains(id)) {
            entries.append({id, QString(), {}});
        }
    }
    m_entries = entries;
    Q_EMIT itemsChanged();
}

QVariantList LaunchpadModel::items() const
{
    QVariantList items;
    for (const Entry &entry : m_entries) {
        if (entry.desktopId.isEmpty()) {
            QVariantList apps;
            for (const QString &id : entry.apps) {
                apps.append(m_known.value(id));
            }
            items.append(QVariantMap{{u"type"_s, u"folder"_s}, {u"name"_s, entry.folderName}, {u"apps"_s, apps}});
        } else {
            QVariantMap app = m_known.value(entry.desktopId);
            app.insert(u"type"_s, u"app"_s);
            items.append(app);
        }
    }
    return items;
}

void LaunchpadModel::save() const
{
    QJsonArray items;
    for (const Entry &entry : m_entries) {
        if (entry.desktopId.isEmpty()) {
            items.append(QJsonObject{{u"folder"_s, entry.folderName}, {u"apps"_s, QJsonArray::fromStringList(entry.apps)}});
        } else {
            items.append(QJsonObject{{u"app"_s, entry.desktopId}});
        }
    }
    QDir().mkpath(QFileInfo(path()).absolutePath());
    QSaveFile file(path());
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(QJsonObject{{u"items"_s, items}}).toJson());
        file.commit();
    }
}

void LaunchpadModel::move(int from, int to)
{
    if (from < 0 || from >= m_entries.size() || from == to) {
        return;
    }
    m_entries.move(from, std::clamp(to, 0, int(m_entries.size()) - 1));
    save();
    Q_EMIT itemsChanged();
}

void LaunchpadModel::merge(int from, int onto)
{
    if (from < 0 || onto < 0 || from >= m_entries.size() || onto >= m_entries.size() || from == onto) {
        return;
    }
    const Entry dragged = m_entries.at(from);
    if (dragged.desktopId.isEmpty()) {
        // A folder dropped on something just moves.
        move(from, onto);
        return;
    }
    Entry &target = m_entries[onto];
    if (target.desktopId.isEmpty()) {
        target.apps.append(dragged.desktopId);
    } else {
        target = {QString(), i18nc("@title new launcher folder", "Folder"), {target.desktopId, dragged.desktopId}};
    }
    m_entries.removeAt(from);
    save();
    Q_EMIT itemsChanged();
}

void LaunchpadModel::takeOut(int folderIndex, const QString &desktopId)
{
    if (folderIndex < 0 || folderIndex >= m_entries.size() || !m_entries.at(folderIndex).desktopId.isEmpty()) {
        return;
    }
    Entry &folder = m_entries[folderIndex];
    if (!folder.apps.removeOne(desktopId)) {
        return;
    }
    m_entries.insert(folderIndex + 1, {desktopId, QString(), {}});
    if (folder.apps.size() == 1) {
        m_entries[folderIndex] = {folder.apps.first(), QString(), {}};
    }
    save();
    Q_EMIT itemsChanged();
}

void LaunchpadModel::renameFolder(int index, const QString &name)
{
    if (index < 0 || index >= m_entries.size() || !m_entries.at(index).desktopId.isEmpty() || name.trimmed().isEmpty()) {
        return;
    }
    m_entries[index].folderName = name.trimmed();
    save();
    Q_EMIT itemsChanged();
}

void LaunchpadModel::reset()
{
    m_entries = defaultLayout();
    QFile::remove(path());
    sync();
}
