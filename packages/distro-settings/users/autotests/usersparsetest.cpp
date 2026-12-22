// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "usersparse.h"

#include <KConfig>
#include <KConfigGroup>

#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

class UsersParseTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void initial()
    {
        QCOMPARE(UsersPlan::initialOf(u"davide rossi"_s, u"drossi"_s), u"D"_s);
        QCOMPARE(UsersPlan::initialOf(u"  élodie"_s, u"e"_s), u"É"_s);
        QCOMPARE(UsersPlan::initialOf(u"- 7 up"_s, u"x"_s), u"7"_s);
        QCOMPARE(UsersPlan::initialOf(QString(), u"anna"_s), u"A"_s);
        QCOMPARE(UsersPlan::initialOf(u"--"_s, u"__"_s), u"?"_s);
    }

    void colors()
    {
        const auto a = UsersPlan::colorsFor(u"anna"_s);
        QCOMPARE(UsersPlan::colorsFor(u"anna"_s), a);
        QVERIFY(a.first.isValid() && a.second.isValid());
        QVERIFY(a.first.lightness() > a.second.lightness());
    }

    void admins()
    {
        const QByteArray groups = "root:x:0:\nsudo:x:27:anna,bruno\naudio:x:29:anna\n";
        QCOMPARE(UsersPlan::adminMembers(groups), (QStringList{u"anna"_s, u"bruno"_s}));
        QVERIFY(UsersPlan::canLeaveAdmins(groups, u"anna"_s));
        QVERIFY(UsersPlan::canLeaveAdmins(groups, u"carla"_s));
        const QByteArray one = "sudo:x:27:anna\n";
        QVERIFY(!UsersPlan::canLeaveAdmins(one, u"anna"_s));
        QVERIFY(UsersPlan::adminMembers("sudo:x:27:\n").isEmpty());
        QVERIFY(UsersPlan::adminMembers("audio:x:29:anna\n").isEmpty());
    }

    void autologin()
    {
        QCOMPARE(UsersPlan::autologinUser({}), QString());
        const QByteArray base = "[General]\nUser=nobody\n[Autologin]\nUser=anna\nSession=x.desktop\n";
        QCOMPARE(UsersPlan::autologinUser({base}), u"anna"_s);
        // Later files win; a User= in another section does not count.
        const QByteArray later = "[Autologin]\nUser=bruno\n";
        QCOMPARE(UsersPlan::autologinUser({base, later}), u"bruno"_s);
        QCOMPARE(UsersPlan::autologinUser({base, "[Theme]\nUser=carla\n"}), u"anna"_s);
        QCOMPARE(UsersPlan::autologinUser({"[Autologin]\n#User=anna\n"}), QString());
    }

    void stock()
    {
        QVERIFY(UsersPlan::isStockAvatar(u"/usr/share/plasma/avatars/Artist Konqi.png"_s));
        QVERIFY(UsersPlan::isStockAvatar(u"/usr/share/plasma/avatars/../avatars/x.png"_s));
        QVERIFY(!UsersPlan::isStockAvatar(u"/usr/share/@DISTRO_ID@/avatars/set/01-leaf.png"_s));
        QVERIFY(!UsersPlan::isStockAvatar(u"/home/anna/.face"_s));
    }

    void set()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QVERIFY(QDir(dir.filePath(u"photos"_s)).mkpath(u"."_s));
        for (const QString &path : {u"Artist Konqi.png"_s, u"notes.txt"_s, u"photos/Cat.png"_s,
                                    u"photos/Cat.png.license"_s, u"photos/Dog.png"_s}) {
            QFile file(dir.filePath(path));
            QVERIFY(file.open(QIODevice::WriteOnly));
        }
        const QVariantList set = UsersPlan::avatarSet(dir.path());
        // The mascot beside the photos folder is not offered.
        QCOMPARE(set.size(), 2);
        QCOMPARE(set.at(0).toMap().value(u"id"_s).toString(), u"Cat"_s);
        QCOMPARE(set.at(0).toMap().value(u"index"_s).toInt(), 1);
        QVERIFY(set.at(0).toMap().value(u"path"_s).toString().endsWith(u"photos/Cat.png"_s));
        QCOMPARE(set.at(1).toMap().value(u"id"_s).toString(), u"Dog"_s);
        QVERIFY(UsersPlan::isAvatarInSet(set.at(0).toMap().value(u"path"_s).toString(), set));
        QVERIFY(!UsersPlan::isAvatarInSet(dir.filePath(u"Artist Konqi.png"_s), set));
        QVERIFY(!UsersPlan::isAvatarInSet(dir.filePath(u"notes.txt"_s), set));
        QVERIFY(UsersPlan::avatarSet(u"/nonexistent"_s).isEmpty());
    }

    void realName()
    {
        QCOMPARE(UsersPlan::cleanRealName(u"  Anna  Rossi "_s), u"Anna Rossi"_s);
        QCOMPARE(UsersPlan::cleanRealName(u"a:b\nc"_s), u"a b c"_s);
        QCOMPARE(UsersPlan::cleanRealName(QString(200, u'x')).size(), 128);
        QVERIFY(UsersPlan::cleanRealName(u" :: "_s).isEmpty());
    }

    void crypttab()
    {
        QVERIFY(!UsersPlan::hasEncryptedDisk({}));
        QVERIFY(!UsersPlan::hasEncryptedDisk("# nothing\n\n  # here\n"));
        QVERIFY(UsersPlan::hasEncryptedDisk("# c\ncryptroot UUID=abc none luks\n"));
    }

    void noPasswordRoundTrip()
    {
        QTemporaryDir dir;
        const QString rc = dir.filePath(u"kscreenlockerrc"_s);
        const QString state = dir.filePath(u"state"_s);
        {
            QFile file(rc);
            QVERIFY(file.open(QIODevice::WriteOnly));
            // LockOnResume is not in the file (its default is on); Autolock is off already.
            file.write("[Daemon]\nAutolock=false\nTimeout=10\n\n[Greeter][LnF][General]\nBackground=x\n");
        }
        QVERIFY(!UsersPlan::noPasswordActive(state));
        QVERIFY(UsersPlan::enableNoPassword(rc, state, true));
        QVERIFY(UsersPlan::noPasswordActive(state));
        {
            KConfig config(rc, KConfig::SimpleConfig);
            const KConfigGroup daemon(&config, u"Daemon"_s);
            QVERIFY(!daemon.readEntry("Autolock", true));
            QVERIFY(!daemon.readEntry("LockOnResume", true));
            QVERIFY(!daemon.readEntry("RequirePassword", true));
            QCOMPARE(daemon.readEntry("Timeout", 0), 10);
        }
        // Turning it on twice keeps the first record.
        QVERIFY(UsersPlan::enableNoPassword(rc, state, false));
        bool before = false;
        QVERIFY(UsersPlan::disableNoPassword(rc, state, &before));
        QVERIFY(before);
        QVERIFY(!UsersPlan::noPasswordActive(state));
        KConfig config(rc, KConfig::SimpleConfig);
        const KConfigGroup daemon(&config, u"Daemon"_s);
        QVERIFY(daemon.hasKey("Autolock"));
        QVERIFY(!daemon.readEntry("Autolock", true));
        QVERIFY(!daemon.hasKey("LockOnResume"));
        QVERIFY(!daemon.hasKey("RequirePassword"));
        QCOMPARE(daemon.readEntry("Timeout", 0), 10);
        QCOMPARE(KConfigGroup(&config, u"Greeter"_s).group(u"LnF"_s).group(u"General"_s).readEntry("Background"), u"x"_s);
        // Off again with nothing recorded: nothing changes, automatic login stays.
        bool again = false;
        QVERIFY(UsersPlan::disableNoPassword(rc, state, &again));
        QVERIFY(again);
    }

    void passwordProblems()
    {
        QVERIFY(UsersPlan::passwordProblem(0, {}).isEmpty());
        QVERIFY(UsersPlan::passwordProblem(2, {}).contains(u"current"_s));
        QVERIFY(UsersPlan::passwordProblem(3, "BAD PASSWORD: it is too short").contains(u"too short"_s));
        QVERIFY(UsersPlan::passwordProblem(3, "BAD PASSWORD: it is too simplistic").contains(u"easy to guess"_s));
        QVERIFY(!UsersPlan::passwordProblem(3, {}).isEmpty());
        QVERIFY(!UsersPlan::passwordProblem(1, {}).isEmpty());
    }
};

QTEST_GUILESS_MAIN(UsersParseTest)
#include "usersparsetest.moc"
