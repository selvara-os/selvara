/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "controller.h"

#include <KConfig>
#include <KConfigGroup>
#include <KLocalizedContext>
#include <KLocalizedString>
#include <LayerShellQt/Window>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>

using namespace Qt::StringLiterals;

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    KLocalizedString::setApplicationDomain(TRANSLATION_DOMAIN);
    app.setApplicationName(u"@DISTRO_ID@-keyboard"_s);
    app.setDesktopFileName(u"@DISTRO_ID@-keyboard"_s);
    app.setApplicationVersion(u"@DISTRO_VERSION@"_s);
    app.setQuitOnLastWindowClosed(false);
    // Only on Wayland: elsewhere there is no way to stay at the edge without
    // taking the focus, and none to type.
    if (!app.nativeInterface<QNativeInterface::QWaylandApplication>()) {
        return 0;
    }

    // The login entry: nothing happens unless the user turned on "Open at
    // login" in Settings > Accessibility.
    if (app.arguments().contains(u"--login"_s)
        && !KConfig(u"@DISTRO_ID@rc"_s).group(u"Keyboard"_s).readEntry("OpenAtLogin", false)) {
        return 0;
    }

    const QString service = u"org.@DISTRO_ID@.Keyboard"_s;
    const QString path = u"/Keyboard"_s;
    auto bus = QDBusConnection::sessionBus();
    // One keyboard: a second start asks the first one and leaves.
    if (!bus.registerService(service)) {
        const QString method = app.arguments().contains(u"--toggle"_s) ? u"Toggle"_s : u"Show"_s;
        bus.call(QDBusMessage::createMethodCall(service, path, service, method));
        return 0;
    }

    Controller controller;
    bus.registerObject(path, &controller, QDBusConnection::ExportScriptableContents);

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    engine.rootContext()->setContextProperty(u"keyboard"_s, &controller);
    engine.loadFromModule(u"SelvaraKeyboard"_s, u"Main"_s);
    auto *window = engine.rootObjects().isEmpty() ? nullptr : qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    if (!window) {
        return 1;
    }

    // Before the surface exists: a layer of the desktop that never takes
    // the focus, along the bottom, above the taskbar's reserved space.
    auto *layer = LayerShellQt::Window::get(window);
    layer->setScope(u"@DISTRO_ID@-keyboard"_s);
    layer->setLayer(LayerShellQt::Window::LayerOverlay);
    layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
    layer->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorBottom | LayerShellQt::Window::AnchorLeft
                                                   | LayerShellQt::Window::AnchorRight));
    layer->setScreenConfiguration(LayerShellQt::Window::ScreenFromCompositor);

    // No space of its own is reserved: KWin then places the keyboard above
    // the taskbar. Reserving it on this layer would take the screen's edge
    // from the taskbar and push it up.
    QObject::connect(&controller, &Controller::shownChanged, window, [window, &controller] {
        if (controller.shown()) {
            window->show();
        }
    });
    // The compositor closes the surface when its screen goes away: the
    // keyboard is then hidden, and can be opened again.
    QObject::connect(window, &QWindow::visibleChanged, &controller, [&controller](bool visible) {
        if (!visible) {
            controller.Hide();
        }
    });
    controller.Show();
    return app.exec();
}
