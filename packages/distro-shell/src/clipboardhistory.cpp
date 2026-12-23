/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "clipboardhistory.h"

#include "clipboardowner.h"

#include <KConfigGroup>
#include <KFileItem>
#include <KIO/PreviewJob>
#include <KLocalizedString>
#include <KSharedConfig>
#include <KSystemClipboard>

#include <QDBusConnection>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QMimeData>
#include <QMimeDatabase>
#include <QPixmap>
#include <QSqlError>
#include <QSqlQuery>
#include <QStandardPaths>
#include <QThreadPool>
#include <QTimer>
#include <QUrl>

using namespace Qt::StringLiterals;
using ClipboardContent::Kind;

namespace
{
const QString connectionName = u"clipboard-history"_s;
// Present in what this process offers, so that it does not store its own offer again.
const QString ownFormat = u"application/x-@DISTRO_ID@-clipboard-owner"_s;
// A picture file above this size gets its thumbnail from the thumbnailer, not from us.
constexpr qint64 maxDirectThumbnailBytes = 48 * 1024 * 1024;

QString localPath(const QString &uri)
{
    return QUrl(uri).toLocalFile();
}

bool hasColumn(QSqlDatabase &db, const QString &name)
{
    QSqlQuery query(u"PRAGMA table_info(items)"_s, db);
    while (query.next()) {
        if (query.value(1).toString() == name) {
            return true;
        }
    }
    return false;
}
}

ClipboardHistory::ClipboardHistory(QObject *parent)
    : QAbstractListModel(parent)
{
    readSettings();

    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@-shell"_s;
    QDir().mkpath(dir);
    QFile::setPermissions(dir, QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
    const QString path = dir + u"/clipboard.sqlite"_s;
    if (!QFile::exists(path)) {
        // Create the file with owner-only permissions before SQLite opens it.
        QFile file(path);
        if (file.open(QIODevice::WriteOnly)) {
            file.close();
        }
    }
    QFile::setPermissions(path, QFileDevice::ReadOwner | QFileDevice::WriteOwner);

    m_db = QSqlDatabase::addDatabase(u"QSQLITE"_s, connectionName);
    m_db.setDatabaseName(path);
    if (!m_db.open()) {
        qWarning() << "Clipboard history unavailable:" << m_db.lastError().text();
        return;
    }
    // Deleted content is overwritten with zeros at once, not only at VACUUM.
    QSqlQuery(m_db).exec(u"PRAGMA secure_delete = ON"_s);
    // The file stays consistent after a crash; a power cut may lose the last
    // copy, not worth a wait for an old hard disk at every Ctrl+C.
    QSqlQuery(m_db).exec(u"PRAGMA synchronous = NORMAL"_s);
    QSqlQuery(m_db).exec(u"CREATE TABLE IF NOT EXISTS items (id INTEGER PRIMARY KEY, text TEXT NOT NULL UNIQUE, used INTEGER NOT NULL, pinned INTEGER NOT NULL DEFAULT 0)"_s);
    // Older databases only had text.
    if (!hasColumn(m_db, u"kind"_s)) {
        QSqlQuery(m_db).exec(u"ALTER TABLE items ADD COLUMN kind INTEGER NOT NULL DEFAULT 0"_s);
        QSqlQuery(m_db).exec(u"ALTER TABLE items ADD COLUMN data BLOB"_s);
        QSqlQuery(m_db).exec(u"ALTER TABLE items ADD COLUMN thumb BLOB"_s);
        QSqlQuery(m_db).exec(u"ALTER TABLE items ADD COLUMN width INTEGER NOT NULL DEFAULT 0"_s);
        QSqlQuery(m_db).exec(u"ALTER TABLE items ADD COLUMN height INTEGER NOT NULL DEFAULT 0"_s);
    }
    prune();
    load();

    m_watcher = KConfigWatcher::create(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s));
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"Clipboard"_s) {
            readSettings();
            prune();
            load();
        }
    });
    QDBusConnection::sessionBus().registerObject(u"/Clipboard"_s, this, QDBusConnection::ExportScriptableInvokables);

    connect(KSystemClipboard::instance(), &KSystemClipboard::changed, this, [this](QClipboard::Mode mode) {
        if (mode == QClipboard::Clipboard) {
            onClipboardChanged();
        }
    });
}

void ClipboardHistory::readSettings()
{
    const KConfigGroup settings(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"Clipboard"_s);
    m_enabled = settings.readEntry("Enabled", true);
    m_maxItems = qMax(1, settings.readEntry("MaxItems", 200));
    m_maxAgeDays = qMax(1, settings.readEntry("MaxAgeDays", 30));
    m_excludedApps = settings.readEntry("ExcludedApps", QStringList());
}

ClipboardHistory::~ClipboardHistory()
{
    m_db.close();
}

void ClipboardHistory::onClipboardChanged()
{
    const QMimeData *mime = KSystemClipboard::instance()->mimeData(QClipboard::Clipboard);
    if (mime && mime->hasFormat(ownFormat)) {
        return;
    }
    // The owner of the selection went away: offer the latest stored copy
    // ourselves, so that it can still be pasted. The offer is made after
    // the compositor has settled the change.
    if (!mime || mime->formats().isEmpty()) {
        if (m_enabled && m_currentId != 0) {
            const qint64 id = m_currentId;
            QTimer::singleShot(100, this, [this, id] {
                if (m_currentId == id) {
                    offer(id);
                }
            });
        }
        return;
    }
    // Whatever is stored from here on, an older entry is not what is on the
    // clipboard now.
    m_currentId = 0;
    if (!m_enabled || ClipboardContent::isSecret(mime)) {
        return;
    }
    if (!m_activeApp.isEmpty() && m_excludedApps.contains(m_activeApp)) {
        return;
    }
    if (const auto content = ClipboardContent::classify(mime)) {
        add(*content);
    }
}

void ClipboardHistory::add(const ClipboardContent::Content &content)
{
    if (!m_db.isOpen()) {
        return;
    }
    // One write to the disk for the new entry and what it pushes out.
    m_db.transaction();
    QSqlQuery query(m_db);
    query.prepare(u"INSERT INTO items (text, used, kind, data, width, height) VALUES (?, ?, ?, ?, ?, ?) "
                  "ON CONFLICT(text) DO UPDATE SET used = excluded.used"_s);
    query.addBindValue(content.key);
    query.addBindValue(QDateTime::currentSecsSinceEpoch());
    query.addBindValue(int(content.kind));
    query.addBindValue(content.kind == Kind::Image ? QVariant(content.image) : QVariant(QMetaType(QMetaType::QByteArray)));
    query.addBindValue(content.imageSize.width());
    query.addBindValue(content.imageSize.height());
    query.exec();

    QSqlQuery idQuery(m_db);
    idQuery.prepare(u"SELECT id, thumb IS NULL FROM items WHERE text = ?"_s);
    idQuery.addBindValue(content.key);
    qint64 id = 0;
    bool needsThumbnail = false;
    if (idQuery.exec() && idQuery.next()) {
        id = idQuery.value(0).toLongLong();
        needsThumbnail = idQuery.value(1).toBool();
    }
    m_currentId = id;
    query.finish();
    idQuery.finish();
    prune();
    m_db.commit();
    load();

    if (id == 0 || !needsThumbnail) {
        return;
    }
    if (content.kind == Kind::Image) {
        const QByteArray png = content.image;
        QPointer<ClipboardHistory> self(this);
        QThreadPool::globalInstance()->start([self, png, id] {
            const QByteArray thumbnail = ClipboardContent::thumbnailPng(QImage::fromData(png, "PNG"));
            if (self && !thumbnail.isEmpty()) {
                QMetaObject::invokeMethod(self.data(), [self, id, thumbnail] {
                    if (self) {
                        self->setThumbnail(id, thumbnail);
                    }
                }, Qt::QueuedConnection);
            }
        });
    } else if (content.kind == Kind::Files) {
        const QStringList uris = ClipboardContent::fileUris(content.key);
        if (!uris.isEmpty()) {
            requestPreview(id, uris.first());
        }
    }
}

void ClipboardHistory::requestPreview(qint64 id, const QString &uri)
{
    const QString path = localPath(uri);
    const QFileInfo info(path);
    const QString mimeName = QMimeDatabase().mimeTypeForFile(path, QMimeDatabase::MatchExtension).name();
    if (mimeName.startsWith(u"image/") && info.size() < maxDirectThumbnailBytes) {
        QPointer<ClipboardHistory> self(this);
        QThreadPool::globalInstance()->start([self, path, id] {
            QImageReader reader(path);
            reader.setAutoTransform(true);
            const QSize size = reader.size();
            if (size.isValid()) {
                reader.setScaledSize(size.scaled(ClipboardContent::thumbnailSide, ClipboardContent::thumbnailSide, Qt::KeepAspectRatio));
            }
            const QByteArray thumbnail = ClipboardContent::thumbnailPng(reader.read());
            if (self && !thumbnail.isEmpty()) {
                QMetaObject::invokeMethod(self.data(), [self, id, thumbnail] {
                    if (self) {
                        self->setThumbnail(id, thumbnail);
                    }
                }, Qt::QueuedConnection);
            }
        });
        return;
    }
    // Videos, documents and the rest: the thumbnailer plugins the file
    // manager uses. Asynchronous, and local files only.
    if (!info.isFile()) {
        return;
    }
    const KFileItem fileItem(QUrl::fromLocalFile(path), mimeName);
    auto job = KIO::filePreview(KFileItemList{fileItem}, QSize(ClipboardContent::thumbnailSide, ClipboardContent::thumbnailSide));
    connect(job, &KIO::PreviewJob::gotPreview, this, [this, id](const KFileItem &, const QPixmap &pixmap) {
        setThumbnail(id, ClipboardContent::thumbnailPng(pixmap.toImage()));
    });
}

void ClipboardHistory::setThumbnail(qint64 id, const QByteArray &png)
{
    if (!m_db.isOpen() || png.isEmpty()) {
        return;
    }
    QSqlQuery query(m_db);
    query.prepare(u"UPDATE items SET thumb = ? WHERE id = ?"_s);
    query.addBindValue(png);
    query.addBindValue(id);
    query.exec();
    for (int row = 0; row < m_visible.size(); ++row) {
        Item &item = m_items[m_visible.at(row)];
        if (item.id == id) {
            item.thumbnailUrl = u"data:image/png;base64,"_s + QString::fromLatin1(png.toBase64());
            Q_EMIT dataChanged(index(row, 0), index(row, 0), {ThumbnailRole});
            break;
        }
    }
}

void ClipboardHistory::prune()
{
    QSqlQuery query(m_db);
    query.prepare(u"DELETE FROM items WHERE pinned = 0 AND used < ?"_s);
    query.addBindValue(QDateTime::currentDateTime().addDays(-m_maxAgeDays).toSecsSinceEpoch());
    query.exec();
    query.prepare(u"DELETE FROM items WHERE pinned = 0 AND id NOT IN (SELECT id FROM items WHERE pinned = 0 ORDER BY used DESC LIMIT ?)"_s);
    query.addBindValue(m_maxItems);
    query.exec();

    // Pictures that are not pinned: the newest ones up to the total cap.
    QSqlQuery pictures(u"SELECT id, length(data) FROM items WHERE kind = 1 AND pinned = 0 ORDER BY used DESC"_s, m_db);
    qint64 total = 0;
    QList<qint64> excess;
    while (pictures.next()) {
        total += pictures.value(1).toLongLong();
        if (total > ClipboardContent::maxTotalImageBytes) {
            excess.append(pictures.value(0).toLongLong());
        }
    }
    for (const qint64 id : std::as_const(excess)) {
        query.prepare(u"DELETE FROM items WHERE id = ?"_s);
        query.addBindValue(id);
        query.exec();
    }
    if (m_currentId != 0) {
        QSqlQuery exists(m_db);
        exists.prepare(u"SELECT 1 FROM items WHERE id = ?"_s);
        exists.addBindValue(m_currentId);
        if (!exists.exec() || !exists.next()) {
            m_currentId = 0;
        }
    }
}

void ClipboardHistory::load()
{
    beginResetModel();
    m_items.clear();
    QSqlQuery query(u"SELECT id, kind, text, used, pinned, width, height, thumb FROM items ORDER BY pinned DESC, used DESC"_s, m_db);
    while (query.next()) {
        Item item;
        item.id = query.value(0).toLongLong();
        item.kind = query.value(1).toInt();
        item.text = item.kind == int(Kind::Image) ? QString() : query.value(2).toString();
        item.used = QDateTime::fromSecsSinceEpoch(query.value(3).toLongLong());
        item.pinned = query.value(4).toBool();
        item.imageSize = QSize(query.value(5).toInt(), query.value(6).toInt());
        if (const QByteArray thumbnail = query.value(7).toByteArray(); !thumbnail.isEmpty()) {
            item.thumbnailUrl = u"data:image/png;base64,"_s + QString::fromLatin1(thumbnail.toBase64());
        }
        m_items.append(item);
    }
    m_visible = matching();
    endResetModel();
    Q_EMIT countChanged();
}

QList<int> ClipboardHistory::matching() const
{
    QList<int> rows;
    for (int i = 0; i < m_items.size(); ++i) {
        const Item &item = m_items.at(i);
        if (m_filterKind >= 0 && item.kind != m_filterKind) {
            continue;
        }
        // Pictures have no text to match: they show while the search is empty.
        if (m_filterText.isEmpty() || (item.kind != int(Kind::Image) && item.text.contains(m_filterText, Qt::CaseInsensitive))) {
            rows.append(i);
        }
    }
    return rows;
}

void ClipboardHistory::refilter()
{
    // From memory: the disk is not read while someone types.
    const QList<int> rows = matching();
    if (rows == m_visible) {
        return;
    }
    beginResetModel();
    m_visible = rows;
    endResetModel();
    Q_EMIT countChanged();
}

int ClipboardHistory::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_visible.size();
}

QVariant ClipboardHistory::data(const QModelIndex &index, int role) const
{
    if (!checkIndex(index, CheckIndexOption::IndexIsValid)) {
        return {};
    }
    const Item &item = m_items.at(m_visible.at(index.row()));
    const auto kind = Kind(item.kind);
    switch (role) {
    case Qt::DisplayRole:
    case TextRole:
    case PreviewRole: {
        QString text;
        if (kind == Kind::Image) {
            text = i18nc("@item clipboard entry: a picture", "Image");
        } else if (kind == Kind::Files) {
            const QStringList uris = ClipboardContent::fileUris(item.text);
            QStringList paths;
            for (const QString &uri : uris) {
                paths.append(localPath(uri));
            }
            if (role == PreviewRole) {
                const QString name = paths.isEmpty() ? QString() : QFileInfo(paths.first()).fileName();
                text = paths.size() > 1 ? i18ncp("@item clipboard entry: %2 is a file name", "%2 and %1 more", "%2 and %1 more", paths.size() - 1, name) : name;
            } else {
                text = paths.join(u'\n');
            }
        } else if (role == PreviewRole) {
            // One line: newlines become a return symbol.
            text = item.text.left(2000).trimmed();
            text.replace(u"\r\n"_s, u"⏎"_s);
            text.replace(u'\n', u'⏎');
            text.replace(u'\t', u' ');
        } else {
            text = item.text;
        }
        return text;
    }
    case PinnedRole:
        return item.pinned;
    case UsedRole:
        return item.used;
    case KindRole:
        return item.kind;
    case ThumbnailRole:
        return item.thumbnailUrl;
    case IconRole:
        if (kind == Kind::Image) {
            return u"image-x-generic"_s;
        }
        if (kind == Kind::Files) {
            const QStringList uris = ClipboardContent::fileUris(item.text);
            if (uris.size() > 1) {
                return u"document-multiple"_s;
            }
            return QMimeDatabase().mimeTypeForFile(localPath(uris.value(0)), QMimeDatabase::MatchExtension).iconName();
        }
        return {};
    case DetailRole:
        if (kind == Kind::Image) {
            return i18nc("@item clipboard entry: picture size in pixels", "%1 × %2", item.imageSize.width(), item.imageSize.height());
        }
        return {};
    }
    return {};
}

QHash<int, QByteArray> ClipboardHistory::roleNames() const
{
    return {{TextRole, "text"},
            {PreviewRole, "preview"},
            {PinnedRole, "pinned"},
            {UsedRole, "used"},
            {KindRole, "kind"},
            {ThumbnailRole, "thumbnail"},
            {IconRole, "iconName"},
            {DetailRole, "detail"}};
}

QString ClipboardHistory::filterText() const
{
    return m_filterText;
}

void ClipboardHistory::setFilterText(const QString &text)
{
    if (text == m_filterText) {
        return;
    }
    m_filterText = text;
    refilter();
    Q_EMIT filterTextChanged();
}

int ClipboardHistory::filterKind() const
{
    return m_filterKind;
}

void ClipboardHistory::setFilterKind(int kind)
{
    if (kind == m_filterKind) {
        return;
    }
    m_filterKind = kind;
    refilter();
    Q_EMIT filterKindChanged();
}

QString ClipboardHistory::activeApp() const
{
    return m_activeApp;
}

void ClipboardHistory::setActiveApp(const QString &app)
{
    if (app == m_activeApp) {
        return;
    }
    m_activeApp = app;
    Q_EMIT activeAppChanged();
}

void ClipboardHistory::offer(qint64 id)
{
    QSqlQuery query(m_db);
    query.prepare(u"SELECT kind, text, data FROM items WHERE id = ?"_s);
    query.addBindValue(id);
    if (!query.exec() || !query.next()) {
        m_currentId = 0;
        return;
    }
    const auto kind = Kind(query.value(0).toInt());
    const QString text = query.value(1).toString();

    QList<ClipboardOwner::Format> formats;
    if (kind == Kind::Image) {
        formats.append({u"image/png"_s, query.value(2).toByteArray()});
    } else if (kind == Kind::Files) {
        QByteArray uriList;
        QByteArray gnome = "copy";
        QStringList paths;
        for (const QString &uri : ClipboardContent::fileUris(text)) {
            const QUrl url(uri);
            uriList += url.toEncoded() + "\r\n";
            gnome += '\n' + url.toEncoded();
            paths.append(url.toLocalFile());
        }
        formats.append({u"text/uri-list"_s, uriList});
        formats.append({u"text/plain"_s, paths.join(u'\n').toUtf8()});
        formats.append({u"application/x-kde-cutselection"_s, "0"});
        formats.append({u"x-special/gnome-copied-files"_s, gnome});
    } else {
        const QByteArray bytes = text.toUtf8();
        for (const QString &mime : {u"text/plain;charset=utf-8"_s, u"text/plain"_s, u"UTF8_STRING"_s, u"TEXT"_s, u"STRING"_s}) {
            formats.append({mime, bytes});
        }
    }
    formats.append({ownFormat, "1"});
    m_currentId = id;
    if (ClipboardOwner::offer(formats)) {
        return;
    }
    // No data-control protocol (an X11 session): the clipboard of the toolkit.
    auto mime = new QMimeData;
    for (const auto &format : std::as_const(formats)) {
        mime->setData(format.mime, format.data);
    }
    m_ownMime = mime;
    KSystemClipboard::instance()->setMimeData(mime, QClipboard::Clipboard);
}

bool ClipboardHistory::copyImageFile(const QUrl &file)
{
    QFile source(file.toLocalFile());
    if (!source.open(QIODevice::ReadOnly)) {
        return false;
    }
    const QByteArray png = source.readAll();
    if (QImage image; !image.loadFromData(png)) {
        return false;
    }
    // This process owns the selection from here on, and does not see its
    // own offer as a change: the entry is added by hand.
    if (m_enabled) {
        QMimeData mime;
        mime.setData(u"image/png"_s, png);
        if (const auto content = ClipboardContent::classify(&mime)) {
            add(*content);
            offer(m_currentId);
            return true;
        }
    }
    return ClipboardOwner::offer({{u"image/png"_s, png}});
}

void ClipboardHistory::copy(int row)
{
    if (row < 0 || row >= m_visible.size()) {
        return;
    }
    const qint64 id = m_items.at(m_visible.at(row)).id;
    QSqlQuery query(m_db);
    query.prepare(u"UPDATE items SET used = ? WHERE id = ?"_s);
    query.addBindValue(QDateTime::currentSecsSinceEpoch());
    query.addBindValue(id);
    query.exec();
    offer(id);
    load();
}

void ClipboardHistory::remove(int row)
{
    if (row < 0 || row >= m_visible.size()) {
        return;
    }
    const qint64 id = m_items.at(m_visible.at(row)).id;
    if (id == m_currentId) {
        m_currentId = 0;
    }
    QSqlQuery query(m_db);
    query.prepare(u"DELETE FROM items WHERE id = ?"_s);
    query.addBindValue(id);
    query.exec();
    load();
}

void ClipboardHistory::togglePin(int row)
{
    if (row < 0 || row >= m_visible.size()) {
        return;
    }
    const Item &item = m_items.at(m_visible.at(row));
    QSqlQuery query(m_db);
    query.prepare(u"UPDATE items SET pinned = ? WHERE id = ?"_s);
    query.addBindValue(!item.pinned);
    query.addBindValue(item.id);
    query.exec();
    load();
}

void ClipboardHistory::clearAll()
{
    m_currentId = 0;
    // What this process offers as the selection is a copy of the history too.
    if (ClipboardOwner::active()) {
        ClipboardOwner::clear();
    } else if (m_ownMime && KSystemClipboard::instance()->mimeData(QClipboard::Clipboard) == m_ownMime.data()) {
        KSystemClipboard::instance()->clear(QClipboard::Clipboard);
    }
    QSqlQuery(m_db).exec(u"DELETE FROM items"_s);
    QSqlQuery(m_db).exec(u"VACUUM"_s);
    load();
}
