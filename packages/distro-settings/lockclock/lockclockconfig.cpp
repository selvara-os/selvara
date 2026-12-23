// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "lockclockconfig.h"

#include <QDebug>
#include <QFileInfo>
#include <QProcess>
#include <QStandardPaths>
#include <QtGlobal>

using namespace Qt::StringLiterals;

namespace
{
const QString defaultStyle = u"tall"_s;
const QString helperPath = u"/usr/libexec/@DISTRO_ID@/greeter-background"_s;

struct Choice {
    QString key;
    QString fallback;
    QStringList values;
};

const QList<Choice> &choices()
{
    static const QList<Choice> list{
        {u"Style"_s, defaultStyle, {u"tall"_s, u"thin"_s, u"bold"_s, u"mono"_s, u"outline"_s}},
        {u"Color"_s, u"white"_s, {u"white"_s, u"accent"_s, u"wallpaper"_s}},
        {u"Position"_s, u"centre"_s, {u"centre"_s, u"left"_s}},
        {u"Hour12"_s, u"auto"_s, {u"auto"_s, u"12"_s, u"24"_s}},
        {u"Seconds"_s, u"false"_s, {u"true"_s, u"false"_s}},
        {u"DateBelow"_s, u"false"_s, {u"true"_s, u"false"_s}},
    };
    return list;
}

const Choice *find(const QString &key)
{
    for (const Choice &choice : choices()) {
        if (choice.key == key) {
            return &choice;
        }
    }
    return nullptr;
}
}

LockClockConfig::LockClockConfig(QObject *parent)
    : QObject(parent)
    , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
    , m_locker(KSharedConfig::openConfig(u"kscreenlockerrc"_s))
{
}

QStringList LockClockConfig::values(const QString &key)
{
    const Choice *choice = find(key);
    return choice ? choice->values : QStringList();
}

QString LockClockConfig::read(const QString &key) const
{
    const Choice *choice = find(key);
    if (!choice) {
        return {};
    }
    const QString value = m_config->group(u"LockClock"_s).readEntry(key, choice->fallback);
    return choice->values.contains(value) ? value : choice->fallback;
}

void LockClockConfig::write(const QString &key, const QString &value)
{
    const Choice *choice = find(key);
    if (!choice || !choice->values.contains(value) || value == read(key)) {
        return;
    }
    m_config->group(u"LockClock"_s).writeEntry(key, value, KConfig::Notify);
    m_config->sync();
    // The lock screen reads these as config.Clock<Key>.
    m_locker->group(u"Greeter"_s).group(u"LnF"_s).group(u"General"_s).writeEntry(u"Clock"_s + key, value);
    m_locker->sync();
    m_pending.insert(u"Clock"_s + key, value);
    runHelper();
    Q_EMIT changed();
}

// One helper run at a time; changes made while it runs go in the next run.
// Without the helper (a system without the login screen theme) the lock
// screen still follows.
void LockClockConfig::runHelper()
{
    if (m_process || m_pending.isEmpty() || !QFileInfo::exists(helperPath)
        || QStandardPaths::findExecutable(u"pkexec"_s).isEmpty()) {
        return;
    }
    QStringList arguments{helperPath, u"clock"_s};
    for (auto it = m_pending.cbegin(); it != m_pending.cend(); ++it) {
        arguments << it.key() + u'=' + it.value();
    }
    m_pending.clear();
    m_process = new QProcess(this);
    connect(m_process, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        if (status != QProcess::NormalExit || code != 0) {
            qWarning() << "The login screen clock was not changed:" << m_process->readAllStandardError().trimmed();
        }
        m_process->deleteLater();
        m_process = nullptr;
        runHelper();
    });
    m_process->start(u"pkexec"_s, arguments);
}

QString LockClockConfig::style() const { return read(u"Style"_s); }
void LockClockConfig::setStyle(const QString &value) { write(u"Style"_s, value); }
QString LockClockConfig::color() const { return read(u"Color"_s); }
void LockClockConfig::setColor(const QString &value) { write(u"Color"_s, value); }
QString LockClockConfig::position() const { return read(u"Position"_s); }
void LockClockConfig::setPosition(const QString &value) { write(u"Position"_s, value); }
QString LockClockConfig::hour12() const { return read(u"Hour12"_s); }
void LockClockConfig::setHour12(const QString &value) { write(u"Hour12"_s, value); }
bool LockClockConfig::seconds() const { return read(u"Seconds"_s) == u"true"_s; }
void LockClockConfig::setSeconds(bool value) { write(u"Seconds"_s, value ? u"true"_s : u"false"_s); }
bool LockClockConfig::dateBelow() const { return read(u"DateBelow"_s) == u"true"_s; }
void LockClockConfig::setDateBelow(bool value) { write(u"DateBelow"_s, value ? u"true"_s : u"false"_s); }
