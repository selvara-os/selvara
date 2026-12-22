// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
#include "calendararchive.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <utility>

using namespace Qt::StringLiterals;

namespace SelvaraCalendar {

LocalIcsArchive::LocalIcsArchive(QString directory)
    : m_directory(std::move(directory))
{
    QDir().mkpath(m_directory);
    QFile::setPermissions(m_directory, QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
}

QString LocalIcsArchive::dataDirectory() const
{
    return m_directory;
}

QStringList LocalIcsArchive::calendarFiles() const
{
    QStringList paths;
    for (const QFileInfo &file : QDir(m_directory).entryInfoList({u"*.ics"_s}, QDir::Files, QDir::Name)) {
        paths.append(file.absoluteFilePath());
    }
    return paths;
}

QByteArray LocalIcsArchive::readCalendar(const QString &path) const
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return file.readAll();
}

bool LocalIcsArchive::writeCalendar(const QString &path, const QByteArray &contents) const
{
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly) || file.write(contents) != contents.size() || !file.commit()) {
        return false;
    }
    QFile::setPermissions(path, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    return true;
}

}
