// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "applist.h"

#include "app.h"
#include "catalog.h"

#include <QSet>

using namespace Qt::StringLiterals;

AppList::AppList(QObject *parent)
    : QAbstractListModel(parent)
{
    if (Catalog *catalog = Catalog::instance()) {
        connect(catalog, &Catalog::appsChanged, this, &AppList::rebuild);
        connect(catalog, &Catalog::featuredChanged, this, [this] {
            if (m_filter == Featured || m_filter == Popular) {
                rebuild();
            }
        });
        connect(catalog, &Catalog::updatesChanged, this, [this] {
            if (m_filter == Updates) {
                rebuild();
            }
        });
    }
}

void AppList::setFilter(Filter filter)
{
    if (filter != m_filter) {
        m_filter = filter;
        Q_EMIT filterChanged();
        rebuild();
    }
}

void AppList::setCategory(const QString &category)
{
    if (category != m_category) {
        m_category = category;
        Q_EMIT filterChanged();
        rebuild();
    }
}

void AppList::setQuery(const QString &query)
{
    if (query != m_query) {
        m_query = query;
        Q_EMIT filterChanged();
        rebuild();
    }
}

void AppList::setLimit(int limit)
{
    if (limit != m_limit) {
        m_limit = limit;
        Q_EMIT filterChanged();
        rebuild();
    }
}

QList<App *> AppList::select() const
{
    const Catalog *catalog = Catalog::instance();
    if (!catalog) {
        return {};
    }
    QList<App *> result;
    switch (m_filter) {
    case Featured:
    case Popular: {
        const QStringList ids = m_filter == Featured ? catalog->featuredIds() : catalog->popularIds();
        QSet<App *> seen;
        for (const QString &id : ids) {
            App *app = catalog->shownApp(id);
            if (app && !seen.contains(app)) {
                seen.insert(app);
                result.append(app);
            }
        }
        // Popular: what the selection does not show already.
        if (m_filter == Popular) {
            for (const QString &id : catalog->featuredIds()) {
                result.removeAll(catalog->shownApp(id));
            }
        }
        break;
    }
    case Category:
        for (App *app : catalog->apps()) {
            if (app->categories().contains(m_category)) {
                result.append(app);
            }
        }
        break;
    case Search: {
        // From the first letter: names that start with the text first,
        // then names that contain it, then the other words of the app.
        const QString query = m_query.trimmed().toLower();
        if (query.isEmpty()) {
            break;
        }
        const QStringList words = query.split(u' ', Qt::SkipEmptyParts);
        QList<App *> starts;
        QList<App *> contains;
        QList<App *> others;
        for (App *app : catalog->apps()) {
            const QString name = app->searchName();
            if (name.startsWith(query)) {
                starts.append(app);
            } else if (name.contains(query)) {
                contains.append(app);
            } else if (query.size() >= 2) {
                const bool all = std::all_of(words.cbegin(), words.cend(), [app, &name](const QString &word) {
                    return name.contains(word) || app->searchText().contains(word);
                });
                if (all) {
                    others.append(app);
                }
            }
        }
        // Installed apps first within each group.
        for (QList<App *> *group : {&starts, &contains, &others}) {
            std::stable_partition(group->begin(), group->end(), [](const App *app) {
                return app->isInstalled();
            });
            result.append(*group);
        }
        break;
    }
    case Installed:
        for (App *app : catalog->apps()) {
            if (app->isInstalled() || (app->isBusy() && app->state() == App::Removing)) {
                result.append(app);
            }
        }
        break;
    case Updates:
        for (App *app : catalog->apps()) {
            if (app->source() == App::Flatpak && (app->isUpdatable() || app->state() == App::Updating)) {
                result.append(app);
            }
        }
        break;
    }
    if (m_limit > 0 && result.size() > m_limit) {
        result.resize(m_limit);
    }
    return result;
}

void AppList::rebuild()
{
    const QList<App *> apps = select();
    if (apps == m_apps) {
        return;
    }
    const int oldCount = count();
    beginResetModel();
    m_apps = apps;
    endResetModel();
    if (oldCount != count()) {
        Q_EMIT countChanged();
    }
}

App *AppList::get(int row) const
{
    return m_apps.value(row);
}

int AppList::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_apps.size());
}

QVariant AppList::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_apps.size()) {
        return {};
    }
    if (role == AppRole) {
        return QVariant::fromValue<QObject *>(m_apps.at(index.row()));
    }
    if (role == Qt::DisplayRole) {
        return m_apps.at(index.row())->name();
    }
    return {};
}

QHash<int, QByteArray> AppList::roleNames() const
{
    return {{AppRole, "app"}, {Qt::DisplayRole, "display"}};
}
