// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "licensesmodel.h"

#include <KLocalizedString>

#include <QFile>
#include <QFileInfo>
#include <QTextStream>
#include <QtConcurrentRun>

#include <algorithm>

using namespace Qt::StringLiterals;

LicensesModel::LicensesModel(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(&m_watcher, &QFutureWatcher<QList<Entry>>::finished, this, [this] {
        beginResetModel();
        m_entries = m_watcher.result();
        endResetModel();
        m_loading = false;
        Q_EMIT loadingChanged();
    });
}

int LicensesModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_entries.size());
}

QVariant LicensesModel::data(const QModelIndex &index, int role) const
{
    if (!checkIndex(index, CheckIndexOption::IndexIsValid)) {
        return {};
    }
    const Entry &entry = m_entries.at(index.row());
    switch (role) {
    case Qt::DisplayRole:
    case PackageRole:
        return entry.package;
    case VersionRole:
        return entry.version;
    case LicensesRole:
        if (entry.licenses.isEmpty()) {
            return i18nc("@info license of a package whose copyright file is not machine-readable", "See the copyright file");
        }
        return entry.licenses.join(i18nc("@info separator between license names", ", "));
    case CopyrightPathRole:
        return entry.copyrightPath;
    }
    return {};
}

QHash<int, QByteArray> LicensesModel::roleNames() const
{
    return {
        {PackageRole, "packageName"},
        {VersionRole, "version"},
        {LicensesRole, "licenses"},
        {CopyrightPathRole, "copyrightPath"},
    };
}

bool LicensesModel::loading() const
{
    return m_loading;
}

void LicensesModel::load()
{
    if (m_loading || !m_entries.isEmpty()) {
        return;
    }
    m_loading = true;
    Q_EMIT loadingChanged();
    m_watcher.setFuture(QtConcurrent::run(&LicensesModel::readInstalledPackages));
}

QList<LicensesModel::Entry> LicensesModel::readInstalledPackages()
{
    QList<Entry> entries;
    QFile status(u"/var/lib/dpkg/status"_s);
    if (!status.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return entries;
    }

    QString package;
    QString version;
    bool installed = false;
    const auto finish = [&] {
        if (installed && !package.isEmpty()) {
            const QString path = u"/usr/share/doc/%1/copyright"_s.arg(package);
            const bool exists = QFileInfo::exists(path);
            entries.append({package, version, exists ? readLicenses(path) : QStringList(), exists ? path : QString()});
        }
        package.clear();
        version.clear();
        installed = false;
    };

    QTextStream stream(&status);
    QString line;
    while (stream.readLineInto(&line)) {
        if (line.isEmpty()) {
            finish();
        } else if (line.startsWith(u"Package: "_s)) {
            package = line.mid(9).trimmed();
        } else if (line.startsWith(u"Version: "_s)) {
            version = line.mid(9).trimmed();
        } else if (line.startsWith(u"Status: "_s)) {
            installed = line.endsWith(u" installed"_s);
        }
    }
    finish();

    std::sort(entries.begin(), entries.end(), [](const Entry &a, const Entry &b) {
        return a.package < b.package;
    });
    // Multi-arch packages installed for two architectures appear twice.
    entries.erase(std::unique(entries.begin(), entries.end(),
                              [](const Entry &a, const Entry &b) {
                                  return a.package == b.package;
                              }),
                  entries.end());
    return entries;
}

QStringList LicensesModel::readLicenses(const QString &copyrightPath)
{
    QFile file(copyrightPath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    QTextStream stream(&file);
    QString line;
    if (!stream.readLineInto(&line) || !line.startsWith(u"Format:"_s) || !line.contains(u"copyright-format"_s)) {
        return {};
    }

    // Paragraphs with a Files field name the license of those files; the
    // stand-alone License paragraphs only hold the texts.
    QStringList licenses;
    bool filesParagraph = false;
    QString paragraphLicense;
    const auto finish = [&] {
        if (filesParagraph && !paragraphLicense.isEmpty() && !licenses.contains(paragraphLicense)) {
            licenses.append(paragraphLicense);
        }
        filesParagraph = false;
        paragraphLicense.clear();
    };
    do {
        if (line.trimmed().isEmpty()) {
            finish();
        } else if (line.startsWith(u"Files:"_s)) {
            filesParagraph = true;
        } else if (line.startsWith(u"License:"_s)) {
            paragraphLicense = line.mid(8).trimmed();
        }
    } while (stream.readLineInto(&line));
    finish();
    return licenses;
}
