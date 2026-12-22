// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "greetersupport.h"

#include <KConfig>
#include <KConfigGroup>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusReply>
#include <QDBusVariant>
#include <QProcess>
#include <QProcessEnvironment>
#include <QVariantMap>

using namespace Qt::StringLiterals;

namespace
{
const QString accountsService = u"org.freedesktop.Accounts"_s;
const QString loginService = u"org.freedesktop.login1"_s;
const QString loginPath = u"/org/freedesktop/login1"_s;
const QString loginManager = u"org.freedesktop.login1.Manager"_s;
const QString otherSystemHelper = u"/usr/libexec/@DISTRO_ID@/other-system"_s;

bool loginAllows(const QString &method)
{
    const auto message = QDBusMessage::createMethodCall(loginService, loginPath, loginManager, method);
    const QDBusReply<QString> reply = QDBusConnection::systemBus().call(message, QDBus::Block, 2000);
    return reply.isValid() && reply.value() == u"yes"_s;
}

void loginCall(const QString &method)
{
    auto message = QDBusMessage::createMethodCall(loginService, loginPath, loginManager, method);
    message.setArguments({false});
    QDBusConnection::systemBus().asyncCall(message);
}
}

GreeterSupport::GreeterSupport(QObject *parent)
    : QObject(parent)
{
    auto list = new QProcess(this);
    connect(list, &QProcess::finished, this, [this, list](int code, QProcess::ExitStatus status) {
        list->deleteLater();
        if (status != QProcess::NormalExit || code != 0) {
            return;
        }
        QVariantList systems;
        const QStringList lines = QString::fromUtf8(list->readAllStandardOutput()).split(u'\n', Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            const QStringList fields = line.split(u'\t');
            if (fields.size() == 3 && !fields.at(0).isEmpty() && !fields.at(2).trimmed().isEmpty()) {
                systems.append(QVariantMap{{u"id"_s, fields.at(0)}, {u"kind"_s, fields.at(1)}, {u"name"_s, fields.at(2).trimmed()}});
            }
        }
        if (!systems.isEmpty()) {
            m_otherSystems = systems;
            Q_EMIT otherSystemsChanged();
        }
    });
    connect(list, &QProcess::errorOccurred, list, [list](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            list->deleteLater();
        }
    });
    list->start(otherSystemHelper, {u"list"_s});
}

QVariantList GreeterSupport::otherSystems() const
{
    return m_otherSystems;
}

void GreeterSupport::prepareOtherSystem(const QString &id)
{
    auto process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process, id](int code, QProcess::ExitStatus status) {
        const QByteArray errors = process->readAllStandardError().trimmed();
        if (!errors.isEmpty()) {
            qWarning("other-system: %s", errors.constData());
        }
        process->deleteLater();
        Q_EMIT otherSystemPrepared(id, status == QProcess::NormalExit && code == 0);
    });
    connect(process, &QProcess::errorOccurred, this, [this, process, id](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            process->deleteLater();
            Q_EMIT otherSystemPrepared(id, false);
        }
    });
    // pkexec refuses a SHELL that /etc/shells does not list, and the login
    // manager's user has none (nologin).
    QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
    environment.insert(u"SHELL"_s, u"/bin/sh"_s);
    process->setProcessEnvironment(environment);
    process->start(u"pkexec"_s, {otherSystemHelper, u"restart-into"_s, id});
}

QString GreeterSupport::passwordHint(const QString &userName) const
{
    if (userName.isEmpty()) {
        return {};
    }
    auto find = QDBusMessage::createMethodCall(accountsService, u"/org/freedesktop/Accounts"_s, u"org.freedesktop.Accounts"_s, u"FindUserByName"_s);
    find.setArguments({userName});
    const QDBusReply<QDBusObjectPath> user = QDBusConnection::systemBus().call(find, QDBus::Block, 2000);
    if (!user.isValid()) {
        return {};
    }
    auto get = QDBusMessage::createMethodCall(accountsService, user.value().path(), u"org.freedesktop.DBus.Properties"_s, u"Get"_s);
    get.setArguments({u"org.freedesktop.Accounts.User"_s, u"PasswordHint"_s});
    const QDBusReply<QDBusVariant> hint = QDBusConnection::systemBus().call(get, QDBus::Block, 2000);
    return hint.isValid() ? hint.value().variant().toString().trimmed() : QString();
}

bool GreeterSupport::unlockNeedsPassword() const
{
    const KConfig config(u"kscreenlockerrc"_s);
    return config.group(u"Daemon"_s).readEntry("RequirePassword", true);
}

bool GreeterSupport::canReboot() const
{
    return loginAllows(u"CanReboot"_s);
}

bool GreeterSupport::canPowerOff() const
{
    return loginAllows(u"CanPowerOff"_s);
}

void GreeterSupport::reboot() const
{
    loginCall(u"Reboot"_s);
}

void GreeterSupport::powerOff() const
{
    loginCall(u"PowerOff"_s);
}
