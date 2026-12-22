/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "notificationlog.h"

#include <QAbstractItemModel>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace
{
QString defaultPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@/notification-log.json"_s;
}
}

NotificationLog::NotificationLog(const QString &path, QObject *parent)
    : QAbstractListModel(parent)
    , m_path(path.isEmpty() ? defaultPath() : path)
{
    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(1500);
    connect(&m_saveTimer, &QTimer::timeout, this, &NotificationLog::save);
    load();
}

int NotificationLog::count() const
{
    return int(m_entries.size());
}

int NotificationLog::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_entries.size());
}

QHash<int, QByteArray> NotificationLog::roleNames() const
{
    return {
        {IdRole, "notificationId"},
        {ApplicationNameRole, "applicationName"},
        {ApplicationIconNameRole, "applicationIconName"},
        {IconNameRole, "iconName"},
        {SummaryRole, "summary"},
        {BodyRole, "body"},
        {CreatedRole, "created"},
        {DesktopEntryRole, "desktopEntry"},
        {HasDefaultActionRole, "hasDefaultAction"},
        // The card reads these of the library's model; the log has none.
        {Qt::UserRole + 100, "actionNames"},
        {Qt::UserRole + 101, "actionLabels"},
        {Qt::UserRole + 102, "image"},
    };
}

QVariant NotificationLog::data(const QModelIndex &index, int role) const
{
    if (!checkIndex(index, CheckIndexOption::IndexIsValid)) {
        return {};
    }
    const Entry &e = m_entries.at(index.row());
    switch (role) {
    case IdRole:
        return e.id;
    case ApplicationNameRole:
        return e.applicationName;
    case ApplicationIconNameRole:
        return e.applicationIconName;
    case IconNameRole:
        return e.iconName;
    case SummaryRole:
        return e.summary;
    case BodyRole:
        return e.body;
    case CreatedRole:
        return e.created;
    case DesktopEntryRole:
        return e.desktopEntry;
    case HasDefaultActionRole:
        return !e.desktopEntry.isEmpty();
    case Qt::UserRole + 100:
    case Qt::UserRole + 101:
        return QStringList();
    case Qt::UserRole + 102:
        return {};
    default:
        return {};
    }
}

void NotificationLog::attach(QObject *object)
{
    auto *model = qobject_cast<QAbstractItemModel *>(object);
    if (!model || model == m_source) {
        return;
    }
    m_source = model;
    connect(model, &QAbstractItemModel::rowsInserted, this, &NotificationLog::readRows);
    // A notification that is replaced (same id) changes in place.
    connect(model, &QAbstractItemModel::dataChanged, this, [this](const QModelIndex &first, const QModelIndex &last) {
        readRows(QModelIndex(), first.row(), last.row());
    });
    if (model->rowCount() > 0) {
        readRows(QModelIndex(), 0, model->rowCount() - 1);
    }
}

void NotificationLog::setIgnored(std::function<bool(const QString &)> ignored)
{
    m_ignored = std::move(ignored);
}

void NotificationLog::readRows(const QModelIndex &parent, int first, int last)
{
    if (!m_source || parent.isValid()) {
        return;
    }
    const QHash<int, QByteArray> names = m_source->roleNames();
    QHash<QByteArray, int> roles;
    for (auto it = names.cbegin(); it != names.cend(); ++it) {
        roles.insert(it.value(), it.key());
    }
    const auto text = [&](const QModelIndex &row, const char *name) {
        const auto role = roles.constFind(name);
        return role == roles.cend() ? QString() : m_source->data(row, role.value()).toString();
    };
    for (int r = first; r <= last; ++r) {
        const QModelIndex row = m_source->index(r, 0);
        if (!row.isValid()) {
            continue;
        }
        const auto idRole = roles.constFind("notificationId");
        const uint id = idRole == roles.cend() ? 0 : m_source->data(row, idRole.value()).toUInt();
        const auto createdRole = roles.constFind("created");
        const QDateTime created = createdRole == roles.cend() ? QDateTime::currentDateTime() : m_source->data(row, createdRole.value()).toDateTime();
        const QString summary = text(row, "summary");
        const QString body = text(row, "body");
        if (summary.isEmpty() && body.isEmpty()) {
            continue;
        }
        record(id, text(row, "applicationName"), text(row, "applicationIconName"), text(row, "iconName"), summary, body,
               created.isValid() ? created : QDateTime::currentDateTime(), text(row, "desktopEntry"));
    }
}

void NotificationLog::record(uint id, const QString &applicationName, const QString &applicationIconName, const QString &iconName,
                             const QString &summary, const QString &body, const QDateTime &created, const QString &desktopEntry)
{
    if (m_ignored && m_ignored(desktopEntry)) {
        return;
    }
    Entry entry{id, applicationName, applicationIconName, iconName, summary, body, created, desktopEntry};
    // The same notification again (replaced or updated): in place.
    for (int i = 0; i < m_entries.size(); ++i) {
        if (id != 0 && m_entries.at(i).id == id && m_entries.at(i).applicationName == applicationName && m_entries.at(i).created.date() == created.date()) {
            m_entries[i] = entry;
            Q_EMIT dataChanged(index(i), index(i));
            scheduleSave();
            return;
        }
    }
    beginInsertRows({}, 0, 0);
    m_entries.prepend(entry);
    endInsertRows();
    prune();
    Q_EMIT countChanged();
    scheduleSave();
}

void NotificationLog::prune()
{
    const QDateTime oldest = QDateTime::currentDateTime().addDays(-kMaxAgeDays);
    while (m_entries.size() > kMaxEntries || (!m_entries.isEmpty() && m_entries.constLast().created < oldest)) {
        beginRemoveRows({}, int(m_entries.size()) - 1, int(m_entries.size()) - 1);
        m_entries.removeLast();
        endRemoveRows();
    }
}

void NotificationLog::remove(int row)
{
    if (row < 0 || row >= m_entries.size()) {
        return;
    }
    beginRemoveRows({}, row, row);
    m_entries.removeAt(row);
    endRemoveRows();
    Q_EMIT countChanged();
    scheduleSave();
}

void NotificationLog::clear()
{
    if (m_entries.isEmpty()) {
        return;
    }
    beginResetModel();
    m_entries.clear();
    endResetModel();
    Q_EMIT countChanged();
    save();
}

QString NotificationLog::desktopEntryAt(int row) const
{
    return row >= 0 && row < m_entries.size() ? m_entries.at(row).desktopEntry : QString();
}

void NotificationLog::load()
{
    QFile file(m_path);
    if (!file.open(QIODevice::ReadOnly)) {
        return;
    }
    const QJsonArray rows = QJsonDocument::fromJson(file.readAll()).array();
    for (const QJsonValue &value : rows) {
        const QJsonObject o = value.toObject();
        Entry e;
        e.id = o.value(u"id"_s).toInt();
        e.applicationName = o.value(u"app"_s).toString();
        e.applicationIconName = o.value(u"appIcon"_s).toString();
        e.iconName = o.value(u"icon"_s).toString();
        e.summary = o.value(u"summary"_s).toString();
        e.body = o.value(u"body"_s).toString();
        e.created = QDateTime::fromSecsSinceEpoch(o.value(u"created"_s).toInteger());
        e.desktopEntry = o.value(u"entry"_s).toString();
        m_entries.append(e);
    }
    prune();
}

void NotificationLog::scheduleSave()
{
    m_saveTimer.start();
}

void NotificationLog::save()
{
    m_saveTimer.stop();
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    QJsonArray rows;
    for (const Entry &e : std::as_const(m_entries)) {
        rows.append(QJsonObject{{u"id"_s, qint64(e.id)},
                                {u"app"_s, e.applicationName},
                                {u"appIcon"_s, e.applicationIconName},
                                {u"icon"_s, e.iconName},
                                {u"summary"_s, e.summary},
                                {u"body"_s, e.body},
                                {u"created"_s, e.created.toSecsSinceEpoch()},
                                {u"entry"_s, e.desktopEntry}});
    }
    QSaveFile file(m_path);
    if (!file.open(QIODevice::WriteOnly)) {
        return;
    }
    // Readable by the user only: the texts of notifications can be private.
    file.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    file.write(QJsonDocument(rows).toJson(QJsonDocument::Compact));
    file.commit();
}
