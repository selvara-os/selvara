/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "assistantconversationstore.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QSettings>
#include <QStandardPaths>
#include <QUuid>

#include <algorithm>

namespace
{
constexpr int maxConversations = 40;
constexpr int maxMessagesPerConversation = 200;
constexpr qint64 maxHistoryBytes = 5 * 1024 * 1024;
constexpr auto settingKey = "Assistant/SaveConversations";
}

AssistantConversationStore::AssistantConversationStore(QObject *parent)
    : QAbstractListModel(parent)
{
    QSettings settings;
    m_enabled = settings.value(QLatin1String(settingKey), false).toBool();
    if (m_enabled) {
        load();
    }
}

AssistantConversationStore::AssistantConversationStore(const QString &storagePath, QObject *parent)
    : QAbstractListModel(parent)
    , m_overrideStoragePath(storagePath)
{
    QSettings settings;
    m_enabled = settings.value(QLatin1String(settingKey), false).toBool();
    if (m_enabled) {
        load();
    }
}

bool AssistantConversationStore::enabled() const
{
    return m_enabled;
}

int AssistantConversationStore::count() const
{
    return m_conversations.size();
}

int AssistantConversationStore::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_conversations.size();
}

QVariant AssistantConversationStore::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_conversations.size()) {
        return {};
    }
    const Conversation &conversation = m_conversations.at(index.row());
    switch (role) {
    case IdRole:
        return conversation.id;
    case TitleRole:
        return conversation.title;
    case UpdatedRole:
        return conversation.updated;
    default:
        return {};
    }
}

QHash<int, QByteArray> AssistantConversationStore::roleNames() const
{
    return {{IdRole, "conversationId"}, {TitleRole, "title"}, {UpdatedRole, "updated"}};
}

void AssistantConversationStore::setEnabled(bool enabled)
{
    if (m_enabled == enabled) {
        return;
    }
    m_enabled = enabled;
    QSettings settings;
    settings.setValue(QLatin1String(settingKey), enabled);
    settings.sync();
    if (enabled) {
        m_loadFailed = false;
        load();
    } else {
        beginResetModel();
        m_conversations.clear();
        endResetModel();
        Q_EMIT countChanged();
        QFile::remove(storagePath());
        m_loadFailed = false;
    }
    Q_EMIT enabledChanged();
}

QString AssistantConversationStore::newConversationId() const
{
    return QUuid::createUuid().toString(QUuid::WithoutBraces);
}

bool AssistantConversationStore::saveConversation(const QString &id, const QVariantList &messages, bool temporaryChat)
{
    if (!m_enabled || m_loadFailed || id.isEmpty()) {
        return false;
    }
    if (temporaryChat) {
        const auto it = std::find_if(m_conversations.cbegin(), m_conversations.cend(), [&id](const Conversation &item) {
            return item.id == id;
        });
        if (it != m_conversations.cend()) {
            removeConversation(std::distance(m_conversations.cbegin(), it));
        }
        return false;
    }
    if (messages.isEmpty() || messages.size() > maxMessagesPerConversation) {
        return false;
    }

    QVariantList validMessages;
    QString title;
    for (const QVariant &value : messages) {
        const QVariantMap message = value.toMap();
        const QString author = message.value(QStringLiteral("author")).toString();
        const QString text = message.value(QStringLiteral("text")).toString();
        if ((author != QStringLiteral("user") && author != QStringLiteral("assistant")) || text.size() > 100000) {
            continue;
        }
        validMessages.append(QVariantMap{{QStringLiteral("author"), author},
                                         {QStringLiteral("text"), text},
                                         {QStringLiteral("error"), message.value(QStringLiteral("error")).toBool()}});
        if (title.isEmpty() && author == QStringLiteral("user")) {
            title = text.simplified().left(72);
        }
    }
    if (validMessages.isEmpty() || title.isEmpty()) {
        return false;
    }

    auto it = std::find_if(m_conversations.begin(), m_conversations.end(), [&id](const Conversation &item) {
        return item.id == id;
    });
    const bool inserted = it == m_conversations.end();
    if (inserted) {
        if (m_conversations.size() == maxConversations) {
            beginRemoveRows({}, m_conversations.size() - 1, m_conversations.size() - 1);
            m_conversations.removeLast();
            endRemoveRows();
        }
        beginInsertRows({}, 0, 0);
        m_conversations.prepend({id, title, QDateTime::currentDateTimeUtc(), validMessages});
        endInsertRows();
        Q_EMIT countChanged();
    } else {
        const int row = std::distance(m_conversations.begin(), it);
        const Conversation updated{ id, title, QDateTime::currentDateTimeUtc(), validMessages };
        beginResetModel();
        m_conversations.removeAt(row);
        m_conversations.prepend(updated);
        endResetModel();
    }
    return write();
}

QVariantList AssistantConversationStore::loadConversation(int row) const
{
    if (row < 0 || row >= m_conversations.size()) {
        return {};
    }
    return m_conversations.at(row).messages;
}

QString AssistantConversationStore::conversationId(int row) const
{
    return row >= 0 && row < m_conversations.size() ? m_conversations.at(row).id : QString{};
}

void AssistantConversationStore::removeConversation(int row)
{
    if (!m_enabled || row < 0 || row >= m_conversations.size()) {
        return;
    }
    beginRemoveRows({}, row, row);
    m_conversations.removeAt(row);
    endRemoveRows();
    Q_EMIT countChanged();
    write();
}

void AssistantConversationStore::clear()
{
    if (m_conversations.isEmpty()) {
        return;
    }
    beginResetModel();
    m_conversations.clear();
    endResetModel();
    Q_EMIT countChanged();
    if (m_enabled) {
        write();
    }
}

QString AssistantConversationStore::storagePath() const
{
    if (!m_overrideStoragePath.isEmpty()) {
        return m_overrideStoragePath;
    }
    return QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)).filePath(QStringLiteral("conversations.json"));
}

void AssistantConversationStore::load()
{
    const QFileInfo info(storagePath());
    if (!info.exists()) {
        return;
    }
    if (!info.isFile() || info.size() > maxHistoryBytes) {
        m_loadFailed = true;
        return;
    }
    QFile file(info.filePath());
    if (!file.open(QIODevice::ReadOnly)) {
        m_loadFailed = true;
        return;
    }
    const QJsonDocument document = QJsonDocument::fromJson(file.readAll());
    if (!document.isObject() || document.object().value(QStringLiteral("version")).toInt() != 1) {
        m_loadFailed = true;
        return;
    }
    QList<Conversation> loaded;
    const QJsonArray conversations = document.object().value(QStringLiteral("conversations")).toArray();
    for (const QJsonValue &value : conversations) {
        const QJsonObject object = value.toObject();
        const QString id = object.value(QStringLiteral("id")).toString();
        const QString title = object.value(QStringLiteral("title")).toString();
        const QDateTime updated = QDateTime::fromString(object.value(QStringLiteral("updated")).toString(), Qt::ISODateWithMs);
        const QJsonArray jsonMessages = object.value(QStringLiteral("messages")).toArray();
        if (id.isEmpty() || title.isEmpty() || !updated.isValid() || jsonMessages.isEmpty() || jsonMessages.size() > maxMessagesPerConversation) {
            continue;
        }
        QVariantList messages;
        for (const QJsonValue &messageValue : jsonMessages) {
            const QJsonObject message = messageValue.toObject();
            const QString author = message.value(QStringLiteral("author")).toString();
            const QString text = message.value(QStringLiteral("text")).toString();
            if ((author == QStringLiteral("user") || author == QStringLiteral("assistant")) && text.size() <= 100000) {
                messages.append(QVariantMap{{QStringLiteral("author"), author},
                                            {QStringLiteral("text"), text},
                                            {QStringLiteral("error"), message.value(QStringLiteral("error")).toBool()}});
            }
        }
        if (!messages.isEmpty()) {
            loaded.append({id, title, updated, messages});
        }
    }
    std::sort(loaded.begin(), loaded.end(), [](const Conversation &a, const Conversation &b) {
        return a.updated > b.updated;
    });
    beginResetModel();
    m_conversations = loaded.mid(0, maxConversations);
    endResetModel();
    Q_EMIT countChanged();
}

bool AssistantConversationStore::write() const
{
    if (m_loadFailed) {
        return false;
    }
    const QString path = storagePath();
    const QFileInfo info(path);
    QDir dir = info.dir();
    if (!dir.exists() && !dir.mkpath(QStringLiteral("."))) {
        return false;
    }
    QFile::setPermissions(dir.path(), QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);

    QJsonArray conversations;
    for (const Conversation &conversation : m_conversations) {
        QJsonArray messages;
        for (const QVariant &value : conversation.messages) {
            const QVariantMap message = value.toMap();
            messages.append(QJsonObject{{QStringLiteral("author"), message.value(QStringLiteral("author")).toString()},
                                        {QStringLiteral("text"), message.value(QStringLiteral("text")).toString()},
                                        {QStringLiteral("error"), message.value(QStringLiteral("error")).toBool()}});
        }
        conversations.append(QJsonObject{{QStringLiteral("id"), conversation.id},
                                         {QStringLiteral("title"), conversation.title},
                                         {QStringLiteral("updated"), conversation.updated.toString(Qt::ISODateWithMs)},
                                         {QStringLiteral("messages"), messages}});
    }
    const QByteArray json = QJsonDocument(QJsonObject{{QStringLiteral("version"), 1}, {QStringLiteral("conversations"), conversations}})
                                .toJson(QJsonDocument::Compact);
    if (json.size() > maxHistoryBytes) {
        return false;
    }
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly)) {
        return false;
    }
    file.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    if (file.write(json) != json.size() || !file.commit()) {
        return false;
    }
    QFile::setPermissions(path, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    return true;
}
