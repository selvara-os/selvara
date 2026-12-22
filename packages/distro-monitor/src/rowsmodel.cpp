// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "rowsmodel.h"

#include <QSet>

using namespace Qt::StringLiterals;

namespace Monitor
{
int RowsModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_rows.size();
}

QVariant RowsModel::data(const QModelIndex &index, int role) const
{
    return role == Qt::UserRole && index.row() >= 0 && index.row() < m_rows.size() ? QVariant(m_rows[index.row()]) : QVariant();
}

QHash<int, QByteArray> RowsModel::roleNames() const
{
    return {{Qt::UserRole, "row"}};
}

QVariantMap RowsModel::get(int row) const
{
    return m_rows.value(row);
}

int RowsModel::indexOfKey(const QString &key) const
{
    for (int i = 0; i < m_rows.size(); ++i) {
        if (m_rows[i].value(u"key"_s).toString() == key) {
            return i;
        }
    }
    return -1;
}

void RowsModel::setRows(const QList<QVariantMap> &rows)
{
    const qsizetype before = m_rows.size();
    QSet<QString> wanted;
    for (const QVariantMap &row : rows) {
        wanted.insert(row.value(u"key"_s).toString());
    }
    for (int i = m_rows.size() - 1; i >= 0; --i) {
        if (!wanted.contains(m_rows[i].value(u"key"_s).toString())) {
            beginRemoveRows({}, i, i);
            m_rows.removeAt(i);
            endRemoveRows();
        }
    }
    QSet<QString> present;
    for (const QVariantMap &row : std::as_const(m_rows)) {
        present.insert(row.value(u"key"_s).toString());
    }
    for (int i = 0; i < rows.size(); ++i) {
        const QString key = rows[i].value(u"key"_s).toString();
        if (i >= m_rows.size() || m_rows[i].value(u"key"_s).toString() != key) {
            int from = -1;
            if (present.contains(key)) {
                for (int j = i + 1; j < m_rows.size(); ++j) {
                    if (m_rows[j].value(u"key"_s).toString() == key) {
                        from = j;
                        break;
                    }
                }
            }
            if (from >= 0) {
                beginMoveRows({}, from, from, {}, i);
                m_rows.move(from, i);
                endMoveRows();
            } else {
                beginInsertRows({}, i, i);
                m_rows.insert(i, rows[i]);
                endInsertRows();
                continue;
            }
        }
        if (m_rows[i] != rows[i]) {
            m_rows[i] = rows[i];
            Q_EMIT dataChanged(index(i), index(i), {Qt::UserRole});
        }
    }
    if (m_rows.size() != before) {
        Q_EMIT countChanged();
    }
}
}
