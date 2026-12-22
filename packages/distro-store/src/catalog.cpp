// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "catalog.h"

#include <AppStreamQt/spdx.h>

#include <KApplicationTrader>
#include <KConfig>
#include <KConfigGroup>
#include <KFormat>
#include <KIO/ApplicationLauncherJob>
#include <KIO/CommandLauncherJob>
#include <KLazyLocalizedString>
#include <KLocalizedString>
#include <KService>
#include <KSharedConfig>

#include <QCollator>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QIcon>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkInformation>
#include <QNetworkReply>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QtConcurrentRun>

#include <gio/gio.h>

using namespace Qt::StringLiterals;

namespace
{
Catalog *s_instance = nullptr;

struct Category {
    const char *id;
    KLazyLocalizedString name;
    const char *icon;
    QStringList freedesktop;
};

// Our categories and the freedesktop.org categories they gather.
const QList<Category> &categoryTable()
{
    static const QList<Category> table = {
        {"productivity", kli18nc("@title app category", "Productivity"), "applications-office-symbolic", {u"Office"_s, u"WordProcessor"_s, u"Spreadsheet"_s, u"Presentation"_s, u"ProjectManagement"_s, u"Finance"_s}},
        {"graphics", kli18nc("@title app category", "Graphics & Photos"), "applications-graphics-symbolic", {u"Graphics"_s, u"Photography"_s, u"2DGraphics"_s, u"3DGraphics"_s, u"RasterGraphics"_s, u"VectorGraphics"_s}},
        {"media", kli18nc("@title app category", "Music & Video"), "applications-multimedia-symbolic", {u"AudioVideo"_s, u"Audio"_s, u"Video"_s, u"Music"_s, u"Player"_s}},
        {"games", kli18nc("@title app category", "Games"), "applications-games-symbolic", {u"Game"_s}},
        {"internet", kli18nc("@title app category", "Internet"), "applications-internet-symbolic", {u"Network"_s, u"WebBrowser"_s, u"Email"_s, u"Chat"_s, u"InstantMessaging"_s, u"Feed"_s}},
        {"learning", kli18nc("@title app category", "Learning & Science"), "applications-education-symbolic", {u"Education"_s, u"Science"_s}},
        {"development", kli18nc("@title app category", "Developer Tools"), "applications-development-symbolic", {u"Development"_s, u"IDE"_s}},
        {"utilities", kli18nc("@title app category", "Utilities"), "applications-utilities-symbolic", {u"Utility"_s, u"System"_s, u"Accessibility"_s, u"FileTools"_s}},
    };
    return table;
}

// Software centres other than this one, and KDE's theme tools, which have
// no place in a system without those themes (ADR-0350, ADR-0374).
const QSet<QString> &blockedIds()
{
    static const QSet<QString> ids = {
        u"org.kde.discover"_s,
        u"org.kde.discover.desktop"_s,
        u"org.gnome.Software"_s,
        u"org.gnome.Software.desktop"_s,
        u"gnome-software.desktop"_s,
        u"org.kde.discover.flatpak"_s,
        u"org.kde.discover.packagekit"_s,
        u"org.kde.plasma-welcome"_s,
        u"org.kde.kinfocenter"_s,
        u"@DISTRO_ID@-store"_s,
    };
    return ids;
}

int sourceRank(const App *app)
{
    if (app->isInstalled()) {
        return 0;
    }
    switch (app->source()) {
    case App::Flatpak:
        return app->remote() == u"flathub"_s ? 1 : 2;
    case App::Ours:
        return 3;
    case App::Debian:
        return 4;
    case App::Local:
        return 0;
    }
    return 5;
}

// A licence in words: "Free software: GNU General Public License v3.0 or
// later", "Proprietary". Empty when the catalog does not say.
QString plainLicense(const QString &spdx)
{
    const QString text = spdx.trimmed();
    if (text.isEmpty() || text.compare(u"unknown"_s, Qt::CaseInsensitive) == 0) {
        return {};
    }
    if (text.contains(u"LicenseRef-proprietary"_s, Qt::CaseInsensitive)) {
        return i18nc("@info licence of an app", "Proprietary");
    }
    static const QRegularExpression separators(u"\\s+(AND|OR|WITH)\\s+|[()]"_s);
    QStringList names;
    QString rest = text;
    const auto parts = text.split(separators, Qt::SkipEmptyParts);
    for (QString part : parts) {
        part = part.trimmed();
        if (part.isEmpty()) {
            continue;
        }
        QString name = AppStream::SPDX::licenseName(AppStream::SPDX::asSpdxId(part));
        if (name.isEmpty()) {
            name = AppStream::SPDX::licenseName(part);
        }
        if (part.startsWith(u"LicenseRef"_s)) {
            continue;
        }
        names.append(name.isEmpty() ? part : name);
    }
    names.removeDuplicates();
    if (names.isEmpty()) {
        return {};
    }
    const QString joined = names.join(i18nc("@info separator between licence names", ", "));
    if (AppStream::SPDX::isFreeLicense(text)) {
        return i18nc("@info licence of an app, %1 the licence names", "Free software: %1", joined);
    }
    return joined;
}

QString appIdOf(const QString &id)
{
    QString result = id;
    if (result.endsWith(u".desktop"_s)) {
        result.chop(8);
    }
    return result;
}

// The newest download of apt's lists, to know whether they are old.
qint64 aptListsAge()
{
    QDir dir(u"/var/lib/apt/lists"_s);
    const auto files = dir.entryInfoList({u"*Release"_s}, QDir::Files);
    QDateTime newest;
    for (const QFileInfo &file : files) {
        if (!newest.isValid() || file.lastModified() > newest) {
            newest = file.lastModified();
        }
    }
    return newest.isValid() ? newest.secsTo(QDateTime::currentDateTime()) : -1;
}

constexpr qint64 flatpakMaxAge = 6 * 3600;
constexpr qint64 aptMaxAge = 24 * 3600;
}

struct Catalog::LoadResult {
    bool system = false;
    bool flatpak = false;
    QList<ComponentData> systemComponents;
    QString systemError;
    Flatpak::Snapshot snapshot;
    QHash<QString, QList<ComponentData>> remotes;
};

Catalog::Catalog(QObject *parent)
    : QObject(parent)
    , m_packageKit(new PackageKitBackend(this))
{
    s_instance = this;
    if (QNetworkInformation *info = QNetworkInformation::instance()) {
        connect(info, &QNetworkInformation::reachabilityChanged, this, &Catalog::stateChanged);
    }
    QFile featured(QStandardPaths::locate(QStandardPaths::GenericDataLocation, u"@DISTRO_ID@-store/featured"_s));
    if (featured.open(QIODevice::ReadOnly | QIODevice::Text)) {
        while (!featured.atEnd()) {
            const QString line = QString::fromUtf8(featured.readLine()).trimmed();
            if (!line.isEmpty() && !line.startsWith(u'#')) {
                m_featured.append(line);
            }
        }
    }
    loadEssential();
}

Catalog::~Catalog()
{
    for (GCancellable *cancellable : std::as_const(m_cancellables)) {
        g_cancellable_cancel(cancellable);
        g_object_unref(cancellable);
    }
    s_instance = nullptr;
}

Catalog *Catalog::instance()
{
    return s_instance;
}

void Catalog::start()
{
    load(true, true);
    rescanLocal();
}

namespace
{
qint64 sizeOfTree(const QString &path)
{
    const QFileInfo info(path);
    if (info.isFile()) {
        return info.size();
    }
    qint64 total = 0;
    QDirIterator files(path, QDir::Files | QDir::Hidden, QDirIterator::Subdirectories);
    while (files.hasNext()) {
        files.next();
        total += files.fileInfo().size();
    }
    return total;
}

QString applicationsFolder()
{
    return QDir::homePath() + u"/Applications"_s;
}
}

void Catalog::rescanLocal()
{
    const QString directory = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/applications"_s;
    QSet<QString> seen;
    const QFileInfoList files = QDir(directory).entryInfoList({u"@DISTRO_ID@-app-*.desktop"_s}, QDir::Files);
    for (const QFileInfo &file : files) {
        KConfig config(file.absoluteFilePath(), KConfig::SimpleConfig);
        KConfigGroup group = config.group(u"Desktop Entry"_s);
        if (group.readEntry("X-@DISTRO_BRAND@-Local-App", QString()) != u"true"_s) {
            continue;
        }
        const QString key = u"local:"_s + file.fileName();
        seen.insert(key);
        App *app = entry(App::Local, key, u"local."_s + file.completeBaseName());
        if (app->isBusy()) {
            continue;
        }
        App::Data values;
        values.name = group.readEntry("Name", file.completeBaseName());
        values.summary = group.readEntry("Comment", QString());
        values.icon = group.readEntry("Icon", QString());
        values.desktopId = file.fileName();
        values.ref = file.absoluteFilePath();
        values.version = group.readEntry("X-@DISTRO_BRAND@-Local-Version", QString());
        values.categories = Catalog::categoriesOf(group.readEntry("Categories", QString()).split(u';', Qt::SkipEmptyParts));
        app->setData(values);
        app->setSourceName(i18nc("@info where an app comes from", "A file you opened"));
        app->setRef(file.absoluteFilePath());
        const QString target = group.readEntry("X-@DISTRO_BRAND@-Local-Path", QString());
        app->setSizes(target.isEmpty() ? -1 : sizeOfTree(target), -1);
        app->setInstalled(true, file.absoluteFilePath());
    }
    for (App *app : std::as_const(m_all)) {
        if (app->source() == App::Local && !seen.contains(app->key()) && !app->isBusy()) {
            app->setInstalled(false);
        }
    }
    reindex();
    Q_EMIT appsChanged();
}

void Catalog::removeLocal(App *app)
{
    // The program itself goes only from the Applications folder; a menu
    // entry that points elsewhere is just taken out of the menu.
    app->setState(App::Removing, -1, {});
    KConfig config(app->ref(), KConfig::SimpleConfig);
    KConfigGroup group = config.group(u"Desktop Entry"_s);
    const QString target = group.readEntry("X-@DISTRO_BRAND@-Local-Path", QString());
    const QString icon = group.readEntry("X-@DISTRO_BRAND@-Local-Icon", QString());
    bool ok = true;
    const QString inside = QDir::cleanPath(applicationsFolder()) + u'/';
    if (!target.isEmpty() && QDir::cleanPath(target).startsWith(inside) && QFileInfo::exists(target)) {
        const QFileInfo info(target);
        ok = info.isDir() ? QDir(target).removeRecursively() : QFile::remove(target);
    }
    if (ok) {
        if (!icon.isEmpty() && icon.contains(u"/icons/@DISTRO_ID@-apps/"_s)) {
            QFile::remove(icon);
        }
        ok = QFile::remove(app->ref());
    }
    if (!ok) {
        app->setState(App::Idle);
        app->setError(i18nc("@info %1 is an app", "%1 could not be removed. Try again in a few minutes.", app->name()));
        return;
    }
    finishTask(app, App::Removing, true, Failure());
    app->setInstalled(false);
    reindex();
    Q_EMIT appsChanged();
}

bool Catalog::isOnline() const
{
    const QNetworkInformation *info = QNetworkInformation::instance();
    if (!info) {
        return true;
    }
    const auto reachability = info->reachability();
    return reachability == QNetworkInformation::Reachability::Online || reachability == QNetworkInformation::Reachability::Unknown;
}

QVariantList Catalog::notices() const
{
    QVariantList result;
    const QList<QPair<QString, QString>> all = {{m_flatpakNotice, m_flatpakDetails}, {m_packageNotice, m_packageDetails}, {m_systemNotice, QString()}};
    for (const auto &[text, details] : all) {
        if (!text.isEmpty()) {
            result.append(QVariantMap{{u"text"_s, text}, {u"details"_s, details.trimmed()}});
        }
    }
    return result;
}

QVariantList Catalog::categories() const
{
    QVariantList result;
    for (const Category &category : categoryTable()) {
        result.append(QVariantMap{
            {u"id"_s, QString::fromLatin1(category.id)},
            {u"name"_s, category.name.toString()},
            {u"icon"_s, QString::fromLatin1(category.icon)},
        });
    }
    return result;
}

QStringList Catalog::categoriesOf(const QStringList &freedesktop)
{
    QStringList result;
    for (const Category &category : categoryTable()) {
        for (const QString &name : freedesktop) {
            if (category.freedesktop.contains(name)) {
                result.append(QString::fromLatin1(category.id));
                break;
            }
        }
    }
    return result;
}

bool Catalog::isWorking() const
{
    if (m_updatingAll) {
        return true;
    }
    return std::any_of(m_all.cbegin(), m_all.cend(), [](const App *app) {
        return app->isBusy();
    });
}

// What the lists of this window add up to; only when the helper is not
// there (a build that is not installed).
int Catalog::countOfLists() const
{
    int count = m_sharedUpdates.size();
    for (const App *app : m_all) {
        if (app->source() == App::Flatpak && app->isUpdatable()) {
            ++count;
        }
    }
    return count;
}

// The number of app updates (ADR-0456, Nightly 3): the same helper the dock
// reads for the Store's badge. System updates live in Settings only. The stamp file tells the session that a
// check has just finished, so it counts again.
void Catalog::refreshUpdateCount()
{
    const QString helper = QStringLiteral(UPDATES_COUNT_HELPER);
    if (!QFileInfo(helper).isExecutable()) {
        const int count = countOfLists();
        if (count != m_updateCount) {
            m_updateCount = count;
            Q_EMIT updatesChanged();
        }
        return;
    }
    auto process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process](int exitCode) {
        process->deleteLater();
        bool ok = false;
        const int count = QString::fromUtf8(process->readAllStandardOutput()).trimmed().toInt(&ok);
        if (exitCode != 0 || !ok) {
            return;
        }
        if (count != m_updateCount) {
            m_updateCount = count;
            Q_EMIT updatesChanged();
        }
        const QString stamp = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + u"/@DISTRO_ID@/updates-stamp"_s;
        QDir().mkpath(QFileInfo(stamp).path());
        QFile file(stamp);
        if (file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            file.write(QByteArray::number(count) + '\n');
        }
    });
    process->start(helper, {u"apps"_s});
}

QStringList Catalog::systemUpdateNames() const
{
    QStringList names;
    for (const auto &update : m_systemUpdates) {
        names.append(update.name);
    }
    names.sort();
    return names;
}

void Catalog::load(bool system, bool flatpak)
{
    auto watcher = new QFutureWatcher<LoadResult>(this);
    connect(watcher, &QFutureWatcher<LoadResult>::finished, this, [this, watcher] {
        watcher->deleteLater();
        apply(watcher->result());
    });
    watcher->setFuture(QtConcurrent::run([system, flatpak] {
        LoadResult result;
        result.system = system;
        result.flatpak = flatpak;
        if (system) {
            result.systemComponents = AppStreamLoader::loadSystem(&result.systemError);
        }
        if (flatpak) {
            result.snapshot = Flatpak::snapshot();
            QSet<QString> seen;
            for (const Flatpak::Remote &remote : std::as_const(result.snapshot.remotes)) {
                if (seen.contains(remote.name)) {
                    continue;
                }
                seen.insert(remote.name);
                QString error;
                result.remotes.insert(remote.name, AppStreamLoader::loadRemote(remote.appstreamDir, remote.name, &error));
            }
        }
        return result;
    }));
}

bool Catalog::hidden(const ComponentData &data) const
{
    if (blockedIds().contains(data.id) || blockedIds().contains(appIdOf(data.desktopId))) {
        return true;
    }
    static const QRegularExpression kdeThemes(u"\\b(Plasma|Breeze|Oxygen|Kvantum)\\b"_s);
    return kdeThemes.match(data.name).hasMatch();
}

QString Catalog::nameFor(const QString &desktopId, const QString &fallback) const
{
    static const KSharedConfigPtr names = [] {
        const QString path = QStandardPaths::locate(QStandardPaths::GenericDataLocation, u"@DISTRO_ID@/app-names"_s);
        return KSharedConfig::openConfig(path.isEmpty() ? u"/dev/null"_s : path, KConfig::SimpleConfig);
    }();
    if (desktopId.isEmpty()) {
        return fallback;
    }
    return names->group(appIdOf(desktopId)).readEntry("Name", fallback);
}

App *Catalog::entry(App::Source source, const QString &key, const QString &appId)
{
    if (App *existing = m_byKey.value(key)) {
        return existing;
    }
    auto app = new App(source, key, appId, this);
    m_all.append(app);
    m_byKey.insert(key, app);
    return app;
}

void Catalog::applyComponent(App *app, const ComponentData &data)
{
    App::Data values;
    values.name = nameFor(data.desktopId, data.name);
    values.summary = data.summary;
    values.description = data.description;
    values.icon = data.icon.isEmpty() ? appIdOf(data.id) : data.icon;
    if (!data.remoteIcon.isEmpty()) {
        registerRemoteIcon(values.icon, data.remoteIcon);
    }
    values.developer = data.developer;
    values.license = plainLicense(data.license);
    values.homepage = data.homepage;
    values.screenshots = data.screenshots;
    values.keywords = data.keywords;
    values.categories = categoriesOf(data.categories);
    values.version = data.version;
    values.desktopId = data.desktopId.isEmpty() && app->source() == App::Flatpak ? data.id + u".desktop"_s : data.desktopId;
    values.packageName = data.packageName;
    if (app->source() == App::Flatpak) {
        values.remote = data.origin;
        values.ref = data.flatpakRef.isEmpty() ? u"app/%1/%2/stable"_s.arg(data.id, Flatpak::defaultArch()) : data.flatpakRef;
        values.userInstallation = app->userInstallation();
    }
    app->setData(values);
}

void Catalog::apply(const LoadResult &result)
{
    if (result.system) {
        if (result.systemComponents.isEmpty() && !result.systemError.isEmpty()) {
            qWarning("Store: the system catalog could not be read: %s", qPrintable(result.systemError));
        }
        for (const ComponentData &data : result.systemComponents) {
            if (data.packageName.isEmpty() || hidden(data)) {
                continue;
            }
            const bool ours = data.packageName.startsWith(u"@DISTRO_ID@-"_s) || data.origin.contains(u"@DISTRO_ID@"_s, Qt::CaseInsensitive);
            App *app = entry(ours ? App::Ours : App::Debian, u"deb:%1:%2"_s.arg(data.packageName, data.id), appIdOf(data.id));
            applyComponent(app, data);
            app->setSourceName(ours ? u"@DISTRO_NAME@"_s : u"Debian"_s);
            app->setRemovable(!m_essential.contains(data.packageName));
            const QString installedId = m_installedPackages.value(data.packageName);
            app->setInstalled(!installedId.isEmpty(), installedId);
        }
    }
    if (result.flatpak) {
        m_remotes.clear();
        QSet<QString> seen;
        for (const Flatpak::Remote &remote : result.snapshot.remotes) {
            if (!seen.contains(remote.name)) {
                seen.insert(remote.name);
                m_remotes.append(remote);
            }
        }
        for (const Flatpak::Remote &remote : std::as_const(m_remotes)) {
            const QString sourceName = remote.name == u"flathub"_s || remote.title.isEmpty() ? (remote.name == u"flathub"_s ? u"Flathub"_s : remote.name) : remote.title;
            for (const ComponentData &data : result.remotes.value(remote.name)) {
                if (hidden(data)) {
                    continue;
                }
                App *app = entry(App::Flatpak, u"flatpak:%1:%2"_s.arg(remote.name, appIdOf(data.id)), appIdOf(data.id));
                if (!app->isInstalled()) {
                    app->setUserInstallation(remote.user);
                }
                applyComponent(app, data);
                app->setSourceName(sourceName);
            }
        }
        markInstalledFlatpaks(result.snapshot.installed);
        m_flatpakNotice.clear();
        if (!result.snapshot.error.isEmpty() && m_remotes.isEmpty()) {
            m_flatpakNotice = i18nc("@info", "Apps from Flathub cannot be shown: the app service of this computer did not answer.");
        }
    }
    reindex();
    const bool first = m_loading;
    m_loading = false;
    Q_EMIT stateChanged();
    Q_EMIT appsChanged();
    Q_EMIT featuredChanged();
    if (first) {
        loadInstalledPackages();
        refreshFromNetwork();
    }
    if (!m_pendingApp.isEmpty()) {
        const QString pending = m_pendingApp;
        m_pendingApp.clear();
        showApp(pending);
    }
}

void Catalog::markInstalledFlatpaks(const QList<Flatpak::InstalledApp> &installed)
{
    QSet<QString> installedKeys;
    for (const Flatpak::InstalledApp &item : installed) {
        if (blockedIds().contains(item.id)) {
            continue;
        }
        const QString key = u"flatpak:%1:%2"_s.arg(item.origin, item.id);
        installedKeys.insert(key);
        App *app = m_byKey.value(key);
        if (!app) {
            // Installed, but not in the remote's list (yet): what the
            // installation itself says about it.
            app = entry(App::Flatpak, key, item.id);
            App::Data values;
            values.name = item.name.isEmpty() ? item.id : item.name;
            values.summary = item.summary;
            values.icon = item.id;
            values.license = plainLicense(item.license);
            values.remote = item.origin;
            values.ref = item.ref;
            values.desktopId = item.id + u".desktop"_s;
            values.userInstallation = item.user;
            app->setData(values);
            app->setSourceName(item.origin == u"flathub"_s ? u"Flathub"_s : item.origin);
        }
        app->setRef(item.ref);
        app->setUserInstallation(item.user);
        if (!item.version.isEmpty()) {
            app->setVersion(item.version);
        }
        app->setSizes(item.installedSize, -1);
        app->setInstalled(true, item.ref);
    }
    for (App *app : std::as_const(m_all)) {
        if (app->source() == App::Flatpak && app->isInstalled() && !installedKeys.contains(app->key()) && !app->isBusy()) {
            app->setInstalled(false);
        }
    }
}

void Catalog::reindex()
{
    m_byId.clear();
    for (App *app : std::as_const(m_all)) {
        // An app removed from a file is gone; nothing offers it again.
        if (app->source() == App::Local && !app->isInstalled() && !app->isBusy()) {
            continue;
        }
        App *&best = m_byId[app->appId()];
        if (!best || sourceRank(app) < sourceRank(best) || (sourceRank(app) == sourceRank(best) && app->isBusy())) {
            best = app;
        }
    }
    m_shown = m_byId.values();
    QCollator collator;
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(m_shown.begin(), m_shown.end(), [&collator](const App *left, const App *right) {
        return collator.compare(left->name(), right->name()) < 0;
    });
}

void Catalog::loadEssential()
{
    // What the system itself is made of: the dependencies of the
    // @DISTRO_NAME@ packages. Such an app has no Remove button.
    QFile status(u"/var/lib/dpkg/status"_s);
    if (!status.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return;
    }
    // dpkg's database: stanzas of "Field: value" lines, continuation lines
    // starting with a space, an empty line between stanzas.
    bool ours = false;
    bool installed = false;
    QString depends;
    QString field;
    auto finish = [&] {
        if (ours && installed) {
            const auto alternatives = depends.split(QRegularExpression(u"[,|]"_s), Qt::SkipEmptyParts);
            for (const QString &alternative : alternatives) {
                const QString name = alternative.trimmed().section(u' ', 0, 0).section(u':', 0, 0);
                if (!name.isEmpty()) {
                    m_essential.insert(name);
                }
            }
        }
        ours = false;
        installed = false;
        depends.clear();
        field.clear();
    };
    while (!status.atEnd()) {
        const QString line = QString::fromUtf8(status.readLine()).chopped(1);
        if (line.isEmpty()) {
            finish();
            continue;
        }
        if (line.startsWith(u' ')) {
            if (field == u"Depends"_s) {
                depends += line;
            }
            continue;
        }
        field = line.section(u':', 0, 0);
        const QString value = line.section(u':', 1).trimmed();
        if (field == u"Package"_s) {
            ours = value.startsWith(u"@DISTRO_ID@-"_s);
        } else if (field == u"Status"_s) {
            installed = value == u"install ok installed"_s;
        } else if (field == u"Depends"_s) {
            depends = value;
        }
    }
    finish();
}

void Catalog::loadInstalledPackages()
{
    if (!m_packageKit->available()) {
        m_packageNotice = i18nc("@info", "Apps from Debian cannot be shown right now. Restart this computer, then open the Store again.");
        Q_EMIT stateChanged();
        return;
    }
    m_packageKit->installed([this](const PackageKitBackend::Installed &installed, const Failure &failure) {
        if (failure.kind != Failure::None && installed.ids.isEmpty()) {
            m_packageNotice = i18nc("@info", "Whether apps from Debian are installed could not be read. Open the Store again to retry.");
            Q_EMIT stateChanged();
            return;
        }
        m_installedPackages = installed.ids;
        for (App *app : std::as_const(m_all)) {
            if (app->source() == App::Flatpak || app->source() == App::Local || app->isBusy()) {
                continue;
            }
            const QString id = m_installedPackages.value(app->packageName());
            app->setInstalled(!id.isEmpty(), id);
        }
        reindex();
        Q_EMIT appsChanged();
    });
}

void Catalog::refreshFromNetwork()
{
    if (m_refreshedOnce) {
        return;
    }
    m_refreshedOnce = true;

    for (const Flatpak::Remote &remote : std::as_const(m_remotes)) {
        if (remote.appstreamAge >= 0 && remote.appstreamAge < flatpakMaxAge) {
            continue;
        }
        ++m_refreshing;
        Q_EMIT stateChanged();
        auto watcher = new QFutureWatcher<Failure>(this);
        connect(watcher, &QFutureWatcher<Failure>::finished, this, [this, watcher, remote] {
            watcher->deleteLater();
            const Failure failure = watcher->result();
            --m_refreshing;
            if (failure.kind == Failure::None) {
                m_flatpakNotice.clear();
                m_flatpakDetails.clear();
                load(false, true);
            } else {
                const bool empty = std::none_of(m_all.cbegin(), m_all.cend(), [&remote](const App *app) {
                    return app->source() == App::Flatpak && app->remote() == remote.name && !app->isInstalled();
                });
                const QString source = remote.name == u"flathub"_s ? u"Flathub"_s : remote.name;
                if (failure.kind == Failure::Network && !isOnline()) {
                    m_flatpakNotice = empty ? i18nc("@info %1 is a source of apps", "Apps from %1 appear when this computer is connected to the internet.", source)
                                            : i18nc("@info %1 is a source of apps", "This computer is offline: the apps from %1 are shown as they were last time.", source);
                } else if (failure.kind == Failure::Network) {
                    m_flatpakNotice = i18nc("@info %1 is a source of apps", "%1 could not be reached. Its apps are shown as they were last time; open the Store again later.", source);
                } else {
                    m_flatpakNotice = i18nc("@info %1 is a source of apps", "The list of apps from %1 could not be updated. The apps you have still work. Open the Store again later.", source);
                    m_flatpakDetails = failure.detail;
                }
                qWarning("Store: refreshing %s failed: %s", qPrintable(remote.name), qPrintable(failure.detail));
            }
            Q_EMIT stateChanged();
        });
        watcher->setFuture(QtConcurrent::run([remote] {
            Failure failure;
            Flatpak::refreshCatalog(remote.name, remote.user, &failure);
            return failure;
        }));
    }

    const qint64 age = aptListsAge();
    if (m_packageKit->available() && (age < 0 || age > aptMaxAge)) {
        ++m_refreshing;
        Q_EMIT stateChanged();
        m_packageKit->refresh([this](bool ok, const Failure &failure) {
            --m_refreshing;
            if (ok) {
                m_packageNotice.clear();
                m_packageDetails.clear();
                load(true, false);
                loadInstalledPackages();
                checkUpdates();
            } else if (failure.kind == Failure::Network) {
                m_packageNotice = isOnline() ? i18nc("@info", "Debian could not be reached. Its apps are shown as they were last time.")
                                             : i18nc("@info", "This computer is offline: the apps from Debian are shown as they were last time.");
            } else if (failure.kind != Failure::Cancelled) {
                m_packageNotice = i18nc("@info", "The list of apps from Debian could not be updated. The apps you have still work. Open the Store again later.");
                m_packageDetails = failure.detail;
            }
            Q_EMIT stateChanged();
        });
    }

    fetchPopular();
    checkUpdates();
}

void Catalog::fetchPopular()
{
    const bool flathub = std::any_of(m_remotes.cbegin(), m_remotes.cend(), [](const Flatpak::Remote &remote) {
        return remote.name == u"flathub"_s;
    });
    if (!flathub) {
        return;
    }
    if (!m_network) {
        m_network = new QNetworkAccessManager(this);
    }
    // The most installed apps of the last weeks, from Flathub's own
    // website: the one request the Store makes besides the sources.
    QNetworkRequest request(QUrl(u"https://flathub.org/api/v2/collection/popular?page=1&per_page=36"_s));
    request.setHeader(QNetworkRequest::UserAgentHeader, u"@DISTRO_ID@-store"_s);
    request.setTransferTimeout(15000);
    QNetworkReply *reply = m_network->get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            return;
        }
        const QJsonArray hits = QJsonDocument::fromJson(reply->readAll()).object().value(u"hits"_s).toArray();
        QStringList ids;
        for (const QJsonValue &hit : hits) {
            const QString id = hit.toObject().value(u"app_id"_s).toString();
            if (!id.isEmpty()) {
                ids.append(id);
            }
        }
        m_popular = ids;
        Q_EMIT featuredChanged();
    });
}

App *Catalog::appById(const QString &appId) const
{
    const QString id = appIdOf(appId);
    if (App *app = m_byId.value(id)) {
        return app;
    }
    // Links from Search come as appstream://ID, and QUrl writes the host
    // of a URL in lower case: "org.gimp.gimp" for "org.gimp.GIMP".
    for (auto it = m_byId.cbegin(); it != m_byId.cend(); ++it) {
        if (it.key().compare(id, Qt::CaseInsensitive) == 0) {
            return it.value();
        }
    }
    return nullptr;
}

void Catalog::showApp(const QString &appId)
{
    if (m_loading) {
        m_pendingApp = appId;
        return;
    }
    if (App *app = appById(appId)) {
        Q_EMIT appRequested(app);
    } else {
        Q_EMIT message(i18nc("@info", "This app is not in the Store's list."));
    }
}

bool Catalog::hasIcon(const QString &name) const
{
    if (name.isEmpty()) {
        return false;
    }
    return name.startsWith(u'/') ? QFile::exists(name) : QIcon::hasThemeIcon(name);
}

QUrl Catalog::originalIcon(const QString &name) const
{
    if (name.isEmpty() || name.startsWith(u"@DISTRO_ID@-"_s)) {
        return {};
    }
    if (name.startsWith(u'/')) {
        return QUrl::fromLocalFile(name);
    }
    if (const auto cached = m_originalIcons.constFind(name); cached != m_originalIcons.cend()) {
        // A remote picture already downloaded; refreshed quietly when old.
        const QString file = cached->toLocalFile();
        if (!file.isEmpty() && QFileInfo::exists(file) && QFileInfo(file).lastModified().daysTo(QDateTime::currentDateTime()) >= 7) {
            fetchIcon(name, m_remoteIcons.value(name));
        }
        return *cached;
    }
    QString found;
    const QStringList dataDirs = QStandardPaths::standardLocations(QStandardPaths::GenericDataLocation);
    for (const QString &dir : dataDirs) {
        const QString svg = dir + u"/icons/hicolor/scalable/apps/"_s + name + u".svg"_s;
        if (QFile::exists(svg)) {
            found = svg;
            break;
        }
    }
    if (found.isEmpty()) {
        // The smallest fixed size that is large enough for a tile, else the
        // largest there is.
        static const int sizes[] = {64, 96, 128, 256, 512, 48, 32, 24, 22, 16};
        for (const int size : sizes) {
            for (const QString &dir : dataDirs) {
                const QString png = dir + u"/icons/hicolor/%1x%1/apps/"_s.arg(size) + name + u".png"_s;
                if (QFile::exists(png)) {
                    found = png;
                    break;
                }
            }
            if (!found.isEmpty()) {
                break;
            }
        }
    }
    if (found.isEmpty()) {
        const QString remote = m_remoteIcons.value(name);
        if (!remote.isEmpty()) {
            const QString file = iconCacheFile(remote);
            if (QFileInfo::exists(file)) {
                const QUrl url = QUrl::fromLocalFile(file);
                m_originalIcons.insert(name, url);
                // Older than a week: a new copy is fetched for next time.
                if (QFileInfo(file).lastModified().daysTo(QDateTime::currentDateTime()) >= 7) {
                    fetchIcon(name, remote);
                }
                return url;
            }
            // Nothing on disk yet: fetch it and ask the tiles again when it
            // arrives. Meanwhile the tile shows its generic symbol.
            fetchIcon(name, remote);
            return {};
        }
    }
    const QUrl url = found.isEmpty() ? QUrl() : QUrl::fromLocalFile(found);
    m_originalIcons.insert(name, url);
    return url;
}

void Catalog::registerRemoteIcon(const QString &name, const QString &url)
{
    if (name.isEmpty() || url.isEmpty()) {
        return;
    }
    // A new address for the same name (an app changed its icon): the old
    // file stays in the cache until the system clears it.
    if (m_remoteIcons.value(name) != url) {
        m_remoteIcons.insert(name, url);
        m_originalIcons.remove(name);
        m_iconAttempts.remove(name);
    }
}

QString Catalog::iconCacheFile(const QString &url) const
{
    QString suffix = u".png"_s;
    const QString path = QUrl(url).path();
    for (const QString &candidate : {u".png"_s, u".svg"_s, u".jpg"_s, u".jpeg"_s, u".webp"_s}) {
        if (path.endsWith(candidate, Qt::CaseInsensitive)) {
            suffix = candidate;
            break;
        }
    }
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + u"/icons"_s;
    const QByteArray digest = QCryptographicHash::hash(url.toUtf8(), QCryptographicHash::Sha1).toHex();
    return dir + u'/' + QString::fromLatin1(digest) + suffix;
}

void Catalog::fetchIcon(const QString &name, const QString &url) const
{
    if (url.isEmpty() || m_iconAttempts.contains(name)) {
        return;
    }
    m_iconAttempts.insert(name);
    if (!m_iconNetwork) {
        m_iconNetwork = new QNetworkAccessManager(const_cast<Catalog *>(this));
    }
    QNetworkRequest request = QNetworkRequest(QUrl(url));
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    QNetworkReply *reply = m_iconNetwork->get(request);
    // A tile picture, not a download: nothing larger than 2 MB is kept.
    connect(reply, &QNetworkReply::finished, const_cast<Catalog *>(this), [this, reply, name]() {
        auto *catalog = const_cast<Catalog *>(this);
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            qWarning("Store: the icon of %s could not be downloaded: %s", qPrintable(name), qPrintable(reply->errorString()));
            return;
        }
        const QByteArray data = reply->readAll();
        if (data.isEmpty() || data.size() > 2 * 1024 * 1024) {
            return;
        }
        const QString url = catalog->m_remoteIcons.value(name);
        const QString file = catalog->iconCacheFile(url);
        QDir().mkpath(QFileInfo(file).absolutePath());
        QSaveFile out(file);
        if (!out.open(QIODevice::WriteOnly) || out.write(data) != data.size() || !out.commit()) {
            qWarning("Store: the icon of %s could not be saved", qPrintable(name));
            return;
        }
        catalog->m_originalIcons.remove(name);
        ++catalog->m_iconRevision;
        Q_EMIT catalog->iconChanged();
    });
}

QString Catalog::formatSize(qint64 bytes) const
{
    if (bytes < 0) {
        return {};
    }
    return KFormat().formatByteSize(double(bytes), 1, KFormat::MetricBinaryDialect);
}

QString Catalog::explain(const Failure &failure, App *app, App::State state, QString *details) const
{
    const QString name = app ? app->name() : QString();
    const QString source = app ? app->sourceName() : QString();
    QString sentence;
    switch (failure.kind) {
    case Failure::None:
    case Failure::Cancelled:
        return {};
    case Failure::Network:
        if (!isOnline()) {
            sentence = i18nc("@info", "This computer is not connected to the internet. Connect it, then try again.");
        } else if (source.isEmpty()) {
            sentence = i18nc("@info", "The source of the apps could not be reached. Try again in a few minutes.");
        } else {
            sentence = i18nc("@info %1 is a source of apps", "%1 could not be reached. Try again in a few minutes.", source);
        }
        break;
    case Failure::NoSpace:
        sentence = i18nc("@info", "There is not enough free space on this computer. Remove some files or apps, then try again.");
        break;
    case Failure::NotAllowed:
        sentence = i18nc("@info", "Nothing was changed: the password was not entered, or this account may not install apps.");
        break;
    case Failure::NotFound:
        sentence = i18nc("@info %1 is an app, %2 a source of apps", "%1 is no longer offered by %2.", name, source);
        break;
    case Failure::Busy:
        sentence = i18nc("@info", "Another installation or update is running. Try again when it has finished.");
        break;
    case Failure::Needed:
        sentence = state == App::Removing ? i18nc("@info %1 is an app", "%1 is needed by other apps or by the system, so it stays.", name)
                                          : i18nc("@info %1 is an app", "%1 needs something that is not available right now.", name);
        break;
    case Failure::Other:
        switch (state) {
        case App::Removing:
            sentence = i18nc("@info %1 is an app", "%1 could not be removed. Try again in a few minutes.", name);
            break;
        case App::Updating:
            sentence = i18nc("@info %1 is an app", "%1 could not be updated. Try again in a few minutes.", name);
            break;
        default:
            sentence = i18nc("@info %1 is an app", "%1 could not be installed. Try again in a few minutes.", name);
            break;
        }
        break;
    }
    if (details && failure.kind == Failure::Other) {
        *details = failure.detail.trimmed();
    }
    return sentence;
}

void Catalog::finishTask(App *app, App::State state, bool ok, const Failure &failure)
{
    const QString name = app->name();
    if (ok) {
        app->setState(App::Idle);
        switch (state) {
        case App::Installing:
            Q_EMIT message(i18nc("@info %1 is an app", "%1 is installed.", name));
            break;
        case App::Removing:
            Q_EMIT message(i18nc("@info %1 is an app", "%1 is removed.", name));
            break;
        case App::Updating:
            app->setUpdate(false);
            Q_EMIT message(i18nc("@info %1 is an app", "%1 is up to date.", name));
            break;
        default:
            break;
        }
    } else {
        app->setState(App::Idle);
        QString details;
        const QString sentence = explain(failure, app, state, &details);
        app->setError(sentence, details);
    }
    // What is installed now, read again from the source.
    if (app->source() == App::Flatpak) {
        auto watcher = new QFutureWatcher<Flatpak::Snapshot>(this);
        connect(watcher, &QFutureWatcher<Flatpak::Snapshot>::finished, this, [this, watcher] {
            watcher->deleteLater();
            markInstalledFlatpaks(watcher->result().installed);
            reindex();
            Q_EMIT appsChanged();
            Q_EMIT updatesChanged();
        });
        watcher->setFuture(QtConcurrent::run(&Flatpak::snapshot));
    } else {
        loadInstalledPackages();
    }
    Q_EMIT updatesChanged();
}

void Catalog::runFlatpak(App *app, App::State state, Flatpak::Operation operation)
{
    // A new app goes where its remote is: the system's installation,
    // unless the remote is only the user's.
    bool user = app->userInstallation();
    if (operation == Flatpak::Operation::Install) {
        user = std::none_of(m_remotes.cbegin(), m_remotes.cend(), [app](const Flatpak::Remote &remote) {
            return remote.name == app->remote() && !remote.user;
        });
    }
    const QList<Flatpak::Task> tasks = {{operation, app->remote(), app->ref(), user}};
    GCancellable *cancellable = g_cancellable_new();
    m_cancellables.insert(app, cancellable);
    app->setState(state, -1, {});
    app->setCanCancel(true);
    reindex();
    Q_EMIT appsChanged();

    auto watcher = new QFutureWatcher<Failure>(this);
    connect(watcher, &QFutureWatcher<Failure>::finished, this, [this, watcher, app, state, cancellable] {
        watcher->deleteLater();
        m_cancellables.remove(app);
        g_object_unref(cancellable);
        const Failure failure = watcher->result();
        finishTask(app, state, failure.kind == Failure::None, failure);
    });
    watcher->setFuture(QtConcurrent::run([this, tasks, app, cancellable] {
        Failure failure;
        Flatpak::run(
            tasks,
            [this, app](int progress, const QString &) {
                QMetaObject::invokeMethod(this, [app, progress] {
                    app->setProgress(progress);
                }, Qt::QueuedConnection);
            },
            cancellable,
            &failure);
        return failure;
    }));
}

void Catalog::install(App *app)
{
    if (!app || app->isBusy() || app->isInstalled()) {
        return;
    }
    app->clearError();
    if (app->source() == App::Local) {
        return;
    }
    if (app->source() == App::Flatpak) {
        runFlatpak(app, App::Installing, Flatpak::Operation::Install);
        return;
    }
    app->setState(App::Installing, -1, {});
    m_packageKit->install(
        app->packageName(),
        [app](int percent, bool cancellable) {
            app->setProgress(percent);
            app->setCanCancel(cancellable);
        },
        [this, app](bool ok, const Failure &failure) {
            finishTask(app, App::Installing, ok, failure);
        });
}

void Catalog::remove(App *app)
{
    if (!app || app->isBusy() || !app->isRemovable()) {
        return;
    }
    app->clearError();
    if (app->source() == App::Local) {
        removeLocal(app);
        return;
    }
    if (app->source() == App::Flatpak) {
        runFlatpak(app, App::Removing, Flatpak::Operation::Remove);
        return;
    }
    app->setState(App::Removing, -1, {});
    m_packageKit->remove(
        app->installedId(),
        [app](int percent, bool cancellable) {
            app->setProgress(percent);
            app->setCanCancel(cancellable);
        },
        [this, app](bool ok, const Failure &failure) {
            finishTask(app, App::Removing, ok, failure);
        });
}

void Catalog::update(App *app)
{
    if (!app || app->isBusy() || !app->isUpdatable()) {
        return;
    }
    app->clearError();
    if (app->source() == App::Flatpak) {
        runFlatpak(app, App::Updating, Flatpak::Operation::Update);
        return;
    }
    QStringList ids;
    for (const auto &update : std::as_const(m_systemUpdates)) {
        if (update.name == app->packageName()) {
            ids.append(update.id);
        }
    }
    if (ids.isEmpty()) {
        return;
    }
    app->setState(App::Updating, -1, {});
    m_packageKit->update(
        ids,
        [app](int percent, bool cancellable) {
            app->setProgress(percent);
            app->setCanCancel(cancellable);
        },
        [this, app](bool ok, const Failure &failure) {
            finishTask(app, App::Updating, ok, failure);
            checkUpdates();
        });
}

void Catalog::cancel(App *app)
{
    if (!app || !app->isBusy()) {
        return;
    }
    if (GCancellable *cancellable = m_cancellables.value(app)) {
        g_cancellable_cancel(cancellable);
    } else if (app->source() != App::Flatpak) {
        m_packageKit->cancel(app->packageName());
    }
}

void Catalog::open(App *app)
{
    if (!app || !app->isInstalled()) {
        return;
    }
    KService::Ptr service = KService::serviceByDesktopName(appIdOf(app->desktopId()));
    if (!service && !app->desktopId().isEmpty()) {
        service = KService::serviceByStorageId(app->desktopId());
    }
    if (!service && app->source() == App::Local) {
        QProcess::startDetached(u"gio"_s, {u"launch"_s, app->ref()});
        return;
    }
    if (service) {
        auto job = new KIO::ApplicationLauncherJob(service);
        connect(job, &KJob::result, this, [this, app](KJob *job) {
            if (job->error()) {
                app->setError(i18nc("@info %1 is an app", "%1 could not be opened.", app->name()));
            }
        });
        job->start();
        return;
    }
    if (app->source() == App::Flatpak) {
        const QString ref = app->ref();
        const bool user = app->userInstallation();
        auto watcher = new QFutureWatcher<Failure>(this);
        connect(watcher, &QFutureWatcher<Failure>::finished, this, [this, watcher, app] {
            watcher->deleteLater();
            if (watcher->result().kind != Failure::None) {
                app->setError(i18nc("@info %1 is an app", "%1 could not be opened.", app->name()));
            }
        });
        watcher->setFuture(QtConcurrent::run([ref, user] {
            Failure failure;
            Flatpak::launch(ref, user, &failure);
            return failure;
        }));
        return;
    }
    app->setError(i18nc("@info %1 is an app", "%1 has no window to open.", app->name()));
}

void Catalog::requestDetails(App *app)
{
    if (!app || app->detailsRequested()) {
        return;
    }
    app->setDetailsRequested(true);
    if (app->source() == App::Local) {
        return;
    }
    if (app->source() == App::Flatpak) {
        if (app->isInstalled()) {
            return;
        }
        const QString remote = app->remote();
        const QString ref = app->ref();
        using Sizes = QPair<qint64, qint64>;
        auto watcher = new QFutureWatcher<Sizes>(this);
        connect(watcher, &QFutureWatcher<Sizes>::finished, this, [watcher, app] {
            watcher->deleteLater();
            const Sizes sizes = watcher->result();
            if (sizes.first >= 0) {
                app->setSizes(sizes.first, sizes.second);
            } else {
                // Asked again the next time the page opens.
                app->setDetailsRequested(false);
            }
        });
        watcher->setFuture(QtConcurrent::run([remote, ref] {
            qint64 download = -1;
            qint64 installed = -1;
            Failure failure;
            if (!Flatpak::remoteSize(remote, ref, &download, &installed, &failure)) {
                return Sizes(-1, -1);
            }
            return Sizes(installed, download);
        }));
        return;
    }
    if (!m_packageKit->available()) {
        return;
    }
    m_packageKit->details(app->packageName(), [app](const PackageKitBackend::Details &details, const Failure &) {
        if (details.size > 0) {
            app->setSizes(details.size, -1);
        }
        if (app->license().isEmpty()) {
            const QString license = plainLicense(details.license);
            if (!license.isEmpty()) {
                app->setLicense(license);
            }
        }
        if (PackageKitBackend::isOurs(details.id)) {
            app->setSourceName(u"@DISTRO_NAME@"_s);
        }
    });
}

void Catalog::setUpdatesError(const QString &text)
{
    m_updatesError = text;
    m_updatesErrorDetails.clear();
    Q_EMIT updatesChanged();
}

// Another line under the ones already there; what the sources said goes
// behind "Show details".
void Catalog::addUpdatesError(const QString &text, const QString &details)
{
    m_updatesError = m_updatesError.isEmpty() ? text : m_updatesError + u'\n' + text;
    if (!details.trimmed().isEmpty()) {
        m_updatesErrorDetails = m_updatesErrorDetails.isEmpty() ? details.trimmed() : m_updatesErrorDetails + u'\n' + details.trimmed();
    }
}

void Catalog::checkUpdates()
{
    if (m_checkingUpdates > 0) {
        return;
    }
    m_updatesError.clear();
    m_updatesErrorDetails.clear();
    m_updatesDone.clear();
    // The number from the lists on this computer, at once; again when the
    // check has finished.
    refreshUpdateCount();

    ++m_checkingUpdates;
    auto watcher = new QFutureWatcher<QPair<QList<Flatpak::Update>, Failure>>(this);
    connect(watcher, &QFutureWatcher<QPair<QList<Flatpak::Update>, Failure>>::finished, this, [this, watcher] {
        watcher->deleteLater();
        --m_checkingUpdates;
        const auto [updates, failure] = watcher->result();
        QSet<QString> updatable;
        m_sharedUpdates.clear();
        for (const Flatpak::Update &update : updates) {
            if (update.app) {
                updatable.insert(u"flatpak:%1:%2"_s.arg(update.origin, update.id));
            } else {
                m_sharedUpdates.append(update);
            }
        }
        for (App *app : std::as_const(m_all)) {
            if (app->source() == App::Flatpak && !app->isBusy()) {
                app->setUpdate(updatable.contains(app->key()));
            }
        }
        if (failure.kind != Failure::None && updates.isEmpty()) {
            addUpdatesError(failure.kind == Failure::Network && !isOnline()
                                ? i18nc("@info", "This computer is not connected to the internet, so updates of apps from Flathub cannot be checked.")
                                : failure.kind == Failure::Network ? i18nc("@info", "Flathub could not be reached, so its updates are not listed. Try again in a few minutes.")
                                                                   : i18nc("@info", "Updates of apps from Flathub could not be checked. Try again in a few minutes."),
                            failure.kind == Failure::Network ? QString() : failure.detail);
        }
        Q_EMIT updatesChanged();
        if (m_checkingUpdates == 0) {
            refreshUpdateCount();
        }
    });
    watcher->setFuture(QtConcurrent::run([] {
        Failure failure;
        QList<Flatpak::Update> updates = Flatpak::updates(&failure);
        return qMakePair(updates, failure);
    }));

    if (m_packageKit->available()) {
        ++m_checkingUpdates;
        m_packageKit->updates([this](const QList<PackageKitBackend::Update> &updates, const Failure &failure) {
            --m_checkingUpdates;
            m_systemUpdates = updates;
            QHash<QString, QString> versions;
            for (const auto &update : updates) {
                versions.insert(update.name, update.version);
            }
            for (App *app : std::as_const(m_all)) {
                if (app->source() != App::Flatpak && !app->isBusy()) {
                    app->setUpdate(app->isInstalled() && versions.contains(app->packageName()), versions.value(app->packageName()));
                }
            }
            if (failure.kind != Failure::None && failure.kind != Failure::Cancelled && updates.isEmpty()) {
                addUpdatesError(failure.kind == Failure::Busy ? i18nc("@info", "System updates cannot be listed while another installation is running.")
                                                              : i18nc("@info", "System updates could not be listed. Try again in a few minutes."),
                                failure.kind == Failure::Busy ? QString() : failure.detail);
            }
            Q_EMIT updatesChanged();
            if (m_checkingUpdates == 0) {
                refreshUpdateCount();
            }
        });
    }
    Q_EMIT updatesChanged();
}

void Catalog::updateAll()
{
    if (m_updatingAll) {
        return;
    }
    QList<Flatpak::Task> tasks;
    QList<App *> apps;
    for (App *app : std::as_const(m_all)) {
        if (app->source() == App::Flatpak && app->isUpdatable() && !app->isBusy()) {
            tasks.append({Flatpak::Operation::Update, app->remote(), app->ref(), app->userInstallation()});
            apps.append(app);
        }
    }
    for (const Flatpak::Update &update : std::as_const(m_sharedUpdates)) {
        tasks.append({Flatpak::Operation::Update, update.origin, update.ref, update.user});
    }
    // The user asked for the updates: also add the graphics extensions that
    // apps installed earlier lack (Steam and games need them to open).
    tasks.append({Flatpak::Operation::RepairGraphics, {}, {}, false});
    tasks.append({Flatpak::Operation::RepairGraphics, {}, {}, true});
    m_updatingAll = true;
    m_updatesDone.clear();
    m_updatesError.clear();
    m_updatesErrorDetails.clear();
    for (App *app : std::as_const(apps)) {
        app->setState(App::Updating, -1, {});
    }
    Q_EMIT updatesChanged();

    auto watcher = new QFutureWatcher<Failure>(this);
    connect(watcher, &QFutureWatcher<Failure>::finished, this, [this, watcher, apps] {
        watcher->deleteLater();
        const Failure failure = watcher->result();
        m_updatingAll = false;
        for (App *app : apps) {
            app->setState(App::Idle);
        }
        if (failure.kind == Failure::None) {
            m_updatesDone = i18nc("@info", "Your apps are up to date. They use the new version the next time they open.");
        } else if (failure.kind != Failure::Cancelled) {
            m_updatesError = explain(failure, nullptr, App::Updating);
            m_updatesErrorDetails.clear();
            if (failure.kind == Failure::Other) {
                m_updatesError = i18nc("@info", "Some apps could not be updated. Try again in a few minutes.");
                m_updatesErrorDetails = failure.detail.trimmed();
            }
        }
        checkUpdates();
    });
    watcher->setFuture(QtConcurrent::run([this, tasks, apps] {
        Failure failure;
        Flatpak::run(
            tasks,
            [this, apps](int progress, const QString &) {
                QMetaObject::invokeMethod(this, [apps, progress] {
                    for (App *app : apps) {
                        app->setProgress(progress);
                    }
                }, Qt::QueuedConnection);
            },
            nullptr,
            &failure);
        return failure;
    }));
}

void Catalog::openSoftwareUpdate()
{
    // Through the launcher: it brings an activation token, so a Settings
    // window that is already open comes to the front on the page.
    auto job = new KIO::CommandLauncherJob(u"@DISTRO_ID@-settings"_s, {u"kcm_@DISTRO_ID@_updates"_s});
    job->setDesktopName(u"@DISTRO_ID@-settings"_s);
    job->start();
}
