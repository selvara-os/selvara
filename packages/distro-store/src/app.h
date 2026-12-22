// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QStringList>
#include <QUrl>

// One app of the Store, whatever it comes from: Flathub (or another
// Flatpak remote), Debian or the @DISTRO_NAME@ repository. The pages show
// every app the same way; only the source line says where it comes from.
class App : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString key READ key CONSTANT)
    Q_PROPERTY(QString appId READ appId CONSTANT)
    Q_PROPERTY(QString name READ name NOTIFY changed)
    Q_PROPERTY(QString summary READ summary NOTIFY changed)
    Q_PROPERTY(QString description READ description NOTIFY changed)
    Q_PROPERTY(QString icon READ icon NOTIFY changed)
    Q_PROPERTY(QString developer READ developer NOTIFY changed)
    Q_PROPERTY(QString license READ license NOTIFY changed)
    Q_PROPERTY(QUrl homepage READ homepage NOTIFY changed)
    Q_PROPERTY(QStringList screenshots READ screenshots NOTIFY changed)
    Q_PROPERTY(Source source READ source CONSTANT)
    Q_PROPERTY(QString sourceName READ sourceName NOTIFY changed)
    Q_PROPERTY(QString version READ version NOTIFY changed)
    Q_PROPERTY(QString newVersion READ newVersion NOTIFY changed)
    Q_PROPERTY(qint64 installedSize READ installedSize NOTIFY changed)
    Q_PROPERTY(qint64 downloadSize READ downloadSize NOTIFY changed)
    Q_PROPERTY(bool installed READ isInstalled NOTIFY changed)
    Q_PROPERTY(bool updatable READ isUpdatable NOTIFY changed)
    Q_PROPERTY(bool canOpen READ canOpen NOTIFY changed)
    Q_PROPERTY(bool removable READ isRemovable NOTIFY changed)
    Q_PROPERTY(State state READ state NOTIFY changed)
    Q_PROPERTY(bool busy READ isBusy NOTIFY changed)
    Q_PROPERTY(int progress READ progress NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    // What the source said, for whoever wants to know; shown on request.
    Q_PROPERTY(QString errorDetails READ errorDetails NOTIFY changed)
    Q_PROPERTY(bool canCancel READ canCancel NOTIFY changed)

public:
    enum Source {
        Flatpak,
        Debian,
        Ours,
        // A file the user installed: an AppImage, an app from an archive.
        Local,
    };
    Q_ENUM(Source)

    enum State {
        Idle,
        Waiting,
        Installing,
        Removing,
        Updating,
    };
    Q_ENUM(State)

    App(Source source, const QString &key, const QString &appId, QObject *parent = nullptr);

    QString key() const { return m_key; }
    QString appId() const { return m_appId; }
    Source source() const { return m_source; }

    QString name() const { return m_name; }
    QString summary() const { return m_summary; }
    QString description() const { return m_description; }
    QString icon() const { return m_icon; }
    QString developer() const { return m_developer; }
    QString license() const { return m_license; }
    QUrl homepage() const { return m_homepage; }
    QStringList screenshots() const { return m_screenshots; }
    QString sourceName() const { return m_sourceName; }
    QString version() const { return m_version; }
    QString newVersion() const { return m_newVersion; }
    qint64 installedSize() const { return m_installedSize; }
    qint64 downloadSize() const { return m_downloadSize; }
    bool isInstalled() const { return m_installed; }
    bool isUpdatable() const { return m_updatable; }
    bool canOpen() const { return m_installed && !m_desktopId.isEmpty(); }
    bool isRemovable() const { return m_installed && m_removable; }
    State state() const { return m_state; }
    bool isBusy() const { return m_state != Idle; }
    int progress() const { return m_progress; }
    QString status() const { return m_status; }
    QString error() const { return m_error; }
    QString errorDetails() const { return m_errorDetails; }
    bool canCancel() const { return m_canCancel; }

    // Search: the words that find the app, lower case.
    QString searchName() const { return m_searchName; }
    QString searchText() const { return m_searchText; }
    QStringList categories() const { return m_categories; }
    QString desktopId() const { return m_desktopId; }

    // Flatpak: the remote and the full ref ("app/ID/ARCH/BRANCH"), and
    // whether it is installed for this user only.
    QString remote() const { return m_remote; }
    QString ref() const { return m_ref; }
    bool userInstallation() const { return m_userInstallation; }
    // Debian and ours: the name of what apt installs, and its identifiers
    // in the software service once known.
    QString packageName() const { return m_packageName; }
    QString installedId() const { return m_installedId; }

    // Filled by the catalog.
    struct Data {
        QString name;
        QString summary;
        QString description;
        QString icon;
        QString developer;
        QString license;
        QUrl homepage;
        QStringList screenshots;
        QStringList keywords;
        QStringList categories;
        QString version;
        QString desktopId;
        QString remote;
        QString ref;
        QString packageName;
        bool userInstallation = false;
    };
    void setData(const Data &data);
    void setSourceName(const QString &name);
    void setInstalled(bool installed, const QString &installedId = {});
    void setVersion(const QString &version);
    void setLicense(const QString &license);
    void setUserInstallation(bool user);
    void setRef(const QString &ref);
    void setDesktopId(const QString &desktopId);
    void setUpdate(bool updatable, const QString &newVersion = {});
    void setSizes(qint64 installed, qint64 download);
    void setRemovable(bool removable);
    void setState(State state, int progress = -1, const QString &status = {});
    void setProgress(int progress, const QString &status = {});
    void setError(const QString &error, const QString &details = {});
    void setCanCancel(bool can);
    void clearError();

    // Asked for once a page shows the app: sizes and other details that
    // need a question to the source.
    bool detailsRequested() const { return m_detailsRequested; }
    void setDetailsRequested(bool requested) { m_detailsRequested = requested; }

Q_SIGNALS:
    void changed();

private:
    void updateSearch();

    const Source m_source;
    const QString m_key;
    const QString m_appId;
    QString m_name;
    QString m_summary;
    QString m_description;
    QString m_icon;
    QString m_developer;
    QString m_license;
    QUrl m_homepage;
    QStringList m_screenshots;
    QStringList m_keywords;
    QStringList m_categories;
    QString m_sourceName;
    QString m_version;
    QString m_newVersion;
    QString m_desktopId;
    QString m_remote;
    QString m_ref;
    QString m_packageName;
    QString m_installedId;
    QString m_searchName;
    QString m_searchText;
    qint64 m_installedSize = -1;
    qint64 m_downloadSize = -1;
    bool m_installed = false;
    bool m_updatable = false;
    bool m_userInstallation = false;
    bool m_removable = true;
    bool m_detailsRequested = false;
    bool m_canCancel = false;
    State m_state = Idle;
    int m_progress = -1;
    QString m_status;
    QString m_error;
    QString m_errorDetails;
};
