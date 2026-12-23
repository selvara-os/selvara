/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "calculatorcontroller.h"

#include <KAboutData>
#include <KLocalizedContext>
#include <KLocalizedString>

#include <QFont>
#include <QGuiApplication>
#include <QImage>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QScreen>
#include <QSize>
#include <QTimer>

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    KLocalizedString::setApplicationDomain(TRANSLATION_DOMAIN);
    app.setFont(QFont(QStringLiteral("Source Sans 3")));

    KAboutData about(QStringLiteral(APP_ID),
                     i18nc("@title the app's full name", "Selvara Calculator"),
                     QStringLiteral(APP_VERSION),
                     i18nc("@info", "Calculate with scientific and programmer tools"),
                     KAboutLicense::GPL_V3);
    about.setDesktopFileName(QStringLiteral(APP_ID));
    about.setOrganizationDomain(QByteArrayLiteral("selvara.org"));
    KAboutData::setApplicationData(about);
    QGuiApplication::setApplicationDisplayName(QString());
    QGuiApplication::setWindowIcon(QIcon::fromTheme(QStringLiteral(APP_ID)));

    CalculatorController calculator;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    engine.rootContext()->setContextProperty(QStringLiteral("calculator"), &calculator);
    engine.rootContext()->setContextProperty(QStringLiteral("calculatorTestView"), qEnvironmentVariable("SELVARA_CALCULATOR_TEST_VIEW"));
    engine.rootContext()->setContextProperty(QStringLiteral("calculatorTestAppearance"), qEnvironmentVariable("SELVARA_CALCULATOR_TEST_APPEARANCE"));
    engine.rootContext()->setContextProperty(QStringLiteral("calculatorTestCapture"), qEnvironmentVariable("SELVARA_CALCULATOR_CAPTURE"));
    engine.loadFromModule(QStringLiteral("SelvaraCalculator"), QStringLiteral("Main"));
    if (engine.rootObjects().isEmpty()) {
        return 1;
    }

    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    if (!window) return 1;
    const int testWidth = qEnvironmentVariableIntValue("SELVARA_CALCULATOR_TEST_WIDTH");
    const int testHeight = qEnvironmentVariableIntValue("SELVARA_CALCULATOR_TEST_HEIGHT");
    if (testWidth > 0 && testHeight > 0) {
        window->resize(testWidth, testHeight);
    } else {
        if (const auto *screen = window->screen()) {
            const auto available = screen->availableSize();
            const QSize usable(qMax(1, available.width() - 48), qMax(1, available.height() - 48));
            window->setMinimumSize(window->minimumSize().boundedTo(usable));
            window->resize(window->size().boundedTo(usable));
        }
    }
    window->showNormal();
    if (!qEnvironmentVariable("SELVARA_CALCULATOR_CAPTURE").isEmpty()) {
        const int configuredDelay = qEnvironmentVariableIntValue("SELVARA_CALCULATOR_CAPTURE_DELAY_MS");
        const int delay = qBound(700, configuredDelay > 0 ? configuredDelay : 1400, 5000);
        QTimer::singleShot(delay, window, [window, &app] {
            const QImage image = window->grabWindow();
            const QString path = qEnvironmentVariable("SELVARA_CALCULATOR_CAPTURE");
            if (image.isNull() || !image.save(path)) {
                qWarning("Calculator UI capture could not be saved");
            }
            QTimer::singleShot(100, &app, &QCoreApplication::quit);
        });
    }
    return app.exec();
}
