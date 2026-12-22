// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "autostart.h"

#include <QDir>
#include <QFile>
#include <QHash>
#include <QSaveFile>

using namespace Qt::StringLiterals;

namespace Monitor
{
namespace
{
QHash<QString, QString> mainGroup(const QString &path)
{
    QHash<QString, QString> values;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return values;
    }
    bool inside = false;
    while (!file.atEnd()) {
        const QString line = QString::fromUtf8(file.readLine()).trimmed();
        if (line.startsWith(u'[')) {
            inside = line == u"[Desktop Entry]"_s;
            continue;
        }
        const qsizetype equals = line.indexOf(u'=');
        if (inside && equals > 0 && !line.startsWith(u'#')) {
            values.insert(line.left(equals).trimmed(), line.mid(equals + 1).trimmed());
        }
    }
    return values;
}
}

QList<StartupEntry> readStartupEntries(const QStringList &directories, const QString &desktop, const QString &locale)
{
    QList<StartupEntry> entries;
    QStringList files;
    for (const QString &directory : directories) {
        for (const QString &file : QDir(directory).entryList({u"*.desktop"_s}, QDir::Files, QDir::Name)) {
            if (!files.contains(file)) {
                files.append(file);
            }
        }
    }
    const QString language = locale.section(u'_', 0, 0);
    for (const QString &file : std::as_const(files)) {
        StartupEntry entry;
        entry.file = file;
        QHash<QString, QString> values;
        bool shipped = false;
        // The first directory that has the file decides; a copy that only
        // switches it off still takes its name from the shipped one.
        for (int i = 0; i < directories.size(); ++i) {
            const QString path = directories[i] + u'/' + file;
            if (!QFile::exists(path)) {
                continue;
            }
            const auto found = mainGroup(path);
            if (entry.path.isEmpty()) {
                entry.path = path;
            }
            shipped = shipped || i > 0;
            for (auto it = found.cbegin(); it != found.cend(); ++it) {
                if (!values.contains(it.key())) {
                    values.insert(it.key(), it.value());
                }
            }
        }
        auto localised = [&](const QString &key) {
            const QString full = values.value(key + u'[' + locale + u']');
            return !full.isEmpty() ? full : values.value(key + u'[' + language + u']', values.value(key));
        };
        const QStringList only = values.value(u"OnlyShowIn"_s).split(u';', Qt::SkipEmptyParts);
        const QStringList never = values.value(u"NotShowIn"_s).split(u';', Qt::SkipEmptyParts);
        if ((!only.isEmpty() && !only.contains(desktop)) || never.contains(desktop)) {
            continue;
        }
        entry.own = !shipped;
        if (!entry.own && values.value(u"NoDisplay"_s) == u"true"_s) {
            continue;
        }
        entry.name = localised(u"Name"_s);
        if (entry.name.isEmpty()) {
            continue;
        }
        entry.comment = localised(u"Comment"_s);
        entry.icon = values.value(u"Icon"_s);
        entry.enabled = values.value(u"Hidden"_s) != u"true"_s && values.value(u"X-GNOME-Autostart-enabled"_s) != u"false"_s;
        entries.append(entry);
    }
    return entries;
}

bool setStartupEnabled(const StartupEntry &entry, const QString &userDirectory, bool enabled)
{
    QFile source(entry.path);
    if (!source.open(QIODevice::ReadOnly)) {
        return false;
    }
    QStringList lines = QString::fromUtf8(source.readAll()).split(u'\n');
    source.close();
    while (!lines.isEmpty() && lines.last().isEmpty()) {
        lines.removeLast();
    }
    const qsizetype start = lines.indexOf(u"[Desktop Entry]"_s);
    if (start < 0) {
        return false;
    }
    qsizetype end = start + 1;
    while (end < lines.size() && !lines[end].startsWith(u'[')) {
        if (lines[end].startsWith(u"Hidden="_s) || lines[end].startsWith(u"X-GNOME-Autostart-enabled="_s)) {
            lines.removeAt(end);
        } else {
            ++end;
        }
    }
    lines.insert(start + 1, enabled ? u"Hidden=false"_s : u"Hidden=true"_s);
    if (!QDir().mkpath(userDirectory)) {
        return false;
    }
    QSaveFile target(userDirectory + u'/' + entry.file);
    if (!target.open(QIODevice::WriteOnly)) {
        return false;
    }
    target.write(lines.join(u'\n').toUtf8() + '\n');
    return target.commit();
}
}
