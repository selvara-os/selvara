// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QImage>
#include <QMutex>
#include <QObject>
#include <QStringList>
#include <QUrl>
#include <QVariantList>

#include <memory>

namespace Poppler
{
class Document;
}

// The document shown by @DISTRO_BRAND@ Preview (ADR-0262): an image or a PDF,
// with the other images and PDFs of its folder one key away. Images can be
// rotated, cropped, resized and exported to other formats; PDFs can be
// annotated (highlight, text, signature) and their pages reordered,
// removed or merged with another PDF.
class PreviewBackend : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString kind READ kind NOTIFY changed)
    Q_PROPERTY(QString filePath READ filePath NOTIFY changed)
    Q_PROPERTY(QString fileName READ fileName NOTIFY changed)
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    Q_PROPERTY(int pageCount READ pageCount NOTIFY changed)
    Q_PROPERTY(QVariantList pageSizes READ pageSizes NOTIFY changed)
    Q_PROPERTY(QSize imageSize READ imageSize NOTIFY changed)
    Q_PROPERTY(bool modified READ modified NOTIFY changed)
    Q_PROPERTY(int folderIndex READ folderIndex NOTIFY changed)
    Q_PROPERTY(int folderCount READ folderCount NOTIFY changed)
    Q_PROPERTY(QStringList exportFormats READ exportFormats NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)

public:
    explicit PreviewBackend(QObject *parent = nullptr);
    ~PreviewBackend() override;

    QString kind() const;
    QString filePath() const;
    QString fileName() const;
    int revision() const;
    int pageCount() const;
    QVariantList pageSizes() const;
    QSize imageSize() const;
    bool modified() const;
    int folderIndex() const;
    int folderCount() const;
    QStringList exportFormats() const;
    QString error() const;

    // For the image provider.
    QImage renderPage(int page, int width) const;
    QImage currentImage() const;

    Q_INVOKABLE bool open(const QUrl &url);
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();

    // Images.
    Q_INVOKABLE void rotate(bool clockwise);
    Q_INVOKABLE void crop(const QRectF &normalized);
    Q_INVOKABLE void resize(int width, int height);
    Q_INVOKABLE bool save();
    Q_INVOKABLE bool exportAs(const QUrl &url, const QString &format);

    // PDFs.
    Q_INVOKABLE void addHighlight(int page, const QRectF &normalized);
    Q_INVOKABLE void addText(int page, const QPointF &normalized, const QString &text);
    Q_INVOKABLE void addSignature(int page, const QRectF &normalized, const QVariantList &strokes);
    Q_INVOKABLE void movePage(int from, int to);
    Q_INVOKABLE void removePage(int page);
    Q_INVOKABLE bool insertPdf(const QUrl &url);
    Q_INVOKABLE void rotatePage(int page);

Q_SIGNALS:
    void changed();
    void errorChanged();

private:
    struct PageRef {
        QString file;
        int index;
        int rotation;
    };
    void scanFolder();
    void loadPdf(const QString &path);
    bool savePdf();
    bool savePdfTo(const QString &target);
    void setError(const QString &error);
    void touch(bool modified = true);
    Poppler::Document *documentFor(const QString &file) const;

    mutable QMutex m_renderLock;
    QString m_kind;
    QString m_path;
    QStringList m_folder;
    int m_folderIndex = -1;
    int m_revision = 0;
    bool m_modified = false;
    QString m_error;

    QImage m_image;
    QByteArray m_imageFormat;

    std::unique_ptr<Poppler::Document> m_pdf;
    QList<PageRef> m_pages;
    std::vector<std::pair<QString, std::unique_ptr<Poppler::Document>>> m_inserted;
};
