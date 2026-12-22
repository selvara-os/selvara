/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "desktopshortcuts.h"
#include "appsmodel.h"

#include <KLocalizedString>
#include <KService>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMimeDatabase>
#include <QStandardPaths>
#include <QVariantMap>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
// Whether a path lies in one of the folders applications are installed in,
// the ones the Start menu reads.
bool inApplicationsFolder(const QString &path)
{
    const QStringList folders = QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation);
    return std::any_of(folders.cbegin(), folders.cend(), [&path](const QString &folder) {
        return path.startsWith(QDir::cleanPath(folder) + u'/');
    });
}

// The installed application of a storage id, or null.
KService::Ptr installedApplication(const QString &storageId)
{
    QString id = storageId.startsWith(u"applications:"_s) ? storageId.mid(13) : storageId;
    if (id.isEmpty()) {
        return {};
    }
    KService::Ptr service = KService::serviceByStorageId(id);
    if (!service && !id.contains(u'/')) {
        // An entry the application database does not list yet.
        if (!id.endsWith(u".desktop"_s)) {
            id += u".desktop"_s;
        }
        const QString path = QStandardPaths::locate(QStandardPaths::ApplicationsLocation, id);
        if (!path.isEmpty()) {
            service = KService::Ptr(new KService(path));
        }
    }
    return service && service->isValid() && service->isApplication() ? service : KService::Ptr();
}

// The file of an application's desktop entry, empty when it is not in an
// applications folder. A link there (a Flatpak application) is kept as it
// is: it stays right when the application is updated.
QString entryFile(const KService::Ptr &service)
{
    if (!service) {
        return {};
    }
    QString path = service->entryPath();
    if (QDir::isRelativePath(path)) {
        path = QStandardPaths::locate(QStandardPaths::ApplicationsLocation, path);
    }
    path = QDir::cleanPath(path);
    return inApplicationsFolder(path) && QFileInfo::exists(path) ? path : QString();
}

// "report.pdf" gives "report (2).pdf"; a folder keeps its whole name before
// the number.
QString numberedName(const QString &name, int number, bool folder)
{
    QString suffix;
    if (!folder) {
        suffix = QMimeDatabase().suffixForFileName(name);
        const qsizetype dot = name.lastIndexOf(u'.');
        if (suffix.isEmpty() && dot > 0) {
            suffix = name.mid(dot + 1);
        }
    }
    // A name that is all suffix, such as a hidden file, is numbered at its end.
    const bool split = !suffix.isEmpty() && name.size() > suffix.size() + 1;
    const QString end = split ? name.right(suffix.size() + 1) : QString();
    return name.chopped(end.size()) + u" ("_s + QString::number(number) + u')' + end;
}

// Something is at this path, even a link that leads nowhere.
bool taken(const QString &path)
{
    const QFileInfo info(path);
    return info.exists() || info.isSymLink();
}
}

DesktopShortcuts::DesktopShortcuts(QObject *parent)
    : QObject(parent)
{
}

bool DesktopShortcuts::canAddApplication(const QString &storageId) const
{
    return !entryFile(installedApplication(storageId)).isEmpty();
}

bool DesktopShortcuts::addApplication(const QString &storageId)
{
    const KService::Ptr service = installedApplication(storageId);
    const QString entry = entryFile(service);
    if (entry.isEmpty()) {
        return sayFailed(i18nc("@info an application could not be added to the desktop",
                               "This app could not be added to the desktop. It may have been removed: search for it again."));
    }
    return place(entry, AppsModel::appName(service->storageId(), service->name()));
}

bool DesktopShortcuts::addFile(const QUrl &url)
{
    if (!url.isLocalFile()) {
        return sayFailed(i18nc("@info a file that is not on this computer could not be added to the desktop",
                               "Only files and folders on this computer can be added to the desktop. Save a copy on this computer, then add that."));
    }
    const QString path = QDir::cleanPath(url.toLocalFile());
    const QFileInfo info(path);
    const QString name = info.fileName().isEmpty() ? path : info.fileName();
    if (info.fileName().isEmpty() || !info.exists()) {
        return sayFailed(i18nc("@info a file could not be added to the desktop, %1 is its name",
                               "“%1” could not be added to the desktop. It may have been moved or deleted: search for it again.",
                               name));
    }
    return place(path, name);
}

// Links the desktop folder to target, under target's own name; name is what
// the user knows it by.
bool DesktopShortcuts::place(const QString &target, const QString &name)
{
    const QString cannotWrite = i18nc("@info something could not be added to the desktop, %1 is its name",
                                      "“%1” could not be added to the desktop. Check that you can save files in your Desktop folder, then try again.",
                                      name);
    const QString desktop = QDir::cleanPath(QStandardPaths::writableLocation(QStandardPaths::DesktopLocation));
    if (desktop.isEmpty() || !QDir().mkpath(desktop)) {
        return sayFailed(cannotWrite);
    }

    // The thing itself is on the desktop, or a link to it is, under any name.
    const QFileInfo info(target);
    if (target == desktop || QDir::cleanPath(info.absolutePath()) == desktop) {
        sayAlreadyThere(name);
        return true;
    }
    const QFileInfoList entries = QDir(desktop).entryInfoList(QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot);
    const bool linked = std::any_of(entries.cbegin(), entries.cend(), [&target](const QFileInfo &entry) {
        return entry.isSymLink() && QDir::cleanPath(entry.symLinkTarget()) == target;
    });
    if (linked) {
        sayAlreadyThere(name);
        return true;
    }

    QString link = desktop + u'/' + info.fileName();
    for (int number = 2; taken(link); ++number) {
        link = desktop + u'/' + numberedName(info.fileName(), number, info.isDir());
    }
    if (!QFile::link(target, link)) {
        return sayFailed(cannotWrite);
    }
    Q_EMIT added(QUrl::fromLocalFile(link));
    notify(i18nc("@title:window of the notification after Add to Desktop", "Added to Desktop"),
           i18nc("@info after Add to Desktop, %1 is the name of an application, file or folder", "“%1” is now on your desktop.", name),
           false);
    return true;
}

void DesktopShortcuts::sayAlreadyThere(const QString &name)
{
    notify(i18nc("@title:window of the notification when Add to Desktop finds it there", "Already on the Desktop"),
           i18nc("@info %1 is the name of an application, file or folder", "“%1” is already on your desktop.", name),
           false);
}

bool DesktopShortcuts::sayFailed(const QString &message)
{
    Q_EMIT failed(message);
    notify(i18nc("@title:window of a notification that says Add to Desktop did not work", "Not added to the desktop"), message, true);
    return false;
}

void DesktopShortcuts::notify(const QString &title, const QString &body, bool problem)
{
    // The notification server is our own process, as for what a drop on the
    // desktop says (DesktopFiles). A confirmation is not kept in the history.
    auto message = QDBusMessage::createMethodCall(u"org.freedesktop.Notifications"_s,
                                                  u"/org/freedesktop/Notifications"_s,
                                                  u"org.freedesktop.Notifications"_s,
                                                  u"Notify"_s);
    message.setArguments({
        i18nc("@title the application sending the notification", "Desktop"),
        uint(0),
        u"user-desktop"_s,
        title,
        body,
        QStringList(),
        QVariantMap{{u"desktop-entry"_s, u"@DISTRO_ID@-shell"_s},
                    {u"urgency"_s, QVariant::fromValue(uchar(problem ? 1 : 0))},
                    {u"transient"_s, !problem}},
        int(-1),
    });
    QDBusConnection::sessionBus().asyncCall(message);
}
