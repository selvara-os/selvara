/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QAbstractListModel>
#include <QUrl>

class AssistantAttachments : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)

public:
    enum Role {
        FileNameRole = Qt::UserRole + 1,
        SizeRole,
    };
    Q_ENUM(Role)

    explicit AssistantAttachments(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    int count() const;
    QString error() const;

    Q_INVOKABLE bool addFile(const QUrl &url);
    Q_INVOKABLE void remove(int row);
    Q_INVOKABLE void clear();
    Q_INVOKABLE QString promptContext() const;
    Q_INVOKABLE QString transcriptSummary() const;

Q_SIGNALS:
    void countChanged();
    void errorChanged();

private:
    struct Attachment
    {
        QString fileName;
        QString text;
        qsizetype bytes = 0;
    };

    void setError(const QString &error);
    QList<Attachment> m_attachments;
    QString m_error;
};
