/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "unitname.h"

#include <QTest>

using namespace Qt::Literals::StringLiterals;

// The app id of the units KIO, Flatpak and other launchers start, and the
// units that are never apps.
class UnitNameTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void appId_data()
    {
        QTest::addColumn<QString>("unit");
        QTest::addColumn<QString>("appId");
        // KIO 6.13 on systemd 257 (systemdprocessrunner.cpp): a transient service.
        QTest::newRow("kio service") << u"app-org.kde.dolphin@0f1e2d3c4b5a69788796a5b4c3d2e1f0.service"_s << u"org.kde.dolphin"_s;
        // KIO escapes "-" as \x2d (KProcessRunner::escapeUnitName).
        QTest::newRow("kio escaped") << u"app-Alacritty\\x2dgpu@0123456789abcdef0123456789abcdef.service"_s << u"Alacritty-gpu"_s;
        // KIO's scope mode (older systemd).
        QTest::newRow("kio scope") << u"app-org.kde.kate-0123456789abcdef0123456789abcdef.scope"_s << u"org.kde.kate"_s;
        // Flatpak.
        QTest::newRow("flatpak") << u"app-flatpak-io.gitlab.librewolf\\x2dcommunity-4242.scope"_s << u"io.gitlab.librewolf-community"_s;
        // The systemd desktop convention with a launcher.
        QTest::newRow("launcher") << u"app-gnome-org.gnome.Maps-5678.scope"_s << u"org.gnome.Maps"_s;
        QTest::newRow("service without random") << u"app-org.example.Tool.service"_s << u"org.example.Tool"_s;
        // Never apps.
        QTest::newRow("shell") << u"selvara-shell.service"_s << QString();
        QTest::newRow("kwin") << u"plasma-kwin_wayland.service"_s << QString();
        QTest::newRow("slice") << u"app.slice"_s << QString();
        QTest::newRow("app slice child") << u"app-org.kde.dolphin.slice"_s << QString();
        QTest::newRow("bare") << u"app-.scope"_s << QString();
        QTest::newRow("path") << u"app-../x-1.scope"_s << QString();
        QTest::newRow("too many parts") << u"app-a-b-c-d.scope"_s << QString();
    }

    void appId()
    {
        QFETCH(QString, unit);
        QFETCH(QString, appId);
        QCOMPARE(UnitName::appId(unit), appId);
        QCOMPARE(UnitName::isApp(unit), !appId.isEmpty());
    }

    void flatpak()
    {
        QVERIFY(UnitName::isFlatpak(u"app-flatpak-org.mozilla.firefox-12.scope"_s));
        QVERIFY(!UnitName::isFlatpak(u"app-org.mozilla.firefox@0123.service"_s));
    }

    void unescape()
    {
        QCOMPARE(UnitName::unescape(u"a\\x2db\\x2fc"), u"a-b/c"_s);
        QCOMPARE(UnitName::unescape(u"trailing\\x2"), u"trailing\\x2"_s);
        QCOMPARE(UnitName::unescape(u"not\\xzz"), u"not\\xzz"_s);
    }
};

QTEST_GUILESS_MAIN(UnitNameTest)
#include "unitnametest.moc"
