// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "editorwindow.h"
#include "documenttab.h"
#include "versionstore.h"

#include <KActionCollection>
#include <KConfigGroup>
#include <KWindowEffects>
#include <KLocalizedString>
#include <KSharedConfig>
#include <KTextEditor/Document>
#include <KTextEditor/View>

#include <QAction>
#include <QApplication>
#include <QCloseEvent>
#include <QDialog>
#include <QDebug>
#include <QDialogButtonBox>
#include <QDir>
#include <QFile>
#include <QFileDialog>
#include <QFormLayout>
#include <QLabel>
#include <QListWidget>
#include <QLocale>
#include <QMenuBar>
#include <QPaintEvent>
#include <QPainter>
#include <QShowEvent>
#include <QPushButton>
#include <QSignalBlocker>
#include <QSpinBox>
#include <QStandardPaths>
#include <QTabBar>
#include <QTabWidget>
#include <QVBoxLayout>

#include <utility>

namespace
{
KConfigGroup settings()
{
    return KSharedConfig::openConfig(QStringLiteral(APP_ID "rc"))->group(QStringLiteral("Editor"));
}

// Every action in the menus of the window, submenus included.
void collectMenuActions(const QList<QAction *> &actions, QList<QAction *> &out)
{
    for (QAction *action : actions) {
        out.append(action);
        if (action->menu()) {
            collectMenuActions(action->menu()->actions(), out);
        }
    }
}
}

EditorWindow::EditorWindow(QWidget *parent)
    : QMainWindow(parent)
{
    m_tabs = new QTabWidget(this);
    m_tabs->setDocumentMode(true);
    m_tabs->setTabsClosable(true);
    m_tabs->setMovable(true);
    m_tabs->tabBar()->setExpanding(false);
    // With one file open the tab bar has nothing to say.
    m_tabs->tabBar()->setAutoHide(true);
    m_tabs->tabBar()->setElideMode(Qt::ElideNone);
    setCentralWidget(m_tabs);
    setAttribute(Qt::WA_TranslucentBackground);
    m_tabs->setAttribute(Qt::WA_TranslucentBackground);
    m_tabs->setStyleSheet(QStringLiteral("QTabWidget::pane { border: 0; background: transparent; } QTabBar { background: transparent; }"));
    connect(m_tabs, &QTabWidget::tabCloseRequested, this, &EditorWindow::closeTab);
    connect(m_tabs, &QTabWidget::currentChanged, this, [this] {
        updateTitle();
        if (DocumentTab *tab = currentTab()) {
            m_previewAction->setEnabled(tab->isMarkdown());
            syncLineNumbersAction();
            tab->view()->setFocus();
        }
    });
    setupMenus();
    resize(960, 680);
}

DocumentTab *EditorWindow::currentTab() const
{
    return qobject_cast<DocumentTab *>(m_tabs->currentWidget());
}

DocumentTab *EditorWindow::newTab()
{
    auto *tab = new DocumentTab(m_tabs);
    applySettings(tab);
    const int index = m_tabs->addTab(tab, tab->title());
    connect(tab, &DocumentTab::kindChanged, this, [this, tab] {
        applySettings(tab);
        if (tab == currentTab()) {
            syncLineNumbersAction();
        }
    });
    connect(tab, &DocumentTab::titleChanged, this, [this, tab] {
        m_tabs->setTabText(m_tabs->indexOf(tab), tab->title());
        m_previewAction->setEnabled(tab == currentTab() && tab->isMarkdown());
        updateTitle();
    });
    keepMenuShortcuts(tab);
    m_tabs->setCurrentIndex(index);
    tab->view()->setFocus();
    return tab;
}

// The editor's own actions carry the standard keys too (Ctrl+A, Ctrl+C,
// Ctrl+Z...). Two actions of one window with the same shortcut cancel each
// other out, so the key did nothing at all. The menus own those keys and
// trigger the editor's actions (triggerViewAction); the editor keeps the
// actions, without the keys the menus use.
void EditorWindow::keepMenuShortcuts(DocumentTab *tab)
{
    QList<QAction *> menuActions;
    collectMenuActions(menuBar()->actions(), menuActions);
    QList<QKeySequence> ours;
    for (const QAction *action : std::as_const(menuActions)) {
        ours += action->shortcuts();
    }
    KActionCollection *collection = tab->view()->actionCollection();
    for (QAction *action : collection->actions()) {
        const QList<QKeySequence> theirs = action->shortcuts();
        QList<QKeySequence> kept;
        for (const QKeySequence &key : theirs) {
            if (!ours.contains(key)) {
                kept.append(key);
            }
        }
        if (kept.size() != theirs.size()) {
            action->setShortcuts(kept);
        }
    }
}

void EditorWindow::openUrls(const QList<QUrl> &urls)
{
    for (const QUrl &url : urls) {
        // Reuse an empty untitled tab instead of leaving it behind.
        DocumentTab *tab = currentTab();
        if (!tab || !tab->isBlankDraft()) {
            tab = newTab();
        } else {
            tab->discardIfEmptyDraft();
        }
        tab->open(url);
    }
}

void EditorWindow::restoreDrafts()
{
    const QDir drafts(VersionStore::draftsDir());
    const auto files = drafts.entryInfoList({QStringLiteral("*.txt")}, QDir::Files, QDir::Time | QDir::Reversed);
    for (const QFileInfo &file : files) {
        // A draft with nothing in it is not worth a tab: it would sit next
        // to the file that was asked for as an empty "Untitled".
        QFile content(file.absoluteFilePath());
        if (content.open(QIODevice::ReadOnly) && content.readAll().trimmed().isEmpty()) {
            content.close();
            content.remove();
            continue;
        }
        newTab()->openDraft(file.absoluteFilePath());
    }
}

// Line numbers are for code: off for plain text and Markdown, on for the
// programming and markup languages, until the user chooses in the View menu
// (ADR-0453).
bool EditorWindow::lineNumbersFor(const DocumentTab *tab) const
{
    const KConfigGroup group = settings();
    return group.hasKey("LineNumbers") ? group.readEntry("LineNumbers", false) : tab->isCode();
}

void EditorWindow::applySettings(DocumentTab *tab)
{
    const KConfigGroup group = settings();
    tab->view()->setConfigValue(QStringLiteral("line-numbers"), lineNumbersFor(tab));
    // No column for bookmarks, and folding only where there is code to fold:
    // a note has no use for a blank strip beside it.
    tab->view()->setConfigValue(QStringLiteral("icon-bar"), false);
    tab->view()->setConfigValue(QStringLiteral("folding-bar"), tab->isCode());
    tab->view()->setConfigValue(QStringLiteral("dynamic-word-wrap"), group.readEntry("WordWrap", true));
    // Code and plain text in Geist Mono; the editor's own interface is in
    // Geist like the rest (Davide, ADR-0372).
    QFont font(QStringLiteral("Geist Mono"));
    font.setPointSize(group.readEntry("FontSize", 11));
    tab->view()->setConfigValue(QStringLiteral("font"), font);
    tab->setPreviewVisible(group.readEntry("MarkdownPreview", true));
}

bool EditorWindow::glassWanted() const
{
    const KConfigGroup appearance = KSharedConfig::openConfig(QStringLiteral("@DISTRO_ID@rc"))->group(QStringLiteral("Appearance"));
    return appearance.readEntry("AnimationLevel", QStringLiteral("Full")) != QStringLiteral("Minimal") && !appearance.readEntry("ReduceTransparency", false);
}

// The window is see-through where its own parts do not paint: the window
// colour at the opacity of the shell's glass, with the compositor's blur
// behind it (KWin has one blur strength for every surface).
void EditorWindow::paintEvent(QPaintEvent *event)
{
    Q_UNUSED(event)
    QPainter painter(this);
    QColor color = palette().color(QPalette::Window);
    // A light window over a dark wallpaper turns grey sooner than a dark one
    // turns pale: it lets less through.
    const double glass = color.lightness() < 128 ? 0.80 : 0.94;
    color.setAlphaF(glassWanted() ? glass : 1.0);
    painter.setCompositionMode(QPainter::CompositionMode_Source);
    painter.fillRect(rect(), color);
}

void EditorWindow::showEvent(QShowEvent *event)
{
    QMainWindow::showEvent(event);
    KWindowEffects::enableBlurBehind(windowHandle(), glassWanted());
}

void EditorWindow::triggerViewAction(const char *name)
{
    if (DocumentTab *tab = currentTab()) {
        if (QAction *action = tab->view()->actionCollection()->action(QString::fromLatin1(name))) {
            action->trigger();
        } else {
            qWarning() << "The editor has no action" << name;
        }
    }
}

void EditorWindow::setupMenus()
{
    QMenu *file = menuBar()->addMenu(i18nc("@title:menu", "File"));
    QAction *action = file->addAction(QIcon::fromTheme(QStringLiteral("document-new")), i18nc("@action:inmenu", "New Tab"), this, [this] { newTab(); });
    action->setShortcut(QKeySequence::New);
    action = file->addAction(QIcon::fromTheme(QStringLiteral("document-open")), i18nc("@action:inmenu", "Open…"), this, &EditorWindow::openFile);
    action->setShortcut(QKeySequence::Open);
    file->addSeparator();
    action = file->addAction(QIcon::fromTheme(QStringLiteral("document-save")), i18nc("@action:inmenu", "Save Now"), this, [this] {
        if (DocumentTab *tab = currentTab()) {
            tab->isDraft() ? saveAs() : tab->saveNow();
        }
    });
    action->setShortcut(QKeySequence::Save);
    action = file->addAction(QIcon::fromTheme(QStringLiteral("document-save-as")), i18nc("@action:inmenu", "Save As…"), this, &EditorWindow::saveAs);
    action->setShortcut(QKeySequence::SaveAs);
    file->addAction(QIcon::fromTheme(QStringLiteral("document-revert")), i18nc("@action:inmenu", "Earlier Versions…"), this, &EditorWindow::showVersions);
    file->addSeparator();
    action = file->addAction(QIcon::fromTheme(QStringLiteral("tab-close")), i18nc("@action:inmenu", "Close Tab"), this, [this] { closeTab(m_tabs->currentIndex()); });
    action->setShortcut(QKeySequence::Close);
    action = file->addAction(QIcon::fromTheme(QStringLiteral("application-exit")), i18nc("@action:inmenu", "Quit"), this, &QWidget::close);
    action->setShortcut(QKeySequence::Quit);

    QMenu *edit = menuBar()->addMenu(i18nc("@title:menu", "Edit"));
    action = edit->addAction(QIcon::fromTheme(QStringLiteral("edit-undo")), i18nc("@action:inmenu", "Undo"), this, [this] { triggerViewAction("edit_undo"); });
    action->setShortcut(QKeySequence::Undo);
    action = edit->addAction(QIcon::fromTheme(QStringLiteral("edit-redo")), i18nc("@action:inmenu", "Redo"), this, [this] { triggerViewAction("edit_redo"); });
    action->setShortcut(QKeySequence::Redo);
    edit->addSeparator();
    action = edit->addAction(QIcon::fromTheme(QStringLiteral("edit-cut")), i18nc("@action:inmenu", "Cut"), this, [this] { triggerViewAction("edit_cut"); });
    action->setShortcut(QKeySequence::Cut);
    action = edit->addAction(QIcon::fromTheme(QStringLiteral("edit-copy")), i18nc("@action:inmenu", "Copy"), this, [this] { triggerViewAction("edit_copy"); });
    action->setShortcut(QKeySequence::Copy);
    action = edit->addAction(QIcon::fromTheme(QStringLiteral("edit-paste")), i18nc("@action:inmenu", "Paste"), this, [this] { triggerViewAction("edit_paste"); });
    action->setShortcut(QKeySequence::Paste);
    action = edit->addAction(QIcon::fromTheme(QStringLiteral("edit-select-all")), i18nc("@action:inmenu", "Select All"), this, [this] { triggerViewAction("edit_select_all"); });
    action->setShortcut(QKeySequence::SelectAll);
    action = edit->addAction(i18nc("@action:inmenu", "Comment or Uncomment"), this, [this] { triggerViewAction("tools_toggle_comment"); });
    edit->addSeparator();
    action = edit->addAction(QIcon::fromTheme(QStringLiteral("edit-find")), i18nc("@action:inmenu", "Find…"), this, [this] { triggerViewAction("edit_find"); });
    action->setShortcut(QKeySequence::Find);
    action = edit->addAction(i18nc("@action:inmenu", "Find Next"), this, [this] { triggerViewAction("edit_find_next"); });
    action->setShortcut(QKeySequence::FindNext);
    action = edit->addAction(i18nc("@action:inmenu", "Find Previous"), this, [this] { triggerViewAction("edit_find_prev"); });
    action->setShortcut(QKeySequence::FindPrevious);
    action = edit->addAction(QIcon::fromTheme(QStringLiteral("edit-find-replace")), i18nc("@action:inmenu", "Find and Replace…"), this, [this] { triggerViewAction("edit_replace"); });
    action->setShortcut(QKeySequence::Replace);
    action = edit->addAction(i18nc("@action:inmenu", "Go to Line…"), this, [this] { triggerViewAction("go_goto_line"); });
    action->setShortcut(QKeySequence(Qt::CTRL | Qt::Key_G));

    QMenu *view = menuBar()->addMenu(i18nc("@title:menu", "View"));
    m_lineNumbersAction = view->addAction(i18nc("@action:inmenu", "Line Numbers"));
    m_lineNumbersAction->setCheckable(true);
    syncLineNumbersAction();
    connect(m_lineNumbersAction, &QAction::toggled, this, [this](bool on) {
        KConfigGroup group = settings();
        group.writeEntry("LineNumbers", on);
        group.sync();
        for (int i = 0; i < m_tabs->count(); ++i) {
            applySettings(qobject_cast<DocumentTab *>(m_tabs->widget(i)));
        }
    });
    m_wrapAction = view->addAction(i18nc("@action:inmenu", "Wrap Long Lines"));
    m_wrapAction->setCheckable(true);
    m_wrapAction->setChecked(settings().readEntry("WordWrap", true));
    connect(m_wrapAction, &QAction::toggled, this, [this](bool on) {
        KConfigGroup group = settings();
        group.writeEntry("WordWrap", on);
        group.sync();
        for (int i = 0; i < m_tabs->count(); ++i) {
            applySettings(qobject_cast<DocumentTab *>(m_tabs->widget(i)));
        }
    });
    action = view->addAction(QIcon::fromTheme(QStringLiteral("zoom-in")), i18nc("@action:inmenu", "Zoom In"), this, [this] { triggerViewAction("view_inc_font_sizes"); });
    action->setShortcuts({QKeySequence::ZoomIn, QKeySequence(Qt::CTRL | Qt::Key_Equal)});
    action = view->addAction(QIcon::fromTheme(QStringLiteral("zoom-out")), i18nc("@action:inmenu", "Zoom Out"), this, [this] { triggerViewAction("view_dec_font_sizes"); });
    action->setShortcut(QKeySequence::ZoomOut);
    action = view->addAction(QIcon::fromTheme(QStringLiteral("zoom-original")), i18nc("@action:inmenu", "Actual Size"), this, [this] { triggerViewAction("view_reset_font_sizes"); });
    action->setShortcut(QKeySequence(Qt::CTRL | Qt::Key_0));
    view->addSeparator();
    m_previewAction = view->addAction(i18nc("@action:inmenu", "Markdown Preview"));
    m_previewAction->setCheckable(true);
    m_previewAction->setChecked(settings().readEntry("MarkdownPreview", true));
    m_previewAction->setShortcut(QKeySequence(Qt::CTRL | Qt::SHIFT | Qt::Key_M));
    connect(m_previewAction, &QAction::toggled, this, [this](bool on) {
        KConfigGroup group = settings();
        group.writeEntry("MarkdownPreview", on);
        group.sync();
        if (DocumentTab *tab = currentTab()) {
            tab->setPreviewVisible(on);
        }
    });
    view->addSeparator();
    action = view->addAction(QIcon::fromTheme(QStringLiteral("configure")), i18nc("@action:inmenu", "Settings…"), this, &EditorWindow::showSettings);
    action->setShortcuts({QKeySequence(Qt::META | Qt::Key_Comma), QKeySequence(Qt::CTRL | Qt::Key_Comma)});
}

// The menu item shows what the current document has.
void EditorWindow::syncLineNumbersAction()
{
    const DocumentTab *tab = currentTab();
    if (!m_lineNumbersAction || !tab) {
        return;
    }
    const QSignalBlocker blocker(m_lineNumbersAction);
    m_lineNumbersAction->setChecked(lineNumbersFor(tab));
}

void EditorWindow::openFile()
{
    const QList<QUrl> urls = QFileDialog::getOpenFileUrls(this, i18nc("@title:window", "Open"),
                                                          QUrl::fromLocalFile(QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation)));
    openUrls(urls);
}

void EditorWindow::saveAs()
{
    DocumentTab *tab = currentTab();
    if (!tab) {
        return;
    }
    const QString suggested = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation) + QLatin1Char('/') + tab->title() + QStringLiteral(".txt");
    const QUrl url = QFileDialog::getSaveFileUrl(this, i18nc("@title:window", "Save As"),
                                                 tab->isDraft() ? QUrl::fromLocalFile(suggested) : tab->document()->url());
    if (!url.isEmpty()) {
        tab->saveAs(url);
    }
}

void EditorWindow::showVersions()
{
    DocumentTab *tab = currentTab();
    if (!tab || tab->isDraft()) {
        return;
    }
    QDialog dialog(this);
    dialog.setWindowTitle(i18nc("@title:window", "Earlier Versions"));
    auto *layout = new QVBoxLayout(&dialog);
    auto *intro = new QLabel(i18nc("@info", "Every time the document is saved, the version before is kept. Choose one to go back to it; the current text becomes a version too."), &dialog);
    intro->setWordWrap(true);
    layout->addWidget(intro);
    auto *list = new QListWidget(&dialog);
    const auto versions = VersionStore::versions(tab->document()->url());
    for (const auto &version : versions) {
        auto *item = new QListWidgetItem(QLocale().toString(version.time, QLocale::LongFormat), list);
        item->setData(Qt::UserRole, version.path);
    }
    if (versions.isEmpty()) {
        list->addItem(i18nc("@info", "No earlier versions yet."));
        list->setEnabled(false);
    }
    layout->addWidget(list);
    auto *buttons = new QDialogButtonBox(QDialogButtonBox::Cancel, &dialog);
    QPushButton *restore = buttons->addButton(i18nc("@action:button", "Go Back to This Version"), QDialogButtonBox::AcceptRole);
    restore->setEnabled(false);
    connect(list, &QListWidget::currentItemChanged, restore, [restore](QListWidgetItem *item) {
        restore->setEnabled(item && !item->data(Qt::UserRole).toString().isEmpty());
    });
    connect(buttons, &QDialogButtonBox::accepted, &dialog, &QDialog::accept);
    connect(buttons, &QDialogButtonBox::rejected, &dialog, &QDialog::reject);
    layout->addWidget(buttons);
    dialog.resize(460, 420);
    if (dialog.exec() == QDialog::Accepted && list->currentItem()) {
        tab->restore(list->currentItem()->data(Qt::UserRole).toString());
    }
}

void EditorWindow::showSettings()
{
    QDialog dialog(this);
    dialog.setWindowTitle(i18nc("@title:window", "Text Editor Settings"));
    auto *form = new QFormLayout(&dialog);
    auto *size = new QSpinBox(&dialog);
    size->setRange(8, 32);
    size->setValue(settings().readEntry("FontSize", 11));
    size->setAccessibleName(i18nc("@label:spinbox", "Text size"));
    form->addRow(i18nc("@label:spinbox", "Text size:"), size);
    auto *buttons = new QDialogButtonBox(QDialogButtonBox::Ok | QDialogButtonBox::Cancel, &dialog);
    connect(buttons, &QDialogButtonBox::accepted, &dialog, &QDialog::accept);
    connect(buttons, &QDialogButtonBox::rejected, &dialog, &QDialog::reject);
    form->addRow(buttons);
    if (dialog.exec() == QDialog::Accepted) {
        KConfigGroup group = settings();
        group.writeEntry("FontSize", size->value());
        group.sync();
        for (int i = 0; i < m_tabs->count(); ++i) {
            applySettings(qobject_cast<DocumentTab *>(m_tabs->widget(i)));
        }
    }
}

void EditorWindow::closeTab(int index)
{
    auto *tab = qobject_cast<DocumentTab *>(m_tabs->widget(index));
    if (!tab) {
        return;
    }
    tab->saveNow();
    tab->discardIfEmptyDraft();
    m_tabs->removeTab(index);
    tab->deleteLater();
    if (m_tabs->count() == 0) {
        newTab();
    }
}

void EditorWindow::updateTitle()
{
    DocumentTab *tab = currentTab();
    setWindowTitle(tab ? tab->title() : QString());
}

// Nothing to ask: every document is saved, drafts come back next time.
void EditorWindow::closeEvent(QCloseEvent *event)
{
    for (int i = 0; i < m_tabs->count(); ++i) {
        if (auto *tab = qobject_cast<DocumentTab *>(m_tabs->widget(i))) {
            tab->saveNow();
            tab->discardIfEmptyDraft();
        }
    }
    event->accept();
}

int EditorWindow::tabCount() const
{
    return m_tabs->count();
}
