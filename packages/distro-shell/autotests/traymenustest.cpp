/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "traymenus.h"

#include <QAction>
#include <QApplication>
#include <QMenu>
#include <QTest>

using namespace Qt::StringLiterals;

class TrayMenusTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    // The rows the popup draws: no mnemonic markers, the shortcut apart
    // from the text, a submenu as children, a separator only between rows.
    void rowsCarryTextHintCheckedAndChildren()
    {
        TrayMenus trayMenus;
        QMenu menu;
        menu.addSeparator();
        auto save = menu.addAction(u"&Save As…\tCtrl+Shift+S"_s);
        save->setShortcut(QKeySequence(u"Ctrl+Shift+S"_s));
        auto grid = menu.addAction(u"Show &Grid"_s);
        grid->setCheckable(true);
        grid->setChecked(true);
        auto more = menu.addMenu(u"More"_s);
        more->addAction(u"Inner"_s);
        menu.addSeparator();
        QAction top(u"File"_s);
        top.setMenu(&menu);

        const QVariantList list = trayMenus.entries(&top);
        QCOMPARE(list.size(), 3);
        const QVariantMap first = list.at(0).toMap();
        QCOMPARE(first.value(u"text"_s).toString(), u"Save As…"_s);
        QVERIFY(!first.value(u"hint"_s).toString().isEmpty());
        QVERIFY(list.at(1).toMap().value(u"checked"_s).toBool());
        QCOMPARE(list.at(2).toMap().value(u"children"_s).toList().size(), 1);
    }
};

QTEST_MAIN(TrayMenusTest)

#include "traymenustest.moc"
