// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

// The window with its menus, as the user has it: the standard shortcuts are
// sent as key events to the focused view and checked against the document,
// the clipboard and the file on disk.

#include "documenttab.h"
#include "editorwindow.h"

#include <KAboutData>
#include <KActionCollection>
#include <KLocalizedString>
#include <KTextEditor/Cursor>
#include <KTextEditor/Document>
#include <KTextEditor/Range>
#include <KTextEditor/View>

#include <QAction>
#include <QApplication>
#include <QClipboard>
#include <QFile>
#include <QMenu>
#include <QMenuBar>
#include <QTemporaryDir>
#include <QTest>

namespace
{
// Sends the first key of a standard shortcut to the widget, the way the
// keyboard does.
void sendStandard(QWidget *target, QKeySequence::StandardKey standard)
{
    const QKeyCombination combination = QKeySequence(standard)[0];
    QTest::keyClick(target, combination.key(), combination.keyboardModifiers());
}

void collect(const QList<QAction *> &actions, QList<QAction *> &out)
{
    for (QAction *action : actions) {
        out.append(action);
        if (action->menu()) {
            collect(action->menu()->actions(), out);
        }
    }
}
}

class EditorWindowTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void initTestCase()
    {
        // Drafts and earlier versions go to a scratch folder, never to the
        // user's own data.
        QVERIFY(m_dataHome.isValid());
        qputenv("XDG_DATA_HOME", m_dataHome.path().toUtf8());
        qputenv("XDG_CONFIG_HOME", m_dataHome.path().toUtf8());
        KLocalizedString::setApplicationDomain("selvara-text-editor");
        KAboutData::setApplicationData(KAboutData(QStringLiteral("selvara-text-editor"),
                                                  QStringLiteral("Selvara Text Editor"),
                                                  QStringLiteral("0.1.0"), QString(), KAboutLicense::GPL_V3));
    }

    void menusOwnTheStandardKeys()
    {
        EditorWindow window;
        QList<QAction *> actions;
        collect(window.menuBar()->actions(), actions);
        QList<QKeySequence> keys;
        for (const QAction *action : std::as_const(actions)) {
            keys += action->shortcuts();
        }
        const QList<QKeySequence::StandardKey> standards = {
            QKeySequence::New, QKeySequence::Open, QKeySequence::Save, QKeySequence::SaveAs,
            QKeySequence::Close, QKeySequence::Undo, QKeySequence::Redo, QKeySequence::Cut,
            QKeySequence::Copy, QKeySequence::Paste, QKeySequence::SelectAll, QKeySequence::Find,
            QKeySequence::FindNext, QKeySequence::FindPrevious, QKeySequence::Replace,
            QKeySequence::ZoomIn, QKeySequence::ZoomOut,
        };
        for (QKeySequence::StandardKey standard : standards) {
            QVERIFY2(keys.contains(QKeySequence(standard)), qPrintable(QKeySequence(standard).toString()));
        }
    }

    void noEditorActionSharesAMenuShortcut()
    {
        EditorWindow window;
        window.newTab();
        QList<QAction *> menuActions;
        collect(window.menuBar()->actions(), menuActions);
        QList<QKeySequence> ours;
        for (const QAction *action : std::as_const(menuActions)) {
            ours += action->shortcuts();
        }
        DocumentTab *tab = window.findChild<DocumentTab *>();
        QVERIFY(tab);
        for (QAction *action : tab->view()->actionCollection()->actions()) {
            for (const QKeySequence &key : action->shortcuts()) {
                QVERIFY2(!ours.contains(key), qPrintable(QStringLiteral("%1 also has %2").arg(action->objectName(), key.toString())));
            }
        }
    }

    void keysReachTheEditor()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString path = dir.filePath(QStringLiteral("note.txt"));
        {
            QFile file(path);
            QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Text));
            file.write("first line");
        }

        EditorWindow window;
        window.openUrls({QUrl::fromLocalFile(path)});
        window.show();
        QVERIFY(QTest::qWaitForWindowActive(&window));
        DocumentTab *tab = window.findChild<DocumentTab *>();
        QVERIFY(tab);
        KTextEditor::Document *doc = tab->document();
        KTextEditor::View *view = tab->view();
        view->setFocus();
        QApplication::processEvents();
        QWidget *target = QApplication::focusWidget();
        QVERIFY(target);

        // Select all, copy, then paste at the end.
        sendStandard(target, QKeySequence::SelectAll);
        QTRY_COMPARE(view->selectionText(), QStringLiteral("first line"));
        sendStandard(target, QKeySequence::Copy);
        QTRY_COMPARE(QApplication::clipboard()->text(), QStringLiteral("first line"));
        // Paste replaces a selection, so the selection of the copy goes first.
        view->removeSelection();
        view->setCursorPosition(KTextEditor::Cursor(0, doc->lineLength(0)));
        sendStandard(target, QKeySequence::Paste);
        QTRY_COMPARE(doc->text(), QStringLiteral("first linefirst line"));

        // Cut everything.
        sendStandard(target, QKeySequence::SelectAll);
        sendStandard(target, QKeySequence::Cut);
        QTRY_COMPARE(doc->text(), QString());
        QTRY_COMPARE(QApplication::clipboard()->text(), QStringLiteral("first linefirst line"));
        sendStandard(target, QKeySequence::Undo);

        // Save writes the file; it is not left for the autosave to do.
        view->setCursorPosition(KTextEditor::Cursor(doc->lines() - 1, doc->lineLength(doc->lines() - 1)));
        view->insertText(QStringLiteral(" saved"));
        sendStandard(target, QKeySequence::Save);
        QTRY_VERIFY(!doc->isModified());
        QFile saved(path);
        QVERIFY(saved.open(QIODevice::ReadOnly));
        // The editor ends the file with a line break.
        QCOMPARE(QString::fromUtf8(saved.readAll()).trimmed(), QStringLiteral("first linefirst line saved"));
    }

    void newAndCloseTabKeys()
    {
        EditorWindow window;
        window.newTab();
        window.show();
        QVERIFY(QTest::qWaitForWindowActive(&window));
        QApplication::processEvents();
        QWidget *target = QApplication::focusWidget();
        QVERIFY(target);
        const int before = window.tabCount();
        sendStandard(target, QKeySequence::New);
        QCOMPARE(window.tabCount(), before + 1);
        sendStandard(target, QKeySequence::Close);
        QCOMPARE(window.tabCount(), before);
    }

    void editorHasItsActions()
    {
        // The names the menus trigger: a missing one would do nothing.
        EditorWindow window;
        DocumentTab *tab = window.newTab();
        KActionCollection *actions = tab->view()->actionCollection();
        QStringList missing;
        for (const char *name : {"edit_undo", "edit_redo", "edit_cut", "edit_copy", "edit_paste", "edit_select_all",
                                 "edit_find", "edit_replace", "edit_find_next", "edit_find_prev", "go_goto_line",
                                 "view_inc_font_sizes", "view_dec_font_sizes", "view_reset_font_sizes"}) {
            if (!actions->action(QString::fromLatin1(name))) {
                missing.append(QString::fromLatin1(name));
            }
        }
        QVERIFY2(missing.isEmpty(), qPrintable(missing.join(QStringLiteral(", "))));
    }

private:
    QTemporaryDir m_dataHome;
};

QTEST_MAIN(EditorWindowTest)
#include "editorwindowtest.moc"
