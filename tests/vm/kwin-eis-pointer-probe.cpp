// SPDX-License-Identifier: GPL-3.0-or-later
// Send bounded pointer input only to the private F54 virtual compositor.

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusConnectionInterface>
#include <QDBusReply>
#include <QDBusUnixFileDescriptor>
#include <QFile>
#include <libei.h>
#include <linux/input-event-codes.h>
#include <poll.h>
#include <unistd.h>
#include <memory>

int main(int argc, char **argv)
{
    if (argc != 4 || qgetenv("WAYLAND_DISPLAY") != "selvara-f54-test"
        || !qgetenv("DBUS_SESSION_BUS_ADDRESS").startsWith("unix:path=/tmp/"))
        return 2;
    QCoreApplication app(argc, argv);
    bool validX = false, validY = false;
    const int x = QByteArray(argv[1]).toInt(&validX);
    const int y = QByteArray(argv[2]).toInt(&validY);
    const QByteArray operation(argv[3]);
    if (!validX || !validY || x < 0 || y < 0 || (operation != "move" && operation != "resize"))
        return 2;
    const bool resizing = operation == "resize";

    // Also check the service owner before asking for an input connection.
    // The test only runs on an explicitly named virtual KWin output.
    const auto bus = QDBusConnection::sessionBus();
    const auto process = bus.interface()->servicePid("org.kde.KWin");
    if (!process.isValid())
        return 2;
    QFile cmdline(QStringLiteral("/proc/%1/cmdline").arg(process.value()));
    if (!cmdline.open(QIODevice::ReadOnly))
        return 2;
    const auto arguments = cmdline.readAll().split('\0');
    const auto socketIndex = arguments.indexOf("--socket");
    if (!arguments.contains("--virtual") || socketIndex < 0 || arguments.value(socketIndex + 1) != "selvara-f54-test")
        return 2;
    QDBusInterface remote("org.kde.KWin", "/org/kde/KWin/EIS/RemoteDesktop", "org.kde.KWin.EIS.RemoteDesktop");
    QDBusReply<QDBusUnixFileDescriptor> reply = remote.call("connectToEIS", 3);
    if (!reply.isValid()) {
        qCritical("%s", qPrintable(reply.error().message()));
        return 3;
    }
    const std::unique_ptr<ei, decltype(&ei_unref)> ctx(ei_new_sender(nullptr), ei_unref);
    ei_configure_name(ctx.get(), "Selvara F54 private probe");
    const int fd = ::dup(reply.value().fileDescriptor());
    if (fd < 0 || ei_setup_backend_fd(ctx.get(), fd) != 0)
        return 3;
    using Device = std::unique_ptr<ei_device, decltype(&ei_device_unref)>;
    Device motion(nullptr, ei_device_unref);
    Device buttons(nullptr, ei_device_unref);
    Device keyboard(nullptr, ei_device_unref);
    pollfd input{ei_get_fd(ctx.get()), POLLIN, 0};
    for (int attempt = 0; attempt < 30 && !(motion && buttons && keyboard); ++attempt) {
        if (poll(&input, 1, 100) < 0)
            return 3;
        ei_dispatch(ctx.get());
        while (ei_event *event = ei_get_event(ctx.get())) {
            switch (ei_event_get_type(event)) {
            case EI_EVENT_SEAT_ADDED:
                ei_seat_bind_capabilities(ei_event_get_seat(event), EI_DEVICE_CAP_POINTER_ABSOLUTE,
                                          EI_DEVICE_CAP_BUTTON, EI_DEVICE_CAP_KEYBOARD, nullptr);
                break;
            case EI_EVENT_DEVICE_RESUMED: {
                auto *device = ei_event_get_device(event);
                if (ei_device_has_capability(device, EI_DEVICE_CAP_POINTER_ABSOLUTE))
                    motion.reset(ei_device_ref(device));
                if (ei_device_has_capability(device, EI_DEVICE_CAP_BUTTON))
                    buttons.reset(ei_device_ref(device));
                if (ei_device_has_capability(device, EI_DEVICE_CAP_KEYBOARD))
                    keyboard.reset(ei_device_ref(device));
                ei_device_start_emulating(device, 1);
                break;
            }
            default:
                break;
            }
            ei_event_unref(event);
        }
    }
    if (!motion || !buttons || !keyboard) {
        qCritical("The private compositor did not resume the pointer and keyboard.");
        return 4;
    }
    const auto frame = [&](ei_device *device, int waitMs) {
        ei_device_frame(device, ei_now(ctx.get()));
        ei_dispatch(ctx.get());
        usleep(waitMs * 1000);
    };
    qInfo("%s begin at %llu us", resizing ? "resize" : "move",
          static_cast<unsigned long long>(ei_now(ctx.get())));
    ei_device_pointer_motion_absolute(motion.get(), x, y);
    frame(motion.get(), 60);
    ei_device_keyboard_key(keyboard.get(), KEY_LEFTMETA, true);
    frame(keyboard.get(), 40);
    const uint32_t button = resizing ? BTN_RIGHT : BTN_LEFT;
    ei_device_button_button(buttons.get(), button, true);
    frame(buttons.get(), 40);
    for (int i = 1; i <= 20; ++i) {
        ei_device_pointer_motion_absolute(motion.get(), x + 5 * i, y + 3 * i);
        frame(motion.get(), 16);
    }
    ei_device_button_button(buttons.get(), button, false);
    frame(buttons.get(), 40);
    ei_device_keyboard_key(keyboard.get(), KEY_LEFTMETA, false);
    frame(keyboard.get(), 40);
    qInfo("%s end at %llu us", resizing ? "resize" : "move",
          static_cast<unsigned long long>(ei_now(ctx.get())));
}
