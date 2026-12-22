// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Draws one scene of Shots.qml to a picture, or tries the keyboard on the
// menu and prints what happened.
//
//   whisper-shots QMLDIR DOMAIN SCENE OUT
//
// SCENE: level, menu, menu-muted, keys (the keyboard on the menu) or wheel
// (wheel and touchpad events through the real handler). QMLDIR holds Shots.qml and the
// components it uses. DOMAIN is the translation domain of the shell.
#include <KLocalizedContext>
#include <KLocalizedString>

#include <QDir>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QPointingDevice>
#include <QQuickWindow>
#include <QTextStream>
#include <QTimer>

#include <qpa/qwindowsysteminterface.h>

static void press(QQuickWindow *window, int key)
{
    for (const QEvent::Type type : {QEvent::KeyPress, QEvent::KeyRelease}) {
        QKeyEvent event(type, key, Qt::NoModifier);
        QCoreApplication::sendEvent(window, &event);
    }
}

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    if (argc < 5) {
        return 2;
    }
    const QString dir = QString::fromLocal8Bit(argv[1]);
    KLocalizedString::setApplicationDomain(argv[2]);
    const QString scene = QString::fromLocal8Bit(argv[3]);
    const QString out = QString::fromLocal8Bit(argv[4]);

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    engine.setInitialProperties({{QStringLiteral("scene"), scene}});
    engine.load(QUrl::fromLocalFile(QDir(dir).filePath(QStringLiteral("Shots.qml"))));
    if (engine.rootObjects().isEmpty()) {
        return 3;
    }
    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    QTimer::singleShot(1500, &app, [&]() {
        QTextStream text(stdout);
        if (scene == QLatin1String("keys")) {
            auto *root = engine.rootObjects().first();
            QMetaObject::invokeMethod(root, "focusSlider");
            auto report = [&](const char *what) {
                QVariant value;
                QMetaObject::invokeMethod(root, "report", Q_RETURN_ARG(QVariant, value));
                text << what << ": " << value.toString() << "\n";
            };
            report("start");
            press(window, Qt::Key_Right);
            press(window, Qt::Key_Right);
            report("after two Right");
            press(window, Qt::Key_Left);
            report("after Left");
            press(window, Qt::Key_Down);
            report("after Down");
            press(window, Qt::Key_Return);
            report("after Return on the next row");
            press(window, Qt::Key_Down);
            report("after Down again");
            press(window, Qt::Key_Up);
            press(window, Qt::Key_Up);
            report("after Up twice");
            text.flush();
            app.quit();
            return;
        }
        if (scene == QLatin1String("wheel")) {
            // Events as the platform delivers them: a notch of a mouse
            // wheel, and the pixels of a touchpad on a device of its own.
            const QPointF at(100, 100);
            auto *mouse = QPointingDevice::primaryPointingDevice();
            auto *touchpad = new QPointingDevice(QStringLiteral("test touchpad"), 7, QInputDevice::DeviceType::TouchPad,
                                                 QPointingDevice::PointerType::Finger, QInputDevice::Capability::Position | QInputDevice::Capability::Scroll, 1, 0);
            QWindowSystemInterface::registerInputDevice(touchpad);
            // One notch up, one notch down (a wheel gives no pixels).
            QWindowSystemInterface::handleWheelEvent(window, 1, mouse, at, at, QPoint(), QPoint(0, 120));
            QWindowSystemInterface::handleWheelEvent(window, 2, mouse, at, at, QPoint(), QPoint(0, -120));
            // A touchpad gives pixels, and angles as well.
            QWindowSystemInterface::handleWheelEvent(window, 3, touchpad, at, at, QPoint(0, 15), QPoint(0, 22));
            QWindowSystemInterface::handleWheelEvent(window, 4, touchpad, at, at, QPoint(0, -9), QPoint(0, -13));
            // A touchpad that gives only angles counts as a wheel.
            QWindowSystemInterface::handleWheelEvent(window, 5, touchpad, at, at, QPoint(), QPoint(0, 60));
            QWindowSystemInterface::flushWindowSystemEvents();
            QVariant value;
            QMetaObject::invokeMethod(engine.rootObjects().first(), "wheelReport", Q_RETURN_ARG(QVariant, value));
            text << "wheel events: " << value.toString() << "\n";
            text.flush();
            app.quit();
            return;
        }
        window->grabWindow().save(out);
        app.quit();
    });
    return app.exec();
}
