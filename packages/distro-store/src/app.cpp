// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "app.h"

App::App(Source source, const QString &key, const QString &appId, QObject *parent)
    : QObject(parent)
    , m_source(source)
    , m_key(key)
    , m_appId(appId)
{
}

void App::setData(const Data &data)
{
    m_name = data.name;
    m_summary = data.summary;
    m_description = data.description;
    m_icon = data.icon;
    m_developer = data.developer;
    m_license = data.license;
    m_homepage = data.homepage;
    m_screenshots = data.screenshots;
    m_keywords = data.keywords;
    m_categories = data.categories;
    if (!data.version.isEmpty()) {
        m_version = data.version;
    }
    if (!data.desktopId.isEmpty()) {
        m_desktopId = data.desktopId;
    }
    m_remote = data.remote;
    if (!data.ref.isEmpty()) {
        m_ref = data.ref;
    }
    m_packageName = data.packageName;
    m_userInstallation = data.userInstallation;
    updateSearch();
    Q_EMIT changed();
}

void App::updateSearch()
{
    m_searchName = m_name.toLower();
    m_searchText = (m_appId + u' ' + m_keywords.join(u' ') + u' ' + m_summary + u' ' + m_developer).toLower();
}

void App::setSourceName(const QString &name)
{
    if (name != m_sourceName) {
        m_sourceName = name;
        Q_EMIT changed();
    }
}

void App::setInstalled(bool installed, const QString &installedId)
{
    if (installed == m_installed && installedId == m_installedId) {
        return;
    }
    m_installed = installed;
    m_installedId = installedId;
    if (!installed) {
        m_updatable = false;
        m_newVersion.clear();
    }
    Q_EMIT changed();
}

void App::setVersion(const QString &version)
{
    if (version != m_version) {
        m_version = version;
        Q_EMIT changed();
    }
}

void App::setLicense(const QString &license)
{
    if (license != m_license) {
        m_license = license;
        Q_EMIT changed();
    }
}

void App::setUserInstallation(bool user)
{
    if (user != m_userInstallation) {
        m_userInstallation = user;
        Q_EMIT changed();
    }
}

void App::setRef(const QString &ref)
{
    if (ref != m_ref) {
        m_ref = ref;
        Q_EMIT changed();
    }
}

void App::setDesktopId(const QString &desktopId)
{
    if (desktopId != m_desktopId) {
        m_desktopId = desktopId;
        Q_EMIT changed();
    }
}

void App::setUpdate(bool updatable, const QString &newVersion)
{
    if (updatable == m_updatable && newVersion == m_newVersion) {
        return;
    }
    m_updatable = updatable;
    m_newVersion = newVersion;
    Q_EMIT changed();
}

void App::setSizes(qint64 installed, qint64 download)
{
    m_installedSize = installed;
    m_downloadSize = download;
    Q_EMIT changed();
}

void App::setRemovable(bool removable)
{
    if (removable != m_removable) {
        m_removable = removable;
        Q_EMIT changed();
    }
}

void App::setState(State state, int progress, const QString &status)
{
    m_state = state;
    m_progress = progress;
    m_status = status;
    if (state != Idle) {
        m_error.clear();
        m_errorDetails.clear();
    } else {
        m_canCancel = false;
    }
    Q_EMIT changed();
}

void App::setProgress(int progress, const QString &status)
{
    if (progress == m_progress && (status.isEmpty() || status == m_status)) {
        return;
    }
    m_progress = progress;
    if (!status.isEmpty()) {
        m_status = status;
    }
    Q_EMIT changed();
}

void App::setError(const QString &error, const QString &details)
{
    m_error = error;
    m_errorDetails = details;
    Q_EMIT changed();
}

void App::setCanCancel(bool can)
{
    if (can != m_canCancel) {
        m_canCancel = can;
        Q_EMIT changed();
    }
}

void App::clearError()
{
    if (!m_error.isEmpty()) {
        m_error.clear();
        m_errorDetails.clear();
        Q_EMIT changed();
    }
}
