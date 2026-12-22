/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "notificationlog.h"

#include <QQmlComponent>
#include <QQmlEngine>
#include <QStandardItemModel>
#include <QTemporaryDir>
#include <QTest>

class NotificationPopupPolicyTest : public QObject
{
    Q_OBJECT

    QQmlEngine engine;
    QObject *policy = nullptr;

    int popupUrgencies(bool inhibited, bool allowCritical, bool allowLow)
    {
        QVariant result;
        QMetaObject::invokeMethod(policy, "popupUrgencies", Q_RETURN_ARG(QVariant, result),
                                  Q_ARG(QVariant, inhibited), Q_ARG(QVariant, allowCritical), Q_ARG(QVariant, allowLow));
        return result.toInt();
    }

private Q_SLOTS:
    void initTestCase()
    {
        QQmlComponent component(&engine);
        component.setData("import QtQml\nimport \"NotificationPopupPolicy.js\" as Policy\nQtObject {\n"
                          "  function popupUrgencies(i, c, l) { return Policy.popupUrgencies(i, c, l, 1, 2, 4) }\n"
                          "  function isInhibited(u, n, a, m, x) { return Policy.isInhibited(u, n, a, m, x) }\n}",
                          QUrl::fromLocalFile(QStringLiteral(TARGET_JS)));
        policy = component.create();
        QVERIFY2(policy, qPrintable(component.errorString()));
    }

    void manualDndSuppressesPopupsAndDisablingRestoresThem()
    {
        QCOMPARE(popupUrgencies(true, false, true), 0);
        QCOMPARE(popupUrgencies(false, false, false), 2 | 4);
    }

    void explicitCriticalExceptionOnlyAllowsCriticalUrgency()
    {
        QCOMPARE(popupUrgencies(true, true, true), 4);
        QCOMPARE(popupUrgencies(true, false, false), 0);
    }

    void detectsDeadlineApplicationAndMirroringInhibitions()
    {
        const auto inhibited = [this](qint64 until, bool byApp, bool mirrored, bool inhibitWhenMirrored) {
            QVariant result;
            QMetaObject::invokeMethod(policy, "isInhibited", Q_RETURN_ARG(QVariant, result),
                                      Q_ARG(QVariant, until), Q_ARG(QVariant, qint64(1000)), Q_ARG(QVariant, byApp),
                                      Q_ARG(QVariant, mirrored), Q_ARG(QVariant, inhibitWhenMirrored));
            return result.toBool();
        };
        QVERIFY(inhibited(2000, false, false, false));
        QVERIFY(!inhibited(1000, false, false, false));
        QVERIFY(inhibited(0, true, false, false));
        QVERIFY(inhibited(0, false, true, true));
        QVERIFY(!inhibited(0, false, true, false));
    }

    void suppressedPopupNotificationRemainsInHistory()
    {
        QCOMPARE(popupUrgencies(true, false, false), 0);

        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        NotificationLog history(directory.filePath(QStringLiteral("history.json")));
        QStandardItemModel incoming;
        incoming.setItemRoleNames({{Qt::UserRole + 1, "notificationId"},
                                   {Qt::UserRole + 2, "applicationName"},
                                   {Qt::UserRole + 3, "summary"},
                                   {Qt::UserRole + 4, "body"},
                                   {Qt::UserRole + 5, "created"}});
        history.attach(&incoming);

        auto *notification = new QStandardItem;
        notification->setData(17, Qt::UserRole + 1);
        notification->setData(QStringLiteral("Mail"), Qt::UserRole + 2);
        notification->setData(QStringLiteral("New message"), Qt::UserRole + 3);
        notification->setData(QStringLiteral("The message remains available in history."), Qt::UserRole + 4);
        notification->setData(QDateTime::currentDateTime(), Qt::UserRole + 5);
        incoming.appendRow(notification);

        QCOMPARE(history.count(), 1);
        QCOMPARE(history.data(history.index(0), NotificationLog::SummaryRole).toString(), QStringLiteral("New message"));
    }
};

QTEST_GUILESS_MAIN(NotificationPopupPolicyTest)
#include "notificationpopuppolicytest.moc"
