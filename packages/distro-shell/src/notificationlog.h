/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QAbstractListModel>
#include <QDateTime>
#include <QList>
#include <QPointer>
#include <QTimer>

#include <functional>

class QAbstractItemModel;

// The notification history of the shell (Nightly 4, item 9). The library's
// own history drops a notification that has no desktop-entry hint when it
// expires, so a notification from a plain script or an application without
// a desktop file never reached the list. This log is fed from a model that
// sees every notification the shell receives (attach()), keeps each one,
// with or without a desktop entry, in the user's data folder (readable by
// the user only) and serves the history panel. It holds the newest
// kMaxEntries and nothing older than kMaxAgeDays.
class NotificationLog : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Roles {
        IdRole = Qt::UserRole + 1,
        ApplicationNameRole,
        ApplicationIconNameRole,
        IconNameRole,
        SummaryRole,
        BodyRole,
        CreatedRole,
        DesktopEntryRole,
        HasDefaultActionRole,
    };

    static constexpr int kMaxEntries = 100;
    static constexpr int kMaxAgeDays = 14;

    explicit NotificationLog(const QString &path = QString(), QObject *parent = nullptr);

    int count() const;
    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    // Follows a model of the library's Notifications type that shows
    // everything (also expired and dismissed ones).
    Q_INVOKABLE void attach(QObject *model);
    // Records one notification (also used by the tests).
    // Notifications the log leaves out, by the desktop entry of their sender.
    void setIgnored(std::function<bool(const QString &desktopEntry)> ignored);
    void record(uint id, const QString &applicationName, const QString &applicationIconName, const QString &iconName,
                const QString &summary, const QString &body, const QDateTime &created, const QString &desktopEntry);
    Q_INVOKABLE void remove(int row);
    Q_INVOKABLE void clear();
    // The application's desktop entry of a row, to open it.
    Q_INVOKABLE QString desktopEntryAt(int row) const;

Q_SIGNALS:
    void countChanged();

private:
    struct Entry {
        uint id = 0;
        QString applicationName;
        QString applicationIconName;
        QString iconName;
        QString summary;
        QString body;
        QDateTime created;
        QString desktopEntry;
    };

    void load();
    void save();
    void scheduleSave();
    void prune();
    void readRows(const QModelIndex &parent, int first, int last);

    QString m_path;
    std::function<bool(const QString &)> m_ignored;
    QList<Entry> m_entries; // newest first
    QPointer<QAbstractItemModel> m_source;
    QTimer m_saveTimer;
};
