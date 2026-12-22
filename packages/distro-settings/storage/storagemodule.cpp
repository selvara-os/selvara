// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "storageparse.h"

#include <KLocalizedString>
#include <KPluginFactory>
#include <KQuickConfigModule>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QUrl>

#include <algorithm>
#include <functional>
#include <memory>

using namespace Qt::StringLiterals;

namespace
{
const QString udisksService = u"org.freedesktop.UDisks2"_s;
// The page's own privileged helper: it reads the health of a drive and
// removes an app, each action named in its policy file.
const QString helper = u"/usr/libexec/@DISTRO_ID@/storage-helper"_s;

QString home()
{
    return QStandardPaths::writableLocation(QStandardPaths::HomeLocation);
}

QString xdg(QStandardPaths::StandardLocation location)
{
    return QStandardPaths::writableLocation(location);
}

// `du -sb` prints a line "bytes<TAB>path" for each argument.
QHash<QString, qint64> parseDu(const QByteArray &output)
{
    QHash<QString, qint64> sizes;
    for (const QByteArray &line : output.split('\n')) {
        const int tab = line.indexOf('\t');
        if (tab > 0) {
            sizes.insert(QString::fromUtf8(line.mid(tab + 1)), line.left(tab).toLongLong());
        }
    }
    return sizes;
}

QString tail(const QByteArray &text)
{
    const QStringList lines = QString::fromUtf8(text).trimmed().split(u'\n', Qt::SkipEmptyParts);
    return lines.mid(qMax<qsizetype>(0, lines.size() - 3)).join(u'\n');
}

// The files inside a folder go; the folder stays. Only a folder of the
// person's own is ever emptied: never one of the system's, never the home
// folder itself. False when one file could not be removed.
bool clearFolder(const QString &path)
{
    const QString folder = QDir::cleanPath(path);
    const QString own = QDir::cleanPath(home());
    if (folder == own || !folder.startsWith(own + u'/')) {
        return false;
    }
    if (!QFileInfo::exists(folder)) {
        return true;
    }
    if (!QFileInfo(folder).isDir()) {
        return false;
    }
    bool ok = true;
    const QDir dir(folder);
    for (const QFileInfo &entry : dir.entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System)) {
        if (entry.isDir() && !entry.isSymLink()) {
            ok = QDir(entry.absoluteFilePath()).removeRecursively() && ok;
        } else {
            ok = QFile::remove(entry.absoluteFilePath()) && ok;
        }
    }
    return ok;
}
}

// Settings > Storage: the drives with what uses them, the apps with what
// they take, the SMART summary of a drive when asked, cleanup, and the
// actions of drives that are not the system disk (udisks2). Every scan
// runs in a process of its own, never on the thread of the page, and the
// results are kept until the page asks again.
class StorageModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(QVariantList drives READ drives NOTIFY drivesChanged)
    Q_PROPERTY(QVariantList categories READ categories NOTIFY categoriesChanged)
    Q_PROPERTY(QVariantList apps READ apps NOTIFY appsChanged)
    Q_PROPERTY(QVariantList cleanup READ cleanup NOTIFY cleanupChanged)
    Q_PROPERTY(bool scanning READ scanning NOTIFY scanningChanged)
    Q_PROPERTY(bool appsLoading READ appsLoading NOTIFY scanningChanged)
    Q_PROPERTY(QString busyId READ busyId NOTIFY busyChanged)
    Q_PROPERTY(QString message READ message NOTIFY messageChanged)
    Q_PROPERTY(bool messageIsError READ messageIsError NOTIFY messageChanged)
    Q_PROPERTY(QVariantMap smart READ smart NOTIFY smartChanged)

public:
    StorageModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
    {
        setButtons(NoAdditionalButton);
    }

    QVariantList drives() const { return m_drives; }
    QVariantList categories() const { return m_categories; }
    QVariantList apps() const { return m_apps; }
    QVariantList cleanup() const { return m_cleanup; }
    bool scanning() const { return m_pending > 0; }
    bool appsLoading() const { return m_appsPending > 0; }
    QString busyId() const { return m_busy; }
    QString message() const { return m_message; }
    bool messageIsError() const { return m_error; }
    QVariantMap smart() const { return m_smart; }

    // The page was opened (or the person asked again).
    Q_INVOKABLE void refresh()
    {
        ++m_generation;
        m_pending = 0;
        loadDrives();
        loadApps();
        loadCleanup();
    }

    Q_INVOKABLE void openVolume(const QString &mountpoint)
    {
        QDesktopServices::openUrl(QUrl::fromLocalFile(mountpoint));
    }

    // "1.4 GB" for a size the page shows or adds up.
    Q_INVOKABLE QString formatSize(qint64 bytes) const
    {
        return StoragePlan::formatSize(bytes);
    }

    // Whether an app answers what the person typed in the search field.
    Q_INVOKABLE bool matchesQuery(const QVariantMap &app, const QString &query) const
    {
        return StoragePlan::matchesSearch(app, query);
    }

    // Unmount every volume of a drive that is not the system disk.
    Q_INVOKABLE void unmount(const QString &drive)
    {
        const QVariantMap info = driveByName(drive);
        if (info.isEmpty() || info.value(u"system"_s).toBool()) {
            report(i18nc("@info", "The system disk cannot be changed from here."), true);
            return;
        }
        if (!StoragePlan::mayActOnDrive(info)) {
            report(i18nc("@info", "This drive holds files the system needs, so it cannot be changed from here."), true);
            return;
        }
        QStringList names;
        for (const QVariant &volume : info.value(u"volumes"_s).toList()) {
            if (volume.toMap().value(u"mounted"_s).toBool()) {
                names << volume.toMap().value(u"name"_s).toString();
            }
        }
        if (names.isEmpty()) {
            report(i18nc("@info", "Nothing on this drive is in use."), false);
            return;
        }
        setBusy(drive);
        auto left = std::make_shared<int>(names.size());
        auto failed = std::make_shared<QString>();
        for (const QString &name : std::as_const(names)) {
            callUdisks(u"/org/freedesktop/UDisks2/block_devices/%1"_s.arg(name), u"org.freedesktop.UDisks2.Filesystem"_s, u"Unmount"_s,
                       {QVariantMap{}}, [this, left, failed](const QString &error) {
                           if (!error.isEmpty()) {
                               *failed = error;
                           }
                           if (--*left == 0) {
                               setBusy({});
                               report(failed->isEmpty() ? i18nc("@info", "The drive is no longer in use. It can be taken out.") : *failed, !failed->isEmpty());
                               loadDrives();
                           }
                       });
        }
    }

    // Unmount, then power the drive off (or eject the disc).
    Q_INVOKABLE void eject(const QString &drive)
    {
        const QVariantMap info = driveByName(drive);
        if (info.isEmpty() || info.value(u"system"_s).toBool()) {
            report(i18nc("@info", "The system disk cannot be changed from here."), true);
            return;
        }
        if (!StoragePlan::mayActOnDrive(info)) {
            report(i18nc("@info", "This drive holds files the system needs, so it cannot be changed from here."), true);
            return;
        }
        setBusy(drive);
        const bool optical = info.value(u"optical"_s).toBool();
        QStringList mounted;
        for (const QVariant &volume : info.value(u"volumes"_s).toList()) {
            if (volume.toMap().value(u"mounted"_s).toBool()) {
                mounted << volume.toMap().value(u"name"_s).toString();
            }
        }
        auto finish = [this, drive, optical]() {
            const QString block = u"/org/freedesktop/UDisks2/block_devices/%1"_s.arg(drive);
            QDBusMessage get = QDBusMessage::createMethodCall(udisksService, block, u"org.freedesktop.DBus.Properties"_s, u"Get"_s);
            get << u"org.freedesktop.UDisks2.Block"_s << u"Drive"_s;
            auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(get), this);
            connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, optical](QDBusPendingCallWatcher *w) {
                w->deleteLater();
                const QDBusPendingReply<QDBusVariant> reply = *w;
                const QString path = reply.isError() ? QString() : qdbus_cast<QDBusObjectPath>(reply.value().variant()).path();
                if (path.isEmpty() || path == u"/"_s) {
                    setBusy({});
                    report(reply.isError() ? reply.error().message() : i18nc("@info", "This drive cannot be taken out from here."), true);
                    return;
                }
                callUdisks(path, u"org.freedesktop.UDisks2.Drive"_s, optical ? u"Eject"_s : u"PowerOff"_s, {QVariantMap{}}, [this](const QString &error) {
                    setBusy({});
                    report(error.isEmpty() ? i18nc("@info", "The drive was taken out. It is safe to unplug it.") : error, !error.isEmpty());
                    loadDrives();
                });
            });
        };
        if (mounted.isEmpty()) {
            finish();
            return;
        }
        auto left = std::make_shared<int>(mounted.size());
        auto failed = std::make_shared<QString>();
        for (const QString &name : std::as_const(mounted)) {
            callUdisks(u"/org/freedesktop/UDisks2/block_devices/%1"_s.arg(name), u"org.freedesktop.UDisks2.Filesystem"_s, u"Unmount"_s,
                       {QVariantMap{}}, [this, left, failed, finish](const QString &error) {
                           if (!error.isEmpty()) {
                               *failed = error;
                           }
                           if (--*left == 0) {
                               if (failed->isEmpty()) {
                                   finish();
                               } else {
                                   setBusy({});
                                   report(*failed, true);
                                   loadDrives();
                               }
                           }
                       });
        }
    }

    // Erase a drive that is not the system disk: every partition of it gets a
    // new, empty file system, through udisks2, which asks the person for
    // permission with its own polkit action. The page asks first, naming the
    // drive's model and size; everything here is checked again, because this
    // is the one action of the page that loses data.
    Q_INVOKABLE void formatDrive(const QString &drive, const QString &fstype)
    {
        // The file systems the page offers, and nothing else: never a string
        // that reaches a program as an option.
        static const QStringList types{u"ext4"_s, u"exfat"_s};
        if (!types.contains(fstype)) {
            report(i18nc("@info", "That kind of file system is not offered here."), true);
            return;
        }
        const QVariantMap info = driveByName(drive);
        if (info.isEmpty()) {
            report(i18nc("@info", "This drive is no longer here."), true);
            return;
        }
        if (info.value(u"system"_s).toBool()) {
            report(i18nc("@info", "The system disk cannot be changed from here."), true);
            return;
        }
        if (!StoragePlan::mayActOnDrive(info)) {
            report(i18nc("@info", "This drive holds files the system needs, so it cannot be changed from here."), true);
            return;
        }
        if (info.value(u"optical"_s).toBool()) {
            report(i18nc("@info", "A disc cannot be formatted from here."), true);
            return;
        }
        if (m_busy == drive || !m_busy.isEmpty()) {
            return;
        }
        QList<QPair<QString, bool>> volumes;
        // A plain device name only: never a path, never an option, and never a
        // device whose name has to be rewritten to be found again.
        const QRegularExpression plainName(uR"(^[a-z0-9]+$)"_s);
        for (const QVariant &value : info.value(u"volumes"_s).toList()) {
            const QVariantMap volume = value.toMap();
            const QString name = volume.value(u"name"_s).toString();
            const QString mount = volume.value(u"mountpoint"_s).toString();
            // The last look before anything is erased: nothing that is, or is
            // mounted at, a place the system or the person needs.
            if (StoragePlan::isProtectedMountPoint(mount)) {
                report(i18nc("@info", "This drive holds files the system needs, so it cannot be changed from here."), true);
                return;
            }
            if (!plainName.match(name).hasMatch()) {
                continue;
            }
            volumes.append({name, volume.value(u"mounted"_s).toBool()});
        }
        if (volumes.isEmpty()) {
            report(i18nc("@info", "This drive has no partition to format from here."), true);
            return;
        }
        setBusy(drive);
        report(i18nc("@info:progress", "Formatting the drive…"), false);
        formatStep(drive, volumes, fstype, 0, QString());
    }

    // SMART summary, only when asked, through the polkit action of the helper.
    Q_INVOKABLE void checkHealth(const QString &drive)    {
        const QVariantMap info = driveByName(drive);
        m_smart = QVariantMap{{u"drive"_s, drive}, {u"state"_s, u"running"_s}};
        Q_EMIT smartChanged();
        if (info.value(u"virtual"_s).toBool()) {
            m_smart = QVariantMap{{u"drive"_s, drive},
                                  {u"state"_s, u"unavailable"_s},
                                  {u"text"_s, i18nc("@info", "Not available: this is a virtual disk, it has no health data of its own.")}};
            Q_EMIT smartChanged();
            return;
        }
        const QString pkexec = QStandardPaths::findExecutable(u"pkexec"_s);
        if (pkexec.isEmpty() || !QFileInfo::exists(helper)) {
            m_smart = QVariantMap{{u"drive"_s, drive}, {u"state"_s, u"unavailable"_s}, {u"text"_s, i18nc("@info", "Not available: the health check is not installed.")}};
            Q_EMIT smartChanged();
            return;
        }
        run(pkexec, {helper, u"smart"_s, drive}, [this, drive](int code, const QByteArray &out, const QByteArray &err) {
            QVariantMap result{{u"drive"_s, drive}};
            const QString text = QString::fromUtf8(out);
            if (code == 126 || code == 127) {
                result.insert(u"state"_s, u"unavailable"_s);
                result.insert(u"text"_s, i18nc("@info", "The health check was not allowed, so nothing was read."));
            } else if (code == 100) {
                result.insert(u"state"_s, u"unavailable"_s);
                result.insert(u"text"_s, i18nc("@info", "Not available: smartctl is not installed or this drive reports no health data."));
            } else if (!text.contains(u"SMART"_s) || text.contains(u"Unavailable - device lacks SMART"_s)) {
                result.insert(u"state"_s, u"unavailable"_s);
                QString reason = i18nc("@info", "Not available: this drive reports no health data.");
                if (!err.isEmpty()) {
                    reason += u'\n' + tail(err);
                }
                result.insert(u"text"_s, reason);
            } else {
                result = parseSmart(drive, text);
            }
            m_smart = result;
            Q_EMIT smartChanged();
        });
    }

    Q_INVOKABLE void clearSmart()
    {
        m_smart.clear();
        Q_EMIT smartChanged();
    }

    // The app with this key in the list, wherever it is in it: the list the
    // page shows is filtered, its rows are not the rows here.
    Q_INVOKABLE void uninstall(const QString &key)
    {
        const QVariantMap app = appByKey(key);
        if (app.isEmpty() || !m_busy.isEmpty()) {
            return;
        }
        const QString blocked = app.value(u"uninstallBlocked"_s).toString();
        if (!blocked.isEmpty()) {
            report(blocked, true);
            return;
        }
        const QString kind = app.value(u"kind"_s).toString();
        const QString id = app.value(u"id"_s).toString();
        const QString name = app.value(u"name"_s).toString();
        setBusy(key);
        report(i18nc("@info:progress %1 is an app name", "Removing %1…", name), false);
        auto done = [this, name](bool ok, const QString &error) {
            setBusy({});
            report(ok ? i18nc("@info %1 is an app name", "%1 was removed.", name)
                      : i18nc("@info %1 is an app name, %2 the reason", "%1 could not be removed: %2", name, error),
                   !ok);
            loadApps();
            loadCleanup();
        };
        if (kind == u"flatpak"_s) {
            // The app and the files it kept go; the shared parts it needs and
            // other apps use stay.
            const bool system = app.value(u"installation"_s).toString() == u"system"_s;
            const QStringList flatpakArgs{u"uninstall"_s, u"-y"_s, u"--noninteractive"_s, u"--delete-data"_s, u"--no-related"_s,
                                          system ? u"--system"_s : u"--user"_s, id};
            if (system) {
                runHelper({u"apps-remove"_s, u"flatpak"_s, id}, [done](int code, const QByteArray &out, const QByteArray &err) {
                    done(code == 0, exitText(code, out, err));
                });
            } else {
                run(u"flatpak"_s, flatpakArgs, [done](int code, const QByteArray &out, const QByteArray &err) {
                    done(code == 0, exitText(code, out, err));
                });
            }
        } else if (kind == u"deb"_s) {
            // Only an app that takes nothing else with it; the dry run tells.
            run(u"apt-get"_s, {u"-s"_s, u"remove"_s, id}, [this, id, done](int code, const QByteArray &out, const QByteArray &err) {
                const QString text = QString::fromUtf8(out);
                const int removing = text.count(QRegularExpression(u"^Remv "_s, QRegularExpression::MultilineOption));
                if (code != 0 || removing != 1) {
                    done(false, code != 0 ? tail(err) : i18nc("@info %1 is a number", "it would also remove %1 other apps that need it.", removing - 1));
                    return;
                }
                runHelper({u"apps-remove"_s, u"deb"_s, id}, [done](int code, const QByteArray &out, const QByteArray &err) {
                    done(code == 0, exitText(code, out, err));
                });
            });
        } else {
            // An app of the person's own folders goes to the trash, so it can
            // be brought back: the program, the menu entry that starts it and
            // the picture the entry shows, so that no launcher is left behind
            // that points at nothing (an archive installed from Files puts all
            // three there).
            const bool ok = QFile::moveToTrash(app.value(u"path"_s).toString());
            if (ok) {
                const QString desktopId = app.value(u"desktopId"_s).toString();
                if (!desktopId.isEmpty()) {
                    const QString entry = home() + u"/.local/share/applications/"_s + desktopId + u".desktop"_s;
                    if (QFileInfo::exists(entry)) {
                        QFile::moveToTrash(entry);
                    }
                    // The pictures a locally installed app puts beside the
                    // system's own, named after the app.
                    for (const QString &folder : QStringList{home() + u"/.local/share/icons/"_s + u"@DISTRO_ID@-apps"_s,
                                                             home() + u"/.local/share/icons/hicolor/128x128/apps"_s,
                                                             home() + u"/.local/share/icons/hicolor/256x256/apps"_s}) {
                        for (const QFileInfo &picture : QDir(folder).entryInfoList({desktopId + u".*"_s}, QDir::Files)) {
                            QFile::moveToTrash(picture.absoluteFilePath());
                        }
                    }
                }
            }
            QMetaObject::invokeMethod(this, [done, ok]() { done(ok, i18nc("@info", "it could not be moved to the trash.")); }, Qt::QueuedConnection);
        }
    }

    // The cache folders of the app with this key, and nothing else.
    Q_INVOKABLE void clearCache(const QString &key)
    {
        const QVariantMap app = appByKey(key);
        if (app.isEmpty() || !m_busy.isEmpty()) {
            return;
        }
        const QStringList folders = app.value(u"cacheFolders"_s).toStringList();
        if (folders.isEmpty()) {
            report(i18nc("@info %1 is an app name", "%1 keeps no cache of its own.", app.value(u"name"_s).toString()), false);
            return;
        }
        setBusy(key);
        bool ok = true;
        for (const QString &folder : folders) {
            ok = clearFolder(folder) && ok;
        }
        setBusy({});
        report(ok ? i18nc("@info %1 is an app name", "The cache of %1 was cleared.", app.value(u"name"_s).toString())
                  : i18nc("@info %1 is an app name", "Some files of the cache of %1 could not be removed.", app.value(u"name"_s).toString()),
               !ok);
        loadApps();
        loadCleanup();
    }

    // Forgets what the last action said.
    Q_INVOKABLE void clearMessage()
    {
        report(QString(), false);
    }

    Q_INVOKABLE void emptyTrash()
    {
        const QString trash = xdg(QStandardPaths::GenericDataLocation) + u"/Trash"_s;
        const bool ok = clearFolder(trash + u"/files"_s) && clearFolder(trash + u"/info"_s);
        report(ok ? i18nc("@info", "The trash is empty.") : i18nc("@info", "Some files in the trash could not be removed."), !ok);
        loadCleanup();
    }

    Q_INVOKABLE void clearUserCaches()
    {
        const bool ok = clearFolder(xdg(QStandardPaths::GenericCacheLocation));
        report(ok ? i18nc("@info", "The caches of your apps were cleared. They are made again when needed.") : i18nc("@info", "Some cache files could not be removed."), !ok);
        loadCleanup();
        loadApps();
    }

Q_SIGNALS:
    void drivesChanged();
    void categoriesChanged();
    void appsChanged();
    void cleanupChanged();
    void scanningChanged();
    void busyChanged();
    void messageChanged();
    void smartChanged();

private:
    using Done = std::function<void(int, const QByteArray &, const QByteArray &)>;

    // One program, in the C locale, without blocking the page.
    void run(const QString &program, const QStringList &args, Done done)
    {
        auto *process = new QProcess(this);
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert(u"LC_ALL"_s, u"C"_s);
        process->setProcessEnvironment(env);
        connect(process, &QProcess::finished, this, [process, done](int code, QProcess::ExitStatus status) {
            const QByteArray out = process->readAllStandardOutput();
            const QByteArray err = process->readAllStandardError();
            process->deleteLater();
            done(status == QProcess::NormalExit ? code : -1, out, err);
        });
        connect(process, &QProcess::errorOccurred, this, [process, done](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                process->deleteLater();
                done(100, {}, process->errorString().toUtf8());
            }
        });
        process->start(program, args);
    }

    // One partition of the drive at a time: unmounted first, then formatted
    // by udisks2. The first failure stops the rest and says what it was.
    void formatStep(const QString &drive, const QList<QPair<QString, bool>> &volumes, const QString &fstype, int index, const QString &failed)
    {
        if (index >= volumes.size()) {
            setBusy({});
            report(failed.isEmpty() ? i18nc("@info", "The drive was formatted. It is empty now.")
                                    : i18nc("@info %1 is the reason", "The drive could not be formatted: %1", failed),
                   !failed.isEmpty());
            loadDrives();
            return;
        }
        const QString name = volumes.at(index).first;
        const QString block = u"/org/freedesktop/UDisks2/block_devices/%1"_s.arg(name);
        auto format = [this, block, drive, volumes, fstype, index](const QString &error) {
            if (!error.isEmpty()) {
                formatStep(drive, volumes, fstype, volumes.size(), error);
                return;
            }
            callUdisks(block, u"org.freedesktop.UDisks2.Block"_s, u"Format"_s, {fstype, QVariantMap{}},
                       [this, drive, volumes, fstype, index](const QString &error) {
                           if (!error.isEmpty()) {
                               formatStep(drive, volumes, fstype, volumes.size(), error);
                               return;
                           }
                           formatStep(drive, volumes, fstype, index + 1, QString());
                       }, 600000);
        };
        if (volumes.at(index).second) {
            callUdisks(block, u"org.freedesktop.UDisks2.Filesystem"_s, u"Unmount"_s, {QVariantMap{}}, format);
        } else {
            format(QString());
        }
    }

    // 120 seconds is enough for a mount or an unmount; erasing a whole disk
    // takes as long as the disk takes, so that one waits longer.
    void callUdisks(const QString &path, const QString &interface, const QString &method, const QVariantList &args, std::function<void(const QString &)> done,
                    int timeout = 120000)
    {
        QDBusMessage message = QDBusMessage::createMethodCall(udisksService, path, interface, method);
        message.setArguments(args);
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(message, timeout), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [done](QDBusPendingCallWatcher *w) {
            w->deleteLater();
            const QDBusPendingReply<> reply = *w;
            done(reply.isError() ? reply.error().message() : QString());
        });
    }

    QVariantMap driveByName(const QString &name) const
    {
        for (const QVariant &drive : m_drives) {
            if (drive.toMap().value(u"name"_s).toString() == name) {
                return drive.toMap();
            }
        }
        return {};
    }

    QVariantMap appByKey(const QString &key) const
    {
        for (const QVariant &app : m_apps) {
            if (app.toMap().value(u"key"_s).toString() == key) {
                return app.toMap();
            }
        }
        return {};
    }

    // The privileged path of the page: the helper runs as root through pkexec,
    // which asks the person first, and only for the action it was given.
    void runHelper(const QStringList &args, Done done)
    {
        const QString pkexec = QStandardPaths::findExecutable(u"pkexec"_s);
        if (pkexec.isEmpty() || !QFileInfo::exists(helper)) {
            done(126, {}, helper.toUtf8());
            return;
        }
        run(pkexec, QStringList{helper} + args, done);
    }

    // What went wrong, in a few words the person can act on.
    static QString exitText(int code, const QByteArray &out, const QByteArray &err)
    {
        if (code == 126 || code == 127) {
            return i18nc("@info", "it was not allowed.");
        }
        return tail(err.isEmpty() ? out : err);
    }

    void report(const QString &text, bool error)
    {
        m_message = text;
        m_error = error;
        Q_EMIT messageChanged();
    }

    void setBusy(const QString &id)
    {
        m_busy = id;
        Q_EMIT busyChanged();
    }

    void begin()
    {
        ++m_pending;
        Q_EMIT scanningChanged();
    }

    void end(int generation)
    {
        if (generation == m_generation && m_pending > 0) {
            --m_pending;
            Q_EMIT scanningChanged();
        }
    }

    void loadDrives()
    {
        const int generation = m_generation;
        begin();
        run(u"lsblk"_s, {u"--json"_s, u"--bytes"_s, u"--output"_s, u"NAME,TYPE,SIZE,MODEL,VENDOR,RM,HOTPLUG,FSTYPE,LABEL,MOUNTPOINTS,FSUSED"_s},
            [this, generation](int code, const QByteArray &out, const QByteArray &err) {
                if (code != 0) {
                    report(i18nc("@info %1 is the reason", "The list of drives could not be read: %1", tail(err)), true);
                } else if (generation == m_generation) {
                    m_drives = StoragePlan::parseDrives(out);
                    Q_EMIT drivesChanged();
                    loadCategories(generation);
                }
                end(generation);
            });
    }

    // Documents, Pictures, Music, Videos, the rest of the home folder; the
    // system share is what the system disk holds beyond them.
    void loadCategories(int generation)
    {
        const QStringList folders{xdg(QStandardPaths::DocumentsLocation), xdg(QStandardPaths::PicturesLocation), xdg(QStandardPaths::MusicLocation),
                                  xdg(QStandardPaths::MoviesLocation), home()};
        begin();
        run(u"du"_s, QStringList{u"-sbx"_s, u"--"_s} + folders, [this, generation, folders](int, const QByteArray &out, const QByteArray &) {
            if (generation == m_generation) {
                m_folderSizes = parseDu(out);
                m_foldersFor = folders;
                composeCategories();
            }
            end(generation);
        });
    }

    void composeCategories()
    {
        if (m_foldersFor.size() < 5) {
            return;
        }
        auto sizeOf = [this](int i) { return m_folderSizes.value(m_foldersFor.at(i), 0); };
        const qint64 homeTotal = sizeOf(4);
        const qint64 documents = sizeOf(0), pictures = sizeOf(1), music = sizeOf(2), videos = sizeOf(3);
        qint64 apps = 0, debs = 0, flatpakSystem = 0;
        for (const QVariant &value : std::as_const(m_apps)) {
            const QVariantMap app = value.toMap();
            apps += app.value(u"total"_s).toLongLong();
            if (app.value(u"kind"_s).toString() == u"deb"_s) {
                debs += app.value(u"total"_s).toLongLong();
            } else if (app.value(u"kind"_s).toString() == u"flatpak"_s && app.value(u"installation"_s).toString() == u"system"_s) {
                flatpakSystem += app.value(u"appSize"_s).toLongLong();
            }
        }
        QStorageInfo root(u"/"_s);
        const qint64 used = root.isValid() ? root.bytesTotal() - root.bytesFree() : 0;
        // The home folder's own flatpak data is already inside the home total.
        const qint64 homeApps = apps - debs - flatpakSystem;
        const qint64 other = qMax<qint64>(0, homeTotal - documents - pictures - music - videos - qMax<qint64>(0, homeApps));
        const qint64 system = qMax<qint64>(0, used - homeTotal - debs - flatpakSystem);
        struct Row {
            QString id;
            QString name;
            qint64 bytes;
        };
        const QList<Row> rows{{u"apps"_s, i18nc("@label storage category", "Apps"), apps},
                              {u"documents"_s, i18nc("@label storage category", "Documents"), documents},
                              {u"pictures"_s, i18nc("@label storage category", "Pictures"), pictures},
                              {u"music"_s, i18nc("@label storage category", "Music"), music},
                              {u"videos"_s, i18nc("@label storage category", "Videos"), videos},
                              {u"system"_s, i18nc("@label storage category", "System"), system},
                              {u"other"_s, i18nc("@label storage category", "Other"), other}};
        m_categories.clear();
        const qint64 total = root.isValid() ? root.bytesTotal() : 0;
        for (const Row &row : rows) {
            m_categories.append(QVariantMap{{u"id"_s, row.id},
                                            {u"name"_s, row.name},
                                            {u"bytes"_s, row.bytes},
                                            {u"text"_s, StoragePlan::formatSize(row.bytes)},
                                            {u"share"_s, total > 0 ? double(row.bytes) / double(total) : 0.0}});
        }
        Q_EMIT categoriesChanged();
    }

    void loadCleanup()
    {
        const int generation = m_generation;
        const QString trash = xdg(QStandardPaths::GenericDataLocation) + u"/Trash"_s;
        const QString cache = xdg(QStandardPaths::GenericCacheLocation);
        begin();
        run(u"du"_s, {u"-sb"_s, u"--"_s, trash, cache}, [this, generation, trash, cache](int, const QByteArray &out, const QByteArray &) {
            if (generation == m_generation) {
                const QHash<QString, qint64> sizes = parseDu(out);
                m_cleanup = {QVariantMap{{u"id"_s, u"trash"_s},
                                         {u"name"_s, i18nc("@label", "Trash")},
                                         {u"detail"_s, i18nc("@info", "Files you deleted and can still bring back.")},
                                         {u"bytes"_s, sizes.value(trash, 0)},
                                         {u"text"_s, StoragePlan::formatSize(sizes.value(trash, 0))},
                                         {u"action"_s, i18nc("@action:button", "Empty trash")}},
                             QVariantMap{{u"id"_s, u"caches"_s},
                                         {u"name"_s, i18nc("@label", "App caches")},
                                         {u"detail"_s, i18nc("@info", "Temporary files your apps made to open faster. They are made again when needed.")},
                                         {u"bytes"_s, sizes.value(cache, 0)},
                                         {u"text"_s, StoragePlan::formatSize(sizes.value(cache, 0))},
                                         {u"action"_s, i18nc("@action:button", "Clear caches")}}};
                Q_EMIT cleanupChanged();
            }
            end(generation);
        });
    }

    // What one scan of the apps found.
    struct Gathered {
        QVariantList flatpaks;
        QVariantList debs;
        QVariantList own;
        // .desktop file path -> what it says.
        QHash<QString, QVariantMap> launchers;
        // ~/.var/app, two levels deep; ~/.cache and ~/.config, one level deep;
        // the folders of the apps the person unpacked themselves.
        QHash<QString, qint64> varSizes;
        QHash<QString, qint64> homeSizes;
        QHash<QString, qint64> installSizes;
        QByteArray debPackages;
        QByteArray debOwners;
        QByteArray appstreamOwners;
        // The scans still running.
        int left = 5;
    };

    // Every app on this computer with what it takes: the apps that come from
    // a source, the apps installed for all users, AppImages and the apps
    // unpacked into a folder, each with its own data and cache.
    void loadApps()
    {
        const int generation = m_generation;
        auto gathered = std::make_shared<Gathered>();
        m_appsPending = 5;
        Q_EMIT scanningChanged();
        auto finish = [this, gathered, generation]() {
            if (generation != m_generation) {
                return;
            }
            --m_appsPending;
            Q_EMIT scanningChanged();
            if (--gathered->left > 0) {
                return;
            }
            composeApps(*gathered);
        };

        run(u"flatpak"_s, {u"list"_s, u"--app"_s, u"--columns=application,name,size,installation,origin"_s},
            [gathered, finish](int code, const QByteArray &out, const QByteArray &) {
                if (code == 0) {
                    gathered->flatpaks = StoragePlan::parseFlatpakList(out);
                }
                finish();
            });

        // The apps installed for all users: the programs that own an entry in
        // the menu, and which of them the Store offers.
        run(u"dpkg-query"_s, {u"-W"_s, u"--showformat=${Package}\\t${Installed-Size}\\t${binary:Summary}\\n"_s},
            [this, gathered, finish](int, const QByteArray &out, const QByteArray &) {
                gathered->debPackages = out;
                QStringList desktopFiles;
                for (const QFileInfo &file : QDir(u"/usr/share/applications"_s).entryInfoList({u"*.desktop"_s}, QDir::Files)) {
                    desktopFiles << file.absoluteFilePath();
                    QFile entry(file.absoluteFilePath());
                    if (entry.open(QIODevice::ReadOnly)) {
                        QVariantMap parsed = StoragePlan::parseDesktopEntry(entry.readAll());
                        parsed.insert(u"desktopId"_s, file.completeBaseName());
                        gathered->launchers.insert(file.absoluteFilePath(), parsed);
                    }
                }
                if (desktopFiles.isEmpty()) {
                    finish();
                    return;
                }
                run(u"dpkg-query"_s, QStringList{u"-S"_s} + desktopFiles, [this, gathered, finish](int, const QByteArray &owners, const QByteArray &) {
                    gathered->debOwners = owners;
                    QStringList storeFiles;
                    for (const QString &folder : {u"/usr/share/metainfo"_s, u"/usr/share/appdata"_s}) {
                        for (const QFileInfo &file : QDir(folder).entryInfoList(QDir::Files)) {
                            storeFiles << file.absoluteFilePath();
                        }
                    }
                    if (storeFiles.isEmpty()) {
                        finish();
                        return;
                    }
                    run(u"dpkg-query"_s, QStringList{u"-S"_s} + storeFiles, [gathered, finish](int, const QByteArray &owned, const QByteArray &) {
                        gathered->appstreamOwners = owned;
                        finish();
                    });
                });
            });

        run(u"du"_s, {u"-b"_s, u"--max-depth=2"_s, u"--"_s, home() + u"/.var/app"_s}, [gathered, finish](int, const QByteArray &out, const QByteArray &) {
            gathered->varSizes = parseDu(out);
            finish();
        });

        // The files an app keeps of its own, under the name it goes by.
        run(u"du"_s, {u"-b"_s, u"--max-depth=1"_s, u"--"_s, home() + u"/.cache"_s, home() + u"/.config"_s},
            [gathered, finish](int, const QByteArray &out, const QByteArray &) {
                gathered->homeSizes = parseDu(out);
                finish();
            });

        // AppImages and apps unpacked into a folder of the person's own, and
        // the launchers that start them.
        QStringList folders;
        gathered->own = ownApps(gathered->launchers, folders);
        if (folders.isEmpty()) {
            QMetaObject::invokeMethod(this, finish, Qt::QueuedConnection);
        } else {
            run(u"du"_s, QStringList{u"-sb"_s, u"--"_s} + folders, [gathered, finish](int, const QByteArray &out, const QByteArray &) {
                gathered->installSizes = parseDu(out);
                finish();
            });
        }
    }

    // The apps kept in the person's own folders: AppImages, and what was
    // unpacked into a folder of its own. `folders` is filled with the folders
    // whose size has to be measured, `launchers` with what the .desktop files
    // of the person's apps say.
    QVariantList ownApps(QHash<QString, QVariantMap> &launchers, QStringList &folders) const
    {
        const QString root = home();
        for (const QString &folder : QStringList{root + u"/.local/share/applications"_s, QStringLiteral("/usr/local/share/applications"), root + u"/Applications"_s}) {
            for (const QFileInfo &file : QDir(folder).entryInfoList({u"*.desktop"_s}, QDir::Files)) {
                QFile entry(file.absoluteFilePath());
                if (!entry.open(QIODevice::ReadOnly)) {
                    continue;
                }
                QVariantMap parsed = StoragePlan::parseDesktopEntry(entry.readAll());
                parsed.insert(u"desktopId"_s, file.completeBaseName());
                launchers.insert(file.absoluteFilePath(), parsed);
            }
        }

        QVariantList found;
        QHash<QString, int> at;
        auto add = [&found, &at](const QVariantMap &app) {
            const QString path = app.value(u"path"_s).toString();
            if (path.isEmpty()) {
                return;
            }
            const QString key = QDir::cleanPath(path);
            if (!at.contains(key)) {
                at.insert(key, found.size());
                found.append(app);
                return;
            }
            // The same app found twice: what one of them knows fills the
            // other in.
            QVariantMap seen = found.at(at.value(key)).toMap();
            for (auto it = app.cbegin(); it != app.cend(); ++it) {
                if (seen.value(it.key()).toString().isEmpty() && !it.value().toString().isEmpty()) {
                    seen.insert(it.key(), it.value());
                }
            }
            QStringList ids = seen.value(u"ids"_s).toStringList();
            for (const QString &id : app.value(u"ids"_s).toStringList()) {
                if (!ids.contains(id)) {
                    ids << id;
                }
            }
            seen.insert(u"ids"_s, ids);
            found[at.value(key)] = seen;
        };

        const QStringList roots{root + u"/Applications"_s, root + u"/Apps"_s, root + u"/.local/opt"_s, root + u"/opt"_s};
        for (const QString &folder : roots) {
            for (const QFileInfo &entry : QDir(folder).entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot)) {
                if (entry.isSymLink()) {
                    continue;
                }
                if (entry.isFile() && entry.fileName().endsWith(u".AppImage"_s, Qt::CaseInsensitive)) {
                    add(QVariantMap{{u"kind"_s, u"appimage"_s},
                                    {u"id"_s, entry.completeBaseName()},
                                    {u"name"_s, entry.completeBaseName()},
                                    {u"path"_s, entry.absoluteFilePath()},
                                    {u"appSize"_s, entry.size()},
                                    {u"ids"_s, QStringList{entry.completeBaseName()}}});
                } else if (entry.isDir()) {
                    add(QVariantMap{{u"kind"_s, u"archive"_s},
                                    {u"id"_s, entry.fileName()},
                                    {u"name"_s, entry.fileName()},
                                    {u"path"_s, entry.absoluteFilePath()},
                                    {u"appSize"_s, 0},
                                    {u"ids"_s, QStringList{entry.fileName()}}});
                    folders << entry.absoluteFilePath();
                }
            }
        }
        // AppImages kept beside the person's own programs.
        for (const QFileInfo &entry : QDir(root + u"/.local/bin"_s).entryInfoList(QDir::Files)) {
            if (entry.fileName().endsWith(u".AppImage"_s, Qt::CaseInsensitive)) {
                add(QVariantMap{{u"kind"_s, u"appimage"_s},
                                {u"id"_s, entry.completeBaseName()},
                                {u"name"_s, entry.completeBaseName()},
                                {u"path"_s, entry.absoluteFilePath()},
                                {u"appSize"_s, entry.size()},
                                {u"ids"_s, QStringList{entry.completeBaseName()}}});
            }
        }
        // A launcher that starts a program outside the folders of the system
        // belongs to an app the person brought here themselves.
        for (auto it = launchers.cbegin(); it != launchers.cend(); ++it) {
            const QVariantMap &entry = it.value();
            if (entry.value(u"hidden"_s).toBool()) {
                continue;
            }
            const QString program = entry.value(u"program"_s).toString();
            const QString kind = StoragePlan::kindOfProgram(program);
            if (kind != u"appimage"_s && kind != u"archive"_s) {
                continue;
            }
            const QString path = StoragePlan::installRoot(program, root);
            if (path.isEmpty()) {
                continue;
            }
            const bool single = !QFileInfo(path).isDir();
            const QString desktopId = entry.value(u"desktopId"_s).toString();
            QVariantMap app{{u"kind"_s, kind},
                            {u"id"_s, desktopId.isEmpty() ? QFileInfo(path).completeBaseName() : desktopId},
                            {u"name"_s, entry.value(u"name"_s).toString()},
                            {u"icon"_s, entry.value(u"icon"_s).toString()},
                            {u"desktopId"_s, desktopId},
                            {u"path"_s, path},
                            {u"appSize"_s, single ? QFileInfo(path).size() : 0},
                            {u"ids"_s, QStringList{desktopId.isEmpty() ? QFileInfo(it.key()).completeBaseName() : desktopId}}};
            if (app.value(u"name"_s).toString().isEmpty()) {
                app.insert(u"name"_s, QFileInfo(path).completeBaseName());
            }
            if (!single && !folders.contains(path)) {
                folders << path;
            }
            add(app);
        }
        return found;
    }

    // The list the page shows: every app with its size, what kind it is and
    // what may be done with it, the largest first.
    void composeApps(const Gathered &gather)
    {
        const bool helperThere = !QStandardPaths::findExecutable(u"pkexec"_s).isEmpty() && QFileInfo::exists(helper);
        // The size of an app from the folders that hold its files: the whole
        // of each folder, minus the cache a data folder keeps inside it, which
        // is counted as cache.
        auto measure = [](const QVariantList &folders, const QHash<QString, qint64> &sizes, qint64 &data, qint64 &cache, QStringList &caches) {
            for (const QVariant &value : folders) {
                const QVariantMap folder = value.toMap();
                const QString path = folder.value(u"path"_s).toString();
                const qint64 bytes = sizes.value(QDir::cleanPath(path), 0);
                if (folder.value(u"part"_s).toString() == u"cache"_s) {
                    cache += bytes;
                    if (folder.value(u"clearable"_s).toBool() && bytes > 0) {
                        caches << path;
                    }
                    continue;
                }
                if (!folder.value(u"nested"_s).toBool()) {
                    data += bytes;
                    continue;
                }
                qint64 below = 0;
                for (const QVariant &other : folders) {
                    const QVariantMap sub = other.toMap();
                    if (sub.value(u"part"_s).toString() == u"cache"_s && sub.value(u"path"_s).toString().startsWith(path + u'/')) {
                        below += sizes.value(QDir::cleanPath(sub.value(u"path"_s).toString()), 0);
                    }
                }
                data += qMax<qint64>(0, bytes - below);
            }
        };

        QVariantList all;
        for (const QVariant &value : gather.flatpaks) {
            QVariantMap app = value.toMap();
            const QString id = app.value(u"id"_s).toString();
            qint64 data = 0;
            qint64 cache = 0;
            QStringList caches;
            measure(StoragePlan::appFolders(home(), u"flatpak"_s, {id}), gather.varSizes, data, cache, caches);
            app.insert(u"dataSize"_s, data);
            app.insert(u"cacheSize"_s, cache);
            app.insert(u"cacheFolders"_s, caches);
            app.insert(u"icon"_s, id);
            app.insert(u"key"_s, u"flatpak:%1:%2"_s.arg(app.value(u"installation"_s).toString(), id));
            all.append(app);
        }
        for (const QVariant &value : StoragePlan::parseDebApps(gather.debPackages, gather.debOwners, gather.appstreamOwners)) {
            QVariantMap app = value.toMap();
            qint64 data = 0;
            qint64 cache = 0;
            QStringList caches;
            measure(StoragePlan::appFolders(home(), u"deb"_s, app.value(u"ids"_s).toStringList()), gather.homeSizes, data, cache, caches);
            const QVariantMap entry = gather.launchers.value(app.value(u"desktopPath"_s).toString());
            const QString icon = entry.value(u"icon"_s).toString();
            const QString name = entry.value(u"name"_s).toString();
            if (!name.isEmpty()) {
                app.insert(u"name"_s, name);
            }
            app.insert(u"icon"_s, icon.isEmpty() ? app.value(u"desktopId"_s) : icon);
            app.insert(u"dataSize"_s, data);
            app.insert(u"cacheSize"_s, cache);
            app.insert(u"cacheFolders"_s, caches);
            app.insert(u"key"_s, u"deb:%1"_s.arg(app.value(u"id"_s).toString()));
            all.append(app);
        }
        for (const QVariant &value : gather.own) {
            QVariantMap app = value.toMap();
            const QString kind = app.value(u"kind"_s).toString();
            const QString path = app.value(u"path"_s).toString();
            qint64 data = 0;
            qint64 cache = 0;
            QStringList caches;
            measure(StoragePlan::appFolders(home(), kind, app.value(u"ids"_s).toStringList()), gather.homeSizes, data, cache, caches);
            if (app.value(u"appSize"_s).toLongLong() == 0) {
                app.insert(u"appSize"_s, gather.installSizes.value(QDir::cleanPath(path), 0));
            }
            if (app.value(u"icon"_s).toString().isEmpty()) {
                app.insert(u"icon"_s, app.value(u"kind"_s).toString() == u"appimage"_s ? u"application-x-executable"_s : u"folder"_s);
            }
            app.insert(u"dataSize"_s, data);
            app.insert(u"cacheSize"_s, cache);
            app.insert(u"cacheFolders"_s, caches);
            app.insert(u"key"_s, u"%1:%2"_s.arg(kind, path));
            all.append(app);
        }

        QVariantList out;
        for (const QVariant &value : std::as_const(all)) {
            QVariantMap app = value.toMap();
            const QString kind = app.value(u"kind"_s).toString();
            const bool flatpak = kind == u"flatpak"_s;
            const bool deb = kind == u"deb"_s;
            QString kindText;
            QString place;
            if (flatpak) {
                const QString origin = app.value(u"origin"_s).toString();
                kindText = origin.isEmpty() ? i18nc("@label where an app comes from", "From another source")
                    : origin.compare(u"flathub"_s, Qt::CaseInsensitive) == 0 ? i18nc("@label where an app comes from", "From Flathub")
                                                                           : i18nc("@info %1 is the name of a source of apps", "From %1", origin);
                place = app.value(u"installation"_s).toString() == u"system"_s ? i18nc("@info where an app is installed", "all users")
                                                                               : i18nc("@info where an app is installed", "this user");
            } else if (deb) {
                kindText = app.value(u"fromStore"_s).toBool() ? i18nc("@label kind of app", "Store app") : i18nc("@label kind of app", "System app");
                place = i18nc("@info where an app is installed", "all users");
            } else if (kind == u"appimage"_s) {
                kindText = i18nc("@label kind of app", "AppImage");
                place = i18nc("@info where an app is installed", "in your home folder");
            } else {
                kindText = i18nc("@label kind of app", "App in a folder");
                place = i18nc("@info where an app is installed", "in your home folder");
            }
            app.insert(u"kindText"_s, kindText);
            const QString sizes = i18nc("@info %1 is the app size, %2 data, %3 cache", "App %1 · data %2 · cache %3",
                                        StoragePlan::formatSize(app.value(u"appSize"_s).toLongLong()),
                                        StoragePlan::formatSize(app.value(u"dataSize"_s).toLongLong()),
                                        StoragePlan::formatSize(app.value(u"cacheSize"_s).toLongLong()));
            app.insert(u"detail"_s, QString(sizes + u" · " + place));
            QString blocked;
            if (deb && !app.value(u"removable"_s).toBool()) {
                blocked = i18nc("@info why an app cannot be removed", "This is part of the system and cannot be removed from here.");
            } else if ((deb || (flatpak && app.value(u"installation"_s).toString() == u"system"_s)) && !helperThere) {
                blocked = i18nc("@info why an app cannot be removed", "Removing apps needs the helper that asks for permission, and it is not installed.");
            }
            app.insert(u"uninstallBlocked"_s, blocked);
            app.insert(u"cacheFolders"_s, app.value(u"cacheFolders"_s).toStringList());
            app.insert(u"canClearCache"_s, !app.value(u"cacheFolders"_s).toStringList().isEmpty());
            QStringList shown;
            for (const QString &folder : app.value(u"cacheFolders"_s).toStringList()) {
                shown << (folder.startsWith(home() + u'/') ? u"~/"_s + folder.mid(home().size() + 1) : folder);
            }
            app.insert(u"cacheList"_s, shown);
            app.insert(u"cacheBlocked"_s, shown.isEmpty() ? i18nc("@info why there is no cache to clear", "This app keeps no cache of its own.") : QString());
            out.append(app);
        }

        QVariantList sorted = StoragePlan::sortApps(out);
        for (QVariant &value : sorted) {
            QVariantMap app = value.toMap();
            const qint64 total = app.value(u"total"_s).toLongLong();
            app.insert(u"totalText"_s, StoragePlan::formatSize(total));
            // The size Clear Cache frees, named in its confirmation.
            app.insert(u"cacheText"_s, StoragePlan::formatSize(app.value(u"cacheSize"_s).toLongLong()));
            app.insert(u"dataText"_s, StoragePlan::formatSize(app.value(u"dataSize"_s).toLongLong() + app.value(u"cacheSize"_s).toLongLong()));
            value = app;
        }
        m_apps = sorted;
        Q_EMIT appsChanged();
        composeCategories();
    }

    // The summary of `smartctl -H -A`, for SATA and NVMe drives alike.
    QVariantMap parseSmart(const QString &drive, const QString &text) const
    {
        auto find = [&text](const QString &pattern) {
            const QRegularExpressionMatch match = QRegularExpression(pattern, QRegularExpression::MultilineOption).match(text);
            return match.hasMatch() ? match.captured(1).trimmed() : QString();
        };
        const QString health = find(uR"(overall-health self-assessment test result:\s*(\S+))"_s) + find(uR"(SMART Health Status:\s*(\S+))"_s);
        const bool passed = health.compare(u"PASSED"_s, Qt::CaseInsensitive) == 0 || health.compare(u"OK"_s, Qt::CaseInsensitive) == 0;
        QStringList lines;
        lines << (passed ? i18nc("@info", "Health check: passed.") : i18nc("@info %1 is a result word", "Health check: %1.", health.isEmpty() ? i18nc("@info", "no result") : health));
        QString temperature = find(uR"(^Temperature:\s+(\d+) Celsius)"_s);
        if (temperature.isEmpty()) {
            temperature = find(uR"(^194 Temperature_Celsius.*?-\s+(\d+))"_s);
        }
        if (temperature.isEmpty()) {
            temperature = find(uR"(^190 Airflow_Temperature_Cel.*?-\s+(\d+))"_s);
        }
        const QString hours = !find(uR"(^Power On Hours:\s+([\d,]+))"_s).isEmpty() ? find(uR"(^Power On Hours:\s+([\d,]+))"_s) : find(uR"(^\s*9 Power_On_Hours.*?-\s+(\d+))"_s);
        const QString wear = find(uR"(^Percentage Used:\s+(\d+)%)"_s);
        const QString reallocated = find(uR"(^\s*5 Reallocated_Sector_Ct.*?-\s+(\d+))"_s);
        if (!temperature.isEmpty()) {
            lines << i18nc("@info %1 is a number", "Temperature: %1 °C", temperature);
        }
        if (!hours.isEmpty()) {
            lines << i18nc("@info %1 is a number", "Powered on for %1 hours", QString(hours).remove(u','));
        }
        if (!wear.isEmpty()) {
            lines << i18nc("@info %1 is a percentage", "Wear: %1%", wear);
        }
        if (!reallocated.isEmpty()) {
            lines << i18nc("@info %1 is a number", "Bad sectors moved: %1", reallocated);
        }
        return QVariantMap{{u"drive"_s, drive}, {u"state"_s, passed ? u"good"_s : u"bad"_s}, {u"text"_s, lines.join(u'\n')}, {u"raw"_s, text}};
    }

    QVariantList m_drives;
    QVariantList m_categories;
    QVariantList m_apps;
    QVariantList m_cleanup;
    QVariantMap m_smart;
    QHash<QString, qint64> m_folderSizes;
    QStringList m_foldersFor;
    QString m_busy;
    QString m_message;
    bool m_error = false;
    int m_pending = 0;
    int m_appsPending = 0;
    int m_generation = 0;
};

K_PLUGIN_CLASS_WITH_JSON(StorageModule, "kcm_@DISTRO_ID@_storage.json")

#include "storagemodule.moc"
