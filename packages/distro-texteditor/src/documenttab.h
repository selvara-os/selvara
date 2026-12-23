// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QTimer>
#include <QUrl>
#include <QWidget>

class QLabel;
class QSplitter;
class QTextBrowser;

namespace KTextEditor
{
class Document;
class View;
}

// One open document (ADR-0261): the editor, a Markdown preview beside it
// for Markdown files, and saving like macOS: changes are written a moment
// after typing stops, the previous content becomes a version, untitled
// documents are drafts that come back at the next start.
class DocumentTab : public QWidget
{
    Q_OBJECT

public:
    explicit DocumentTab(QWidget *parent = nullptr);

    bool open(const QUrl &url);
    bool openDraft(const QString &path);
    void saveNow();
    bool saveAs(const QUrl &url);
    void restore(const QString &versionPath);

    KTextEditor::Document *document() const;
    KTextEditor::View *view() const;
    QString title() const;
    bool isDraft() const;
    bool isMarkdown() const;
    // Programming and markup languages, as opposed to plain text and
    // Markdown, which are prose: line numbers are on by default for code
    // only (ADR-0453).
    bool isCode() const;
    // An untitled document with nothing in it but white space.
    bool isBlankDraft() const;
    bool previewVisible() const;
    void setPreviewVisible(bool visible);
    // Removes the draft file of a document with nothing in it.
    void discardIfEmptyDraft();

Q_SIGNALS:
    void titleChanged();
    // The kind of document changed, which decides the line numbers.
    void kindChanged();

protected:
    void changeEvent(QEvent *event) override;

private:
    void applyTheme();
    void scheduleSave();
    void updatePreview();
    void ensureDraftFile();
    void updateStatus();
    void updateCount();

    KTextEditor::Document *m_document = nullptr;
    KTextEditor::View *m_view = nullptr;
    QSplitter *m_splitter = nullptr;
    QTextBrowser *m_preview = nullptr;
    QLabel *m_position = nullptr;
    QLabel *m_overwrite = nullptr;
    QLabel *m_kind = nullptr;
    QLabel *m_count = nullptr;
    QTimer m_countTimer;
    QTimer m_saveTimer;
    QTimer m_previewTimer;
    bool m_draft = true;
    bool m_previewWanted = true;
};
