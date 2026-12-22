# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The part of the @DISTRO_BRAND@ Terminal's settings that depends on the user.

kitty runs this file, with its own Python, at every start and every reload
of its configuration (geninclude in /etc/xdg/kitty/kitty.conf, kitty.conf(5))
and reads what it prints as more configuration. It reads the same settings
as the rest of the system and decides three things:

- the colours: the light or the dark set (the colour scheme of kdeglobals),
  and everything that follows the accent colour (kdeglobals [General]
  AccentColor, or the one of @DISTRO_ID@rc): cursor, selection, links, the active pane and the active tab;
- the glass: a see-through window with the compositor's blur behind it, or
  an opaque one with Reduce transparency and at the animation level Minimal
  (@DISTRO_ID@rc [Appearance]), as the glass of the shell;
- the shortcuts of the shortcut scheme (@DISTRO_ID@rc [Input] ShortcutScheme).
  With the macOS scheme the key next to the space bar sends Ctrl (XKB option
  ctrl:swap_lalt_lctl), so in the terminal that key does what Command does in
  the other apps.

It writes nothing and starts nothing. A setting it cannot read gives the
default: dark, the brand accent, glass, the Linux scheme.
"""
import os

# The design tokens' content colours; dark.conf and light.conf hold the same.
DARK = {"background": (0x1C, 0x1C, 0x1E), "foreground": (0xF2, 0xF2, 0xF2), "opacity": 0.85}
LIGHT = {"background": (0xFF, 0xFF, 0xFF), "foreground": (0x1C, 0x1C, 0x1E), "opacity": 0.88}
BRAND_ACCENT = "@DISTRO_COLOR_ACCENT@"
# How much of the accent a selection takes of the background.
SELECTION_MIX = 0.32


def config_home():
    return os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")


def read_group(name, group):
    """The keys of one group of a KDE configuration file, as text."""
    values = {}
    current = None
    try:
        with open(os.path.join(config_home(), name), encoding="utf-8", errors="replace") as handle:
            for line in handle:
                line = line.strip()
                if line.startswith("[") and line.endswith("]"):
                    current = line[1:-1]
                elif current == group and "=" in line and not line.startswith("#"):
                    key, _, value = line.partition("=")
                    values[key.strip()] = value.strip()
    except OSError:
        pass
    return values


def parse_accent(text):
    """kdeglobals writes "r,g,b"; the brand colour is "#rrggbb"."""
    try:
        if text.startswith("#") and len(text) == 7:
            return tuple(int(text[i : i + 2], 16) for i in (1, 3, 5))
        parts = [int(part) for part in text.split(",")[:3]]
        if len(parts) == 3 and all(0 <= part <= 255 for part in parts):
            return tuple(parts)
    except ValueError:
        pass
    return None


def luminance(colour):
    def channel(value):
        value /= 255
        return value / 12.92 if value <= 0.03928 else ((value + 0.055) / 1.055) ** 2.4

    red, green, blue = (channel(value) for value in colour)
    return 0.2126 * red + 0.7152 * green + 0.0722 * blue


def contrast(first, second):
    a, b = sorted((luminance(first), luminance(second)), reverse=True)
    return (a + 0.05) / (b + 0.05)


def mix(top, bottom, amount):
    return tuple(round(t * amount + b * (1 - amount)) for t, b in zip(top, bottom))


def hex_of(colour):
    return "#%02x%02x%02x" % colour


def readable_on(colour, dark_text, light_text):
    """Whichever of the two texts reads better on this colour."""
    return dark_text if contrast(colour, dark_text) >= contrast(colour, light_text) else light_text


def for_the_accent(dark, accent):
    base = DARK if dark else LIGHT
    background, foreground = base["background"], base["foreground"]
    # On a white window a pale accent would not show: darken it until the
    # cursor, the links and the active pane have 3:1 against the background.
    line = accent
    while contrast(line, background) < 3.0 and line != (0, 0, 0) and line != (255, 255, 255):
        line = mix((0, 0, 0) if not dark else (255, 255, 255), line, 0.12)
    selection = mix(accent, background, SELECTION_MIX)
    ink_dark, ink_light = (0x1C, 0x1C, 0x1E), (0xFF, 0xFF, 0xFF)
    lines = [
        "cursor                  " + hex_of(line),
        "cursor_text_color       " + hex_of(background),
        "selection_background    " + hex_of(selection),
        "selection_foreground    " + hex_of(foreground),
        "url_color               " + hex_of(line),
        "active_border_color     " + hex_of(line),
        "active_tab_background   " + hex_of(accent),
        "active_tab_foreground   " + hex_of(readable_on(accent, ink_dark, ink_light)),
        "mark1_background        " + hex_of(selection),
        "mark1_foreground        " + hex_of(foreground),
    ]
    return lines


def glass(dark, appearance):
    base = DARK if dark else LIGHT
    opaque = appearance.get("AnimationLevel", "Full") == "Minimal" or appearance.get("ReduceTransparency", "false") == "true"
    if opaque:
        return ["background_opacity 1.0", "background_blur 0"]
    return ["background_opacity %.2f" % base["opacity"], "background_blur 1"]


def shortcuts(scheme):
    if scheme != "macos":
        return ["# The Linux scheme: Ctrl+Shift for the terminal's own actions (kitty.conf)."]
    # The macOS scheme: the key where Command is sends Ctrl. Copy takes the
    # selection when there is one and interrupts the program when there is
    # none, so that Command+C copies and a program is still stopped.
    return [
        "# The macOS scheme: the Command key (it sends Ctrl) does what it does in the other apps.",
        "map ctrl+c              copy_or_interrupt",
        "map ctrl+v              paste_from_clipboard",
        "map ctrl+t              new_tab_with_cwd",
        "map ctrl+n              launch --type=os-window --os-window-title=Terminal --cwd=current",
        "map ctrl+w              close_window",
        "map ctrl+q              quit",
        "map ctrl+equal          change_font_size all +1.0",
        "map ctrl+minus          change_font_size all -1.0",
        "map ctrl+0              change_font_size all 0",
        "map ctrl+1              goto_tab 1",
        "map ctrl+2              goto_tab 2",
        "map ctrl+3              goto_tab 3",
        "map ctrl+4              goto_tab 4",
        "map ctrl+5              goto_tab 5",
        "map ctrl+6              goto_tab 6",
        "map ctrl+7              goto_tab 7",
        "map ctrl+8              goto_tab 8",
        "map ctrl+9              goto_tab -1",
    ]


# What the notification of a long command that has finished says, in the
# languages of the system. kitty's own notification would say "kitty" and show
# its logo; this one is the Terminal's (the entry kitty.desktop names it).
FINISHED = {"en": "Finished", "it": "Completato", "fr": "Terminé", "de": "Fertig", "es": "Terminado", "nl": "Klaar"}


def notification():
    language = (os.environ.get("LC_MESSAGES") or os.environ.get("LANGUAGE") or os.environ.get("LANG") or "en")[:2].lower()
    title = FINISHED.get(language, FINISHED["en"])
    return [
        "# A command of more than 20 seconds that ends in a window nobody looks at.",
        'notify_on_cmd_finish unfocused 20 command notify-send --app-name=Terminal --icon=@DISTRO_ID@-terminal --hint=string:desktop-entry:kitty "%s" "%%c"' % title,
    ]


def main():
    general = read_group("kdeglobals", "General")
    appearance = read_group("@DISTRO_ID@rc", "Appearance")
    dark = not general.get("ColorScheme", "").endswith("Light")
    # The accent the user chose is in the system's own file as soon as it is
    # chosen; the colour scheme of kdeglobals follows it a moment later.
    accent = (
        parse_accent(appearance.get("AccentColor", ""))
        or parse_accent(general.get("AccentColor", ""))
        or parse_accent(BRAND_ACCENT)
        or (128, 128, 128)
    )
    out = []
    if not dark:
        out.append("include /usr/share/@DISTRO_ID@/kitty/light.conf")
    out += for_the_accent(dark, accent)
    out += glass(dark, appearance)
    out += notification()
    out += shortcuts(read_group("@DISTRO_ID@rc", "Input").get("ShortcutScheme", "linux"))
    print("\n".join(out))


main()
