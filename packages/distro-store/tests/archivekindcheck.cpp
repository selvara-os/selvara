// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <QTest>

#include "fileinfo.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QStringList>
#include <QTemporaryDir>

using namespace Qt::StringLiterals;
using FileInfo::Kind;

namespace
{
// A file that starts like a program; it is never run.
const QByteArray elf = QByteArray("\x7f" "ELF") + QByteArray(64, '\0');
// The smallest PNG that the picture check accepts.
const QByteArray png = QByteArray("\x89PNG\r\n\x1a\n") + QByteArray(64, '\0');

void put(const QString &root, const QString &relative, const QByteArray &data, bool executable = false)
{
    const QString path = root + u'/' + relative;
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile file(path);
    QVERIFY(file.open(QIODevice::WriteOnly));
    file.write(data);
    file.close();
    const QFile::Permissions plain = QFile::ReadOwner | QFile::WriteOwner | QFile::ReadGroup | QFile::ReadOther;
    file.setPermissions(executable ? plain | QFile::ExeOwner | QFile::ExeGroup | QFile::ExeOther : plain);
}

// Packs `folder` (a name inside `base`) with the system's tar.
bool pack(const QString &base, const QString &folder, const QString &archive, const QString &flag)
{
    QProcess tar;
    tar.start(u"tar"_s, {flag, u"-cf"_s, archive, u"-C"_s, base, folder});
    return tar.waitForFinished(30000) && tar.exitCode() == 0;
}

bool canWrite(const QString &flag)
{
    QProcess tar;
    tar.start(u"sh"_s, {u"-c"_s, u"tar "_s + flag + u" -cf /dev/null /dev/null 2>/dev/null"_s});
    return tar.waitForFinished(10000) && tar.exitCode() == 0;
}
}

class ArchiveKindCheck : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void formats_data()
    {
        QTest::addColumn<QString>("flag");
        QTest::addColumn<QString>("suffix");
        QTest::newRow("gz") << u"--gzip"_s << u".tar.gz"_s;
        QTest::newRow("xz") << u"--xz"_s << u".tar.xz"_s;
        QTest::newRow("zst") << u"--zstd"_s << u".tar.zst"_s;
    }
    // The same app folder in each format is read the same way.
    void formats()
    {
        QFETCH(QString, flag);
        QFETCH(QString, suffix);
        if (!canWrite(flag)) {
            QSKIP("this tar cannot write the format");
        }
        QTemporaryDir dir;
        put(dir.path(), u"coolapp-1.2/coolapp"_s, elf, true);
        put(dir.path(), u"coolapp-1.2/coolapp.png"_s, png);
        const QString archive = dir.path() + u"/coolapp-1.2"_s + suffix;
        QVERIFY(pack(dir.path(), u"coolapp-1.2"_s, archive, flag));
        QCOMPARE(FileInfo::detect(archive), Kind::FilesArchive);
        const FileInfo::Info info = FileInfo::read(archive, Kind::FilesArchive);
        QCOMPARE(info.kind, Kind::AppArchive);
        QCOMPARE(info.title, u"Coolapp"_s);
        QCOMPARE(info.version, u"1.2"_s);
        QCOMPARE(info.exePath, u"coolapp-1.2/coolapp"_s);
        QCOMPARE(info.topDir, u"coolapp-1.2"_s);
        QVERIFY(!info.icon.isEmpty());
    }

    // A folder of a desktop app made with web tools: the program is the main
    // file, not its sandbox helper, library or crash handler.
    void electronStyle()
    {
        QTemporaryDir dir;
        const QString top = u"Notely-3.4.1-linux-x64"_s;
        put(dir.path(), top + u"/notely"_s, elf, true);
        put(dir.path(), top + u"/chrome-sandbox"_s, elf, true);
        put(dir.path(), top + u"/chrome_crashpad_handler"_s, elf, true);
        put(dir.path(), top + u"/libffmpeg.so"_s, elf, true);
        put(dir.path(), top + u"/resources/app.asar"_s, QByteArray(32, 'x'));
        put(dir.path(), top + u"/resources/app/package.json"_s, "{}");
        put(dir.path(), top + u"/resources/app/icons/icon.png"_s, png);
        const QString archive = dir.path() + u"/notely.tar.gz"_s;
        QVERIFY(pack(dir.path(), top, archive, u"--gzip"_s));
        const FileInfo::Info info = FileInfo::read(archive, Kind::FilesArchive);
        QCOMPARE(info.kind, Kind::AppArchive);
        QCOMPARE(info.exePath, top + u"/notely"_s);
        QCOMPARE(info.version, u"3.4.1"_s);
        QVERIFY(!info.icon.isEmpty());
    }

    // One program next to its picture, with no folder around them.
    void binaryAndIconNoFolder()
    {
        QTemporaryDir dir;
        put(dir.path(), u"pack/runner"_s, elf, true);
        put(dir.path(), u"pack/runner.png"_s, png);
        const QString archive = dir.path() + u"/runner-0.9.tar.xz"_s;
        QProcess tar;
        tar.start(u"tar"_s, {u"--xz"_s, u"-cf"_s, archive, u"-C"_s, dir.path() + u"/pack"_s, u"runner"_s, u"runner.png"_s});
        QVERIFY(tar.waitForFinished(30000));
        const FileInfo::Info info = FileInfo::read(archive, Kind::FilesArchive);
        QCOMPARE(info.kind, Kind::AppArchive);
        QVERIFY(info.topDir.isEmpty());
        QCOMPARE(info.exePath, u"runner"_s);
        QCOMPARE(info.version, u"0.9"_s);
    }

    void source_data()
    {
        QTest::addColumn<QString>("file");
        QTest::addColumn<bool>("withProgram");
        for (const QString &file : {u"configure"_s, u"configure.ac"_s, u"Makefile"_s, u"CMakeLists.txt"_s, u"meson.build"_s, u"setup.py"_s}) {
            QTest::newRow(qPrintable(file)) << file << false;
            // A stray test program does not make it a finished app.
            QTest::newRow(qPrintable(file + u" with a program"_s)) << file << true;
        }
        QTest::newRow("package.json alone") << u"package.json"_s << false;
        QTest::newRow("Cargo.toml alone") << u"Cargo.toml"_s << false;
    }
    // Source code is explained and offered a Store search; never built.
    void source()
    {
        QFETCH(QString, file);
        QFETCH(bool, withProgram);
        QTemporaryDir dir;
        put(dir.path(), u"thing-2.0/"_s + file, "build instructions");
        put(dir.path(), u"thing-2.0/main.c"_s, "int main(void){return 0;}");
        if (withProgram) {
            put(dir.path(), u"thing-2.0/tests/helper"_s, elf, true);
            put(dir.path(), u"thing-2.0/thing"_s, elf, true);
        }
        const QString archive = dir.path() + u"/thing-2.0.tar.gz"_s;
        QVERIFY(pack(dir.path(), u"thing-2.0"_s, archive, u"--gzip"_s));
        const FileInfo::Info info = FileInfo::read(archive, Kind::FilesArchive);
        QCOMPARE(info.kind, Kind::SourceArchive);
        QCOMPARE(info.searchQuery, u"Thing"_s);
        QVERIFY(info.exePath.isEmpty());
    }

    // A finished app can carry a package.json for its own use.
    void packageJsonWithProgramIsApp()
    {
        QTemporaryDir dir;
        put(dir.path(), u"viewer-1.0/package.json"_s, "{}");
        put(dir.path(), u"viewer-1.0/viewer"_s, elf, true);
        const QString archive = dir.path() + u"/viewer.tar.gz"_s;
        QVERIFY(pack(dir.path(), u"viewer-1.0"_s, archive, u"--gzip"_s));
        QCOMPARE(FileInfo::read(archive, Kind::FilesArchive).kind, Kind::AppArchive);
    }

    // A build file deep in the data of a finished app does not make it source.
    void deepBuildFileIsApp()
    {
        QTemporaryDir dir;
        put(dir.path(), u"studio-5.0/studio"_s, elf, true);
        put(dir.path(), u"studio-5.0/share/templates/Makefile"_s, "all:");
        const QString archive = dir.path() + u"/studio.tar.gz"_s;
        QVERIFY(pack(dir.path(), u"studio-5.0"_s, archive, u"--gzip"_s));
        QCOMPARE(FileInfo::read(archive, Kind::FilesArchive).kind, Kind::AppArchive);
    }

    void dataArchive()
    {
        QTemporaryDir dir;
        put(dir.path(), u"photos-2024/a.jpg"_s, "x");
        put(dir.path(), u"photos-2024/notes.txt"_s, "y");
        put(dir.path(), u"photos-2024/script.sh"_s, "#!/bin/sh\n", true);
        const QString archive = dir.path() + u"/photos-2024.tar.gz"_s;
        QVERIFY(pack(dir.path(), u"photos-2024"_s, archive, u"--gzip"_s));
        const FileInfo::Info info = FileInfo::read(archive, Kind::FilesArchive);
        QCOMPARE(info.kind, Kind::FilesArchive);
        QVERIFY(info.exePath.isEmpty());
        QVERIFY(info.searchQuery.isEmpty());
    }

    void notAnArchive()
    {
        QTemporaryDir dir;
        put(dir.path(), u"plain.txt"_s, "hello");
        QCOMPARE(FileInfo::detect(dir.path() + u"/plain.txt"_s), Kind::Unknown);
    }

    void versions()
    {
        QVERIFY(FileInfo::compareVersions(u"1.10"_s, u"1.9"_s) > 0);
        QVERIFY(FileInfo::compareVersions(u"1.2"_s, u"1.2.1"_s) < 0);
        QCOMPARE(FileInfo::compareVersions(u"2.0"_s, u"2.0"_s), 0);
        QCOMPARE(FileInfo::compareVersions(QString(), u"2.0"_s), 0);
    }

    void installedLookup()
    {
        QTemporaryDir dir;
        const QString apps = dir.path() + u"/Applications"_s;
        const QString menu = dir.path() + u"/menu"_s;
        QDir().mkpath(apps + u"/coolapp"_s);
        QDir().mkpath(menu);
        auto entry = [&](const QString &slug, const QString &kind, const QString &path) {
            put(menu, u"@DISTRO_ID@-app-"_s + slug + u".desktop"_s,
                (u"[Desktop Entry]\nType=Application\nName=X\nX-@DISTRO_BRAND@-Local-Kind="_s + kind + u"\nX-@DISTRO_BRAND@-Local-Path="_s + path
                 + u"\nX-@DISTRO_BRAND@-Local-Version=1.2\n"_s).toUtf8());
        };
        entry(u"coolapp"_s, u"folder"_s, apps + u"/coolapp"_s);
        const FileInfo::Installed found = FileInfo::findInstalled(menu, apps, u"coolapp"_s);
        QCOMPARE(found.folder, apps + u"/coolapp"_s);
        QCOMPARE(found.version, u"1.2"_s);
        QVERIFY(FileInfo::findInstalled(menu, apps, u"other"_s).folder.isEmpty());
        // An AppImage entry, or a folder outside Applications, is never replaced.
        entry(u"single"_s, u"appimage"_s, apps + u"/coolapp"_s);
        QVERIFY(FileInfo::findInstalled(menu, apps, u"single"_s).folder.isEmpty());
        QDir().mkpath(dir.path() + u"/elsewhere"_s);
        entry(u"away"_s, u"folder"_s, dir.path() + u"/elsewhere"_s);
        QVERIFY(FileInfo::findInstalled(menu, apps, u"away"_s).folder.isEmpty());
        entry(u"deep"_s, u"folder"_s, apps + u"/coolapp/../../elsewhere"_s);
        QVERIFY(FileInfo::findInstalled(menu, apps, u"deep"_s).folder.isEmpty());
    }

    void downloadedFromTheInternet()
    {
        QTemporaryDir dir;
        const QString downloads = dir.path() + u"/Downloads"_s;
        put(dir.path(), u"Downloads/a.tar.gz"_s, "x");
        put(dir.path(), u"Documents/b.tar.gz"_s, "x");
        QVERIFY(FileInfo::cameFromInternet(downloads + u"/a.tar.gz"_s, downloads));
        QVERIFY(!FileInfo::cameFromInternet(dir.path() + u"/Documents/b.tar.gz"_s, downloads));
    }
};

QTEST_GUILESS_MAIN(ArchiveKindCheck)
#include "archivekindcheck.moc"
