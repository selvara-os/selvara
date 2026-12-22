/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "desktopactions.h"
#include "clipboardowner.h"

#include <KFileUtils>
#include <KIO/ApplicationLauncherJob>
#include <KIO/CopyJob>
#include <KIO/OpenUrlJob>
#include <KLocalizedString>
#include <KService>
#include <KSystemClipboard>
#include <KTerminalLauncherJob>
#include <KUrlMimeData>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMimeData>
#include <QSet>
#include <QStandardPaths>
#include <QVariantMap>

#include <functional>
#include <memory>

using namespace Qt::StringLiterals;

namespace
{
// The mark ClipboardHistory puts on what the shell itself offers.
const QString ownOffer = u"application/x-@DISTRO_ID@-clipboard-owner"_s;

// The files on the clipboard, and whether they were cut. What the shell
// itself offers (an entry of the clipboard history) is read from its own
// copy: asked through the clipboard, this thread would wait for itself.
struct ClipboardFiles {
    QList<QUrl> urls;
    bool cut = false;
    bool present = false;
};

ClipboardFiles filesOnClipboard()
{
    ClipboardFiles files;
    if (ClipboardOwner::active() && !ClipboardOwner::data(ownOffer).isNull()) {
        const QList<QByteArray> lines = ClipboardOwner::data(u"text/uri-list"_s).split('\n');
        for (const QByteArray &line : lines) {
            const QByteArray text = line.trimmed();
            if (!text.isEmpty() && !text.startsWith('#')) {
                files.urls.append(QUrl::fromEncoded(text));
            }
        }
        files.present = !files.urls.isEmpty();
        return files;
    }
    const QMimeData *mime = KSystemClipboard::instance()->mimeData(QClipboard::Clipboard);
    if (!mime || !mime->hasUrls()) {
        return files;
    }
    files.present = true;
    // Set by Files when the files were cut.
    files.cut = mime->data(u"application/x-kde-cutselection"_s).startsWith('1');
    files.urls = KUrlMimeData::urlsFromMimeData(mime, KUrlMimeData::PreferLocalUrls);
    return files;
}

// Whether something has the path, also a link that leads nowhere.
bool taken(const QString &path)
{
    const QFileInfo info(path);
    return info.exists() || info.isSymLink();
}

// A path in the folder that nothing has, and that is not among those about
// to be used: the name as it is, or numbered the way Files numbers it.
QString freePath(const QDir &folder, const QString &name, const QSet<QString> &promised = {})
{
    QString candidate = name;
    while (taken(folder.filePath(candidate)) || promised.contains(folder.filePath(candidate))) {
        candidate = KFileUtils::makeSuggestedName(candidate);
    }
    return folder.filePath(candidate);
}

// Makes something new under a free name. make creates it only where there
// is nothing, so it never writes over. Returns the path, or nothing when it
// could not be made.
QString makeFree(const QDir &folder, const QString &name, const std::function<bool(const QString &)> &make)
{
    while (true) {
        const QString path = freePath(folder, name);
        if (make(path)) {
            return path;
        }
        // Something took the name in the meantime: the next one. Any other
        // reason will not go away.
        if (!taken(path)) {
            return {};
        }
    }
}
}

DesktopActions::DesktopActions(QObject *parent)
    : QObject(parent)
{
}

bool DesktopActions::clipboardHasFiles() const
{
    return filesOnClipboard().present;
}

void DesktopActions::paste()
{
    const ClipboardFiles files = filesOnClipboard();
    if (!files.present) {
        return;
    }
    const bool cut = files.cut;
    const QList<QUrl> urls = files.urls;
    const QString title = i18nc("@title:window of a notification that says pasting did not work", "Paste did not work");
    if (urls.isEmpty()) {
        sayFailed(title, i18nc("@info", "The copied files could not be read. Copy them again, then paste."));
        return;
    }
    const QString path = desktopFolder();
    if (path.isEmpty()) {
        return;
    }
    const QDir folder(path);
    // The names this paste is about to use, before the files are there.
    QSet<QString> promised;
    // One notification for one paste, however many files fail.
    const auto said = std::make_shared<bool>(false);
    for (const QUrl &url : urls) {
        const QUrl source = url.adjusted(QUrl::StripTrailingSlash);
        const QString name = source.fileName();
        if (name.isEmpty()) {
            sayFailed(title, i18nc("@info", "This cannot be pasted on the desktop. Copy the files inside it instead."));
            continue;
        }
        if (source.isLocalFile()) {
            const QString from = QDir::cleanPath(source.toLocalFile());
            // Cut from the desktop and pasted on it: it is where it is.
            if (cut && QFileInfo(from).absolutePath() == path) {
                continue;
            }
            if (path == from || path.startsWith(from + u'/')) {
                sayFailed(title, i18nc("@info %1 is a folder's name",
                                       "“%1” holds the Desktop folder, so it cannot be pasted into it. Choose another folder to copy.",
                                       name));
                continue;
            }
        }
        const QString target = freePath(folder, name, promised);
        promised.insert(target);
        const QUrl destination = QUrl::fromLocalFile(target);
        KIO::CopyJob *job = cut ? KIO::moveAs(source, destination, KIO::HideProgressInfo) : KIO::copyAs(source, destination, KIO::HideProgressInfo);
        // A name taken since it was chosen gets another one; without the
        // Overwrite flag nothing is ever written over.
        job->setAutoRename(true);
        // What arrives on the desktop itself, not what is inside it.
        const auto arrived = [this, path](const QUrl &to) {
            if (QFileInfo(to.adjusted(QUrl::StripTrailingSlash).toLocalFile()).absolutePath() == path) {
                Q_EMIT created(to);
            }
        };
        connect(job, &KIO::CopyJob::copyingDone, this, [arrived](KIO::Job *, const QUrl &, const QUrl &to) {
            arrived(to);
        });
        connect(job, &KIO::CopyJob::copyingLinkDone, this, [arrived](KIO::Job *, const QUrl &, const QString &, const QUrl &to) {
            arrived(to);
        });
        connect(job, &KJob::result, this, [this, said, title, name](KJob *job) {
            if (!job->error() || job->error() == KJob::KilledJobError || *said) {
                return;
            }
            *said = true;
            sayFailed(title,
                      i18nc("@info %1 is a file's name, %2 is what went wrong",
                            "“%1” could not be pasted on the desktop. Check that the original is still there and that the disk has free space. %2",
                            name,
                            job->errorString()));
        });
    }
}

void DesktopActions::newFolder()
{
    const QString path = desktopFolder();
    if (path.isEmpty()) {
        return;
    }
    const QString made = makeFree(QDir(path), i18nc("@item the name a new folder gets", "New Folder"), [](const QString &target) {
        return QDir().mkdir(target);
    });
    if (made.isEmpty()) {
        sayFailed(i18nc("@title:window of a notification that says nothing was made", "Nothing was created"),
                  i18nc("@info", "The folder could not be made. Check that the disk has free space and that you may change the Desktop folder."));
        return;
    }
    Q_EMIT created(QUrl::fromLocalFile(made));
}

void DesktopActions::newTextFile()
{
    const QString path = desktopFolder();
    if (path.isEmpty()) {
        return;
    }
    const QString name = i18nc("@item the name a new text file gets, without its ending", "New Text File") + u".txt"_s;
    const QString made = makeFree(QDir(path), name, [](const QString &target) {
        QFile file(target);
        // Only where there is nothing yet.
        return file.open(QIODevice::WriteOnly | QIODevice::NewOnly);
    });
    if (made.isEmpty()) {
        sayFailed(i18nc("@title:window of a notification that says nothing was made", "Nothing was created"),
                  i18nc("@info", "The text file could not be made. Check that the disk has free space and that you may change the Desktop folder."));
        return;
    }
    const QUrl url = QUrl::fromLocalFile(made);
    Q_EMIT created(url);
    openInTextEditor(url);
}

void DesktopActions::openInTextEditor(const QUrl &url)
{
    KJob *job = nullptr;
    // The Text Editor can be removed: then whatever opens text files.
    if (const KService::Ptr editor = KService::serviceByStorageId(u"@DISTRO_ID@-text-editor.desktop"_s)) {
        auto *launch = new KIO::ApplicationLauncherJob(editor, this);
        launch->setUrls({url});
        job = launch;
    } else {
        job = new KIO::OpenUrlJob(url, u"text/plain"_s, this);
    }
    connect(job, &KJob::result, this, [this](KJob *job) {
        if (job->error() && job->error() != KJob::KilledJobError) {
            sayFailed(i18nc("@title:window of a notification that says a new text file did not open", "The file did not open"),
                      i18nc("@info %1 is what went wrong",
                            "The new text file is on the desktop. Open it with another application from Files. %1",
                            job->errorString()));
        }
    });
    job->start();
}

void DesktopActions::openTerminalHere()
{
    const QString path = desktopFolder();
    if (path.isEmpty()) {
        return;
    }
    // The terminal chosen as the default one (kdeglobals).
    auto *job = new KTerminalLauncherJob(QString(), this);
    job->setWorkingDirectory(path);
    connect(job, &KJob::result, this, [this](KJob *job) {
        if (job->error() && job->error() != KJob::KilledJobError) {
            sayFailed(i18nc("@title:window of a notification that says the terminal did not start", "The terminal did not open"),
                      i18nc("@info %1 is what went wrong",
                            "Try again, or open the terminal from the list of applications. %1",
                            job->errorString()));
        }
    });
    job->start();
}

QString DesktopActions::desktopFolder()
{
    const QString path = QDir::cleanPath(QStandardPaths::writableLocation(QStandardPaths::DesktopLocation));
    if (!QDir().mkpath(path)) {
        sayFailed(i18nc("@title:window of a notification that says nothing was made", "Nothing was created"),
                  i18nc("@info", "The Desktop folder is not there and could not be made. Check that the disk has free space."));
        return {};
    }
    return path;
}

void DesktopActions::sayFailed(const QString &title, const QString &message)
{
    qWarning() << "desktop:" << message;
    // The notification server is our own process.
    auto notification = QDBusMessage::createMethodCall(u"org.freedesktop.Notifications"_s,
                                                       u"/org/freedesktop/Notifications"_s,
                                                       u"org.freedesktop.Notifications"_s,
                                                       u"Notify"_s);
    notification.setArguments({
        i18nc("@title the application sending the notification", "Desktop"),
        uint(0),
        u"dialog-warning"_s,
        title,
        message,
        QStringList(),
        QVariantMap{{u"desktop-entry"_s, u"@DISTRO_ID@-shell"_s}, {u"urgency"_s, QVariant::fromValue(uchar(1))}},
        int(-1),
    });
    QDBusConnection::sessionBus().asyncCall(notification);
}
