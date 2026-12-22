// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "installnow.h"

#include <PackageKit/Daemon>

#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QStandardPaths>

#include <memory>

using namespace Qt::StringLiterals;
using PackageKit::Daemon;
using PackageKit::Transaction;

namespace
{
const QString ringsHelper = u"/usr/libexec/@DISTRO_ID@/rings"_s;
// Where Debian's update tools say that a restart is due.
const QString rebootRequiredFile = u"/run/reboot-required"_s;
// The exit status of the rings helper when Rings are not possible here.
constexpr int ringsNotPossible = 3;
}

InstallNow::InstallNow(QObject *parent)
    : QObject(parent)
{
}

bool InstallNow::running() const
{
    return m_running;
}

void InstallNow::start(const QStringList &ids, const QString &ringNote)
{
    if (m_running || ids.isEmpty()) {
        return;
    }
    m_running = true;
    m_ringMade = false;
    makeRing(ids, ringNote);
}

void InstallNow::makeRing(const QStringList &ids, const QString &ringNote)
{
    Q_EMIT stageChanged(u"ring"_s);
    if (!QFileInfo(ringsHelper).isExecutable() || QStandardPaths::findExecutable(u"pkexec"_s).isEmpty()) {
        // Without the helper there are no Rings on this system at all.
        install(ids);
        return;
    }
    auto process = new QProcess(this);
    process->setProcessChannelMode(QProcess::MergedChannels);
    connect(process, &QProcess::finished, this, [this, process, ids](int exitCode, QProcess::ExitStatus status) {
        process->deleteLater();
        const QString output = QString::fromUtf8(process->readAllStandardOutput()).trimmed();
        if (status == QProcess::NormalExit && exitCode == 0) {
            m_ringMade = true;
            install(ids);
        } else if (status == QProcess::NormalExit && exitCode == ringsNotPossible) {
            install(ids);
        } else {
            m_running = false;
            Q_EMIT ringFailed(u"rings take manual: exit "_s + QString::number(status == QProcess::NormalExit ? exitCode : -1) + u"\n"_s + output);
        }
    });
    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            process->deleteLater();
            m_running = false;
            Q_EMIT ringFailed(u"rings take manual: "_s + process->errorString());
        }
    });
    // "manual" is the one kind a Ring made on request through pkexec has;
    // it needs no password from the person at the computer.
    process->start(u"pkexec"_s, {ringsHelper, u"take"_s, u"manual"_s, ringNote});
}

void InstallNow::install(const QStringList &ids)
{
    Q_EMIT stageChanged(u"installing"_s);
    // PackageKit asks polkit for the administrator's password only for an
    // interactive transaction; without this hint the request was refused at
    // once and no password dialog ever appeared (Nightly 3 RC2).
    Daemon::setHints(QStringList{u"interactive=true"_s});
    Transaction *transaction = Daemon::updatePackages(ids, Transaction::TransactionFlagOnlyTrusted);
    auto restart = std::make_shared<bool>(false);
    auto changed = std::make_shared<bool>(false);
    auto failure = std::make_shared<std::pair<bool, std::pair<Transaction::Error, QString>>>();
    connect(transaction, &Transaction::percentageChanged, this, [this, transaction] {
        const uint percent = transaction->percentage();
        Q_EMIT progress(percent > 100 ? -1 : int(percent));
    });
    // Download is over and the packages are being installed: from here an
    // error can leave the system between two versions.
    connect(transaction, &Transaction::statusChanged, this, [transaction, changed] {
        switch (transaction->status()) {
        case Transaction::StatusInstall:
        case Transaction::StatusUpdate:
        case Transaction::StatusRemove:
        case Transaction::StatusCleanup:
            *changed = true;
            break;
        default:
            break;
        }
    });
    connect(transaction, &Transaction::requireRestart, this, [restart](Transaction::Restart type, const QString &) {
        if (type == Transaction::RestartSession || type == Transaction::RestartSystem || type == Transaction::RestartSecuritySession
            || type == Transaction::RestartSecuritySystem) {
            *restart = true;
        }
    });
    connect(transaction, &Transaction::errorCode, this, [failure](Transaction::Error error, const QString &details) {
        *failure = {true, {error, details}};
    });
    connect(transaction, &Transaction::finished, this, [this, restart, changed, failure](Transaction::Exit status) {
        m_running = false;
        if (status != Transaction::ExitSuccess || failure->first) {
            Q_EMIT failed(failure->second.first, failure->second.second, *changed);
            return;
        }
        Q_EMIT finished(*restart || QFile::exists(rebootRequiredFile));
    });
}
