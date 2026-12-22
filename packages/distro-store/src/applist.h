// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QAbstractListModel>
#include <QPointer>

class App;

// A list of apps of the catalog for one page: the selection, the most
// popular, a category, a search, what is installed, what can be updated.
class AppList : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(Filter filter READ filter WRITE setFilter NOTIFY filterChanged)
    Q_PROPERTY(QString category READ category WRITE setCategory NOTIFY filterChanged)
    Q_PROPERTY(QString query READ query WRITE setQuery NOTIFY filterChanged)
    // At most this many apps; 0 for all.
    Q_PROPERTY(int limit READ limit WRITE setLimit NOTIFY filterChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Filter {
        Featured,
        Popular,
        Category,
        Search,
        Installed,
        Updates,
    };
    Q_ENUM(Filter)

    enum Roles {
        AppRole = Qt::UserRole + 1,
    };

    explicit AppList(QObject *parent = nullptr);

    Filter filter() const { return m_filter; }
    void setFilter(Filter filter);
    QString category() const { return m_category; }
    void setCategory(const QString &category);
    QString query() const { return m_query; }
    void setQuery(const QString &query);
    int limit() const { return m_limit; }
    void setLimit(int limit);
    int count() const { return int(m_apps.size()); }

    Q_INVOKABLE App *get(int row) const;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

Q_SIGNALS:
    void filterChanged();
    void countChanged();

private:
    void rebuild();
    QList<App *> select() const;

    Filter m_filter = Featured;
    QString m_category;
    QString m_query;
    int m_limit = 0;
    QList<App *> m_apps;
};
