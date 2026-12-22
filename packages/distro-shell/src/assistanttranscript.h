/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QAbstractListModel>
#include <QVariantList>

class AssistantTranscript final : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Role {
        AuthorRole = Qt::UserRole + 1,
        TextRole,
        ErrorRole,
    };
    Q_ENUM(Role)

    explicit AssistantTranscript(QObject *parent = nullptr);

    int count() const;
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE int appendUserMessage(const QString &text);
    Q_INVOKABLE int appendAssistantMessage();
    Q_INVOKABLE void updateMessage(int row, const QString &text, bool error = false);
    Q_INVOKABLE void clear();
    Q_INVOKABLE QVariantList messages() const;
    Q_INVOKABLE void replaceMessages(const QVariantList &messages);

Q_SIGNALS:
    void countChanged();

private:
    struct Message {
        QString author;
        QString text;
        bool error = false;
    };
    QList<Message> m_messages;
};
