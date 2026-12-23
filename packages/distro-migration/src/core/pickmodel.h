// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "fsutil.h"
#include "selection.h"

#include <functional>
#include <QAbstractListModel>
#include <QSet>
#include <QThreadPool>
#include <QTimer>

#include <atomic>
#include <memory>
#include <vector>

namespace Migration
{

// The tree of the files of another system, as the list the window shows:
// the folders at the top, each one opened when asked. What a folder holds is
// read when it is opened, off the interface thread, and the sizes of its
// folders are worked out one after the other in the background, so a very
// big tree never makes the window wait.
class PickModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(QString query READ query WRITE setQuery NOTIFY queryChanged)
    Q_PROPERTY(QString sortBy READ sortBy WRITE setSortBy NOTIFY sortByChanged)
    Q_PROPERTY(bool searching READ searching NOTIFY searchingChanged)
    Q_PROPERTY(double selectedBytes READ selectedBytes NOTIFY totalsChanged)
    Q_PROPERTY(int selectedCount READ selectedCount NOTIFY totalsChanged)
    Q_PROPERTY(bool calculating READ calculating NOTIFY totalsChanged)
    Q_PROPERTY(bool enough READ enough NOTIFY totalsChanged)
    Q_PROPERTY(double freeBytes READ freeBytes NOTIFY totalsChanged)
    Q_PROPERTY(bool limited READ limited NOTIFY searchingChanged)

public:
    enum Roles {
        NameRole = Qt::UserRole + 1,
        PathRole,
        IsDirRole,
        DepthRole,
        BytesRole,
        FilesRole,
        CheckRole,
        ExpandedRole,
        LoadingRole,
        WhereRole,
    };

    struct Root {
        QString key;
        QString label;
        QString path;
        qint64 bytes = 0;
        int files = 0;
    };

    // One thing to copy: a chosen file or folder, the folder it lies in (by
    // key) and what inside it is left out.
    struct Job {
        QString key;
        QString rootPath;
        QString source;
        bool isDir = false;
        QStringList leftOut;
    };

    explicit PickModel(QObject *parent = nullptr);
    ~PickModel() override;

    // SKIP: folders where the copy is going to be written. DESTINATION: a
    // path on the disk that receives the files, for the free space.
    void setRoots(const QList<Root> &roots, const QStringList &skip, const QString &destination);
    QList<Job> jobs() const;
    // Stop readers before their source disks are closed.
    void stopBackgroundWork();

    QString query() const { return m_query; }
    void setQuery(const QString &query);
    QString sortBy() const { return m_sortBy; }
    void setSortBy(const QString &sortBy);
    bool searching() const { return m_searching; }
    bool limited() const { return m_limited; }
    double selectedBytes() const;
    int selectedCount() const;
    bool calculating() const;
    bool enough() const;
    double freeBytes() const { return double(m_free); }

    // Whether BYTES fit in FREE: a little room is kept for what browsers and
    // apps add.
    static bool fits(qint64 bytes, qint64 free);

    Q_INVOKABLE void toggle(int row);
    Q_INVOKABLE void toggleExpanded(int row);
    Q_INVOKABLE void setExpanded(int row, bool expanded);
    Q_INVOKABLE void clearSelection();
    // Every folder of the account, whole.
    Q_INVOKABLE void selectAll();
    // Reads the free space of the destination again and recomputes whether the choice fits.
    Q_INVOKABLE void refreshFree();
    using FreeSpaceProvider = std::function<qint64(const QString &)>;
    // Tests replace the reading of the free space; an empty function restores it.
    static void setFreeSpaceProvider(FreeSpaceProvider provider);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

Q_SIGNALS:
    void queryChanged();
    void sortByChanged();
    void searchingChanged();
    void totalsChanged();

private:
    struct Node {
        QString name;
        QString path;
        bool isDir = false;
        qint64 bytes = -1;
        int files = -1;
        bool loaded = false;
        bool loading = false;
        bool sizing = false;
        bool expanded = false;
        int depth = 0;
        Node *parent = nullptr;
        std::vector<std::unique_ptr<Node>> kids;
    };
    struct Hit {
        QString path;
        QString name;
        QString where;
        bool isDir = false;
        qint64 bytes = -1;
    };

    Node *rootOf(const QString &path) const;
    const Root *rootInfo(const QString &path) const;
    qint64 sizeOf(const QString &path);
    void requestSize(const QString &path, int priority);
    void applySize(int generation, const QString &path, qint64 bytes, int files);
    void load(Node *node);
    void applyListing(int generation, const QString &path, const QList<DirEntry> &entries);
    void sortKids(Node *node);
    void appendVisible(Node *node, std::vector<Node *> *out) const;
    int rowOf(const Node *node) const;
    void rebuildRows();
    qint64 knownSize(const QString &path) const;
    void changeSelection(const QString &path, bool value);
    void selectionUpdated();
    void recompute();
    void runSearch();
    void applyHits(int generation, const QList<Hit> &hits, bool limited);
    void sortHits();
    QStringList childNames(const QString &path) const;
    bool lessThan(qint64 aBytes, const QString &aName, bool aDir, qint64 bBytes, const QString &bName, bool bDir) const;
    int check(const QString &path, bool isDir) const;

    QList<Root> m_rootInfo;
    QStringList m_skip;
    QString m_destination;
    std::vector<std::unique_ptr<Node>> m_roots;
    QHash<QString, Node *> m_byPath;
    std::vector<Node *> m_rows;
    QList<Hit> m_hits;
    QHash<QString, qint64> m_hitSizes;
    Selection m_selection;
    QString m_query;
    QString m_sortBy = QStringLiteral("name");
    bool m_searching = false;
    bool m_limited = false;
    qint64 m_free = -1;
    qint64 m_total = 0;
    QSet<QString> m_requested;
    int m_generation = 0;
    int m_searchGeneration = 0;
    std::shared_ptr<std::atomic_bool> m_cancel;
    std::shared_ptr<std::atomic_bool> m_searchCancel;
    QThreadPool m_sizePool;
    QThreadPool m_listPool;
    QTimer m_resort;
    QTimer m_searchTimer;
};

}
