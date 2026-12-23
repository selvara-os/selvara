// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "desktopsconfig.h"

#include <KConfigGroup>

#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;
using namespace DesktopsConfig;

class DesktopsConfigTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void readsAndWrites()
    {
        QTemporaryDir dir;
        auto config = KSharedConfig::openConfig(dir.filePath(u"kwinrc"_s), KConfig::SimpleConfig);
        config->group(u"Desktops"_s).writeEntry("Number", 3);
        QCOMPARE(animation(config), Animation::Slide);
        QVERIFY(!wraps(config));
        setAnimation(config, Animation::Fade);
        setWraps(config, true);
        config->reparseConfiguration();
        QCOMPARE(animation(config), Animation::Fade);
        QVERIFY(wraps(config));
        QCOMPARE(config->group(u"Plugins"_s).readEntry("slideEnabled", true), false);
        setAnimation(config, Animation::None);
        QCOMPARE(animation(config), Animation::None);
        reset(config);
        config->reparseConfiguration();
        QCOMPARE(animation(config), Animation::Slide);
        QVERIFY(!wraps(config));
        QCOMPARE(config->group(u"Desktops"_s).readEntry("Number", 0), 3);
    }
};

QTEST_GUILESS_MAIN(DesktopsConfigTest)

#include "desktopsconfigtest.moc"
