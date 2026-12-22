// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QHash>
#include <QList>
#include <QObject>
#include <QSet>
#include <QVariantList>

#include "app.h"
#include "appstreamloader.h"
#include "failure.h"
#include "flatpakbackend.h"
#include "packagekitbackend.h"

class QNetworkAccessManager;

// Every app the Store knows, from Flathub (and any other Flatpak remote),
// Debian and @DISTRO_NAME@, as one list of apps. An app offered by several
// sources appears once: the copy that is installed, else Flathub's, else
// @DISTRO_NAME@'s, else Debian's (ADR-0371).
//
// Nothing here reaches the network before the Store's window exists, and
// nothing runs once it is closed (ADR-0373).
class Catalog : public QObject
{
    Q_OBJECT

    // Reading the lists on this computer; the window works meanwhile.
    Q_PROPERTY(bool loading READ isLoading NOTIFY stateChanged)
    // Fetching the newest lists from Flathub and Debian.
    Q_PROPERTY(bool refreshing READ isRefreshing NOTIFY stateChanged)
    Q_PROPERTY(bool online READ isOnline NOTIFY stateChanged)
    // A problem with a whole source, in plain words; empty when none.
    // Each is a map with "text" and "details" (what the source said, for
    // whoever wants to know; may be empty).
    Q_PROPERTY(QVariantList notices READ notices NOTIFY stateChanged)
    Q_PROPERTY(int appCount READ appCount NOTIFY appsChanged)
    Q_PROPERTY(QVariantList categories READ categories CONSTANT)
    // Changes when a remote icon arrived, so the tiles showing that app
    // re-read its picture (item 6).
    Q_PROPERTY(int iconRevision READ iconRevision NOTIFY iconChanged)

    // Updates.
    Q_PROPERTY(bool checkingUpdates READ isCheckingUpdates NOTIFY updatesChanged)
    Q_PROPERTY(int updateCount READ updateCount NOTIFY updatesChanged)
    // Updates of the parts that apps from Flathub share.
    Q_PROPERTY(int sharedUpdateCount READ sharedUpdateCount NOTIFY updatesChanged)
    // Updates of the system and the apps installed with it.
    Q_PROPERTY(int systemUpdateCount READ systemUpdateCount NOTIFY updatesChanged)
    Q_PROPERTY(QStringList systemUpdateNames READ systemUpdateNames NOTIFY updatesChanged)
    Q_PROPERTY(bool updatingAll READ isUpdatingAll NOTIFY updatesChanged)
    Q_PROPERTY(QString updatesError READ updatesError NOTIFY updatesChanged)
    Q_PROPERTY(QString updatesErrorDetails READ updatesErrorDetails NOTIFY updatesChanged)
    Q_PROPERTY(QString updatesDone READ updatesDone NOTIFY updatesChanged)

public:
    explicit Catalog(QObject *parent = nullptr);
    ~Catalog() override;

    static Catalog *instance();

    // Starts reading the lists, then refreshes them from the network.
    void start();
    // Whether something is being installed, removed or updated.
    bool isWorking() const;

    bool isLoading() const { return m_loading; }
    bool isRefreshing() const { return m_refreshing > 0; }
    bool isOnline() const;
    QVariantList notices() const;
    int appCount() const { return m_shown.size(); }
    QVariantList categories() const;

    bool isCheckingUpdates() const { return m_checkingUpdates > 0; }
    // The number of app updates (Flatpak apps and the parts they share):
    // what the updates-count helper of @DISTRO_ID@-base says (ADR-0456).
    // System updates are in Settings > Software Update only.
    int updateCount() const { return m_updateCount; }
    int sharedUpdateCount() const { return m_sharedUpdates.size(); }
    int systemUpdateCount() const { return m_systemUpdates.size(); }
    QStringList systemUpdateNames() const;
    bool isUpdatingAll() const { return m_updatingAll; }
    QString updatesError() const { return m_updatesError; }
    QString updatesErrorDetails() const { return m_updatesErrorDetails; }
    QString updatesDone() const { return m_updatesDone; }

    // The apps shown, one per app.
    const QList<App *> &apps() const { return m_shown; }
    QStringList featuredIds() const { return m_featured; }
    QStringList popularIds() const { return m_popular; }
    App *shownApp(const QString &appId) const { return m_byId.value(appId); }
    App *appByKey(const QString &key) const { return m_byKey.value(key); }
    // Our category of an app (its id in categories()), or empty.
    static QStringList categoriesOf(const QStringList &freedesktop);

    Q_INVOKABLE App *appById(const QString &appId) const;
    Q_INVOKABLE void install(App *app);
    Q_INVOKABLE void remove(App *app);
    Q_INVOKABLE void open(App *app);
    Q_INVOKABLE void update(App *app);
    Q_INVOKABLE void cancel(App *app);
    Q_INVOKABLE void updateAll();
    // System updates install at a restart, from Settings > Software
    // Update (ADR-0385).
    Q_INVOKABLE void openSoftwareUpdate();
    Q_INVOKABLE void checkUpdates();
    // Apps the user installed from a file (an AppImage, an archive): read
    // again from their menu entries.
    Q_INVOKABLE void rescanLocal();
    // Sizes and other details for the app page.
    Q_INVOKABLE void requestDetails(App *app);
    Q_INVOKABLE QString formatSize(qint64 bytes) const;
    // The app's own icon in the hicolor theme, which every theme falls
    // back to, for putting it in our tile (docs/beta1-spec.md 9.2): the
    // icon theme in use may draw its own version of a well-known app, and
    // a third-party logo is never redrawn. Empty when there is none.
    Q_INVOKABLE QUrl originalIcon(const QString &name) const;
    // Whether an icon name or path leads to a picture, as opposed to the
    // theme's picture for "missing".
    Q_INVOKABLE bool hasIcon(const QString &name) const;
    // The revision the tiles re-read; see iconRevision().
    int iconRevision() const { return m_iconRevision; }
    // Opens the app page of an AppStream id once it is known (an
    // appstream:// link from Search).
    void showApp(const QString &appId);

Q_SIGNALS:
    void stateChanged();
    void appsChanged();
    void updatesChanged();
    void featuredChanged();
    void iconChanged();
    void appRequested(App *app);
    // A short message after an action, such as "GIMP is installed".
    void message(const QString &text);

private:
    struct LoadResult;
    void load(bool system, bool flatpak);
    void apply(const LoadResult &result);
    App *entry(App::Source source, const QString &key, const QString &appId);
    void applyComponent(App *app, const ComponentData &data);
    void reindex();
    void loadInstalledPackages();
    void refreshFromNetwork();
    void fetchPopular();
    void loadEssential();
    QString nameFor(const QString &desktopId, const QString &fallback) const;
    bool hidden(const ComponentData &data) const;
    // The failure in plain words, with what the source said in details.
    QString explain(const Failure &failure, App *app, App::State state, QString *details = nullptr) const;
    void addUpdatesError(const QString &text, const QString &details);
    void finishTask(App *app, App::State state, bool ok, const Failure &failure);
    void removeLocal(App *app);
    void runFlatpak(App *app, App::State state, Flatpak::Operation operation);
    void markInstalledFlatpaks(const QList<Flatpak::InstalledApp> &installed);
    void setUpdatesError(const QString &text);
    void refreshUpdateCount();
    int countOfLists() const;

    QList<App *> m_all;
    QList<App *> m_shown;
    QHash<QString, App *> m_byKey;
    QHash<QString, App *> m_byId;
    QList<Flatpak::Remote> m_remotes;
    QHash<QString, QString> m_installedPackages;
    QSet<QString> m_essential;
    QStringList m_featured;
    QStringList m_popular;
    QString m_pendingApp;

    QList<Flatpak::Update> m_sharedUpdates;
    QList<PackageKitBackend::Update> m_systemUpdates;
    int m_checkingUpdates = 0;
    int m_updateCount = 0;
    bool m_updatingAll = false;
    QString m_updatesError;
    QString m_updatesErrorDetails;
    QString m_updatesDone;

    bool m_loading = true;
    int m_refreshing = 0;
    bool m_refreshedOnce = false;
    QString m_systemNotice;
    QString m_flatpakNotice;
    QString m_flatpakDetails;
    QString m_packageNotice;
    QString m_packageDetails;
    QHash<App *, GCancellable *> m_cancellables;

    // The pictures the catalog only knows the address of (Flathub's
    // metadata): name of the theme icon -> https address, and the file
    // they are kept in once downloaded.
    void registerRemoteIcon(const QString &name, const QString &url);
    void fetchIcon(const QString &name, const QString &url) const;
    QString iconCacheFile(const QString &url) const;
    mutable QHash<QString, QString> m_remoteIcons;
    mutable QSet<QString> m_iconAttempts;
    mutable QNetworkAccessManager *m_iconNetwork = nullptr;
    mutable int m_iconRevision = 0;

    PackageKitBackend *m_packageKit = nullptr;
    QNetworkAccessManager *m_network = nullptr;
    mutable QHash<QString, QUrl> m_originalIcons;
};
