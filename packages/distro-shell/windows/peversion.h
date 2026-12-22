/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QHash>
#include <QString>

class QIODevice;

// The version resource of a Windows program (PE file): the strings the
// publisher wrote into it, such as ProductName and CompanyName (ADR-0472).
// The file is only read, never run, and every offset in it is checked: a
// damaged or hostile file gives an empty result, never a crash or an
// endless loop.
namespace PeVersion
{
struct Info {
    // True when the file is a Windows program (MZ and PE headers).
    bool isPe = false;
    // The strings of the version resource, by name ("ProductName").
    QHash<QString, QString> strings;

    // The value of a string, whatever the case of its name; empty if absent.
    QString value(const QString &name) const;
    bool hasStrings() const
    {
        return !strings.isEmpty();
    }
};

Info read(QIODevice *device);
Info read(const QString &path);
}
