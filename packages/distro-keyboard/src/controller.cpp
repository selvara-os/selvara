/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "controller.h"
#include "keylabels.h"

#include <KConfig>
#include <KConfigGroup>
#include <KLocalizedString>

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QRegion>

#include <linux/input-event-codes.h>
#include <xkbcommon/xkbcommon-keysyms.h>

using namespace Qt::StringLiterals;

namespace
{
// A hidden keyboard leaves memory after this long.
constexpr int QuitAfter = 5 * 60 * 1000;

struct Key {
    int code;
    double width = 1.0;
    int modifier = -1;
};

bool isLetter(const QString &text)
{
    return text.size() == 1 && text.at(0).isLetter();
}
}

Controller::Controller(QObject *parent)
    : QObject(parent)
{
    // The user's key repeat, as the physical keyboard has it.
    const KConfig input(u"kcminputrc"_s);
    const KConfigGroup keyboard = input.group(u"Keyboard"_s);
    m_delay = qBound(200, keyboard.readEntry("RepeatDelay", 600), 2000);
    m_interval = qRound(1000.0 / qBound(2.0, keyboard.readEntry("RepeatRate", 25.0), 50.0));
    const KConfig appearance(u"@DISTRO_ID@rc"_s);
    m_shortcutsLikeMac = appearance.group(u"Appearance"_s).readEntry("ShortcutScheme", QString()) == u"macos"_s;

    connect(&m_repeat, &QTimer::timeout, this, &Controller::repeat);
    m_quit.setSingleShot(true);
    m_quit.setInterval(QuitAfter);
    connect(&m_quit, &QTimer::timeout, qApp, &QCoreApplication::quit);
    connect(&m_compositor, &Compositor::keymapChanged, this, &Controller::rebuild);

    auto bus = QDBusConnection::sessionBus();
    const QString service = u"org.kde.keyboard"_s;
    const QString path = u"/Layouts"_s;
    const QString interface = u"org.kde.KeyboardLayouts"_s;
    bus.connect(service, path, interface, u"layoutChanged"_s, this, SLOT(setGroup(uint)));
    auto *watcher = new QDBusPendingCallWatcher(
        bus.asyncCall(QDBusMessage::createMethodCall(service, path, interface, u"getLayout"_s)), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher] {
        const QDBusPendingReply<uint> reply = *watcher;
        if (!reply.isError()) {
            setGroup(reply.value());
        }
        watcher->deleteLater();
    });
    rebuild();
}

void Controller::setGroup(uint group)
{
    if (m_group != int(group)) {
        m_group = int(group);
        rebuild();
    }
}

void Controller::rebuild()
{
    xkb_keymap *keymap = m_compositor.keymap();
    const bool altGr = KeyLabels::hasAltGr(keymap, m_group);
    QList<QList<Key>> rows{
        {{KEY_ESC}, {KEY_GRAVE}, {KEY_1}, {KEY_2}, {KEY_3}, {KEY_4}, {KEY_5}, {KEY_6}, {KEY_7}, {KEY_8}, {KEY_9}, {KEY_0},
         {KEY_MINUS}, {KEY_EQUAL}, {KEY_BACKSPACE, 1.6}},
        {{KEY_TAB, 1.6}, {KEY_Q}, {KEY_W}, {KEY_E}, {KEY_R}, {KEY_T}, {KEY_Y}, {KEY_U}, {KEY_I}, {KEY_O}, {KEY_P},
         {KEY_LEFTBRACE}, {KEY_RIGHTBRACE}, {KEY_BACKSLASH}},
        {{KEY_A}, {KEY_S}, {KEY_D}, {KEY_F}, {KEY_G}, {KEY_H}, {KEY_J}, {KEY_K}, {KEY_L}, {KEY_SEMICOLON},
         {KEY_APOSTROPHE}, {KEY_ENTER, 2.0}},
        {{KEY_LEFTSHIFT, 1.8, KeyLogic::Shift}},
        {{KEY_LEFTCTRL, 1.4, KeyLogic::Control}, {KEY_LEFTMETA, 1.4, KeyLogic::Meta}, {KEY_LEFTALT, 1.4, KeyLogic::Alt},
         {KEY_SPACE, 5.0}},
    };
    if (KeyLabels::hasIsoKey(keymap, m_group)) {
        rows[3].append(Key{KEY_102ND});
    }
    for (const int code : {KEY_Z, KEY_X, KEY_C, KEY_V, KEY_B, KEY_N, KEY_M, KEY_COMMA, KEY_DOT, KEY_SLASH, KEY_UP}) {
        rows[3].append(Key{code});
    }
    if (altGr) {
        rows[4].append(Key{KEY_RIGHTALT, 1.4, KeyLogic::AltGr});
    }
    for (const int code : {KEY_LEFT, KEY_DOWN, KEY_RIGHT}) {
        rows[4].append(Key{code});
    }
    // Code 0 hides the keyboard.
    rows[4].append(Key{0, 1.4});

    QVariantList result;
    for (const auto &row : std::as_const(rows)) {
        QVariantList keys;
        for (const Key &key : row) {
            keys.append(QVariantMap{{u"code"_s, key.code}, {u"span"_s, key.width}, {u"modifier"_s, key.modifier}});
        }
        result.append(QVariant(keys));
    }
    if (result != m_rows) {
        m_rows = result;
        Q_EMIT rowsChanged();
    }
    touch();
}

void Controller::touch()
{
    ++m_revision;
    Q_EMIT revisionChanged();
}

QString Controller::label(int code) const
{
    switch (code) {
    case 0:
        return u"\u25bc"_s;
    case KEY_ESC:
        return u"Esc"_s;
    case KEY_TAB:
        return u"\u21e5"_s;
    case KEY_BACKSPACE:
        return u"\u232b"_s;
    case KEY_ENTER:
        return u"\u23ce"_s;
    case KEY_SPACE:
        return i18nc("@label the space bar", "Space");
    case KEY_UP:
        return u"\u2191"_s;
    case KEY_DOWN:
        return u"\u2193"_s;
    case KEY_LEFT:
        return u"\u2190"_s;
    case KEY_RIGHT:
        return u"\u2192"_s;
    case KEY_LEFTSHIFT:
        return u"\u21e7"_s;
    default:
        break;
    }
    xkb_keymap *keymap = m_compositor.keymap();
    if (code == KEY_RIGHTALT) {
        return u"Alt Gr"_s;
    }
    if (code == KEY_LEFTCTRL || code == KEY_LEFTALT || code == KEY_LEFTMETA) {
        // Options may have exchanged these keys: name what the key does.
        switch (KeyLabels::keysym(keymap, m_group, code)) {
        case XKB_KEY_Control_L:
        case XKB_KEY_Control_R:
            return u"Ctrl"_s;
        case XKB_KEY_Super_L:
        case XKB_KEY_Super_R:
            return m_shortcutsLikeMac ? u"Cmd"_s : u"Super"_s;
        default:
            return u"Alt"_s;
        }
    }
    return KeyLabels::text(keymap, m_group, code, m_modifiers.active(KeyLogic::Shift), m_modifiers.active(KeyLogic::AltGr));
}

QString Controller::hint(int code) const
{
    if (code < KEY_GRAVE && (code < KEY_1 || code > KEY_EQUAL)) {
        return {};
    }
    if (m_modifiers.active(KeyLogic::Shift) || m_modifiers.active(KeyLogic::AltGr)) {
        return {};
    }
    xkb_keymap *keymap = m_compositor.keymap();
    const QString plain = KeyLabels::text(keymap, m_group, code, false, false);
    const QString shifted = KeyLabels::text(keymap, m_group, code, true, false);
    const bool special = code == KEY_ENTER || code == KEY_LEFTSHIFT || code == KEY_LEFTCTRL;
    return special || isLetter(plain) || shifted == plain || code == KEY_SPACE || code >= KEY_F1 ? QString() : shifted;
}

QString Controller::name(int code) const
{
    switch (code) {
    case 0:
        return i18nc("@action:button", "Hide the keyboard");
    case KEY_ESC:
        return i18nc("@action:button name of a key", "Escape");
    case KEY_TAB:
        return i18nc("@action:button name of a key", "Tab");
    case KEY_BACKSPACE:
        return i18nc("@action:button name of a key", "Delete backwards");
    case KEY_ENTER:
        return i18nc("@action:button name of a key", "Enter");
    case KEY_UP:
        return i18nc("@action:button name of a key", "Up");
    case KEY_DOWN:
        return i18nc("@action:button name of a key", "Down");
    case KEY_LEFT:
        return i18nc("@action:button name of a key", "Left");
    case KEY_RIGHT:
        return i18nc("@action:button name of a key", "Right");
    case KEY_LEFTSHIFT:
        return i18nc("@action:button name of a key", "Shift");
    default:
        return label(code);
    }
}

int Controller::modifierState(int modifier) const
{
    if (modifier < 0 || modifier >= KeyLogic::ModifierCount) {
        return 0;
    }
    return int(m_modifiers.state(KeyLogic::Modifier(modifier)));
}

void Controller::tapModifier(int modifier)
{
    if (modifier >= 0 && modifier < KeyLogic::ModifierCount) {
        m_modifiers.tap(KeyLogic::Modifier(modifier));
        touch();
    }
}

void Controller::press(int code)
{
    if (!m_shown || code <= 0) {
        return;
    }
    // A held key repeats with the modifiers it was first typed with.
    m_stroke = m_modifiers.stroke(code);
    m_compositor.send(m_stroke);
    if (m_modifiers.consume()) {
        touch();
    }
    m_repeating = code;
    m_repeat.start(m_delay);
}

void Controller::release(int code)
{
    if (code == m_repeating) {
        m_repeating = 0;
        m_repeat.stop();
        m_stroke.clear();
    }
}

void Controller::repeat()
{
    m_compositor.send(m_stroke);
    m_repeat.setInterval(m_interval);
}

bool Controller::shown() const
{
    return m_shown;
}

bool Controller::canType() const
{
    return m_compositor.canType();
}

QVariantList Controller::rows() const
{
    return m_rows;
}

int Controller::revision() const
{
    return m_revision;
}

void Controller::setShown(bool shown)
{
    if (m_shown == shown) {
        return;
    }
    m_shown = shown;
    release(m_repeating);
    if (shown) {
        m_quit.stop();
    } else {
        m_modifiers.reset();
        touch();
        m_quit.start();
    }
    Q_EMIT shownChanged();
    Q_EMIT VisibleChanged(shown);
}

void Controller::Show()
{
    setShown(true);
}

void Controller::Hide()
{
    setShown(false);
}

void Controller::Toggle()
{
    setShown(!m_shown);
}

bool Controller::Visible() const
{
    return m_shown;
}

void Controller::setInputArea(QWindow *window, const QRectF &area)
{
    if (window) {
        window->setMask(QRegion(area.toAlignedRect()));
    }
}
