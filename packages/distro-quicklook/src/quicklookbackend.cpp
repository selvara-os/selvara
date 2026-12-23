// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "quicklookbackend.h"

#include "hostframedriver.h"

#include <KApplicationTrader>
#include <KFormat>
#include <KLocalizedString>
#include <KSyntaxHighlighting/Definition>
#include <KSyntaxHighlighting/Repository>
#include <KSyntaxHighlighting/SyntaxHighlighter>
#include <KSyntaxHighlighting/Theme>

#include <QCollator>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QDirIterator>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QQuickWindow>
#include <QImageReader>
#include <QClipboard>
#include <QLocale>
#include <QMimeData>
#include <QMimeDatabase>
#include <QPromise>
#include <QStandardPaths>
#include <QTextDocument>
#include <QtConcurrent>
#include <QLoggingCategory>

#include <poppler-qt6.h>


Q_LOGGING_CATEGORY(BACKEND_TIMING, "org.@DISTRO_ID@.quicklook.timing", QtWarningMsg)

namespace
{
// A text file larger than this shows its start only. A text item lays out
// all its text at once on the main thread: 256 KB took the main thread for
// hundreds of milliseconds each time an arrow key moved onto the file.
constexpr qint64 maxTextBytes = 48 * 1024;
// A folder with more entries than this is counted up to here.
constexpr int maxFolderEntries = 200000;

// The graphics decoders a player may use, best first; the one that works is
// found when a video is opened. No encoders: nothing is recorded here.
constexpr char decoderVariable[] = "QT_FFMPEG_DECODING_HW_DEVICE_TYPES";
constexpr char decoderTypes[] = "cuda,vaapi,vdpau,vulkan";
constexpr char encoderVariable[] = "QT_FFMPEG_ENCODING_HW_DEVICE_TYPES";
constexpr char encoderTypes[] = ",";

// The thumbnail the file manager made (freedesktop.org thumbnail standard),
// the largest there is, if it is newer than the file.
QString thumbnailOf(const QFileInfo &file)
{
    const QByteArray uri = QUrl::fromLocalFile(file.absoluteFilePath()).toEncoded();
    const QString name = QString::fromLatin1(QCryptographicHash::hash(uri, QCryptographicHash::Md5).toHex()) + QStringLiteral(".png");
    const QString cache = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + QStringLiteral("/thumbnails/");
    for (const char *size : {"xx-large", "x-large", "large", "normal"}) {
        const QFileInfo thumbnail(cache + QLatin1String(size) + QLatin1Char('/') + name);
        if (thumbnail.exists() && thumbnail.lastModified() >= file.lastModified()) {
            return thumbnail.absoluteFilePath();
        }
    }
    return {};
}

QString folderText(int items, qint64 bytes)
{
    if (items == 0) {
        return i18nc("@info a folder with nothing inside", "Empty folder");
    }
    return i18ncp("@info the number of items in a folder and their total size", "%1 item, %2", "%1 items, %2", items, KFormat().formatByteSize(bytes, 1, KFormat::MetricBinaryDialect));
}

// A large folder takes seconds to measure: the size is reported as it grows,
// with an ellipsis, and once more when it is complete.
void measureFolder(QPromise<QString> &promise, const QString &path, const std::atomic_bool &cancel)
{
    // The items directly inside, and the size of everything below.
    const QDir dir(path);
    const int items = dir.entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System).size();
    qint64 bytes = 0;
    int seen = 0;
    QElapsedTimer sinceReport;
    sinceReport.start();
    QDirIterator it(path, QDir::Files | QDir::Hidden | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
    while (!cancel && seen < maxFolderEntries && it.hasNext()) {
        it.next();
        bytes += it.fileInfo().size();
        ++seen;
        if (items > 0 && sinceReport.elapsed() >= 120) {
            sinceReport.restart();
            promise.addResult(folderText(items, bytes) + QChar(0x2026));
        }
    }
    promise.addResult(folderText(items, bytes));
}

QStringList siblingsOf(const QString &path)
{
    const QFileInfo info(path);
    QStringList names = QDir(info.absolutePath()).entryList(QDir::AllEntries | QDir::NoDotAndDotDot);
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(names.begin(), names.end(), collator);
    QStringList paths;
    for (const QString &name : std::as_const(names)) {
        paths << info.absoluteDir().filePath(name);
    }
    return paths;
}
}

QuickLookBackend::QuickLookBackend(QObject *parent)
    : QObject(parent)
    , m_repository(new KSyntaxHighlighting::Repository)
{
    connect(&m_folderWatcher, &QFutureWatcher<QString>::resultReadyAt, this, [this](int index) {
        if (m_folderWatcher.property("generation").toULongLong() == m_generation) {
            m_details = m_folderWatcher.resultAt(index);
            Q_EMIT detailsChanged();
        }
    });
}

QuickLookBackend::~QuickLookBackend()
{
    clear();
    m_folderWatcher.waitForFinished();
}

void QuickLookBackend::clear()
{
    ++m_generation;
    if (m_cancelCount) {
        *m_cancelCount = true;
    }
    {
        QMutexLocker lock(&m_pdfMutex);
        m_pdf.reset();
    }
    delete m_highlighter.data();
    m_files.clear();
    m_index = -1;
    m_path.clear();
    m_name.clear();
    m_kind.clear();
    m_typeName.clear();
    m_iconName.clear();
    m_poster.clear();
    m_details.clear();
    m_text.clear();
    m_appName.clear();
    m_truncated = false;
    m_failed = false;
    m_pageCount = 0;
    m_aspect = 4.0 / 3.0;
    Q_EMIT changed();
    Q_EMIT detailsChanged();
    holdFrameDriver(false);
}

void QuickLookBackend::paceFrames(QQuickWindow *view)
{
    if (!view || m_hostDriver) {
        return;
    }
    // The window of the program that shows the view: the one that has the
    // keyboard, or else the first visible window that is not a view.
    QWindow *host = QGuiApplication::focusWindow();
    if (!host || qobject_cast<QQuickWindow *>(host)) {
        host = nullptr;
        const auto windows = QGuiApplication::topLevelWindows();
        for (QWindow *window : windows) {
            if (window->isVisible() && !qobject_cast<QQuickWindow *>(window)) {
                host = window;
                break;
            }
        }
    }
    if (!host) {
        return;
    }
    m_hostDriver = new HostFrameDriver(host, this);
    // After the draw that contained the view's picture, not inside it.
    connect(view, &QQuickWindow::afterRendering, m_hostDriver, &HostFrameDriver::viewDrawn, Qt::QueuedConnection);
    m_hostDriver->install();
}

void QuickLookBackend::holdFrameDriver(bool hold)
{
    if (!hold) {
        delete m_hostDriver.data();
    }
    // org.@DISTRO_ID@.design installs an animation driver paced by the
    // frames of on-screen Qt Quick windows when the render loop is not the
    // threaded one. A view inside a widget window presents no such frames:
    // the driver would slow down every animation of the host program. The
    // variable is read when the clock is first needed and is taken back
    // afterwards, so programs started from the host do not inherit it.
    static const char variable[] = "@DISTRO_ID@_NO_FRAME_DRIVER";
    if (hold && !qEnvironmentVariableIsSet(variable)) {
        m_holdsFrameDriver = qputenv(variable, "1");
    } else if (!hold && m_holdsFrameDriver) {
        qunsetenv(variable);
        m_holdsFrameDriver = false;
    }
    // Held and given back the same way.
    if (hold) {
        m_holdsDecoders = skipDecoderProbe(decoderVariable, decoderTypes) || m_holdsDecoders;
        m_holdsEncoders = skipDecoderProbe(encoderVariable, encoderTypes) || m_holdsEncoders;
    } else {
        if (m_holdsDecoders) {
            qunsetenv(decoderVariable);
            m_holdsDecoders = false;
        }
        if (m_holdsEncoders) {
            qunsetenv(encoderVariable);
            m_holdsEncoders = false;
        }
    }
}

bool QuickLookBackend::skipDecoderProbe(const char *variable, const char *value)
{
    // Qt's FFmpeg backend opens every kind of graphics decoder and encoder
    // to see which work when the first player is made, on the main thread:
    // 1.4 s with the NVIDIA driver, which was the delay of the first look.
    // Naming the kinds skips that.
    return !qEnvironmentVariableIsSet(variable) && qputenv(variable, value);
}

void QuickLookBackend::setFiles(const QStringList &files, const QString &current)
{
    m_files = files.isEmpty() ? siblingsOf(current) : files;
    int index = m_files.indexOf(current);
    if (index < 0) {
        m_files.prepend(current);
        index = 0;
    }
    load(index);
}

void QuickLookBackend::next()
{
    if (m_index + 1 < m_files.size()) {
        load(m_index + 1);
    }
}

void QuickLookBackend::previous()
{
    if (m_index > 0) {
        load(m_index - 1);
    }
}

QUrl QuickLookBackend::neighbourPicture(int step) const
{
    const int index = m_index + step;
    if (index < 0 || index >= m_files.size()) {
        return {};
    }
    const QMimeType mime = QMimeDatabase().mimeTypeForFile(m_files.at(index));
    if (!mime.name().startsWith(QLatin1String("image/"))) {
        return {};
    }
    return QUrl::fromLocalFile(m_files.at(index));
}

void QuickLookBackend::load(int index)
{
    QElapsedTimer took;
    took.start();
    m_index = index;
    ++m_generation;
    if (m_cancelCount) {
        *m_cancelCount = true;
    }
    m_path = m_files.at(index);
    m_text.clear();
    m_truncated = false;
    {
        QMutexLocker lock(&m_pdfMutex);
        m_pdf.reset();
    }
    m_pageCount = 0;
    m_aspect = 4.0 / 3.0;
    m_failed = false;
    m_details.clear();
    m_poster.clear();

    const QFileInfo info(m_path);
    const QMimeType mime = QMimeDatabase().mimeTypeForFile(m_path);
    m_name = info.fileName();
    m_typeName = mime.comment();
    m_iconName = mime.iconName();

    const KService::Ptr app = KApplicationTrader::preferredService(mime.name());
    m_appName = app ? app->name() : QString();

    const QString mimeName = mime.name();
    if (info.isDir()) {
        m_kind = QStringLiteral("folder");
        loadFolder();
    } else {
        const QString size = KFormat().formatByteSize(info.size(), 1, KFormat::MetricBinaryDialect);
        m_details = size + QStringLiteral(" · ") + QLocale().toString(info.lastModified(), QLocale::ShortFormat);
        if (mimeName == QLatin1String("application/pdf")) {
            m_kind = QStringLiteral("pdf");
            std::unique_ptr<Poppler::Document> pdf(Poppler::Document::load(m_path));
            if (pdf && !pdf->isLocked()) {
                m_pageCount = pdf->numPages();
                if (m_pageCount > 0 && pdf->page(0)) {
                    const QSizeF pageSize = pdf->page(0)->pageSizeF();
                    if (pageSize.height() > 0) {
                        m_aspect = qBound(0.5, pageSize.width() / pageSize.height(), 2.0);
                    }
                }
                QMutexLocker lock(&m_pdfMutex);
                m_pdf = std::move(pdf);
            } else {
                m_failed = true;
            }
        } else if (mimeName.startsWith(QLatin1String("image/"))) {
            m_kind = QStringLiteral("image");
            QImageReader reader(m_path);
            const QSize imageSize = reader.size();
            if (imageSize.height() > 0) {
                m_aspect = qBound(0.25, qreal(imageSize.width()) / imageSize.height(), 4.0);
            }
        } else if (mimeName.startsWith(QLatin1String("video/"))) {
            m_kind = QStringLiteral("video");
            m_aspect = 16.0 / 9.0;
            const QString thumbnail = thumbnailOf(info);
            if (!thumbnail.isEmpty()) {
                // The panel takes the video's shape at once.
                const QSize size = QImageReader(thumbnail).size();
                if (size.height() > 0) {
                    m_aspect = qBound(0.25, qreal(size.width()) / size.height(), 4.0);
                }
                m_poster = QUrl::fromLocalFile(thumbnail);
            }
        } else if (mimeName.startsWith(QLatin1String("audio/"))) {
            m_kind = QStringLiteral("audio");
        } else if (mime.inherits(QStringLiteral("text/plain")) || mimeName == QLatin1String("application/json") || mimeName == QLatin1String("application/xml")) {
            m_kind = QStringLiteral("text");
            loadText(mimeName);
        } else {
            m_kind = QStringLiteral("other");
        }
    }

    // Files selects what Quick Look shows (over D-Bus, or on standard
    // output when Files started Quick Look as a program).
    Q_EMIT selected(m_path);

    Q_EMIT changed();
    Q_EMIT detailsChanged();
    // The main thread is busy for this long: it must stay well under a frame.
    qCInfo(BACKEND_TIMING) << "load" << m_kind << took.elapsed() << "ms";
}

void QuickLookBackend::share()
{
    auto *data = new QMimeData();
    data->setUrls({QUrl::fromLocalFile(m_path)});
    QGuiApplication::clipboard()->setMimeData(data);
}

void QuickLookBackend::loadFolder()
{
    m_details = i18nc("@info while a folder is being measured", "Counting…");
    const quint64 generation = m_generation;
    m_folderWatcher.setProperty("generation", generation);
    m_cancelCount = std::make_shared<std::atomic_bool>(false);
    m_folderWatcher.setFuture(QtConcurrent::run([path = m_path, cancel = m_cancelCount](QPromise<QString> &promise) {
        measureFolder(promise, path, *cancel);
    }));
}

void QuickLookBackend::loadText(const QString &mimeName)
{
    Q_UNUSED(mimeName)
    QFile file(m_path);
    if (!file.open(QIODevice::ReadOnly)) {
        m_failed = true;
        return;
    }
    const QByteArray data = file.read(maxTextBytes);
    m_truncated = !file.atEnd();
    m_text = QString::fromUtf8(data);
}

void QuickLookBackend::openWithDefault()
{
    holdFrameDriver(false);
    QDesktopServices::openUrl(url());
}

void QuickLookBackend::attachHighlighter(QQuickTextDocument *document, bool dark)
{
    if (!document || !document->textDocument()) {
        return;
    }
    if (!m_highlighter || m_highlighter->document() != document->textDocument()) {
        delete m_highlighter.data();
        m_highlighter = new KSyntaxHighlighting::SyntaxHighlighter(document->textDocument());
    }
    m_highlighter->setTheme(m_repository->defaultTheme(dark ? KSyntaxHighlighting::Repository::DarkTheme : KSyntaxHighlighting::Repository::LightTheme));
    m_highlighter->setDefinition(m_repository->definitionForFileName(m_path));
}

QImage QuickLookBackend::renderPage(int page, int width)
{
    QMutexLocker lock(&m_pdfMutex);
    if (!m_pdf || page < 0 || page >= m_pdf->numPages()) {
        return {};
    }
    std::unique_ptr<Poppler::Page> p(m_pdf->page(page));
    if (!p) {
        return {};
    }
    const QSizeF size = p->pageSizeF();
    const qreal dpi = 72.0 * width / qMax<qreal>(1, size.width());
    return p->renderToImage(dpi, dpi);
}

QuickLookImageProvider::QuickLookImageProvider(QuickLookBackend *backend)
    : QQuickImageProvider(QQuickImageProvider::Image)
    , m_backend(backend)
{
}

QImage QuickLookImageProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    // "<page>" with a trailing "/<nonce>" that tells files apart.
    const int page = id.section(QLatin1Char('/'), 0, 0).toInt();
    const QImage image = m_backend->renderPage(page, requestedSize.width() > 0 ? requestedSize.width() : 900);
    if (size) {
        *size = image.size();
    }
    return image;
}
