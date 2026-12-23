// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

// The test writes fixtures from plain literals.
#undef QT_NO_CAST_FROM_ASCII

#include "core/bookmarks.h"
#include "core/browserimport.h"
#include "core/folderimport.h"
#include "core/fsutil.h"
#include "core/inspector.h"
#include "core/pickmodel.h"
#include "core/selection.h"
#include "core/wifi.h"

#include <QDir>
#include <QFile>
#include <QSignalSpy>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTemporaryDir>
#include <QCryptographicHash>
#include <QtTest>

#include <signal.h>
#include <sys/resource.h>
#include <unistd.h>

using namespace Migration;
using namespace Qt::StringLiterals;

namespace
{

void write(const QString &path, const QByteArray &data)
{
    QDir().mkpath(QFileInfo(path).path());
    QFile file(path);
    QVERIFY2(file.open(QIODevice::WriteOnly), qPrintable(path));
    file.write(data);
}

void makePlaces(const QString &path)
{
    QDir().mkpath(QFileInfo(path).path());
    {
        QSqlDatabase db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), QStringLiteral("fixture"));
        db.setDatabaseName(path);
        QVERIFY(db.open());
        QSqlQuery q(db);
        QVERIFY(q.exec("CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT)"));
        QVERIFY(q.exec("CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER, position INTEGER, title TEXT, dateAdded INTEGER, guid TEXT)"));
        QVERIFY(q.exec("INSERT INTO moz_places VALUES (1, 'https://example.org/'), (2, 'https://debian.org/'), (3, 'place:sort=8')"));
        QVERIFY(q.exec("INSERT INTO moz_bookmarks VALUES (1,2,NULL,0,0,'',0,'root________'), (2,2,NULL,1,0,'menu','0','menu________'),"
                       "(3,2,NULL,1,1,'toolbar',0,'toolbar_____'), (4,2,NULL,1,2,'other',0,'unfiled_____'),"
                       "(5,1,1,3,0,'Example',1700000000000000,'a'), (6,2,NULL,3,1,'Linux',0,'b'), (7,1,2,6,0,'Debian & co',0,'c'),"
                       "(8,1,3,4,0,'Query',0,'d')"));
    }
    QSqlDatabase::removeDatabase(QStringLiteral("fixture"));
}

}

class CoreTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void findsSystemsAndHomes();
    void foldersAndBrowsers();
    void wifiKeyfiles();
    void copyKeepsExisting();
    void sizeScan();
    void copyAvoidsLoops();
    void browserImport();
    void apps();
    void selectionRules();
    void selectionSizes();
    void listingRules();
    void copyLeavesOut();
    void pickModelTree();
    void rootSizesArriveWithoutReset();
    void freeSpaceFollowsDisk();
    void clearingSearchRestoresTree();
    void tickedRootCounts();
    void newSystemStartsEmpty();
    void importCopiesOnlyWhatIsChosen();
    void importRecordsUnreadable();
    void importRecordsWriteFailure();
    void importStopsAndSaysWhatWasNotReached();
};

void CoreTest::findsSystemsAndHomes()
{
    QTemporaryDir dir;
    const QString top = dir.path() + u"/top";
    write(top + u"/@/etc/os-release", "PRETTY_NAME=\"Fedora Linux 41\"\nNAME=Fedora\n");
    write(top + u"/@/etc/fstab", "UUID=abcd / btrfs subvol=@ 0 0\nUUID=ABCD /home btrfs subvol=/@home,compress=zstd 0 0\n");
    write(top + u"/@home/anna/.bashrc", "x");
    QDir().mkpath(top + u"/@home/lost+found");
    write(dir.path() + u"/ext/etc/os-release", "NAME=\"Ubuntu\"\nVERSION_ID=\"24.04\"\n");
    write(dir.path() + u"/ext/home/marco/.config/a", "x");
    write(dir.path() + u"/plain/data.txt", "x");
    OpenDisk btrfs;
    btrfs.mountPoint = top;
    btrfs.uuid = QStringLiteral("abcd");
    btrfs.type = QStringLiteral("btrfs");
    OpenDisk ext;
    ext.mountPoint = dir.path() + u"/ext";
    ext.type = QStringLiteral("ext4");
    OpenDisk plain;
    plain.mountPoint = dir.path() + u"/plain";
    plain.type = QStringLiteral("ext4");
    // A Btrfs disk whose fstab names a disk that is not there: the @home
    // subvolume next to the root one is used.
    write(dir.path() + u"/odd/@/etc/os-release", "NAME=Odd\nVERSION_ID=1\n");
    write(dir.path() + u"/odd/@/etc/fstab", "UUID=9999 /home btrfs subvol=@home 0 0\n");
    write(dir.path() + u"/odd/@home/zoe/.bashrc", "x");
    OpenDisk odd;
    odd.mountPoint = dir.path() + u"/odd";
    odd.uuid = QStringLiteral("other");
    odd.type = QStringLiteral("btrfs");
    // Nothing found at all: the page can say where the files should have been.
    write(dir.path() + u"/lost/@/etc/os-release", "NAME=Lost\nVERSION_ID=1\n");
    write(dir.path() + u"/lost/@/etc/fstab", "UUID=8888 /home ext4 defaults 0 0\n");
    OpenDisk lost;
    lost.mountPoint = dir.path() + u"/lost";
    lost.type = QStringLiteral("btrfs");
    const auto more = findSystems({odd, lost});
    QCOMPARE(more.size(), 2);
    QCOMPARE(more[0].users.size(), 1);
    QCOMPARE(more[0].users[0].name, QStringLiteral("zoe"));
    QVERIFY(!more[0].homeMissing);
    QVERIFY(more[1].users.isEmpty());
    QVERIFY(more[1].homeMissing);
    const auto systems = findSystems({btrfs, ext, plain});
    QCOMPARE(systems.size(), 2);
    QCOMPARE(systems[0].name, QStringLiteral("Fedora Linux 41"));
    QCOMPARE(systems[0].users.size(), 1);
    QCOMPARE(systems[0].users[0].name, QStringLiteral("anna"));
    QCOMPARE(systems[1].name, QStringLiteral("Ubuntu 24.04"));
    QCOMPARE(systems[1].users[0].name, QStringLiteral("marco"));
}

void CoreTest::foldersAndBrowsers()
{
    QTemporaryDir dir;
    const QString home = dir.path();
    write(home + u"/.config/user-dirs.dirs", "XDG_DOCUMENTS_DIR=\"$HOME/Documenti\"\nXDG_PICTURES_DIR=\"$HOME/../etc\"\n");
    write(home + u"/Documenti/a.txt", "hello");
    write(home + u"/Pictures/p.png", "png");
    write(home + u"/Music/.hidden", "m");
    QDir().mkpath(home + u"/Videos");
    const auto folders = homeFolders(home);
    QStringList keys;
    for (const auto &folder : folders) {
        keys << folder.key;
    }
    QCOMPARE(keys, QStringList({QStringLiteral("documents"), QStringLiteral("pictures"), QStringLiteral("music")}));

    const QString profile = home + u"/.mozilla/firefox/abc.default";
    write(home + u"/.mozilla/firefox/profiles.ini", "[Profile0]\nName=default\nIsRelative=1\nPath=abc.default\nDefault=1\n");
    makePlaces(profile + u"/places.sqlite");
    write(profile + u"/logins.json", "{\"logins\":[{\"id\":1},{\"id\":2}]}");
    write(profile + u"/key4.db", "key");
    write(profile + u"/extensions.json", "{\"addons\":[{\"id\":\"a@b\",\"type\":\"extension\",\"location\":\"app-profile\",\"defaultLocale\":{\"name\":\"Ad Block\"}}]}");
    write(profile + u"/extensions/a@b.xpi", "zip");
    write(home + u"/.config/google-chrome/Default/Preferences", "{}");
    write(home + u"/.config/google-chrome/Default/Bookmarks",
          "{\"roots\":{\"bookmark_bar\":{\"type\":\"folder\",\"name\":\"Bar\",\"children\":[{\"type\":\"url\",\"name\":\"Qt\",\"url\":\"https://qt.io/\",\"date_added\":\"13300000000000000\"}]},"
          "\"other\":{\"type\":\"folder\",\"name\":\"Other\",\"children\":[]}}}");
    write(home + u"/.config/google-chrome/Default/Extensions/idid/1.0/manifest.json", "{\"name\":\"__MSG_appName__\",\"default_locale\":\"en\"}");
    write(home + u"/.config/google-chrome/Default/Extensions/idid/1.0/_locales/en/messages.json", "{\"appName\":{\"message\":\"Dark Mode\"}}");
    const auto browsers = browserProfiles(home);
    QCOMPARE(browsers.size(), 2);
    QCOMPARE(browsers[0].app, QStringLiteral("Firefox"));
    QCOMPARE(browsers[0].bookmarks, 2);
    QCOMPARE(browsers[0].passwords, 2);
    QVERIFY(browsers[0].passwordsMovable);
    QCOMPARE(browsers[0].extensions, QStringList{QStringLiteral("Ad Block")});
    QCOMPARE(browsers[1].app, QStringLiteral("Google Chrome"));
    QCOMPARE(browsers[1].bookmarks, 1);
    QVERIFY(!browsers[1].passwordsMovable);
    QCOMPARE(browsers[1].extensions, QStringList{QStringLiteral("Dark Mode")});
    const QByteArray html = netscapeHtml(firefoxBookmarks(profile));
    QVERIFY(html.contains("PERSONAL_TOOLBAR_FOLDER"));
    QVERIFY(html.contains("Debian &amp; co"));
    QVERIFY(!html.contains("place:"));
}

void CoreTest::wifiKeyfiles()
{
    WifiNetwork n;
    QVERIFY(parseWifiKeyfile("[connection]\nid=Home\ntype=wifi\n\n[wifi]\nssid=Home Net\nmode=infrastructure\n\n[wifi-security]\nkey-mgmt=wpa-psk\npsk=secret pass\n", &n));
    QCOMPARE(n.name, QStringLiteral("Home Net"));
    QCOMPARE(n.psk, QStringLiteral("secret pass"));
    QVERIFY(n.problem.isEmpty());
    QCOMPARE(wifiSettings(n).value(QStringLiteral("802-11-wireless-security")).value(QStringLiteral("psk")).toString(), QStringLiteral("secret pass"));
    WifiNetwork bytes;
    QVERIFY(parseWifiKeyfile("[connection]\ntype=wifi\n[wifi]\nssid=72;105;\n", &bytes));
    QCOMPARE(bytes.name, QStringLiteral("Hi"));
    WifiNetwork eap;
    QVERIFY(parseWifiKeyfile("[connection]\ntype=wifi\n[wifi]\nssid=Uni\n[wifi-security]\nkey-mgmt=wpa-eap\n[802-1x]\neap=peap;\n", &eap));
    QCOMPARE(eap.problem, QStringLiteral("enterprise"));
    WifiNetwork nopass;
    QVERIFY(parseWifiKeyfile("[connection]\ntype=wifi\n[wifi]\nssid=X\n[wifi-security]\nkey-mgmt=wpa-psk\npsk-flags=1\n", &nopass));
    QCOMPARE(nopass.problem, QStringLiteral("nopassword"));
    WifiNetwork vpn;
    QVERIFY(!parseWifiKeyfile("[connection]\ntype=vpn\n", &vpn));
}

void CoreTest::copyKeepsExisting()
{
    QTemporaryDir dir;
    write(dir.path() + u"/src/a/one.txt", "1");
    write(dir.path() + u"/src/two.txt", "22");
    QVERIFY(QFile::link(QStringLiteral("two.txt"), dir.path() + u"/src/link"));
    write(dir.path() + u"/dst/two.txt", "keep");
    qint64 seen = 0;
    const CopyResult result = copyTree(dir.path() + u"/src", dir.path() + u"/dst", [&](qint64 n) { seen += n; });
    QCOMPARE(result.files, 1);
    QCOMPARE(result.skipped, 1);
    QCOMPARE(QFile(dir.path() + u"/dst/two.txt").size(), 4);
    QVERIFY(QFile::exists(dir.path() + u"/dst/a/one.txt"));
    QCOMPARE(treeSize(dir.path() + u"/src").files, 2);
}

void CoreTest::sizeScan()
{
    QTemporaryDir dir;
    const QString root = dir.path() + u"/home";
    write(root + u"/docs/a.bin", QByteArray(100000, 'a'));
    const qint64 one = treeSize(root).bytes;
    QVERIFY(one >= 100000);
    QCOMPARE(treeSize(root).files, 1);

    // A link to the parent (a loop) and a link to a big outside folder.
    write(dir.path() + u"/outside/big.bin", QByteArray(500000, 'b'));
    QVERIFY(QFile::link(root, root + u"/docs/loop"));
    QVERIFY(QFile::link(dir.path() + u"/outside", root + u"/docs/out"));
    QCOMPARE(treeSize(root).bytes, one);
    QCOMPARE(treeSize(root).files, 1);

    // Snapshot-like duplicates of the whole tree.
    for (const QString name : {QStringLiteral(".snapshots"), QStringLiteral("@snapshots"), QStringLiteral("timeshift")}) {
        write(root + u'/' + name + u"/1/docs/a.bin", QByteArray(100000, 'a'));
    }
    QCOMPARE(treeSize(root).bytes, one);

    // Hard links count once.
    QVERIFY(::link(QFile::encodeName(root + u"/docs/a.bin").constData(), QFile::encodeName(root + u"/docs/a2.bin").constData()) == 0);
    QCOMPARE(treeSize(root).bytes, one);
    QCOMPARE(treeSize(root).files, 1);

    // Copying reads the logical content, including holes in sparse files.
    QFile sparse(root + u"/sparse.bin");
    QVERIFY(sparse.open(QIODevice::WriteOnly));
    QVERIFY(sparse.resize(50'000'000));
    sparse.close();
    QCOMPARE(treeSize(root).bytes, one + 50'000'000);

    // The destination under the source is left out.
    write(root + u"/Imported from Mac/x.bin", QByteArray(200000, 'c'));
    write(root + u"/Imported from Mac 2/x.bin", QByteArray(200000, 'c'));
    QVERIFY(treeSize(root).bytes > one + 300000);
    QCOMPARE(treeSize(root, nullptr, {root + u"/Imported from Mac"}).bytes, one + 50'000'000);
    QVERIFY(treeSize(root, nullptr, {root + u"/Imported from Mac"}).bytes == treeSize(root, nullptr, {root + u"/Imported from Mac"}).bytes);
    QCOMPARE(treeSize(root, nullptr, {root + u"/Imported from Mac"}).files, 2);

    QVERIFY(isSnapshotFolder(QStringLiteral(".snapshots")));
    QVERIFY(!isSnapshotFolder(QStringLiteral("Documents")));

    // Another mounted disk is not entered: /dev/shm is a mount inside /dev.
    const QString shm = QStringLiteral("/dev/shm/selvara-sizescan-test");
    QDir().mkpath(shm);
    QFile big(shm + u"/big.bin");
    if (big.open(QIODevice::WriteOnly) && big.write(QByteArray(2'000'000, 'z')) > 0) {
        big.close();
        QVERIFY(treeSize(QStringLiteral("/dev")).bytes < 1'000'000);
    }
    QDir(shm).removeRecursively();
}

void CoreTest::copyAvoidsLoops()
{
    QTemporaryDir dir;
    const QString root = dir.path() + u"/home";
    write(root + u"/docs/a.txt", "abc");
    write(root + u"/.snapshots/1/a.txt", "abc");
    QVERIFY(QFile::link(root, root + u"/docs/loop"));
    // The destination lies under the source.
    const CopyResult first = copyTree(root, root + u"/Imported", {});
    QCOMPARE(first.files, 1);
    const CopyResult second = copyTree(root, root + u"/Imported", {});
    QCOMPARE(second.failed.size(), 0);
    QVERIFY(!QFile::exists(root + u"/Imported/Imported"));
    QVERIFY(!QFile::exists(root + u"/Imported/.snapshots"));
}

void CoreTest::browserImport()
{
    QTemporaryDir dir;
    const QString src = dir.path() + u"/src";
    makePlaces(src + u"/places.sqlite");
    write(src + u"/logins.json", "{\"logins\":[{}]}");
    write(src + u"/key4.db", "key");
    write(src + u"/extensions/x@y.xpi", "zip");
    BrowserItem item;
    item.app = QStringLiteral("Firefox");
    item.profileName = QStringLiteral("default");
    item.path = src;
    item.passwords = 1;
    item.passwordsMovable = true;
    const QString home = dir.path() + u"/home";
    write(home + u"/.var/app/io.gitlab.librewolf-community/.librewolf/profiles.ini", "[Profile0]\nName=default\nIsRelative=1\nPath=x.default\nDefault=1\n");
    QDir().mkpath(home + u"/.var/app/io.gitlab.librewolf-community/.librewolf/x.default");
    const BrowserTarget target = findBrowserTarget(home);
    QCOMPARE(target.app, QStringLiteral("LibreWolf"));
    // The hash Firefox itself gave the Flatpak of LibreWolf (installs.ini).
    QCOMPARE(installHash(QStringLiteral("/app/lib/librewolf")), QStringLiteral("AA67A15BF0F93AE3"));
    const QString fallback = home + u"/Documents/imported";
    const BookmarksOutcome marks = importBookmarks({item, item}, {QStringLiteral("A"), QStringLiteral("B")}, target, fallback);
    QCOMPARE(marks.counts, QList<int>({2, 2}));
    // LibreWolf does not take bookmarks.html by itself: the file is left for
    // the person to import.
    QVERIFY(!marks.automatic);
    QVERIFY(marks.file.startsWith(fallback));
    QFile html(marks.file);
    QVERIFY(html.open(QIODevice::ReadOnly));
    const QByteArray merged = html.readAll();
    QVERIFY(merged.contains(">A</H3>") && merged.contains(">B</H3>"));
    // Firefox that was never opened takes it by itself.
    BrowserTarget firefox = target;
    firefox.app = QStringLiteral("Firefox");
    firefox.profile = home + u"/firefox-new";
    const BookmarksOutcome automatic = importBookmarks({item}, {QStringLiteral("A")}, firefox, fallback);
    QVERIFY(automatic.automatic);
    QVERIFY(QFile::exists(firefox.profile + u"/bookmarks.html"));
    QFile userJs(firefox.profile + u"/user.js");
    QVERIFY(userJs.open(QIODevice::ReadOnly));
    QVERIFY(userJs.readAll().contains("importBookmarksHTML"));
    const BrowserOutcome out = importBrowser(item, {true, true}, target, fallback);
    QCOMPARE(out.passwords, 1);
    QCOMPARE(out.extensions, 1);
    // A second run changes nothing: passwords exist, the browser was started.
    write(target.profile + u"/places.sqlite", "x");
    firefox.profile = home + u"/firefox-used";
    write(firefox.profile + u"/places.sqlite", "x");
    const BookmarksOutcome again = importBookmarks({item}, {QStringLiteral("A")}, firefox, fallback);
    QVERIFY(!again.automatic);
    QVERIFY(QFile::exists(again.file));
    QCOMPARE(importBrowser(item, {true, true}, target, fallback).passwordsSkipped, QStringLiteral("exists"));
    // The browser is open: nothing is written.
    QVERIFY(QFile::link(QStringLiteral("host:+1234"), target.profile + u"/lock"));
    QCOMPARE(importBrowser(item, {true, true}, target, fallback).blocked, QStringLiteral("running"));
    QCOMPARE(importBookmarks({item}, {QStringLiteral("A")}, target, fallback).blocked, QStringLiteral("running"));
}

void CoreTest::apps()
{
    QTemporaryDir dir;
    const QString root = dir.path();
    write(root + u"/var/lib/dpkg/status",
          "Package: gimp\nStatus: install ok installed\nArchitecture: amd64\n\n"
          "Package: libfoo\nStatus: install ok installed\nArchitecture: amd64\n\n"
          "Package: google-chrome-stable\nStatus: install ok installed\nArchitecture: amd64\n\n"
          "Package: gnome-calculator\nStatus: install ok installed\nArchitecture: amd64\n\n"
          "Package: vlc\nStatus: deinstall ok config-files\nArchitecture: amd64\n\n");
    write(root + u"/var/lib/apt/extended_states", "Package: libfoo\nArchitecture: amd64\nAuto-Installed: 1\n\n");
    write(root + u"/var/lib/dpkg/info/gimp.list", "/usr/bin/gimp\n/usr/share/applications/gimp.desktop\n");
    write(root + u"/usr/share/applications/gimp.desktop", "[Desktop Entry]\nName=GNU Image Manipulation Program\n");
    write(root + u"/var/lib/dpkg/info/google-chrome-stable:amd64.list", "/usr/share/applications/google-chrome.desktop\n");
    write(root + u"/var/lib/dpkg/info/libfoo.list", "/usr/share/applications/foo.desktop\n");
    write(root + u"/var/lib/dpkg/info/gnome-calculator.list", "/usr/share/applications/calc.desktop\n");
    bool unreadable = true;
    const auto list = nativeApps(root, &unreadable);
    QVERIFY(!unreadable);
    QCOMPARE(list.size(), 2);
    QCOMPARE(list[0].name, QStringLiteral("GNU Image Manipulation Program"));
    QCOMPARE(list[0].debian, QStringLiteral("gimp"));
    QCOMPARE(list[1].flatpak, QStringLiteral("com.google.Chrome"));
    write(dir.path() + u"/var/lib/flatpak/app/org.gimp.GIMP/current/active/export/share/applications/org.gimp.GIMP.desktop", "[Desktop Entry]\nName=GIMP\n");
    QDir().mkpath(dir.path() + u"/var/lib/flatpak/app/org.old.App");
    const auto flatpaks = flatpakApps(root, root + u"/home/x", {QStringLiteral("org.old.App")});
    QCOMPARE(flatpaks.size(), 1);
    QCOMPARE(flatpaks[0].name, QStringLiteral("GIMP"));
}

void CoreTest::selectionRules()
{
    Selection s;
    const QString root = QStringLiteral("/h/Docs");
    QCOMPARE(s.state(root, true), PickState::Unchecked);
    QVERIFY(s.isEmpty());
    // A whole folder is one rule and covers what is not open yet.
    s.set(root, true);
    QCOMPARE(s.state(root, true), PickState::Checked);
    QCOMPARE(s.state(root + u"/a/b.txt", false), PickState::Checked);
    QCOMPARE(s.selectedRoots(), QStringList{root});
    // Clearing one file makes the folder partly chosen.
    s.set(root + u"/a/b.txt", false);
    QCOMPARE(s.state(root, true), PickState::Partial);
    QCOMPARE(s.state(root + u"/a", true), PickState::Partial);
    QCOMPARE(s.state(root + u"/a/c.txt", false), PickState::Checked);
    QCOMPARE(s.excludedUnder(root), QStringList{root + u"/a/b.txt"});
    // Choosing it again removes the rule.
    s.set(root + u"/a/b.txt", true);
    QCOMPARE(s.state(root, true), PickState::Checked);
    QVERIFY(s.excludedUnder(root).isEmpty());
    // Clearing the folder clears everything under it.
    s.set(root + u"/a/b.txt", false);
    s.set(root, false);
    QVERIFY(s.isEmpty());
    QCOMPARE(s.state(root + u"/a/b.txt", false), PickState::Unchecked);
    // Single files, and the folder above follows when all of its content is chosen.
    const auto children = [&](const QString &p) { return p == root ? QStringList{u"x"_s, u"y"_s} : QStringList(); };
    s.setWithParents(root + u"/x", true, children, root);
    QCOMPARE(s.state(root, true), PickState::Partial);
    QCOMPARE(s.selectedRoots(), QStringList{root + u"/x"});
    s.setWithParents(root + u"/y", true, children, root);
    QCOMPARE(s.state(root, true), PickState::Checked);
    QCOMPARE(s.selectedRoots(), QStringList{root});
    s.setWithParents(root + u"/x", false, children, root);
    s.setWithParents(root + u"/y", false, children, root);
    QVERIFY(s.isEmpty());
}

void CoreTest::selectionSizes()
{
    Selection s;
    const QMap<QString, qint64> sizes{{u"/r"_s, 100}, {u"/r/a"_s, 30}, {u"/r/b"_s, 5}, {u"/q"_s, 7}};
    const auto size = [&](const QString &p) { return sizes.value(p, -1); };
    QCOMPARE(s.total(size), 0);
    s.set(u"/r"_s, true);
    s.set(u"/r/a"_s, false);
    s.set(u"/q"_s, true);
    QCOMPARE(s.total(size), 100 - 30 + 7);
    // A size not worked out yet makes the total unknown.
    s.set(u"/r/zz"_s, false);
    QCOMPARE(s.total(size), -1);
    s.set(u"/r/zz"_s, true);
    QCOMPARE(s.total(size), 100 - 30 + 7);
    s.clear();
    s.set(u"/r/b"_s, true);
    QCOMPARE(s.total(size), 5);
    // Room is kept for what apps add.
    QVERIFY(PickModel::fits(1000, 100 * 1024 * 1024));
    QVERIFY(!PickModel::fits(100 * 1024 * 1024, 100 * 1024 * 1024));
    QVERIFY(PickModel::fits(1000, -1));
}

void CoreTest::listingRules()
{
    QTemporaryDir dir;
    const QString root = dir.path() + u"/home";
    write(root + u"/file.txt", "abc");
    write(root + u"/sub/inner.txt", "abcd");
    write(root + u"/.hidden", "x");
    write(root + u"/.snapshots/1/old.txt", "old");
    QVERIFY(QFile::link(root + u"/sub", root + u"/loop"));
    QVERIFY(QFile::link(root, root + u"/sub/up"));
    QStringList names;
    for (const DirEntry &e : listFolder(root)) {
        names << (e.isDir ? u"d:"_s : u"f:"_s) + e.name;
    }
    names.sort();
    QCOMPARE(names, (QStringList{u"d:sub"_s, u"f:.hidden"_s, u"f:file.txt"_s}));
    QCOMPARE(listFolder(root + u"/nothing").size(), 0);
    QCOMPARE(findByName(root, u"INNER"_s, 10), QStringList{root + u"/sub/inner.txt"});
    QCOMPARE(findByName(root, u"old"_s, 10).size(), 0);
    QCOMPARE(findByName(root, u"i"_s, 1).size(), 1);
}

void CoreTest::copyLeavesOut()
{
    QTemporaryDir dir;
    write(dir.path() + u"/src/keep/a.txt", "a");
    write(dir.path() + u"/src/skip/b.txt", "b");
    write(dir.path() + u"/src/c.txt", "c");
    const CopyResult r = copyTree(dir.path() + u"/src", dir.path() + u"/out", {}, nullptr, {dir.path() + u"/src/skip", dir.path() + u"/src/c.txt"});
    QCOMPARE(r.files, 1);
    QVERIFY(QFile::exists(dir.path() + u"/out/keep/a.txt"));
    QVERIFY(!QFile::exists(dir.path() + u"/out/skip"));
    QVERIFY(!QFile::exists(dir.path() + u"/out/c.txt"));
}

void CoreTest::rootSizesArriveWithoutReset()
{
    QTemporaryDir dir;
    const QString docs = dir.path() + u"/Documents";
    const QString pictures = dir.path() + u"/Pictures";
    write(docs + u"/file", QByteArray(12000, 'd'));
    write(pictures + u"/file", QByteArray(16000, 'p'));
    QVERIFY(::link(QFile::encodeName(docs + u"/file").constData(), QFile::encodeName(docs + u"/hardlink").constData()) == 0);
    QVERIFY(QFile::link(pictures, docs + u"/shortcut"));
    const TreeSize expectedDocs = treeSize(docs);
    const TreeSize expectedPictures = treeSize(pictures);

    PickModel model;
    model.setRoots({{u"documents"_s, u"Documents"_s, docs, -1, -1}, {u"pictures"_s, u"Pictures"_s, pictures, -1, -1}}, {}, dir.path());
    QCOMPARE(model.rowCount(), 2);
    QCOMPARE(model.data(model.index(0), PickModel::BytesRole).toDouble(), -1.0);
    model.toggle(0);
    QCOMPARE(model.selectedCount(), 1);
    QVERIFY(model.calculating());
    QTRY_COMPARE(model.data(model.index(0), PickModel::BytesRole).toLongLong(), expectedDocs.bytes);
    QTRY_COMPARE(model.data(model.index(1), PickModel::BytesRole).toLongLong(), expectedPictures.bytes);
    QTRY_VERIFY(!model.calculating());
    QCOMPARE(model.selectedBytes(), double(expectedDocs.bytes));
    QCOMPARE(model.data(model.index(0), PickModel::FilesRole).toInt(), 1);
    QCOMPARE(model.data(model.index(0), PickModel::CheckRole).toInt(), int(Qt::Checked));
    QCOMPARE(model.jobs().first().source, docs);
}

void CoreTest::pickModelTree()
{
    QTemporaryDir dir;
    const QString docs = dir.path() + u"/Documents";
    write(docs + u"/a/one.txt", QByteArray(10000, 'x'));
    write(docs + u"/a/two.txt", QByteArray(20000, 'x'));
    write(docs + u"/b/three.txt", QByteArray(60000, 'x'));
    write(docs + u"/top.txt", QByteArray(5000, 'x'));
    const TreeSize total = treeSize(docs);
    PickModel model;
    model.setRoots({{u"documents"_s, u"Documents"_s, docs, total.bytes, total.files}}, {}, dir.path());
    QCOMPARE(model.rowCount(), 1);
    QCOMPARE(model.selectedCount(), 0);
    // Nothing is chosen by default.
    QCOMPARE(model.data(model.index(0), PickModel::CheckRole).toInt(), int(Qt::Unchecked));
    model.setExpanded(0, true);
    QTRY_COMPARE(model.rowCount(), 4);
    // Folders first, then files, by name.
    QCOMPARE(model.data(model.index(1), PickModel::NameRole).toString(), u"a"_s);
    QCOMPARE(model.data(model.index(3), PickModel::NameRole).toString(), u"top.txt"_s);
    QCOMPARE(model.data(model.index(1), PickModel::DepthRole).toInt(), 1);
    // The size of a folder arrives in the background.
    QTRY_VERIFY(model.data(model.index(1), PickModel::BytesRole).toDouble() > 0);
    // A file alone.
    model.toggle(3);
    QCOMPARE(model.data(model.index(0), PickModel::CheckRole).toInt(), int(Qt::PartiallyChecked));
    QCOMPARE(model.selectedCount(), 1);
    QTRY_VERIFY(!model.calculating());
    QCOMPARE(model.selectedBytes(), model.data(model.index(3), PickModel::BytesRole).toDouble());
    // A whole folder, then one file of it taken out again.
    model.toggle(1);
    QCOMPARE(model.selectedCount(), 2);
    model.setExpanded(1, true);
    QTRY_COMPARE(model.rowCount(), 6);
    model.toggle(2);
    QCOMPARE(model.data(model.index(1), PickModel::CheckRole).toInt(), int(Qt::PartiallyChecked));
    QCOMPARE(model.data(model.index(3), PickModel::CheckRole).toInt(), int(Qt::Checked));
    QTRY_VERIFY(!model.calculating());
    const auto jobs = model.jobs();
    QCOMPARE(jobs.size(), 2);
    qsizetype leftOut = 0;
    for (const auto &job : jobs) {
        leftOut += job.leftOut.size();
    }
    QCOMPARE(leftOut, 1);
    // Closing a folder keeps what was chosen.
    model.setExpanded(1, false);
    QCOMPARE(model.rowCount(), 4);
    QCOMPARE(model.data(model.index(1), PickModel::CheckRole).toInt(), int(Qt::PartiallyChecked));
    // Order by size: the biggest first.
    model.setSortBy(u"size"_s);
    QTRY_COMPARE(model.data(model.index(1), PickModel::NameRole).toString(), u"b"_s);
    // Search finds things in folders that were never opened.
    model.setQuery(u"THREE"_s);
    QTRY_COMPARE(model.rowCount(), 1);
    QCOMPARE(model.data(model.index(0), PickModel::PathRole).toString(), docs + u"/b/three.txt");
    model.toggle(0);
    QCOMPARE(model.selectedCount(), 3);
    model.setQuery(QString());
    QCOMPARE(model.data(model.index(0), PickModel::CheckRole).toInt(), int(Qt::PartiallyChecked));
    model.selectAll();
    for (int row = 0; row < model.rowCount(); ++row) {
        QCOMPARE(model.data(model.index(row), PickModel::CheckRole).toInt(), int(Qt::Checked));
    }
    model.clearSelection();
    QCOMPARE(model.selectedCount(), 0);
}

void CoreTest::freeSpaceFollowsDisk()
{
    QTemporaryDir dir;
    const QString docs = dir.path() + u"/Documents";
    write(docs + u"/big.bin", QByteArray(200000, 'x'));
    const TreeSize total = treeSize(docs);
    qint64 free = qint64(25) * 1024 * 1024 * 1024;
    QString asked;
    PickModel::setFreeSpaceProvider([&](const QString &path) {
        asked = path;
        return free;
    });
    PickModel model;
    model.setRoots({{u"documents"_s, u"Documents"_s, docs, total.bytes, total.files}}, {}, dir.path());
    model.setExpanded(0, true);
    QTRY_COMPARE(model.rowCount(), 2);
    model.toggle(0);
    QTRY_VERIFY(!model.calculating());
    QCOMPARE(asked, dir.path());
    QCOMPARE(model.freeBytes(), double(free));
    QVERIFY(model.enough());
    // The disk fills up behind the window: reading again shows it, without any other change.
    free = 20 * 1024 * 1024;
    model.refreshFree();
    QCOMPARE(model.freeBytes(), double(free));
    QVERIFY(!model.enough());
    // And a new choice reads it again by itself.
    free = qint64(25) * 1024 * 1024 * 1024;
    model.toggle(0);
    model.toggle(0);
    QTRY_VERIFY(!model.calculating());
    QVERIFY(model.enough());
    free = 20 * 1024 * 1024;
    model.toggle(1);
    model.toggle(1);
    QTRY_VERIFY(!model.calculating());
    QVERIFY(!model.enough());
    PickModel::setFreeSpaceProvider({});
}

void CoreTest::clearingSearchRestoresTree()
{
    QTemporaryDir dir;
    const QString desktop = dir.path() + u"/Scrivania";
    const QString docs = dir.path() + u"/Documenti";
    write(desktop + u"/a.txt", "a");
    write(docs + u"/canzone.mp3", "song");
    write(docs + u"/sub/x.txt", "x");
    PickModel model;
    model.setRoots({{u"desktop"_s, u"Desktop"_s, desktop, 1, 1}, {u"documents"_s, u"Documents"_s, docs, 8, 2}}, {}, dir.path());
    model.setExpanded(1, true);
    QTRY_COMPARE(model.rowCount(), 4);
    model.setQuery(u"canzone"_s);
    QTRY_COMPARE(model.rowCount(), 1);
    model.toggle(0);
    model.setQuery(QString());
    QCOMPARE(model.rowCount(), 4);
    QCOMPARE(model.data(model.index(0), PickModel::NameRole).toString(), u"Desktop"_s);
    QCOMPARE(model.data(model.index(1), PickModel::NameRole).toString(), u"Documents"_s);
    // Searching for something that is not there and clearing again.
    model.setQuery(u"zzzz"_s);
    QTRY_COMPARE(model.rowCount(), 0);
    model.setQuery(QString());
    QCOMPARE(model.rowCount(), 4);
    QCOMPARE(model.data(model.index(0), PickModel::NameRole).toString(), u"Desktop"_s);
    // Ordering by size keeps both folders after a search too.
    model.setSortBy(u"size"_s);
    model.setQuery(u"x"_s);
    QTRY_VERIFY(model.rowCount() > 0);
    model.setQuery(QString());
    QCOMPARE(model.rowCount(), 4);
}

namespace
{
QByteArray sha(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QCryptographicHash::hash(f.readAll(), QCryptographicHash::Sha256);
}

QByteArray content(int seed, int size)
{
    QByteArray data(size, Qt::Uninitialized);
    for (int i = 0; i < size; ++i) {
        data[i] = char('a' + (i * 7 + seed) % 26);
    }
    return data;
}

QMap<QString, QString> destinationsIn(const QString &base)
{
    return {{u"documents"_s, base + u"/Documents"_s}, {u"pictures"_s, base + u"/Pictures"_s}};
}
}

// Ticking a whole folder at the top of the tree, before anything was opened,
// is a choice: the count behind "Nothing is chosen" and the first step of the
// import both read it.
void CoreTest::tickedRootCounts()
{
    QTemporaryDir dir;
    const QString docs = dir.path() + u"/home/Documents";
    write(docs + u"/a.txt", content(1, 3000));
    write(docs + u"/sub/b.txt", content(2, 5000));
    PickModel model;
    QSignalSpy totals(&model, &PickModel::totalsChanged);
    model.setRoots({{u"documents"_s, u"Documents"_s, docs, 8192, 2}}, {}, dir.path());
    QCOMPARE(model.selectedCount(), 0);
    totals.clear();
    model.toggle(0);
    QCOMPARE(model.data(model.index(0), PickModel::CheckRole).toInt(), int(Qt::Checked));
    QCOMPARE(model.selectedCount(), 1);
    QVERIFY(!totals.isEmpty());
    const auto jobs = model.jobs();
    QCOMPARE(jobs.size(), 1);
    QCOMPARE(jobs.first().key, u"documents"_s);
    QCOMPARE(jobs.first().source, docs);
    QVERIFY(jobs.first().isDir);
    QVERIFY(jobs.first().leftOut.isEmpty());
    // Opening the folder afterwards keeps the choice, and every row under it shows as chosen.
    model.setExpanded(0, true);
    QTRY_COMPARE(model.rowCount(), 3);
    QCOMPARE(model.selectedCount(), 1);
    QCOMPARE(model.data(model.index(1), PickModel::CheckRole).toInt(), int(Qt::Checked));
    QCOMPARE(model.data(model.index(2), PickModel::CheckRole).toInt(), int(Qt::Checked));
    // Clear takes every mark away, rows included.
    model.clearSelection();
    QCOMPARE(model.selectedCount(), 0);
    for (int row = 0; row < model.rowCount(); ++row) {
        QCOMPARE(model.data(model.index(row), PickModel::CheckRole).toInt(), int(Qt::Unchecked));
    }
    QVERIFY(model.jobs().isEmpty());
    // Ticking and unticking again, and ticking the folder after one file was ticked.
    model.toggle(1);
    model.toggle(0);
    QCOMPARE(model.selectedCount(), 1);
    model.toggle(0);
    QCOMPARE(model.selectedCount(), 0);
}

// Going Back and choosing a system again builds the list anew: no mark and no
// count may be left from the earlier look, so the rows and the summary agree.
void CoreTest::newSystemStartsEmpty()
{
    QTemporaryDir dir;
    const QString docs = dir.path() + u"/home/Documents";
    write(docs + u"/a.txt", content(1, 3000));
    PickModel model;
    const QList<PickModel::Root> roots{{u"documents"_s, u"Documents"_s, docs, 4096, 1}};
    model.setRoots(roots, {}, dir.path());
    model.toggle(0);
    QCOMPARE(model.selectedCount(), 1);
    model.setRoots(roots, {}, dir.path());
    QCOMPARE(model.selectedCount(), 0);
    QCOMPARE(model.data(model.index(0), PickModel::CheckRole).toInt(), int(Qt::Unchecked));
    QVERIFY(model.jobs().isEmpty());
    model.toggle(0);
    QCOMPARE(model.selectedCount(), 1);
    QCOMPARE(model.jobs().size(), 1);
}

void CoreTest::importCopiesOnlyWhatIsChosen()
{
    QTemporaryDir dir;
    const QString docs = dir.path() + u"/src/Documents";
    const QString pics = dir.path() + u"/src/Pictures";
    write(docs + u"/lettera.txt", content(1, 200000));
    write(docs + u"/progetti/tesi.odt", content(2, 70000));
    write(docs + u"/progetti/bozza/note.txt", content(3, 1000));
    write(docs + u"/privato/segreto.txt", content(4, 500));
    write(docs + u"/.nascosto", content(5, 10));
    write(pics + u"/foto.png", content(6, 4000));
    write(pics + u"/vacanze/mare.jpg", content(7, 9000));
    PickModel model;
    model.setRoots({{u"documents"_s, u"Documents"_s, docs, 400000, 5}, {u"pictures"_s, u"Pictures"_s, pics, 20000, 2}}, {}, dir.path());
    // Documents as a whole, one folder of it taken out again; from Pictures one file.
    model.toggle(0);
    model.setExpanded(0, true);
    QTRY_COMPARE(model.rowCount(), 2 + 4);
    int privateRow = -1;
    for (int row = 0; row < model.rowCount(); ++row) {
        if (model.data(model.index(row), PickModel::NameRole).toString() == u"privato") {
            privateRow = row;
        }
    }
    QVERIFY(privateRow > 0);
    model.toggle(privateRow);
    int picsRow = -1;
    for (int row = 0; row < model.rowCount(); ++row) {
        if (model.data(model.index(row), PickModel::NameRole).toString() == u"Pictures"_s) {
            picsRow = row;
        }
    }
    QVERIFY(picsRow >= 0);
    model.setExpanded(picsRow, true);
    QTRY_COMPARE(model.rowCount(), 2 + 4 + 2);
    for (int row = 0; row < model.rowCount(); ++row) {
        if (model.data(model.index(row), PickModel::NameRole).toString() == u"foto.png") {
            model.toggle(row);
        }
    }
    QCOMPARE(model.selectedCount(), 2);
    const QString out = dir.path() + u"/dest";
    const FolderImport r = copyJobs(model.jobs(), destinationsIn(out), u"Imported from Test"_s, {}, nullptr);
    const QString d = r.targets.value(u"documents"_s);
    const QString p = r.targets.value(u"pictures"_s);
    QCOMPARE(d, out + u"/Documents/Imported from Test");
    QCOMPARE(sha(d + u"/lettera.txt"), sha(docs + u"/lettera.txt"));
    QVERIFY(!sha(d + u"/lettera.txt").isEmpty());
    QCOMPARE(sha(d + u"/progetti/tesi.odt"), sha(docs + u"/progetti/tesi.odt"));
    QCOMPARE(sha(d + u"/progetti/bozza/note.txt"), sha(docs + u"/progetti/bozza/note.txt"));
    QCOMPARE(sha(d + u"/.nascosto"), sha(docs + u"/.nascosto"));
    QVERIFY(!QFileInfo::exists(d + u"/privato"));
    QCOMPARE(sha(p + u"/foto.png"), sha(pics + u"/foto.png"));
    QVERIFY(!QFileInfo::exists(p + u"/vacanze"));
    QCOMPARE(r.done.value(u"documents"_s).files, 4);
    QCOMPARE(r.done.value(u"pictures"_s).files, 1);
    QVERIFY(r.done.value(u"documents"_s).failed.isEmpty());
    QVERIFY(r.notReached.isEmpty());
}

void CoreTest::importRecordsUnreadable()
{
    if (geteuid() == 0) {
        QSKIP("an administrator can read everything");
    }
    QTemporaryDir dir;
    const QString docs = dir.path() + u"/src/Documents";
    write(docs + u"/ok.txt", content(1, 1000));
    write(docs + u"/locked.txt", content(2, 1000));
    write(docs + u"/closed/inside.txt", content(3, 1000));
    QVERIFY(QFile::setPermissions(docs + u"/locked.txt", QFileDevice::WriteOwner));
    QVERIFY(QFile::setPermissions(docs + u"/closed", QFileDevice::WriteOwner));
    PickModel model;
    model.setRoots({{u"documents"_s, u"Documents"_s, docs, 4096, 3}}, {}, dir.path());
    model.toggle(0);
    const FolderImport r = copyJobs(model.jobs(), destinationsIn(dir.path() + u"/dest"), u"Imported"_s, {}, nullptr);
    const QString d = r.targets.value(u"documents"_s);
    QCOMPARE(sha(d + u"/ok.txt"), sha(docs + u"/ok.txt"));
    QVERIFY(!QFileInfo::exists(d + u"/locked.txt"));
    const CopyResult &done = r.done.value(u"documents"_s);
    QCOMPARE(done.files, 1);
    // The file and the folder are both named as not copied: nothing is dropped silently.
    QVERIFY(done.failed.contains(docs + u"/locked.txt"));
    QVERIFY(done.failed.contains(docs + u"/closed"));
    QCOMPARE(done.failed.size(), 2);
    QFile::setPermissions(docs + u"/closed", QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
    QFile::setPermissions(docs + u"/locked.txt", QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    // A chosen file that cannot be read, on its own.
    QVERIFY(QFile::setPermissions(docs + u"/ok.txt", QFileDevice::WriteOwner));
    PickModel one;
    one.setRoots({{u"documents"_s, u"Documents"_s, docs, 4096, 3}}, {}, dir.path());
    one.setExpanded(0, true);
    QTRY_COMPARE(one.rowCount(), 4);
    for (int row = 0; row < one.rowCount(); ++row) {
        if (one.data(one.index(row), PickModel::NameRole).toString() == u"ok.txt") {
            one.toggle(row);
        }
    }
    const FolderImport single = copyJobs(one.jobs(), destinationsIn(dir.path() + u"/dest2"), u"Imported"_s, {}, nullptr);
    QCOMPARE(single.done.value(u"documents"_s).failed, QStringList{docs + u"/ok.txt"});
    QFile::setPermissions(docs + u"/ok.txt", QFileDevice::ReadOwner | QFileDevice::WriteOwner);
}

// The disk refuses a write (here: a file size limit, which fails the same way as a damaged target).
void CoreTest::importRecordsWriteFailure()
{
    QTemporaryDir dir;
    const QString docs = dir.path() + u"/src/Documents";
    write(docs + u"/small.txt", content(1, 1000));
    write(docs + u"/big.bin", content(2, 3 * 1024 * 1024));
    PickModel model;
    model.setRoots({{u"documents"_s, u"Documents"_s, docs, 4 * 1024 * 1024, 2}}, {}, dir.path());
    model.toggle(0);
    struct rlimit old;
    getrlimit(RLIMIT_FSIZE, &old);
    signal(SIGXFSZ, SIG_IGN);
    struct rlimit lowered = old;
    lowered.rlim_cur = 1024 * 1024;
    setrlimit(RLIMIT_FSIZE, &lowered);
    const FolderImport r = copyJobs(model.jobs(), destinationsIn(dir.path() + u"/dest"), u"Imported"_s, {}, nullptr);
    setrlimit(RLIMIT_FSIZE, &old);
    const CopyResult &done = r.done.value(u"documents"_s);
    const QString d = r.targets.value(u"documents"_s);
    QCOMPARE(sha(d + u"/small.txt"), sha(docs + u"/small.txt"));
    // The half-written file is removed and named as not copied.
    QVERIFY(!QFileInfo::exists(d + u"/big.bin"));
    QVERIFY2(done.failed.contains(docs + u"/big.bin") || done.noSpace, "the failed file must be recorded");
}

void CoreTest::importStopsAndSaysWhatWasNotReached()
{
    QTemporaryDir dir;
    const QString docs = dir.path() + u"/src/Documents";
    const QString pics = dir.path() + u"/src/Pictures";
    write(docs + u"/a.txt", content(1, 1000));
    write(pics + u"/b.png", content(2, 1000));
    PickModel model;
    model.setRoots({{u"documents"_s, u"Documents"_s, docs, 4096, 1}, {u"pictures"_s, u"Pictures"_s, pics, 4096, 1}}, {}, dir.path());
    model.toggle(0);
    model.toggle(1);
    QCOMPARE(model.selectedCount(), 2);
    std::atomic_bool cancel{true};
    const FolderImport r = copyJobs(model.jobs(), destinationsIn(dir.path() + u"/dest"), u"Imported"_s, {}, &cancel);
    QCOMPARE(r.notReached.size(), 2);
    QVERIFY(r.targets.isEmpty());
}

QTEST_GUILESS_MAIN(CoreTest)
#include "coretest.moc"
