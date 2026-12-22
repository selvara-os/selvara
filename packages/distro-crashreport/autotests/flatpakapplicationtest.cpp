// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "flatpakapplication.h"

#include <QTest>

using namespace Qt::StringLiterals;

class FlatpakApplicationTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void detectsApplicationFromCoredumpCgroup()
    {
        const QString apps = u"org.mozilla.firefox\tFirefox\t161.0\torg.freedesktop.Platform/x86_64/25.08\tx86_64\tstable\tuser\n"
                            u"org.kde.kdenlive\tKdenlive\t26.08.3\torg.kde.Platform/x86_64/6.11\tx86_64\tstable\tuser\n"_s;
        const auto details = FlatpakApplication::fromCoredump(
            u"/app/bin/kdenlive"_s,
            u"/user.slice/user-1000.slice/user@1000.service/app.slice/app-flatpak-org.kde.kdenlive-1474439279.scope"_s,
            {},
            apps);

        QVERIFY(details.isFlatpak);
        QCOMPARE(details.id, u"org.kde.kdenlive"_s);
        QCOMPARE(details.name, u"Kdenlive"_s);
        QCOMPARE(details.version, u"26.08.3"_s);
        QCOMPARE(details.runtime, u"org.kde.Platform/x86_64/6.11"_s);
        QCOMPARE(details.architecture, u"x86_64"_s);
        QCOMPARE(details.branch, u"stable"_s);
        QCOMPARE(details.installation, u"user"_s);
    }

    void trustsOnlyTheFlatpakIdEnvironmentKey()
    {
        QByteArray env;
        for (const QByteArray &entry : {QByteArray("FLATPAK_ID=org.kde.kdenlive"),
                                        QByteArray("QT_QPA_PLATFORM=wayland"),
                                        QByteArray("QT_QUICK_CONTROLS_STYLE=org.selvara.controls"),
                                        QByteArray("HOME=/home/test"),
                                        QByteArray("API_TOKEN=secret-value"),
                                        QByteArray("LD_PRELOAD=/tmp/evil.so")}) {
            env += entry + '\0';
        }
        const auto selected = FlatpakApplication::selectedEnvironment(env);
        QCOMPARE(selected.value(u"FLATPAK_ID"_s).toString(), u"org.kde.kdenlive"_s);
        QCOMPARE(selected.value(u"QT_QPA_PLATFORM"_s).toString(), u"wayland"_s);
        QCOMPARE(selected.value(u"QT_QUICK_CONTROLS_STYLE"_s).toString(), u"org.selvara.controls"_s);
        QVERIFY(!selected.contains(u"HOME"_s));
        QVERIFY(!selected.contains(u"API_TOKEN"_s));
        QVERIFY(!selected.contains(u"LD_PRELOAD"_s));
    }

    void base64JournalEnvironmentIsSupported()
    {
        QByteArray raw("QT_QPA_PLATFORM=xcb");
        raw += '\0';
        raw += "__GLX_VENDOR_LIBRARY_NAME=nvidia";
        raw += '\0';
        const QByteArray journalValue = "base64:" + raw.toBase64();
        const auto selected = FlatpakApplication::selectedEnvironment(journalValue);
        QCOMPARE(selected.value(u"QT_QPA_PLATFORM"_s).toString(), u"xcb"_s);
        QCOMPARE(selected.value(u"__GLX_VENDOR_LIBRARY_NAME"_s).toString(), u"nvidia"_s);
    }

    void reportsFlatpakWithoutGuessingAnId()
    {
        const auto details = FlatpakApplication::fromCoredump(u"/app/bin/kdenlive"_s, {}, {}, {});
        QVERIFY(details.isFlatpak);
        QVERIFY(details.id.isEmpty());
        QVERIFY(details.name == u"kdenlive"_s);
    }

    void nativeDebianExecutablesStayOnTheNativePath()
    {
        const auto details = FlatpakApplication::fromCoredump(u"/usr/bin/kdenlive"_s, {}, {}, {});
        QVERIFY(!details.isFlatpak);
        QVERIFY(details.id.isEmpty());
    }

    void doesNotMatchAnUninstalledLookalikeId()
    {
        const auto details = FlatpakApplication::fromCoredump(
            u"/app/bin/kdenlive"_s,
            u"/user.slice/app-flatpak-org.kde.kdenlive-123.scope"_s,
            {},
            u"org.kde.kdenlive2\tOther\t1.0\truntime/x86_64/1\tx86_64\tstable\tuser\n"_s);
        QVERIFY(details.isFlatpak);
        QVERIFY(details.id.isEmpty());
    }
};

QTEST_APPLESS_MAIN(FlatpakApplicationTest)
#include "flatpakapplicationtest.moc"
