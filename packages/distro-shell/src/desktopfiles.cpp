/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "desktopfiles.h"

#include "systemsounds.h"

#include <KIO/ApplicationLauncherJob>
#include <KIO/CopyJob>
#include <KIO/DeleteJob>
#include <KIO/EmptyTrashJob>
#include <KIO/Global>
#include <KIO/Job>
#include <KLocalizedString>
#include <KService>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDir>
#include <QDrag>
#include <QFile>
#include <QFileInfo>
#include <QIcon>
#include <QMimeData>
#include <QMimeDatabase>
#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QTimer>
#include <QVariantMap>

#include <algorithm>
#include <memory>

using namespace Qt::StringLiterals;

namespace
{
// The Trash of the user's home, where the files of this computer's home
// folder go (the freedesktop.org trash specification). A file on another
// disk goes to that disk's own Trash: it is moved all the same, but taking
// it back is offered only for the home one, because only there do we know
// where it came from.
QString homeTrashInfoDir()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/Trash/info"_s;
}

// Every item of the home Trash: its name in the Trash and the file it was.
QHash<QString, QUrl> trashEntries()
{
    QHash<QString, QUrl> entries;
    const QDir info(homeTrashInfoDir());
    const auto files = info.entryInfoList({u"*.trashinfo"_s}, QDir::Files);
    for (const QFileInfo &file : files) {
        QFile handle(file.absoluteFilePath());
        if (!handle.open(QIODevice::ReadOnly | QIODevice::Text)) {
            continue;
        }
        const QStringList lines = QString::fromUtf8(handle.readAll()).split(u'\n');
        for (const QString &line : lines) {
            if (!line.startsWith(u"Path="_s)) {
                continue;
            }
            const QString path = QUrl::fromPercentEncoding(line.mid(5).trimmed().toUtf8());
            entries.insert(file.completeBaseName(), QUrl::fromLocalFile(path));
            break;
        }
    }
    return entries;
}

// A path of this computer, given as a plain path or as a file URL (the
// drag of another window hands us URLs).
QString localPath(const QString &path)
{
    return path.startsWith(u"file:"_s) ? QUrl(path).toLocalFile() : path;
}

// A file or a link, also a link whose target is gone: it can still be moved
// to the Trash.
bool isThere(const QString &path)
{
    const QFileInfo file(path);
    return file.exists() || file.isSymLink();
}

QList<QUrl> localUrls(const QStringList &paths)
{
    QList<QUrl> urls;
    urls.reserve(paths.size());
    for (const QString &path : paths) {
        const QString local = localPath(path);
        // Without a trailing "/": the file's own name is what Undo works
        // with.
        if (!local.isEmpty() && isThere(local)) {
            urls.append(QUrl::fromLocalFile(QDir::cleanPath(local)));
        }
    }
    return urls;
}

// Whether every file is on the same disk as the folder: a drag within one
// disk moves, a drag onto another disk copies, as in Files. Two Btrfs
// subvolumes of one disk (the system and the home folder) are one disk.
bool sameDisk(const QStringList &paths, const QString &directory)
{
    const QStorageInfo target(localPath(directory));
    if (!target.isValid()) {
        return true;
    }
    for (const QString &path : paths) {
        const QStorageInfo source(QFileInfo(localPath(path)).absolutePath());
        if (source.isValid() && source.device() != target.device()) {
            return false;
        }
    }
    return true;
}

// The files an application opens, from its desktop entry: what it declares,
// or any file when its command line takes one (%f, %F, %u, %U).
bool serviceOpens(const KService::Ptr &service, const QStringList &paths)
{
    if (!service) {
        return false;
    }
    const QStringList declared = service->mimeTypes();
    if (declared.isEmpty()) {
        const QString command = service->exec();
        return command.contains(u"%f"_s) || command.contains(u"%F"_s) || command.contains(u"%u"_s) || command.contains(u"%U"_s);
    }
    const QMimeDatabase mimes;
    for (const QString &path : paths) {
        const QMimeType type = mimes.mimeTypeForFile(localPath(path), QMimeDatabase::MatchExtension);
        const bool opens = std::any_of(declared.cbegin(), declared.cend(), [&type](const QString &name) {
            return type.inherits(name);
        });
        if (!opens) {
            return false;
        }
    }
    return true;
}

KService::Ptr serviceFor(const QString &entryUrl)
{
    const QString path = localPath(entryUrl);
    const KService::Ptr service = KService::serviceByDesktopPath(path);
    return service ? service : KService::serviceByStorageId(path);
}

// Whether a folder is one of the files, or inside one of them.
bool isWithin(const QString &directory, const QStringList &paths)
{
    const QString folder = QDir::cleanPath(localPath(directory));
    return std::any_of(paths.cbegin(), paths.cend(), [&folder](const QString &path) {
        const QString file = QDir::cleanPath(localPath(path));
        return folder == file || folder.startsWith(file + u'/');
    });
}

bool allIn(const QString &directory, const QStringList &paths)
{
    const QString folder = QDir::cleanPath(localPath(directory));
    return std::all_of(paths.cbegin(), paths.cend(), [&folder](const QString &path) {
        return QFileInfo(QDir::cleanPath(localPath(path))).path() == folder;
    });
}

// The address a file has once it is in a folder. Built from the paths, never
// by reading the name as an address: "#", "?" or ":" are part of a name.
QUrl inFolder(const QUrl &folder, const QUrl &file)
{
    return QUrl::fromLocalFile(QDir(folder.toLocalFile()).filePath(QFileInfo(file.toLocalFile()).fileName()));
}

// With KIO's delegate a name that is already taken becomes a question, and
// after "Skip" or "Overwrite" Undo would take away a file this job did not
// make. Without it the job stops with an error, told in plain words.
KIO::CopyJob *withoutQuestions(KIO::CopyJob *job)
{
    job->setUiDelegate(nullptr);
    return job;
}

// The marker of a drag of desktop icons; a system place has no file to give.
const QString dragType = u"application/x-@DISTRO_ID@-desktop-icons"_s;
}

DesktopFiles::DesktopFiles(QObject *parent)
    : QObject(parent)
{
    // The Undo button of a notification comes back as an action on the
    // notification server, which is our own process.
    QDBusConnection::sessionBus().connect(u"org.freedesktop.Notifications"_s,
                                          u"/org/freedesktop/Notifications"_s,
                                          u"org.freedesktop.Notifications"_s,
                                          u"ActionInvoked"_s,
                                          this,
                                          SLOT(onActionInvoked(uint,QString)));
}

void DesktopFiles::onActionInvoked(uint id, const QString &action)
{
    if (id != 0 && id == m_notification && action == u"undo"_s) {
        undo();
    }
}

bool DesktopFiles::canUndo() const
{
    return m_undo.kind != Undo::None && !m_undo.items.isEmpty();
}

QString DesktopFiles::undoText() const
{
    switch (m_undo.kind) {
    case Undo::Trash:
        return i18nc("@action:inmenu takes a file out of the Trash again", "Undo Move to Trash");
    case Undo::Move:
        return i18nc("@action:inmenu puts a file back where it was", "Undo Move");
    case Undo::Copy:
        return i18nc("@action:inmenu takes away a file that was copied", "Undo Copy");
    case Undo::Link:
        return i18nc("@action:inmenu takes away a link that was made to a file", "Undo Make Link");
    case Undo::Rename:
        return i18nc("@action:inmenu gives a file its old name again", "Undo Rename");
    case Undo::None:
        break;
    }
    return {};
}

QString DesktopFiles::dropAction(const QString &kind, const QString &entryUrl, const QStringList &paths, int modifiers) const
{
    if (paths.isEmpty()) {
        return {};
    }
    if (kind == u"trash"_s) {
        return u"trash"_s;
    }
    // "desktop" is the empty space of the desktop, which is its folder.
    if (kind == u"folder"_s || kind == u"disk"_s || kind == u"home"_s || kind == u"desktop"_s) {
        // The keys of Files (Qt's own choice of action, which KIO follows):
        // Ctrl and Shift together or Alt make a link, Ctrl copies, Shift
        // moves. Without a key a file moves within its disk and is copied
        // onto another one.
        const bool control = modifiers & Qt::ControlModifier;
        const bool shift = modifiers & Qt::ShiftModifier;
        if ((control && shift) || (modifiers & Qt::AltModifier)) {
            return u"link"_s;
        }
        if (control) {
            return u"copy"_s;
        }
        // A folder cannot go into itself, and what is already in a folder
        // has nowhere to move to.
        if (isWithin(entryUrl, paths) || allIn(entryUrl, paths)) {
            return {};
        }
        if (shift) {
            return u"move"_s;
        }
        return sameDisk(paths, entryUrl) ? u"move"_s : u"copy"_s;
    }
    if (kind == u"app"_s && serviceOpens(serviceFor(entryUrl), paths)) {
        return u"open"_s;
    }
    return {};
}

QString DesktopFiles::dropLabel(const QString &kind, const QString &name, const QString &entryUrl, const QStringList &paths, int modifiers) const
{
    const QString action = dropAction(kind, entryUrl, paths, modifiers);
    if (action == u"trash"_s) {
        return paths.size() == 1 ? i18nc("@info while a file is held over the Trash", "Move to Trash")
                                 : i18ncp("@info while files are held over the Trash", "Move %1 item to Trash", "Move %1 items to Trash", paths.size());
    }
    if (action == u"copy"_s) {
        return paths.size() == 1 ? i18nc("@info while a file is held over a folder", "Copy into %1", name)
                                 : i18ncp("@info while files are held over a folder", "Copy %1 item into %2", "Copy %1 items into %2", paths.size(), name);
    }
    if (action == u"move"_s) {
        return paths.size() == 1 ? i18nc("@info while a file is held over a folder", "Move into %1", name)
                                 : i18ncp("@info while files are held over a folder", "Move %1 item into %2", "Move %1 items into %2", paths.size(), name);
    }
    if (action == u"link"_s) {
        return paths.size() == 1 ? i18nc("@info while a file is held over a folder", "Make a link in %1", name)
                                 : i18ncp("@info while files are held over a folder", "Make %1 link in %2", "Make %1 links in %2", paths.size(), name);
    }
    if (action == u"open"_s) {
        return i18nc("@info while files are held over an application", "Open with %1", name);
    }
    return {};
}

void DesktopFiles::trash(const QStringList &paths)
{
    const QList<QUrl> urls = localUrls(paths);
    if (urls.isEmpty()) {
        return;
    }
    // What the Trash holds before the files go in: the new entries after
    // the move are these files, and where each came from is what takes it
    // back.
    const QHash<QString, QUrl> before = trashEntries();
    auto *job = KIO::trash(urls, KIO::HideProgressInfo);
    connect(job, &KJob::result, this, [this, urls, before](KJob *job) {
        if (job->error()) {
            sayFailed(i18nc("@info the files could not be moved to the Trash, %1 is what went wrong",
                            "The file could not be moved to the Trash. %1",
                            whatWentWrong(job)));
            return;
        }
        Undo undo;
        undo.kind = Undo::Trash;
        const QHash<QString, QUrl> after = trashEntries();
        const QDir trashInfo(homeTrashInfoDir());
        for (auto it = after.cbegin(); it != after.cend(); ++it) {
            if (!before.contains(it.key()) && urls.contains(it.value())) {
                // The file now sits in files/<name> beside info/<name>.trashinfo:
                // a plain path, so the way back is a move and not a URL the
                // trash service has to understand (it refused "trash:/name").
                const QString name = it.key();
                const QString trashed = trashInfo.absoluteFilePath(u"../files/"_s + name);
                undo.items.append({QUrl::fromLocalFile(trashed), it.value()});
            }
        }
        recorded(undo);
        Q_EMIT changed();
        qWarning() << "desktop:" << urls.size() << "moved to the Trash, undo" << (canUndo() ? "offered" : "not offered");
        notify(i18nc("@title:window of the notification after a drop on the Trash", "Moved to Trash"),
               i18ncp("@info after a drop on the Trash", "One item", "%1 items", urls.size()),
               canUndo());
    });
}

void DesktopFiles::transfer(const QStringList &paths, const QString &directory, bool copy)
{
    const QList<QUrl> urls = localUrls(paths);
    const QUrl target = QUrl::fromLocalFile(localPath(directory));
    if (urls.isEmpty() || !QFileInfo(target.toLocalFile()).isDir()) {
        return;
    }
    auto *job = withoutQuestions(copy ? KIO::copy(urls, target, KIO::HideProgressInfo) : KIO::move(urls, target, KIO::HideProgressInfo));
    connect(job, &KJob::result, this, [this, urls, target, copy](KJob *job) {
        if (job->error()) {
            sayFailed(copy ? i18nc("@info the files could not be copied, %1 is what went wrong", "The file could not be copied. %1", whatWentWrong(job))
                           : i18nc("@info the files could not be moved, %1 is what went wrong", "The file could not be moved. %1", whatWentWrong(job)));
            return;
        }
        Undo undo;
        undo.kind = copy ? Undo::Copy : Undo::Move;
        for (const QUrl &url : urls) {
            undo.items.append({inFolder(target, url), url});
        }
        recorded(undo);
        Q_EMIT changed();
    });
}

void DesktopFiles::link(const QStringList &paths, const QString &directory)
{
    const QList<QUrl> urls = localUrls(paths);
    const QUrl target = QUrl::fromLocalFile(localPath(directory));
    if (urls.isEmpty() || !QFileInfo(target.toLocalFile()).isDir()) {
        return;
    }
    auto *job = withoutQuestions(KIO::link(urls, target, KIO::HideProgressInfo));
    connect(job, &KJob::result, this, [this, urls, target](KJob *job) {
        if (job->error()) {
            sayFailed(i18nc("@info the links could not be made, %1 is what went wrong", "The link could not be made. %1", whatWentWrong(job)));
            return;
        }
        Undo undo;
        undo.kind = Undo::Link;
        for (const QUrl &url : urls) {
            undo.items.append({inFolder(target, url), url});
        }
        recorded(undo);
        Q_EMIT changed();
    });
}

void DesktopFiles::carry(const QString &action, const QStringList &paths, const QString &directory)
{
    if (action == u"link"_s) {
        link(paths, directory);
    } else if (action == u"copy"_s || action == u"move"_s) {
        transfer(paths, directory, action == u"copy"_s);
    }
}

QStringList DesktopFiles::draggedIds() const
{
    return m_draggedIds;
}

QStringList DesktopFiles::draggedPaths() const
{
    return m_dragged;
}

bool DesktopFiles::startDrag(QQuickItem *source,
                             const QStringList &ids,
                             const QStringList &paths,
                             const QString &iconName,
                             const QPointF &hotSpot,
                             int iconSize)
{
    if (!source || ids.isEmpty() || !m_draggedIds.isEmpty()) {
        return false;
    }
    const QList<QUrl> urls = localUrls(paths);
    QStringList dragged;
    for (const QUrl &url : urls) {
        dragged.append(url.toString());
    }
    m_draggedIds = ids;
    m_dragged = dragged;
    Q_EMIT draggedChanged();
    // After the pointer handler that asked for it has finished: QDrag::exec
    // runs an event loop of its own until the drop.
    QPointer<QQuickItem> item(source);
    QTimer::singleShot(0, this, [this, item, ids, urls, iconName, hotSpot, iconSize]() {
        Qt::DropAction action = Qt::IgnoreAction;
        if (item && item->window()) {
            auto *mime = new QMimeData;
            if (!urls.isEmpty()) {
                mime->setUrls(urls);
            }
            mime->setData(dragType, ids.join(u'\n').toUtf8());
            auto *drag = new QDrag(item.data());
            drag->setMimeData(mime);
            const qreal ratio = item->window()->devicePixelRatio();
            const int size = std::max(1, iconSize);
            drag->setPixmap(QIcon::fromTheme(iconName, QIcon::fromTheme(u"unknown"_s)).pixmap(QSize(size, size), ratio));
            drag->setHotSpot(QPoint(qBound(0, int(hotSpot.x()), size), qBound(0, int(hotSpot.y()), size)));
            // Files and the other windows choose with their own keys (Ctrl
            // copies, Shift moves); the desktop's own drop places the icons.
            action = drag->exec(Qt::MoveAction | Qt::CopyAction | Qt::LinkAction, Qt::MoveAction);
            drag->deleteLater();
        }
        m_draggedIds.clear();
        m_dragged.clear();
        Q_EMIT draggedChanged();
        Q_EMIT dragFinished(int(action));
        if (action == Qt::MoveAction) {
            Q_EMIT changed();
        }
    });
    return true;
}

QString DesktopFiles::nameProblem(const QString &name)
{
    if (name.trimmed().isEmpty()) {
        return i18nc("@info a new name for a file that cannot be used", "A name cannot be empty. Type a name.");
    }
    if (name.contains(u'/')) {
        return i18nc("@info a new name for a file that cannot be used", "A name cannot contain “/”. Choose a name without it.");
    }
    if (name.startsWith(u'.')) {
        return i18nc("@info a new name for a file that cannot be used",
                     "A name that starts with a dot hides the item. Choose a name that does not start with a dot.");
    }
    return {};
}

bool DesktopFiles::rename(const QUrl &url, const QString &newName)
{
    if (!url.isLocalFile() || !isThere(url.toLocalFile())) {
        return false;
    }
    const QFileInfo file(url.toLocalFile());
    // An editor closed without a new name changes nothing.
    if (newName.isEmpty() || newName == file.fileName()) {
        return false;
    }
    const QString title = i18nc("@title:window of a notification, %1 is a file name", "“%1” was not renamed", file.fileName());
    const QString problem = nameProblem(newName);
    if (!problem.isEmpty()) {
        reportFailure(title, problem);
        return false;
    }
    const QString target = file.dir().filePath(newName);
    if (isThere(target)) {
        reportFailure(title, i18nc("@info %1 is a file name", "There is already an item called “%1” here. Choose another name.", newName));
        return false;
    }
    renameTo(url, QUrl::fromLocalFile(target), false);
    return true;
}

void DesktopFiles::renameTo(const QUrl &from, const QUrl &to, bool isUndo)
{
    Q_EMIT renaming(from, to);
    auto *job = withoutQuestions(KIO::moveAs(from, to, KIO::HideProgressInfo));
    connect(job, &KJob::result, this, [this, from, to, isUndo](KJob *job) {
        if (job->error()) {
            reportFailure(i18nc("@title:window of a notification, %1 is a file name", "“%1” was not renamed", from.fileName()),
                          whatWentWrong(job));
            return;
        }
        if (isUndo) {
            forget();
        } else {
            Undo undo;
            undo.kind = Undo::Rename;
            undo.items.append({to, from});
            recorded(undo);
        }
        Q_EMIT changed();
    });
}

void DesktopFiles::emptyTrash()
{
    auto *job = KIO::emptyTrash();
    connect(job, &KJob::result, this, [this](KJob *job) {
        if (job->error()) {
            reportFailure(i18nc("@title:window of a notification", "The Trash was not emptied"), whatWentWrong(job));
        } else {
            SystemSounds::play(u"trash-empty"_s);
            if (m_undo.kind == Undo::Trash) {
                // What could be taken back out is gone.
                forget();
            }
        }
        Q_EMIT changed();
    });
}

QString DesktopFiles::whatWentWrong(KJob *job)
{
    switch (job->error()) {
    case KIO::ERR_FILE_ALREADY_EXIST:
    case KIO::ERR_DIR_ALREADY_EXIST:
        return i18nc("@info why something could not be done with a file",
                     "There is already an item with this name there. Rename one of them and try again.");
    case KIO::ERR_ACCESS_DENIED:
    case KIO::ERR_WRITE_ACCESS_DENIED:
        return i18nc("@info why something could not be done with a file",
                     "You are not allowed to change this item or its folder. Check who may change it in its properties in Files.");
    case KIO::ERR_DISK_FULL:
        return i18nc("@info why something could not be done with a file", "The disk is full. Free some space and try again.");
    case KIO::ERR_DOES_NOT_EXIST:
        return i18nc("@info why something could not be done with a file",
                     "The item is no longer there. It may have been moved or deleted.");
    default:
        return job->errorString();
    }
}

void DesktopFiles::openWith(const QString &desktopEntry, const QStringList &paths)
{
    const KService::Ptr service = serviceFor(desktopEntry);
    const QList<QUrl> urls = localUrls(paths);
    if (!service || urls.isEmpty()) {
        return;
    }
    // The window that raises itself to the front is the application's, not
    // ours: the job hands it an activation token (ADR-0640).
    auto *job = new KIO::ApplicationLauncherJob(service, this);
    job->setUrls(urls);
    connect(job, &KJob::result, this, [this](KJob *job) {
        if (job->error()) {
            sayFailed(i18nc("@info an application could not be started, %1 is what went wrong",
                            "The application could not be started. %1",
                            job->errorString()));
        }
    });
    job->start();
}

void DesktopFiles::undo()
{
    if (!canUndo()) {
        return;
    }
    const Undo undo = m_undo;

    switch (undo.kind) {
    case Undo::Trash: {
        // Each file goes back to the address it had (in the Trash its name
        // may differ), and its .trashinfo goes with it, so the Trash no
        // longer lists it.
        QList<QUrl> leaving;
        for (const auto &item : undo.items) {
            leaving.append(item.first);
        }
        // The jobs run together; the files left to come back are counted on
        // the heap, because the lambda outlives this call.
        auto remaining = std::make_shared<int>(int(undo.items.size()));
        for (const auto &item : undo.items) {
            auto *job = withoutQuestions(KIO::moveAs(item.first, item.second, KIO::HideProgressInfo));
            connect(job, &KJob::result, this, [this, remaining, leaving](KJob *job) {
                if (job->error()) {
                    qWarning() << "desktop: taking the files out of the Trash failed:" << job->errorString();
                    sayFailed(i18nc("@info the files could not be taken out of the Trash, %1 is what went wrong",
                                    "Nothing was taken back: %1",
                                    whatWentWrong(job)));
                    return;
                }
                if (--*remaining > 0) {
                    return;
                }
                for (const QUrl &file : leaving) {
                    const QString info = homeTrashInfoDir() + u"/"_s + QFileInfo(file.toLocalFile()).fileName() + u".trashinfo"_s;
                    QFile::remove(info);
                }
                forget();
                Q_EMIT changed();
                notify(i18nc("@title:window of the notification after Undo", "Taken back out of the Trash"), QString(), false);
            });
        }
        return;
    }
    case Undo::Move: {
        forget();
        // Back where each file came from, one folder at a time.
        QHash<QString, QList<QUrl>> byFolder;
        for (const auto &item : undo.items) {
            byFolder[QFileInfo(item.second.toLocalFile()).absolutePath()].append(item.first);
        }
        for (auto it = byFolder.cbegin(); it != byFolder.cend(); ++it) {
            auto *job = withoutQuestions(KIO::move(it.value(), QUrl::fromLocalFile(it.key()), KIO::HideProgressInfo));
            connect(job, &KJob::result, this, [this](KJob *job) {
                if (job->error()) {
                    sayFailed(i18nc("@info a move could not be taken back, %1 is what went wrong",
                                    "Nothing was taken back: %1",
                                    whatWentWrong(job)));
                }
            });
        }
        break;
    }
    case Undo::Copy:
    case Undo::Link: {
        // A link goes the way a copy does: what was made is deleted (a
        // link only, never the file it leads to).
        forget();
        QList<QUrl> made;
        for (const auto &item : undo.items) {
            made.append(item.first);
        }
        auto *job = KIO::del(made, KIO::HideProgressInfo);
        connect(job, &KJob::result, this, [this](KJob *job) {
            if (job->error()) {
                sayFailed(i18nc("@info a copy could not be taken back, %1 is what went wrong",
                                "Nothing was taken back: %1",
                                whatWentWrong(job)));
            }
        });
        break;
    }
    case Undo::Rename:
        // Forgotten once the old name is back.
        renameTo(undo.items.first().first, undo.items.first().second, true);
        break;
    case Undo::None:
        break;
    }
}

void DesktopFiles::recorded(const Undo &undo)
{
    m_undo = undo;
    Q_EMIT undoChanged();
}

void DesktopFiles::forget()
{
    m_undo = Undo();
    Q_EMIT undoChanged();
}

void DesktopFiles::notify(const QString &title, const QString &body, bool withUndo, const QString &iconName)
{
    // The notification server is our own process; it answers with the id
    // that the Undo button sends back.
    auto message = QDBusMessage::createMethodCall(u"org.freedesktop.Notifications"_s,
                                                  u"/org/freedesktop/Notifications"_s,
                                                  u"org.freedesktop.Notifications"_s,
                                                  u"Notify"_s);
    // A new notification, not a replacement: the id of the previous one may
    // belong to a notification that has already gone, and a server that is
    // asked to replace an id it does not know shows nothing at all (the
    // second drop of the session was silently lost that way).
    message.setArguments({
        i18nc("@title the application sending the notification", "Desktop"),
        uint(0),
        iconName.isEmpty() ? u"user-trash"_s : iconName,
        title,
        body,
        withUndo ? QStringList{u"undo"_s, i18nc("@action:button takes the files out of the Trash again", "Undo")} : QStringList{},
        QVariantMap{{u"desktop-entry"_s, u"@DISTRO_ID@-shell"_s}, {u"urgency"_s, QVariant::fromValue(uchar(0))}},
        int(-1),
    });
    auto watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        const QDBusPendingReply<uint> reply = *call;
        if (!reply.isError()) {
            m_notification = reply.value();
        }
        call->deleteLater();
    });
}

void DesktopFiles::sayFailed(const QString &message)
{
    reportFailure(i18nc("@title:window of a notification that says a drop did not work", "Nothing was changed"), message);
}

void DesktopFiles::reportFailure(const QString &title, const QString &message)
{
    Q_EMIT failed(message);
    notify(title, message, false, u"dialog-warning"_s);
}
