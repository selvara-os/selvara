/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "fileshelf.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QUrl>

#include <KLocalizedString>

#include <utility>

using namespace Qt::StringLiterals;

QString FileShelf::defaultProgram()
{
    const QString program = u"/usr/bin/@DISTRO_ID@-temporary"_s;
    return QFileInfo(program).isExecutable() ? program : QString();
}

FileShelf::FileShelf(QObject *parent, const QString &program)
    : QAbstractListModel(parent)
    , m_program(program)
{
}

int FileShelf::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_entries.count();
}

QVariant FileShelf::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_entries.count()) {
        return {};
    }
    const Entry &entry = m_entries.at(index.row());
    switch (role) {
    case UrlRole:
        return entry.url;
    case NameRole:
        return entry.name;
    }
    return {};
}

QHash<int, QByteArray> FileShelf::roleNames() const
{
    return {
        {UrlRole, "url"},
        {NameRole, "name"},
    };
}

int FileShelf::count() const
{
    return m_entries.count();
}

bool FileShelf::add(const QString &url)
{
    // A plain path is taken as a local file; anything else must be a file: URL.
    const QUrl parsed = url.startsWith(u'/') ? QUrl::fromLocalFile(url) : QUrl(url);
    if (!parsed.isValid() || !parsed.isLocalFile()) {
        return false;
    }
    // Encoded, as a drag hands it on: a name with a space stays one address.
    const QString address = parsed.toString(QUrl::FullyEncoded);
    if (m_copying.contains(address)) {
        return false;
    }
    for (const Entry &entry : std::as_const(m_entries)) {
        if (entry.source == address) {
            return false;
        }
    }
    if (m_program.isEmpty()) {
        append(Entry{address, nameOf(address), address, QString()});
        return true;
    }
    m_copying.append(address);
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process, address] {
        copyFinished(process, address);
    });
    connect(process, &QProcess::errorOccurred, this, [this, process, address](QProcess::ProcessError error) {
        // Only a program that never started ends here: the rest ends in
        // finished().
        if (error == QProcess::FailedToStart) {
            copyFinished(process, address);
        }
    });
    process->start(m_program, {u"add"_s, parsed.toLocalFile()});
    return true;
}

void FileShelf::copyFinished(QProcess *process, const QString &source)
{
    if (!m_copying.removeOne(source)) {
        return;
    }
    const QString name = nameOf(source);
    QString problem;
    const QJsonObject result = QJsonDocument::fromJson(process->readAllStandardOutput()).object();
    const QJsonArray added = result.value(u"added"_s).toArray();
    if (process->exitStatus() == QProcess::NormalExit && !added.isEmpty()) {
        const QJsonObject copy = added.first().toObject();
        const QString path = copy.value(u"path"_s).toString();
        const QString id = copy.value(u"id"_s).toString();
        if (!path.isEmpty() && !id.isEmpty()) {
            const QString address = QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded);
            append(Entry{address, nameOf(address), source, id});
            process->deleteLater();
            return;
        }
    }
    const QJsonArray failed = result.value(u"failed"_s).toArray();
    problem = !failed.isEmpty() ? failed.first().toObject().value(u"error"_s).toString() : result.value(u"error"_s).toString();
    if (problem.isEmpty()) {
        problem = i18nc("@info notification", "It could not be copied. Check that your disk has free space, then try again.");
    }
    Q_EMIT copyFailed(name, problem);
    // The shell owns the notification service: the message is posted the
    // way any program posts one.
    QDBusMessage message = QDBusMessage::createMethodCall(u"org.freedesktop.Notifications"_s, u"/org/freedesktop/Notifications"_s,
                                                          u"org.freedesktop.Notifications"_s, u"Notify"_s);
    message << i18nc("@title the sender of a notification", "Temporary") << uint(0) << u"dialog-warning"_s << i18nc("@title notification %1 a file name", "%1 wasn't kept", name) << problem
            << QStringList() << QVariantMap() << 8000;
    QDBusConnection::sessionBus().asyncCall(message);
    process->deleteLater();
}

void FileShelf::append(const Entry &entry)
{
    const int row = m_entries.count();
    beginInsertRows(QModelIndex(), row, row);
    m_entries.append(entry);
    endInsertRows();
    Q_EMIT countChanged();
}

// Deletes the copies for good (no Trash). The answer is not waited for: a
// copy that is open stays and goes with the folder's own clean-up.
void FileShelf::removeCopies(const QStringList &ids)
{
    if (ids.isEmpty() || m_program.isEmpty()) {
        return;
    }
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, process, &QObject::deleteLater);
    connect(process, &QProcess::errorOccurred, process, &QObject::deleteLater);
    process->start(m_program, QStringList{u"remove"_s} + ids);
}

void FileShelf::remove(int row)
{
    if (row < 0 || row >= m_entries.count()) {
        return;
    }
    const QString id = m_entries.at(row).copyId;
    beginRemoveRows(QModelIndex(), row, row);
    m_entries.removeAt(row);
    endRemoveRows();
    Q_EMIT countChanged();
    if (!id.isEmpty()) {
        removeCopies({id});
    }
}

void FileShelf::clear()
{
    if (m_entries.isEmpty()) {
        return;
    }
    QStringList ids;
    for (const Entry &entry : std::as_const(m_entries)) {
        if (!entry.copyId.isEmpty()) {
            ids.append(entry.copyId);
        }
    }
    beginResetModel();
    m_entries.clear();
    endResetModel();
    Q_EMIT countChanged();
    removeCopies(ids);
}

QString FileShelf::nameOf(const QString &url)
{
    const QUrl parsed = QUrl(url);
    QString name = parsed.fileName();
    if (name.isEmpty()) {
        name = parsed.toLocalFile();
    }
    return name;
}
