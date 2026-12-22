// SPDX-License-Identifier: GPL-3.0-or-later
// Run only on an isolated virtual KWin Wayland socket.

#include "presentation-time-client.h"

#include <QBackingStore>
#include <QGuiApplication>
#include <QPainter>
#include <QTimer>
#include <QWindow>
#include <qpa/qplatformnativeinterface.h>

#include <array>
#include <time.h>

struct Capture {
    wp_presentation *presentation = nullptr;
    clockid_t clock = -1;
    unsigned submitted = 0;
    unsigned presented = 0;
    unsigned discarded = 0;
    static constexpr unsigned frameCount = 120;

    void finishFrame()
    {
        if (presented + discarded == frameCount)
            QCoreApplication::exit(presented >= 2 ? 0 : 4);
    }
};

struct Frame {
    Capture *capture = nullptr;
    unsigned id = 0;
    quint64 submittedNs = 0;
    struct wp_presentation_feedback *feedback = nullptr;
};

int main(int argc, char **argv)
{
    if (qgetenv("WAYLAND_DISPLAY") != "selvara-f54-test" || qEnvironmentVariableIsSet("WAYLAND_SOCKET")) {
        qCritical("Use the isolated selvara-f54-test Wayland socket.");
        return 2;
    }
    QGuiApplication app(argc, argv);
    auto *native = QGuiApplication::platformNativeInterface();
    auto *display = static_cast<wl_display *>(native->nativeResourceForIntegration("wl_display"));
    if (!display)
        return 2;
    Capture capture;
    static const wp_presentation_listener clockListener{
        [](void *data, wp_presentation *, uint32_t clock) {
            static_cast<Capture *>(data)->clock = static_cast<clockid_t>(clock);
        },
    };
    static const wl_registry_listener registryListener{
        [](void *data, wl_registry *registry, uint32_t name, const char *interface, uint32_t) {
            if (qstrcmp(interface, wp_presentation_interface.name) == 0) {
                auto &state = *static_cast<Capture *>(data);
                state.presentation = static_cast<wp_presentation *>(
                    wl_registry_bind(registry, name, &wp_presentation_interface, 1));
                wp_presentation_add_listener(state.presentation, &clockListener, data);
            }
        },
        [](void *, wl_registry *, uint32_t) {},
    };
    auto *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registryListener, &capture);
    if (wl_display_roundtrip(display) < 0 || !capture.presentation || wl_display_roundtrip(display) < 0
        || capture.clock < 0) {
        qCritical("Compositor presentation feedback is unavailable.");
        return 2;
    }
    wl_registry_destroy(registry);

    static const wp_presentation_feedback_listener listener{
        [](void *, struct wp_presentation_feedback *, wl_output *) {},
        [](void *data, struct wp_presentation_feedback *feedback, uint32_t secondsHigh, uint32_t secondsLow,
           uint32_t nanos, uint32_t refresh, uint32_t, uint32_t, uint32_t flags) {
            auto *frame = static_cast<Frame *>(data);
            const quint64 seconds = (quint64(secondsHigh) << 32) | secondsLow;
            const quint64 presentedNs = seconds * 1000000000 + nanos;
            qInfo("presented,%u,%llu,%llu,%u,%u", frame->id, frame->submittedNs, presentedNs, refresh, flags);
            wp_presentation_feedback_destroy(feedback);
            frame->feedback = nullptr;
            ++frame->capture->presented;
            frame->capture->finishFrame();
        },
        [](void *data, struct wp_presentation_feedback *feedback) {
            auto *frame = static_cast<Frame *>(data);
            qInfo("discarded,%u", frame->id);
            wp_presentation_feedback_destroy(feedback);
            frame->feedback = nullptr;
            ++frame->capture->discarded;
            frame->capture->finishFrame();
        },
    };

    QWindow window;
    window.setFlags(Qt::FramelessWindowHint);
    window.resize(320, 220);
    QBackingStore store(&window);
    std::array<Frame, Capture::frameCount> frames;
    window.show();
    QTimer timer;
    timer.setTimerType(Qt::PreciseTimer);
    QObject::connect(&timer, &QTimer::timeout, &app, [&] {
        if (!window.isExposed())
            return;
        auto *surface = static_cast<wl_surface *>(native->nativeResourceForWindow("surface", &window));
        if (!surface) {
            app.exit(2);
            return;
        }
        const unsigned id = ++capture.submitted;
        const QRegion damage(QRect(QPoint(), window.size()));
        store.resize(window.size());
        store.beginPaint(damage);
        QPainter painter(store.paintDevice());
        painter.fillRect(damage.boundingRect(), QColor(20 + id % 2, 20, 20));
        painter.end();
        store.endPaint();
        timespec now{};
        if (clock_gettime(capture.clock, &now) != 0) {
            app.exit(2);
            return;
        }
        auto &frame = frames[id - 1];
        frame = Frame{&capture, id, quint64(now.tv_sec) * 1000000000 + quint64(now.tv_nsec),
                      wp_presentation_feedback(capture.presentation, surface)};
        wp_presentation_feedback_add_listener(frame.feedback, &listener, &frame);
        store.flush(damage);
        if (id == Capture::frameCount)
            timer.stop();
    });
    timer.start(16);
    QTimer::singleShot(5000, &app, [&] { app.exit(3); });
    const int result = app.exec();
    for (const auto &frame : frames) {
        if (frame.feedback)
            wp_presentation_feedback_destroy(frame.feedback);
    }
    wp_presentation_destroy(capture.presentation);
    return result;
}
