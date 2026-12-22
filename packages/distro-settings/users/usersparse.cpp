// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "usersparse.h"

#include <KConfig>
#include <KConfigGroup>
#include <KLocalizedString>

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>

using namespace Qt::StringLiterals;

namespace UsersPlan
{
QString initialOf(const QString &realName, const QString &userName)
{
    for (const QString &text : {realName, userName}) {
        for (const QChar c : text) {
            if (c.isLetterOrNumber()) {
                return QString(c).toUpper();
            }
        }
    }
    return u"?"_s;
}

QPair<QColor, QColor> colorsFor(const QString &userName)
{
    // The accents of the design tokens, each with a lighter and a darker end.
    static const QList<QPair<QColor, QColor>> palette = {
        {QColor(u"#46D3A2"_s), QColor(u"#1F7F60"_s)},
        {QColor(u"#58A6F0"_s), QColor(u"#1C5BA8"_s)},
        {QColor(u"#AE8DF0"_s), QColor(u"#5E3AA8"_s)},
        {QColor(u"#F083B0"_s), QColor(u"#B03A6C"_s)},
        {QColor(u"#EE746F"_s), QColor(u"#A52E2A"_s)},
        {QColor(u"#F7A35E"_s), QColor(u"#B85A16"_s)},
        {QColor(u"#EFCB6A"_s), QColor(u"#A87E12"_s)},
    };
    quint32 hash = 5381;
    for (const QChar c : userName) {
        hash = hash * 33 + c.unicode();
    }
    return palette.at(hash % palette.size());
}

QStringList adminMembers(const QByteArray &groupFile)
{
    for (const QByteArray &line : groupFile.split('\n')) {
        const QList<QByteArray> fields = line.trimmed().split(':');
        if (fields.size() >= 4 && fields.at(0) == "sudo") {
            QStringList members;
            for (const QByteArray &name : fields.at(3).split(',')) {
                if (!name.trimmed().isEmpty()) {
                    members << QString::fromUtf8(name.trimmed());
                }
            }
            return members;
        }
    }
    return {};
}

bool canLeaveAdmins(const QByteArray &groupFile, const QString &userName)
{
    const QStringList admins = adminMembers(groupFile);
    return !admins.contains(userName) || admins.size() > 1;
}

QString autologinUser(const QList<QByteArray> &configs)
{
    QString user;
    for (const QByteArray &config : configs) {
        bool inSection = false;
        for (const QByteArray &raw : config.split('\n')) {
            const QByteArray line = raw.trimmed();
            if (line.startsWith('[')) {
                inSection = line == "[Autologin]";
            } else if (inSection && line.startsWith("User=")) {
                user = QString::fromUtf8(line.mid(5).trimmed());
            }
        }
    }
    return user;
}

bool isStockAvatar(const QString &path)
{
    return QDir::cleanPath(path).startsWith(u"/usr/share/plasma/avatars/"_s);
}

QVariantList avatarSet(const QString &folder)
{
    // The photographs only: the pictures beside that folder are KDE's
    // mascots, which have no place in this system.
    QStringList paths;
    const QDir directory(QDir(folder).filePath(u"photos"_s));
    for (const QString &file : directory.entryList({u"*.png"_s, u"*.jpg"_s}, QDir::Files, QDir::Name)) {
        const QFileInfo info(directory.filePath(file));
        if (info.isFile() && !info.isSymLink()) {
            paths.append(info.filePath());
        }
    }
    paths.sort(Qt::CaseInsensitive);

    QVariantList set;
    for (qsizetype i = 0; i < paths.size(); ++i) {
        const QFileInfo info(paths.at(i));
        set.append(QVariantMap{{u"id"_s, info.completeBaseName()}, {u"path"_s, info.filePath()}, {u"index"_s, i + 1}});
    }
    return set;
}

bool isAvatarInSet(const QString &path, const QVariantList &avatars)
{
    const QString canonical = QFileInfo(path).canonicalFilePath();
    if (canonical.isEmpty()) {
        return false;
    }
    return std::any_of(avatars.cbegin(), avatars.cend(), [&canonical](const QVariant &avatar) {
        return QFileInfo(avatar.toMap().value(u"path"_s).toString()).canonicalFilePath() == canonical;
    });
}

QString cleanRealName(const QString &text)
{
    QString clean = text;
    clean.replace(QRegularExpression(u"[\\r\\n:\\x{0}-\\x{1F}]"_s), u" "_s);
    clean = clean.simplified();
    return clean.left(128).trimmed();
}

bool hasEncryptedDisk(const QByteArray &crypttab)
{
    for (const QByteArray &line : crypttab.split('\n')) {
        const QByteArray text = line.trimmed();
        if (!text.isEmpty() && !text.startsWith('#')) {
            return true;
        }
    }
    return false;
}

namespace
{
const QStringList lockKeys = {u"Autolock"_s, u"LockOnResume"_s, u"RequirePassword"_s};
}

bool noPasswordActive(const QString &stateFile)
{
    return KConfig(stateFile, KConfig::SimpleConfig).hasGroup(u"Previous"_s);
}

bool enableNoPassword(const QString &lockerrc, const QString &stateFile, bool autoLoginWasOn)
{
    if (noPasswordActive(stateFile)) {
        return true;
    }
    KConfig locker(lockerrc, KConfig::SimpleConfig);
    KConfigGroup daemon(&locker, u"Daemon"_s);
    KConfig state(stateFile, KConfig::SimpleConfig);
    KConfigGroup previous(&state, u"Previous"_s);
    for (const QString &key : lockKeys) {
        // "unset" means the key was not in the file: its default comes back.
        previous.writeEntry(key, daemon.hasKey(key) ? (daemon.readEntry(key, true) ? u"true"_s : u"false"_s) : u"unset"_s);
    }
    previous.writeEntry(u"Autologin"_s, autoLoginWasOn);
    if (!state.sync() || state.accessMode() != KConfig::ReadWrite) {
        return false;
    }
    for (const QString &key : lockKeys) {
        daemon.writeEntry(key, false);
    }
    return locker.sync();
}

namespace
{
bool restoreLock(const QString &lockerrc, const KConfigGroup &previous)
{
    KConfig locker(lockerrc, KConfig::SimpleConfig);
    KConfigGroup daemon(&locker, u"Daemon"_s);
    for (const QString &key : lockKeys) {
        const QString value = previous.readEntry(key, u"unset"_s);
        if (value == u"unset"_s) {
            daemon.deleteEntry(key);
        } else {
            daemon.writeEntry(key, value == u"true"_s);
        }
    }
    return locker.sync();
}
}

bool disableNoPassword(const QString &lockerrc, const QString &stateFile, bool *autoLoginBefore)
{
    if (autoLoginBefore) {
        *autoLoginBefore = true;
    }
    bool wasOn = false;
    {
        KConfig state(stateFile, KConfig::SimpleConfig);
        if (!state.hasGroup(u"Previous"_s)) {
            return true;
        }
        const KConfigGroup previous(&state, u"Previous"_s);
        wasOn = previous.readEntry(u"Autologin"_s, false);
        if (!restoreLock(lockerrc, previous)) {
            return false;
        }
    }
    if (autoLoginBefore) {
        *autoLoginBefore = wasOn;
    }
    // The state file goes once its KConfig is closed, so it is not written again.
    return QFile::remove(stateFile) || !QFile::exists(stateFile);
}


QString passwordProblem(int exitCode, const QByteArray &reason)
{
    switch (exitCode) {
    case 0:
        return {};
    case 2:
        return i18nc("@info", "The current password is not right. Try again.");
    case 3:
        // The system's reason is in English; the person gets it in their language.
        return QString::fromUtf8(reason).contains(u"short"_s, Qt::CaseInsensitive)
            ? i18nc("@info", "The new password is too short. Use at least eight characters.")
            : i18nc("@info", "The new password is too easy to guess. Use a longer one that mixes letters and numbers.");
    default:
        return i18nc("@info", "The password could not be changed. Nothing was changed; try again in a moment.");
    }
}
}
