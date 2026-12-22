/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "twins.h"
#include "peversion.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace
{
constexpr int SchemaVersion = 1;

QString normalised(QString text)
{
    // Trade mark signs are part of many product names.
    text.remove(QChar(0x00AE)).remove(QChar(0x2122)).remove(QChar(0x00A9));
    return text.simplified();
}

bool readPatterns(const QJsonObject &object, const QString &key, QList<QRegularExpression> &out, QString &error)
{
    const QJsonValue value = object.value(key);
    if (value.isUndefined()) {
        return true;
    }
    if (!value.isArray()) {
        error = u"\"%1\" must be a list"_s.arg(key);
        return false;
    }
    for (const QJsonValue &item : value.toArray()) {
        const QRegularExpression expression(item.toString(), QRegularExpression::CaseInsensitiveOption | QRegularExpression::UseUnicodePropertiesOption);
        if (item.toString().isEmpty() || !expression.isValid()) {
            error = u"\"%1\" has a pattern that is empty or not valid"_s.arg(key);
            return false;
        }
        out.append(expression);
    }
    return true;
}

bool anyMatches(const QList<QRegularExpression> &patterns, const QStringList &texts)
{
    for (const QRegularExpression &pattern : patterns) {
        for (const QString &text : texts) {
            if (!text.isEmpty() && pattern.match(text).hasMatch()) {
                return true;
            }
        }
    }
    return false;
}
}

Twins::List Twins::parseList(const QByteArray &json)
{
    List list;
    QJsonParseError parseError;
    const QJsonDocument document = QJsonDocument::fromJson(json, &parseError);
    if (document.isNull() || !document.isObject()) {
        list.error = u"not a JSON object"_s;
        return list;
    }
    const QJsonObject root = document.object();
    if (root.value(u"schema"_s).toInt(-1) != SchemaVersion) {
        list.error = u"unknown schema"_s;
        return list;
    }
    static const QRegularExpression idShape(u"^[a-z0-9][a-z0-9-]*$"_s);
    // A reverse domain name with at least two dots, as Flathub uses.
    static const QRegularExpression storeShape(u"^[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+){2,}$"_s);
    QSet<QString> seen;
    const QJsonArray entries = root.value(u"twins"_s).toArray();
    for (const QJsonValue &value : entries) {
        const QJsonObject object = value.toObject();
        Twin twin;
        twin.id = object.value(u"id"_s).toString();
        twin.name = object.value(u"name"_s).toString();
        twin.storeId = object.value(u"store"_s).toString();
        if (!idShape.match(twin.id).hasMatch() || seen.contains(twin.id)) {
            list.error = u"entry \"%1\": the id is not valid or repeated"_s.arg(twin.id);
            return list;
        }
        seen.insert(twin.id);
        if (twin.name.isEmpty() || !storeShape.match(twin.storeId).hasMatch()) {
            list.error = u"entry \"%1\": the name or the store id is missing or not valid"_s.arg(twin.id);
            return list;
        }
        QString error;
        if (!readPatterns(object, u"product"_s, twin.product, error) || !readPatterns(object, u"company"_s, twin.company, error)
            || !readPatterns(object, u"files"_s, twin.fileNames, error)) {
            list.error = u"entry \"%1\": %2"_s.arg(twin.id, error);
            return list;
        }
        if (twin.product.isEmpty() && twin.fileNames.isEmpty()) {
            list.error = u"entry \"%1\": no way to recognise it"_s.arg(twin.id);
            return list;
        }
        if (twin.product.isEmpty() && !twin.company.isEmpty()) {
            list.error = u"entry \"%1\": a company without a product"_s.arg(twin.id);
            return list;
        }
        list.twins.append(twin);
    }
    if (list.twins.isEmpty()) {
        list.error = u"the list is empty"_s;
    }
    return list;
}

Twins::List Twins::loadList(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        List list;
        list.error = u"cannot open the list"_s;
        return list;
    }
    return parseList(file.read(4 * 1024 * 1024));
}

QString Twins::shippedListPath()
{
    return QStandardPaths::locate(QStandardPaths::GenericDataLocation, u"@DISTRO_ID@/twins/twins.json"_s);
}

std::optional<Twins::Match> Twins::identify(const List &list, const QFileInfo &file)
{
    if (!list.isValid() || !file.isFile()) {
        return std::nullopt;
    }
    const PeVersion::Info info = PeVersion::read(file.absoluteFilePath());
    if (info.hasStrings()) {
        const QStringList products = {normalised(info.value(u"ProductName"_s)), normalised(info.value(u"FileDescription"_s))};
        const QStringList companies = {normalised(info.value(u"CompanyName"_s)), normalised(info.value(u"LegalCopyright"_s))};
        for (const Twin &twin : list.twins) {
            if (!twin.product.isEmpty() && anyMatches(twin.product, products) && (twin.company.isEmpty() || anyMatches(twin.company, companies))) {
                return Match{twin, Via::VersionResource};
            }
        }
    }
    // No match in the version resource (or none to read, as in an .msi):
    // the file name, which anyone can change and so is only a fallback.
    const QString name = file.fileName();
    for (const Twin &twin : list.twins) {
        if (anyMatches(twin.fileNames, {name})) {
            return Match{twin, Via::FileName};
        }
    }
    return std::nullopt;
}

QString Twins::dismissedPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@/twins-dismissed"_s;
}

bool Twins::isDismissed(const QString &path, const QString &twinId)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return false;
    }
    while (!file.atEnd()) {
        if (QString::fromUtf8(file.readLine()).trimmed() == twinId) {
            return true;
        }
    }
    return false;
}

bool Twins::dismiss(const QString &path, const QString &twinId)
{
    if (twinId.isEmpty() || twinId.contains(u'\n')) {
        return false;
    }
    if (isDismissed(path, twinId)) {
        return true;
    }
    QByteArray content;
    {
        QFile existing(path);
        if (existing.open(QIODevice::ReadOnly)) {
            content = existing.readAll();
        }
    }
    if (!content.isEmpty() && !content.endsWith('\n')) {
        content.append('\n');
    }
    content.append(twinId.toUtf8()).append('\n');
    QDir().mkpath(QFileInfo(path).absolutePath());
    QSaveFile out(path);
    if (!out.open(QIODevice::WriteOnly)) {
        return false;
    }
    out.write(content);
    return out.commit();
}
