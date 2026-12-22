// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "backend.h"

#include "core/bookmarks.h"
#include "core/folderimport.h"
#include "core/fsutil.h"
#include "core/wifi.h"

#include <KLocalizedString>

#include <PackageKit/Daemon>
#include <PackageKit/Transaction>

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QLocale>
#include <QProcess>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QtConcurrent>

#include <memory>

namespace Migration
{

namespace
{

using SettingsMap = QMap<QString, QVariantMap>;

QString folderLabel(const QString &key)
{
    if (key == u"documents") {
        return i18nc("@label name of a folder", "Documents");
    }
    if (key == u"pictures") {
        return i18nc("@label name of a folder", "Pictures");
    }
    if (key == u"music") {
        return i18nc("@label name of a folder", "Music");
    }
    if (key == u"videos") {
        return i18nc("@label name of a folder", "Videos");
    }
    if (key == u"downloads") {
        return i18nc("@label name of a folder", "Downloads");
    }
    return i18nc("@label name of a folder", "Desktop");
}

// The last parts of up to five paths, for a message: "a.txt, b.odt and 3 more".
QString namesOf(const QStringList &paths)
{
    constexpr int shown = 5;
    QStringList names;
    for (int i = 0; i < paths.size() && i < shown; ++i) {
        names << paths.at(i).mid(paths.at(i).lastIndexOf(u'/') + 1);
    }
    const QString list = names.join(i18nc("@info separator between names", ", "));
    if (paths.size() > shown) {
        return i18ncp("@info %2 is a list of names", "%2 and %1 more", "%2 and %1 more", int(paths.size() - shown), list);
    }
    return list;
}

QString browserTitle(const BrowserItem &item)
{
    return item.profileName.isEmpty() || item.profileName == u"Default" || item.profileName == u"default" ? item.app : i18nc("@label browser and profile name", "%1 (%2)", item.app, item.profileName);
}

QStringList flatpaksHere()
{
    QStringList ids;
    const QStringList bases{QStringLiteral("/var/lib/flatpak/app"), QString(QDir::homePath() + u"/.local/share/flatpak/app")};
    for (const QString &base : bases) {
        ids += QDir(base).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    }
    return ids;
}

struct PolicyAnswer {
    bool installed = false;
    bool candidate = false;
};

// What the local package lists say about each name. Nothing is downloaded.
QHash<QString, PolicyAnswer> policyOf(const QStringList &names)
{
    QHash<QString, PolicyAnswer> answers;
    if (names.isEmpty()) {
        return answers;
    }
    QProcess process;
    process.setProcessEnvironment(QProcessEnvironment::systemEnvironment());
    process.start(QStringLiteral("apt-cache"), QStringList{QStringLiteral("policy")} + names);
    process.waitForFinished(60000);
    QString current;
    for (const QString &line : QString::fromUtf8(process.readAllStandardOutput()).split(u'\n')) {
        if (!line.startsWith(u' ') && line.endsWith(u':')) {
            current = line.left(line.size() - 1);
            answers[current] = {};
        } else if (!current.isEmpty()) {
            const QString trimmed = line.trimmed();
            if (trimmed.startsWith(u"Installed:")) {
                answers[current].installed = !trimmed.contains(u"(none)");
            } else if (trimmed.startsWith(u"Candidate:")) {
                answers[current].candidate = !trimmed.contains(u"(none)");
            }
        }
    }
    return answers;
}

}

Backend::Backend(QObject *parent)
    : QObject(parent)
{
}

Backend::~Backend()
{
    m_picker.stopBackgroundWork();
    closeDisks(m_openedByUs);
}

void Backend::setBusy(bool busy)
{
    if (m_busy != busy) {
        m_busy = busy;
        Q_EMIT busyChanged();
    }
}

void Backend::setProgress(double progress, const QString &text)
{
    m_progress = progress;
    if (!text.isEmpty()) {
        m_stepText = text;
    }
    Q_EMIT progressChanged();
}

void Backend::addReport(const QString &kind, const QString &text)
{
    m_report.append(QVariantMap{{QStringLiteral("kind"), kind}, {QStringLiteral("text"), text}});
    Q_EMIT reportChanged();
}

QString Backend::sizeText(double bytes) const
{
    return QLocale().formattedDataSize(qint64(bytes), 1, QLocale::DataSizeSIFormat);
}

// ---- Finding other systems -------------------------------------------------

void Backend::scan()
{
    if (m_busy) {
        return;
    }
    setBusy(true);
    auto *watcher = new QFutureWatcher<DiskScan>(this);
    connect(watcher, &QFutureWatcher<DiskScan>::finished, this, [this, watcher] {
        const DiskScan result = watcher->result();
        watcher->deleteLater();
        m_openedByUs += result.openedByUs;
        m_disks = result.disks;
        m_found = findSystems(result.disks);
        m_systemList.clear();
        for (const SourceSystem &system : std::as_const(m_found)) {
            QVariantList users;
            for (const SourceUser &user : system.users) {
                users.append(QVariantMap{{QStringLiteral("name"), user.name}, {QStringLiteral("readable"), user.readable}});
            }
            const QString disk = system.diskLabel.isEmpty() ? system.device : system.diskLabel;
            m_systemList.append(QVariantMap{{QStringLiteral("name"), system.name},
                                            {QStringLiteral("detail"), i18nc("@info disk name and size", "On disk %1, %2", disk, sizeText(double(system.diskSize)))},
                                            {QStringLiteral("users"), users},
                                            {QStringLiteral("homeMissing"), system.homeMissing}});
        }
        QStringList messages;
        if (result.unavailable) {
            messages << i18nc("@info", "The disks of this computer cannot be looked at right now.");
        } else if (m_found.isEmpty()) {
            messages << i18nc("@info", "No other system was found on this computer.");
        }
        if (result.locked > 0 && m_found.isEmpty()) {
            messages << i18ncp("@info", "One disk is locked with a password. Unlock it in Disk Utility, then look again.",
                               "%1 disks are locked with a password. Unlock them in Disk Utility, then look again.", result.locked);
        }
        messages += result.failures;
        m_scanMessage = messages.join(u' ');
        setBusy(false);
        Q_EMIT systemsChanged();
        Q_EMIT scanned();
    });
    watcher->setFuture(QtConcurrent::run([] {
        return openDisks();
    }));
}

void Backend::finishSession()
{
    m_picker.stopBackgroundWork();
    closeDisks(m_openedByUs);
    m_openedByUs.clear();
}

void Backend::inspect(int system, int user)
{
    if (m_busy || system < 0 || system >= m_found.size() || user < 0 || user >= m_found[system].users.size()) {
        return;
    }
    m_system = system;
    m_user = user;
    setBusy(true);
    const SourceSystem source = m_found.at(system);
    const SourceUser account = source.users.at(user);

    struct Result {
        QList<FolderItem> folders;
        QList<BrowserItem> browsers;
        QList<FlatpakApp> flatpaks;
        QList<NativeApp> natives;
        bool nativesUnreadable = false;
        bool wifi = false;
        QHash<QString, PolicyAnswer> policy;
    };
    QStringList skip;
    for (const char *key : {"desktop", "documents", "pictures", "music", "videos", "downloads"}) {
        skip << destinationFolder(QString::fromLatin1(key)) + u'/' + importedName();
    }
    auto *watcher = new QFutureWatcher<Result>(this);
    connect(watcher, &QFutureWatcher<Result>::finished, this, [this, watcher, skip] {
        const Result r = watcher->result();
        watcher->deleteLater();
        QList<PickModel::Root> roots;
        for (const FolderItem &folder : r.folders) {
            roots.append({folder.key, folderLabel(folder.key), folder.path, -1, -1});
        }
        m_picker.setRoots(roots, skip, QDir::homePath());
        QVariantList folders;
        for (const PickModel::Root &root : std::as_const(roots)) {
            folders.append(root.key);
        }
        m_browsers = r.browsers;
        QVariantList browsers;
        for (const BrowserItem &item : r.browsers) {
            browsers.append(QVariantMap{{QStringLiteral("id"), item.id},
                                        {QStringLiteral("title"), browserTitle(item)},
                                        {QStringLiteral("bookmarks"), item.bookmarks},
                                        {QStringLiteral("passwords"), item.passwords},
                                        {QStringLiteral("passwordsMovable"), item.passwordsMovable},
                                        {QStringLiteral("extensions"), item.extensions.size()},
                                        {QStringLiteral("extensionsMovable"), item.family == BrowserFamily::Firefox}});
        }
        QVariantList flatpaks;
        for (const FlatpakApp &app : r.flatpaks) {
            flatpaks.append(QVariantMap{{QStringLiteral("id"), app.id}, {QStringLiteral("name"), app.name}, {QStringLiteral("source"), i18nc("@info where an app comes from", "From Flathub")}});
        }
        QVariantList natives;
        QStringList missing;
        int present = 0;
        for (const NativeApp &app : r.natives) {
            if (app.reason == u"browser") {
                continue;
            }
            const PolicyAnswer answer = r.policy.value(app.debian);
            if (app.reason == u"present" || (!app.debian.isEmpty() && answer.installed)) {
                ++present;
            } else if (!app.debian.isEmpty() && answer.candidate) {
                natives.append(QVariantMap{{QStringLiteral("name"), app.name}, {QStringLiteral("kind"), QStringLiteral("system")}, {QStringLiteral("id"), app.debian},
                                           {QStringLiteral("source"), i18nc("@info where an app comes from", "From the system's own app list")}});
            } else if (!app.flatpak.isEmpty()) {
                natives.append(QVariantMap{{QStringLiteral("name"), app.name}, {QStringLiteral("kind"), QStringLiteral("flathub")}, {QStringLiteral("id"), app.flatpak},
                                           {QStringLiteral("source"), i18nc("@info where an app comes from", "From Flathub")}});
            } else {
                missing << app.name;
            }
        }
        m_options = QVariantMap{{QStringLiteral("folders"), folders},
                                {QStringLiteral("browsers"), browsers},
                                {QStringLiteral("wifi"), r.wifi},
                                {QStringLiteral("flatpaks"), flatpaks},
                                {QStringLiteral("natives"), natives},
                                {QStringLiteral("missing"), missing},
                                {QStringLiteral("present"), present},
                                {QStringLiteral("nativesUnreadable"), r.nativesUnreadable},
                                {QStringLiteral("targetBrowser"), findBrowserTarget(QDir::homePath()).app},
                                {QStringLiteral("system"), m_found.value(m_system).name}};
        setBusy(false);
        Q_EMIT optionsChanged();
        Q_EMIT inspected();
    });
    watcher->setFuture(QtConcurrent::run([source, account]() {
        Result r;
        r.folders = homeFolders(account.home);
        r.browsers = browserProfiles(account.home);
        r.flatpaks = flatpakApps(source.root, account.home, flatpaksHere());
        r.natives = nativeApps(source.root, &r.nativesUnreadable);
        r.wifi = hasWifiFolder(source.root);
        QStringList names;
        for (const NativeApp &app : std::as_const(r.natives)) {
            if (!app.debian.isEmpty()) {
                names << app.debian;
            }
        }
        r.policy = policyOf(names);
        return r;
    }));
}

// ---- Before the import -------------------------------------------------------

QString Backend::importedName() const
{
    return i18nc("@label name of the folder that holds what was copied, %1 is the other system", "Imported from %1", m_found.value(m_system).name);
}

QString Backend::destinationFolder(const QString &key) const
{
    QStandardPaths::StandardLocation location = QStandardPaths::DesktopLocation;
    if (key == u"documents") {
        location = QStandardPaths::DocumentsLocation;
    } else if (key == u"pictures") {
        location = QStandardPaths::PicturesLocation;
    } else if (key == u"music") {
        location = QStandardPaths::MusicLocation;
    } else if (key == u"videos") {
        location = QStandardPaths::MoviesLocation;
    } else if (key == u"downloads") {
        location = QStandardPaths::DownloadLocation;
    }
    return QStandardPaths::writableLocation(location);
}

QVariantMap Backend::plan(const QVariantMap &selection)
{
    QStringList lines;
    const int picked = m_picker.selectedCount();
    const qint64 bytes = qint64(qMax(0.0, m_picker.selectedBytes()));
    if (picked > 0) {
        lines << i18ncp("@info summary line, %2 is a size, %3 a folder name",
                        "Copy %1 selected file or folder (%2) into a folder called \"%3\" inside the folder it comes from.",
                        "Copy %1 selected files and folders (%2) into a folder called \"%3\" inside the folder they come from.", picked, sizeText(double(bytes)),
                        importedName());
    }
    bool sensitive = false;
    const QVariantList browsers = selection.value(QStringLiteral("browsers")).toList();
    for (const QVariant &entry : browsers) {
        const QVariantMap choice = entry.toMap();
        for (const BrowserItem &item : std::as_const(m_browsers)) {
            if (item.id != choice.value(QStringLiteral("id")).toString()) {
                continue;
            }
            if (choice.value(QStringLiteral("bookmarks")).toBool()) {
                lines << i18ncp("@info summary line", "Bring %1 bookmark of %2.", "Bring %1 bookmarks of %2.", item.bookmarks, browserTitle(item));
            }
            if (choice.value(QStringLiteral("passwords")).toBool()) {
                sensitive = true;
                lines << i18ncp("@info summary line", "Bring %1 saved password of %2.", "Bring %1 saved passwords of %2.", item.passwords, browserTitle(item));
            }
            if (choice.value(QStringLiteral("extensions")).toBool()) {
                lines << i18ncp("@info summary line", "Bring %1 extension of %2.", "Bring %1 extensions of %2.", item.extensions.size(), browserTitle(item));
            }
        }
    }
    if (selection.value(QStringLiteral("wifi")).toBool()) {
        sensitive = true;
        lines << i18nc("@info summary line", "Bring the saved Wi-Fi networks and their passwords. Your password is needed to read them.");
    }
    const int apps = selection.value(QStringLiteral("flatpaks")).toStringList().size() + selection.value(QStringLiteral("natives")).toList().size();
    if (apps > 0) {
        lines << i18ncp("@info summary line", "Download and install %1 app. This uses the internet.", "Download and install %1 apps. This uses the internet.", apps);
    }
    const qint64 free = freeSpace(QDir::homePath());
    const bool enough = !m_picker.calculating() && PickModel::fits(bytes, free);
    return QVariantMap{{QStringLiteral("lines"), lines},
                       {QStringLiteral("sensitive"), sensitive},
                       {QStringLiteral("empty"), lines.isEmpty()},
                       {QStringLiteral("enough"), enough},
                       {QStringLiteral("needed"), sizeText(double(bytes))},
                       {QStringLiteral("free"), sizeText(double(qMax<qint64>(free, 0)))}};
}

// ---- The import ---------------------------------------------------------------

void Backend::cancel()
{
    m_cancel = true;
}

void Backend::start(const QVariantMap &selection)
{
    if (m_busy) {
        return;
    }
    m_selection = selection;
    m_report.clear();
    m_cancel = false;
    m_steps.clear();
    m_stepIndex = 0;
    m_totalBytes = 0;
    m_totalBytes = qint64(qMax(0.0, m_picker.selectedBytes()));
    if (m_picker.selectedCount() > 0) {
        m_steps << [this] { importFolders(); };
    }
    if (!selection.value(QStringLiteral("browsers")).toList().isEmpty()) {
        m_steps << [this] { importBrowsers(m_selection); };
    }
    if (selection.value(QStringLiteral("wifi")).toBool()) {
        m_steps << [this] { importWifi(); };
    }
    const QStringList flatpakIds = selection.value(QStringLiteral("flatpaks")).toStringList();
    QStringList flatpakNames;
    for (const QVariant &app : m_options.value(QStringLiteral("flatpaks")).toList()) {
        if (flatpakIds.contains(app.toMap().value(QStringLiteral("id")).toString())) {
            flatpakNames << app.toMap().value(QStringLiteral("name")).toString();
        }
    }
    QStringList nativeSystem;
    QStringList nativeFlathub;
    QStringList flathubNames;
    for (const QVariant &entry : selection.value(QStringLiteral("natives")).toList()) {
        const QVariantMap app = entry.toMap();
        if (app.value(QStringLiteral("kind")).toString() == u"flathub") {
            nativeFlathub << app.value(QStringLiteral("id")).toString();
            flathubNames << app.value(QStringLiteral("name")).toString();
        } else {
            nativeSystem << app.value(QStringLiteral("id")).toString();
        }
    }
    if (!flatpakIds.isEmpty() || !nativeFlathub.isEmpty()) {
        m_steps << [this, ids = flatpakIds + nativeFlathub, names = flatpakNames + flathubNames] { installFlatpaks(ids, names); };
    }
    if (!nativeSystem.isEmpty()) {
        m_steps << [this, nativeSystem] { installNatives(nativeSystem); };
    }
    setBusy(true);
    setProgress(0, i18nc("@info progress", "Starting…"));
    nextStep();
}

void Backend::nextStep()
{
    if (m_stepIndex >= m_steps.size()) {
        finishImport();
        return;
    }
    // A step that is cancelled reports it and the rest are not started.
    if (m_cancel) {
        addReport(QStringLiteral("note"), i18nc("@info", "Stopped. What was already copied stays where it is."));
        finishImport();
        return;
    }
    const auto step = m_steps.at(m_stepIndex);
    ++m_stepIndex;
    step();
}

void Backend::finishImport()
{
    setProgress(1, QString());
    setBusy(false);
    Q_EMIT importFinished();
}

namespace
{
double share(int done, int total)
{
    return total > 0 ? double(done) / total : 1.0;
}
}

void Backend::importFolders()
{
    const QString name = importedName();
    const int index = m_stepIndex - 1;
    const int total = m_steps.size();
    setProgress(share(index, total), i18nc("@info progress", "Copying your files…"));

    struct Result {
        QStringList lines;
        QStringList problems;
    };
    auto *watcher = new QFutureWatcher<Result>(this);
    auto counter = std::make_shared<std::atomic<qint64>>(0);
    auto *tick = new QTimer(watcher);
    tick->setInterval(200);
    connect(tick, &QTimer::timeout, this, [this, counter, index, total] {
        const double fraction = m_totalBytes > 0 ? qMin(1.0, double(counter->load()) / double(m_totalBytes)) : 1.0;
        setProgress((index + fraction) / total, i18nc("@info progress, %1 and %2 are sizes", "Copying your files… %1 of %2", sizeText(double(qMin<qint64>(counter->load(), m_totalBytes))), sizeText(double(m_totalBytes))));
    });
    tick->start();
    connect(watcher, &QFutureWatcher<Result>::finished, this, [this, watcher] {
        const Result r = watcher->result();
        watcher->deleteLater();
        for (const QString &line : r.lines) {
            addReport(QStringLiteral("ok"), line);
        }
        for (const QString &line : r.problems) {
            addReport(QStringLiteral("problem"), line);
        }
        nextStep();
    });
    const QList<PickModel::Job> jobs = m_picker.jobs();
    QMap<QString, QString> destinations;
    for (const PickModel::Job &job : jobs) {
        destinations.insert(job.key, destinationFolder(job.key));
    }
    const qint64 needed = m_totalBytes;
    watcher->setFuture(QtConcurrent::run([=, this]() {
        Result r;
        const qint64 free = freeSpace(QDir::homePath());
        if (free >= 0 && needed + needed / 20 > free) {
            r.problems << i18nc("@info", "There is not enough free space on this computer for your files, so none were copied. Free some space and try again.");
            return r;
        }
        // Everything chosen in one folder lands in one new folder.
        const FolderImport copied = copyJobs(jobs, destinations, name, [counter](qint64 n) { counter->fetch_add(n); }, &m_cancel);
        for (const QString &key : copied.order) {
            const CopyResult &part = copied.done.value(key);
            r.lines << i18ncp("@info result, %2 is a folder name, %3 a size, %4 a place", "%2: %1 file copied (%3) to %4.", "%2: %1 files copied (%3) to %4.", part.files, folderLabel(key),
                              sizeText(double(part.bytes)), copied.targets.value(key));
            if (part.skipped > 0) {
                r.problems << i18ncp("@info", "%2: %1 item was left out: a shortcut, a backup folder or something on another disk.",
                                     "%2: %1 items were left out: shortcuts, backup folders or things on another disk.", part.skipped, folderLabel(key));
            }
            if (!part.failed.isEmpty()) {
                r.problems << i18ncp("@info %2 is a folder name, %3 a list of names", "%2: %1 file or folder could not be read and was left out: %3.",
                                     "%2: %1 files or folders could not be read and were left out: %3.", int(part.failed.size()), folderLabel(key),
                                     namesOf(part.failed));
            }
            if (part.noSpace) {
                r.problems << i18nc("@info", "The disk of this computer became full. The copy stopped, and the rest of your files were not copied.");
            }
        }
        if (!copied.notReached.isEmpty()) {
            r.problems << i18ncp("@info %2 is a list of names", "%1 chosen file or folder was not copied because the copy stopped: %2.",
                                 "%1 chosen files and folders were not copied because the copy stopped: %2.", int(copied.notReached.size()), namesOf(copied.notReached));
        }
        return r;
    }));
}

void Backend::importBrowsers(const QVariantMap &selection)
{
    const int index = m_stepIndex - 1;
    setProgress(share(index, m_steps.size()), i18nc("@info progress", "Bringing your browser data…"));
    const QVariantList choices = selection.value(QStringLiteral("browsers")).toList();
    const QString fallback = destinationFolder(QStringLiteral("documents")) + u'/' + importedName();
    const QList<BrowserItem> browsers = m_browsers;
    struct Result {
        QList<QPair<QString, QString>> lines;
    };
    auto *watcher = new QFutureWatcher<Result>(this);
    connect(watcher, &QFutureWatcher<Result>::finished, this, [this, watcher] {
        const Result r = watcher->result();
        watcher->deleteLater();
        for (const auto &line : r.lines) {
            addReport(line.first, line.second);
        }
        nextStep();
    });
    watcher->setFuture(QtConcurrent::run([=]() {
        Result r;
        const BrowserTarget target = findBrowserTarget(QDir::homePath());
        const QString targetName = target.app.isEmpty() ? i18nc("@info", "your browser") : target.app;
        struct Pick {
            BrowserItem item;
            QVariantMap choice;
        };
        bool runningShown = false;
        QList<Pick> picks;
        for (const QVariant &entry : choices) {
            const QVariantMap choice = entry.toMap();
            for (const BrowserItem &item : browsers) {
                if (item.id == choice.value(QStringLiteral("id")).toString()) {
                    picks.append({item, choice});
                }
            }
        }
        // Bookmarks of all the profiles go in one file.
        QList<BrowserItem> markSources;
        QStringList markTitles;
        for (const Pick &pick : std::as_const(picks)) {
            if (pick.choice.value(QStringLiteral("bookmarks")).toBool()) {
                markSources.append(pick.item);
                markTitles.append(browserTitle(pick.item));
            }
        }
        if (!markSources.isEmpty()) {
            const BookmarksOutcome marks = importBookmarks(markSources, markTitles, target, fallback);
            if (marks.blocked == u"running") {
                runningShown = true;
                r.lines.append({QStringLiteral("problem"), i18nc("@info, %1 is a browser", "%1 is open on this computer. Close it and import again; nothing was changed.", targetName)});
            } else {
                for (int i = 0; i < markSources.size(); ++i) {
                    const int count = marks.counts.value(i);
                    if (count == 0) {
                        r.lines.append({QStringLiteral("note"), i18nc("@info", "%1: no bookmarks were found to bring.", markTitles.at(i))});
                    } else if (marks.automatic) {
                        r.lines.append({QStringLiteral("ok"),
                                        i18ncp("@info", "%2: %1 bookmark will appear in %3 the next time you open it.", "%2: %1 bookmarks will appear in %3 the next time you open it.", count, markTitles.at(i),
                                               targetName)});
                    } else {
                        r.lines.append({QStringLiteral("note"),
                                        i18ncp("@info, %2 is a browser, %3 a browser, %4 a file", "%2: %1 bookmark saved as a file: %4. In %3, open the bookmarks window and choose to import from a file.",
                                               "%2: %1 bookmarks saved as a file: %4. In %3, open the bookmarks window and choose to import from a file.", count, markTitles.at(i), targetName,
                                               marks.file)});
                    }
                }
            }
        }
        for (const Pick &pick : std::as_const(picks)) {
            const BrowserItem &item = pick.item;
            const bool wantPasswords = pick.choice.value(QStringLiteral("passwords")).toBool();
            const bool wantExtensions = pick.choice.value(QStringLiteral("extensions")).toBool();
            if (!wantPasswords && !wantExtensions) {
                continue;
            }
            const QString title = browserTitle(item);
            const BrowserOutcome out = importBrowser(item, {wantPasswords, wantExtensions}, target, fallback);
            if (out.blocked == u"running") {
                if (!runningShown) {
                    r.lines.append({QStringLiteral("problem"), i18nc("@info, %1 is a browser", "%1 is open on this computer. Close it and import again; nothing was changed.", targetName)});
                    runningShown = true;
                }
                continue;
            }
            if (wantPasswords) {
                if (out.passwords > 0) {
                    r.lines.append({QStringLiteral("ok"), i18ncp("@info", "%2: %1 saved password brought to %3.", "%2: %1 saved passwords brought to %3.", out.passwords, title, targetName)});
                } else if (out.passwordsSkipped == u"locked") {
                    r.lines.append({QStringLiteral("note"), i18nc("@info", "%1: the saved passwords stay locked with the login of the other system, so they cannot be brought. Your browser's own export can move them.", title)});
                } else if (out.passwordsSkipped == u"exists") {
                    r.lines.append({QStringLiteral("note"), i18nc("@info", "%1: %2 already has saved passwords, and bringing more would replace them, so they were left alone.", title, targetName)});
                } else {
                    r.lines.append({QStringLiteral("problem"), i18nc("@info", "%1: the saved passwords could not be brought.", title)});
                }
            }
            if (wantExtensions) {
                if (item.family == BrowserFamily::Chromium) {
                    r.lines.append({QStringLiteral("note"), i18nc("@info", "%1: extensions of this browser do not work in %2, so they were not brought.", title, targetName)});
                } else if (out.extensions > 0) {
                    r.lines.append({QStringLiteral("ok"), i18ncp("@info", "%2: %1 extension brought. %3 may ask you to allow it.", "%2: %1 extensions brought. %3 may ask you to allow each one.", out.extensions, title, targetName)});
                }
            }
        }
        if (target.profile.isEmpty()) {
            r.lines.append({QStringLiteral("note"), i18nc("@info", "No supported browser is installed here, so only the bookmarks files were saved.")});
        }
        return r;
    }));
}

void Backend::importWifi()
{
    const int index = m_stepIndex - 1;
    setProgress(share(index, m_steps.size()), i18nc("@info progress", "Reading the saved Wi-Fi networks…"));
    const QString root = m_found.value(m_system).root;
    struct Result {
        QList<QPair<QString, QString>> lines;
    };
    auto *watcher = new QFutureWatcher<Result>(this);
    connect(watcher, &QFutureWatcher<Result>::finished, this, [this, watcher] {
        const Result r = watcher->result();
        watcher->deleteLater();
        for (const auto &line : r.lines) {
            addReport(line.first, line.second);
        }
        nextStep();
    });
    watcher->setFuture(QtConcurrent::run([root]() {
        Result r;
        const QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        QTemporaryDir stage(QString(runtime.isEmpty() ? QDir::tempPath() : runtime) + u"/migration-XXXXXX");
        if (!stage.isValid()) {
            r.lines.append({QStringLiteral("problem"), i18nc("@info", "The Wi-Fi networks could not be read.")});
            return r;
        }
        QProcess helper;
        helper.start(QStringLiteral("pkexec"), {QStringLiteral("/usr/libexec/@DISTRO_ID@/migration-helper"), QStringLiteral("wifi-export"), root, stage.path()});
        // The person may take a while to type the password.
        if (!helper.waitForFinished(300000) || helper.exitCode() != 0) {
            const bool refused = helper.exitCode() == 126 || helper.exitCode() == 127;
            r.lines.append({QStringLiteral("problem"),
                            refused ? i18nc("@info", "You did not allow reading the saved Wi-Fi networks, so none were brought.") : i18nc("@info", "The saved Wi-Fi networks could not be read.")});
            return r;
        }
        qDBusRegisterMetaType<SettingsMap>();
        QDBusConnection bus = QDBusConnection::systemBus();
        // The names of the networks this computer already knows.
        QSet<QByteArray> known;
        QDBusMessage list = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("/org/freedesktop/NetworkManager/Settings"),
                                                           QStringLiteral("org.freedesktop.NetworkManager.Settings"), QStringLiteral("ListConnections"));
        const QDBusMessage paths = bus.call(list, QDBus::Block, 20000);
        if (paths.type() != QDBusMessage::ReplyMessage) {
            r.lines.append({QStringLiteral("problem"), i18nc("@info", "The connection service is not running, so the Wi-Fi networks could not be added.")});
            return r;
        }
        const QDBusArgument pathList = paths.arguments().first().value<QDBusArgument>();
        pathList.beginArray();
        while (!pathList.atEnd()) {
            QDBusObjectPath path;
            pathList >> path;
            QDBusMessage get = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.NetworkManager"), path.path(), QStringLiteral("org.freedesktop.NetworkManager.Settings.Connection"),
                                                              QStringLiteral("GetSettings"));
            const QDBusMessage settings = bus.call(get, QDBus::Block, 20000);
            if (settings.type() == QDBusMessage::ReplyMessage) {
                SettingsMap map;
                settings.arguments().first().value<QDBusArgument>() >> map;
                known.insert(map.value(QStringLiteral("802-11-wireless")).value(QStringLiteral("ssid")).toByteArray());
            }
        }
        pathList.endArray();

        QStringList added;
        QStringList existing;
        QStringList notPossible;
        const QFileInfoList files = QDir(stage.path()).entryInfoList(QStringList{QStringLiteral("*.nmconnection")}, QDir::Files, QDir::Name);
        for (const QFileInfo &file : files) {
            QFile in(file.filePath());
            WifiNetwork network;
            if (!in.open(QIODevice::ReadOnly) || !parseWifiKeyfile(QString::fromUtf8(in.readAll()), &network)) {
                continue;
            }
            if (!network.problem.isEmpty()) {
                notPossible << network.name;
                continue;
            }
            if (known.contains(network.ssid)) {
                existing << network.name;
                continue;
            }
            QDBusMessage add = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("/org/freedesktop/NetworkManager/Settings"),
                                                              QStringLiteral("org.freedesktop.NetworkManager.Settings"), QStringLiteral("AddConnection2"));
            // Flag 1: stored for good, with the password.
            add << QVariant::fromValue(wifiSettings(network)) << 1u << QVariant::fromValue(QVariantMap());
            const QDBusMessage result = bus.call(add, QDBus::Block, 30000);
            if (result.type() == QDBusMessage::ReplyMessage) {
                added << network.name;
            } else {
                notPossible << network.name;
            }
        }
        if (!added.isEmpty()) {
            r.lines.append({QStringLiteral("ok"), i18ncp("@info %2 is a list of names", "%1 Wi-Fi network brought: %2.", "%1 Wi-Fi networks brought: %2.", int(added.size()), added.join(u", "))});
        }
        if (!existing.isEmpty()) {
            r.lines.append({QStringLiteral("note"), i18nc("@info %1 is a list of names", "Already known here and left as they are: %1.", existing.join(u", "))});
        }
        if (!notPossible.isEmpty()) {
            r.lines.append({QStringLiteral("note"), i18nc("@info %1 is a list of names", "Not brought, because they need an account or a setup this assistant cannot move: %1.", notPossible.join(u", "))});
        }
        if (added.isEmpty() && existing.isEmpty() && notPossible.isEmpty()) {
            r.lines.append({QStringLiteral("note"), i18nc("@info", "No saved Wi-Fi networks were found.")});
        }
        return r;
    }));
}

void Backend::installFlatpaks(const QStringList &ids, const QStringList &names)
{
    const int index = m_stepIndex - 1;
    const int total = m_steps.size();
    struct State {
        int position = 0;
        QStringList installed;
        QStringList failed;
        std::function<void()> next;
    };
    auto state = std::make_shared<State>();
    // The step function is kept alive by the process that is running; it
    // holds the state only through a weak link, so nothing owns itself.
    std::weak_ptr<State> weak = state;
    state->next = [=, this]() {
        const auto self = weak.lock();
        if (!self) {
            return;
        }
        if (self->position >= ids.size() || m_cancel) {
            if (!self->installed.isEmpty()) {
                addReport(QStringLiteral("ok"), i18ncp("@info %2 is a list of names", "%1 app installed: %2.", "%1 apps installed: %2.", int(self->installed.size()), self->installed.join(u", ")));
            }
            if (!self->failed.isEmpty()) {
                addReport(QStringLiteral("problem"), i18nc("@info %1 is a list of names", "These apps could not be installed: %1. You can find them in the Store.", self->failed.join(u", ")));
            }
            nextStep();
            return;
        }
        const int i = self->position;
        const QString name = i < names.size() ? names.at(i) : ids.at(i);
        setProgress((index + share(i, ids.size())) / total, i18nc("@info progress, %1 is an app, %2 and %3 numbers", "Installing %1 (%2 of %3)…", name, i + 1, ids.size()));
        auto *process = new QProcess(this);
        connect(process, &QProcess::finished, this, [this, self, process, name](int code) {
            (code == 0 ? self->installed : self->failed).append(name);
            process->deleteLater();
            ++self->position;
            // Back to the event loop first: this call returns before the next app starts.
            QMetaObject::invokeMethod(this, [self] { self->next(); }, Qt::QueuedConnection);
        });
        process->start(QStringLiteral("flatpak"), {QStringLiteral("install"), QStringLiteral("--system"), QStringLiteral("--noninteractive"), QStringLiteral("--assumeyes"), QStringLiteral("flathub"),
                                                   ids.at(i)});
    };
    // The state lives as long as this step: the finished handlers keep it.
    state->next();
}

void Backend::installNatives(const QStringList &names)
{
    const int index = m_stepIndex - 1;
    const int total = m_steps.size();
    setProgress(share(index, total), i18nc("@info progress", "Installing apps…"));
    auto ids = std::make_shared<QStringList>();
    // Without this PackageKit refuses at once instead of asking for the
    // password.
    PackageKit::Daemon::setHints(QStringLiteral("interactive=true"));
    auto *resolve = PackageKit::Daemon::resolve(names, PackageKit::Transaction::FilterArch | PackageKit::Transaction::FilterNewest | PackageKit::Transaction::FilterNotInstalled);
    connect(resolve, &PackageKit::Transaction::package, this, [ids](PackageKit::Transaction::Info, const QString &id) { ids->append(id); });
    connect(resolve, &PackageKit::Transaction::finished, this, [=, this](PackageKit::Transaction::Exit) {
        if (ids->isEmpty()) {
            addReport(QStringLiteral("problem"), i18nc("@info", "The apps could not be found. Check the connection and try again from the Store."));
            nextStep();
            return;
        }
        auto *install = PackageKit::Daemon::installPackages(*ids, PackageKit::Transaction::TransactionFlagOnlyTrusted);
        connect(install, &PackageKit::Transaction::percentageChanged, this, [=, this] {
            const uint percent = install->percentage();
            if (percent <= 100) {
                setProgress((index + percent / 100.0) / total, QString());
            }
        });
        auto failure = std::make_shared<bool>(false);
        connect(install, &PackageKit::Transaction::errorCode, this, [failure](PackageKit::Transaction::Error, const QString &) { *failure = true; });
        connect(install, &PackageKit::Transaction::finished, this, [=, this](PackageKit::Transaction::Exit status) {
            if (status == PackageKit::Transaction::ExitSuccess && !*failure) {
                addReport(QStringLiteral("ok"), i18ncp("@info", "%1 app installed.", "%1 apps installed.", int(ids->size())));
            } else {
                addReport(QStringLiteral("problem"), i18nc("@info", "The apps could not be installed. You did not allow it, or there is no connection. You can find them in the Store."));
            }
            nextStep();
        });
    });
}

}
