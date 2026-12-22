// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "storageparse.h"

#include <QTest>

using namespace Qt::StringLiterals;

class StorageParseTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void drives()
    {
        const QByteArray json = R"({"blockdevices":[
          {"name":"sda","type":"disk","size":512110190592,"model":"Samsung SSD 860","vendor":"ATA     ","rm":false,"hotplug":false,"fstype":null,"label":null,"mountpoints":[null],"fsused":null,
           "children":[
             {"name":"sda1","type":"part","size":536870912,"fstype":"vfat","label":null,"mountpoints":["/boot/efi"],"fsused":"6291456"},
             {"name":"sda2","type":"part","size":511000000000,"fstype":"ext4","label":"root","mountpoints":["/"],"fsused":"100000000000"}]},
          {"name":"sdb","type":"disk","size":16000000000,"model":"Flash Disk","vendor":"Generic","rm":true,"hotplug":true,"fstype":null,"label":null,"mountpoints":[null],"fsused":null,
           "children":[{"name":"sdb1","type":"part","size":16000000000,"fstype":"exfat","label":"STICK","mountpoints":["/run/media/a/STICK"],"fsused":"4000000000"}]},
          {"name":"loop0","type":"loop","size":1000,"mountpoints":["/snap"]},
          {"name":"zram0","type":"disk","size":4000000000,"model":null,"mountpoints":["[SWAP]"]},
          {"name":"vda","type":"disk","size":8000000000,"model":null,"mountpoints":[null],"children":[]}]})";
        const QVariantList drives = StoragePlan::parseDrives(json);
        QCOMPARE(drives.size(), 3);
        // The system disk comes first and has no actions.
        QCOMPARE(drives.at(0).toMap().value(u"name"_s).toString(), u"sda"_s);
        QVERIFY(drives.at(0).toMap().value(u"system"_s).toBool());
        QCOMPARE(drives.at(0).toMap().value(u"used"_s).toLongLong(), 6291456LL + 100000000000LL);
        QCOMPARE(drives.at(0).toMap().value(u"volumes"_s).toList().size(), 2);
        const QVariantMap stick = drives.at(1).toMap();
        QCOMPARE(stick.value(u"name"_s).toString(), u"sdb"_s);
        QVERIFY(!stick.value(u"system"_s).toBool());
        QVERIFY(stick.value(u"removable"_s).toBool());
        QVERIFY(!stick.value(u"virtual"_s).toBool());
        QVERIFY(drives.at(2).toMap().value(u"virtual"_s).toBool());
    }

    void humanSize_data()
    {
        QTest::addColumn<QString>("text");
        QTest::addColumn<qint64>("bytes");
        QTest::newRow("megabytes") << u"1.2 GB"_s << 1200000000LL;
        QTest::newRow("kilobytes") << u"340 kB"_s << 340000LL;
        QTest::newRow("bytes") << u"12 bytes"_s << 12LL;
        QTest::newRow("empty") << u""_s << 0LL;
        QTest::newRow("junk") << u"?"_s << 0LL;
    }
    void humanSize()
    {
        QFETCH(QString, text);
        QFETCH(qint64, bytes);
        QCOMPARE(StoragePlan::parseHumanSize(text), bytes);
    }

    void flatpak()
    {
        const QVariantList apps = StoragePlan::parseFlatpakList("io.gitlab.librewolf-community\tLibreWolf\t345.6 MB\tsystem\norg.foo.Bar\t\t12 kB\tuser\n\n");
        QCOMPARE(apps.size(), 2);
        QCOMPARE(apps.at(0).toMap().value(u"appSize"_s).toLongLong(), 345600000LL);
        QCOMPARE(apps.at(0).toMap().value(u"installation"_s).toString(), u"system"_s);
        // No name: the id stands in for it.
        QCOMPARE(apps.at(1).toMap().value(u"name"_s).toString(), u"org.foo.Bar"_s);
    }

    void debs()
    {
        const QByteArray packages = "vlc\t4096\tmedia player\nlibfoo\t100\tlibrary\nselvara-shell\t900\tshell\n";
        const QByteArray owners = "vlc: /usr/share/applications/vlc.desktop\nselvara-shell, other:amd64: /usr/share/applications/x.desktop\n";
        const QVariantList apps = StoragePlan::parseDebApps(packages, owners);
        QCOMPARE(apps.size(), 2);
        QCOMPARE(apps.at(0).toMap().value(u"appSize"_s).toLongLong(), 4096LL * 1024);
        QVERIFY(apps.at(0).toMap().value(u"removable"_s).toBool());
        // Our own packages are listed but not offered for removal.
        QVERIFY(!apps.at(1).toMap().value(u"removable"_s).toBool());
    }

    void desktopEntries()
    {
        const QByteArray entry = "[Desktop Entry]\nType=Application\nName=LibreWolf\nName[it]=LibreWolf\n"
                                 "Exec=env LIBREWOLF=1 \"/home/a/Applications/LibreWolf/LibreWolf\" %U\n"
                                 "Icon=librewolf\nNoDisplay=true\n";
        const QVariantMap parsed = StoragePlan::parseDesktopEntry(entry);
        QCOMPARE(parsed.value(u"name"_s).toString(), u"LibreWolf"_s);
        QCOMPARE(parsed.value(u"icon"_s).toString(), u"librewolf"_s);
        QVERIFY(parsed.value(u"hidden"_s).toBool());
        QCOMPARE(parsed.value(u"program"_s).toString(), u"/home/a/Applications/LibreWolf/LibreWolf"_s);
    }

    void programs_data()
    {
        QTest::addColumn<QString>("exec");
        QTest::addColumn<QString>("program");
        QTest::newRow("plain") << u"firefox %U"_s << u"firefox"_s;
        QTest::newRow("quoted") << u"\"/opt/App/App\" --flag"_s << u"/opt/App/App"_s;
        QTest::newRow("env") << u"env A=B /usr/bin/app %f"_s << u"/usr/bin/app"_s;
        QTest::newRow("empty") << u""_s << u""_s;
    }
    void programs()
    {
        QFETCH(QString, exec);
        QFETCH(QString, program);
        QCOMPARE(StoragePlan::execProgram(exec), program);
    }

    void kinds_data()
    {
        QTest::addColumn<QString>("path");
        QTest::addColumn<QString>("kind");
        QTest::newRow("flatpak") << u"flatpak"_s << u"flatpak"_s;
        QTest::newRow("flatpak-path") << u"/home/a/.local/share/flatpak/exports/bin/org.x.App"_s << u"flatpak"_s;
        QTest::newRow("system") << u"/usr/bin/vlc"_s << u"system"_s;
        QTest::newRow("system-name") << u"vlc"_s << u"system"_s;
        QTest::newRow("snap") << u"/snap/bin/foo"_s << u"system"_s;
        QTest::newRow("appimage") << u"/home/a/Applications/Foo.AppImage"_s << u"appimage"_s;
        QTest::newRow("opt") << u"/opt/Foo/foo"_s << u"archive"_s;
        QTest::newRow("home") << u"/home/a/Applications/Foo/foo"_s << u"archive"_s;
        QTest::newRow("unknown") << u"/tmp/x/foo"_s << QString();
        QTest::newRow("empty") << QString() << QString();
    }
    void kinds()
    {
        QFETCH(QString, path);
        QFETCH(QString, kind);
        QCOMPARE(StoragePlan::kindOfProgram(path), kind);
    }

    void installRoots_data()
    {
        QTest::addColumn<QString>("program");
        QTest::addColumn<QString>("root");
        const QString home = u"/home/a"_s;
        QTest::newRow("appimage") << home + u"/Applications/Foo.AppImage"_s << home + u"/Applications/Foo.AppImage"_s;
        QTest::newRow("applications") << home + u"/Applications/Foo/foo"_s << home + u"/Applications/Foo"_s;
        QTest::newRow("local-opt") << home + u"/.local/opt/Foo/bin/foo"_s << home + u"/.local/opt/Foo"_s;
        QTest::newRow("local-bin") << home + u"/.local/bin/foo"_s << home + u"/.local/bin/foo"_s;
        QTest::newRow("opt") << u"/opt/Foo/bin/foo"_s << u"/opt/Foo"_s;
        // Measuring the folder would count the person's own files.
        QTest::newRow("home-itself") << home + u"/foo"_s << home + u"/foo"_s;
        QTest::newRow("documents") << home + u"/Documents/foo"_s << home + u"/Documents/foo"_s;
        QTest::newRow("own-folder") << home + u"/Tools/foo"_s << home + u"/Tools"_s;
    }
    void installRoots()
    {
        QFETCH(QString, program);
        QFETCH(QString, root);
        QCOMPARE(StoragePlan::installRoot(program, u"/home/a"_s), root);
    }

    void folders()
    {
        const QVariantList flatpak = StoragePlan::appFolders(u"/home/a"_s, u"flatpak"_s, {u"org.x.App"_s});
        QCOMPARE(flatpak.size(), 2);
        QCOMPARE(flatpak.at(0).toMap().value(u"path"_s).toString(), u"/home/a/.var/app/org.x.App"_s);
        QVERIFY(flatpak.at(0).toMap().value(u"nested"_s).toBool());
        QVERIFY(!flatpak.at(0).toMap().value(u"clearable"_s).toBool());
        // Only the cache may be emptied.
        QCOMPARE(flatpak.at(1).toMap().value(u"path"_s).toString(), u"/home/a/.var/app/org.x.App/cache"_s);
        QVERIFY(flatpak.at(1).toMap().value(u"clearable"_s).toBool());

        const QVariantList deb = StoragePlan::appFolders(u"/home/a"_s, u"deb"_s, {u"org.videolan.VLC"_s, u"vlc"_s, u"org.videolan.VLC"_s});
        QCOMPARE(deb.size(), 4);
        QCOMPARE(deb.at(0).toMap().value(u"path"_s).toString(), u"/home/a/.config/org.videolan.VLC"_s);
        QCOMPARE(deb.at(1).toMap().value(u"path"_s).toString(), u"/home/a/.cache/org.videolan.VLC"_s);
        QCOMPARE(deb.at(2).toMap().value(u"path"_s).toString(), u"/home/a/.config/vlc"_s);

        // A name with a slash or a leading dot is never a folder of its own.
        QVERIFY(StoragePlan::appFolders(u"/home/a"_s, u"deb"_s, {u"../x"_s, u".config"_s, u""_s}).isEmpty());
        QVERIFY(StoragePlan::appFolders(u"/home/a"_s, u"flatpak"_s, {}).isEmpty());
        QVERIFY(StoragePlan::appFolders(u"/home/a"_s, u"unknown"_s, {u"x"_s}).isEmpty());
    }

    void sorting()
    {
        QVariantList apps{
            QVariantMap{{u"name"_s, u"small"_s}, {u"appSize"_s, 10}, {u"dataSize"_s, 0}, {u"cacheSize"_s, 0}},
            QVariantMap{{u"name"_s, u"big"_s}, {u"appSize"_s, 100}, {u"dataSize"_s, 50}, {u"cacheSize"_s, 25}},
            QVariantMap{{u"name"_s, u"middle"_s}, {u"appSize"_s, 50}, {u"dataSize"_s, 25}, {u"cacheSize"_s, 0}},
            QVariantMap{{u"name"_s, u"also big"_s}, {u"appSize"_s, 175}, {u"dataSize"_s, 0}, {u"cacheSize"_s, 0}},
        };
        const QVariantList sorted = StoragePlan::sortApps(apps);
        QCOMPARE(sorted.at(0).toMap().value(u"total"_s).toLongLong(), 175LL);
        // The same size: by name, so the list never jumps about.
        QCOMPARE(sorted.at(0).toMap().value(u"name"_s).toString(), u"also big"_s);
        QCOMPARE(sorted.at(1).toMap().value(u"name"_s).toString(), u"big"_s);
        QCOMPARE(sorted.at(2).toMap().value(u"total"_s).toLongLong(), 75LL);
        QCOMPARE(sorted.at(3).toMap().value(u"name"_s).toString(), u"small"_s);
    }

    void search()
    {
        const QVariantMap app{{u"name"_s, u"LibreWolf"_s}, {u"id"_s, u"io.gitlab.librewolf-community"_s}, {u"kindText"_s, u"From Flathub"_s}};
        QVERIFY(StoragePlan::matchesSearch(app, QString()));
        QVERIFY(StoragePlan::matchesSearch(app, u"  "_s));
        QVERIFY(StoragePlan::matchesSearch(app, u"libre"_s));
        QVERIFY(StoragePlan::matchesSearch(app, u"FLATHUB"_s));
        QVERIFY(StoragePlan::matchesSearch(app, u"community"_s));
        QVERIFY(!StoragePlan::matchesSearch(app, u"gimp"_s));
    }

    void flatpakSources()
    {
        const QVariantList apps = StoragePlan::parseFlatpakList("org.x.App\tApp\t1.0 GB\tsystem\tflathub\n");
        QCOMPARE(apps.size(), 1);
        QCOMPARE(apps.at(0).toMap().value(u"origin"_s).toString(), u"flathub"_s);
    }

    void debsWithStore()
    {
        const QByteArray packages = "vlc\t4096\tplayer\nplain\t100\tprogram\n";
        const QByteArray owners = "vlc: /usr/share/applications/vlc.desktop\nplain: /usr/share/applications/plain.desktop\n";
        const QByteArray store = "vlc: /usr/share/metainfo/vlc.metainfo.xml\n";
        const QVariantList apps = StoragePlan::parseDebApps(packages, owners, store);
        QCOMPARE(apps.size(), 2);
        QVERIFY(apps.at(0).toMap().value(u"fromStore"_s).toBool());
        QVERIFY(!apps.at(1).toMap().value(u"fromStore"_s).toBool());
        QCOMPARE(apps.at(0).toMap().value(u"desktopId"_s).toString(), u"vlc"_s);
        QCOMPARE(apps.at(0).toMap().value(u"ids"_s).toStringList(), QStringList{u"vlc"_s});
        QCOMPARE(apps.at(1).toMap().value(u"ids"_s).toStringList(), QStringList{u"plain"_s});
    }

    void sizes()
    {
        const QString text = StoragePlan::formatSize(1536LL * 1024 * 1024);
        QVERIFY2(text.contains(u"GB"_s) || text.contains(u"MB"_s), qPrintable(text));
        QVERIFY(!text.isEmpty());
    }

    void virtualDisks()
    {
        QVERIFY(StoragePlan::isVirtualDisk(u"vda"_s, {}, {}));
        QVERIFY(StoragePlan::isVirtualDisk(u"sda"_s, u"QEMU HARDDISK"_s, {}));
        QVERIFY(!StoragePlan::isVirtualDisk(u"nvme0n1"_s, u"Samsung SSD 980"_s, {}));
    }

    // What the page may never act on: the disk the system runs from, and any
    // disk holding a folder the system or the person needs.
    void protectedMounts_data()
    {
        QTest::addColumn<QString>("mountpoint");
        QTest::addColumn<bool>("protectedPath");
        QTest::newRow("root") << u"/"_s << true;
        QTest::newRow("boot") << u"/boot/efi"_s << true;
        QTest::newRow("usr") << u"/usr"_s << true;
        QTest::newRow("var") << u"/var/lib/libvirt"_s << true;
        QTest::newRow("home") << u"/home/davide"_s << true;
        QTest::newRow("run") << u"/run/live/medium"_s << true;
        // udisks2 mounts removable media under /media on this system: a
        // stick there is not a system path, or nothing could be done to it.
        QTest::newRow("media") << u"/media/davide/STICK"_s << false;
        QTest::newRow("swap") << u"[SWAP]"_s << true;
        QTest::newRow("stick") << u"/run/media/davide/STICK"_s << false;
        QTest::newRow("runtime") << u"/run/user/1000"_s << false;
        QTest::newRow("data") << u"/mnt/backup"_s << false;
        QTest::newRow("nothing") << QString() << false;
    }
    void protectedMounts()
    {
        QFETCH(QString, mountpoint);
        QFETCH(bool, protectedPath);
        QCOMPARE(StoragePlan::isProtectedMountPoint(mountpoint), protectedPath);
    }

    // A disk holding the person's home is not the system disk, but the page
    // acts on neither; a stick under /run/media keeps every action.
    void driveActions_data()
    {
        QTest::addColumn<QByteArray>("disk");
        QTest::addColumn<bool>("system");
        QTest::addColumn<bool>("readOnly");
        QTest::addColumn<bool>("mayFormat");
        QTest::newRow("system") << QByteArray(R"({"name":"sda","type":"disk","size":500000000000,"model":"SSD","rm":false,
             "children":[{"name":"sda1","type":"part","size":1000000,"fstype":"vfat","mountpoints":["/boot/efi"]},
                         {"name":"sda2","type":"part","size":400000000000,"fstype":"ext4","mountpoints":["/"]}]})")
                                << true << true << false;
        // One partition mounted in two places: the first is a data folder, the
        // second is the root of the system. Both are looked at.
        QTest::newRow("two-mounts") << QByteArray(R"({"name":"sdb","type":"disk","size":100000000000,"model":"Data",
             "children":[{"name":"sdb1","type":"part","size":100000000000,"fstype":"btrfs","mountpoints":["/mnt/x","/"]}]})")
                                    << true << true << false;
        QTest::newRow("home") << QByteArray(R"({"name":"sdc","type":"disk","size":2000000000000,"model":"Data",
             "children":[{"name":"sdc1","type":"part","size":2000000000000,"fstype":"ext4","mountpoints":["/home"]}]})")
                              << false << true << false;
        QTest::newRow("swap") << QByteArray(R"({"name":"sdd","type":"disk","size":8000000000,"model":"Old",
             "children":[{"name":"sdd1","type":"part","size":8000000000,"fstype":"swap","mountpoints":["[SWAP]"]}]})")
                              << true << true << false;
        QTest::newRow("stick") << QByteArray(R"({"name":"sde","type":"disk","size":16000000000,"model":"Flash Disk","rm":true,
             "children":[{"name":"sde1","type":"part","size":16000000000,"fstype":"exfat","mountpoints":["/run/media/a/STICK"]}]})")
                               << false << false << true;
        QTest::newRow("blank") << QByteArray(R"({"name":"sdf","type":"disk","size":16000000000,"model":"New","rm":true,"children":[]})")
                               << false << false << false;
        QTest::newRow("dvd") << QByteArray(R"({"name":"sr0","type":"rom","size":4700000000,"model":"DVD-RW","children":[]})")
                             << false << false << false;
    }
    void driveActions()
    {
        QFETCH(QByteArray, disk);
        QFETCH(bool, system);
        QFETCH(bool, readOnly);
        QFETCH(bool, mayFormat);
        const QVariantList drives = StoragePlan::parseDrives("{\"blockdevices\":[" + disk + "]}");
        QCOMPARE(drives.size(), 1);
        const QVariantMap drive = drives.at(0).toMap();
        QCOMPARE(drive.value(u"system"_s).toBool(), system);
        QCOMPARE(drive.value(u"readOnly"_s).toBool(), readOnly);
        QCOMPARE(StoragePlan::mayFormatDrive(drive), mayFormat);
        // Nothing that may not be formatted may be unmounted or taken out.
        QVERIFY(StoragePlan::mayActOnDrive(drive) || !mayFormat);
    }
};

QTEST_GUILESS_MAIN(StorageParseTest)
#include "storageparsetest.moc"
