// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <QTest>

#include "glrefs.h"

using namespace Qt::StringLiterals;
using GlRefs::Candidate;

class GlRefsCheck : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void suffix_data()
    {
        QTest::addColumn<QString>("version");
        QTest::addColumn<QString>("expected");
        QTest::newRow("three parts") << u"550.163.01\n"_s << u"nvidia-550-163-01"_s;
        QTest::newRow("two parts") << u"470.256"_s << u"nvidia-470-256"_s;
        QTest::newRow("empty") << QString() << QString();
        QTest::newRow("not a version") << u"../etc"_s << QString();
        QTest::newRow("one number") << u"550"_s << QString();
    }
    void suffix()
    {
        QFETCH(QString, version);
        QFETCH(QString, expected);
        QCOMPARE(GlRefs::nvidiaExtensionSuffix(version), expected);
    }

    void metadata()
    {
        const QByteArray steam =
            "[Application]\nname=com.valvesoftware.Steam\nruntime=org.freedesktop.Platform/x86_64/25.08\n"
            "[Extension org.freedesktop.Platform.Compat.i386]\ndirectory=lib/i386-linux-gnu\n";
        QCOMPARE(GlRefs::runtimeOfMetadata(steam), u"org.freedesktop.Platform/x86_64/25.08"_s);
        QVERIFY(GlRefs::wantsGl32(steam));
        const QByteArray plain = "[Application]\nname=org.example.App\nruntime=org.kde.Platform/x86_64/6.9\n";
        QVERIFY(!GlRefs::wantsGl32(plain));
        QCOMPARE(GlRefs::runtimeOfMetadata("[Runtime]\nname=x\nruntime=no\n"), QString());
    }

    void steamOnDriver550()
    {
        const QList<Candidate> related = {
            {u"runtime/org.freedesktop.Platform.GL.default/x86_64/25.08"_s, true},
            {u"runtime/org.freedesktop.Platform.GL.nvidia-550-163-01/x86_64/1.4"_s, true},
            {u"runtime/org.freedesktop.Platform.GL.nvidia-535-104-05/x86_64/1.4"_s, false},
            {u"runtime/org.freedesktop.Platform.GL32.default/x86_64/25.08extra"_s, false},
            {u"runtime/org.freedesktop.Platform.GL32.default/x86_64/25.08"_s, false},
            {u"runtime/org.freedesktop.Platform.GL32.nvidia-550-163-01/x86_64/1.4"_s, false},
            {u"runtime/org.freedesktop.Platform.Locale/x86_64/25.08"_s, true},
        };
        const QStringList refs = GlRefs::refsToAdd(related, u"25.08"_s, true, u"nvidia-550-163-01"_s, {});
        const QStringList expected = {
            u"runtime/org.freedesktop.Platform.GL.default/x86_64/25.08"_s,
            u"runtime/org.freedesktop.Platform.GL.nvidia-550-163-01/x86_64/1.4"_s,
            u"runtime/org.freedesktop.Platform.GL32.default/x86_64/25.08"_s,
            u"runtime/org.freedesktop.Platform.GL32.nvidia-550-163-01/x86_64/1.4"_s,
        };
        QCOMPARE(refs, expected);
    }

    void installedAreSkipped()
    {
        const QList<Candidate> related = {
            {u"runtime/org.freedesktop.Platform.GL.default/x86_64/25.08"_s, true},
            {u"runtime/org.freedesktop.Platform.GL32.default/x86_64/25.08"_s, false},
        };
        const QSet<QString> installed = {u"runtime/org.freedesktop.Platform.GL.default/x86_64/25.08"_s};
        QCOMPARE(GlRefs::refsToAdd(related, u"25.08"_s, true, QString(), installed),
                 QStringList{u"runtime/org.freedesktop.Platform.GL32.default/x86_64/25.08"_s});
    }

    void appWithout32BitGetsNone32()
    {
        const QList<Candidate> related = {
            {u"runtime/org.freedesktop.Platform.GL32.default/x86_64/25.08"_s, false},
            {u"runtime/org.freedesktop.Platform.GL32.nvidia-550-163-01/x86_64/1.4"_s, false},
            {u"runtime/org.freedesktop.Platform.GL.nvidia-550-163-01/x86_64/1.4"_s, true},
        };
        QCOMPARE(GlRefs::refsToAdd(related, u"25.08"_s, false, u"nvidia-550-163-01"_s, {}),
                 QStringList{u"runtime/org.freedesktop.Platform.GL.nvidia-550-163-01/x86_64/1.4"_s});
    }

    void noNvidiaModuleNoNvidiaRefs()
    {
        const QList<Candidate> related = {
            {u"runtime/org.freedesktop.Platform.GL.nvidia-550-163-01/x86_64/1.4"_s, true},
        };
        QVERIFY(GlRefs::refsToAdd(related, u"25.08"_s, true, QString(), {}).isEmpty());
        QVERIFY(GlRefs::nvidiaRefs(u"x86_64"_s, QString(), true).isEmpty());
    }

    void fallbackRefs()
    {
        QCOMPARE(GlRefs::nvidiaRefs(u"x86_64"_s, u"nvidia-550-163-01"_s, true),
                 (QStringList{u"runtime/org.freedesktop.Platform.GL.nvidia-550-163-01/x86_64/1.4"_s,
                              u"runtime/org.freedesktop.Platform.GL32.nvidia-550-163-01/x86_64/1.4"_s}));
        QCOMPARE(GlRefs::nvidiaRefs(u"aarch64"_s, u"nvidia-550-163-01"_s, true).size(), 1);
    }
};

QTEST_APPLESS_MAIN(GlRefsCheck)
#include "glrefscheck.moc"
