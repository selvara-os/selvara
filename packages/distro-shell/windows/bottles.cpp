/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "bottles.h"

#include <KFormat>
#include <KLocalizedString>

#include <QDebug>
#include <QFileInfo>
#include <QDBusInterface>
#include <QDBusVariant>
#include <QProcess>
#include <QUrl>

#include <netdb.h>
#include <QStandardPaths>
#include <QThread>

#include <flatpak.h>
#include <gio/gio.h>

#include <algorithm>
#include <functional>

using namespace Qt::StringLiterals;

namespace Bottles
{
int overallPercent(int done, int operations, int percent)
{
    const int count = std::max(1, operations);
    const int overall = (std::clamp(done, 0, count) * 100 + std::clamp(percent, 0, 100)) / count;
    return std::clamp(overall, 0, 100);
}

int percentOfBytes(qint64 downloaded, qint64 total)
{
    if (total <= 0) {
        return -1;
    }
    return int(std::clamp<qint64>(downloaded * 100 / total, 0, 100));
}

Failure refineFailure(Failure kind, const QString &detail)
{
    if (kind != Failure::Other && kind != Failure::NotFound) {
        return kind;
    }
    // Downloads come back as plain failures with the message of libcurl.
    static const QStringList network = {u"resolve host"_s, u"resolve hostname"_s, u"resolve proxy"_s, u"connect to"_s, u"Timeout was reached"_s,
                                        u"Network is unreachable"_s, u"Network is down"_s, u"No route to host"_s, u"Could not connect"_s,
                                        u"Temporary failure in name resolution"_s, u"Name or service not known"_s, u"Could not resolve"_s,
                                        u"Failed to resolve"_s, u"Connection refused"_s, u"Connection timed out"_s};
    static const QStringList refused = {u"not allowed for user"_s, u"Not authorized"_s, u"authentication"_s};
    for (const QString &text : network) {
        if (detail.contains(text, Qt::CaseInsensitive)) {
            return Failure::Network;
        }
    }
    if (kind == Failure::NotFound) {
        return kind;
    }
    for (const QString &text : refused) {
        if (detail.contains(text, Qt::CaseInsensitive)) {
            return Failure::NotAllowed;
        }
    }
    if (detail.contains(u"No space left"_s, Qt::CaseInsensitive)) {
        return Failure::NoSpace;
    }
    return kind;
}

QString failureMessage(Failure failure)
{
    switch (failure) {
    case Failure::Network:
        return i18nc("@info", "There is no internet connection, so Bottles could not be downloaded. Connect the computer, then try again.");
    case Failure::NoSpace:
        return i18nc("@info", "There is not enough free space to install Bottles. Free some space, then try again.");
    case Failure::NotAllowed:
        return i18nc("@info", "Bottles was not installed because the installation was not allowed. Try again and enter your password when asked.");
    case Failure::NotFound:
        return i18nc("@info", "Bottles could not be found on Flathub, or Flathub is not set up on this computer. Open the Store once to set it up, then try again.");
    case Failure::Other:
        return i18nc("@info", "Bottles could not be installed. Nothing was changed. Try again in a few minutes.");
    case Failure::Cancelled:
    case Failure::None:
        break;
    }
    return {};
}

Command openCommand(bool flatpak, const QString &file)
{
    // TODO(verify): Bottles starts a program from the command line with
    // -e/--executable (its frontend's argument parser); not run here, the
    // test has a stand-in that records its arguments.
    if (flatpak) {
        return {u"flatpak"_s, {u"run"_s, QString::fromLatin1(appId), u"-e"_s, file}};
    }
    return {u"bottles"_s, {u"-e"_s, file}};
}
}

namespace
{
using Bottles::Failure;

QString fromUtf8(const char *text)
{
    return text ? QString::fromUtf8(text) : QString();
}

Failure failureOf(const GError *error, QString *detail)
{
    if (!error) {
        return Failure::Other;
    }
    *detail = fromUtf8(error->message);
    Failure kind = Failure::Other;
    if (error->domain == FLATPAK_ERROR) {
        switch (error->code) {
        case FLATPAK_ERROR_OUT_OF_SPACE:
            kind = Failure::NoSpace;
            break;
        case FLATPAK_ERROR_PERMISSION_DENIED:
        case FLATPAK_ERROR_NOT_AUTHORIZED:
        case FLATPAK_ERROR_AUTHENTICATION_FAILED:
            kind = Failure::NotAllowed;
            break;
        case FLATPAK_ERROR_REF_NOT_FOUND:
        case FLATPAK_ERROR_REMOTE_NOT_FOUND:
        case FLATPAK_ERROR_RUNTIME_NOT_FOUND:
            kind = Failure::NotFound;
            break;
        default:
            break;
        }
    } else if (error->domain == G_IO_ERROR) {
        switch (error->code) {
        case G_IO_ERROR_CANCELLED:
            kind = Failure::Cancelled;
            break;
        case G_IO_ERROR_NO_SPACE:
            kind = Failure::NoSpace;
            break;
        case G_IO_ERROR_PERMISSION_DENIED:
            kind = Failure::NotAllowed;
            break;
        case G_IO_ERROR_HOST_NOT_FOUND:
        case G_IO_ERROR_HOST_UNREACHABLE:
        case G_IO_ERROR_NETWORK_UNREACHABLE:
        case G_IO_ERROR_TIMED_OUT:
        case G_IO_ERROR_CONNECTION_REFUSED:
        case G_IO_ERROR_NOT_CONNECTED:
            kind = Failure::Network;
            break;
        default:
            break;
        }
    } else if (error->domain == G_RESOLVER_ERROR) {
        kind = Failure::Network;
    } else if (error->domain == G_DBUS_ERROR && (error->code == G_DBUS_ERROR_ACCESS_DENIED || error->code == G_DBUS_ERROR_AUTH_FAILED)) {
        kind = Failure::NotAllowed;
    }
    return Bottles::refineFailure(kind, *detail);
}

// The system installations and the user's: the caller unrefs each.
QList<FlatpakInstallation *> installations()
{
    QList<FlatpakInstallation *> list;
    GError *error = nullptr;
    if (GPtrArray *system = flatpak_get_system_installations(nullptr, &error)) {
        for (guint i = 0; i < system->len; ++i) {
            list.append(FLATPAK_INSTALLATION(g_object_ref(g_ptr_array_index(system, i))));
        }
        g_ptr_array_unref(system);
    }
    g_clear_error(&error);
    if (FlatpakInstallation *user = flatpak_installation_new_user(nullptr, &error)) {
        list.append(user);
    }
    g_clear_error(&error);
    return list;
}

bool hasBottles(FlatpakInstallation *inst)
{
    GError *error = nullptr;
    bool found = false;
    if (GPtrArray *refs = flatpak_installation_list_installed_refs_by_kind(inst, FLATPAK_REF_KIND_APP, nullptr, &error)) {
        for (guint i = 0; i < refs->len && !found; ++i) {
            found = fromUtf8(flatpak_ref_get_name(FLATPAK_REF(g_ptr_array_index(refs, i)))) == QLatin1String(Bottles::appId);
        }
        g_ptr_array_unref(refs);
    }
    g_clear_error(&error);
    return found;
}

bool hasFlathub(FlatpakInstallation *inst)
{
    GError *error = nullptr;
    bool found = false;
    if (GPtrArray *remotes = flatpak_installation_list_remotes(inst, nullptr, &error)) {
        for (guint i = 0; i < remotes->len && !found; ++i) {
            auto remote = FLATPAK_REMOTE(g_ptr_array_index(remotes, i));
            found = !flatpak_remote_get_disabled(remote) && fromUtf8(flatpak_remote_get_name(remote)) == u"flathub"_s;
        }
        g_ptr_array_unref(remotes);
    }
    g_clear_error(&error);
    return found;
}

// What the transaction reports while it runs.
struct Run {
    std::function<void(int, qint64, qint64, int, int)> report;
    QList<qint64> sizes;
    qint64 total = 0;
    qint64 completed = 0;
    int index = -1;
    GError *error = nullptr;
};

void reportRun(Run *run, int percent)
{
    const int steps = std::max(1, int(run->sizes.size()));
    const qint64 current = run->index >= 0 && run->index < run->sizes.size() ? run->sizes.at(run->index) : 0;
    const qint64 downloaded = run->completed + current * std::clamp(percent, 0, 100) / 100;
    int overall = Bottles::percentOfBytes(downloaded, run->total);
    if (overall < 0) {
        overall = Bottles::overallPercent(std::max(0, run->index), steps, percent);
    }
    run->report(overall, downloaded, run->total, std::clamp(run->index + 1, 1, steps), steps);
}

void onProgressChanged(FlatpakTransactionProgress *progress, gpointer data)
{
    reportRun(static_cast<Run *>(data), flatpak_transaction_progress_get_progress(progress));
}

void onNewOperation(FlatpakTransaction *, FlatpakTransactionOperation *, FlatpakTransactionProgress *progress, gpointer data)
{
    auto run = static_cast<Run *>(data);
    ++run->index;
    flatpak_transaction_progress_set_update_frequency(progress, 150);
    g_signal_connect(progress, "changed", G_CALLBACK(onProgressChanged), data);
    reportRun(run, 0);
}

void onOperationDone(FlatpakTransaction *, FlatpakTransactionOperation *, const char *, int, gpointer data)
{
    auto run = static_cast<Run *>(data);
    if (run->index >= 0 && run->index < run->sizes.size()) {
        run->completed += run->sizes.at(run->index);
    }
    reportRun(run, 0);
}

gboolean onOperationError(FlatpakTransaction *, FlatpakTransactionOperation *, const GError *error, int details, gpointer data)
{
    auto run = static_cast<Run *>(data);
    // A related part that is not essential (a translation) may fail.
    if (details & FLATPAK_TRANSACTION_ERROR_DETAILS_NON_FATAL) {
        return TRUE;
    }
    if (error->domain == FLATPAK_ERROR && error->code == FLATPAK_ERROR_ALREADY_INSTALLED) {
        return TRUE;
    }
    if (!run->error) {
        run->error = g_error_copy(error);
    }
    return FALSE;
}

gboolean onReady(FlatpakTransaction *transaction, gpointer data)
{
    auto run = static_cast<Run *>(data);
    GList *operations = flatpak_transaction_get_operations(transaction);
    run->sizes.clear();
    run->total = 0;
    for (GList *it = operations; it; it = it->next) {
        const qint64 size = qint64(flatpak_transaction_operation_get_download_size(FLATPAK_TRANSACTION_OPERATION(it->data)));
        run->sizes.append(size);
        run->total += size;
    }
    g_list_free_full(operations, g_object_unref);
    return TRUE;
}

// Never adds a remote on its own, and takes the first remote for a runtime.
gboolean onAddNewRemote(FlatpakTransaction *, int, const char *, const char *, const char *, gpointer)
{
    return FALSE;
}

int onChooseRemote(FlatpakTransaction *, const char *, const char *, const char *const *, gpointer)
{
    return 0;
}

// Whether the computer can reach the host Flathub lives on, asked of the
// name service only: no request leaves the computer for Flathub itself, and a
// name that does not resolve is no network for what we are about to do.
//
// This has to be asked *before* the install: without a network libflatpak
// cannot refresh the remote's list of apps, and its answer to a missing entry
// is "No such ref ... in remote flathub", which is the sentence the tester
// saw. That sentence is about an app, not about a computer with no internet,
// so it says the wrong thing to the person reading it.
bool remoteReachable(const QList<FlatpakInstallation *> &installations, QString *detail)
{
    // What the computer itself says about its connection, which is the only
    // thing that can tell "this computer has no internet" from "this app is
    // not in the list". NetworkManager keeps the answer, and reading it sends
    // nothing anywhere.
    QDBusInterface properties(u"org.freedesktop.NetworkManager"_s,
                              u"/org/freedesktop/NetworkManager"_s,
                              u"org.freedesktop.DBus.Properties"_s,
                              QDBusConnection::systemBus());
    const QDBusMessage reply = properties.call(u"Get"_s, u"org.freedesktop.NetworkManager"_s, u"Connectivity"_s);
    if (reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()) {
        const uint connectivity = reply.arguments().at(0).value<QDBusVariant>().variant().toUInt();
        // 0 unknown, 1 none, 2 portal, 3 limited, 4 full.
        if (connectivity == 1 || connectivity == 2) {
            *detail = u"the computer says it is not connected (NetworkManager %1)"_s.arg(connectivity);
            return false;
        }
    }
    QString host;
    for (FlatpakInstallation *inst : installations) {
        g_autoptr(GError) error = nullptr;
        g_autoptr(GPtrArray) remotes = flatpak_installation_list_remotes(inst, nullptr, &error);
        if (!remotes) {
            continue;
        }
        for (guint i = 0; i < remotes->len && host.isEmpty(); ++i) {
            auto *remote = FLATPAK_REMOTE(g_ptr_array_index(remotes, i));
            if (QLatin1String(flatpak_remote_get_name(remote)) != QLatin1String("flathub")) {
                continue;
            }
            const QString url = QString::fromUtf8(flatpak_remote_get_url(remote));
            host = QUrl(url).host();
        }
        if (!host.isEmpty()) {
            break;
        }
    }
    if (host.isEmpty()) {
        return true; // nothing to ask about: let Flatpak say what it thinks
    }
    // The name service is asked directly: no request about Flathub leaves the
    // computer, and the answer is the same one Flatpak would get.
    struct addrinfo hints = {};
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    hints.ai_flags = AI_ADDRCONFIG;
    struct addrinfo *answer = nullptr;
    const int status = getaddrinfo(host.toUtf8().constData(), nullptr, &hints, &answer);
    if (answer) {
        freeaddrinfo(answer);
    }
    if (status != 0) {
        *detail = u"the name of the Flathub server does not resolve (%1: %2)"_s.arg(host, QString::fromUtf8(gai_strerror(status)));
        return false;
    }
    return true;
}

// Installs Bottles from Flathub into the first installation (the system's,
// then the user's) that has the Flathub remote. Returns the kind of failure.
Failure installBottles(GCancellable *cancellable, Run *run, QString *detail)
{
    const QList<FlatpakInstallation *> all = installations();
    FlatpakInstallation *target = nullptr;
    for (FlatpakInstallation *inst : all) {
        if (!target && hasFlathub(inst)) {
            target = inst;
        }
    }
    Failure result = Failure::None;
    if (!target) {
        *detail = u"no Flathub remote in any Flatpak installation"_s;
        result = Failure::NotFound;
    } else if (!remoteReachable(all, detail)) {
        result = Failure::Network;
    } else {
        GError *error = nullptr;
        FlatpakTransaction *transaction = flatpak_transaction_new_for_installation(target, cancellable, &error);
        bool ok = transaction != nullptr;
        if (ok) {
            flatpak_transaction_add_default_dependency_sources(transaction);
            const QByteArray ref = u"app/%1/%2/stable"_s.arg(QLatin1String(Bottles::appId), fromUtf8(flatpak_get_default_arch())).toUtf8();
            ok = flatpak_transaction_add_install(transaction, "flathub", ref.constData(), nullptr, &error);
        }
        if (ok) {
            g_signal_connect(transaction, "new-operation", G_CALLBACK(onNewOperation), run);
            g_signal_connect(transaction, "operation-done", G_CALLBACK(onOperationDone), run);
            g_signal_connect(transaction, "operation-error", G_CALLBACK(onOperationError), run);
            g_signal_connect(transaction, "ready", G_CALLBACK(onReady), run);
            g_signal_connect(transaction, "add-new-remote", G_CALLBACK(onAddNewRemote), run);
            g_signal_connect(transaction, "choose-remote-for-ref", G_CALLBACK(onChooseRemote), run);
            ok = flatpak_transaction_run(transaction, cancellable, &error);
        }
        if (!ok) {
            // The error of the operation says more than "aborted".
            result = failureOf(run->error ? run->error : error, detail);
            if (g_cancellable_is_cancelled(cancellable)) {
                result = Failure::Cancelled;
            }
        }
        g_clear_error(&error);
        if (transaction) {
            g_signal_handlers_disconnect_by_data(transaction, run);
            g_object_unref(transaction);
        }
    }
    g_clear_error(&run->error);
    for (FlatpakInstallation *inst : all) {
        g_object_unref(inst);
    }
    return result;
}
}

BottlesInstaller::BottlesInstaller(QObject *parent)
    : QObject(parent)
{
    refresh();
}

BottlesInstaller::~BottlesInstaller()
{
    cancel();
    // The worker is a child thread: wait for it so that nothing runs on.
    const auto threads = findChildren<QThread *>();
    for (QThread *thread : threads) {
        thread->wait();
    }
}

QString BottlesInstaller::state() const
{
    return m_state;
}

int BottlesInstaller::progress() const
{
    return m_progress;
}

QString BottlesInstaller::step() const
{
    return m_step;
}

QString BottlesInstaller::sizes() const
{
    return m_sizes;
}

QString BottlesInstaller::error() const
{
    return m_error;
}

QString BottlesInstaller::details() const
{
    return m_details;
}

void BottlesInstaller::setState(const QString &state)
{
    m_state = state;
    // The journal says what the dialog is doing (support, and the VM test).
    qInfo().noquote() << "bottles: state" << state << (m_flatpak ? "(flatpak)" : "") << (m_error.isEmpty() ? QString() : u"error: "_s + m_error) << (m_details.isEmpty() ? QString() : u"details: "_s + m_details);
    Q_EMIT changed();
}

void BottlesInstaller::refresh()
{
    if (m_running) {
        return;
    }
    bool flatpak = false;
    const QList<FlatpakInstallation *> all = installations();
    for (FlatpakInstallation *inst : all) {
        flatpak = flatpak || hasBottles(inst);
        g_object_unref(inst);
    }
    // Bottles as a program of the system (a .deb).
    const bool system = !QStandardPaths::findExecutable(u"bottles"_s, {u"/usr/bin"_s, u"/usr/local/bin"_s}).isEmpty();
    m_flatpak = flatpak;
    m_error.clear();
    m_details.clear();
    m_progress = -1;
    m_step.clear();
    m_sizes.clear();
    setState(flatpak || system ? u"installed"_s : u"missing"_s);
}

void BottlesInstaller::install()
{
    if (m_running || m_state == u"installed"_s) {
        return;
    }
    m_running = true;
    m_error.clear();
    m_details.clear();
    m_progress = -1;
    m_step.clear();
    m_sizes.clear();
    setState(u"installing"_s);

    GCancellable *cancellable = g_cancellable_new();
    m_cancellable.store(cancellable);
    QThread *thread = QThread::create([this, cancellable] {
        Run run;
        run.report = [this](int percent, qint64 downloaded, qint64 total, int step, int steps) {
            QMetaObject::invokeMethod(this, [this, percent, downloaded, total, step, steps] { onProgress(percent, downloaded, total, step, steps); }, Qt::QueuedConnection);
        };
        QString detail;
        const Failure failure = installBottles(cancellable, &run, &detail);
        QMetaObject::invokeMethod(this, [this, failure, detail] { onFinished(int(failure), detail); }, Qt::QueuedConnection);
    });
    thread->setParent(this);
    connect(thread, &QThread::finished, thread, &QObject::deleteLater);
    thread->start();
}

void BottlesInstaller::cancel()
{
    if (void *cancellable = m_cancellable.load()) {
        g_cancellable_cancel(static_cast<GCancellable *>(cancellable));
    }
}

void BottlesInstaller::onProgress(int percent, qint64 downloaded, qint64 total, int step, int steps)
{
    if (m_state != u"installing"_s) {
        return;
    }
    if (percent / 10 != m_progress / 10) {
        qInfo().noquote() << "bottles: progress" << percent << "percent" << downloaded << "of" << total << "bytes, step" << step << "of" << steps;
    }
    m_progress = percent;
    m_step = i18nc("@info the step of an installation, %1 and %2 are numbers", "Installing… step %1 of %2", step, steps);
    m_sizes = total > 0 ? i18nc("@info %1 is a size downloaded so far, %2 the whole size", "%1 of %2", KFormat().formatByteSize(double(downloaded)), KFormat().formatByteSize(double(total))) : QString();
    Q_EMIT changed();
}

void BottlesInstaller::onFinished(int failureCode, const QString &details)
{
    const auto failure = Failure(failureCode);
    if (void *cancellable = m_cancellable.exchange(nullptr)) {
        g_object_unref(static_cast<GCancellable *>(cancellable));
    }
    m_running = false;
    m_details = details;
    if (failure == Failure::None) {
        refresh();
        if (m_state != u"installed"_s) {
            // The transaction ended and Bottles is not there: say so.
            m_error = Bottles::failureMessage(Failure::Other);
            setState(u"failed"_s);
        }
        return;
    }
    if (failure == Failure::Cancelled) {
        // Back to the question; the transaction deployed nothing.
        refresh();
        return;
    }
    m_error = Bottles::failureMessage(failure);
    m_progress = -1;
    setState(u"failed"_s);
}

bool BottlesInstaller::openWith(const QString &file)
{
    const Bottles::Command command = Bottles::openCommand(m_flatpak, file);
    return QProcess::startDetached(command.program, command.arguments, QFileInfo(file).absolutePath());
}
