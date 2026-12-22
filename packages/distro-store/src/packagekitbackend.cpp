// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "packagekitbackend.h"

#include <Daemon>
#include <Details>
#include <Transaction>

#include <QDBusConnection>
#include <QDBusConnectionInterface>

using namespace Qt::StringLiterals;
using PackageKit::Daemon;
using PackageKit::Transaction;

namespace
{
Failure failureOf(Transaction::Error error, const QString &details)
{
    Failure failure;
    failure.detail = details;
    switch (error) {
    case Transaction::ErrorNoNetwork:
    case Transaction::ErrorRepoNotAvailable:
    case Transaction::ErrorPackageDownloadFailed:
    case Transaction::ErrorNoCache:
        failure.kind = Failure::Network;
        break;
    case Transaction::ErrorNoSpaceOnDevice:
        failure.kind = Failure::NoSpace;
        break;
    case Transaction::ErrorNotAuthorized:
        failure.kind = Failure::NotAllowed;
        break;
    case Transaction::ErrorTransactionCancelled:
        failure.kind = Failure::Cancelled;
        break;
    case Transaction::ErrorPackageNotFound:
    case Transaction::ErrorPackageIdInvalid:
        failure.kind = Failure::NotFound;
        break;
    case Transaction::ErrorCannotGetLock:
    case Transaction::ErrorLockRequired:
    case Transaction::ErrorFailedInitialization:
        failure.kind = Failure::Busy;
        break;
    case Transaction::ErrorDepResolutionFailed:
    case Transaction::ErrorCannotRemoveSystemPackage:
        failure.kind = Failure::Needed;
        break;
    default:
        failure.kind = Failure::Other;
        break;
    }
    return failure;
}
}

PackageKitBackend::PackageKitBackend(QObject *parent)
    : QObject(parent)
{
    // What the user starts here may need a password: without this hint the
    // service refuses at once instead of asking for it.
    Daemon::setHints(u"interactive=true"_s);
}

bool PackageKitBackend::available() const
{
    // The service starts on request; it is there when it can be started.
    QDBusConnectionInterface *bus = QDBusConnection::systemBus().interface();
    if (!bus) {
        return false;
    }
    const QString service = u"org.freedesktop.PackageKit"_s;
    return bus->isServiceRegistered(service) || bus->activatableServiceNames().value().contains(service);
}

bool PackageKitBackend::isOurs(const QString &id)
{
    // The last field names where the version comes from ("installed:" and
    // the origin of the lists, e.g. "@DISTRO_ID@-canopy-main").
    return Transaction::packageData(id).contains(u"@DISTRO_ID@"_s, Qt::CaseInsensitive);
}

void PackageKitBackend::watch(Transaction *transaction, const Progress &progress, const Done &done, const QString &name)
{
    auto failure = std::make_shared<Failure>();
    if (!name.isEmpty()) {
        m_running.insert(name, transaction);
    }
    if (progress) {
        connect(transaction, &Transaction::percentageChanged, this, [transaction, progress] {
            const uint percent = transaction->percentage();
            // 101 means "not known".
            progress(percent > 100 ? -1 : int(percent), transaction->allowCancel());
        });
    }
    connect(transaction, &Transaction::errorCode, this, [failure](Transaction::Error error, const QString &details) {
        *failure = failureOf(error, details);
    });
    connect(transaction, &Transaction::finished, this, [this, failure, done, name](Transaction::Exit status, uint) {
        if (!name.isEmpty()) {
            m_running.remove(name);
        }
        if (status == Transaction::ExitSuccess) {
            done(true, Failure());
            return;
        }
        if (status == Transaction::ExitCancelled || status == Transaction::ExitCancelledPriority) {
            failure->kind = Failure::Cancelled;
        } else if (status == Transaction::ExitEulaRequired || status == Transaction::ExitMediaChangeRequired || status == Transaction::ExitKeyRequired) {
            failure->kind = Failure::Other;
        } else if (failure->kind == Failure::None) {
            failure->kind = Failure::Other;
        }
        done(false, *failure);
    });
}

void PackageKitBackend::installed(const std::function<void(const Installed &, const Failure &)> &done)
{
    auto result = std::make_shared<Installed>();
    Transaction *transaction = Daemon::getPackages(Transaction::FilterInstalled);
    connect(transaction, &Transaction::package, this, [result](Transaction::Info, const QString &id, const QString &) {
        result->ids.insert(Transaction::packageName(id), id);
    });
    watch(transaction, {}, [result, done](bool, const Failure &failure) {
        done(*result, failure);
    });
}

void PackageKitBackend::refresh(const Done &done)
{
    watch(Daemon::refreshCache(false), {}, done);
}

void PackageKitBackend::install(const QString &name, const Progress &progress, const Done &done)
{
    auto found = std::make_shared<QString>();
    Transaction *resolve = Daemon::resolve(name, Transaction::FilterNotInstalled | Transaction::FilterArch | Transaction::FilterNewest);
    connect(resolve, &Transaction::package, this, [found](Transaction::Info, const QString &id, const QString &) {
        if (found->isEmpty()) {
            *found = id;
        }
    });
    watch(resolve, {}, [this, found, name, progress, done](bool ok, const Failure &failure) {
        if (!ok || found->isEmpty()) {
            Failure missing = failure;
            if (ok) {
                missing.kind = Failure::NotFound;
            }
            done(false, missing);
            return;
        }
        watch(Daemon::installPackage(*found), progress, done, name);
    });
}

void PackageKitBackend::installFile(const QString &path, const Progress &progress, const Done &done)
{
    watch(Daemon::installFiles({path}, Transaction::TransactionFlagNone), progress, done, path);
}

void PackageKitBackend::offered(const QString &name, const QString &version, const std::function<void(bool, const Failure &)> &done)
{
    auto found = std::make_shared<bool>(false);
    Transaction *transaction = Daemon::resolve(name, Transaction::FilterNone);
    connect(transaction, &Transaction::package, this, [found, version](Transaction::Info info, const QString &id, const QString &) {
        // The copy that is installed from a file says "installed" and
        // nothing else; one from the sources names where it comes from.
        const QString data = Transaction::packageData(id);
        const bool fromSources = info != Transaction::InfoInstalled || (!data.isEmpty() && data != u"installed"_s && data != u"local"_s);
        if (fromSources && Transaction::packageVersion(id).startsWith(version)) {
            *found = true;
        }
    });
    watch(transaction, {}, [found, done](bool, const Failure &failure) {
        done(*found, failure);
    });
}

void PackageKitBackend::remove(const QString &id, const Progress &progress, const Done &done)
{
    // Dependencies are not removed with it: if other apps need it, the
    // service refuses and the Store says so. What only this app needed
    // goes with it.
    watch(Daemon::removePackage(id, false, true), progress, done, Transaction::packageName(id));
}

void PackageKitBackend::updates(const std::function<void(const QList<Update> &, const Failure &)> &done)
{
    auto result = std::make_shared<QList<Update>>();
    Transaction *transaction = Daemon::getUpdates();
    connect(transaction, &Transaction::package, this, [result](Transaction::Info info, const QString &id, const QString &summary) {
        if (info == Transaction::InfoBlocked) {
            return;
        }
        result->append({id, Transaction::packageName(id), summary, Transaction::packageVersion(id)});
    });
    watch(transaction, {}, [result, done](bool, const Failure &failure) {
        done(*result, failure);
    });
}

void PackageKitBackend::update(const QStringList &ids, const Progress &progress, const Done &done)
{
    watch(Daemon::updatePackages(ids), progress, done, u"\nsystem"_s);
}

void PackageKitBackend::details(const QString &name, const std::function<void(const Details &, const Failure &)> &done)
{
    auto id = std::make_shared<QString>();
    Transaction *resolve = Daemon::resolve(name, Transaction::FilterArch | Transaction::FilterNewest);
    connect(resolve, &Transaction::package, this, [id](Transaction::Info, const QString &packageId, const QString &) {
        if (id->isEmpty()) {
            *id = packageId;
        }
    });
    watch(resolve, {}, [this, id, done](bool ok, const Failure &failure) {
        if (!ok || id->isEmpty()) {
            done(Details(), failure);
            return;
        }
        auto details = std::make_shared<Details>();
        details->id = *id;
        Transaction *transaction = Daemon::getDetails(*id);
        connect(transaction, &Transaction::details, this, [details](const PackageKit::Details &values) {
            details->size = qint64(values.size());
            details->license = values.license();
        });
        watch(transaction, {}, [details, done](bool, const Failure &failure) {
            done(*details, failure);
        });
    });
}

void PackageKitBackend::cancel(const QString &name)
{
    if (Transaction *transaction = m_running.value(name)) {
        transaction->cancel();
    }
}
