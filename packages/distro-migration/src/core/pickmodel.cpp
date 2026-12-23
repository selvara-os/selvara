// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "pickmodel.h"

#include <QCollator>
#include <QFile>
#include <QFileInfo>

#include <algorithm>

#include <sys/stat.h>

namespace Migration
{

namespace
{
constexpr int HitLimit = 500;

bool underPath(const QString &path, const QString &root)
{
    return path == root || path.startsWith(root + u'/');
}
}

PickModel::PickModel(QObject *parent)
    : QAbstractListModel(parent)
    , m_cancel(std::make_shared<std::atomic_bool>(false))
    , m_searchCancel(std::make_shared<std::atomic_bool>(false))
{
    // One size at a time keeps the disk calm; the folders that are opened
    // are listed on their own so that they never wait for the sizes.
    m_sizePool.setMaxThreadCount(1);
    m_listPool.setMaxThreadCount(2);
    m_resort.setSingleShot(true);
    m_resort.setInterval(250);
    connect(&m_resort, &QTimer::timeout, this, [this] {
        if (m_sortBy == u"size") {
            for (const auto &root : m_roots) {
                std::vector<Node *> stack{root.get()};
                while (!stack.empty()) {
                    Node *n = stack.back();
                    stack.pop_back();
                    if (n->loaded) {
                        sortKids(n);
                        for (const auto &kid : n->kids) {
                            stack.push_back(kid.get());
                        }
                    }
                }
            }
            rebuildRows();
            sortHits();
        }
        if (rowCount() > 0) {
            Q_EMIT dataChanged(index(0), index(rowCount() - 1), {BytesRole, FilesRole});
        }
        recompute();
    });
    m_searchTimer.setSingleShot(true);
    m_searchTimer.setInterval(250);
    connect(&m_searchTimer, &QTimer::timeout, this, &PickModel::runSearch);
}

PickModel::~PickModel()
{
    stopBackgroundWork();
}

void PickModel::stopBackgroundWork()
{
    m_searchTimer.stop();
    m_resort.stop();
    ++m_generation;
    ++m_searchGeneration;
    m_cancel->store(true);
    m_searchCancel->store(true);
    m_sizePool.clear();
    m_sizePool.waitForDone();
    m_listPool.clear();
    m_listPool.waitForDone();
}

QHash<int, QByteArray> PickModel::roleNames() const
{
    return {{NameRole, "name"}, {PathRole, "path"},         {IsDirRole, "isDir"},       {DepthRole, "depth"}, {BytesRole, "bytes"},
            {FilesRole, "files"}, {CheckRole, "checkState"}, {ExpandedRole, "expanded"}, {LoadingRole, "loading"}, {WhereRole, "where"}};
}

int PickModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid()) {
        return 0;
    }
    return m_query.isEmpty() ? int(m_rows.size()) : int(m_hits.size());
}

int PickModel::check(const QString &path, bool isDir) const
{
    return int(m_selection.state(path, isDir));
}

qint64 PickModel::knownSize(const QString &path) const
{
    if (const Node *node = m_byPath.value(path)) {
        return node->bytes;
    }
    return m_hitSizes.value(path, -1);
}

QVariant PickModel::data(const QModelIndex &idx, int role) const
{
    if (!idx.isValid() || idx.row() < 0 || idx.row() >= rowCount()) {
        return {};
    }
    if (m_query.isEmpty()) {
        const Node *n = m_rows[idx.row()];
        switch (role) {
        case NameRole:
            return n->name;
        case PathRole:
            return n->path;
        case IsDirRole:
            return n->isDir;
        case DepthRole:
            return n->depth;
        case BytesRole:
            return double(n->bytes);
        case FilesRole:
            return n->files;
        case CheckRole:
            return check(n->path, n->isDir);
        case ExpandedRole:
            return n->expanded;
        case LoadingRole:
            return n->loading;
        case WhereRole:
            return QString();
        }
        return {};
    }
    const Hit &h = m_hits.at(idx.row());
    switch (role) {
    case NameRole:
        return h.name;
    case PathRole:
        return h.path;
    case IsDirRole:
        return h.isDir;
    case DepthRole:
        return 0;
    case BytesRole:
        return double(knownSize(h.path));
    case FilesRole: {
        const Node *n = m_byPath.value(h.path);
        return n ? n->files : -1;
    }
    case CheckRole:
        return check(h.path, h.isDir);
    case ExpandedRole:
    case LoadingRole:
        return false;
    case WhereRole:
        return h.where;
    }
    return {};
}

// ---- Roots, order and tree ---------------------------------------------------

void PickModel::setRoots(const QList<Root> &roots, const QStringList &skip, const QString &destination)
{
    beginResetModel();
    stopBackgroundWork();
    m_cancel = std::make_shared<std::atomic_bool>(false);
    m_searchCancel = std::make_shared<std::atomic_bool>(false);
    ++m_generation;
    ++m_searchGeneration;
    m_rootInfo = roots;
    m_skip = skip;
    m_destination = destination;
    m_roots.clear();
    m_byPath.clear();
    m_rows.clear();
    m_hits.clear();
    m_hitSizes.clear();
    m_requested.clear();
    m_selection.clear();
    m_query.clear();
    m_searching = false;
    for (const Root &root : roots) {
        auto node = std::make_unique<Node>();
        node->name = root.label;
        node->path = root.path;
        node->isDir = true;
        node->bytes = root.bytes;
        node->files = root.files;
        m_byPath.insert(node->path, node.get());
        m_rows.push_back(node.get());
        m_roots.push_back(std::move(node));
    }
    endResetModel();
    Q_EMIT queryChanged();
    Q_EMIT searchingChanged();
    selectionUpdated();
    // Show each root immediately, then fill in its size without resetting the
    // model or disturbing a choice made while the scan is running.
    for (const Root &root : roots) {
        if (root.bytes < 0) {
            requestSize(root.path, 0);
        }
    }
}

bool PickModel::lessThan(qint64 aBytes, const QString &aName, bool aDir, qint64 bBytes, const QString &bName, bool bDir) const
{
    static const QCollator collator = [] {
        QCollator c;
        c.setNumericMode(true);
        c.setCaseSensitivity(Qt::CaseInsensitive);
        return c;
    }();
    if (m_sortBy == u"size") {
        // Sizes not worked out yet go last.
        if ((aBytes < 0) != (bBytes < 0)) {
            return aBytes >= 0;
        }
        if (aBytes != bBytes) {
            return aBytes > bBytes;
        }
    } else if (aDir != bDir) {
        return aDir;
    }
    return collator.compare(aName, bName) < 0;
}

void PickModel::sortKids(Node *node)
{
    std::stable_sort(node->kids.begin(), node->kids.end(), [this](const std::unique_ptr<Node> &a, const std::unique_ptr<Node> &b) {
        return lessThan(a->bytes, a->name, a->isDir, b->bytes, b->name, b->isDir);
    });
}

void PickModel::sortHits()
{
    if (m_query.isEmpty() || m_hits.isEmpty()) {
        return;
    }
    beginResetModel();
    std::stable_sort(m_hits.begin(), m_hits.end(), [this](const Hit &a, const Hit &b) {
        return lessThan(knownSize(a.path), a.name, a.isDir, knownSize(b.path), b.name, b.isDir);
    });
    endResetModel();
}

void PickModel::appendVisible(Node *node, std::vector<Node *> *out) const
{
    if (!node->expanded || !node->loaded) {
        return;
    }
    for (const auto &kid : node->kids) {
        out->push_back(kid.get());
        appendVisible(kid.get(), out);
    }
}

int PickModel::rowOf(const Node *node) const
{
    const auto it = std::find(m_rows.begin(), m_rows.end(), node);
    return it == m_rows.end() ? -1 : int(it - m_rows.begin());
}

void PickModel::rebuildRows()
{
    if (!m_query.isEmpty()) {
        return;
    }
    Q_EMIT layoutAboutToBeChanged();
    m_rows.clear();
    for (const auto &root : m_roots) {
        m_rows.push_back(root.get());
        appendVisible(root.get(), &m_rows);
    }
    Q_EMIT layoutChanged();
}

void PickModel::setSortBy(const QString &sortBy)
{
    const QString value = sortBy == u"size" ? QStringLiteral("size") : QStringLiteral("name");
    if (value == m_sortBy) {
        return;
    }
    m_sortBy = value;
    for (const auto &root : m_roots) {
        std::vector<Node *> stack{root.get()};
        while (!stack.empty()) {
            Node *n = stack.back();
            stack.pop_back();
            if (n->loaded) {
                sortKids(n);
                for (const auto &kid : n->kids) {
                    stack.push_back(kid.get());
                }
            }
        }
    }
    rebuildRows();
    sortHits();
    Q_EMIT sortByChanged();
}

void PickModel::load(Node *node)
{
    if (node->loaded || node->loading || !node->isDir) {
        return;
    }
    node->loading = true;
    const QString path = node->path;
    const int generation = m_generation;
    const auto cancel = m_cancel;
    const QStringList skip = m_skip;
    m_listPool.start([=, this] {
        const QList<DirEntry> entries = listFolder(path, cancel.get(), skip);
        if (cancel->load()) {
            return;
        }
        QMetaObject::invokeMethod(this, [=, this] { applyListing(generation, path, entries); }, Qt::QueuedConnection);
    });
}

void PickModel::applyListing(int generation, const QString &path, const QList<DirEntry> &entries)
{
    Node *node = m_byPath.value(path);
    if (generation != m_generation || !node) {
        return;
    }
    node->loading = false;
    node->kids.reserve(entries.size());
    for (const DirEntry &entry : entries) {
        auto kid = std::make_unique<Node>();
        kid->name = entry.name;
        kid->path = path + u'/' + entry.name;
        kid->isDir = entry.isDir;
        kid->bytes = entry.isDir ? -1 : entry.bytes;
        kid->files = entry.isDir ? -1 : 1;
        kid->depth = node->depth + 1;
        kid->parent = node;
        m_byPath.insert(kid->path, kid.get());
        node->kids.push_back(std::move(kid));
    }
    sortKids(node);
    node->loaded = true;
    if (m_query.isEmpty() && node->expanded) {
        const int row = rowOf(node);
        if (row >= 0) {
            std::vector<Node *> added;
            appendVisible(node, &added);
            if (!added.empty()) {
                beginInsertRows({}, row + 1, row + int(added.size()));
                m_rows.insert(m_rows.begin() + row + 1, added.begin(), added.end());
                endInsertRows();
            }
            Q_EMIT dataChanged(index(row), index(row), {LoadingRole});
        }
    }
    for (const auto &kid : node->kids) {
        if (kid->isDir) {
            requestSize(kid->path, 0);
        }
    }
    // A folder that was chosen as a whole now shows its content as chosen,
    // and a total waiting for this folder can be worked out.
    selectionUpdated();
}

void PickModel::setExpanded(int row, bool expanded)
{
    if (!m_query.isEmpty() || row < 0 || row >= int(m_rows.size())) {
        return;
    }
    Node *node = m_rows[row];
    if (!node->isDir || node->expanded == expanded) {
        return;
    }
    node->expanded = expanded;
    if (expanded) {
        if (!node->loaded) {
            load(node);
        } else {
            std::vector<Node *> added;
            appendVisible(node, &added);
            if (!added.empty()) {
                beginInsertRows({}, row + 1, row + int(added.size()));
                m_rows.insert(m_rows.begin() + row + 1, added.begin(), added.end());
                endInsertRows();
            }
        }
    } else {
        int last = row;
        while (last + 1 < int(m_rows.size()) && m_rows[last + 1]->depth > node->depth) {
            ++last;
        }
        if (last > row) {
            beginRemoveRows({}, row + 1, last);
            m_rows.erase(m_rows.begin() + row + 1, m_rows.begin() + last + 1);
            endRemoveRows();
        }
    }
    Q_EMIT dataChanged(index(row), index(row), {ExpandedRole, LoadingRole});
}

void PickModel::toggleExpanded(int row)
{
    if (m_query.isEmpty() && row >= 0 && row < int(m_rows.size())) {
        setExpanded(row, !m_rows[row]->expanded);
    }
}

// ---- Sizes -------------------------------------------------------------------

void PickModel::requestSize(const QString &path, int priority)
{
    if (m_requested.contains(path)) {
        return;
    }
    m_requested.insert(path);
    const int generation = m_generation;
    const auto cancel = m_cancel;
    const QStringList skip = m_skip;
    m_sizePool.start(
        [=, this] {
            if (cancel->load()) {
                return;
            }
            const TreeSize size = treeSize(path, cancel.get(), skip);
            if (cancel->load()) {
                return;
            }
            QMetaObject::invokeMethod(this, [=, this] { applySize(generation, path, size.bytes, size.files); }, Qt::QueuedConnection);
        },
        priority);
}

void PickModel::applySize(int generation, const QString &path, qint64 bytes, int files)
{
    if (generation != m_generation) {
        return;
    }
    if (Node *node = m_byPath.value(path)) {
        node->bytes = bytes;
        node->files = files;
    }
    if (m_hitSizes.contains(path)) {
        m_hitSizes[path] = bytes;
    }
    // Many sizes arrive in a row: the list and the total follow together.
    if (!m_resort.isActive()) {
        m_resort.start();
    }
}

qint64 PickModel::sizeOf(const QString &path)
{
    if (const Node *node = m_byPath.value(path)) {
        if (node->isDir && node->bytes < 0) {
            requestSize(path, 1);
        }
        return node->bytes;
    }
    const auto it = m_hitSizes.constFind(path);
    if (it != m_hitSizes.constEnd()) {
        return it.value();
    }
    struct stat st;
    if (lstat(QFile::encodeName(path).constData(), &st) != 0) {
        return 0;
    }
    if (S_ISDIR(st.st_mode)) {
        m_hitSizes.insert(path, -1);
        requestSize(path, 1);
        return -1;
    }
    const qint64 bytes = qint64(st.st_size);
    m_hitSizes.insert(path, bytes);
    return bytes;
}

// ---- Choosing ------------------------------------------------------------------

QStringList PickModel::childNames(const QString &path) const
{
    QStringList names;
    const Node *node = m_byPath.value(path);
    if (node && node->loaded) {
        for (const auto &kid : node->kids) {
            names.append(kid->name);
        }
    }
    return names;
}

const PickModel::Root *PickModel::rootInfo(const QString &path) const
{
    for (const Root &root : m_rootInfo) {
        if (underPath(path, root.path)) {
            return &root;
        }
    }
    return nullptr;
}

void PickModel::changeSelection(const QString &path, bool value)
{
    const Root *root = rootInfo(path);
    m_selection.setWithParents(path, value, [this](const QString &p) { return childNames(p); }, root ? root->path : QString());
    selectionUpdated();
}

void PickModel::toggle(int row)
{
    if (row < 0 || row >= rowCount()) {
        return;
    }
    const QString path = data(index(row), PathRole).toString();
    const bool isDir = data(index(row), IsDirRole).toBool();
    changeSelection(path, check(path, isDir) != int(PickState::Checked));
}

void PickModel::clearSelection()
{
    m_selection.clear();
    selectionUpdated();
}

void PickModel::selectAll()
{
    m_selection.clear();
    for (const auto &root : m_roots) {
        m_selection.set(root->path, true);
    }
    selectionUpdated();
}

void PickModel::selectionUpdated()
{
    if (rowCount() > 0) {
        Q_EMIT dataChanged(index(0), index(rowCount() - 1), {CheckRole});
    }
    recompute();
}

namespace {
PickModel::FreeSpaceProvider &freeProvider()
{
    static PickModel::FreeSpaceProvider provider;
    return provider;
}
}

void PickModel::setFreeSpaceProvider(FreeSpaceProvider provider)
{
    freeProvider() = std::move(provider);
}

void PickModel::refreshFree()
{
    // Read again from the destination every time: the figure must never be older than the last change.
    const QString where = m_destination.isEmpty() ? QStringLiteral("/") : m_destination;
    const qint64 value = freeProvider() ? freeProvider()(where) : freeSpace(where);
    if (value != m_free) {
        m_free = value;
        Q_EMIT totalsChanged();
    }
}

void PickModel::recompute()
{
    refreshFree();
    m_total = m_selection.total([this](const QString &path) { return sizeOf(path); });
    Q_EMIT totalsChanged();
}

double PickModel::selectedBytes() const
{
    return double(m_total);
}

int PickModel::selectedCount() const
{
    return int(m_selection.selectedRoots().size());
}

bool PickModel::calculating() const
{
    return m_total < 0;
}

bool PickModel::fits(qint64 bytes, qint64 free)
{
    return free < 0 || bytes + bytes / 20 + 50 * 1024 * 1024 <= free;
}

bool PickModel::enough() const
{
    return m_total >= 0 && fits(m_total, m_free);
}

QList<PickModel::Job> PickModel::jobs() const
{
    QList<Job> result;
    const QStringList starts = m_selection.selectedRoots();
    for (const QString &path : starts) {
        const Root *root = rootInfo(path);
        if (!root) {
            continue;
        }
        Job job;
        job.key = root->key;
        job.rootPath = root->path;
        job.source = path;
        const Node *node = m_byPath.value(path);
        job.isDir = node ? node->isDir : QFileInfo(path).isDir();
        job.leftOut = m_selection.excludedUnder(path);
        result.append(job);
    }
    return result;
}

// ---- Search ---------------------------------------------------------------------

void PickModel::setQuery(const QString &query)
{
    const QString value = query.trimmed();
    if (value == m_query) {
        return;
    }
    m_searchCancel->store(true);
    m_searchCancel = std::make_shared<std::atomic_bool>(false);
    ++m_searchGeneration;
    m_searchTimer.stop();
    beginResetModel();
    m_query = value;
    m_hits.clear();
    m_searching = !value.isEmpty();
    m_limited = false;
    if (value.isEmpty()) {
        // The list follows what was opened in the meantime.
        m_rows.clear();
        for (const auto &root : m_roots) {
            m_rows.push_back(root.get());
            appendVisible(root.get(), &m_rows);
        }
    }
    endResetModel();
    if (m_searching) {
        m_searchTimer.start();
    }
    Q_EMIT queryChanged();
    Q_EMIT searchingChanged();
}

void PickModel::runSearch()
{
    if (m_query.isEmpty()) {
        return;
    }
    const QString needle = m_query;
    const int generation = m_searchGeneration;
    const auto cancel = m_searchCancel;
    const QStringList skip = m_skip;
    const QList<Root> roots = m_rootInfo;
    m_listPool.start([=, this] {
        QList<Hit> hits;
        bool limited = false;
        for (const Root &root : roots) {
            const int room = HitLimit - int(hits.size());
            if (room <= 0 || cancel->load()) {
                limited = room <= 0;
                break;
            }
            const QStringList found = findByName(root.path, needle, room, cancel.get(), skip);
            for (const QString &path : found) {
                struct stat st;
                if (lstat(QFile::encodeName(path).constData(), &st) != 0) {
                    continue;
                }
                Hit hit;
                hit.path = path;
                hit.name = path.mid(path.lastIndexOf(u'/') + 1);
                const QString parent = path.left(path.lastIndexOf(u'/'));
                hit.where = root.label + parent.mid(root.path.size());
                hit.isDir = S_ISDIR(st.st_mode);
                hit.bytes = hit.isDir ? -1 : qint64(st.st_size);
                hits.append(hit);
            }
            if (found.size() >= room) {
                limited = true;
            }
        }
        if (cancel->load()) {
            return;
        }
        QMetaObject::invokeMethod(this, [=, this] { applyHits(generation, hits, limited); }, Qt::QueuedConnection);
    });
}

void PickModel::applyHits(int generation, const QList<Hit> &hits, bool limited)
{
    if (generation != m_searchGeneration || m_query.isEmpty()) {
        return;
    }
    for (const Hit &hit : hits) {
        const Node *node = m_byPath.value(hit.path);
        if (node) {
            if (node->isDir && node->bytes < 0) {
                requestSize(hit.path, 0);
            }
        } else if (!m_hitSizes.contains(hit.path)) {
            m_hitSizes.insert(hit.path, hit.bytes);
            if (hit.isDir) {
                requestSize(hit.path, 0);
            }
        }
    }
    beginResetModel();
    m_hits = hits;
    m_searching = false;
    m_limited = limited;
    endResetModel();
    sortHits();
    Q_EMIT searchingChanged();
}

}
