/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "unitname.h"

#include <QStringList>

using namespace Qt::Literals::StringLiterals;

namespace
{
// The part between "app-" and the suffix, or empty.
QString body(const QString &unit, QString *suffix)
{
    if (!unit.startsWith(u"app-"_s) || unit.contains(u'/')) {
        return {};
    }
    for (const auto &s : {u".scope"_s, u".service"_s}) {
        if (unit.endsWith(s) && unit.size() > 4 + s.size()) {
            *suffix = s;
            return unit.mid(4, unit.size() - 4 - s.size());
        }
    }
    return {};
}
}

QString UnitName::unescape(QStringView escaped)
{
    QByteArray out;
    const QByteArray in = escaped.toUtf8();
    for (qsizetype i = 0; i < in.size(); ++i) {
        if (in[i] == '\\' && i + 3 < in.size() && in[i + 1] == 'x') {
            bool ok = false;
            const int value = in.mid(i + 2, 2).toInt(&ok, 16);
            if (ok) {
                out.append(char(value));
                i += 3;
                continue;
            }
        }
        out.append(in[i]);
    }
    return QString::fromUtf8(out);
}

bool UnitName::isApp(const QString &unit)
{
    return !appId(unit).isEmpty();
}

bool UnitName::isFlatpak(const QString &unit)
{
    return unit.startsWith(u"app-flatpak-"_s) && unit.endsWith(u".scope"_s) && isApp(unit);
}

QString UnitName::appId(const QString &unit)
{
    QString suffix;
    const QString b = body(unit, &suffix);
    if (b.isEmpty()) {
        return {};
    }
    // Escaped names have no literal "-" inside the application id (KIO and
    // systemd write it as \x2d), so "-" separates launcher, id and the
    // random part.
    if (suffix == u".service"_s) {
        // app-[<launcher>-]<id>[@<random>].service
        const QString name = b.section(u'@', 0, 0);
        const QStringList parts = name.split(u'-');
        if (parts.isEmpty() || parts.size() > 2 || parts.last().isEmpty()) {
            return {};
        }
        return unescape(parts.last());
    }
    // app-[<launcher>-]<id>-<random>.scope
    const QStringList parts = b.split(u'-');
    if (parts.size() < 2 || parts.size() > 3 || parts.last().isEmpty() || parts.at(parts.size() - 2).isEmpty()) {
        return {};
    }
    return unescape(parts.at(parts.size() - 2));
}
