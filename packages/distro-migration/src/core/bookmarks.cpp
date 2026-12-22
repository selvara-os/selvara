// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "bookmarks.h"

#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QTemporaryDir>
#include <QUuid>

namespace Migration
{

namespace
{

// Opens a copy of FILE (with its write-ahead log, which holds the newest
// changes) so the original is only ever read.
class DatabaseCopy
{
public:
    explicit DatabaseCopy(const QString &file)
        : m_dir()
        , m_name(QUuid::createUuid().toString())
    {
        if (!m_dir.isValid() || !QFileInfo(file).isFile()) {
            return;
        }
        const QString copy = m_dir.path() + u"/db.sqlite";
        if (!QFile::copy(file, copy)) {
            return;
        }
        QFile::copy(file + u"-wal", copy + u"-wal");
        QSqlDatabase db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), m_name);
        db.setDatabaseName(copy);
        m_open = db.open();
    }
    ~DatabaseCopy()
    {
        {
            QSqlDatabase db = QSqlDatabase::database(m_name, false);
            if (db.isOpen()) {
                db.close();
            }
        }
        QSqlDatabase::removeDatabase(m_name);
    }
    bool isOpen() const
    {
        return m_open;
    }
    QSqlDatabase database() const
    {
        return QSqlDatabase::database(m_name, false);
    }

private:
    QTemporaryDir m_dir;
    QString m_name;
    bool m_open = false;
};

qint64 webkitToUnix(const QString &text)
{
    // Chromium counts microseconds from 1601.
    const qint64 micro = text.toLongLong();
    return micro > 11644473600000000LL ? micro / 1000000 - 11644473600LL : 0;
}

Bookmark chromiumNode(const QJsonObject &object)
{
    Bookmark node;
    node.title = object.value(u"name").toString();
    node.added = webkitToUnix(object.value(u"date_added").toString());
    if (object.value(u"type").toString() == u"folder") {
        node.folder = true;
        const QJsonArray children = object.value(u"children").toArray();
        for (const QJsonValue &child : children) {
            const QJsonObject childObject = child.toObject();
            const QString type = childObject.value(u"type").toString();
            if (type == u"folder" || (type == u"url" && !childObject.value(u"url").toString().isEmpty())) {
                node.children.append(chromiumNode(childObject));
            }
        }
    } else {
        node.url = object.value(u"url").toString();
    }
    return node;
}

QString escape(const QString &text)
{
    return text.toHtmlEscaped();
}

void writeNode(QByteArray &out, const Bookmark &node, int depth)
{
    const QByteArray pad(depth * 4, ' ');
    if (node.folder) {
        QByteArray attributes = " ADD_DATE=\"" + QByteArray::number(node.added) + "\"";
        if (node.special == u"toolbar") {
            attributes += " PERSONAL_TOOLBAR_FOLDER=\"true\"";
        } else if (node.special == u"unfiled") {
            attributes += " UNFILED_BOOKMARKS_FOLDER=\"true\"";
        }
        out += pad + "<DT><H3" + attributes + ">" + escape(node.title).toUtf8() + "</H3>\n";
        out += pad + "<DL><p>\n";
        for (const Bookmark &child : node.children) {
            writeNode(out, child, depth + 1);
        }
        out += pad + "</DL><p>\n";
    } else {
        out += pad + "<DT><A HREF=\"" + escape(node.url).toUtf8() + "\" ADD_DATE=\"" + QByteArray::number(node.added) + "\">" + escape(node.title.isEmpty() ? node.url : node.title).toUtf8()
            + "</A>\n";
    }
}

}

int countRows(const QString &file, const QString &query)
{
    DatabaseCopy copy(file);
    if (!copy.isOpen()) {
        return -1;
    }
    QSqlQuery q(copy.database());
    if (!q.exec(query) || !q.next()) {
        return -1;
    }
    return q.value(0).toInt();
}

Bookmark firefoxBookmarks(const QString &profile)
{
    Bookmark root;
    root.folder = true;
    DatabaseCopy copy(profile + u"/places.sqlite");
    if (!copy.isOpen()) {
        return root;
    }
    struct Row {
        int id = 0;
        int parent = 0;
        int type = 0;
        int position = 0;
        QString title;
        QString url;
        qint64 added = 0;
        QString guid;
    };
    QList<Row> rows;
    QSqlQuery q(copy.database());
    if (!q.exec(QStringLiteral("SELECT b.id, b.parent, b.type, b.position, b.title, p.url, b.dateAdded, b.guid FROM moz_bookmarks b LEFT JOIN moz_places p ON p.id = b.fk"))) {
        return root;
    }
    while (q.next()) {
        Row row;
        row.id = q.value(0).toInt();
        row.parent = q.value(1).toInt();
        row.type = q.value(2).toInt();
        row.position = q.value(3).toInt();
        row.title = q.value(4).toString();
        row.url = q.value(5).toString();
        row.added = q.value(6).toLongLong() / 1000000;
        row.guid = q.value(7).toString();
        rows.append(row);
    }
    QHash<int, QList<int>> byParent;
    QHash<int, int> index;
    for (int i = 0; i < rows.size(); ++i) {
        index.insert(rows[i].id, i);
        byParent[rows[i].parent].append(i);
    }
    for (auto &list : byParent) {
        std::sort(list.begin(), list.end(), [&rows](int a, int b) {
            return rows[a].position < rows[b].position;
        });
    }
    auto build = [&](auto &&self, int id) -> QList<Bookmark> {
        QList<Bookmark> result;
        for (int i : byParent.value(id)) {
            const Row &row = rows[i];
            if (row.type == 2) {
                Bookmark folder;
                folder.folder = true;
                folder.title = row.title;
                folder.added = row.added;
                folder.children = self(self, row.id);
                result.append(folder);
            } else if (row.type == 1 && !row.url.startsWith(u"place:") && !row.url.isEmpty()) {
                Bookmark mark;
                mark.title = row.title;
                mark.url = row.url;
                mark.added = row.added;
                result.append(mark);
            }
        }
        return result;
    };
    // The five fixed folders hang below the root: the menu is the top
    // level of the exported file, the other two keep their roles.
    for (const Row &row : rows) {
        if (row.guid == u"menu________") {
            root.children.append(build(build, row.id));
        }
    }
    for (const Row &row : rows) {
        const bool toolbar = row.guid == u"toolbar_____";
        const bool unfiled = row.guid == u"unfiled_____";
        const bool mobile = row.guid == u"mobile______";
        if (!toolbar && !unfiled && !mobile) {
            continue;
        }
        Bookmark folder;
        folder.folder = true;
        folder.special = toolbar ? QStringLiteral("toolbar") : unfiled ? QStringLiteral("unfiled") : QString();
        folder.title = toolbar ? QStringLiteral("Bookmarks Toolbar") : unfiled ? QStringLiteral("Other Bookmarks") : QStringLiteral("Mobile Bookmarks");
        folder.children = build(build, row.id);
        if (!folder.children.isEmpty()) {
            root.children.append(folder);
        }
    }
    return root;
}

Bookmark chromiumBookmarks(const QString &profile)
{
    Bookmark root;
    root.folder = true;
    QFile file(profile + u"/Bookmarks");
    if (!file.open(QIODevice::ReadOnly)) {
        return root;
    }
    const QJsonObject roots = QJsonDocument::fromJson(file.readAll()).object().value(u"roots").toObject();
    const struct {
        const char *key;
        const char *special;
        const char *title;
    } folders[] = {{"bookmark_bar", "toolbar", "Bookmarks Toolbar"}, {"other", "unfiled", "Other Bookmarks"}, {"synced", "", "Mobile Bookmarks"}};
    for (const auto &entry : folders) {
        const QJsonObject object = roots.value(QLatin1String(entry.key)).toObject();
        if (object.isEmpty()) {
            continue;
        }
        Bookmark folder = chromiumNode(object);
        folder.special = QLatin1String(entry.special);
        folder.title = QLatin1String(entry.title);
        if (!folder.children.isEmpty()) {
            root.children.append(folder);
        }
    }
    return root;
}

int bookmarkCount(const Bookmark &root)
{
    int count = 0;
    for (const Bookmark &child : root.children) {
        count += child.folder ? bookmarkCount(child) : 1;
    }
    return count;
}

QByteArray netscapeHtml(const Bookmark &root)
{
    QByteArray out =
        "<!DOCTYPE NETSCAPE-Bookmark-file-1>\n"
        "<!-- This is an automatically generated file. It will be read and overwritten. DO NOT EDIT! -->\n"
        "<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">\n"
        "<TITLE>Bookmarks</TITLE>\n"
        "<H1>Bookmarks</H1>\n"
        "<DL><p>\n";
    for (const Bookmark &child : root.children) {
        writeNode(out, child, 1);
    }
    out += "</DL>\n";
    return out;
}

}
