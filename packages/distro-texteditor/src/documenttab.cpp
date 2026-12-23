// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "documenttab.h"
#include "versionstore.h"

#include <KLocalizedString>
#include <KTextEditor/Document>
#include <KTextEditor/Editor>
#include <KTextEditor/View>

#include <QDir>
#include <QEvent>
#include <QFile>
#include <QFileInfo>
#include <QHBoxLayout>
#include <QLabel>
#include <QPalette>
#include <QScrollBar>
#include <QSplitter>
#include <QTextBrowser>
#include <QUuid>
#include <QTextBlock>
#include <QTextCursor>
#include <QVBoxLayout>

namespace
{
constexpr int SaveDelayMs = 1500;
constexpr int PreviewDelayMs = 300;
}

DocumentTab::DocumentTab(QWidget *parent)
    : QWidget(parent)
{
    m_document = KTextEditor::Editor::instance()->createDocument(this);
    m_document->setModifiedOnDiskWarning(false);
    m_view = m_document->createView(this);
    // This app does not create a KXMLGUIFactory for each view. Without an
    // explicit menu, KTextEditor's contextMenu() is empty, so right-click
    // appears to do nothing even though the view action collection exists.
    m_view->setContextMenu(m_view->defaultContextMenu());
    applyTheme();
    m_view->setConfigValue(QStringLiteral("dynamic-word-wrap"), true);
    m_view->setConfigValue(QStringLiteral("scrollbar-minimap"), false);
    // The strip at the left edge (marks and folding) is empty in a notes
    // editor and showed as a stray border.
    m_view->setConfigValue(QStringLiteral("icon-bar"), false);
    m_view->setConfigValue(QStringLiteral("folding-bar"), false);
    // The view's own status bar speaks of INSERT, soft tabs and spelling
    // dictionaries; ours says where the cursor is and what kind of document
    // this is, in plain words (ADR-0453).
    m_view->setStatusBarEnabled(false);

    m_preview = new QTextBrowser(this);
    m_preview->setOpenExternalLinks(true);
    m_preview->setFrameShape(QFrame::NoFrame);
    m_preview->setAccessibleName(i18nc("@info:whatsthis", "Markdown preview"));
    m_preview->document()->setDocumentMargin(24);
    // See-through like the window, no border: both panes reach the status bar.
    m_preview->setStyleSheet(QStringLiteral("QTextBrowser { background: transparent; border: 0; }"));
    m_preview->viewport()->setAutoFillBackground(false);
    // Bullets stand under the paragraph text above, the text after them.
    m_preview->document()->setIndentWidth(18);

    m_view->setContentsMargins(0, 0, 0, 0);
    m_splitter = new QSplitter(Qt::Horizontal, this);
    m_splitter->setHandleWidth(1);
    m_splitter->setContentsMargins(0, 0, 0, 0);
    m_splitter->addWidget(m_view);
    m_splitter->addWidget(m_preview);
    m_splitter->setChildrenCollapsible(false);
    m_splitter->setStretchFactor(0, 1);
    m_splitter->setStretchFactor(1, 1);
    m_preview->hide();

    auto makeLabel = [this] {
        auto *label = new QLabel(this);
        label->setForegroundRole(QPalette::PlaceholderText);
        return label;
    };
    m_position = makeLabel();
    m_overwrite = makeLabel();
    m_overwrite->setText(i18nc("@info:status typing replaces the text after the cursor", "Typing over text"));
    m_overwrite->setToolTip(i18nc("@info:tooltip", "Typing replaces the letters after the cursor. Press Insert to go back to normal typing."));
    m_overwrite->hide();
    m_kind = makeLabel();
    m_count = makeLabel();
    auto *status = new QHBoxLayout;
    status->setContentsMargins(14, 6, 14, 8);
    status->setSpacing(18);
    status->addWidget(m_position);
    status->addStretch(1);
    status->addWidget(m_overwrite);
    status->addWidget(m_count);
    status->addWidget(m_kind);

    auto *layout = new QVBoxLayout(this);
    layout->setContentsMargins(0, 0, 0, 0);
    layout->setSpacing(0);
    layout->addWidget(m_splitter, 1);
    layout->addLayout(status);

    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(SaveDelayMs);
    connect(&m_saveTimer, &QTimer::timeout, this, &DocumentTab::saveNow);
    m_previewTimer.setSingleShot(true);
    m_previewTimer.setInterval(PreviewDelayMs);
    connect(&m_previewTimer, &QTimer::timeout, this, &DocumentTab::updatePreview);

    // The word and character count is worked out a moment after the typing
    // stops, so a long document does not slow the typing down.
    m_countTimer.setSingleShot(true);
    m_countTimer.setInterval(250);
    connect(&m_countTimer, &QTimer::timeout, this, &DocumentTab::updateCount);
    connect(m_document, &KTextEditor::Document::textChanged, this, [this] {
        m_countTimer.start();
        scheduleSave();
        if (m_preview->isVisible()) {
            m_previewTimer.start();
        }
    });
    connect(m_document, &KTextEditor::Document::documentUrlChanged, this, &DocumentTab::titleChanged);
    connect(m_document, &KTextEditor::Document::highlightingModeChanged, this, [this] {
        setPreviewVisible(m_previewWanted);
        updateStatus();
        Q_EMIT kindChanged();
    });
    updateCount();
    connect(m_view, &KTextEditor::View::cursorPositionChanged, this, &DocumentTab::updateStatus);
    connect(m_view, &KTextEditor::View::viewModeChanged, this, &DocumentTab::updateStatus);
    updateStatus();
}

void DocumentTab::updateCount()
{
    const QString text = m_document->text();
    qsizetype words = 0;
    bool inWord = false;
    for (const QChar ch : text) {
        const bool space = ch.isSpace();
        if (!space && !inWord) {
            ++words;
        }
        inWord = !space;
    }
    m_count->setText(i18nc("@info:status the number of words and characters of the document", "%1 words, %2 characters", words, text.size()));
}

void DocumentTab::updateStatus()
{
    const KTextEditor::Cursor cursor = m_view->cursorPositionVirtual();
    m_position->setText(i18nc("@info:status where the cursor is", "Line %1, Column %2", cursor.line() + 1, cursor.column() + 1));
    m_overwrite->setVisible(m_view->viewMode() == KTextEditor::View::NormalModeOverwrite);
    m_kind->setText(isCode() || isMarkdown() ? m_document->highlightingMode() : i18nc("@info:status kind of document", "Plain text"));
}

// The editing area on our colours, light or dark. Said by name: left to
// itself KTextEditor chose its own dark theme, blue beside our warm window.
void DocumentTab::applyTheme()
{
    const bool dark = palette().color(QPalette::Base).lightness() < 128;
    const QString theme = dark ? QStringLiteral("@DISTRO_NAME@ Dark") : QStringLiteral("@DISTRO_NAME@ Light");
    if (m_view->configValue(QStringLiteral("theme")).toString() != theme) {
        m_view->setConfigValue(QStringLiteral("theme"), theme);
    }
}

void DocumentTab::changeEvent(QEvent *event)
{
    QWidget::changeEvent(event);
    if (m_view && event->type() == QEvent::PaletteChange) {
        applyTheme();
    }
}

KTextEditor::Document *DocumentTab::document() const
{
    return m_document;
}

KTextEditor::View *DocumentTab::view() const
{
    return m_view;
}

bool DocumentTab::isDraft() const
{
    return m_draft;
}

QString DocumentTab::title() const
{
    if (m_draft) {
        const QString first = m_document->line(0).trimmed().left(40);
        return first.isEmpty() ? i18nc("@title:tab a new document", "Untitled") : first;
    }
    return QFileInfo(m_document->url().toLocalFile()).fileName();
}

bool DocumentTab::open(const QUrl &url)
{
    if (!m_document->openUrl(url)) {
        return false;
    }
    m_draft = false;
    setPreviewVisible(m_previewWanted);
    Q_EMIT titleChanged();
    return true;
}

bool DocumentTab::openDraft(const QString &path)
{
    if (!m_document->openUrl(QUrl::fromLocalFile(path))) {
        return false;
    }
    m_draft = true;
    Q_EMIT titleChanged();
    return true;
}

void DocumentTab::ensureDraftFile()
{
    if (!m_document->url().isEmpty()) {
        return;
    }
    const QString path = VersionStore::draftsDir() + QLatin1Char('/') + QUuid::createUuid().toString(QUuid::WithoutBraces) + QStringLiteral(".txt");
    m_document->saveAs(QUrl::fromLocalFile(path));
}

void DocumentTab::scheduleSave()
{
    if (m_document->isModified()) {
        m_saveTimer.start();
    }
    if (m_draft) {
        Q_EMIT titleChanged();
    }
}

void DocumentTab::saveNow()
{
    m_saveTimer.stop();
    if (!m_document->isModified()) {
        return;
    }
    if (m_draft) {
        ensureDraftFile();
        m_document->documentSave();
        return;
    }
    const QString path = m_document->url().toLocalFile();
    QFile previous(path);
    if (previous.open(QIODevice::ReadOnly)) {
        VersionStore::keep(m_document->url(), previous.readAll());
    }
    m_document->documentSave();
}

bool DocumentTab::saveAs(const QUrl &url)
{
    const QString draftPath = m_draft ? m_document->url().toLocalFile() : QString();
    if (!m_document->saveAs(url)) {
        return false;
    }
    if (!draftPath.isEmpty()) {
        QFile::remove(draftPath);
    }
    m_draft = false;
    Q_EMIT titleChanged();
    return true;
}

void DocumentTab::restore(const QString &versionPath)
{
    QFile version(versionPath);
    if (!version.open(QIODevice::ReadOnly)) {
        return;
    }
    m_document->setText(QString::fromUtf8(version.readAll()));
    saveNow();
}

void DocumentTab::discardIfEmptyDraft()
{
    if (isBlankDraft() && !m_document->url().isEmpty()) {
        QFile::remove(m_document->url().toLocalFile());
    }
}

bool DocumentTab::isMarkdown() const
{
    return m_document->highlightingMode() == QLatin1String("Markdown");
}

bool DocumentTab::isCode() const
{
    const QString mode = m_document->highlightingMode();
    return !mode.isEmpty() && mode != QLatin1String("None") && mode != QLatin1String("Markdown");
}

bool DocumentTab::isBlankDraft() const
{
    return m_draft && m_document->text().trimmed().isEmpty();
}

bool DocumentTab::previewVisible() const
{
    return m_preview->isVisible();
}

void DocumentTab::setPreviewVisible(bool visible)
{
    m_previewWanted = visible;
    const bool show = visible && isMarkdown();
    m_preview->setVisible(show);
    if (show) {
        updatePreview();
        const int half = qMax(1, m_splitter->width() / 2);
        m_splitter->setSizes({half, half});
    }
}

void DocumentTab::updatePreview()
{
    const int scroll = m_preview->verticalScrollBar() ? m_preview->verticalScrollBar()->value() : 0;
    m_preview->document()->setBaseUrl(QUrl::fromLocalFile(QFileInfo(m_document->url().toLocalFile()).absolutePath() + QLatin1Char('/')));
    // The text of the preview is the size of the editor's, and the headings
    // are scaled from it (the first about 1.6 times, not more).
    // The size of the editor's text in the window's own font.
    const QFont editorFont = m_view->configValue(QStringLiteral("font")).value<QFont>();
    QFont body = font();
    if (editorFont.pointSizeF() > 0) {
        body.setPointSizeF(editorFont.pointSizeF());
    }
    m_preview->document()->setDefaultFont(body);
    m_preview->setMarkdown(m_document->text());
    static const qreal scales[] = {1.0, 1.6, 1.35, 1.2, 1.1, 1.05, 1.0};
    for (QTextBlock block = m_preview->document()->begin(); block.isValid(); block = block.next()) {
        const int level = block.blockFormat().headingLevel();
        if (level < 1 || level > 6) {
            continue;
        }
        QTextCursor cursor(block);
        cursor.select(QTextCursor::BlockUnderCursor);
        QTextCharFormat format;
        QFont heading = body;
        heading.setPointSizeF(body.pointSizeF() * scales[level]);
        heading.setWeight(QFont::DemiBold);
        format.setFont(heading);
        cursor.mergeCharFormat(format);
    }
    if (m_preview->verticalScrollBar()) {
        m_preview->verticalScrollBar()->setValue(scroll);
    }
}
