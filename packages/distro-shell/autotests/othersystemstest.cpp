/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "othersystemrunner.h"
#include "othersystems.h"

#include <QSignalSpy>
#include <QTest>

using namespace Qt::StringLiterals;

namespace
{
struct Call {
    QString program;
    QStringList arguments;
};

// A helper that answers list with LIST and every other command with CODE.
OtherSystems::Runner fakeHelper(QList<Call> *calls, const QString &list, int code)
{
    return [calls, list, code](const QString &program, const QStringList &arguments, std::function<void(int, const QString &)> done) {
        calls->append({program, arguments});
        if (arguments.value(0) == u"list"_s) {
            done(0, list);
        } else {
            done(code, QString());
        }
    };
}

const QString twoSystems = u"efi-0003\twindows\tWindows\nefi-0004\tmacos\tmacOS\n"_s;
}

class OtherSystemsTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void parsesTheHelpersList()
    {
        const QVariantList systems = OtherSystems::parse(u"efi-0003\twindows\tWindows\nnot a line\nefi-0005\tmacos\t\n\ngrub-osprober-chain-1234\twindows\tWindows (2)\n"_s);
        QCOMPARE(systems.size(), 2);
        QCOMPARE(systems.at(0).toMap().value(u"id"_s).toString(), u"efi-0003"_s);
        QCOMPARE(systems.at(0).toMap().value(u"name"_s).toString(), u"Windows"_s);
        QCOMPARE(systems.at(1).toMap().value(u"id"_s).toString(), u"grub-osprober-chain-1234"_s);
        QVERIFY(OtherSystems::parse(QString()).isEmpty());
    }

    void listsWhatTheHelperFinds()
    {
        QList<Call> calls;
        OtherSystems systems;
        systems.setRunner(fakeHelper(&calls, twoSystems, 0));
        QSignalSpy changed(&systems, &OtherSystems::systemsChanged);
        QVERIFY(changed.wait(1000));
        QCOMPARE(systems.ids(), (QStringList{u"efi-0003"_s, u"efi-0004"_s}));
        QCOMPARE(systems.nameOf(u"efi-0004"_s), u"macOS"_s);
        QCOMPARE(calls.constFirst().arguments, QStringList{u"list"_s});
    }

    void hiddenWithoutAnotherSystem()
    {
        QList<Call> calls;
        OtherSystems systems;
        systems.setRunner(fakeHelper(&calls, QString(), 0));
        QTRY_COMPARE(calls.size(), 1);
        QVERIFY(systems.systems().isEmpty());
        QSignalSpy requested(&systems, &OtherSystems::restartRequested);
        systems.askRestart(QString());
        systems.askRestart(u"efi-0003"_s);
        QCOMPARE(requested.size(), 0);
    }

    void asksForTheFirstSystemByDefault()
    {
        QList<Call> calls;
        OtherSystems systems;
        systems.setRunner(fakeHelper(&calls, twoSystems, 0));
        QTRY_COMPARE(systems.ids().size(), 2);
        QSignalSpy requested(&systems, &OtherSystems::restartRequested);
        systems.askRestart(QString());
        systems.askRestart(u"efi-0004"_s);
        systems.askRestart(u"efi-0009"_s);
        QCOMPARE(requested.size(), 2);
        QCOMPARE(requested.at(0).at(1).toString(), u"Windows"_s);
        QCOMPARE(requested.at(1).at(0).toString(), u"efi-0004"_s);
    }

    void restartsThroughTheHelper()
    {
        QList<Call> calls;
        OtherSystems systems;
        systems.setRunner(fakeHelper(&calls, twoSystems, 0));
        QTRY_COMPARE(systems.ids().size(), 2);
        QSignalSpy failed(&systems, &OtherSystems::restartFailed);
        systems.restartInto(u"efi-0003"_s);
        QCOMPARE(calls.size(), 2);
        QCOMPARE(calls.at(1).program, u"pkexec"_s);
        QCOMPARE(calls.at(1).arguments, (QStringList{u"/usr/libexec/@DISTRO_ID@/other-system"_s, u"restart-into"_s, u"efi-0003"_s}));
        QCOMPARE(failed.size(), 0);
        QVERIFY(!systems.busy());
        // A system that is not in the list is never passed on.
        systems.restartInto(u"efi-0042"_s);
        QCOMPARE(calls.size(), 2);
    }

    void saysWhenTheHelperRefuses()
    {
        QList<Call> calls;
        OtherSystems systems;
        systems.setRunner(fakeHelper(&calls, twoSystems, 1));
        QTRY_COMPARE(systems.ids().size(), 2);
        QSignalSpy failed(&systems, &OtherSystems::restartFailed);
        systems.restartInto(u"efi-0004"_s);
        QCOMPARE(failed.size(), 1);
        QCOMPARE(failed.at(0).at(1).toString(), u"macOS"_s);
    }

    void searchMatchesTheWordsOfTheResult()
    {
        const QStringList phrases{u"restart into windows"_s, u"windows"_s};
        QCOMPARE(OtherSystemRunner::score(phrases, u"Windows"_s), 1.0);
        QCOMPARE(OtherSystemRunner::score(phrases, u"win"_s), 0.9);
        QCOMPARE(OtherSystemRunner::score(phrases, u"restart  in"_s), 0.9);
        QCOMPARE(OtherSystemRunner::score(phrases, u"into"_s), 0.7);
        QCOMPARE(OtherSystemRunner::score(phrases, u"wi"_s), 0.0);
        QCOMPARE(OtherSystemRunner::score(phrases, u"macos"_s), 0.0);
        QCOMPARE(OtherSystemRunner::score(phrases, u"dows"_s), 0.0);
    }
};

QTEST_GUILESS_MAIN(OtherSystemsTest)

#include "othersystemstest.moc"
