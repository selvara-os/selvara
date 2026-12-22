// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "documenttab.h"

#include <KAboutData>
#include <KLocalizedString>
#include <KTextEditor/Document>
#include <KTextEditor/Range>
#include <KTextEditor/View>

#include <QAction>
#include <QApplication>
#include <QClipboard>
#include <QMenu>
#include <QTest>

class DocumentTabTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void initTestCase()
    {
        KLocalizedString::setApplicationDomain("selvara-text-editor");
        KAboutData::setApplicationData(KAboutData(QStringLiteral("selvara-text-editor"),
                                                  QStringLiteral("Selvara Text Editor"),
                                                  QStringLiteral("0.1.0"), QString(), KAboutLicense::GPL_V3));
    }

    void contextMenuProvidesEditingActions()
    {
        auto *tab = new DocumentTab;
        QMenu *menu = tab->view()->contextMenu();
        QVERIFY(menu);

        QStringList actionNames;
        for (QAction *action : menu->actions()) {
            actionNames.append(action->objectName());
            actionNames.append(action->text());
        }
        QVERIFY2(actionNames.contains(QStringLiteral("edit_copy")) || actionNames.contains(QStringLiteral("Copy")),
                 qPrintable(actionNames.join(QStringLiteral(", "))));
        QVERIFY(actionNames.contains(QStringLiteral("edit_paste")) || actionNames.contains(QStringLiteral("Paste")));
        QVERIFY(actionNames.contains(QStringLiteral("edit_select_all")) || actionNames.contains(QStringLiteral("Select All")));
    }

    void keyboardCopyAndPasteUseTheEditorClipboard()
    {
        auto *tab = new DocumentTab;
        tab->show();
        tab->view()->setFocus();
        tab->document()->setText(QStringLiteral("clipboard selection"));
        tab->view()->setSelection(KTextEditor::Range(0, 0, 0, 19));
        QCoreApplication::processEvents();

        QTest::keyClick(tab->view(), Qt::Key_A, Qt::ControlModifier);
        QTest::keyClick(tab->view(), Qt::Key_C, Qt::ControlModifier);
        QTRY_COMPARE(QApplication::clipboard()->text(), QStringLiteral("clipboard selection"));

        tab->document()->setText(QStringLiteral(""));
        tab->view()->setFocus();
        QTest::keyClick(tab->view(), Qt::Key_V, Qt::ControlModifier);
        QTRY_COMPARE(tab->document()->text(), QStringLiteral("clipboard selection"));
    }
};

QTEST_MAIN(DocumentTabTest)
#include "documenttabtest.moc"
