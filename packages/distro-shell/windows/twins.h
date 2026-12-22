/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QList>
#include <QRegularExpression>
#include <QString>

#include <optional>

class QFileInfo;

// Twins (ADR-0472, ADR-0473): a Windows program that has a version made for
// @DISTRO_NAME@. The list of such programs is a file shipped by the
// @DISTRO_ID@-twins package; nothing here goes to the network.
namespace Twins
{
struct Twin {
    // Short name used for the "don't ask again" memory ("firefox").
    QString id;
    // The name the user knows ("Firefox").
    QString name;
    // The app's id in the Store (the Flathub id, as appstream://ID).
    QString storeId;
    // The program's own words for itself, in its version resource.
    QList<QRegularExpression> product;
    QList<QRegularExpression> company;
    // Fallback: the file name, for a file without a readable version resource.
    QList<QRegularExpression> fileNames;
};

enum class Via {
    VersionResource,
    FileName,
};

struct Match {
    Twin twin;
    Via via;
};

struct List {
    QList<Twin> twins;
    // Why the list could not be used; empty when it could.
    QString error;
    bool isValid() const
    {
        return error.isEmpty();
    }
};

// Reads and checks a list file. A list with any mistake is refused as a
// whole: the opener then behaves as if there were no list.
List parseList(const QByteArray &json);
List loadList(const QString &path);

// The list shipped with the system (XDG data dirs, then the package's file);
// empty when there is none.
QString shippedListPath();

// Which twin a file belongs to, if any. The version resource decides when the
// file has one; the file name only when it has none that matches.
std::optional<Match> identify(const List &list, const QFileInfo &file);

// "Don't ask again for this app": one twin id a line, kept per user.
QString dismissedPath();
bool isDismissed(const QString &path, const QString &twinId);
bool dismiss(const QString &path, const QString &twinId);
}
