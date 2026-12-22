// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Moves the pointer of a test session through KWin's fake input protocol,
// from a list of steps on the command line:
//
//   move X Y              put the pointer at X,Y (screen coordinates)
//   glide X Y MS          move there from where it is, in MS milliseconds,
//                         a step every 4 ms
//   press | release | click   the left button
//   rclick                the right button
//   sleep MS
//   key NAME              press and release a key: Escape, Return, Tab,
//                         BackSpace, space, Up, Down, Left, Right, or
//                         a letter or digit; NAME may carry modifiers,
//                         as in ctrl+a, alt+F4, super+space
//   type TEXT             type lowercase letters, digits, spaces and . , -
//                         (a US layout; capitals are typed with shift)
//
// Example: fake-pointer move 960 600 glide 960 1070 400 sleep 2000
//
// Built by gpu-session.sh at setup, inside the test image.

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include <linux/input-event-codes.h>
#include <wayland-client.h>

#include "fake-input-client-protocol.h"

static struct org_kde_kwin_fake_input *fake_input;
static struct wl_display *display;

static void pause_ms(long ms);

// The evdev code of a key name, or -1.
static int key_code(const char *name)
{
    static const struct {
        const char *name;
        int code;
    } named[] = {
        {"Escape", KEY_ESC}, {"Return", KEY_ENTER}, {"Tab", KEY_TAB}, {"BackSpace", KEY_BACKSPACE},
        {"space", KEY_SPACE}, {"Up", KEY_UP}, {"Down", KEY_DOWN}, {"Left", KEY_LEFT}, {"Right", KEY_RIGHT},
        {"Home", KEY_HOME}, {"End", KEY_END}, {"PageUp", KEY_PAGEUP}, {"PageDown", KEY_PAGEDOWN},
        {"F4", KEY_F4}, {".", KEY_DOT}, {",", KEY_COMMA}, {"-", KEY_MINUS},
        {"ctrl", KEY_LEFTCTRL}, {"alt", KEY_LEFTALT}, {"shift", KEY_LEFTSHIFT}, {"super", KEY_LEFTMETA},
    };
    for (size_t i = 0; i < sizeof named / sizeof named[0]; ++i) {
        if (strcmp(name, named[i].name) == 0)
            return named[i].code;
    }
    if (strlen(name) == 1) {
        static const int letters[] = {KEY_A, KEY_B, KEY_C, KEY_D, KEY_E, KEY_F, KEY_G, KEY_H, KEY_I, KEY_J, KEY_K, KEY_L, KEY_M,
                                      KEY_N, KEY_O, KEY_P, KEY_Q, KEY_R, KEY_S, KEY_T, KEY_U, KEY_V, KEY_W, KEY_X, KEY_Y, KEY_Z};
        static const int digits[] = {KEY_0, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9};
        const char c = name[0];
        if (c >= 'a' && c <= 'z')
            return letters[c - 'a'];
        if (c >= 'A' && c <= 'Z')
            return letters[c - 'A'];
        if (c >= '0' && c <= '9')
            return digits[c - '0'];
        if (c == ' ')
            return KEY_SPACE;
    }
    return -1;
}

static void key_state(int code, int pressed)
{
    org_kde_kwin_fake_input_keyboard_key(fake_input, (uint32_t)code, pressed ? 1 : 0);
    wl_display_flush(display);
    pause_ms(12);
}

// One key, with the modifiers written before it ("ctrl+shift+t").
static int press_combo(const char *combo)
{
    char buffer[64];
    snprintf(buffer, sizeof buffer, "%s", combo);
    int codes[8];
    int count = 0;
    for (char *part = strtok(buffer, "+"); part && count < 8; part = strtok(NULL, "+")) {
        const int code = key_code(part);
        if (code < 0) {
            fprintf(stderr, "unknown key: %s\n", part);
            return 0;
        }
        codes[count++] = code;
    }
    if (count == 1 && strlen(combo) == 1 && combo[0] >= 'A' && combo[0] <= 'Z') {
        key_state(KEY_LEFTSHIFT, 1);
        key_state(codes[0], 1);
        key_state(codes[0], 0);
        key_state(KEY_LEFTSHIFT, 0);
        return 1;
    }
    for (int i = 0; i < count; ++i)
        key_state(codes[i], 1);
    for (int i = count - 1; i >= 0; --i)
        key_state(codes[i], 0);
    return 1;
}

static void global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    (void)data;
    if (strcmp(interface, org_kde_kwin_fake_input_interface.name) == 0) {
        fake_input = wl_registry_bind(registry, name, &org_kde_kwin_fake_input_interface, version < 4 ? version : 4);
    }
}

static void global_remove(void *data, struct wl_registry *registry, uint32_t name)
{
    (void)data;
    (void)registry;
    (void)name;
}

static const struct wl_registry_listener registry_listener = {global, global_remove};

static void pause_ms(long ms)
{
    struct timespec ts = {ms / 1000, (ms % 1000) * 1000000L};
    nanosleep(&ts, NULL);
}

int main(int argc, char **argv)
{
    display = wl_display_connect(NULL);
    if (!display) {
        fprintf(stderr, "no Wayland display\n");
        return 1;
    }
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registry_listener, NULL);
    wl_display_roundtrip(display);
    if (!fake_input) {
        fprintf(stderr, "the compositor does not offer fake input to this program\n");
        return 1;
    }
    org_kde_kwin_fake_input_authenticate(fake_input, "fake-pointer", "test session");
    wl_display_roundtrip(display);

    double x = 0, y = 0;
    for (int i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "move") == 0 && i + 2 < argc) {
            x = atof(argv[++i]);
            y = atof(argv[++i]);
            org_kde_kwin_fake_input_pointer_motion_absolute(fake_input, wl_fixed_from_double(x), wl_fixed_from_double(y));
        } else if (strcmp(argv[i], "glide") == 0 && i + 3 < argc) {
            const double tx = atof(argv[++i]);
            const double ty = atof(argv[++i]);
            const long ms = atol(argv[++i]);
            const long steps = ms / 4 > 0 ? ms / 4 : 1;
            const double sx = x, sy = y;
            for (long step = 1; step <= steps; ++step) {
                x = sx + (tx - sx) * step / steps;
                y = sy + (ty - sy) * step / steps;
                org_kde_kwin_fake_input_pointer_motion_absolute(fake_input, wl_fixed_from_double(x), wl_fixed_from_double(y));
                wl_display_flush(display);
                pause_ms(4);
            }
        } else if (strcmp(argv[i], "press") == 0 || strcmp(argv[i], "release") == 0) {
            org_kde_kwin_fake_input_button(fake_input, BTN_LEFT, strcmp(argv[i], "press") == 0 ? 1 : 0);
        } else if (strcmp(argv[i], "click") == 0 || strcmp(argv[i], "rclick") == 0) {
            const uint32_t button = strcmp(argv[i], "click") == 0 ? BTN_LEFT : BTN_RIGHT;
            org_kde_kwin_fake_input_button(fake_input, button, 1);
            wl_display_flush(display);
            pause_ms(40);
            org_kde_kwin_fake_input_button(fake_input, button, 0);
        } else if (strcmp(argv[i], "key") == 0 && i + 1 < argc) {
            if (!press_combo(argv[++i]))
                return 2;
        } else if (strcmp(argv[i], "type") == 0 && i + 1 < argc) {
            const char *text = argv[++i];
            for (const char *c = text; *c; ++c) {
                const char one[2] = {*c, 0};
                if (!press_combo(one))
                    return 2;
                pause_ms(30);
            }
        } else if (strcmp(argv[i], "sleep") == 0 && i + 1 < argc) {
            wl_display_flush(display);
            pause_ms(atol(argv[++i]));
        } else {
            fprintf(stderr, "unknown step: %s\n", argv[i]);
            return 2;
        }
        wl_display_flush(display);
    }
    wl_display_roundtrip(display);
    wl_display_disconnect(display);
    return 0;
}
