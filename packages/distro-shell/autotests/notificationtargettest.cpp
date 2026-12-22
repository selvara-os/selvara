/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include <QJSValue>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QTest>
#include <QUrl>

// Which window a notification belongs to: the matcher the shell uses to
// bring an application forward after a click (NotificationTarget.js).
class NotificationTargetTest : public QObject
{
    Q_OBJECT

    QQmlEngine engine;
    QObject *target = nullptr;

    static QVariantMap win(const QString &appId, bool active = false, bool launcher = false, bool startup = false)
    {
        return {{QStringLiteral("appId"), appId},
                {QStringLiteral("active"), active},
                {QStringLiteral("launcher"), launcher},
                {QStringLiteral("startup"), startup}};
    }
    int find(const QVariantList &tasks, const QString &entry, const QString &name = {})
    {
        QVariant result;
        QMetaObject::invokeMethod(target, "find", Q_RETURN_ARG(QVariant, result), Q_ARG(QVariant, tasks), Q_ARG(QVariant, entry), Q_ARG(QVariant, name));
        return result.toInt();
    }
    bool inFront(const QVariantList &tasks, const QString &entry, const QString &name = {})
    {
        QVariant result;
        QMetaObject::invokeMethod(target, "isInFront", Q_RETURN_ARG(QVariant, result), Q_ARG(QVariant, tasks), Q_ARG(QVariant, entry), Q_ARG(QVariant, name));
        return result.toBool();
    }

private Q_SLOTS:
    void initTestCase()
    {
        QQmlComponent component(&engine);
        // The file is imported by name from its own folder.
        component.setData("import QtQml\nimport \"NotificationTarget.js\" as T\nQtObject {\n"
                          "  function find(t, e, n) { return T.find(t, e, n) }\n"
                          "  function isInFront(t, e, n) { return T.isInFront(t, e, n) }\n}",
                          QUrl::fromLocalFile(QStringLiteral(TARGET_JS)));
        target = component.create();
        QVERIFY2(target, qPrintable(component.errorString()));
    }
    void exactEntry()
    {
        QCOMPARE(find({win(QStringLiteral("org.kde.dolphin")), win(QStringLiteral("discord"))}, QStringLiteral("discord")), 1);
        QCOMPARE(find({win(QStringLiteral("discord"))}, QStringLiteral("discord.desktop")), 0);
    }
    void caseDiffers()
    {
        QCOMPARE(find({win(QStringLiteral("Discord"))}, QStringLiteral("discord")), 0);
    }
    void flatpakIdAgainstShortAppId()
    {
        QCOMPARE(find({win(QStringLiteral("thunderbird"))}, QStringLiteral("org.mozilla.Thunderbird")), 0);
        QCOMPARE(find({win(QStringLiteral("org.mozilla.Thunderbird"))}, QStringLiteral("thunderbird")), 0);
    }
    void strictestMatchWins()
    {
        // A loose match earlier in the list does not beat an exact one.
        QCOMPARE(find({win(QStringLiteral("Thunderbird")), win(QStringLiteral("thunderbird"))}, QStringLiteral("thunderbird")), 1);
    }
    void mostRecentWindowOfTheApplication()
    {
        QCOMPARE(find({win(QStringLiteral("firefox")), win(QStringLiteral("notes")), win(QStringLiteral("firefox"))}, QStringLiteral("firefox")), 0);
    }
    void launchersAndStartingWindowsAreNotTargets()
    {
        QCOMPARE(find({win(QStringLiteral("discord"), false, true), win(QStringLiteral("discord"), false, false, true)}, QStringLiteral("discord")), -1);
    }
    void otherApplication()
    {
        QCOMPARE(find({win(QStringLiteral("org.kde.dolphin"))}, QStringLiteral("discord")), -1);
        QCOMPARE(find({}, QStringLiteral("discord")), -1);
    }
    void nameWhenThereIsNoEntry()
    {
        QCOMPARE(find({win(QStringLiteral("selvara-files"))}, QString(), QStringLiteral("Selvara-Files")), 0);
        QCOMPARE(find({win(QStringLiteral("selvara-files"))}, QString(), QString()), -1);
    }
    void inFrontOnlyForTheSameApplication()
    {
        const QVariantList tasks = {win(QStringLiteral("notes"), true), win(QStringLiteral("discord"))};
        QVERIFY(!inFront(tasks, QStringLiteral("discord")));
        QVERIFY(inFront(tasks, QStringLiteral("notes")));
        QVERIFY(!inFront({win(QStringLiteral("discord"))}, QStringLiteral("discord")));
        QVERIFY(!inFront({}, QStringLiteral("discord")));
    }
};

QTEST_MAIN(NotificationTargetTest)
#include "notificationtargettest.moc"
