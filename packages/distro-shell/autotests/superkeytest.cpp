/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "superkey.h"

#include <KConfigGroup>
#include <KSharedConfig>
#include <QSignalSpy>
#include <QTemporaryFile>
#include <QTest>

using namespace Qt::StringLiterals;

class SuperKeyTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void defaultIsSearchInTheLinuxScheme()
    {
        QTemporaryFile file;
        QVERIFY(file.open());
        SuperKey key(KSharedConfig::openConfig(file.fileName(), KConfig::SimpleConfig));
        QCOMPARE(key.action(), u"search"_s);
        QSignalSpy search(&key, &SuperKey::searchRequested);
        key.activate();
        QCOMPARE(search.count(), 1);
    }

    void macosSchemeHasNoDefault()
    {
        QTemporaryFile file;
        QVERIFY(file.open());
        auto config = KSharedConfig::openConfig(file.fileName(), KConfig::SimpleConfig);
        config->group(u"Input"_s).writeEntry("ShortcutScheme", u"macos"_s);
        config->sync();
        SuperKey key(config);
        QCOMPARE(key.action(), u"none"_s);
        QSignalSpy search(&key, &SuperKey::searchRequested);
        key.activate();
        QCOMPARE(search.count(), 0);
    }

    void eachChoiceDoesItsOwnThing()
    {
        QTemporaryFile file;
        QVERIFY(file.open());
        auto config = KSharedConfig::openConfig(file.fileName(), KConfig::SimpleConfig);
        SuperKey key(config);
        int panorama = 0;
        key.setPanoramaHandler([&panorama] {
            ++panorama;
        });
        QSignalSpy applications(&key, &SuperKey::applicationsRequested);
        QSignalSpy app(&key, &SuperKey::appRequested);
        QSignalSpy search(&key, &SuperKey::searchRequested);

        KConfigGroup input = config->group(u"Input"_s);
        input.writeEntry("SuperKey", u"applications"_s);
        input.sync();
        key.activate();
        input.writeEntry("SuperKey", u"panorama"_s);
        input.sync();
        key.activate();
        input.writeEntry("SuperKey", u"app"_s);
        input.writeEntry("SuperKeyApp", u"org.kde.kcalc"_s);
        input.sync();
        key.activate();
        QCOMPARE(applications.count(), 1);
        QCOMPARE(panorama, 1);
        QCOMPARE(app.count(), 1);
        QCOMPARE(app.takeFirst().at(0).toString(), u"org.kde.kcalc"_s);

        // An application that is not chosen, or a value nobody knows, does nothing.
        input.writeEntry("SuperKeyApp", QString());
        input.sync();
        QCOMPARE(key.action(), u"none"_s);
        input.writeEntry("SuperKey", u"launch-missiles"_s);
        input.sync();
        key.activate();
        QCOMPARE(key.action(), u"none"_s);
        QCOMPARE(search.count(), 0);
        QCOMPARE(applications.count(), 1);
        QCOMPARE(panorama, 1);
        QCOMPARE(app.count(), 0);
    }

    void startMenuChoiceOpensOnlyTheStartMenu()
    {
        QTemporaryFile file;
        QVERIFY(file.open());
        auto config = KSharedConfig::openConfig(file.fileName(), KConfig::SimpleConfig);
        SuperKey key(config);
        int panorama = 0;
        key.setPanoramaHandler([&panorama] {
            ++panorama;
        });
        QSignalSpy startMenu(&key, &SuperKey::startMenuRequested);
        QSignalSpy search(&key, &SuperKey::searchRequested);
        QSignalSpy applications(&key, &SuperKey::applicationsRequested);
        QSignalSpy app(&key, &SuperKey::appRequested);

        KConfigGroup input = config->group(u"Input"_s);
        input.writeEntry("SuperKey", u"startmenu"_s);
        input.sync();
        QCOMPARE(key.action(), u"startmenu"_s);
        key.activate();
        QCOMPARE(startMenu.count(), 1);

        // Rapid presses: each one is a request, none is lost or doubled.
        key.activate();
        key.activate();
        QCOMPARE(startMenu.count(), 3);

        QCOMPARE(search.count(), 0);
        QCOMPARE(applications.count(), 0);
        QCOMPARE(app.count(), 0);
        QCOMPARE(panorama, 0);
    }

    void startMenuIsOptInAndSearchStaysTheDefault()
    {
        QTemporaryFile file;
        QVERIFY(file.open());
        auto config = KSharedConfig::openConfig(file.fileName(), KConfig::SimpleConfig);
        SuperKey key(config);
        QCOMPARE(key.action(), u"search"_s);

        config->group(u"Input"_s).writeEntry("ShortcutScheme", u"macos"_s);
        config->sync();
        QCOMPARE(key.action(), u"none"_s);
    }
};

QTEST_GUILESS_MAIN(SuperKeyTest)

#include "superkeytest.moc"
