// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "fileinstaller.h"

#include "flatpakbackend.h"

#include <KArchive>
#include <KArchiveDirectory>
#include <KArchiveEntry>
#include <KArchiveFile>
#include <KLocalizedString>
#include <KIO/ApplicationLauncherJob>
#include <KIO/OpenUrlJob>
#include <KService>
#include <KTar>
#include <KZip>

#include <gio/gio.h>

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QImage>
#include <QProcess>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTimer>
#include <QUrl>
#include <QtConcurrent>

#include <algorithm>
#include <memory>

using namespace Qt::StringLiterals;

namespace
{
// A path inside an archive that stays inside the folder it is extracted to.
bool safeRelative(const QString &path)
{
    if (path.isEmpty() || path.startsWith(u'/')) {
        return false;
    }
    const QStringList parts = path.split(u'/');
    return std::none_of(parts.begin(), parts.end(), [](const QString &part) {
        return part == u".."_s;
    });
}

bool extractDirectory(const KArchiveDirectory *dir, const QString &prefix, const QString &strip, const QString &destination, QString *error)
{
    for (const QString &name : dir->entries()) {
        const KArchiveEntry *entry = dir->entry(name);
        if (!entry) {
            continue;
        }
        const QString path = prefix + name;
        QString relative = path;
        if (!strip.isEmpty()) {
            if (path == strip) {
                relative.clear();
            } else if (path.startsWith(strip + u'/')) {
                relative = path.mid(strip.size() + 1);
            }
        }
        if (entry->isDirectory()) {
            if (!relative.isEmpty() && !safeRelative(relative)) {
                continue;
            }
            if (!relative.isEmpty()) {
                QDir().mkpath(destination + u'/' + relative);
            }
            if (!extractDirectory(static_cast<const KArchiveDirectory *>(entry), path + u'/', strip, destination, error)) {
                return false;
            }
            continue;
        }
        if (relative.isEmpty() || !safeRelative(relative)) {
            continue;
        }
        const QString target = destination + u'/' + relative;
        QDir().mkpath(QFileInfo(target).absolutePath());
        if (!entry->symLinkTarget().isEmpty()) {
            const QString link = entry->symLinkTarget();
            // Only links that stay next to what they point to.
            if (!link.startsWith(u'/') && !link.contains(u".."_s)) {
                QFile::link(link, target);
            }
            continue;
        }
        if (!entry->isFile()) {
            continue;
        }
        std::unique_ptr<QIODevice> source(static_cast<const KArchiveFile *>(entry)->createDevice());
        QFile out(target);
        if (!source || !out.open(QIODevice::WriteOnly)) {
            *error = target;
            return false;
        }
        while (!source->atEnd()) {
            const QByteArray chunk = source->read(1 << 20);
            if (chunk.isEmpty() || out.write(chunk) != chunk.size()) {
                break;
            }
        }
        out.close();
        QFile::Permissions permissions = QFile::ReadOwner | QFile::WriteOwner | QFile::ReadGroup | QFile::ReadOther;
        if (entry->permissions() & 0100) {
            permissions |= QFile::ExeOwner | QFile::ExeGroup | QFile::ExeOther;
        }
        QFile::setPermissions(target, permissions);
    }
    return true;
}

bool extractArchive(const QString &path, const QString &strip, const QString &destination, QString *error)
{
    QFile probe(path);
    QByteArray start;
    if (probe.open(QIODevice::ReadOnly)) {
        start = probe.read(4);
    }
    std::unique_ptr<KArchive> archive;
    if (start.startsWith("PK")) {
        archive = std::make_unique<KZip>(path);
    } else {
        archive = std::make_unique<KTar>(path);
    }
    if (!archive->open(QIODevice::ReadOnly)) {
        *error = archive->errorString();
        return false;
    }
    QDir().mkpath(destination);
    return extractDirectory(archive->directory(), QString(), strip, destination, error);
}

QString uniquePath(const QString &directory, const QString &name, const QString &suffix = {})
{
    QString candidate = directory + u'/' + name + suffix;
    for (int number = 2; QFileInfo::exists(candidate) && number < 1000; ++number) {
        candidate = directory + u'/' + name + u' ' + QString::number(number) + suffix;
    }
    return candidate;
}

QString quoted(const QString &path)
{
    QString text = path;
    text.replace(u'\\', u"\\\\\\\\"_s).replace(u'"', u"\\\\\""_s).replace(u'$', u"\\\\$"_s).replace(u'`', u"\\\\`"_s);
    return u'"' + text + u'"';
}
}

FileInstaller::FileInstaller(const QString &path, QObject *parent)
    : QObject(parent)
    , m_path(path)
    , m_packageKit(new PackageKitBackend(this))
{
}

FileInstaller::~FileInstaller()
{
    if (m_cancellable) {
        g_object_unref(m_cancellable);
    }
}

QString FileInstaller::fileName() const
{
    return QFileInfo(m_path).fileName();
}

QString FileInstaller::subtitle() const
{
    if (m_info.version.isEmpty()) {
        return QString();
    }
    return i18nc("@info %1 a version number", "Version %1", m_info.version);
}

QString FileInstaller::installLabel() const
{
    if (!m_info.blocked.isEmpty()) {
        return {};
    }
    switch (m_info.kind) {
    case FileInfo::Kind::Deb:
    case FileInfo::Kind::AppImage:
    case FileInfo::Kind::FlatpakRef:
    case FileInfo::Kind::FlatpakBundle:
        return m_update ? i18nc("@action:button", "Update") : i18nc("@action:button", "Install");
    case FileInfo::Kind::AppArchive:
        if (!m_installed.folder.isEmpty()) {
            return FileInfo::compareVersions(m_info.version, m_installed.version) > 0 ? i18nc("@action:button", "Update") : i18nc("@action:button", "Replace");
        }
        return i18nc("@action:button", "Install");
    case FileInfo::Kind::FilesArchive:
        return i18nc("@action:button", "Extract here");
    default:
        return {};
    }
}

QString FileInstaller::runLabel() const
{
    return m_info.kind == FileInfo::Kind::AppImage ? i18nc("@action:button run an app without installing it", "Just run") : QString();
}

QString FileInstaller::searchLabel() const
{
    if (m_info.searchQuery.isEmpty()) {
        return {};
    }
    return i18nc("@action:button %1 an app's name", "Look for %1 in the Store", m_info.searchQuery);
}

QString FileInstaller::describe() const
{
    return QStringLiteral("kind=%1 title=%2 version=%3 icon=%4 blocked=%5")
        .arg(int(m_info.kind))
        .arg(m_info.title, m_info.version)
        .arg(m_info.icon.size())
        .arg(m_info.blocked);
}

void FileInstaller::setPhase(Phase phase)
{
    m_phase = phase;
    Q_EMIT changed();
    if (phase == Done || phase == Failed) {
        Q_EMIT finished();
    }
}

void FileInstaller::start()
{
    const FileInfo::Kind kind = FileInfo::detect(m_path);
    // Reading the file and asking whether its app is already here both wait
    // on the disk or on other programs: they run together, off this thread.
    struct Read {
        FileInfo::Info info;
        bool installed = false;
    };
    auto watcher = new QFutureWatcher<Read>(this);
    connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher] {
        const Read read = watcher->result();
        m_info = read.info;
        watcher->deleteLater();
        if (m_info.kind == FileInfo::Kind::Unknown || m_info.kind == FileInfo::Kind::Windows) {
            m_title = i18nc("@title", "This file cannot be opened here");
            m_message = i18nc("@info %1 a file name", "“%1” is not an app or a file this computer knows how to install. If you expected an app, look for it in the Store.", fileName());
            setPhase(Failed);
            Q_EMIT ready();
            return;
        }
        m_title = m_info.title;
        m_facts = m_info.facts;
        m_update = read.installed;
        if (!m_info.icon.isEmpty()) {
            m_tempDir = QStandardPaths::writableLocation(QStandardPaths::TempLocation) + u"/selvara-install-"_s + QString::number(QCoreApplication::applicationPid());
            QDir().mkpath(m_tempDir);
            m_iconFile = m_tempDir + u"/icon"_s;
            QFile icon(m_iconFile);
            if (icon.open(QIODevice::WriteOnly)) {
                icon.write(m_info.icon);
                icon.close();
                m_iconSource = QUrl::fromLocalFile(m_iconFile).toString();
            }
        }
        switch (m_info.kind) {
        case FileInfo::Kind::Rpm:
            m_warning.clear();
            break;
        case FileInfo::Kind::AppImage:
            m_warning = i18nc("@info", "Install apps like this only from people you trust. Once it runs, an app can read and change your files.");
            break;
        case FileInfo::Kind::AppArchive:
            m_warning = i18nc("@info", "Install apps like this only from people you trust. Once it runs, an app can read and change your files.");
            checkInstalled();
            break;
        case FileInfo::Kind::FlatpakRef:
        case FileInfo::Kind::FlatpakBundle:
            break;
        default:
            break;
        }
        // A program that came from the internet is only installed once the
        // person has read where it came from and pressed the button: nothing
        // from the file runs before.
        const bool program = m_info.kind == FileInfo::Kind::Deb || m_info.kind == FileInfo::Kind::AppImage || m_info.kind == FileInfo::Kind::AppArchive;
        m_fromInternet = program && FileInfo::cameFromInternet(m_path, QStandardPaths::writableLocation(QStandardPaths::DownloadLocation));
        if (m_fromInternet) {
            m_facts << i18nc("@info", "This file was downloaded from the internet");
            m_warning = i18nc("@info", "This file was downloaded from the internet. Install it only if you trust the website it came from: once installed, the app can read and change your files.");
        }
        if (m_info.kind == FileInfo::Kind::Deb && m_info.blocked.isEmpty()) {
            checkTrust();
            return;
        }
        setPhase(Ask);
        Q_EMIT ready();
    });
    watcher->setFuture(QtConcurrent::run([path = m_path, kind, applications = applicationsDir()] {
        Read read;
        read.info = FileInfo::read(path, kind);
        read.installed = alreadyInstalled(read.info, applications);
        return read;
    }));
}

// Whether the app this file carries is already on the computer, so that the
// dialog says "Update" and "Updated" instead of "Install" and "Installed".
bool FileInstaller::alreadyInstalled(const FileInfo::Info &info, const QString &applicationsDir)
{
    // The answer of a program, with a limit on how long it may take: a
    // program that hangs means "not known", never a window that waits.
    const auto ask = [](const QString &program, const QStringList &arguments, QString *output) {
        QProcess process;
        process.start(program, arguments);
        if (!process.waitForFinished(2000)) {
            process.kill();
            process.waitForFinished(500);
            return false;
        }
        if (output) {
            *output = QString::fromUtf8(process.readAllStandardOutput()).trimmed();
        }
        return process.exitStatus() == QProcess::NormalExit && process.exitCode() == 0;
    };
    switch (info.kind) {
    case FileInfo::Kind::Deb: {
        if (info.debName.isEmpty()) {
            return false;
        }
        QString status;
        return ask(u"dpkg-query"_s, {u"-W"_s, u"-f=${db:Status-Status}"_s, info.debName}, &status) && status == u"installed"_s;
    }
    case FileInfo::Kind::FlatpakRef:
    case FileInfo::Kind::FlatpakBundle:
        return !info.debName.isEmpty() && ask(u"flatpak"_s, {u"info"_s, info.debName}, nullptr);
    case FileInfo::Kind::AppImage: {
        // An AppImage this program installed before: its menu entry names
        // the file it starts, and the file is still there.
        QFile entry(applicationsDir + u"/@DISTRO_ID@-app-"_s + FileInfo::slug(info.title) + u".desktop"_s);
        if (!entry.open(QIODevice::ReadOnly)) {
            return false;
        }
        const QByteArray text = entry.readAll();
        return FileInfo::desktopValue(text, u"X-@DISTRO_BRAND@-Local-Kind"_s) == u"appimage"_s
            && QFileInfo::exists(FileInfo::desktopValue(text, u"X-@DISTRO_BRAND@-Local-Path"_s));
    }
    default:
        return false;
    }
}

void FileInstaller::checkInstalled()
{
    m_installed = FileInfo::findInstalled(applicationsDir(), QDir::homePath() + u"/Applications"_s, FileInfo::slug(m_title));
    if (m_installed.folder.isEmpty()) {
        return;
    }
    m_update = true;
    if (m_installed.version.isEmpty()) {
        m_facts << i18nc("@info", "This app is already installed. Installing this file replaces it.");
        return;
    }
    const int order = FileInfo::compareVersions(m_info.version, m_installed.version);
    if (order > 0) {
        m_facts << i18nc("@info %1 a version number", "Version %1 is installed. This file is newer and replaces it.", m_installed.version);
    } else if (order < 0) {
        m_facts << i18nc("@info %1 a version number", "Version %1 is installed, and it is newer than this file. Replacing it goes back to an older version.", m_installed.version);
    } else {
        m_facts << i18nc("@info %1 a version number", "Version %1 is already installed. Installing this file puts it back as it was.", m_installed.version);
    }
}

void FileInstaller::checkTrust()
{
    // A file is trusted when the sources the computer already uses offer
    // exactly this version of this app. The question shows at once; the
    // button that installs waits for the answer (at most a few seconds, the
    // service may be slow to wake).
    auto answered = std::make_shared<bool>(false);
    auto finish = [this, answered](bool offered) {
        if (*answered) {
            return;
        }
        *answered = true;
        m_checking = false;
        m_trusted = offered;
        m_trustKnown = true;
        // A match is the name and the version number in the file's own
        // description. That does not say the file is the software the source
        // offers, so the warning stays either way.
        if (m_trusted) {
            m_facts << i18nc("@info", "Your computer's own sources offer an app with the same name and version number. This file itself could not be checked against it");
            m_warning = i18nc("@info", "Only the name and version number of this file match an app your computer knows, not its contents. Install it only if you trust the person who gave it to you: once installed, it can read and change your files and settings.");
        } else {
            m_warning = i18nc("@info", "This app does not come from a source your computer knows. Install it only if you trust the person who gave it to you: once installed, it can read and change your files and settings.");
        }
        Q_EMIT changed();
    };
    m_checking = true;
    setPhase(Ask);
    Q_EMIT ready();
    m_packageKit->offered(m_info.debName, m_info.version, [finish](bool offered, const Failure &) {
        finish(offered);
    });
    QTimer::singleShot(4000, this, [finish] {
        finish(false);
    });
}

void FileInstaller::install()
{
    if (m_phase != Ask || m_checking) {
        return;
    }
    switch (m_info.kind) {
    case FileInfo::Kind::Deb:
        installDeb();
        break;
    case FileInfo::Kind::AppImage:
        installAppImage();
        break;
    case FileInfo::Kind::FlatpakRef:
    case FileInfo::Kind::FlatpakBundle:
        installFlatpak();
        break;
    case FileInfo::Kind::AppArchive:
        installArchive();
        break;
    case FileInfo::Kind::FilesArchive: {
        // A folder that holds everything is unpacked as it is, next to the
        // archive; a bag of loose files goes into a folder named after it.
        const QString here = QFileInfo(m_path).absolutePath();
        if (m_info.topDir.isEmpty()) {
            extractArchive(uniquePath(here, nameFromFileName()), QString(), true);
        } else {
            extractArchive(uniquePath(here, m_info.topDir), m_info.topDir, true);
        }
        break;
    }
    default:
        break;
    }
}

QString FileInstaller::nameFromFileName() const
{
    return FileInfo::nameFromFile(QFileInfo(m_path).fileName());
}

void FileInstaller::installDeb()
{
    m_progress = -1;
    m_canCancel = false;
    setPhase(Working);
    m_packageKit->installFile(
        m_path,
        [this](int percent, bool cancellable) {
            m_progress = percent;
            m_canCancel = cancellable;
            Q_EMIT changed();
        },
        [this](bool ok, const Failure &failure) {
            if (!ok) {
                fail(failure, installFailure());
                return;
            }
            QString desktop;
            if (!m_info.debDesktop.isEmpty()) {
                desktop = u"/usr/share/applications/"_s + m_info.debDesktop;
                if (!QFileInfo::exists(desktop)) {
                    desktop.clear();
                }
            }
            succeed(m_update ? i18nc("@info %1 an app", "%1 is updated.", m_title) : i18nc("@info %1 an app", "%1 is installed.", m_title), desktop);
        });
}

QString FileInstaller::applicationsDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/applications"_s;
}

QString FileInstaller::writeIcon(const QString &slugName) const
{
    if (m_info.icon.isEmpty()) {
        return {};
    }
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/icons/@DISTRO_ID@-apps"_s;
    QDir().mkpath(dir);
    if (m_info.icon.startsWith("<")) {
        const QString file = dir + u'/' + slugName + u".svg"_s;
        QFile out(file);
        if (out.open(QIODevice::WriteOnly) && out.write(m_info.icon) == m_info.icon.size()) {
            return file;
        }
        return {};
    }
    QImage image = QImage::fromData(m_info.icon);
    if (image.isNull()) {
        return {};
    }
    const int side = std::max(image.width(), image.height());
    int target = 16;
    for (const int size : {16, 22, 24, 32, 48, 64, 96, 128, 192, 256, 512}) {
        if (size <= side) {
            target = size;
        }
    }
    if (side != target) {
        image = image.scaled(target, target, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    }
    const QString file = dir + u'/' + slugName + u".png"_s;
    return image.save(file, "PNG") ? file : QString();
}

QString FileInstaller::writeEntry(const QString &slugName, const QString &name, const QString &exec, const QString &workDir, const QString &icon,
                                  const QString &kind, const QString &target) const
{
    QDir().mkpath(applicationsDir());
    const QString file = applicationsDir() + u"/@DISTRO_ID@-app-"_s + slugName + u".desktop"_s;
    QString categories = m_info.desktopCategories;
    if (categories.isEmpty()) {
        categories = u"Utility;"_s;
    }
    QString text;
    text += u"[Desktop Entry]\nType=Application\n"_s;
    text += u"Name="_s + name + u'\n';
    if (!m_info.desktopComment.isEmpty()) {
        text += u"Comment="_s + m_info.desktopComment + u'\n';
    }
    text += u"Exec="_s + exec + u'\n';
    if (!workDir.isEmpty()) {
        text += u"Path="_s + workDir + u'\n';
    }
    text += u"Icon="_s + (icon.isEmpty() ? u"application-x-executable"_s : icon) + u'\n';
    text += u"Terminal=false\nStartupNotify=true\n"_s;
    text += u"Categories="_s + categories + u'\n';
    text += u"X-@DISTRO_BRAND@-Local-App=true\n"_s;
    text += u"X-@DISTRO_BRAND@-Local-Kind="_s + kind + u'\n';
    text += u"X-@DISTRO_BRAND@-Local-Path="_s + target + u'\n';
    if (!icon.isEmpty()) {
        text += u"X-@DISTRO_BRAND@-Local-Icon="_s + icon + u'\n';
    }
    if (!m_info.version.isEmpty()) {
        text += u"X-@DISTRO_BRAND@-Local-Version="_s + m_info.version + u'\n';
    }
    QSaveFile out(file);
    if (!out.open(QIODevice::WriteOnly)) {
        return {};
    }
    out.write(text.toUtf8());
    return out.commit() ? file : QString();
}

void FileInstaller::installAppImage()
{
    m_progress = -1;
    m_canCancel = false;
    setPhase(Working);
    if (FileInfo::hasFuse()) {
        finishAppImage();
        return;
    }
    // Without this library an AppImage stops at "error loading libfuse.so.2".
    auto install = [this] {
        m_packageKit->install(
            u"libfuse2t64"_s,
            [this](int percent, bool) {
                m_progress = percent;
                Q_EMIT changed();
            },
            [this](bool ok, const Failure &failure) {
                if (!ok && !FileInfo::hasFuse()) {
                    fail(failure, i18nc("@info", "Apps like this need a small part that is not on this computer yet, and it could not be installed. Connect to the internet and try again."));
                    return;
                }
                finishAppImage();
            });
    };
    m_packageKit->refresh([install](bool, const Failure &) {
        install();
    });
}

void FileInstaller::finishAppImage()
{
    const QString home = QDir::homePath();
    const QString directory = home + u"/Applications"_s;
    QDir().mkpath(directory);
    const QFileInfo source(m_path);
    QString target = source.absoluteFilePath();
    if (source.absolutePath() != directory) {
        target = uniquePath(directory, source.completeBaseName(), u"."_s + source.suffix());
        if (!QFile::rename(m_path, target)) {
            // Another disk: copy it and keep the original.
            if (!QFile::copy(m_path, target)) {
                Failure failure;
                failure.kind = Failure::Other;
                fail(failure, i18nc("@info %1 an app", "%1 could not be copied to your Applications folder. Make some free space, then try again.", m_title));
                return;
            }
            QFile::remove(m_path);
        }
    }
    QFile::setPermissions(target, QFile::permissions(target) | QFile::ExeOwner | QFile::ExeGroup | QFile::ExeOther);
    const QString name = FileInfo::slug(m_title);
    const QString icon = writeIcon(name);
    const QString entry = writeEntry(name, m_title, quoted(target) + u" %U"_s, QString(), icon, u"appimage"_s, target);
    if (entry.isEmpty()) {
        Failure failure;
        failure.kind = Failure::Other;
        fail(failure, i18nc("@info %1 an app", "%1 could not be added to the menu. Try again.", m_title));
        return;
    }
    succeed(m_update ? i18nc("@info %1 an app", "%1 is updated.", m_title) : i18nc("@info %1 an app", "%1 is installed.", m_title), entry);
}

void FileInstaller::installFlatpak()
{
    m_progress = -1;
    m_canCancel = true;
    setPhase(Working);
    if (!m_cancellable) {
        m_cancellable = g_cancellable_new();
    }
    struct Result {
        bool ok;
        Failure failure;
    };
    auto watcher = new QFutureWatcher<Result>(this);
    connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher] {
        const Result result = watcher->result();
        watcher->deleteLater();
        if (!result.ok) {
            fail(result.failure, installFailure());
            return;
        }
        QString desktop;
        if (!m_info.debName.isEmpty()) {
            const QString user = QDir::homePath() + u"/.local/share/flatpak/exports/share/applications/"_s + m_info.debName + u".desktop"_s;
            if (QFileInfo::exists(user)) {
                desktop = user;
            }
        }
        succeed(m_update ? i18nc("@info %1 an app", "%1 is updated.", m_title) : i18nc("@info %1 an app", "%1 is installed.", m_title), desktop);
    });
    const bool bundle = m_info.kind == FileInfo::Kind::FlatpakBundle;
    watcher->setFuture(QtConcurrent::run([this, bundle]() -> Result {
        Failure failure;
        const bool ok = Flatpak::installFile(
            m_path, bundle,
            [this](int percent, const QString &) {
                QMetaObject::invokeMethod(this, [this, percent] {
                    m_progress = percent;
                    Q_EMIT changed();
                }, Qt::QueuedConnection);
            },
            m_cancellable, &failure);
        return {ok, failure};
    }));
}

void FileInstaller::installArchive()
{
    m_progress = -1;
    m_canCancel = false;
    setPhase(Working);
    const QString directory = QDir::homePath() + u"/Applications"_s;
    QDir().mkpath(directory);
    // The folder carries the app's name, not the name of the folder the archive
    // happened to pack: a newer archive lands in the same place even when its
    // top folder is called differently ("notely-3.5.0-linux-x64"), and two apps
    // packed from the same generic folder name never share one.
    const QString name = FileInfo::slug(m_title);
    // An app of the same name is updated in the folder it already has; the new
    // files are unpacked next to it and swapped in only when they are all there.
    const bool update = !m_installed.folder.isEmpty();
    const QString destination = update ? m_installed.folder : uniquePath(directory, name);
    // The new files and the old version's backup get names nothing else has:
    // an existing folder that happens to be called "<name>.new" or ".old" is
    // never emptied or replaced.
    const QString parent = QFileInfo(destination).absolutePath();
    const QString staging = update ? uniquePath(parent, QFileInfo(destination).fileName() + u".new"_s) : destination;
    const QString old = update ? uniquePath(parent, QFileInfo(destination).fileName() + u".before-update"_s) : QString();
    struct Result {
        bool ok;
        QString error;
    };
    auto watcher = new QFutureWatcher<Result>(this);
    connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, destination, staging, old, update] {
        Result result = watcher->result();
        watcher->deleteLater();
        bool restored = true;
        if (result.ok && update) {
            // The old folder is kept, under a name of its own, until the new
            // one is in its place.
            if (!QDir().rename(destination, old)) {
                result = {false, u"could not move the old version aside"_s};
            } else if (!QDir().rename(staging, destination)) {
                // Put back, and checked: the folder is there again and the
                // backup is gone from its name.
                restored = QDir().rename(old, destination) && QFileInfo(destination).isDir() && !QFileInfo::exists(old);
                result = {false, u"could not put the new version in place"_s};
            }
        }
        if (!result.ok) {
            QDir(staging).removeRecursively();
            Failure failure;
            failure.kind = Failure::Other;
            failure.detail = result.error;
            if (update && !restored) {
                failure.detail += u"; the old version is in "_s + old;
                fail(failure, i18nc("@info %1 an app, %2 a folder", "%1 could not be updated, and the version you had could not be put back. It is saved in the folder “%2”.", m_title, old));
                return;
            }
            fail(failure, update ? i18nc("@info %1 an app", "%1 could not be updated. The version you had is still there. Try again.", m_title)
                                 : i18nc("@info %1 an app", "%1 could not be unpacked. The file may be damaged: download it again.", m_title));
            return;
        }
        QString exe = m_info.exePath;
        if (!m_info.topDir.isEmpty()) {
            exe = exe.mid(m_info.topDir.size() + 1);
        }
        const QString exePath = destination + u'/' + exe;
        QFile::setPermissions(exePath, QFile::permissions(exePath) | QFile::ExeOwner | QFile::ExeGroup | QFile::ExeOther);
        const QString slugName = FileInfo::slug(m_title);
        const QString icon = writeIcon(slugName);
        const QString entry = writeEntry(slugName, m_title, quoted(exePath) + u" %U"_s, QFileInfo(exePath).absolutePath(), icon, u"folder"_s, destination);
        if (entry.isEmpty()) {
            Failure failure;
            failure.kind = Failure::Other;
            fail(failure, i18nc("@info %1 an app", "%1 could not be added to the menu. Try again.", m_title));
            return;
        }
        if (update) {
            QDir(old).removeRecursively();
            succeed(i18nc("@info %1 an app", "%1 is updated.", m_title), entry);
        } else {
            succeed(i18nc("@info %1 an app", "%1 is installed.", m_title), entry);
        }
    });
    watcher->setFuture(QtConcurrent::run([path = m_path, top = m_info.topDir, staging]() -> Result {
        QString error;
        const bool ok = ::extractArchive(path, top, staging, &error);
        return {ok, error};
    }));
}

void FileInstaller::extractArchive(const QString &destination, const QString &strip, bool openFolder)
{
    m_progress = -1;
    m_canCancel = false;
    setPhase(Working);
    struct Result {
        bool ok;
        QString error;
    };
    auto watcher = new QFutureWatcher<Result>(this);
    connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, destination, openFolder] {
        const Result result = watcher->result();
        watcher->deleteLater();
        if (!result.ok) {
            QDir(destination).removeRecursively();
            Failure failure;
            failure.kind = Failure::Other;
            failure.detail = result.error;
            fail(failure, i18nc("@info", "The files could not be unpacked. The file may be damaged: download it again."));
            return;
        }
        m_folder = destination;
        succeed(i18nc("@info %1 a folder name", "The files are in the folder “%1”.", QFileInfo(destination).fileName()));
        if (openFolder) {
            Q_EMIT changed();
        }
    });
    watcher->setFuture(QtConcurrent::run([path = m_path, destination, strip]() -> Result {
        QString error;
        const bool ok = ::extractArchive(path, strip, destination, &error);
        return {ok, error};
    }));
}

void FileInstaller::run()
{
    if (m_info.kind != FileInfo::Kind::AppImage || m_phase != Ask) {
        return;
    }
    QFile::setPermissions(m_path, QFile::permissions(m_path) | QFile::ExeOwner | QFile::ExeGroup | QFile::ExeOther);
    QProcess process;
    process.setProgram(m_path);
    process.setWorkingDirectory(QDir::homePath());
    QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
    if (!FileInfo::hasFuse()) {
        // The app unpacks itself for this run instead of needing the library.
        environment.insert(u"APPIMAGE_EXTRACT_AND_RUN"_s, u"1"_s);
    }
    process.setProcessEnvironment(environment);
    if (!process.startDetached()) {
        Failure failure;
        failure.kind = Failure::Other;
        fail(failure, i18nc("@info %1 an app", "%1 could not be started. Try opening the file again.", m_title));
        return;
    }
    QCoreApplication::quit();
}

void FileInstaller::searchStore()
{
    if (m_info.searchQuery.isEmpty()) {
        return;
    }
    QProcess::startDetached(u"@DISTRO_ID@-store"_s, {u"--search"_s, m_info.searchQuery});
    QCoreApplication::quit();
}

void FileInstaller::openInstalled()
{
    // Started through KIO, which asks the compositor for an activation token
    // while this window still has the focus: the opened app (or the file
    // manager) comes to the front instead of opening behind. The program
    // quits when the job is done, not before; when it fails, the window says
    // so and offers to try again.
    KJob *job = nullptr;
    if (!m_folder.isEmpty()) {
        auto *open = new KIO::OpenUrlJob(QUrl::fromLocalFile(m_folder));
        open->setRunExecutables(false);
        job = open;
    } else if (!m_openDesktop.isEmpty()) {
        auto service = KService::Ptr(new KService(m_openDesktop));
        job = new KIO::ApplicationLauncherJob(service);
    }
    if (!job) {
        QCoreApplication::quit();
        return;
    }
    connect(job, &KJob::result, this, [this](KJob *finished) {
        if (finished->error() != 0) {
            launchFailed(finished->errorString());
        } else {
            QCoreApplication::quit();
        }
    });
    // A launch that never reports back is given a few seconds, unless it
    // has failed and the window is showing that.
    QTimer::singleShot(5000, this, [this] {
        if (m_phase != Failed) {
            QCoreApplication::quit();
        }
    });
    job->start();
}

void FileInstaller::launchFailed(const QString &details)
{
    m_launchFailed = true;
    m_doneMessage = m_message;
    m_canCancel = false;
    m_message = i18nc("@info %1 an app", "%1 could not be opened. Try again, or open it from the menu.", m_title);
    m_errorDetails = details.trimmed();
    setPhase(Failed);
}

void FileInstaller::showFolder()
{
    openInstalled();
}

void FileInstaller::cancel()
{
    if (m_phase == Working) {
        // Work that cannot be stopped is never cut off: the window waits.
        if (!m_canCancel) {
            return;
        }
        if (m_cancellable) {
            g_cancellable_cancel(m_cancellable);
        } else if (m_info.kind == FileInfo::Kind::Deb) {
            m_packageKit->cancel(m_path);
        }
        return;
    }
    QCoreApplication::quit();
}

void FileInstaller::retry()
{
    m_errorDetails.clear();
    if (m_launchFailed) {
        // Only the opening failed: back to the finished installation, with
        // the button that opens it.
        m_launchFailed = false;
        m_message = m_doneMessage;
        setPhase(Done);
        return;
    }
    m_message.clear();
    setPhase(Ask);
}

QString FileInstaller::failureText(const Failure &failure, const QString &what)
{
    switch (failure.kind) {
    case Failure::Network:
        return i18nc("@info", "This computer is not connected to the internet, or the source could not be reached. Connect it, then try again.");
    case Failure::NoSpace:
        return i18nc("@info", "There is not enough free space on this computer. Remove some files or apps, then try again.");
    case Failure::NotAllowed:
        return i18nc("@info", "Nothing was changed, because the password was not entered or this account may not install apps. Try again and enter your password, or ask the person who looks after this computer.");
    case Failure::Cancelled:
        return i18nc("@info", "Stopped. Nothing was changed.");
    case Failure::Busy:
        return i18nc("@info", "Another installation or update is running. Try again when it has finished.");
    case Failure::Needed:
        return i18nc("@info", "This app needs something that is not available on this computer, so it cannot be installed. Look for another version of the app in the Store.");
    case Failure::NotFound:
        return i18nc("@info", "Something this app needs could not be found. Try again later, or look for a newer version of the app.");
    default:
        return what;
    }
}

QString FileInstaller::installFailure() const
{
    return m_update ? i18nc("@info %1 an app", "%1 could not be updated. Try again. If it fails again, download the file again.", m_title)
                    : i18nc("@info %1 an app", "%1 could not be installed. Try again. If it fails again, download the file again.", m_title);
}

QString FileInstaller::windowTitle() const
{
    switch (m_info.kind) {
    case FileInfo::Kind::Unknown:
    case FileInfo::Kind::Windows:
        return i18nc("@title:window", "Open File");
    case FileInfo::Kind::FilesArchive:
        return i18nc("@title:window", "Unpack Files");
    default:
        return m_update ? i18nc("@title:window", "Update App") : i18nc("@title:window", "Install App");
    }
}

QString FileInstaller::workingTitle() const
{
    if (m_info.kind == FileInfo::Kind::FilesArchive) {
        return i18nc("@title %1 a file name", "Unpacking %1…", m_title);
    }
    return m_update ? i18nc("@title %1 an app", "Updating %1…", m_title) : i18nc("@title %1 an app", "Installing %1…", m_title);
}

QString FileInstaller::workingHint() const
{
    // Only what goes through the system asks for a password.
    if (m_info.kind != FileInfo::Kind::Deb) {
        return {};
    }
    return m_update ? i18nc("@info", "If asked, enter your password to allow the update.") : i18nc("@info", "If asked, enter your password to allow the installation.");
}

QString FileInstaller::fallbackIcon() const
{
    switch (m_info.kind) {
    case FileInfo::Kind::AppImage:
        return u"application-x-executable"_s;
    case FileInfo::Kind::FilesArchive:
    case FileInfo::Kind::SourceArchive:
        return u"application-x-archive"_s;
    case FileInfo::Kind::Unknown:
    case FileInfo::Kind::Windows:
        return u"text-x-generic"_s;
    default:
        return u"package-x-generic"_s;
    }
}

void FileInstaller::fail(const Failure &failure, const QString &what)
{
    m_canCancel = false;
    m_message = failureText(failure, what);
    m_errorDetails = failure.kind == Failure::Other ? failure.detail.trimmed() : QString();
    setPhase(Failed);
}

void FileInstaller::succeed(const QString &message, const QString &desktopPath)
{
    m_canCancel = false;
    m_message = message;
    m_openDesktop = desktopPath;
    setPhase(Done);
}
