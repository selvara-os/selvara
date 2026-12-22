// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "appstreamloader.h"

#include <AppStreamQt/bundle.h>
#include <AppStreamQt/component.h>
#include <AppStreamQt/developer.h>
#include <AppStreamQt/icon.h>
#include <AppStreamQt/image.h>
#include <AppStreamQt/launchable.h>
#include <AppStreamQt/pool.h>
#include <AppStreamQt/release-list.h>
#include <AppStreamQt/release.h>
#include <AppStreamQt/screenshot.h>
#include <AppStreamQt/utils.h>

#include <appstream.h>

#include <QDir>
#include <QFileInfo>
#include <QLocale>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace
{
// The best icon: a file the catalog keeps on disk (the larger the better
// up to 128 pixels), else the name of a theme icon. When the catalog has
// neither and only says where the picture is on the internet, that address
// goes to remoteIcon (item 6: Flathub's metadata is mostly this kind).
QString iconOf(const AppStream::Component &component, QString *remoteIcon)
{
    QString best;
    uint bestWidth = 0;
    uint remoteWidth = 0;
    QString stock;
    const auto icons = component.icons();
    for (const AppStream::Icon &icon : icons) {
        switch (icon.kind()) {
        case AppStream::Icon::KindStock:
            stock = icon.name();
            break;
        case AppStream::Icon::KindRemote: {
            // The largest remote icon, up to 128 pixels.
            const uint width = icon.width() > 0 ? icon.width() : 64;
            const QUrl url = icon.url();
            // The largest picture up to 128 pixels, else the smallest
            // larger one: a tile never needs more than that.
            const bool better = remoteIcon->isEmpty()
                || (remoteWidth > 128 && (width <= 128 || width < remoteWidth))
                || (remoteWidth <= 128 && width > remoteWidth && width <= 128);
            if (url.isValid() && url.scheme() == u"https"_s && better) {
                *remoteIcon = url.toString();
                remoteWidth = width;
            }
            break;
        }
        case AppStream::Icon::KindCached:
        case AppStream::Icon::KindLocal: {
            const char *filename = as_icon_get_filename(icon.cPtr());
            const QString path = filename ? QString::fromUtf8(filename) : icon.url().toLocalFile();
            const uint width = icon.width() > 0 ? icon.width() : 64;
            if (!path.isEmpty() && QFileInfo::exists(path) && (best.isEmpty() || (width > bestWidth && bestWidth < 128) || (width >= 128 && width < bestWidth))) {
                best = path;
                bestWidth = width;
            }
            break;
        }
        default:
            break;
        }
    }
    if (!best.isEmpty()) {
        return QUrl::fromLocalFile(best).toString();
    }
    return stock;
}

// Screenshots at a size that fills the app page on a 1080p screen without
// downloading the largest pictures.
QStringList screenshotsOf(const AppStream::Component &component)
{
    QStringList urls;
    const auto screenshots = component.screenshotsAll();
    for (const AppStream::Screenshot &screenshot : screenshots) {
        if (screenshot.mediaKind() == AppStream::Screenshot::MediaKindVideo) {
            continue;
        }
        QUrl chosen;
        uint chosenWidth = 0;
        const auto images = screenshot.imagesAll();
        for (const AppStream::Image &image : images) {
            const uint width = image.width();
            // The smallest image at least 1000 wide, or the largest.
            const bool better = chosen.isEmpty()
                || (width >= 1000 && (chosenWidth < 1000 || width < chosenWidth))
                || (chosenWidth < 1000 && width > chosenWidth);
            if (better && image.url().isValid()) {
                chosen = image.url();
                chosenWidth = width;
            }
        }
        if (chosen.isValid() && (chosen.scheme() == u"https"_s || chosen.isLocalFile())) {
            if (screenshot.isDefault()) {
                urls.prepend(chosen.toString());
            } else {
                urls.append(chosen.toString());
            }
        }
    }
    return urls;
}

QStringList keywordsOf(const AppStream::Component &component)
{
    QStringList keywords;
    GPtrArray *array = as_component_get_keywords(component.cPtr());
    for (guint i = 0; array && i < array->len; ++i) {
        keywords.append(QString::fromUtf8(static_cast<const char *>(g_ptr_array_index(array, i))));
    }
    return keywords;
}

QString descriptionOf(const AppStream::Component &component)
{
    // AppStream's markup is a small subset of HTML (p, ul, ol, li, em,
    // code): rich text shows it as it is.
    return component.description().trimmed();
}

ComponentData dataOf(const AppStream::Component &component)
{
    ComponentData data;
    data.id = component.id();
    data.name = component.name();
    data.summary = component.summary();
    data.description = descriptionOf(component);
    data.icon = iconOf(component, &data.remoteIcon);
    data.developer = component.developer().name();
    data.license = component.projectLicense();
    data.homepage = component.url(AppStream::Component::UrlKindHomepage);
    data.screenshots = screenshotsOf(component);
    data.keywords = keywordsOf(component);
    data.categories = component.categories();
    const AppStream::ReleaseList releases = component.releasesPlain();
    if (releases.size() > 0) {
        data.version = releases.indexSafe(0).has_value() ? releases.indexSafe(0)->version() : QString();
    }
    const QStringList desktopIds = component.launchable(AppStream::Launchable::KindDesktopId).entries();
    data.desktopId = desktopIds.isEmpty() ? QString() : desktopIds.constFirst();
    const QStringList packages = component.packageNames();
    data.packageName = packages.isEmpty() ? QString() : packages.constFirst();
    data.origin = component.origin();
    const AppStream::Bundle bundle = component.bundle(AppStream::Bundle::KindFlatpak);
    if (!bundle.isEmpty()) {
        data.flatpakRef = bundle.id();
    }
    return data;
}

// Only what a person opens: desktop apps, not fonts, codecs, add-ons or
// parts of other apps.
bool wanted(const AppStream::Component &component)
{
    return component.kind() == AppStream::Component::KindDesktopApp && !component.name().isEmpty() && !component.isIgnored();
}

QList<ComponentData> collect(AppStream::Pool &pool)
{
    QList<ComponentData> result;
    const auto components = pool.componentsByKind(AppStream::Component::KindDesktopApp);
    result.reserve(components.size());
    for (const AppStream::Component &component : components) {
        if (wanted(component)) {
            result.append(dataOf(component));
        }
    }
    return result;
}

QString cacheDirectory(const QString &name)
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + u"/appstream/"_s + name;
    QDir().mkpath(dir);
    return dir;
}
}

namespace AppStreamLoader
{
QList<ComponentData> loadSystem(QString *error)
{
    AppStream::Pool pool;
    pool.setLocale(QLocale().name());
    pool.setFlags(AppStream::Pool::Flags(AppStream::Pool::FlagLoadOsCatalog) | AppStream::Pool::FlagLoadOsMetainfo);
    pool.overrideCacheLocations(QString(), cacheDirectory(u"system"_s));
    if (!pool.load()) {
        if (error) {
            *error = pool.lastError();
        }
        return {};
    }
    return collect(pool);
}

QList<ComponentData> loadRemote(const QString &appstreamDir, const QString &remote, QString *error)
{
    if (!QFileInfo::exists(appstreamDir + u"/appstream.xml.gz"_s) && !QFileInfo::exists(appstreamDir + u"/appstream.xml"_s)) {
        return {};
    }
    AppStream::Pool pool;
    pool.setLocale(QLocale().name());
    pool.setFlags(AppStream::Pool::Flags(AppStream::Pool::FlagNone));
    pool.setLoadStdDataLocations(false);
    pool.addExtraDataLocation(appstreamDir, AppStream::Metadata::FormatStyleCatalog);
    pool.overrideCacheLocations(QString(), cacheDirectory(u"remote-"_s + remote));
    if (!pool.load()) {
        if (error) {
            *error = pool.lastError();
        }
        return {};
    }
    QList<ComponentData> result = collect(pool);
    for (ComponentData &data : result) {
        data.origin = remote;
    }
    return result;
}
}
