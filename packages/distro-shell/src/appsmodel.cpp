/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "appsmodel.h"

#include <KApplicationTrader>
#include <KConfigGroup>
#include <KIconLoader>
#include <KSharedConfig>
#include <KIO/ApplicationLauncherJob>
#include <KIO/CommandLauncherJob>
#include <KIO/DesktopExecParser>
#include <KLocalizedString>
#include <QHash>
#include <KService>
#include <KSycoca>

#include <QCollator>

#include <algorithm>
#include <QFile>
#include <QIcon>
#include <QProcessEnvironment>
#include <QStandardPaths>
#include <QDebug>

using namespace Qt::StringLiterals;

namespace
{
// Freedesktop main categories in display order, with their chip labels.
struct Category {
    QString id;
    KLocalizedString name;
};

const QList<Category> &mainCategories()
{
    static const QList<Category> list = {
        {u"Utility"_s, ki18nc("@item:inlistbox application category", "Accessories")},
        {u"Development"_s, ki18nc("@item:inlistbox application category", "Development")},
        {u"Education"_s, ki18nc("@item:inlistbox application category", "Education")},
        {u"Game"_s, ki18nc("@item:inlistbox application category", "Games")},
        {u"Graphics"_s, ki18nc("@item:inlistbox application category", "Graphics")},
        {u"Network"_s, ki18nc("@item:inlistbox application category", "Internet")},
        {u"AudioVideo"_s, ki18nc("@item:inlistbox application category", "Multimedia")},
        {u"Office"_s, ki18nc("@item:inlistbox application category", "Office")},
        {u"Science"_s, ki18nc("@item:inlistbox application category", "Science")},
        {u"Settings"_s, ki18nc("@item:inlistbox application category", "Settings")},
        {u"System"_s, ki18nc("@item:inlistbox application category", "System")},
    };
    return list;
}

QString mainCategory(const QStringList &categories)
{
    // Settings before System: settings modules list both.
    for (const auto &id : {u"Settings"_s, u"Game"_s, u"Development"_s, u"Education"_s, u"Science"_s, u"Graphics"_s,
                           u"AudioVideo"_s, u"Office"_s, u"Network"_s, u"System"_s, u"Utility"_s}) {
        if (categories.contains(id)) {
            return id;
        }
    }
    return u"Utility"_s;
}
}

AppsModel::AppsModel(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(KSycoca::self(), &KSycoca::databaseChanged, this, &AppsModel::load);
    connect(KIconLoader::global(), &KIconLoader::iconChanged, this, [this] {
        m_iconUrls.clear();
        ++m_iconTheme;
        Q_EMIT iconThemeChanged();
    });
    load();
    // Reads its list and the graphics cards now, not when an application
    // starts (ADR-0313).
    GpuChoice::instance();
}

QUrl AppsModel::iconUrl(const QString &name, int size) const
{
    if (name.startsWith(u'/')) {
        return QUrl::fromLocalFile(name);
    }
    const QPair<QString, int> key{name, size};
    if (const auto cached = m_iconUrls.constFind(key); cached != m_iconUrls.cend()) {
        return *cached;
    }
    QString path = KIconLoader::global()->iconPath(name, -size, true);
    if (path.isEmpty()) {
        path = KIconLoader::global()->iconPath(u"application-x-executable"_s, -size, true);
    }
    const QUrl url = path.isEmpty() ? QUrl() : QUrl::fromLocalFile(path);
    m_iconUrls.insert(key, url);
    return url;
}

QUrl AppsModel::iconUrlFor(const QVariant &icon, int size) const
{
    if (icon.metaType() == QMetaType::fromType<QIcon>()) {
        const QString name = icon.value<QIcon>().name();
        return name.isEmpty() ? QUrl() : iconUrl(name, size);
    }
    if (icon.metaType() == QMetaType::fromType<QUrl>()) {
        const QUrl url = icon.toUrl();
        return url.isLocalFile() ? url : QUrl();
    }
    const QString name = icon.toString();
    return name.isEmpty() ? QUrl() : iconUrl(name, size);
}

namespace
{
QString iconNameOf(const QVariant &icon)
{
    if (icon.metaType() == QMetaType::fromType<QIcon>()) {
        return icon.value<QIcon>().name();
    }
    if (icon.metaType() == QMetaType::fromType<QUrl>()) {
        return {};
    }
    return icon.toString();
}

// Our icons and the system apps we draw icons for (app-icons.py).
bool ownIcon(const QString &name)
{
    static const QStringList own = {u"system-file-manager"_s, u"Alacritty"_s, u"alacritty"_s};
    return name.startsWith(u"@DISTRO_ID@-"_s) || own.contains(name);
}
}

QUrl AppsModel::originalIconUrl(const QVariant &icon, int size) const
{
    const QString name = iconNameOf(icon);
    if (name.isEmpty() || ownIcon(name)) {
        return {};
    }
    if (name.startsWith(u'/')) {
        return QUrl::fromLocalFile(name);
    }
    const QPair<QString, int> key{u"original:"_s + name, size};
    if (const auto cached = m_iconUrls.constFind(key); cached != m_iconUrls.cend()) {
        return *cached;
    }
    QStringList roots;
    const QStringList dataDirs = QStandardPaths::standardLocations(QStandardPaths::GenericDataLocation);
    for (const QString &dir : dataDirs) {
        roots.append(dir + u"/icons/hicolor"_s);
    }
    QString found;
    // Scalable first, then the smallest fixed size that is not smaller
    // than asked, then the largest there is.
    for (const QString &root : std::as_const(roots)) {
        const QString svg = root + u"/scalable/apps/"_s + name + u".svg"_s;
        if (QFile::exists(svg)) {
            found = svg;
            break;
        }
    }
    if (found.isEmpty()) {
        static const int sizes[] = {16, 22, 24, 32, 48, 64, 96, 128, 256, 512};
        QString best;
        int bestSize = 0;
        for (const QString &root : std::as_const(roots)) {
            for (const int s : sizes) {
                const QString png = root + u"/%1x%1/apps/"_s.arg(s) + name + u".png"_s;
                if (!QFile::exists(png)) {
                    continue;
                }
                const bool better = bestSize == 0 || (s >= size && (bestSize < size || s < bestSize)) || (bestSize < size && s > bestSize);
                if (better) {
                    best = png;
                    bestSize = s;
                }
            }
        }
        found = best;
    }
    if (found.isEmpty()) {
        for (const QString &dir : dataDirs) {
            for (const char *suffix : {".svg", ".png", ".xpm"}) {
                const QString pixmap = dir + u"/pixmaps/"_s + name + QString::fromLatin1(suffix);
                if (QFile::exists(pixmap)) {
                    found = pixmap;
                    break;
                }
            }
            if (!found.isEmpty()) {
                break;
            }
        }
    }
    const QUrl url = found.isEmpty() ? QUrl() : QUrl::fromLocalFile(found);
    m_iconUrls.insert(key, url);
    return url;
}

QString AppsModel::desktopIdForUrl(const QUrl &url)
{
    const QString text = url.toString();
    if (text.startsWith(u"applications:"_s) && !text.startsWith(u"applications://"_s)) {
        return text.mid(QStringLiteral("applications:").size());
    }
    if (url.isLocalFile() && text.endsWith(u".desktop"_s)) {
        // Entries in subdirectories get their directory as a prefix
        // (Desktop Entry Specification, desktop file id).
        const QString path = url.toLocalFile();
        const qsizetype at = path.lastIndexOf(u"/applications/"_s);
        if (at >= 0) {
            return path.mid(at + QStringLiteral("/applications/").size()).replace(u'/', u'-');
        }
    }
    return {};
}

bool AppsModel::isShown(const QString &desktopId) const
{
    return std::any_of(m_all.cbegin(), m_all.cend(), [&desktopId](const App &app) {
        return app.desktopId == desktopId;
    });
}

int AppsModel::iconTheme() const
{
    return m_iconTheme;
}

QString AppsModel::displayName(const QString &name)
{
    // "KDE Partition Manager" reads as "Partition Manager": the project's
    // name is not part of what the application does (ADR-0131).
    static const QString prefix = u"KDE "_s;
    return name.startsWith(prefix) && name.size() > prefix.size() ? name.mid(prefix.size()) : name;
}

namespace
{
KConfigGroup appNamesGroup(const QString &desktopId)
{
    static const KSharedConfig::Ptr names = [] {
        const QString path = QStandardPaths::locate(QStandardPaths::GenericDataLocation, u"@DISTRO_ID@/app-names"_s);
        // Without the table every application keeps its own name.
        return KSharedConfig::openConfig(path.isEmpty() ? u"/dev/null"_s : path, KConfig::SimpleConfig);
    }();
    QString id = desktopId;
    if (id.endsWith(u".desktop"_s)) {
        id.chop(8);
    }
    return names->group(id);
}
}

QString AppsModel::appName(const QString &desktopId, const QString &fallback)
{
    return appNamesGroup(desktopId).readEntry("Name", displayName(fallback));
}

QString AppsModel::fullAppName(const QString &desktopId, const QString &fallback)
{
    const KConfigGroup group = appNamesGroup(desktopId);
    return group.readEntry("FullName", group.readEntry("Name", displayName(fallback)));
}

QString AppsModel::appIcon(const QString &desktopId, const QString &fallback)
{
    return appNamesGroup(desktopId).readEntry("Icon", fallback);
}

void AppsModel::load()
{
    // Helpers that are not applications for the user (for example the
    // crash list viewer) are listed in @DISTRO_ID@rc [Launcher]; terminal
    // programs belong in the terminal, not in the grid.
    const QStringList hidden = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s)->group(u"Launcher"_s).readEntry("HiddenApplications", QStringList());
    // One terminal: the default one (Alacritty, or Konsole when the
    // graphics cannot run it, ADR-0139); the other is not shown.
    const QString terminal = KSharedConfig::openConfig(u"kdeglobals"_s)->group(u"General"_s).readEntry("TerminalService", u"Alacritty.desktop"_s);
    // The installer belongs to the live session only, never to an installed
    // system (live-boot mounts the medium at /run/live/medium).
    const bool live = QFile::exists(u"/run/live/medium"_s);
    const KService::List services = KApplicationTrader::query([&hidden, &terminal, live](const KService::Ptr &service) {
        const bool otherTerminal = service->categories().contains(u"TerminalEmulator"_s) && service->storageId() != terminal;
        const bool installer = service->storageId() == u"@DISTRO_ID@-install.desktop"_s && !live;
        // The file installer is offered in "Open with" lists (the portal's
        // and Files') but is not an application to start from the grid.
        const bool fileInstaller = service->storageId() == u"@DISTRO_ID@-install-file.desktop"_s;
        return !service->noDisplay() && !service->terminal() && !otherTerminal && !installer && !fileInstaller && !hidden.contains(service->storageId())
            && service->showInCurrentDesktop() && service->showOnCurrentPlatform();
    });
    QList<App> apps;
    apps.reserve(services.size());
    // An application installed twice (the Debian package and the Flatpak,
    // or two entries that start the same program) is shown once; when both
    // really exist, each says which one it is (Nightly 4, item 23).
    QHash<QString, QStringList> execsByName;
    QHash<QString, int> countByName;
    for (const KService::Ptr &service : services) {
        countByName[appName(service->storageId(), service->name()).toLower()] += 1;
    }
    for (const KService::Ptr &service : services) {
        QString name = appName(service->storageId(), service->name());
        const QString key = name.toLower();
        if (countByName.value(key) > 1) {
            const QString exec = service->exec().simplified();
            QStringList &seen = execsByName[key];
            if (seen.contains(exec)) {
                continue;
            }
            seen.append(exec);
            const bool flatpak = service->entryPath().contains(u"/flatpak/"_s);
            // The source by the name the Store gives it.
            name += flatpak ? i18nc("@item the same application from Flathub, shown after its name", " (Flathub)")
                            : i18nc("@item the same application from Debian, shown after its name", " (Debian)");
        }
        apps.append({name, service->genericName(), appIcon(service->storageId(), service->icon()), service->storageId(), mainCategory(service->categories()), service->keywords()});
    }
    QCollator collator;
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(apps.begin(), apps.end(), [&collator](const App &a, const App &b) {
        return collator.compare(a.name, b.name) < 0;
    });
    m_all = apps;
    Q_EMIT categoriesChanged();
    Q_EMIT applicationsChanged();
    applyFilter();
}

void AppsModel::applyFilter()
{
    beginResetModel();
    m_visible.clear();
    const QString text = m_filterText.trimmed();
    for (int i = 0; i < m_all.size(); ++i) {
        const App &app = m_all.at(i);
        if (!m_filterCategory.isEmpty() && app.category != m_filterCategory) {
            continue;
        }
        if (!text.isEmpty() && !app.name.contains(text, Qt::CaseInsensitive) && !app.genericName.contains(text, Qt::CaseInsensitive)
            && std::none_of(app.keywords.cbegin(), app.keywords.cend(), [&text](const QString &keyword) {
                   return keyword.contains(text, Qt::CaseInsensitive);
               })) {
            continue;
        }
        m_visible.append(i);
    }
    // Name prefix matches first when searching.
    if (!text.isEmpty()) {
        std::stable_sort(m_visible.begin(), m_visible.end(), [this, &text](int a, int b) {
            return m_all.at(a).name.startsWith(text, Qt::CaseInsensitive) && !m_all.at(b).name.startsWith(text, Qt::CaseInsensitive);
        });
    }
    endResetModel();
    Q_EMIT countChanged();
}

int AppsModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_visible.size();
}

QVariant AppsModel::data(const QModelIndex &index, int role) const
{
    if (!checkIndex(index, CheckIndexOption::IndexIsValid)) {
        return {};
    }
    const App &app = m_all.at(m_visible.at(index.row()));
    switch (role) {
    case Qt::DisplayRole:
    case NameRole:
        return app.name;
    case IconNameRole:
        return app.iconName;
    case DesktopIdRole:
        return app.desktopId;
    case GenericNameRole:
        return app.genericName;
    case CategoryRole:
        return app.category;
    }
    return {};
}

QHash<int, QByteArray> AppsModel::roleNames() const
{
    return {
        {NameRole, "name"},
        {IconNameRole, "iconName"},
        {DesktopIdRole, "desktopId"},
        {GenericNameRole, "genericName"},
        {CategoryRole, "category"},
    };
}

QString AppsModel::filterText() const
{
    return m_filterText;
}

void AppsModel::setFilterText(const QString &text)
{
    if (text == m_filterText) {
        return;
    }
    m_filterText = text;
    applyFilter();
    Q_EMIT filterChanged();
}

QString AppsModel::filterCategory() const
{
    return m_filterCategory;
}

void AppsModel::setFilterCategory(const QString &category)
{
    if (category == m_filterCategory) {
        return;
    }
    m_filterCategory = category;
    applyFilter();
    Q_EMIT filterChanged();
}

QVariantList AppsModel::categories() const
{
    QVariantList result;
    for (const Category &category : mainCategories()) {
        const bool used = std::any_of(m_all.cbegin(), m_all.cend(), [&category](const App &app) {
            return app.category == category.id;
        });
        if (used) {
            result.append(QVariantMap{{u"id"_s, category.id}, {u"name"_s, category.name.toString()}});
        }
    }
    return result;
}

bool AppsModel::launch(const QString &desktopId)
{
    const QString id = storageIdOf(desktopId);
    return startApplication(id, GpuChoice::instance()->environmentFor(id));
}

bool AppsModel::launchOnDedicatedGpu(const QString &desktopId)
{
    const QString id = storageIdOf(desktopId);
    return startApplication(id, GpuChoice::instance()->environmentFor(id, GpuChoice::Mode::HighPerformance));
}

QString AppsModel::storageIdOf(const QString &desktopId)
{
    // The dock's launchers are urls: "applications:org.kde.dolphin.desktop"
    // or the file of a desktop entry.
    if (desktopId.startsWith(u"applications:")) {
        return desktopId.mid(13);
    }
    if (desktopId.startsWith(u"file:")) {
        return QUrl(desktopId).toLocalFile();
    }
    return desktopId;
}

bool AppsModel::hasDedicatedGpu() const
{
    return GpuChoice::instance()->hasDedicatedGpu();
}

bool AppsModel::startApplication(const QString &desktopId, const GpuChoice::Environment &gpu)
{
    const KService::Ptr service = KService::serviceByStorageId(desktopId);
    if (!service) {
        qWarning() << "No application for" << desktopId;
        return false;
    }
    if (!gpu.isEmpty()) {
        // On the graphics card GpuChoice picked (ADR-0313): the desktop
        // file's command with the card's environment, under the
        // application's own name for startup feedback and its systemd unit.
        QStringList arguments = KIO::DesktopExecParser(*service, {}).resultingArguments();
        if (!arguments.isEmpty()) {
            const QString program = arguments.takeFirst();
            auto job = new KIO::CommandLauncherJob(program, arguments);
            job->setDesktopName(GpuChoice::baseId(service->storageId()));
            job->setWorkingDirectory(service->workingDirectory());
            QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
            for (const QString &name : gpu.unset) {
                environment.remove(name);
            }
            for (const QString &pair : gpu.set) {
                environment.insert(pair.section(u'=', 0, 0), pair.section(u'=', 1));
            }
            job->setProcessEnvironment(environment);
            connect(job, &KJob::result, this, [desktopId](KJob *job) {
                if (job->error()) {
                    qWarning() << "Could not start" << desktopId << job->errorString();
                }
            });
            job->start();
            return true;
        }
    }
    auto job = new KIO::ApplicationLauncherJob(service);
    connect(job, &KJob::result, this, [desktopId](KJob *job) {
        if (job->error()) {
            qWarning() << "Could not start" << desktopId << job->errorString();
        }
    });
    job->start();
    return true;
}

QVariantList AppsModel::allApplications() const
{
    QVariantList apps;
    for (const App &app : m_all) {
        apps.append(QVariantMap{{u"name"_s, app.name}, {u"iconName"_s, app.iconName}, {u"desktopId"_s, app.desktopId}});
    }
    return apps;
}

QStringList AppsModel::appMenuApps(const QStringList &launchers, int count) const
{
    QStringList ids;
    const auto add = [this, &ids, count](const QString &id) {
        if (ids.size() < count && !id.isEmpty() && !ids.contains(id) && isShown(id)) {
            ids.append(id);
        }
    };
    for (const QString &launcher : launchers) {
        if (launcher.startsWith(u"applications:"_s)) {
            add(launcher.mid(13));
        } else if (launcher == u"preferred://browser"_s) {
            const KService::Ptr browser = KApplicationTrader::preferredService(u"x-scheme-handler/https"_s);
            add(browser ? browser->storageId() : QString());
        }
    }
    const QString terminal = KSharedConfig::openConfig(u"kdeglobals"_s)->group(u"General"_s).readEntry("TerminalService", QString());
    const KService::Ptr browser = KApplicationTrader::preferredService(u"x-scheme-handler/https"_s);
    const QStringList common = {
        u"org.kde.dolphin.desktop"_s,
        browser ? browser->storageId() : QString(),
        terminal,
        u"@DISTRO_ID@-store.desktop"_s,
        u"@DISTRO_ID@-settings.desktop"_s,
        u"thunderbird.desktop"_s,
        u"org.kde.elisa.desktop"_s,
        u"@DISTRO_ID@-text-editor.desktop"_s,
        u"@DISTRO_ID@-preview.desktop"_s,
        u"org.kde.gwenview.desktop"_s,
        u"org.kde.kcalc.desktop"_s,
        u"@DISTRO_ID@-monitor.desktop"_s,
        u"@DISTRO_ID@-rings.desktop"_s,
        u"org.kde.kamoso.desktop"_s,
        u"org.kde.haruna.desktop"_s,
        u"org.kde.ark.desktop"_s,
        u"org.kde.spectacle.desktop"_s,
        u"@DISTRO_ID@-migration.desktop"_s,
    };
    for (const QString &id : common) {
        add(id);
    }
    // Nothing else is pinned: an application the person installs is never
    // added by itself (Nightly 4, item 63); the App menu's All apps lists it.
    return ids;
}

QVariantMap AppsModel::application(const QString &desktopId) const
{
    const KService::Ptr service = KService::serviceByStorageId(desktopId);
    if (!service) {
        return {};
    }
    return {{u"name"_s, appName(service->storageId(), service->name())}, {u"iconName"_s, appIcon(service->storageId(), service->icon())}, {u"desktopId"_s, service->storageId()}};
}
