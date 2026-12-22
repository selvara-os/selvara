// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KQuickConfigModule>

#include <QSortFilterProxyModel>

class LicensesModel;
class QProcess;

// About @DISTRO_NAME@: system identity from os-release, hardware facts and
// the acknowledgements and licenses page. Read-only: it has nothing to
// apply or save.
class AboutModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(QString name READ name CONSTANT)
    Q_PROPERTY(QString version READ version CONSTANT)
    Q_PROPERTY(QString logo READ logo CONSTANT)
    Q_PROPERTY(QString homeUrl READ homeUrl CONSTANT)
    Q_PROPERTY(QString bugReportUrl READ bugReportUrl CONSTANT)
    Q_PROPERTY(QVariantList facts READ facts CONSTANT)
    Q_PROPERTY(QSortFilterProxyModel *licenses READ licenses CONSTANT)
    Q_PROPERTY(bool licensesLoading READ licensesLoading NOTIFY licensesLoadingChanged)
    // Create Hardware Report (Nightly 3, Block 2 item 24): "idle", "working",
    // "done" or "failed"; the saved file and its name when done, the reason
    // in plain words when failed.
    Q_PROPERTY(QString reportState READ reportState NOTIFY reportChanged)
    Q_PROPERTY(QString reportPath READ reportPath NOTIFY reportChanged)
    Q_PROPERTY(QString reportFileName READ reportFileName NOTIFY reportChanged)
    Q_PROPERTY(QString reportError READ reportError NOTIFY reportChanged)

public:
    AboutModule(QObject *parent, const KPluginMetaData &data);

    QString name() const;
    QString version() const;
    QString logo() const;
    QString homeUrl() const;
    QString bugReportUrl() const;
    QVariantList facts() const;
    QSortFilterProxyModel *licenses() const;
    bool licensesLoading() const;
    QString reportState() const;
    QString reportPath() const;
    QString reportFileName() const;
    QString reportError() const;

    Q_INVOKABLE void loadLicenses();
    // Opens Settings > About > Compatibility Mode (ADR-0244).
    Q_INVOKABLE void openCompatibilityMode();
    Q_INVOKABLE void openCopyright(const QString &path);
    // Opens the Welcome app again, from its first page (ADR-0427).
    Q_INVOKABLE void replayWelcome();
    // Writes the hardware report into the home folder with the collector
    // of @DISTRO_ID@-base; nothing is sent anywhere.
    Q_INVOKABLE void createHardwareReport();
    // Shows the saved report selected in Files.
    Q_INVOKABLE void showHardwareReport();

Q_SIGNALS:
    void licensesLoadingChanged();
    void reportChanged();

private:
    QString m_name;
    QString m_version;
    QString m_logo;
    QString m_homeUrl;
    QString m_bugReportUrl;
    QVariantList m_facts;
    LicensesModel *m_licensesModel;
    QSortFilterProxyModel *m_licenses;
    QProcess *m_report = nullptr;
    QString m_reportState = QStringLiteral("idle");
    QString m_reportPath;
    QString m_reportError;
};
