// SPDX-License-Identifier: GPL-3.0-or-later
// Run only on an isolated virtual KWin Wayland socket.

#include <KWindowEffects>
#include <QBackingStore>
#include <QGuiApplication>
#include <QPainter>
#include <QTimer>
#include <QWindow>

int main(int argc, char **argv)
{
    if (qgetenv("WAYLAND_DISPLAY") != "selvara-f54-test" || qEnvironmentVariableIsSet("WAYLAND_SOCKET")) {
        qCritical("Use the isolated selvara-f54-test Wayland socket.");
        return 2;
    }
    QGuiApplication app(argc, argv);
    const bool blur = !app.arguments().contains(QStringLiteral("--no-blur"));
    QWindow window;
    auto format = window.format();
    format.setAlphaBufferSize(8);
    window.setFormat(format);
    window.setFlags(Qt::FramelessWindowHint);
    window.resize(320, 220);
    QBackingStore store(&window);
    window.show();
    int index = 0;
    const QList<int> widths{128, 128, 128, 2, 2, 2, 128, 128, 128};
    QTimer timer;
    QObject::connect(&timer, &QTimer::timeout, &app, [&] {
        if (!window.isExposed())
            return;
        if (index == widths.size()) {
            app.quit();
            return;
        }
        const int width = widths[index++];
        qInfo("blur-probe width=%d", width);
        if (blur)
            KWindowEffects::enableBlurBehind(&window, true, QRegion(10, 10, width, 128));
        store.resize(window.size());
        const QRegion damage(QRect(QPoint(), window.size()));
        store.beginPaint(damage);
        QPainter painter(store.paintDevice());
        painter.setCompositionMode(QPainter::CompositionMode_Source);
        painter.fillRect(damage.boundingRect(), QColor(20, 20, 20, 120));
        painter.end();
        store.endPaint();
        store.flush(damage);
    });
    timer.start(200);
    QTimer::singleShot(4000, &app, [&] { app.exit(3); });
    return app.exec();
}
