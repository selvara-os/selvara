/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "desktopmodel.h"
#include "appsmodel.h"

#include "systemvolume.h"

#include <KConfig>
#include <KConfigGroup>
#include <KDesktopFile>
#include <KDirLister>
#include <KDirModel>
#include <KFileItem>
#include <KIO/JobUiDelegateFactory>
#include <KIO/OpenUrlJob>
#include <KJobUiDelegate>
#include <KLocalizedString>
#include <KSycoca>
#include <Solid/DeviceNotifier>
#include <Solid/StorageAccess>
#include <Solid/StorageVolume>

#include <QCollator>
#include <QDir>
#include <QFileInfo>
#include <QMimeDatabase>
#include <QSet>
#include <QStandardPaths>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
QString desktopDir()
{
    return QStandardPaths::writableLocation(QStandardPaths::DesktopLocation);
}

QString trashFilesDir()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/Trash/files"_s;
}

// Where KIO's Trash says whether any Trash, also one on another disk, holds
// something.
QString trashStatusFile()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/trashrc"_s;
}

QString cellText(const QPoint &cell)
{
    return u"%1,%2"_s.arg(cell.x()).arg(cell.y());
}

bool isFileOfTheDesktop(const QString &kind)
{
    return kind == u"folder"_s || kind == u"file"_s || kind == u"app"_s;
}
}

DesktopModel::DesktopModel(QObject *parent)
    : QAbstractListModel(parent)
    , m_files(new KDirModel(this))
    , m_places(KSharedConfig::openConfig(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@/desktop"_s,
                                         KConfig::SimpleConfig))
    , m_sortBy(u"name"_s)
{
    // Changes come in bursts (a copy, a mount): look once they settle.
    m_reloadTimer.setSingleShot(true);
    m_reloadTimer.setInterval(100);
    connect(&m_reloadTimer, &QTimer::timeout, this, &DesktopModel::reload);

    m_expiryTimer.setSingleShot(true);
    m_expiryTimer.setInterval(30000);
    connect(&m_expiryTimer, &QTimer::timeout, this, [this] {
        m_expected.clear();
        m_renames.clear();
    });

    QDir().mkpath(desktopDir());
    QDir().mkpath(trashFilesDir());

    KDirLister *lister = m_files->dirLister();
    // The desktop is not a window that can show an error box of its own.
    lister->setAutoErrorHandlingEnabled(false);
    const auto listed = [this] {
        m_listed = true;
        schedule();
    };
    connect(lister, &KCoreDirLister::completed, this, listed);
    connect(lister, &KCoreDirLister::canceled, this, listed);
    // A file renamed in another program keeps its icon's place.
    connect(lister, &KCoreDirLister::refreshItems, this, [this](const QList<QPair<KFileItem, KFileItem>> &items) {
        for (const auto &item : items) {
            if (item.first.url() != item.second.url()) {
                expectRename(item.first.url(), item.second.url());
            }
        }
    });
    connect(m_files, &QAbstractItemModel::rowsInserted, this, &DesktopModel::schedule);
    connect(m_files, &QAbstractItemModel::rowsRemoved, this, &DesktopModel::schedule);
    connect(m_files, &QAbstractItemModel::dataChanged, this, &DesktopModel::schedule);
    connect(m_files, &QAbstractItemModel::modelReset, this, &DesktopModel::schedule);
    connect(m_files, &QAbstractItemModel::layoutChanged, this, &DesktopModel::schedule);
    m_files->openUrl(QUrl::fromLocalFile(desktopDir()));

    connect(&m_trashWatcher, &QFileSystemWatcher::directoryChanged, this, &DesktopModel::schedule);
    connect(&m_trashWatcher, &QFileSystemWatcher::fileChanged, this, &DesktopModel::schedule);

    // An application that was installed, updated or removed changes the name
    // and the picture of the icons that lead to it.
    connect(KSycoca::self(), &KSycoca::databaseChanged, this, &DesktopModel::schedule);

    auto *notifier = Solid::DeviceNotifier::instance();
    connect(notifier, &Solid::DeviceNotifier::deviceAdded, this, [this](const QString &udi) {
        if (m_showDrives) {
            watchDevice(udi);
            schedule();
        }
    });
    connect(notifier, &Solid::DeviceNotifier::deviceRemoved, this, [this](const QString &udi) {
        m_devices.remove(udi);
        schedule();
    });

    schedule();
}

DesktopModel::~DesktopModel() = default;

int DesktopModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_entries.size());
}

QVariant DesktopModel::data(const QModelIndex &index, int role) const
{
    if (!checkIndex(index, CheckIndexOption::IndexIsValid)) {
        return {};
    }
    const Entry &entry = m_entries.at(index.row());
    switch (role) {
    case IdRole:
        return entry.item.id;
    case Qt::DisplayRole:
    case NameRole:
        return entry.item.name;
    case FileNameRole:
        return entry.fileName;
    case IconNameRole:
        return entry.iconName;
    case KindRole:
        return entry.item.kind;
    case ColumnRole:
        return entry.cell.x();
    case RowRole:
        return entry.cell.y();
    case UrlRole:
        return entry.url;
    case ApplicationPathRole:
        return entry.applicationPath;
    }
    return {};
}

QHash<int, QByteArray> DesktopModel::roleNames() const
{
    return {
        {IdRole, "entryId"},
        {NameRole, "name"},
        {FileNameRole, "fileName"},
        {IconNameRole, "iconName"},
        {KindRole, "kind"},
        {ColumnRole, "column"},
        {RowRole, "cellRow"},
        {UrlRole, "url"},
        {ApplicationPathRole, "applicationPath"},
    };
}

int DesktopModel::rows() const
{
    return m_rows;
}

void DesktopModel::setRows(int rows)
{
    rows = std::max(0, rows);
    if (rows != m_rows) {
        m_rows = rows;
        Q_EMIT rowsChanged();
        schedule();
    }
}

int DesktopModel::columns() const
{
    return m_columns;
}

void DesktopModel::setColumns(int columns)
{
    columns = std::max(0, columns);
    if (columns != m_columns) {
        m_columns = columns;
        Q_EMIT columnsChanged();
        schedule();
    }
}

QString DesktopModel::screenName() const
{
    return m_screenName;
}

void DesktopModel::setScreenName(const QString &name)
{
    if (name != m_screenName) {
        m_screenName = name;
        Q_EMIT screenNameChanged();
        schedule();
    }
}

bool DesktopModel::showIcons() const
{
    return m_showIcons;
}

void DesktopModel::setShowIcons(bool show)
{
    if (show != m_showIcons) {
        m_showIcons = show;
        Q_EMIT showIconsChanged();
        schedule();
    }
}

bool DesktopModel::showTrash() const
{
    return m_showTrash;
}

void DesktopModel::setShowTrash(bool show)
{
    if (show != m_showTrash) {
        m_showTrash = show;
        Q_EMIT showTrashChanged();
        schedule();
    }
}

bool DesktopModel::showHome() const
{
    return m_showHome;
}

void DesktopModel::setShowHome(bool show)
{
    if (show != m_showHome) {
        m_showHome = show;
        Q_EMIT showHomeChanged();
        schedule();
    }
}

bool DesktopModel::showDrives() const
{
    return m_showDrives;
}

void DesktopModel::setShowDrives(bool show)
{
    if (show != m_showDrives) {
        m_showDrives = show;
        Q_EMIT showDrivesChanged();
        schedule();
    }
}

QString DesktopModel::sortBy() const
{
    return m_sortBy;
}

void DesktopModel::setSortBy(const QString &key)
{
    // The order alone moves nothing: new files take free cells in it, and
    // arrange() puts every icon in it.
    if (key != m_sortBy) {
        m_sortBy = key;
        Q_EMIT sortByChanged();
        schedule();
    }
}

bool DesktopModel::trashEmpty() const
{
    return m_trashEmpty;
}

QUrl DesktopModel::desktopUrl() const
{
    return QUrl::fromLocalFile(desktopDir());
}

void DesktopModel::refresh()
{
    schedule();
}

void DesktopModel::schedule()
{
    m_reloadTimer.start();
}

bool DesktopModel::ready() const
{
    return m_listed && m_rows > 0 && m_columns > 0 && !m_screenName.isEmpty();
}

void DesktopModel::updateTrash()
{
    // The Trash folder can be removed and made again (a fresh account, a
    // Trash emptied by another program): a watch on a folder that went away
    // never fires again, so it is put back before anything reads it. The
    // same for the status file, which is replaced when it is written.
    QDir().mkpath(trashFilesDir());
    if (!m_trashWatcher.directories().contains(trashFilesDir())) {
        m_trashWatcher.addPath(trashFilesDir());
    }
    if (QFileInfo::exists(trashStatusFile()) && !m_trashWatcher.files().contains(trashStatusFile())) {
        m_trashWatcher.addPath(trashStatusFile());
    }
    bool empty = QDir(trashFilesDir()).isEmpty(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System);
    if (empty) {
        const KConfig status(trashStatusFile(), KConfig::SimpleConfig);
        empty = status.group(u"Status"_s).readEntry("Empty", true);
    }
    if (empty != m_trashEmpty) {
        m_trashEmpty = empty;
        Q_EMIT trashEmptyChanged();
    }
}

void DesktopModel::watchDevice(const QString &udi)
{
    if (m_devices.contains(udi)) {
        return;
    }
    Solid::Device device(udi);
    auto *access = device.as<Solid::StorageAccess>();
    if (!access) {
        return;
    }
    connect(access, &Solid::StorageAccess::accessibilityChanged, this, &DesktopModel::schedule);
    m_devices.insert(udi, device);
}

// Disks and USB drives the user put in: what is in use under /media,
// /run/media or /mnt, never a system: not this computer's own disk (a second
// use of it, its Btrfs top level, shows as "root") and not another operating
// system's (SystemVolume).
QList<DesktopModel::Entry> DesktopModel::drives()
{
    QList<Entry> list;
    const QString ownDevice = QString::fromUtf8(QStorageInfo::root().device());
    const auto devices = Solid::Device::listFromType(Solid::DeviceInterface::StorageAccess);
    for (const Solid::Device &device : devices) {
        watchDevice(device.udi());
        const auto *access = device.as<Solid::StorageAccess>();
        if (!access || !access->isAccessible()) {
            continue;
        }
        const QString path = access->filePath();
        if (!path.startsWith(u"/media/"_s) && !path.startsWith(u"/run/media/"_s) && !path.startsWith(u"/mnt/"_s)) {
            continue;
        }
        const auto *volume = device.as<Solid::StorageVolume>();
        if ((volume && volume->isIgnored()) || SystemVolume::isSystem(path, ownDevice)) {
            continue;
        }
        Entry entry;
        // By the volume's own number where it has one, so the drive keeps
        // its place when it is plugged in again.
        entry.item.id = u"disk:"_s + (volume && !volume->uuid().isEmpty() ? volume->uuid() : device.udi());
        entry.item.name = volume && !volume->label().isEmpty() ? volume->label() : device.description();
        if (entry.item.name.isEmpty()) {
            entry.item.name = QFileInfo(path).fileName();
        }
        entry.item.kind = u"disk"_s;
        entry.fileName = entry.item.name;
        entry.iconName = device.icon().isEmpty() ? u"drive-harddisk"_s : device.icon();
        entry.url = QUrl::fromLocalFile(path);
        list.append(entry);
    }
    return list;
}

// The files of the Desktop folder, as KIO lists them. A link to an installed
// application shows the application's name and picture. Any other desktop
// entry shows its own name only when KDE trusts it to run without asking;
// otherwise it is shown as the file it is.
QList<DesktopModel::Entry> DesktopModel::files() const
{
    QList<Entry> list;
    const QStringList applicationDirs = QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation);
    const QMimeDatabase mimes;
    const int count = m_files->rowCount();
    for (int row = 0; row < count; ++row) {
        const KFileItem file = m_files->itemForIndex(m_files->index(row, 0));
        if (file.isNull()) {
            continue;
        }
        Entry entry;
        entry.fileName = file.name();
        entry.url = file.url();
        entry.item.id = u"file:"_s + entry.fileName;
        entry.item.name = file.text();
        entry.item.kind = file.isDir() ? u"folder"_s : u"file"_s;
        entry.item.size = qint64(file.size());
        entry.item.modified = file.time(KFileItem::ModificationTime);
        const QString path = file.localPath();
        if (!file.isDir() && entry.fileName.endsWith(u".desktop"_s)) {
            const QString application = DesktopLayout::installedApplication(path, applicationDirs);
            if (!application.isEmpty()) {
                const KDesktopFile desktop(application);
                entry.item.kind = u"app"_s;
                entry.applicationId = DesktopLayout::desktopFileId(application, applicationDirs);
                // The name the Start menu shows ("Terminal").
                entry.item.name = AppsModel::appName(entry.applicationId, desktop.readName());
                entry.iconName = desktop.readIcon();
                entry.applicationPath = application;
            } else if (QFileInfo(path).isFile()) {
                const KDesktopFile desktop(path);
                if (desktop.desktopGroup().readEntry("Hidden", false)) {
                    continue;
                }
                // An untrusted desktop entry keeps its file name: under the
                // name written in it, it could pass for any other file.
                const bool trusted = KDesktopFile::isAuthorizedDesktopFile(path) && !desktop.readName().isEmpty();
                entry.item.name = trusted ? desktop.readName() : entry.fileName;
            }
        }
        if (entry.item.name.isEmpty()) {
            entry.item.name = entry.fileName;
        }
        if (entry.iconName.isEmpty()) {
            entry.iconName = file.iconName();
        }
        if (entry.iconName.isEmpty()) {
            entry.iconName = u"unknown"_s;
        }
        entry.item.typeName = mimes.mimeTypeForName(file.mimetype()).comment();
        list.append(entry);
    }
    return list;
}

QList<DesktopModel::Entry> DesktopModel::collect()
{
    QList<Entry> entries;
    if (m_showHome) {
        Entry home;
        home.item.id = u"home"_s;
        home.item.name = i18nc("@label the user's home folder on the desktop", "Home");
        home.item.kind = u"home"_s;
        home.fileName = home.item.name;
        home.iconName = u"user-home"_s;
        home.url = QUrl::fromLocalFile(QDir::homePath());
        entries.append(home);
    }
    if (m_showDrives) {
        entries.append(drives());
    }
    entries.append(files());
    if (m_showTrash) {
        Entry trash;
        trash.item.id = u"trash"_s;
        trash.item.name = i18nc("@label on the desktop", "Trash");
        trash.item.kind = u"trash"_s;
        trash.fileName = trash.item.name;
        trash.iconName = m_trashEmpty ? u"user-trash"_s : u"user-trash-full"_s;
        trash.url = QUrl(u"trash:/"_s);
        entries.append(trash);
    }
    return entries;
}

QHash<QString, QPoint> DesktopModel::savedPlaces()
{
    KConfigGroup places = m_places->group(u"Places"_s);
    KConfigGroup screen = places.group(m_screenName);
    // Places saved before they were kept for each screen go to the first
    // screen that asks for them.
    const QStringList old = places.keyList();
    if (!screen.exists() && !old.isEmpty()) {
        for (const QString &id : old) {
            screen.writeEntry(id, places.readEntry(id, QString()));
            places.deleteEntry(id);
        }
        m_places->sync();
    }
    QHash<QString, QPoint> saved;
    const QStringList ids = screen.keyList();
    for (const QString &id : ids) {
        const QStringList parts = screen.readEntry(id, QString()).split(u',');
        if (parts.size() == 2) {
            saved.insert(id, QPoint(parts.at(0).toInt(), parts.at(1).toInt()));
        }
    }
    return saved;
}

void DesktopModel::savePlaces(const QHash<QString, QPoint> &places)
{
    if (places.isEmpty()) {
        return;
    }
    KConfigGroup screen = m_places->group(u"Places"_s).group(m_screenName);
    for (auto it = places.cbegin(); it != places.cend(); ++it) {
        screen.writeEntry(it.key(), cellText(it.value()));
    }
    m_places->sync();
}

void DesktopModel::reload()
{
    updateTrash();
    QList<Entry> fresh;
    if (ready() && m_showIcons) {
        fresh = collect();
    }

    QSet<QString> present;
    QList<DesktopLayout::Item> items;
    for (const Entry &entry : std::as_const(fresh)) {
        present.insert(entry.item.id);
        items.append(entry.item);
    }

    QList<QPair<QString, QString>> renamed;
    QHash<QString, QPoint> cells;
    if (!fresh.isEmpty()) {
        QHash<QString, QPoint> saved = savedPlaces();
        QHash<QString, QPoint> changed;
        for (auto it = m_renames.begin(); it != m_renames.end();) {
            const QString to = it.key();
            const QString from = it.value();
            if (!present.contains(to) || present.contains(from)) {
                ++it;
                continue;
            }
            if (saved.contains(from)) {
                saved.insert(to, saved.take(from));
                changed.insert(to, saved.value(to));
                m_places->group(u"Places"_s).group(m_screenName).deleteEntry(from);
            }
            renamed.append({from, to});
            it = m_renames.erase(it);
        }
        const QStringList ordered = DesktopLayout::sorted(items, m_sortBy, [] {
            QCollator collator;
            collator.setNumericMode(true);
            collator.setCaseSensitivity(Qt::CaseInsensitive);
            return collator;
        }());
        QHash<QString, QPoint> fixed = DesktopLayout::fixedCells(items, ordered, m_rows);
        // Trash starts in its familiar bottom cell. Once the user moves it,
        // its saved position follows the same grid rules as other icons.
        for (const Entry &entry : std::as_const(fresh)) {
            if (entry.item.kind == u"trash"_s && saved.contains(entry.item.id)) {
                fixed.remove(entry.item.id);
            }
        }
        for (const Entry &entry : std::as_const(fresh)) {
            if (!isFileOfTheDesktop(entry.item.kind) || !m_expected.contains(entry.fileName)) {
                continue;
            }
            const QPoint wanted = m_expected.take(entry.fileName);
            QSet<quint64> taken;
            for (const QPoint &cell : fixed) {
                taken.insert(DesktopLayout::cellKey(cell));
            }
            for (const QString &id : std::as_const(present)) {
                if (id != entry.item.id && !fixed.contains(id) && saved.contains(id)) {
                    taken.insert(DesktopLayout::cellKey(saved.value(id)));
                }
            }
            const QPoint cell = DesktopLayout::nearestFree(wanted, taken, m_columns, m_rows);
            saved.insert(entry.item.id, cell);
            changed.insert(entry.item.id, cell);
        }
        QStringList toSave;
        cells = DesktopLayout::place(ordered, saved, m_columns, m_rows, &toSave, fixed);
        for (const QString &id : std::as_const(toSave)) {
            if (!fixed.contains(id)) {
                changed.insert(id, cells.value(id));
            }
        }
        savePlaces(changed);
    }
    for (Entry &entry : fresh) {
        entry.cell = cells.value(entry.item.id);
    }

    apply(fresh);
    for (const auto &pair : std::as_const(renamed)) {
        Q_EMIT idChanged(pair.first, pair.second);
    }
    Q_EMIT entriesChanged();
}

// Brings the rows to the new list without a reset.
void DesktopModel::apply(const QList<Entry> &fresh)
{
    QSet<QString> ids;
    for (const Entry &entry : fresh) {
        ids.insert(entry.item.id);
    }
    for (int row = int(m_entries.size()) - 1; row >= 0; --row) {
        if (!ids.contains(m_entries.at(row).item.id)) {
            beginRemoveRows({}, row, row);
            m_entries.removeAt(row);
            endRemoveRows();
        }
    }
    for (const Entry &entry : fresh) {
        const int row = rowOf(entry.item.id);
        if (row < 0) {
            const int end = int(m_entries.size());
            beginInsertRows({}, end, end);
            m_entries.append(entry);
            endInsertRows();
            continue;
        }
        const Entry &old = m_entries.at(row);
        const bool differs = old.item.name != entry.item.name || old.item.kind != entry.item.kind || old.fileName != entry.fileName
            || old.iconName != entry.iconName || old.url != entry.url || old.applicationPath != entry.applicationPath || old.cell != entry.cell;
        m_entries[row] = entry;
        if (differs) {
            Q_EMIT dataChanged(index(row), index(row));
        }
    }
}

int DesktopModel::rowOf(const QString &id) const
{
    for (int row = 0; row < m_entries.size(); ++row) {
        if (m_entries.at(row).item.id == id) {
            return row;
        }
    }
    return -1;
}

QHash<QString, QPoint> DesktopModel::cells() const
{
    QHash<QString, QPoint> result;
    for (const Entry &entry : m_entries) {
        result.insert(entry.item.id, entry.cell);
    }
    return result;
}

void DesktopModel::arrange()
{
    if (m_screenName.isEmpty()) {
        return;
    }
    KConfigGroup places = m_places->group(u"Places"_s);
    const QStringList old = places.keyList();
    for (const QString &id : old) {
        places.deleteEntry(id);
    }
    places.group(m_screenName).deleteGroup();
    m_places->sync();
    m_expected.clear();
    m_reloadTimer.stop();
    reload();
}

void DesktopModel::open(const QStringList &ids)
{
    for (const QString &id : ids) {
        const int row = rowOf(id);
        if (row < 0) {
            continue;
        }
        const Entry entry = m_entries.at(row);
        const QString name = entry.item.name;
        const QString title = i18nc("@title:window of a notification, %1 is the name of an icon", "“%1” could not be opened", name);
        const QString path = entry.url.isLocalFile() ? entry.url.toLocalFile() : QString();
        if (!path.isEmpty() && !QFileInfo::exists(path)) {
            Q_EMIT failed(title,
                          i18nc("@info a link whose target is gone",
                                "What it leads to is no longer there. Move this icon to the Trash, or put the original back."));
            continue;
        }
        if (entry.item.kind == u"app"_s) {
            Q_EMIT launchRequested(entry.applicationId, entry.applicationPath);
            continue;
        }
        const bool folder = entry.item.kind != u"file"_s;
        auto *job = folder ? new KIO::OpenUrlJob(entry.url, u"inode/directory"_s) : new KIO::OpenUrlJob(entry.url);
        // A desktop entry that is not an installed application keeps KIO's
        // own behaviour: it asks before running one it does not trust, which
        // needs KIO's delegate. Errors are told below, in plain words.
        job->setRunExecutables(!folder && entry.fileName.endsWith(u".desktop"_s));
        job->setUiDelegate(KIO::createDefaultJobUiDelegate(KJobUiDelegate::Flags(), nullptr));
        connect(job, &KJob::result, this, [this, title](KJob *job) {
            if (job->error() && job->error() != KJob::KilledJobError) {
                Q_EMIT failed(title, job->errorString());
            }
        });
        job->start();
    }
}

void DesktopModel::move(const QString &anchor, const QStringList &ids, int column, int cellRow)
{
    QSet<QString> fixed;
    for (const Entry &entry : std::as_const(m_entries)) {
        if (DesktopLayout::isSystemPlace(entry.item.kind) && entry.item.kind != u"trash"_s) {
            fixed.insert(entry.item.id);
        }
    }
    const QHash<QString, QPoint> changes = DesktopLayout::moved(cells(), ids, anchor, QPoint(column, cellRow), m_columns, m_rows, fixed);
    if (changes.isEmpty()) {
        return;
    }
    savePlaces(changes);
    for (auto it = changes.cbegin(); it != changes.cend(); ++it) {
        const int row = rowOf(it.key());
        if (row >= 0) {
            m_entries[row].cell = it.value();
            Q_EMIT dataChanged(index(row), index(row), {ColumnRole, RowRole});
        }
    }
}

void DesktopModel::expectFiles(const QStringList &urls, int column, int cellRow)
{
    for (const QString &url : urls) {
        const QString name = QUrl(url).adjusted(QUrl::StripTrailingSlash).fileName();
        // An icon already here stays where it is.
        if (!name.isEmpty() && rowOf(u"file:"_s + name) < 0) {
            m_expected.insert(name, QPoint(column, cellRow));
            m_expiryTimer.start();
        }
    }
}

void DesktopModel::expectRename(const QUrl &from, const QUrl &to)
{
    const QString oldId = u"file:"_s + from.fileName();
    const QString newId = u"file:"_s + to.fileName();
    if (oldId != newId && from.adjusted(QUrl::RemoveFilename) == to.adjusted(QUrl::RemoveFilename)) {
        m_renames.insert(newId, oldId);
        m_expiryTimer.start();
    }
}

QVariantMap DesktopModel::entry(const QString &id) const
{
    const int row = rowOf(id);
    if (row < 0) {
        return {};
    }
    const Entry &entry = m_entries.at(row);
    const bool isFile = isFileOfTheDesktop(entry.item.kind);
    return {
        {u"entryId"_s, entry.item.id},
        {u"name"_s, entry.item.name},
        {u"fileName"_s, entry.fileName},
        {u"iconName"_s, entry.iconName},
        {u"kind"_s, entry.item.kind},
        {u"column"_s, entry.cell.x()},
        {u"cellRow"_s, entry.cell.y()},
        {u"url"_s, entry.url},
        {u"applicationPath"_s, entry.applicationPath},
        {u"isFile"_s, isFile},
        // An icon that shows another name than its file's (an application's)
        // would look the same after a new file name.
        {u"canRename"_s, isFile && entry.item.name == entry.fileName},
    };
}

QStringList DesktopModel::orderedIds() const
{
    return DesktopLayout::visualOrder(cells());
}

QStringList DesktopModel::idsBetween(const QString &from, const QString &to) const
{
    const QStringList order = orderedIds();
    qsizetype first = order.indexOf(from);
    qsizetype last = order.indexOf(to);
    if (last < 0) {
        return {};
    }
    if (first < 0) {
        first = last;
    }
    if (first > last) {
        std::swap(first, last);
    }
    return order.mid(first, last - first + 1);
}

QString DesktopModel::neighbourOf(const QString &id, int key) const
{
    DesktopLayout::Direction direction;
    switch (key) {
    case Qt::Key_Left:
        direction = DesktopLayout::Direction::Left;
        break;
    case Qt::Key_Right:
        direction = DesktopLayout::Direction::Right;
        break;
    case Qt::Key_Up:
        direction = DesktopLayout::Direction::Up;
        break;
    case Qt::Key_Down:
        direction = DesktopLayout::Direction::Down;
        break;
    default:
        return {};
    }
    return DesktopLayout::neighbour(cells(), id, direction);
}

QString DesktopModel::idStartingWith(const QString &text, const QString &current) const
{
    const QStringList order = orderedIds();
    if (order.isEmpty() || text.isEmpty()) {
        return {};
    }
    qsizetype start = order.indexOf(current);
    if (text.size() == 1) {
        ++start;
    }
    start = std::max<qsizetype>(0, start);
    for (qsizetype i = 0; i < order.size(); ++i) {
        const QString &id = order.at((start + i) % order.size());
        const int row = rowOf(id);
        if (row >= 0 && m_entries.at(row).item.name.startsWith(text, Qt::CaseInsensitive)) {
            return id;
        }
    }
    return {};
}

QString DesktopModel::idForUrl(const QUrl &url) const
{
    const QUrl wanted = url.adjusted(QUrl::StripTrailingSlash);
    for (const Entry &entry : m_entries) {
        if (isFileOfTheDesktop(entry.item.kind) && entry.url.adjusted(QUrl::StripTrailingSlash) == wanted) {
            return entry.item.id;
        }
    }
    return {};
}

QStringList DesktopModel::fileUrls(const QStringList &ids) const
{
    QStringList urls;
    for (const QString &id : ids) {
        const int row = rowOf(id);
        if (row >= 0 && isFileOfTheDesktop(m_entries.at(row).item.kind)) {
            urls.append(m_entries.at(row).url.toString());
        }
    }
    return urls;
}

int DesktopModel::renameSelectionLength(const QString &id) const
{
    const int row = rowOf(id);
    if (row < 0) {
        return 0;
    }
    return DesktopLayout::renameSelectionLength(m_entries.at(row).fileName, m_entries.at(row).item.kind == u"folder"_s);
}
