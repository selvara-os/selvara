/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include <QQmlComponent>
#include <QQmlEngine>
#include <QTest>

class SoundMarkPolicyTest : public QObject
{
    Q_OBJECT

    QQmlEngine engine;
    QObject *policy = nullptr;

    QVariantMap playbackChanged(bool playing, bool taskRunning, bool shown, bool timerRunning)
    {
        QVariant result;
        const bool invoked = QMetaObject::invokeMethod(policy, "playbackChanged", Q_RETURN_ARG(QVariant, result),
                                                       Q_ARG(QVariant, playing), Q_ARG(QVariant, taskRunning),
                                                       Q_ARG(QVariant, shown), Q_ARG(QVariant, timerRunning));
        Q_ASSERT(invoked);
        return result.toMap();
    }

private Q_SLOTS:
    void initTestCase()
    {
        QQmlComponent component(&engine);
        component.setData("import QtQml\nimport \"SoundMarkPolicy.js\" as Policy\nQtObject {\n"
                          "  function playbackChanged(p, r, s, t) { return Policy.playbackChanged(p, r, s, t) }\n"
                          "  function expired() { return Policy.expired() }\n}",
                          QUrl::fromLocalFile(QStringLiteral(TARGET_JS)));
        policy = component.create();
        QVERIFY2(policy, qPrintable(component.errorString()));
    }

    void playbackShowsMarkAndCancelsExpiry()
    {
        const auto state = playbackChanged(true, true, false, true);
        QVERIFY(state.value(QStringLiteral("shown")).toBool());
        QVERIFY(state.value(QStringLiteral("stopTimer")).toBool());
        QVERIFY(!state.value(QStringLiteral("startTimer")).toBool());
    }

    void stoppedPlaybackKeepsMarkUntilExpiry()
    {
        const auto state = playbackChanged(false, true, true, false);
        QVERIFY(state.value(QStringLiteral("shown")).toBool());
        QVERIFY(state.value(QStringLiteral("startTimer")).toBool());
        QVERIFY(!state.value(QStringLiteral("stopTimer")).toBool());
    }

    void resumedPlaybackCancelsPendingExpiry()
    {
        const auto state = playbackChanged(true, true, true, true);
        QVERIFY(state.value(QStringLiteral("shown")).toBool());
        QVERIFY(state.value(QStringLiteral("stopTimer")).toBool());
        QVERIFY(!state.value(QStringLiteral("startTimer")).toBool());
    }

    void endedTaskClearsMarkImmediately()
    {
        const auto state = playbackChanged(false, false, true, true);
        QVERIFY(!state.value(QStringLiteral("shown")).toBool());
        QVERIFY(state.value(QStringLiteral("stopTimer")).toBool());
        QVERIFY(!state.value(QStringLiteral("startTimer")).toBool());
    }

    void expiryClearsMark()
    {
        QVariant result;
        QVERIFY(QMetaObject::invokeMethod(policy, "expired", Q_RETURN_ARG(QVariant, result)));
        QVERIFY(!result.toBool());
    }
};

QTEST_GUILESS_MAIN(SoundMarkPolicyTest)
#include "soundmarkpolicytest.moc"
