/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "settingsbackend.h"

#include <KAboutData>
#include <KDBusService>
#include <KLocalizedContext>
#include <KLocalizedString>
#include <KWindowSystem>
#include <QApplication>
#include <QCommandLineParser>
#include <QIcon>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QTimer>

using namespace Qt::StringLiterals;

// @DISTRO_NAME@ Settings (ADR-0167): one window with a sidebar of sections
// and the chosen page beside it. "@DISTRO_ID@-settings PAGE" opens a page,
// also in the window already running.
int main(int argc, char **argv)
{
    // The controls of every page are drawn by the design module's style;
    // KDE's desktop style stands behind it (the style imports it) for the
    // ones it does not draw.
    qputenv("QT_QUICK_CONTROLS_STYLE", "org.@DISTRO_ID@.controls");
    // KDE's widget pages need a QApplication.
    QApplication app(argc, argv);
    KLocalizedString::setApplicationDomain("@DISTRO_ID@-settings");

    KAboutData about(u"@DISTRO_ID@-settings"_s,
                     i18nc("@title the application's full name", "@DISTRO_BRAND@ Settings"),
                     u"@DISTRO_VERSION_NAME@ (@DISTRO_VERSION@)"_s,
                     i18nc("@info", "Settings of @DISTRO_NAME@"),
                     KAboutLicense::GPL_V3);
    about.setDesktopFileName(u"@DISTRO_ID@-settings"_s);
    KAboutData::setApplicationData(about);
    QApplication::setWindowIcon(QIcon::fromTheme(u"@DISTRO_ID@-settings"_s));

    QCommandLineParser parser;
    about.setupCommandLine(&parser);
    parser.addPositionalArgument(u"page"_s, i18nc("@info:shell", "The page to open, such as kcm_keyboard"));
    parser.process(app);
    about.processCommandLine(&parser);

    // One window: a second launch hands its page to the first.
    KDBusService service(KDBusService::Unique);

    auto engine = std::make_shared<QQmlEngine>();
    engine->rootContext()->setContextObject(new KLocalizedContext(engine.get()));
    SettingsBackend backend(engine);
    qmlRegisterSingletonInstance("SettingsPrivate", 1, 0, "Backend", &backend);

    QQmlComponent component(engine.get(), u"SettingsApp"_s, u"Main"_s);
    QObject *root = component.create();
    if (!root) {
        qCritical("%s", qPrintable(component.errorString()));
        return 1;
    }
    auto window = qobject_cast<QQuickWindow *>(root);

    if (!parser.positionalArguments().isEmpty()) {
        backend.requestPage(parser.positionalArguments().constFirst());
    }
    QObject::connect(&service, &KDBusService::activateRequested, &backend, [&backend, window](const QStringList &arguments) {
        // On Wayland only the launcher (the shell, Search, a notification)
        // may bring another app's window forward: its activation token
        // comes with the second launch, and KDBusService puts it in
        // XDG_ACTIVATION_TOKEN for this call. It is taken before the page
        // opens, so that a page opened in its own window does not use it
        // up, and given to the window that shows the page.
        // QWindow::requestActivate() would ask for a token of our own,
        // which the compositor refuses as Settings has no input.
        const QString token = qEnvironmentVariable("XDG_ACTIVATION_TOKEN");
        qunsetenv("XDG_ACTIVATION_TOKEN");
        QWidget *dialogBefore = backend.pageDialog();
        // arguments[0] is the program.
        if (arguments.size() > 1) {
            backend.requestPage(arguments.at(1));
        }
        QWindow *target = window;
        if (QWidget *dialog = backend.pageDialog(); dialog && dialog != dialogBefore && dialog->windowHandle()) {
            target = dialog->windowHandle();
        } else if (window) {
            if (window->windowStates() & Qt::WindowMinimized) {
                window->setWindowStates(window->windowStates() & ~Qt::WindowMinimized);
            }
            window->show();
            window->raise();
        }
        const auto activate = [token](QWindow *target) {
            if (!target) {
                return;
            }
            if (!token.isEmpty()) {
                KWindowSystem::setCurrentXdgActivationToken(token);
            }
            KWindowSystem::activateWindow(target);
        };
        if (target != window) {
            // A window just shown is not on the screen yet: the compositor
            // can only activate it once it is.
            QTimer::singleShot(300, target, [activate, target]() {
                activate(target);
            });
        } else {
            activate(target);
        }
    });

    const int result = app.exec();
    delete root;
    return result;
}
