// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "hostframedriver.h"

#include <QElapsedTimer>
#include <QGuiApplication>
#include <QSignalSpy>
#include <QTest>
#include <QVariantAnimation>
#include <QWindow>

// The driver that paces Quick Look inside the window of Files steps animations
// once per frame of the host window, and no faster, and ends with the
// animation.
class HostFrameDriverTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void stepsOncePerFrame()
    {
        QWindow host;
        host.resize(200, 200);
        host.show();
        QVERIFY(QTest::qWaitForWindowExposed(&host));

        HostFrameDriver driver(&host);
        driver.install();

        QVariantAnimation animation;
        animation.setStartValue(0.0);
        animation.setEndValue(1.0);
        animation.setDuration(400);
        int changes = 0;
        QObject::connect(&animation, &QVariantAnimation::valueChanged, this, [&] {
            ++changes;
            // The view is drawn after each step.
            QMetaObject::invokeMethod(&driver, &HostFrameDriver::viewDrawn, Qt::QueuedConnection);
        });
        QElapsedTimer took;
        took.start();
        animation.start();
        QVERIFY(QTest::qWaitFor([&] { return animation.state() == QAbstractAnimation::Stopped; }, 3000));
        const qint64 ms = took.elapsed();
        const double interval = HostFrameDriver::frameInterval() * 1000;
        // One step for each refresh interval of the animation's length, and
        // not many more (a free-running chain would step every millisecond).
        QVERIFY2(changes >= 4, qPrintable(QString::number(changes)));
        QVERIFY2(changes <= ms / interval * 1.6 + 3, qPrintable(QStringLiteral("%1 steps in %2 ms (interval %3)").arg(changes).arg(ms).arg(interval)));
        QCOMPARE(animation.currentValue().toDouble(), 1.0);
        QVERIFY(driver.steps() >= changes);
    }

    void fallsBackToTheTimerWhenNoFrameComes()
    {
        QWindow host;
        host.resize(200, 200);
        host.show();
        QVERIFY(QTest::qWaitForWindowExposed(&host));
        HostFrameDriver driver(&host);
        driver.install();
        QVariantAnimation animation;
        animation.setStartValue(0);
        animation.setEndValue(100);
        animation.setDuration(250);
        animation.start();
        // Nothing ever reports a drawn view.
        QVERIFY(QTest::qWaitFor([&] { return animation.state() == QAbstractAnimation::Stopped; }, 3000));
        QCOMPARE(animation.currentValue().toInt(), 100);
    }
};

QTEST_MAIN(HostFrameDriverTest)
#include "hostframedrivertest.moc"
