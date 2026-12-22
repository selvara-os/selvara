// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

// Test harness of the Store (not installed).
//
//   storecheck shots DIR PREFIX    pictures of every page, made offscreen
//                                  over the default wallpaper
//   storecheck list SOURCE [N]     keys of apps of a source (flatpak, deb)
//   storecheck install KEY         installs an app through the catalog
//   storecheck remove KEY          removes it
//   storecheck updates             the updates the catalog finds
//
// It uses the catalog and the pages of the app itself.

#include "app.h"
#include "applist.h"
#include "catalog.h"

#include <KLocalizedContext>
#include <KLocalizedString>

#include <QDir>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QImage>
#include <QNetworkInformation>
#include <QPainter>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTextStream>
#include <QThread>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(StoreAppPlugin)

using namespace Qt::StringLiterals;

namespace
{
QTextStream out(stdout);

void wait(int ms)
{
    QElapsedTimer timer;
    timer.start();
    while (timer.elapsed() < ms) {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
        QThread::msleep(5);
    }
}

bool waitFor(const std::function<bool()> &done, int ms)
{
    QElapsedTimer timer;
    timer.start();
    while (!done()) {
        if (timer.elapsed() > ms) {
            return false;
        }
        QCoreApplication::processEvents(QEventLoop::AllEvents, 50);
        QThread::msleep(10);
    }
    return true;
}

void waitForCatalog(Catalog &catalog)
{
    waitFor([&catalog] {
        return !catalog.isLoading() && !catalog.isRefreshing() && !catalog.isCheckingUpdates();
    }, 600000);
    wait(1500);
}

QImage backdrop(const QSize &size)
{
    QDir dir(u"/usr/share/wallpapers/@DISTRO_ID@-grafite/contents/images"_s);
    const auto files = dir.entryInfoList(QDir::Files, QDir::Size);
    QImage wallpaper = files.isEmpty() ? QImage() : QImage(files.constFirst().filePath());
    QImage result(size, QImage::Format_ARGB32_Premultiplied);
    result.fill(Qt::gray);
    if (!wallpaper.isNull()) {
        // A cheap blur, standing in for the compositor's.
        const QImage small = wallpaper.scaled(size / 28, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        QPainter painter(&result);
        painter.setRenderHint(QPainter::SmoothPixmapTransform);
        painter.drawImage(QRect(QPoint(), size), small);
    }
    return result;
}

void save(QQuickWindow *window, const QString &dir, const QString &name)
{
    const QImage grab = window->grabWindow();
    QImage picture = backdrop(grab.size());
    QPainter painter(&picture);
    painter.drawImage(0, 0, grab);
    painter.end();
    const QString path = dir + u'/' + name + u".png"_s;
    picture.save(path);
    out << "saved " << path << Qt::endl;
}

int shots(Catalog &catalog, const QString &dir, const QString &prefix)
{
    QDir().mkpath(dir);
    QQmlEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    // Offscreen there is no desktop palette: STORE_THEME (Dark or Light) names the theme.
    if (qEnvironmentVariableIsSet("STORE_THEME")) {
        if (QObject *tokens = engine.singletonInstance<QObject *>("org.@DISTRO_ID@.design", "Tokens")) {
            tokens->setProperty("appearanceOverride", qEnvironmentVariable("STORE_THEME"));
        }
    }
    QQmlComponent component(&engine, u"StoreApp"_s, u"Main"_s);
    QObject *root = component.create();
    if (!root) {
        out << component.errorString() << Qt::endl;
        return 1;
    }
    auto window = qobject_cast<QQuickWindow *>(root);
    const int width = qEnvironmentVariableIntValue("STORE_WIDTH");
    const int height = qEnvironmentVariableIntValue("STORE_HEIGHT");
    if (width > 0 && height > 0) {
        window->resize(width, height);
    }
    catalog.start();
    wait(800);
    save(window, dir, prefix + u"-loading"_s);
    waitForCatalog(catalog);
    QStringList notices;
    for (const QVariant &notice : catalog.notices()) {
        notices.append(notice.toMap().value(u"text"_s).toString());
    }
    out << "apps: " << catalog.appCount() << ", notices: " << notices.join(u" | "_s) << Qt::endl;
    save(window, dir, prefix + u"-home"_s);

    QMetaObject::invokeMethod(root, "showCategory", Q_ARG(QVariant, u"graphics"_s), Q_ARG(QVariant, i18nc("@title app category", "Graphics & Photos")));
    wait(2500);
    save(window, dir, prefix + u"-category"_s);

    auto search = root->findChild<QQuickItem *>(u"search"_s);
    if (search) {
        search->setProperty("text", u"g"_s);
        wait(600);
        save(window, dir, prefix + u"-search-first-letter"_s);
        search->setProperty("text", u"image"_s);
        wait(2000);
        save(window, dir, prefix + u"-search"_s);
        search->setProperty("text", u"zzqqxx"_s);
        wait(1200);
        save(window, dir, prefix + u"-search-none"_s);
        search->setProperty("text", QString());
    }

    const QString appId = qEnvironmentVariable("STORE_APP", u"org.gimp.GIMP"_s);
    if (App *app = catalog.appById(appId)) {
        QMetaObject::invokeMethod(root, "openApp", Q_ARG(QVariant, QVariant::fromValue(app)));
        wait(6000);
        save(window, dir, prefix + u"-app"_s);
        if (auto page = root->findChild<QQuickItem *>(u"appPage"_s)) {
            page->setProperty("contentY", std::max(0.0, page->property("contentHeight").toReal() - page->height()));
            wait(800);
            save(window, dir, prefix + u"-app-end"_s);
        }
    } else {
        out << "no app " << appId << Qt::endl;
    }
    const QString debianId = qEnvironmentVariable("STORE_DEBIAN_APP");
    if (App *app = catalog.appByKey(debianId)) {
        QMetaObject::invokeMethod(root, "openApp", Q_ARG(QVariant, QVariant::fromValue(app)));
        wait(4000);
        save(window, dir, prefix + u"-app-debian"_s);
    }
    QMetaObject::invokeMethod(root, "go", Q_ARG(QVariant, u"installed"_s));
    wait(2500);
    save(window, dir, prefix + u"-installed"_s);
    QMetaObject::invokeMethod(root, "showUpdates");
    wait(2500);
    save(window, dir, prefix + u"-updates"_s);
    delete root;
    return 0;
}

App *find(Catalog &catalog, const QString &key)
{
    App *app = catalog.appByKey(key);
    if (!app) {
        out << "no app with key " << key << Qt::endl;
    }
    return app;
}

int act(Catalog &catalog, const QString &key, bool install)
{
    catalog.start();
    waitForCatalog(catalog);
    App *app = find(catalog, key);
    if (!app) {
        return 2;
    }
    out << app->name() << " from " << app->sourceName() << ": installed " << app->isInstalled() << Qt::endl;
    if (install) {
        catalog.install(app);
    } else {
        catalog.remove(app);
    }
    int last = -2;
    waitFor([app, &last] {
        if (app->progress() != last && app->isBusy()) {
            last = app->progress();
            out << "  progress " << last << Qt::endl;
        }
        return !app->isBusy();
    }, 1800000);
    // The installed state is read again from the source.
    wait(5000);
    out << app->name() << ": installed " << app->isInstalled() << ", error: " << (app->error().isEmpty() ? u"none"_s : app->error()) << Qt::endl;
    return app->isInstalled() == install && app->error().isEmpty() ? 0 : 1;
}
}

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    KLocalizedString::setApplicationDomain("@DISTRO_ID@-store");
    QNetworkInformation::loadBackendByFeatures(QNetworkInformation::Feature::Reachability);
    const QStringList args = app.arguments().mid(1);
    if (args.isEmpty()) {
        out << "usage: storecheck shots DIR PREFIX | list SOURCE [N] | install KEY | remove KEY | updates" << Qt::endl;
        return 2;
    }
    Catalog catalog;
    qmlRegisterSingletonInstance("StorePrivate", 1, 0, "Store", &catalog);
    qmlRegisterType<AppList>("StorePrivate", 1, 0, "AppList");
    qmlRegisterUncreatableType<App>("StorePrivate", 1, 0, "App", u"Apps come from the catalog"_s);

    const QString mode = args.at(0);
    if (mode == u"shots"_s && args.size() >= 3) {
        return shots(catalog, args.at(1), args.at(2));
    }
    if (mode == u"list"_s && args.size() >= 2) {
        catalog.start();
        waitForCatalog(catalog);
        const int limit = args.size() >= 3 ? args.at(2).toInt() : 20;
        int shown = 0;
        for (App *entry : catalog.apps()) {
            if (entry->key().startsWith(args.at(1)) && shown++ < limit) {
                out << entry->key() << "\t" << entry->name() << "\t" << (entry->isInstalled() ? "installed" : "") << "\t" << entry->license() << Qt::endl;
            }
        }
        out << "apps shown: " << catalog.appCount() << Qt::endl;
        return 0;
    }
    if ((mode == u"install"_s || mode == u"remove"_s) && args.size() >= 2) {
        return act(catalog, args.at(1), mode == u"install"_s);
    }
    if (mode == u"updates"_s) {
        catalog.start();
        waitForCatalog(catalog);
        out << "updates " << catalog.updateCount() << ", system " << catalog.systemUpdateCount() << ", shared " << catalog.sharedUpdateCount()
            << ", error: " << catalog.updatesError() << Qt::endl;
        return 0;
    }
    return 2;
}
