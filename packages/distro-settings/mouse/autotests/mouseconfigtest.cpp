// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "mouseconfig.h"

#include <KConfigGroup>

#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

class MouseConfigTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void doubleClick()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(u"kdeglobals"_s);
        auto config = KSharedConfig::openConfig(path, KConfig::SimpleConfig);
        config->group(u"KDE"_s).writeEntry("LookAndFeelPackage", u"kept"_s);
        QCOMPARE(MouseConfig::doubleClickInterval(config), MouseConfig::defaultDoubleClick);
        MouseConfig::setDoubleClickInterval(config, 600);
        config->reparseConfiguration();
        QCOMPARE(MouseConfig::doubleClickInterval(config), 600);
        MouseConfig::setDoubleClickInterval(config, 5000);
        QCOMPARE(MouseConfig::doubleClickInterval(config), MouseConfig::longestDoubleClick);
        MouseConfig::resetDoubleClickInterval(config);
        config->reparseConfiguration();
        QVERIFY(!config->group(u"KDE"_s).hasKey("DoubleClickInterval"));
        QCOMPARE(config->group(u"KDE"_s).readEntry("LookAndFeelPackage"), u"kept"_s);
    }
};

QTEST_GUILESS_MAIN(MouseConfigTest)

#include "mouseconfigtest.moc"
