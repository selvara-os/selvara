/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QByteArray>
#include <QImage>
#include <QString>
#include <QStringList>

#include <optional>

class QMimeData;

// What the clipboard history keeps of one copy, and the rules that decide it
// (docs/brief.md 5.6). Pure functions, so they are tested without a display.
namespace ClipboardContent
{
enum class Kind {
    Text = 0,
    Image = 1,
    // Local files: only their addresses are kept, never their contents.
    Files = 2,
};

struct Content {
    Kind kind = Kind::Text;
    // Unique per content: the text itself, or a prefixed digest or address list.
    QString key;
    // Text: the text. Files: the addresses, one per line. Image: empty.
    QString text;
    // Image: the picture as PNG.
    QByteArray image;
    QSize imageSize;
};

// Largest picture the history keeps (PNG bytes).
constexpr qint64 maxImageBytes = 12 * 1024 * 1024;
// Total of the pictures that are not pinned.
constexpr qint64 maxTotalImageBytes = 96 * 1024 * 1024;
// Longest side of the stored thumbnails.
constexpr int thumbnailSide = 192;

// True for content a password manager or another application marked as
// secret or transient. Never stored, whatever the settings.
bool isSecret(const QMimeData *mime);

// Files win over pictures, pictures over text. Nullopt for empty content, for
// a picture above the size cap and for addresses that are not local files.
std::optional<Content> classify(const QMimeData *mime);

// The local addresses of a "Files" entry, from its key or its text.
QStringList fileUris(const QString &key);

// A PNG thumbnail of the picture, at most thumbnailSide on each side.
QByteArray thumbnailPng(const QImage &image);
}
