// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QFutureWatcher>
#include <QImage>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QQuickImageProvider>
#include <QQuickTextDocument>
#include <QStringList>
#include <QUrl>

#include <atomic>
#include <memory>

namespace KSyntaxHighlighting
{
class Repository;
class SyntaxHighlighter;
}
namespace Poppler
{
class Document;
}
class HostFrameDriver;
class QQuickWindow;

/**
 * The file shown by Quick Look and the files it moves through. The list of
 * files is the order of the view in Files (read from standard input), or the
 * folder of the first file in name order. Each change of file is reported
 * (selected()) so that the selection in Files follows.
 */
class QuickLookBackend : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString path READ path NOTIFY changed FINAL)
    Q_PROPERTY(QUrl url READ url NOTIFY changed FINAL)
    Q_PROPERTY(QString name READ name NOTIFY changed FINAL)
    // "image", "pdf", "video", "audio", "text", "folder" or "other".
    Q_PROPERTY(QString kind READ kind NOTIFY changed FINAL)
    Q_PROPERTY(QString typeName READ typeName NOTIFY changed FINAL)
    Q_PROPERTY(QString iconName READ iconName NOTIFY changed FINAL)
    // A video's thumbnail, shown until the player has its first picture.
    Q_PROPERTY(QUrl poster READ poster NOTIFY changed FINAL)
    Q_PROPERTY(QString details READ details NOTIFY detailsChanged FINAL)
    Q_PROPERTY(QString text READ text NOTIFY changed FINAL)
    Q_PROPERTY(bool truncated READ truncated NOTIFY changed FINAL)
    Q_PROPERTY(QString appName READ appName NOTIFY changed FINAL)
    Q_PROPERTY(int pageCount READ pageCount NOTIFY changed FINAL)
    // Width divided by height of what is shown (item 12: the panel takes the
    // content's shape, within the screen's limits).
    Q_PROPERTY(qreal contentAspect READ contentAspect NOTIFY changed FINAL)
    Q_PROPERTY(int position READ position NOTIFY changed FINAL)
    Q_PROPERTY(int count READ count NOTIFY changed FINAL)
    Q_PROPERTY(bool failed READ failed NOTIFY changed FINAL)

public:
    explicit QuickLookBackend(QObject *parent = nullptr);
    ~QuickLookBackend() override;

    // Moves through files (empty: the folder of current) starting at current.
    Q_INVOKABLE void setFiles(const QStringList &files, const QString &current);
    // Lets go of the file shown and of the list: nothing is read after it.
    Q_INVOKABLE void clear();
    // Inside the window of Files: while a look is open, our animation clock
    // is not installed over that program's own (see the source).
    Q_INVOKABLE void holdFrameDriver(bool hold);
    // Quick Look inside the window of another program (a view in a widget
    // window, which presents no frames of its own): the animations of the
    // program step with the frames of that window while this is set, so the
    // panel moves at the refresh rate of the display and not at the 62 steps
    // a second of Qt's own timer. Taken back by holdFrameDriver(false).
    Q_INVOKABLE void paceFrames(QQuickWindow *view);
    // Names the graphics decoders the media library may use, so it does not
    // try each one out when the first player is made (see the source).
    // True for a variable this call set.
    static bool skipDecoderProbe(const char *variable, const char *value);

    QString path() const { return m_path; }
    QUrl url() const { return QUrl::fromLocalFile(m_path); }
    QString name() const { return m_name; }
    QString kind() const { return m_kind; }
    QString typeName() const { return m_typeName; }
    QString iconName() const { return m_iconName; }
    QUrl poster() const { return m_poster; }
    QString details() const { return m_details; }
    QString text() const { return m_text; }
    bool truncated() const { return m_truncated; }
    QString appName() const { return m_appName; }
    int pageCount() const { return m_pageCount; }
    qreal contentAspect() const { return m_aspect; }
    int position() const { return m_index + 1; }
    int count() const { return m_files.size(); }
    bool failed() const { return m_failed; }

    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();
    // The picture before (step -1) or after (step 1) the file shown, when
    // that file is a picture: the panel decodes it ahead, so the arrows
    // show it at once. An empty URL otherwise.
    Q_INVOKABLE QUrl neighbourPicture(int step) const;
    Q_INVOKABLE void openWithDefault();
    // Puts the file on the clipboard, ready to paste into a message or a
    // folder (the Share button of the header).
    Q_INVOKABLE void share();
    Q_INVOKABLE void attachHighlighter(QQuickTextDocument *document, bool dark);
    QImage renderPage(int page, int width);

Q_SIGNALS:
    void changed();
    void detailsChanged();
    void selected(const QString &path);

private:
    void load(int index);
    void loadFolder();
    void loadText(const QString &mimeName);

    QStringList m_files;
    int m_index = -1;
    QString m_path;
    QString m_name;
    QString m_kind;
    QString m_typeName;
    QString m_iconName;
    QUrl m_poster;
    QString m_details;
    QString m_text;
    bool m_truncated = false;
    QString m_appName;
    int m_pageCount = 0;
    qreal m_aspect = 4.0 / 3.0;
    bool m_failed = false;
    QMutex m_pdfMutex;
    std::unique_ptr<Poppler::Document> m_pdf;
    QFutureWatcher<QString> m_folderWatcher;
    quint64 m_generation = 0;
    // Set to stop the folder being measured.
    std::shared_ptr<std::atomic_bool> m_cancelCount;
    bool m_holdsFrameDriver = false;
    QPointer<HostFrameDriver> m_hostDriver;
    bool m_holdsDecoders = false;
    bool m_holdsEncoders = false;
    std::unique_ptr<KSyntaxHighlighting::Repository> m_repository;
    // Owned by the text document it colours, which goes with the panel.
    QPointer<KSyntaxHighlighting::SyntaxHighlighter> m_highlighter;
};

class QuickLookImageProvider : public QQuickImageProvider
{
public:
    explicit QuickLookImageProvider(QuickLookBackend *backend);
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

private:
    QuickLookBackend *m_backend;
};
