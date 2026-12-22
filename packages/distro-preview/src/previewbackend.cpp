// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "previewbackend.h"

#include <KLocalizedString>

#include <poppler-annotation.h>
#include <poppler-qt6.h>

#include <QCollator>
#include <QDir>
#include <QFileInfo>
#include <QImageReader>
#include <QImageWriter>
#include <QPageSize>
#include <QPainter>
#include <QPdfWriter>
#include <QProcess>
#include <QSaveFile>
#include <QTemporaryDir>
#include <QTransform>

#include <algorithm>

namespace
{
Poppler::Page::Rotation popplerRotation(int degrees)
{
    switch ((degrees % 360 + 360) % 360) {
    case 90:
        return Poppler::Page::Rotate90;
    case 180:
        return Poppler::Page::Rotate180;
    case 270:
        return Poppler::Page::Rotate270;
    default:
        return Poppler::Page::Rotate0;
    }
}

// From the page as shown (rotated clockwise by `degrees`) back to the page
// as stored, in normalized coordinates with the origin top left.
QPointF unrotate(const QPointF &p, int degrees)
{
    switch ((degrees % 360 + 360) % 360) {
    case 90:
        return {p.y(), 1.0 - p.x()};
    case 180:
        return {1.0 - p.x(), 1.0 - p.y()};
    case 270:
        return {1.0 - p.y(), p.x()};
    default:
        return p;
    }
}

QRectF unrotate(const QRectF &r, int degrees)
{
    return QRectF(unrotate(r.topLeft(), degrees), unrotate(r.bottomRight(), degrees)).normalized();
}

bool isPdf(const QString &path)
{
    return path.endsWith(QLatin1String(".pdf"), Qt::CaseInsensitive);
}
}

PreviewBackend::PreviewBackend(QObject *parent)
    : QObject(parent)
{
}

PreviewBackend::~PreviewBackend() = default;

QString PreviewBackend::kind() const
{
    return m_kind;
}

QString PreviewBackend::filePath() const
{
    return m_path;
}

QString PreviewBackend::fileName() const
{
    return QFileInfo(m_path).fileName();
}

int PreviewBackend::revision() const
{
    return m_revision;
}

int PreviewBackend::pageCount() const
{
    return m_kind == QLatin1String("pdf") ? int(m_pages.size()) : (m_image.isNull() ? 0 : 1);
}

QVariantList PreviewBackend::pageSizes() const
{
    QVariantList sizes;
    for (const PageRef &ref : m_pages) {
        Poppler::Document *doc = documentFor(ref.file);
        std::unique_ptr<Poppler::Page> page = doc ? doc->page(ref.index) : nullptr;
        QSizeF size = page ? page->pageSizeF() : QSizeF(595, 842);
        if (ref.rotation % 180 != 0) {
            size.transpose();
        }
        sizes.append(size);
    }
    return sizes;
}

QSize PreviewBackend::imageSize() const
{
    return m_image.size();
}

bool PreviewBackend::modified() const
{
    return m_modified;
}

int PreviewBackend::folderIndex() const
{
    return m_folderIndex;
}

int PreviewBackend::folderCount() const
{
    return int(m_folder.size());
}

QString PreviewBackend::error() const
{
    return m_error;
}

QStringList PreviewBackend::exportFormats() const
{
    if (m_kind == QLatin1String("pdf")) {
        return {QStringLiteral("pdf")};
    }
    QStringList formats;
    const QList<QByteArray> writable = QImageWriter::supportedImageFormats();
    for (const char *format : {"png", "jpg", "webp", "tiff", "bmp"}) {
        if (writable.contains(QByteArray(format))) {
            formats.append(QString::fromLatin1(format));
        }
    }
    formats.append(QStringLiteral("pdf"));
    return formats;
}

void PreviewBackend::setError(const QString &error)
{
    m_error = error;
    Q_EMIT errorChanged();
}

void PreviewBackend::touch(bool modified)
{
    m_modified = m_modified || modified;
    ++m_revision;
    Q_EMIT changed();
}

Poppler::Document *PreviewBackend::documentFor(const QString &file) const
{
    if (file == m_path) {
        return m_pdf.get();
    }
    for (const auto &[path, doc] : m_inserted) {
        if (path == file) {
            return doc.get();
        }
    }
    return nullptr;
}

QImage PreviewBackend::currentImage() const
{
    return m_image;
}

QImage PreviewBackend::renderPage(int page, int width) const
{
    if (page < 0 || page >= m_pages.size() || width <= 0) {
        return {};
    }
    // Pages are drawn on the image loader's threads; Poppler documents are
    // not safe to draw from two threads at once.
    QMutexLocker lock(&m_renderLock);
    const PageRef &ref = m_pages.at(page);
    Poppler::Document *doc = documentFor(ref.file);
    std::unique_ptr<Poppler::Page> p = doc ? doc->page(ref.index) : nullptr;
    if (!p) {
        return {};
    }
    const QSizeF size = p->pageSizeF();
    const double shownWidth = ref.rotation % 180 == 0 ? size.width() : size.height();
    const double dpi = 72.0 * width / shownWidth;
    return p->renderToImage(dpi, dpi, -1, -1, -1, -1, popplerRotation(ref.rotation));
}

void PreviewBackend::scanFolder()
{
    m_folder.clear();
    QStringList filters{QStringLiteral("*.pdf"), QStringLiteral("*.PDF")};
    const QList<QByteArray> readable = QImageReader::supportedImageFormats();
    for (const QByteArray &format : readable) {
        filters.append(QStringLiteral("*.") + QString::fromLatin1(format));
        filters.append(QStringLiteral("*.") + QString::fromLatin1(format).toUpper());
    }
    const QFileInfo info(m_path);
    QStringList names = info.dir().entryList(filters, QDir::Files | QDir::Readable);
    QCollator collator;
    collator.setNumericMode(true);
    std::sort(names.begin(), names.end(), collator);
    for (const QString &name : std::as_const(names)) {
        m_folder.append(info.dir().filePath(name));
    }
    m_folderIndex = int(m_folder.indexOf(info.absoluteFilePath()));
}

void PreviewBackend::loadPdf(const QString &path)
{
    m_pdf = Poppler::Document::load(path);
    m_pages.clear();
    m_inserted.clear();
    if (!m_pdf || m_pdf->isLocked()) {
        m_pdf.reset();
        setError(i18nc("@info", "This PDF could not be opened. It may be damaged or protected by a password."));
        return;
    }
    m_pdf->setRenderHint(Poppler::Document::Antialiasing);
    m_pdf->setRenderHint(Poppler::Document::TextAntialiasing);
    for (int i = 0; i < m_pdf->numPages(); ++i) {
        m_pages.append({path, i, 0});
    }
}

bool PreviewBackend::open(const QUrl &url)
{
    const QString path = url.isLocalFile() ? url.toLocalFile() : url.toString();
    if (!QFileInfo::exists(path)) {
        setError(i18nc("@info", "This file no longer exists."));
        return false;
    }
    if (m_modified) {
        save();
    }
    setError(QString());
    m_path = QFileInfo(path).absoluteFilePath();
    m_modified = false;
    m_image = QImage();
    m_pdf.reset();
    m_pages.clear();
    m_inserted.clear();
    if (isPdf(m_path)) {
        m_kind = QStringLiteral("pdf");
        loadPdf(m_path);
    } else {
        m_kind = QStringLiteral("image");
        QImageReader reader(m_path);
        reader.setAutoTransform(true);
        m_imageFormat = reader.format();
        m_image = reader.read();
        if (m_image.isNull()) {
            setError(i18nc("@info", "This image could not be opened. It may be damaged or in a format that is not supported."));
        }
    }
    scanFolder();
    touch(false);
    return m_error.isEmpty();
}

void PreviewBackend::next()
{
    if (m_folderIndex >= 0 && m_folderIndex + 1 < m_folder.size()) {
        open(QUrl::fromLocalFile(m_folder.at(m_folderIndex + 1)));
    }
}

void PreviewBackend::previous()
{
    if (m_folderIndex > 0) {
        open(QUrl::fromLocalFile(m_folder.at(m_folderIndex - 1)));
    }
}

void PreviewBackend::rotate(bool clockwise)
{
    if (m_kind != QLatin1String("image") || m_image.isNull()) {
        return;
    }
    m_image = m_image.transformed(QTransform().rotate(clockwise ? 90 : -90), Qt::SmoothTransformation);
    touch();
}

void PreviewBackend::crop(const QRectF &normalized)
{
    if (m_image.isNull()) {
        return;
    }
    const QRect area = QRectF(normalized.x() * m_image.width(), normalized.y() * m_image.height(),
                              normalized.width() * m_image.width(), normalized.height() * m_image.height())
                           .toAlignedRect()
                           .intersected(m_image.rect());
    if (area.width() < 2 || area.height() < 2) {
        return;
    }
    m_image = m_image.copy(area);
    touch();
}

void PreviewBackend::resize(int width, int height)
{
    if (m_image.isNull() || width < 1 || height < 1) {
        return;
    }
    m_image = m_image.scaled(width, height, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    touch();
}

bool PreviewBackend::save()
{
    if (!m_modified) {
        return true;
    }
    if (m_kind == QLatin1String("pdf")) {
        return savePdf();
    }
    QSaveFile file(m_path);
    if (!file.open(QIODevice::WriteOnly)) {
        setError(i18nc("@info", "The changes could not be saved: this folder cannot be written to."));
        return false;
    }
    QImageWriter writer(&file, m_imageFormat.isEmpty() ? QByteArray("png") : m_imageFormat);
    writer.setQuality(92);
    if (!writer.write(m_image) || !file.commit()) {
        setError(i18nc("@info", "The changes could not be saved."));
        return false;
    }
    m_modified = false;
    Q_EMIT changed();
    return true;
}

bool PreviewBackend::exportAs(const QUrl &url, const QString &format)
{
    const QString path = url.toLocalFile();
    if (m_kind == QLatin1String("pdf")) {
        return savePdfTo(path);
    }
    if (format == QLatin1String("pdf")) {
        // One page the size of the image, at 150 dots per inch.
        QPdfWriter writer(path);
        writer.setResolution(150);
        writer.setPageSize(QPageSize(QSizeF(m_image.width() / 150.0, m_image.height() / 150.0), QPageSize::Inch));
        writer.setPageMargins(QMarginsF(0, 0, 0, 0));
        QPainter painter;
        if (!painter.begin(&writer)) {
            setError(i18nc("@info", "The image could not be exported in this format."));
            return false;
        }
        painter.drawImage(QRect(0, 0, writer.width(), writer.height()), m_image);
        painter.end();
        return true;
    }
    QImageWriter writer(path, format.toLatin1());
    writer.setQuality(92);
    if (!writer.write(m_image)) {
        setError(i18nc("@info", "The image could not be exported in this format."));
        return false;
    }
    return true;
}

void PreviewBackend::addHighlight(int page, const QRectF &normalized)
{
    if (page < 0 || page >= m_pages.size()) {
        return;
    }
    const PageRef &ref = m_pages.at(page);
    std::unique_ptr<Poppler::Page> p = documentFor(ref.file)->page(ref.index);
    const QRectF r = unrotate(normalized, ref.rotation);
    Poppler::HighlightAnnotation annotation;
    Poppler::HighlightAnnotation::Quad quad;
    quad.points[0] = r.topLeft();
    quad.points[1] = r.topRight();
    quad.points[2] = r.bottomRight();
    quad.points[3] = r.bottomLeft();
    quad.capStart = false;
    quad.capEnd = false;
    quad.feather = 0.1;
    annotation.setHighlightQuads({quad});
    annotation.setBoundary(r);
    Poppler::Annotation::Style style;
    style.setColor(QColor(255, 214, 10));
    style.setOpacity(0.45);
    annotation.setStyle(style);
    p->addAnnotation(&annotation);
    touch();
}

void PreviewBackend::addText(int page, const QPointF &normalized, const QString &text)
{
    if (page < 0 || page >= m_pages.size() || text.trimmed().isEmpty()) {
        return;
    }
    const PageRef &ref = m_pages.at(page);
    std::unique_ptr<Poppler::Page> p = documentFor(ref.file)->page(ref.index);
    const int lines = int(text.count(QLatin1Char('\n'))) + 1;
    const QRectF shown(normalized, QSizeF(0.36, 0.022 * lines + 0.01));
    Poppler::TextAnnotation annotation(Poppler::TextAnnotation::InPlace);
    annotation.setBoundary(unrotate(shown, ref.rotation));
    annotation.setContents(text);
    QFont font(QStringLiteral("Inter"));
    font.setPointSize(11);
    annotation.setTextFont(font);
    annotation.setTextColor(Qt::black);
    Poppler::Annotation::Style style;
    style.setColor(Qt::transparent);
    annotation.setStyle(style);
    p->addAnnotation(&annotation);
    touch();
}

void PreviewBackend::addSignature(int page, const QRectF &normalized, const QVariantList &strokes)
{
    if (page < 0 || page >= m_pages.size() || strokes.isEmpty()) {
        return;
    }
    const PageRef &ref = m_pages.at(page);
    std::unique_ptr<Poppler::Page> p = documentFor(ref.file)->page(ref.index);
    QList<QVector<QPointF>> paths;
    for (const QVariant &stroke : strokes) {
        QVector<QPointF> path;
        const QVariantList points = stroke.toList();
        for (const QVariant &point : points) {
            const QPointF inBox = point.toPointF();
            const QPointF shown(normalized.x() + inBox.x() * normalized.width(), normalized.y() + inBox.y() * normalized.height());
            path.append(unrotate(shown, ref.rotation));
        }
        if (path.size() > 1) {
            paths.append(path);
        }
    }
    Poppler::InkAnnotation annotation;
    annotation.setInkPaths(paths);
    annotation.setBoundary(unrotate(normalized, ref.rotation));
    Poppler::Annotation::Style style;
    style.setColor(QColor(20, 40, 110));
    style.setWidth(1.6);
    annotation.setStyle(style);
    p->addAnnotation(&annotation);
    touch();
}

void PreviewBackend::movePage(int from, int to)
{
    if (from < 0 || from >= m_pages.size() || to < 0 || to >= m_pages.size() || from == to) {
        return;
    }
    m_pages.move(from, to);
    touch();
}

void PreviewBackend::removePage(int page)
{
    if (page < 0 || page >= m_pages.size() || m_pages.size() == 1) {
        return;
    }
    m_pages.removeAt(page);
    touch();
}

void PreviewBackend::rotatePage(int page)
{
    if (page < 0 || page >= m_pages.size()) {
        return;
    }
    m_pages[page].rotation = (m_pages[page].rotation + 90) % 360;
    touch();
}

bool PreviewBackend::insertPdf(const QUrl &url)
{
    const QString path = QFileInfo(url.toLocalFile()).absoluteFilePath();
    std::unique_ptr<Poppler::Document> doc = Poppler::Document::load(path);
    if (!doc || doc->isLocked()) {
        setError(i18nc("@info", "This PDF could not be added. It may be damaged or protected by a password."));
        return false;
    }
    const int pages = doc->numPages();
    if (path != m_path) {
        doc->setRenderHint(Poppler::Document::Antialiasing);
        doc->setRenderHint(Poppler::Document::TextAntialiasing);
        m_inserted.emplace_back(path, std::move(doc));
    }
    for (int i = 0; i < pages; ++i) {
        m_pages.append({path, i, 0});
    }
    touch();
    return true;
}

// Annotations are written by Poppler into a copy of each source PDF; qpdf
// then puts the pages together in the order and rotation shown. The target
// is replaced only when everything succeeded.
bool PreviewBackend::savePdfTo(const QString &target)
{
    QTemporaryDir work;
    if (!work.isValid() || m_pages.isEmpty()) {
        setError(i18nc("@info", "The changes could not be saved."));
        return false;
    }
    QHash<QString, QString> annotated;
    auto write = [&](const QString &source, Poppler::Document *doc) {
        const QString out = work.filePath(QStringLiteral("source-%1.pdf").arg(annotated.size()));
        std::unique_ptr<Poppler::PDFConverter> converter = doc->pdfConverter();
        converter->setOutputFileName(out);
        converter->setPDFOptions(Poppler::PDFConverter::WithChanges);
        if (!converter->convert()) {
            return false;
        }
        annotated.insert(source, out);
        return true;
    };
    bool ok = !m_pdf || write(m_path, m_pdf.get());
    for (auto &[path, doc] : m_inserted) {
        ok = ok && write(path, doc.get());
    }
    if (!ok) {
        setError(i18nc("@info", "The changes could not be saved."));
        return false;
    }

    QStringList arguments{QStringLiteral("--warning-exit-0")};
    QMap<int, QStringList> rotated;
    for (int i = 0; i < m_pages.size(); ++i) {
        if (m_pages.at(i).rotation != 0) {
            rotated[m_pages.at(i).rotation].append(QString::number(i + 1));
        }
    }
    for (auto it = rotated.cbegin(); it != rotated.cend(); ++it) {
        arguments.append(QStringLiteral("--rotate=+%1:%2").arg(it.key()).arg(it.value().join(QLatin1Char(','))));
    }
    arguments << QStringLiteral("--empty") << QStringLiteral("--pages");
    for (const PageRef &ref : std::as_const(m_pages)) {
        arguments << annotated.value(ref.file) << QString::number(ref.index + 1);
    }
    const QString composed = work.filePath(QStringLiteral("composed.pdf"));
    arguments << QStringLiteral("--") << composed;
    QProcess qpdf;
    qpdf.start(QStringLiteral("qpdf"), arguments);
    if (!qpdf.waitForFinished(120000) || qpdf.exitStatus() != QProcess::NormalExit || qpdf.exitCode() != 0) {
        setError(i18nc("@info", "The pages could not be put together. The file was not changed."));
        return false;
    }
    QFile result(composed);
    QSaveFile out(target);
    if (!result.open(QIODevice::ReadOnly) || !out.open(QIODevice::WriteOnly)) {
        setError(i18nc("@info", "The changes could not be saved: this folder cannot be written to."));
        return false;
    }
    out.write(result.readAll());
    if (!out.commit()) {
        setError(i18nc("@info", "The changes could not be saved."));
        return false;
    }
    return true;
}

bool PreviewBackend::savePdf()
{
    if (!savePdfTo(m_path)) {
        return false;
    }
    loadPdf(m_path);
    m_modified = false;
    touch(false);
    return true;
}
