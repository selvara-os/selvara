/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QAbstractListModel>
#include <QDateTime>
#include <QVariantList>

class AssistantConversationStore final : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(bool enabled READ enabled NOTIFY enabledChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Role {
        IdRole = Qt::UserRole + 1,
        TitleRole,
        UpdatedRole,
    };
    Q_ENUM(Role)

    explicit AssistantConversationStore(QObject *parent = nullptr);
    explicit AssistantConversationStore(const QString &storagePath, QObject *parent = nullptr);

    bool enabled() const;
    int count() const;
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE void setEnabled(bool enabled);
    Q_INVOKABLE QString newConversationId() const;
    Q_INVOKABLE bool saveConversation(const QString &id, const QVariantList &messages, bool temporaryChat = false);
    Q_INVOKABLE QVariantList loadConversation(int row) const;
    Q_INVOKABLE QString conversationId(int row) const;
    Q_INVOKABLE void removeConversation(int row);
    Q_INVOKABLE void clear();

Q_SIGNALS:
    void enabledChanged();
    void countChanged();

private:
    struct Conversation {
        QString id;
        QString title;
        QDateTime updated;
        QVariantList messages;
    };

    void load();
    bool write() const;
    QString storagePath() const;

    QList<Conversation> m_conversations;
    QString m_overrideStoragePath;
    bool m_enabled = false;
    bool m_loadFailed = false;
};
