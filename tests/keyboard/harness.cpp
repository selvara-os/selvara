// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
// Test helpers for the on-screen keyboard, used by session.py:
//   harness pointer            reads "move X Y", "down", "up" from stdin
//   harness field LOG          a text field that writes every key event
//   harness bar HEIGHT         stands in for the taskbar

#include <LayerShellQt/Window>

#include <QApplication>
#include <QFile>
#include <QKeyEvent>
#include <QLineEdit>
#include <QWindow>

#include <cstdio>
#include <cstring>
#include <iostream>
#include <string>

#include <wayland-client.h>

#include "wayland-fake-input-client-protocol.h"

static org_kde_kwin_fake_input *input;

static void global(void *, wl_registry *registry, uint32_t name, const char *interface, uint32_t)
{
    if (!strcmp(interface, "org_kde_kwin_fake_input")) {
        input = static_cast<org_kde_kwin_fake_input *>(wl_registry_bind(registry, name, &org_kde_kwin_fake_input_interface, 4));
    }
}
static void removed(void *, wl_registry *, uint32_t)
{
}
static const wl_registry_listener listener = {global, removed};

static int pointer()
{
    wl_display *display = wl_display_connect(nullptr);
    wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &listener, nullptr);
    wl_display_roundtrip(display);
    if (!input) {
        fprintf(stderr, "no fake input\n");
        return 1;
    }
    org_kde_kwin_fake_input_authenticate(input, "harness", "test");
    std::string command;
    while (std::cin >> command) {
        if (command == "move") {
            double x, y;
            std::cin >> x >> y;
            org_kde_kwin_fake_input_pointer_motion_absolute(input, wl_fixed_from_double(x), wl_fixed_from_double(y));
        } else {
            org_kde_kwin_fake_input_button(input, 0x110, command == "down" ? 1 : 0);
        }
        wl_display_roundtrip(display);
        puts("ok");
        fflush(stdout);
    }
    return 0;
}

class Field : public QLineEdit
{
public:
    explicit Field(const QString &log)
        : m_log(log)
    {
        m_log.open(QIODevice::WriteOnly | QIODevice::Truncate);
        write("start");
    }

protected:
    bool event(QEvent *event) override
    {
        const bool result = QLineEdit::event(event);
        if (event->type() == QEvent::KeyPress || event->type() == QEvent::KeyRelease) {
            auto *key = static_cast<QKeyEvent *>(event);
            write(QStringLiteral("%1 %2 %3")
                      .arg(event->type() == QEvent::KeyPress ? u'P' : u'R')
                      .arg(key->nativeScanCode())
                      .arg(int(key->modifiers()), 0, 16));
            write(QStringLiteral("text ") + text());
        } else if (event->type() == QEvent::FocusIn) {
            write("focus in");
        } else if (event->type() == QEvent::FocusOut) {
            write("focus out");
        }
        return result;
    }

private:
    void write(const QString &line)
    {
        m_log.write(line.toUtf8() + '\n');
        m_log.flush();
    }
    QFile m_log;
};

int main(int argc, char **argv)
{
    if (argc > 1 && !strcmp(argv[1], "pointer")) {
        return pointer();
    }
    QApplication app(argc, argv);
    const QString mode = app.arguments().value(1);
    if (mode == QLatin1String("bar")) {
        QWidget bar;
        const int height = app.arguments().value(2).toInt();
        bar.resize(400, height);
        bar.setAutoFillBackground(true);
        bar.setPalette(QPalette(Qt::darkGreen));
        bar.winId();
        auto *layer = LayerShellQt::Window::get(bar.windowHandle());
        layer->setLayer(LayerShellQt::Window::LayerTop);
        layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        layer->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorBottom | LayerShellQt::Window::AnchorLeft
                                                       | LayerShellQt::Window::AnchorRight));
        layer->setExclusiveZone(height);
        bar.show();
        return app.exec();
    }
    Field field(app.arguments().value(2));
    field.setWindowTitle(QStringLiteral("field"));
    field.resize(500, 60);
    field.show();
    return app.exec();
}
