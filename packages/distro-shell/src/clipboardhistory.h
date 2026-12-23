/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "clipboardcontent.h"

#include <KConfigWatcher>

#include <QAbstractListModel>
#include <QDateTime>
#include <QList>
#include <QSqlDatabase>
#include <QPointer>
#include <QSize>
#include <QStringList>

class QMimeData;

// Clipboard history (docs/brief.md 5.6). Text, pictures (screenshots too) and
// files copied by any application are read through KSystemClipboard (the
// Wayland data-control protocol) and stored in SQLite. Files, videos and other
// large ones included, are kept as references with a thumbnail, never copied;
// pictures have a size cap and count toward the retention. When the
// application that owns the selection closes, the latest stored copy is
// offered again by this process, so it stays pasteable (P1-18). Privacy rules
// that cannot be turned off:
//  - entries marked secret by password managers are never stored;
//  - the database is readable and writable only by the user (0600);
//  - retention by count and age (pinned items are kept);
//  - "Clear all" deletes from disk and compacts the file (VACUUM);
//  - nothing is stored while an excluded application is active.
// The settings live in @DISTRO_ID@rc [Clipboard] (System Settings >
// Clipboard) and apply at once. Settings clears the history through the
// session bus: org.@DISTRO_ID@.Shell /Clipboard org.@DISTRO_ID@.Clipboard.clearAll.
class ClipboardHistory : public QAbstractListModel
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.@DISTRO_ID@.Clipboard")
    Q_PROPERTY(QString filterText READ filterText WRITE setFilterText NOTIFY filterTextChanged)
    // One kind of entry (KindRole), or -1 for all.
    Q_PROPERTY(int filterKind READ filterKind WRITE setFilterKind NOTIFY filterKindChanged)
    // Desktop id of the active application, set by the shell.
    Q_PROPERTY(QString activeApp READ activeApp WRITE setActiveApp NOTIFY activeAppChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)

public:
    enum Roles {
        TextRole = Qt::UserRole + 1,
        PreviewRole,
        PinnedRole,
        UsedRole,
        // 0 text, 1 picture, 2 files.
        KindRole,
        // A data: URL with the thumbnail, empty when there is none.
        ThumbnailRole,
        // The theme icon of the content, for entries without a thumbnail.
        IconRole,
        // A second line: the size of a picture, the number of files.
        DetailRole,
    };
    Q_ENUM(Roles)

    explicit ClipboardHistory(QObject *parent = nullptr);
    ~ClipboardHistory() override;

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString filterText() const;
    void setFilterText(const QString &text);
    int filterKind() const;
    void setFilterKind(int kind);
    QString activeApp() const;
    void setActiveApp(const QString &app);

    // Puts an item back on the clipboard.
    Q_INVOKABLE void copy(int row);
    // Stores a picture file (a screenshot) in the history and puts it on the
    // clipboard. False if the file is not a readable picture.
    Q_INVOKABLE bool copyImageFile(const QUrl &file);
    Q_INVOKABLE void remove(int row);
    Q_INVOKABLE void togglePin(int row);
    // Deletes every item, pinned ones too, from memory and disk.
    // Also exported on D-Bus.
    Q_SCRIPTABLE void clearAll();

Q_SIGNALS:
    void filterTextChanged();
    void filterKindChanged();
    void activeAppChanged();
    void countChanged();

private:
    struct Item {
        qint64 id = 0;
        int kind = 0;
        // Text, or the file addresses one per line.
        QString text;
        QDateTime used;
        bool pinned = false;
        QSize imageSize;
        QString thumbnailUrl;
    };

    void onClipboardChanged();
    void add(const ClipboardContent::Content &content);
    void offer(qint64 id);
    void requestPreview(qint64 id, const QString &uri);
    void setThumbnail(qint64 id, const QByteArray &png);
    void load();
    QList<int> matching() const;
    void refilter();
    void prune();
    void readSettings();

    QSqlDatabase m_db;
    QList<Item> m_items;
    QList<int> m_visible;
    QString m_filterText;
    int m_filterKind = -1;
    QString m_activeApp;
    int m_maxItems = 200;
    int m_maxAgeDays = 30;
    QStringList m_excludedApps;
    bool m_enabled = true;
    // The stored entry that is on the clipboard now, 0 when the content on
    // it was not stored (secret, excluded application, too large).
    qint64 m_currentId = 0;
    // The data this process offers as the selection owner, if it still does.
    QPointer<QMimeData> m_ownMime;
    KConfigWatcher::Ptr m_watcher;
};
