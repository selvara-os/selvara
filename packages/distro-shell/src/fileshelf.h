/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QAbstractListModel>
#include <QByteArray>
#include <QHash>
#include <QList>
#include <QProcess>
#include <QString>
#include <QStringList>

// The files kept for the session: dropped on the Activity Island or on the
// taskbar, listed in the island's Files tab and in the taskbar's popover,
// dragged out again. Each drop puts a COPY in the Temporary folder through
// the program of ADR-0929 (`add`), and the shelf lists the copy; taking an
// item off the list deletes that copy only (`remove`: for good, with no
// Trash) and never the original. Without the program the shelf keeps the
// addresses of the files themselves, touches nothing and deletes nothing.
// The list itself is not written to disk.
class FileShelf : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Roles {
        UrlRole = Qt::UserRole + 1,
        NameRole,
    };

    // program: the Temporary program (empty for none: the shelf keeps the
    // addresses of the files themselves).
    explicit FileShelf(QObject *parent = nullptr, const QString &program = defaultProgram());
    static QString defaultProgram();

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;

    // Keeps a local file: starts its copy to Temporary, and the row appears
    // when the copy is made (copyFailed when it cannot be). Returns false
    // when it is not a local file or is already kept (or being copied).
    Q_INVOKABLE bool add(const QString &url);
    Q_INVOKABLE void remove(int row);
    Q_INVOKABLE void clear();

    // The name a file is shown with: its last part, decoded.
    static QString nameOf(const QString &url);

Q_SIGNALS:
    void countChanged();
    // A copy could not be made: the file's name, and what to do, in plain
    // words.
    void copyFailed(const QString &name, const QString &message);

private:
    struct Entry {
        // What is listed and dragged out: the copy, or the file itself.
        QString url;
        QString name;
        // The file that was dropped, and the copy's id (empty: no copy).
        QString source;
        QString copyId;
    };
    void copyFinished(QProcess *process, const QString &source);
    void removeCopies(const QStringList &ids);
    void append(const Entry &entry);

    QList<Entry> m_entries;
    QString m_program;
    QStringList m_copying;
};
