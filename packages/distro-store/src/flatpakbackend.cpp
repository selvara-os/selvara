// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "flatpakbackend.h"

#include "glrefs.h"

#include <flatpak.h>
#include <gio/gio.h>

#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QSet>

using namespace Qt::StringLiterals;

namespace
{
QString fromUtf8(const char *text)
{
    return text ? QString::fromUtf8(text) : QString();
}

QString pathOf(GFile *file)
{
    if (!file) {
        return {};
    }
    char *path = g_file_get_path(file);
    const QString result = fromUtf8(path);
    g_free(path);
    return result;
}

Failure failureOf(const GError *error)
{
    Failure failure;
    if (!error) {
        return failure;
    }
    failure.detail = fromUtf8(error->message);
    failure.kind = Failure::Other;
    if (error->domain == FLATPAK_ERROR) {
        switch (error->code) {
        case FLATPAK_ERROR_OUT_OF_SPACE:
            failure.kind = Failure::NoSpace;
            break;
        case FLATPAK_ERROR_PERMISSION_DENIED:
        case FLATPAK_ERROR_NOT_AUTHORIZED:
        case FLATPAK_ERROR_AUTHENTICATION_FAILED:
            failure.kind = Failure::NotAllowed;
            break;
        case FLATPAK_ERROR_REF_NOT_FOUND:
        case FLATPAK_ERROR_REMOTE_NOT_FOUND:
        case FLATPAK_ERROR_RUNTIME_NOT_FOUND:
            failure.kind = Failure::NotFound;
            break;
        default:
            break;
        }
    } else if (error->domain == G_IO_ERROR) {
        switch (error->code) {
        case G_IO_ERROR_CANCELLED:
            failure.kind = Failure::Cancelled;
            break;
        case G_IO_ERROR_NO_SPACE:
            failure.kind = Failure::NoSpace;
            break;
        case G_IO_ERROR_PERMISSION_DENIED:
            failure.kind = Failure::NotAllowed;
            break;
        case G_IO_ERROR_HOST_NOT_FOUND:
        case G_IO_ERROR_HOST_UNREACHABLE:
        case G_IO_ERROR_NETWORK_UNREACHABLE:
        case G_IO_ERROR_TIMED_OUT:
        case G_IO_ERROR_CONNECTION_REFUSED:
        case G_IO_ERROR_NOT_CONNECTED:
            failure.kind = Failure::Network;
            break;
        default:
            break;
        }
    } else if (error->domain == G_RESOLVER_ERROR) {
        failure.kind = Failure::Network;
    } else if (error->domain == G_DBUS_ERROR && (error->code == G_DBUS_ERROR_ACCESS_DENIED || error->code == G_DBUS_ERROR_AUTH_FAILED)) {
        failure.kind = Failure::NotAllowed;
    }
    if (failure.kind == Failure::Other) {
        // Downloads go through libcurl and come back as plain failures
        // with its message; the system helper refuses with a message too.
        static const QStringList network = {u"resolve host"_s, u"resolve proxy"_s, u"connect to"_s, u"Timeout was reached"_s,
                                            u"Network is unreachable"_s, u"No route to host"_s, u"Could not connect"_s};
        static const QStringList refused = {u"not allowed for user"_s, u"Not authorized"_s, u"authentication"_s};
        for (const QString &text : network) {
            if (failure.detail.contains(text, Qt::CaseInsensitive)) {
                failure.kind = Failure::Network;
            }
        }
        for (const QString &text : refused) {
            if (failure.detail.contains(text, Qt::CaseInsensitive)) {
                failure.kind = Failure::NotAllowed;
            }
        }
        if (failure.detail.contains(u"No space left"_s, Qt::CaseInsensitive)) {
            failure.kind = Failure::NoSpace;
        }
    }
    return failure;
}

void setFailure(Failure *failure, const GError *error)
{
    if (failure) {
        *failure = failureOf(error);
    }
}

// The system installations and the user's, each with its "user" flag.
// The caller unrefs every installation.
QList<QPair<FlatpakInstallation *, bool>> installations()
{
    QList<QPair<FlatpakInstallation *, bool>> result;
    GError *error = nullptr;
    GPtrArray *system = flatpak_get_system_installations(nullptr, &error);
    if (system) {
        for (guint i = 0; i < system->len; ++i) {
            result.append({FLATPAK_INSTALLATION(g_object_ref(g_ptr_array_index(system, i))), false});
        }
        g_ptr_array_unref(system);
    }
    g_clear_error(&error);
    if (FlatpakInstallation *user = flatpak_installation_new_user(nullptr, &error)) {
        result.append({user, true});
    }
    g_clear_error(&error);
    return result;
}

void release(const QList<QPair<FlatpakInstallation *, bool>> &list)
{
    for (const auto &entry : list) {
        g_object_unref(entry.first);
    }
}

FlatpakInstallation *installation(bool user, GError **error)
{
    return user ? flatpak_installation_new_user(nullptr, error) : flatpak_installation_new_system(nullptr, error);
}

QString refString(FlatpakRef *ref)
{
    char *text = flatpak_ref_format_ref(ref);
    const QString result = fromUtf8(text);
    g_free(text);
    return result;
}
}

namespace Flatpak
{
QString defaultArch()
{
    return fromUtf8(flatpak_get_default_arch());
}

Snapshot snapshot()
{
    Snapshot result;
    const auto list = installations();
    if (list.isEmpty()) {
        result.error = u"no Flatpak installation"_s;
    }
    const char *arch = flatpak_get_default_arch();
    for (const auto &[inst, user] : list) {
        GError *error = nullptr;
        if (GPtrArray *remotes = flatpak_installation_list_remotes(inst, nullptr, &error)) {
            for (guint i = 0; i < remotes->len; ++i) {
                auto remote = FLATPAK_REMOTE(g_ptr_array_index(remotes, i));
                if (flatpak_remote_get_disabled(remote) || flatpak_remote_get_noenumerate(remote)) {
                    continue;
                }
                Remote entry;
                entry.name = fromUtf8(flatpak_remote_get_name(remote));
                char *title = flatpak_remote_get_title(remote);
                entry.title = fromUtf8(title);
                g_free(title);
                entry.user = user;
                GFile *dir = flatpak_remote_get_appstream_dir(remote, arch);
                entry.appstreamDir = pathOf(dir);
                g_clear_object(&dir);
                GFile *stamp = flatpak_remote_get_appstream_timestamp(remote, arch);
                const QFileInfo stampInfo(pathOf(stamp));
                g_clear_object(&stamp);
                if (stampInfo.exists()) {
                    entry.appstreamAge = stampInfo.lastModified().secsTo(QDateTime::currentDateTime());
                }
                result.remotes.append(entry);
            }
            g_ptr_array_unref(remotes);
        } else {
            result.error = fromUtf8(error->message);
        }
        g_clear_error(&error);

        if (GPtrArray *refs = flatpak_installation_list_installed_refs_by_kind(inst, FLATPAK_REF_KIND_APP, nullptr, &error)) {
            for (guint i = 0; i < refs->len; ++i) {
                auto ref = FLATPAK_INSTALLED_REF(g_ptr_array_index(refs, i));
                InstalledApp app;
                app.id = fromUtf8(flatpak_ref_get_name(FLATPAK_REF(ref)));
                app.ref = refString(FLATPAK_REF(ref));
                app.origin = fromUtf8(flatpak_installed_ref_get_origin(ref));
                app.name = fromUtf8(flatpak_installed_ref_get_appdata_name(ref));
                app.summary = fromUtf8(flatpak_installed_ref_get_appdata_summary(ref));
                app.license = fromUtf8(flatpak_installed_ref_get_appdata_license(ref));
                app.version = fromUtf8(flatpak_installed_ref_get_appdata_version(ref));
                app.installedSize = qint64(flatpak_installed_ref_get_installed_size(ref));
                app.user = user;
                result.installed.append(app);
            }
            g_ptr_array_unref(refs);
        } else {
            result.error = fromUtf8(error->message);
        }
        g_clear_error(&error);
    }
    release(list);
    return result;
}

bool refreshCatalog(const QString &remote, bool user, Failure *failure)
{
    GError *error = nullptr;
    FlatpakInstallation *inst = installation(user, &error);
    bool ok = false;
    if (inst) {
        gboolean changed = FALSE;
        ok = flatpak_installation_update_appstream_full_sync(inst, remote.toUtf8().constData(), nullptr, nullptr, nullptr, &changed, nullptr, &error);
        g_object_unref(inst);
    }
    if (!ok) {
        setFailure(failure, error);
    }
    g_clear_error(&error);
    return ok;
}

QList<Update> updates(Failure *failure)
{
    QList<Update> result;
    const auto list = installations();
    for (const auto &[inst, user] : list) {
        GError *error = nullptr;
        if (GPtrArray *refs = flatpak_installation_list_installed_refs_for_update(inst, nullptr, &error)) {
            for (guint i = 0; i < refs->len; ++i) {
                auto ref = FLATPAK_INSTALLED_REF(g_ptr_array_index(refs, i));
                Update update;
                update.id = fromUtf8(flatpak_ref_get_name(FLATPAK_REF(ref)));
                update.ref = refString(FLATPAK_REF(ref));
                update.origin = fromUtf8(flatpak_installed_ref_get_origin(ref));
                update.app = flatpak_ref_get_kind(FLATPAK_REF(ref)) == FLATPAK_REF_KIND_APP;
                update.user = user;
                result.append(update);
            }
            g_ptr_array_unref(refs);
        } else {
            // One installation that cannot be checked does not hide the
            // updates of the other.
            setFailure(failure, error);
        }
        g_clear_error(&error);
    }
    release(list);
    return result;
}

bool remoteSize(const QString &remote, const QString &ref, qint64 *download, qint64 *installed, Failure *failure)
{
    GError *error = nullptr;
    FlatpakRef *parsed = flatpak_ref_parse(ref.toUtf8().constData(), &error);
    FlatpakInstallation *inst = parsed ? flatpak_installation_new_system(nullptr, &error) : nullptr;
    bool ok = false;
    if (inst) {
        FlatpakRemoteRef *remoteRef = flatpak_installation_fetch_remote_ref_sync(inst,
                                                                                   remote.toUtf8().constData(),
                                                                                   flatpak_ref_get_kind(parsed),
                                                                                   flatpak_ref_get_name(parsed),
                                                                                   flatpak_ref_get_arch(parsed),
                                                                                   flatpak_ref_get_branch(parsed),
                                                                                   nullptr,
                                                                                   &error);
        if (remoteRef) {
            *download = qint64(flatpak_remote_ref_get_download_size(remoteRef));
            *installed = qint64(flatpak_remote_ref_get_installed_size(remoteRef));
            ok = true;
            g_object_unref(remoteRef);
        }
        g_object_unref(inst);
    }
    g_clear_object(&parsed);
    if (!ok) {
        setFailure(failure, error);
    }
    g_clear_error(&error);
    return ok;
}

bool launch(const QString &ref, bool user, Failure *failure)
{
    GError *error = nullptr;
    FlatpakRef *parsed = flatpak_ref_parse(ref.toUtf8().constData(), &error);
    FlatpakInstallation *inst = parsed ? installation(user, &error) : nullptr;
    bool ok = false;
    if (inst) {
        ok = flatpak_installation_launch(inst, flatpak_ref_get_name(parsed), flatpak_ref_get_arch(parsed), flatpak_ref_get_branch(parsed), nullptr, nullptr, &error);
        g_object_unref(inst);
    }
    g_clear_object(&parsed);
    if (!ok) {
        setFailure(failure, error);
    }
    g_clear_error(&error);
    return ok;
}

namespace
{
struct RunContext {
    const std::function<void(int, const QString &)> *onProgress = nullptr;
    int operations = 1;
    int done = 0;
    QString ref;
    GError *error = nullptr;
};

void report(RunContext *context, int progress)
{
    const int overall = (context->done * 100 + std::clamp(progress, 0, 100)) / std::max(1, context->operations);
    (*context->onProgress)(std::clamp(overall, 0, 100), context->ref);
}

void onProgressChanged(FlatpakTransactionProgress *progress, gpointer data)
{
    report(static_cast<RunContext *>(data), flatpak_transaction_progress_get_progress(progress));
}

void onNewOperation(FlatpakTransaction *, FlatpakTransactionOperation *operation, FlatpakTransactionProgress *progress, gpointer data)
{
    auto context = static_cast<RunContext *>(data);
    context->ref = fromUtf8(flatpak_transaction_operation_get_ref(operation));
    flatpak_transaction_progress_set_update_frequency(progress, 150);
    g_signal_connect(progress, "changed", G_CALLBACK(onProgressChanged), data);
    report(context, 0);
}

void onOperationDone(FlatpakTransaction *, FlatpakTransactionOperation *, const char *, int, gpointer data)
{
    auto context = static_cast<RunContext *>(data);
    context->done = std::min(context->done + 1, context->operations);
    report(context, 0);
}

gboolean onOperationError(FlatpakTransaction *, FlatpakTransactionOperation *operation, const GError *error, int details, gpointer data)
{
    auto context = static_cast<RunContext *>(data);
    // A related part that is not essential (a translation, a theme) may
    // fail without stopping the app.
    if (details & FLATPAK_TRANSACTION_ERROR_DETAILS_NON_FATAL) {
        return TRUE;
    }
    if (error->domain == FLATPAK_ERROR && error->code == FLATPAK_ERROR_ALREADY_INSTALLED) {
        return TRUE;
    }
    if (!context->error) {
        context->error = g_error_copy(error);
    }
    Q_UNUSED(operation)
    return FALSE;
}

gboolean onReady(FlatpakTransaction *transaction, gpointer data)
{
    auto context = static_cast<RunContext *>(data);
    GList *operations = flatpak_transaction_get_operations(transaction);
    context->operations = std::max(1, int(g_list_length(operations)));
    g_list_free_full(operations, g_object_unref);
    return TRUE;
}

// Never adds a remote on its own: an app that asks for another source
// does not get one silently.
gboolean onAddNewRemote(FlatpakTransaction *, int, const char *, const char *, const char *, gpointer)
{
    return FALSE;
}

// An app whose runtime is on several remotes takes it from the first.
int onChooseRemote(FlatpakTransaction *, const char *, const char *, const char *const *, gpointer)
{
    return 0;
}
}

namespace
{
// An app opened from a file brings its own source (the user pressed
// Install on a page that says where it comes from).
gboolean onAddNewRemoteAccepted(FlatpakTransaction *, int, const char *, const char *, const char *, gpointer)
{
    return TRUE;
}
}

RefFile readRefFile(const QString &path)
{
    RefFile ref;
    GKeyFile *keys = g_key_file_new();
    if (g_key_file_load_from_file(keys, path.toUtf8().constData(), G_KEY_FILE_NONE, nullptr)) {
        auto value = [keys](const char *key) {
            char *text = g_key_file_get_string(keys, "Flatpak Ref", key, nullptr);
            const QString result = fromUtf8(text);
            g_free(text);
            return result;
        };
        ref.id = value("Name");
        ref.title = value("Title");
        ref.url = value("Url");
        ref.branch = value("Branch");
        ref.valid = !ref.id.isEmpty();
    }
    g_key_file_free(keys);
    return ref;
}

bool installFile(const QString &path, bool bundle, const std::function<void(int, const QString &)> &onProgress, GCancellable *cancellable, Failure *failure)
{
    GError *error = nullptr;
    FlatpakInstallation *inst = installation(true, &error);
    FlatpakTransaction *transaction = inst ? flatpak_transaction_new_for_installation(inst, cancellable, &error) : nullptr;
    if (!transaction) {
        setFailure(failure, error);
        g_clear_error(&error);
        g_clear_object(&inst);
        return false;
    }
    flatpak_transaction_add_default_dependency_sources(transaction);
    bool ok = false;
    if (bundle) {
        GFile *file = g_file_new_for_path(path.toUtf8().constData());
        ok = flatpak_transaction_add_install_bundle(transaction, file, nullptr, &error);
        g_object_unref(file);
    } else {
        gchar *data = nullptr;
        gsize length = 0;
        if (g_file_get_contents(path.toUtf8().constData(), &data, &length, &error)) {
            GBytes *bytes = g_bytes_new_take(data, length);
            ok = flatpak_transaction_add_install_flatpakref(transaction, bytes, &error);
            g_bytes_unref(bytes);
        }
    }
    RunContext context;
    context.onProgress = &onProgress;
    if (ok) {
        g_signal_connect(transaction, "new-operation", G_CALLBACK(onNewOperation), &context);
        g_signal_connect(transaction, "operation-done", G_CALLBACK(onOperationDone), &context);
        g_signal_connect(transaction, "operation-error", G_CALLBACK(onOperationError), &context);
        g_signal_connect(transaction, "ready", G_CALLBACK(onReady), &context);
        g_signal_connect(transaction, "add-new-remote", G_CALLBACK(onAddNewRemoteAccepted), &context);
        g_signal_connect(transaction, "choose-remote-for-ref", G_CALLBACK(onChooseRemote), &context);
        ok = flatpak_transaction_run(transaction, cancellable, &error);
    }
    if (!ok) {
        setFailure(failure, context.error ? context.error : error);
        if (failure && g_cancellable_is_cancelled(cancellable)) {
            failure->kind = Failure::Cancelled;
        }
    }
    g_clear_error(&context.error);
    g_clear_error(&error);
    g_signal_handlers_disconnect_by_data(transaction, &context);
    g_object_unref(transaction);
    g_object_unref(inst);
    if (ok) {
        onProgress(100, QString());
    }
    return ok;
}

static bool runTransactions(const QList<Task> &tasks, const std::function<void(int, const QString &)> &onProgress, GCancellable *cancellable, Failure *failure)
{
    // One transaction per installation: system first, then the user's.
    for (const bool user : {false, true}) {
        QList<Task> mine;
        for (const Task &task : tasks) {
            if (task.user == user) {
                mine.append(task);
            }
        }
        if (mine.isEmpty()) {
            continue;
        }
        GError *error = nullptr;
        FlatpakInstallation *inst = installation(user, &error);
        FlatpakTransaction *transaction = inst ? flatpak_transaction_new_for_installation(inst, cancellable, &error) : nullptr;
        if (!transaction) {
            setFailure(failure, error);
            g_clear_error(&error);
            g_clear_object(&inst);
            return false;
        }
        flatpak_transaction_add_default_dependency_sources(transaction);
        bool added = true;
        for (const Task &task : std::as_const(mine)) {
            const QByteArray ref = task.ref.toUtf8();
            switch (task.operation) {
            case Operation::Install:
                added = flatpak_transaction_add_install(transaction, task.remote.toUtf8().constData(), ref.constData(), nullptr, &error);
                break;
            case Operation::Remove:
                added = flatpak_transaction_add_uninstall(transaction, ref.constData(), &error);
                break;
            case Operation::Update:
                added = flatpak_transaction_add_update(transaction, ref.constData(), nullptr, nullptr, &error);
                break;
            }
            if (!added) {
                break;
            }
        }
        bool ok = added;
        RunContext context;
        context.onProgress = &onProgress;
        context.operations = std::max(1, int(mine.size()));
        if (ok) {
            g_signal_connect(transaction, "new-operation", G_CALLBACK(onNewOperation), &context);
            g_signal_connect(transaction, "operation-done", G_CALLBACK(onOperationDone), &context);
            g_signal_connect(transaction, "operation-error", G_CALLBACK(onOperationError), &context);
            g_signal_connect(transaction, "ready", G_CALLBACK(onReady), &context);
            g_signal_connect(transaction, "add-new-remote", G_CALLBACK(onAddNewRemote), &context);
            g_signal_connect(transaction, "choose-remote-for-ref", G_CALLBACK(onChooseRemote), &context);
            ok = flatpak_transaction_run(transaction, cancellable, &error);
        }
        if (!ok) {
            // The error of the operation says more than the transaction's
            // "aborted".
            setFailure(failure, context.error ? context.error : error);
            if (failure && g_cancellable_is_cancelled(cancellable)) {
                failure->kind = Failure::Cancelled;
            }
        }
        g_clear_error(&context.error);
        g_clear_error(&error);
        g_signal_handlers_disconnect_by_data(transaction, &context);
        g_object_unref(transaction);
        g_object_unref(inst);
        if (!ok) {
            return false;
        }
    }
    onProgress(100, QString());
    return true;
}
}

namespace Flatpak
{
namespace
{
QString nvidiaDriverVersion()
{
    QFile file(u"/sys/module/nvidia/version"_s);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QString::fromUtf8(file.readAll()).trimmed();
}

QSet<QString> installedRefs(FlatpakInstallation *inst)
{
    QSet<QString> result;
    GError *error = nullptr;
    if (GPtrArray *refs = flatpak_installation_list_installed_refs(inst, nullptr, &error)) {
        for (guint i = 0; i < refs->len; ++i) {
            result.insert(refString(FLATPAK_REF(g_ptr_array_index(refs, i))));
        }
        g_ptr_array_unref(refs);
    }
    g_clear_error(&error);
    return result;
}

void appendRelated(FlatpakInstallation *inst, const QString &remote, const QString &ref, GCancellable *cancellable, QList<GlRefs::Candidate> *out)
{
    GError *error = nullptr;
    GPtrArray *related = flatpak_installation_list_remote_related_refs_sync(inst, remote.toUtf8().constData(), ref.toUtf8().constData(), cancellable, &error);
    if (related) {
        for (guint i = 0; i < related->len; ++i) {
            auto *item = FLATPAK_RELATED_REF(g_ptr_array_index(related, i));
            out->append({refString(FLATPAK_REF(item)), bool(flatpak_related_ref_should_download(item))});
        }
        g_ptr_array_unref(related);
    }
    g_clear_error(&error);
}

bool remoteHas(FlatpakInstallation *inst, const QString &remote, const QString &ref, GCancellable *cancellable)
{
    GError *error = nullptr;
    FlatpakRef *parsed = flatpak_ref_parse(ref.toUtf8().constData(), &error);
    bool found = false;
    if (parsed) {
        FlatpakRemoteRef *remoteRef = flatpak_installation_fetch_remote_ref_sync(inst, remote.toUtf8().constData(), flatpak_ref_get_kind(parsed), flatpak_ref_get_name(parsed), flatpak_ref_get_arch(parsed), flatpak_ref_get_branch(parsed), cancellable, nullptr);
        found = remoteRef != nullptr;
        g_clear_object(&remoteRef);
        g_object_unref(parsed);
    }
    g_clear_error(&error);
    return found;
}

// The graphics extensions an installed app lacks, as {remote, ref}. Needs
// the app's runtime to be installed already.
void missingGraphics(FlatpakInstallation *inst, const QSet<QString> &installed, FlatpakInstalledRef *app, GCancellable *cancellable, QList<QPair<QString, QString>> *out)
{
    GError *error = nullptr;
    GBytes *bytes = flatpak_installed_ref_load_metadata(app, cancellable, &error);
    g_clear_error(&error);
    if (!bytes) {
        return;
    }
    gsize size = 0;
    const char *data = static_cast<const char *>(g_bytes_get_data(bytes, &size));
    const QByteArray metadata(data, qsizetype(size));
    g_bytes_unref(bytes);

    // "org.freedesktop.Platform/x86_64/25.08"
    const QStringList runtime = GlRefs::runtimeOfMetadata(metadata).split(u'/');
    if (runtime.size() != 3) {
        return;
    }
    FlatpakInstalledRef *runtimeRef = flatpak_installation_get_installed_ref(inst, FLATPAK_REF_KIND_RUNTIME, runtime.at(0).toUtf8().constData(), runtime.at(1).toUtf8().constData(), runtime.at(2).toUtf8().constData(), cancellable, &error);
    g_clear_error(&error);
    if (!runtimeRef) {
        return;
    }
    const QString runtimeRemote = fromUtf8(flatpak_installed_ref_get_origin(runtimeRef));
    const QString runtimeString = refString(FLATPAK_REF(runtimeRef));
    g_object_unref(runtimeRef);
    const QString appRemote = fromUtf8(flatpak_installed_ref_get_origin(app));

    QList<GlRefs::Candidate> candidates;
    appendRelated(inst, runtimeRemote, runtimeString, cancellable, &candidates);
    appendRelated(inst, appRemote, refString(FLATPAK_REF(app)), cancellable, &candidates);

    const bool wants32 = GlRefs::wantsGl32(metadata);
    const QString suffix = GlRefs::nvidiaExtensionSuffix(nvidiaDriverVersion());
    const QStringList refs = GlRefs::refsToAdd(candidates, runtime.at(2), wants32, suffix, installed);
    for (const QString &ref : refs) {
        out->append({runtimeRemote, ref});
    }
    // The driver's own extensions, when the lists above do not name them.
    for (const QString &ref : GlRefs::nvidiaRefs(runtime.at(1), suffix, wants32)) {
        const bool listed = std::any_of(candidates.cbegin(), candidates.cend(), [&ref](const GlRefs::Candidate &c) {
            return c.ref == ref;
        });
        if (!listed && !installed.contains(ref) && remoteHas(inst, runtimeRemote, ref, cancellable)) {
            out->append({runtimeRemote, ref});
        }
    }
}

// Second pass after the apps are in place (their runtime is installed by
// then): the graphics extensions that `flatpak install` would have added.
// An empty appRefs list means every installed app. A failure here does not
// undo the app; the next "Update Apps" tries again.
void addGraphics(bool user, const QStringList &appRefs, const std::function<void(int, const QString &)> &onProgress, GCancellable *cancellable)
{
    GError *error = nullptr;
    FlatpakInstallation *inst = installation(user, &error);
    if (!inst) {
        g_clear_error(&error);
        return;
    }
    const QSet<QString> installed = installedRefs(inst);
    QList<QPair<QString, QString>> missing;
    if (GPtrArray *refs = flatpak_installation_list_installed_refs_by_kind(inst, FLATPAK_REF_KIND_APP, cancellable, &error)) {
        for (guint i = 0; i < refs->len; ++i) {
            auto *app = FLATPAK_INSTALLED_REF(g_ptr_array_index(refs, i));
            if (appRefs.isEmpty() || appRefs.contains(refString(FLATPAK_REF(app)))) {
                missingGraphics(inst, installed, app, cancellable, &missing);
            }
        }
        g_ptr_array_unref(refs);
    }
    g_clear_error(&error);

    QSet<QString> seen;
    FlatpakTransaction *transaction = missing.isEmpty() ? nullptr : flatpak_transaction_new_for_installation(inst, cancellable, &error);
    bool added = false;
    if (transaction) {
        flatpak_transaction_add_default_dependency_sources(transaction);
        for (const auto &entry : std::as_const(missing)) {
            if (seen.contains(entry.second)) {
                continue;
            }
            seen.insert(entry.second);
            if (flatpak_transaction_add_install(transaction, entry.first.toUtf8().constData(), entry.second.toUtf8().constData(), nullptr, &error)) {
                added = true;
            } else {
                qWarning("Graphics extension %s not added: %s", qPrintable(entry.second), error ? error->message : "unknown error");
                g_clear_error(&error);
            }
        }
    }
    g_clear_error(&error);
    if (transaction && added) {
        RunContext context;
        context.onProgress = &onProgress;
        g_signal_connect(transaction, "new-operation", G_CALLBACK(onNewOperation), &context);
        g_signal_connect(transaction, "operation-done", G_CALLBACK(onOperationDone), &context);
        g_signal_connect(transaction, "operation-error", G_CALLBACK(onOperationError), &context);
        g_signal_connect(transaction, "ready", G_CALLBACK(onReady), &context);
        g_signal_connect(transaction, "add-new-remote", G_CALLBACK(onAddNewRemote), &context);
        g_signal_connect(transaction, "choose-remote-for-ref", G_CALLBACK(onChooseRemote), &context);
        if (!flatpak_transaction_run(transaction, cancellable, &error)) {
            qWarning("Graphics extensions not installed: %s", error ? error->message : "unknown error");
        }
        g_clear_error(&error);
        g_clear_error(&context.error);
        g_signal_handlers_disconnect_by_data(transaction, &context);
    }
    if (transaction) {
        g_object_unref(transaction);
    }
    g_object_unref(inst);
}
}

bool run(const QList<Task> &tasks, const std::function<void(int, const QString &)> &onProgress, GCancellable *cancellable, Failure *failure)
{
    QList<Task> transactional;
    for (const Task &task : tasks) {
        if (task.operation != Operation::RepairGraphics) {
            transactional.append(task);
        }
    }
    if (!transactional.isEmpty() && !runTransactions(transactional, onProgress, cancellable, failure)) {
        return false;
    }
    for (const bool user : {false, true}) {
        QStringList appRefs;
        bool all = false;
        for (const Task &task : tasks) {
            if (task.user != user) {
                continue;
            }
            if (task.operation == Operation::RepairGraphics) {
                all = true;
            } else if (task.operation != Operation::Remove && task.ref.startsWith(u"app/"_s)) {
                appRefs.append(task.ref);
            }
        }
        if (all) {
            appRefs.clear();
        }
        if (all || !appRefs.isEmpty()) {
            addGraphics(user, appRefs, onProgress, cancellable);
        }
    }
    onProgress(100, QString());
    return true;
}
}
