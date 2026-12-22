/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "assistantpreferences.h"

#include <QSettings>
#include <QTemporaryDir>
#include <QTest>

class AssistantPreferencesTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void defaultsToSystemAndPersistsOverride()
    {
        QTemporaryDir config;
        QVERIFY(config.isValid());
        QSettings::setPath(QSettings::NativeFormat, QSettings::UserScope, config.path());
        QSettings::setDefaultFormat(QSettings::NativeFormat);

        {
            AssistantPreferences preferences;
            QCOMPARE(preferences.appearanceMode(), QStringLiteral("System"));
            preferences.setAppearanceMode(QStringLiteral("Dark"));
            QCOMPARE(preferences.appearanceMode(), QStringLiteral("Dark"));
        }

        AssistantPreferences reloaded;
        QCOMPARE(reloaded.appearanceMode(), QStringLiteral("Dark"));
        reloaded.setAppearanceMode(QStringLiteral("invalid"));
        QCOMPARE(reloaded.appearanceMode(), QStringLiteral("Dark"));
        reloaded.setAppearanceMode(QStringLiteral("Light"));
        QCOMPARE(reloaded.appearanceMode(), QStringLiteral("Light"));
    }
};

QTEST_GUILESS_MAIN(AssistantPreferencesTest)
#include "assistantpreferencestest.moc"
