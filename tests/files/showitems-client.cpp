// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
// Test client of tests/files/test-showitems-focus.sh: stands in for an
// application (Firefox) that asks the file manager to show a file. It opens
// a window of its own, waits until the compositor has made it the active
// window, then calls org.freedesktop.FileManager1.ShowItems, or the portal's
// OpenURI.OpenDirectory, with or without an activation token.
//
//   showitems-client MODE FILE [DELAY_MS]
//   MODE: token   ShowItems with a token requested for this window
//         empty   ShowItems with an empty startup id
//         portal  OpenURI.OpenDirectory through the portal, no token
//         portal-token  the same, with a token in the options
//         click  only a click at 300,300, then exit (the user working in
//                another window beforehand)
#include <KWaylandExtras>

#include <QApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusUnixFileDescriptor>
#include <QLabel>
#include <QTimer>
#include <QVariantMap>

#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusReply>
#include <QThread>

#include <libei.h>
#include <linux/input-event-codes.h>
#include <poll.h>

#include <fcntl.h>
#include <unistd.h>

#include <cstdio>

// A click of the pointer at X,Y through the compositor's input connection, as
// the click on "show in folder" in the real application. Only used in the
// private virtual compositor of the test. Returns false when it cannot.
static bool click(int x, int y)
{
    QDBusInterface remote(QStringLiteral("org.kde.KWin"), QStringLiteral("/org/kde/KWin/EIS/RemoteDesktop"), QStringLiteral("org.kde.KWin.EIS.RemoteDesktop"));
    QDBusReply<QDBusUnixFileDescriptor> reply = remote.call(QStringLiteral("connectToEIS"), 3);
    if (!reply.isValid()) {
        return false;
    }
    ei *ctx = ei_new_sender(nullptr);
    ei_configure_name(ctx, "Selvara show-items test");
    if (ei_setup_backend_fd(ctx, ::dup(reply.value().fileDescriptor())) != 0) {
        return false;
    }
    ei_device *motion = nullptr;
    ei_device *buttons = nullptr;
    pollfd input{ei_get_fd(ctx), POLLIN, 0};
    for (int attempt = 0; attempt < 30 && !(motion && buttons); ++attempt) {
        poll(&input, 1, 100);
        ei_dispatch(ctx);
        while (ei_event *event = ei_get_event(ctx)) {
            if (ei_event_get_type(event) == EI_EVENT_SEAT_ADDED) {
                ei_seat_bind_capabilities(ei_event_get_seat(event), EI_DEVICE_CAP_POINTER_ABSOLUTE, EI_DEVICE_CAP_BUTTON, nullptr);
            } else if (ei_event_get_type(event) == EI_EVENT_DEVICE_RESUMED) {
                ei_device *device = ei_event_get_device(event);
                if (ei_device_has_capability(device, EI_DEVICE_CAP_POINTER_ABSOLUTE)) {
                    motion = ei_device_ref(device);
                }
                if (ei_device_has_capability(device, EI_DEVICE_CAP_BUTTON)) {
                    buttons = ei_device_ref(device);
                }
                ei_device_start_emulating(device, 1);
            }
            ei_event_unref(event);
        }
    }
    if (!motion || !buttons) {
        return false;
    }
    const auto frame = [&](ei_device *device) {
        ei_device_frame(device, ei_now(ctx));
        ei_dispatch(ctx);
        QThread::msleep(80);
    };
    ei_device_pointer_motion_absolute(motion, x, y);
    frame(motion);
    ei_device_button_button(buttons, BTN_LEFT, true);
    frame(buttons);
    ei_device_button_button(buttons, BTN_LEFT, false);
    frame(buttons);
    return true;
}

static void call(const QString &mode, const QString &file, const QString &token)
{
    const auto bus = QDBusConnection::sessionBus();
    QDBusMessage message;
    if (mode.startsWith(QLatin1String("portal"))) {
        const int fd = ::open(file.toLocal8Bit().constData(), O_RDONLY | O_CLOEXEC);
        if (fd < 0) {
            std::fprintf(stderr, "client: cannot open %s\n", qPrintable(file));
            QCoreApplication::exit(2);
            return;
        }
        QVariantMap options;
        if (!token.isEmpty()) {
            options.insert(QStringLiteral("activation_token"), token);
        }
        message = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.portal.Desktop"),
                                                 QStringLiteral("/org/freedesktop/portal/desktop"),
                                                 QStringLiteral("org.freedesktop.portal.OpenURI"),
                                                 QStringLiteral("OpenDirectory"));
        message << QString() << QVariant::fromValue(QDBusUnixFileDescriptor(fd)) << options;
    } else {
        message = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.FileManager1"),
                                                 QStringLiteral("/org/freedesktop/FileManager1"),
                                                 QStringLiteral("org.freedesktop.FileManager1"),
                                                 QStringLiteral("ShowItems"));
        message << QStringList{QUrl::fromLocalFile(file).toString()} << token;
    }
    const QDBusMessage reply = bus.call(message, QDBus::Block, 30000);
    std::printf("client: %s token=%s reply=%s\n", qPrintable(mode), token.isEmpty() ? "none" : qPrintable(token), qPrintable(reply.errorMessage().isEmpty() ? QStringLiteral("ok") : reply.errorMessage()));
    std::fflush(stdout);
}

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("showitems-client"));
    if (argc < 3) {
        return 2;
    }
    const QString mode = QString::fromLocal8Bit(argv[1]);
    const QString file = QString::fromLocal8Bit(argv[2]);
    const int delay = argc > 3 ? QString::fromLocal8Bit(argv[3]).toInt() : 3000;
    if (mode == QLatin1String("click")) {
        return click(300, 300) ? 0 : 3;
    }
    app.setDesktopFileName(QStringLiteral("org.mozilla.firefox"));

    QLabel window(QStringLiteral("Fake Firefox (the application asking)"));
    window.setStyleSheet(QStringLiteral("background:#f08030;font-size:28px;padding:20px"));
    window.showMaximized();

    QTimer::singleShot(delay, &app, [&] {
        std::printf("client: window active=%d\n", window.isActiveWindow());
        // The user's click on the button of the application.
        const bool clicked = click(300, 300);
        std::printf("client: click=%d\n", clicked);
        QCoreApplication::processEvents();
        QThread::msleep(300);
        QCoreApplication::processEvents();
        std::fflush(stdout);
        if (mode == QLatin1String("token") || mode == QLatin1String("portal-token")) {
            QObject::connect(KWaylandExtras::self(), &KWaylandExtras::xdgActivationTokenArrived, &app, [&app, mode, file](int, const QString &token) {
                call(mode, file, token);
            });
            KWaylandExtras::requestXdgActivationToken(window.windowHandle(), KWaylandExtras::lastInputSerial(window.windowHandle()), QStringLiteral("org.mozilla.firefox"));
        } else {
            call(mode, file, QString());
        }
    });
    // The window stays open after the call: when it goes away the compositor
    // gives the focus to another window, which would hide the result. The
    // test ends the program.
    return app.exec();
}
