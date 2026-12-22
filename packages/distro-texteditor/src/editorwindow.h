// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QMainWindow>
#include <QUrl>

class DocumentTab;
class QAction;
class QTabWidget;

// The @DISTRO_BRAND@ Text Editor window (ADR-0261): tabs, the menus in the
// top bar, Find and Replace, line numbers, Markdown preview, settings with
// Meta+comma, and no "save before closing?" question: everything is saved
// as you type.
class EditorWindow : public QMainWindow
{
    Q_OBJECT

public:
    explicit EditorWindow(QWidget *parent = nullptr);

    DocumentTab *newTab();
    void openUrls(const QList<QUrl> &urls);
    void restoreDrafts();
    int tabCount() const;

protected:
    void closeEvent(QCloseEvent *event) override;
    void paintEvent(QPaintEvent *event) override;
    void showEvent(QShowEvent *event) override;

private:
    DocumentTab *currentTab() const;
    // Selvara Glass: see-through with the compositor's blur, opaque at the
    // animation level Minimal and with Reduce transparency on.
    bool glassWanted() const;
    void setupMenus();
    void keepMenuShortcuts(DocumentTab *tab);
    void openFile();
    void saveAs();
    void showVersions();
    void showSettings();
    void closeTab(int index);
    void updateTitle();
    void applySettings(DocumentTab *tab);
    bool lineNumbersFor(const DocumentTab *tab) const;
    void syncLineNumbersAction();
    void triggerViewAction(const char *name);

    QTabWidget *m_tabs = nullptr;
    QAction *m_previewAction = nullptr;
    QAction *m_lineNumbersAction = nullptr;
    QAction *m_wrapAction = nullptr;
};
