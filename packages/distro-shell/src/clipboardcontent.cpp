/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "clipboardcontent.h"

#include <QBuffer>
#include <QCryptographicHash>
#include <QImageReader>
#include <QMimeData>
#include <QUrl>

using namespace Qt::StringLiterals;

namespace ClipboardContent
{
namespace
{
const QString imagePrefix = u"\u0001image:"_s;
const QString filesPrefix = u"\u0001files:"_s;
}

bool isSecret(const QMimeData *mime)
{
    // The KDE hint, also under its application/ spelling, and the
    // convention other clipboard managers honour.
    for (const auto &format : {u"x-kde-passwordManagerHint"_s,
                               u"application/x-kde-passwordManagerHint"_s,
                               u"org.nspasteboard.ConcealedType"_s,
                               u"org.nspasteboard.TransientType"_s,
                               u"application/x-nspasteboard-concealed-type"_s}) {
        if (mime->hasFormat(format)) {
            return true;
        }
    }
    return false;
}

std::optional<Content> classify(const QMimeData *mime)
{
    if (!mime) {
        return std::nullopt;
    }

    if (mime->hasUrls()) {
        QStringList uris;
        bool allLocal = true;
        for (const QUrl &url : mime->urls()) {
            if (url.isLocalFile()) {
                uris.append(url.toString(QUrl::FullyEncoded));
            } else {
                allLocal = false;
            }
        }
        if (allLocal && !uris.isEmpty()) {
            Content content;
            content.kind = Kind::Files;
            content.text = uris.join(u'\n');
            content.key = filesPrefix + content.text;
            return content;
        }
    }

    if (mime->hasImage() || mime->hasFormat(u"image/png"_s)) {
        QByteArray png = mime->data(u"image/png"_s);
        QImage image;
        if (png.isEmpty()) {
            image = qvariant_cast<QImage>(mime->imageData());
            if (image.isNull()) {
                return std::nullopt;
            }
            QBuffer buffer(&png);
            buffer.open(QIODevice::WriteOnly);
            image.save(&buffer, "PNG");
        }
        if (png.isEmpty() || png.size() > maxImageBytes) {
            return std::nullopt;
        }
        QBuffer buffer(&png);
        buffer.open(QIODevice::ReadOnly);
        QImageReader reader(&buffer, "PNG");
        const QSize size = reader.size();
        if (!size.isValid()) {
            return std::nullopt;
        }
        Content content;
        content.kind = Kind::Image;
        content.image = png;
        content.imageSize = size;
        content.key = imagePrefix + QString::fromLatin1(QCryptographicHash::hash(png, QCryptographicHash::Sha1).toHex());
        return content;
    }

    if (mime->hasText()) {
        const QString text = mime->text();
        if (!text.trimmed().isEmpty()) {
            Content content;
            content.text = text;
            content.key = text;
            return content;
        }
    }
    return std::nullopt;
}

QStringList fileUris(const QString &key)
{
    QString text = key;
    if (text.startsWith(filesPrefix)) {
        text.remove(0, filesPrefix.size());
    }
    return text.split(u'\n', Qt::SkipEmptyParts);
}

QByteArray thumbnailPng(const QImage &image)
{
    if (image.isNull()) {
        return {};
    }
    const QImage scaled = image.scaled(thumbnailSide, thumbnailSide, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    QByteArray bytes;
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::WriteOnly);
    scaled.save(&buffer, "PNG");
    return bytes;
}
}
