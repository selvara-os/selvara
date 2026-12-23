/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "keylabels.h"
#include "keylogic.h"

#include <QHash>
#include <QTest>

#include <linux/input-event-codes.h>

#include <memory>

using namespace KeyLogic;
using Keymap = std::unique_ptr<xkb_keymap, decltype(&xkb_keymap_unref)>;

namespace
{
Keymap compile(const char *layout)
{
    const std::unique_ptr<xkb_context, decltype(&xkb_context_unref)> context(xkb_context_new(XKB_CONTEXT_NO_FLAGS), &xkb_context_unref);
    const xkb_rule_names names{"evdev", "pc105", layout, nullptr, nullptr};
    return Keymap(xkb_keymap_new_from_names(context.get(), &names, XKB_KEYMAP_COMPILE_NO_FLAGS), &xkb_keymap_unref);
}

// Every press has its release, in reverse order of nesting.
bool balanced(const QList<Event> &events)
{
    QList<int> down;
    for (const Event &event : events) {
        if (event.pressed) {
            down.append(event.code);
        } else if (down.isEmpty() || down.takeLast() != event.code) {
            return false;
        }
    }
    return down.isEmpty();
}
}

class KeyboardTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void labels_data()
    {
        QTest::addColumn<QByteArray>("layout");
        QTest::addColumn<int>("code");
        QTest::addColumn<bool>("shift");
        QTest::addColumn<bool>("altGr");
        QTest::addColumn<QString>("expected");
        const auto row = [](const char *name, const char *layout, int code, bool shift, bool altGr, const QString &expected) {
            QTest::newRow(name) << QByteArray(layout) << code << shift << altGr << expected;
        };
        row("us q", "us", KEY_Q, false, false, QStringLiteral("q"));
        row("us Q", "us", KEY_Q, true, false, QStringLiteral("Q"));
        row("us @", "us", KEY_2, true, false, QStringLiteral("@"));
        row("it ograve", "it", KEY_SEMICOLON, false, false, QStringLiteral("\u00f2"));
        row("it @", "it", KEY_SEMICOLON, false, true, QStringLiteral("@"));
        row("it quote", "it", KEY_2, true, false, QStringLiteral("\""));
        row("it euro", "it", KEY_E, false, true, QStringLiteral("\u20ac"));
        row("de z", "de", KEY_Y, false, false, QStringLiteral("z"));
        row("de udiaeresis", "de", KEY_LEFTBRACE, false, false, QStringLiteral("\u00fc"));
        row("de @", "de", KEY_Q, false, true, QStringLiteral("@"));
        row("de dead acute", "de", KEY_EQUAL, false, false, QStringLiteral("\u00b4"));
    }
    void labels()
    {
        QFETCH(QByteArray, layout);
        QFETCH(int, code);
        QFETCH(bool, shift);
        QFETCH(bool, altGr);
        QFETCH(QString, expected);
        const Keymap keymap = compile(layout.constData());
        QVERIFY(keymap);
        QCOMPARE(KeyLabels::text(keymap.get(), 0, code, shift, altGr), expected);
    }
    void extraKeys()
    {
        QVERIFY(!KeyLabels::hasAltGr(compile("us").get(), 0));
        QVERIFY(KeyLabels::hasAltGr(compile("it").get(), 0));
        QVERIFY(!KeyLabels::hasIsoKey(compile("us").get(), 0));
        QVERIFY(KeyLabels::hasIsoKey(compile("de").get(), 0));
        const Keymap two = compile("us,it");
        QCOMPARE(KeyLabels::text(two.get(), 1, KEY_SEMICOLON, false, false), QStringLiteral("\u00f2"));
        QCOMPARE(KeyLabels::text(two.get(), 0, KEY_SEMICOLON, false, false), QStringLiteral(";"));
    }
    void latchAndLock()
    {
        Modifiers modifiers;
        modifiers.tap(Shift);
        QCOMPARE(modifiers.state(Shift), State::Latched);
        QCOMPARE(modifiers.stroke(KEY_A),
                 (QList<Event>{{KEY_LEFTSHIFT, true}, {KEY_A, true}, {KEY_A, false}, {KEY_LEFTSHIFT, false}}));
        QVERIFY(modifiers.consume());
        QCOMPARE(modifiers.stroke(KEY_A), (QList<Event>{{KEY_A, true}, {KEY_A, false}}));

        modifiers.tap(Control);
        modifiers.tap(Control);
        QCOMPARE(modifiers.state(Control), State::Locked);
        QVERIFY(!modifiers.consume());
        QCOMPARE(modifiers.state(Control), State::Locked);
        modifiers.tap(Control);
        QCOMPARE(modifiers.state(Control), State::Off);
    }
    void nothingStaysDown()
    {
        for (int mask = 0; mask < (1 << ModifierCount); ++mask) {
            Modifiers modifiers;
            for (int i = 0; i < ModifierCount; ++i) {
                if (mask & (1 << i)) {
                    modifiers.tap(Modifier(i));
                }
            }
            QVERIFY(balanced(modifiers.stroke(KEY_X)));
            modifiers.reset();
            QCOMPARE(modifiers.stroke(KEY_X).size(), 2);
        }
    }
};

QTEST_GUILESS_MAIN(KeyboardTest)

#include "keyboardtest.moc"
