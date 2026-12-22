/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "assistanttranscript.h"

#include <QVariantMap>

AssistantTranscript::AssistantTranscript(QObject *parent)
    : QAbstractListModel(parent)
{
}

int AssistantTranscript::count() const
{
    return m_messages.size();
}

int AssistantTranscript::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_messages.size();
}

QVariant AssistantTranscript::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_messages.size()) {
        return {};
    }
    const Message &message = m_messages.at(index.row());
    switch (role) {
    case AuthorRole:
        return message.author;
    case TextRole:
        return message.text;
    case ErrorRole:
        return message.error;
    default:
        return {};
    }
}

QHash<int, QByteArray> AssistantTranscript::roleNames() const
{
    return {{AuthorRole, "author"}, {TextRole, "text"}, {ErrorRole, "error"}};
}

int AssistantTranscript::appendUserMessage(const QString &text)
{
    const int row = m_messages.size();
    beginInsertRows({}, row, row);
    m_messages.append({QStringLiteral("user"), text, false});
    endInsertRows();
    Q_EMIT countChanged();
    return row;
}

int AssistantTranscript::appendAssistantMessage()
{
    const int row = m_messages.size();
    beginInsertRows({}, row, row);
    m_messages.append({QStringLiteral("assistant"), {}, false});
    endInsertRows();
    Q_EMIT countChanged();
    return row;
}

void AssistantTranscript::updateMessage(int row, const QString &text, bool error)
{
    if (row < 0 || row >= m_messages.size() || m_messages.at(row).author != QStringLiteral("assistant")) {
        return;
    }
    Message &message = m_messages[row];
    if (message.text == text && message.error == error) {
        return;
    }
    message.text = text;
    message.error = error;
    const QModelIndex changed = index(row, 0);
    Q_EMIT dataChanged(changed, changed, {TextRole, ErrorRole});
}

void AssistantTranscript::clear()
{
    if (m_messages.isEmpty()) {
        return;
    }
    beginResetModel();
    m_messages.clear();
    endResetModel();
    Q_EMIT countChanged();
}

QVariantList AssistantTranscript::messages() const
{
    QVariantList result;
    result.reserve(m_messages.size());
    for (const Message &message : m_messages) {
        result.append(QVariantMap{{QStringLiteral("author"), message.author},
                                  {QStringLiteral("text"), message.text},
                                  {QStringLiteral("error"), message.error}});
    }
    return result;
}

void AssistantTranscript::replaceMessages(const QVariantList &messages)
{
    beginResetModel();
    m_messages.clear();
    for (const QVariant &value : messages) {
        const QVariantMap message = value.toMap();
        const QString author = message.value(QStringLiteral("author")).toString();
        if (author != QStringLiteral("user") && author != QStringLiteral("assistant")) {
            continue;
        }
        m_messages.append({author, message.value(QStringLiteral("text")).toString(), message.value(QStringLiteral("error")).toBool()});
    }
    endResetModel();
    Q_EMIT countChanged();
}
