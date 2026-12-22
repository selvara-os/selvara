// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "aboutmodule.h"

#include "licensesmodel.h"
#include "systeminfo.h"

#include <KIO/OpenFileManagerWindowJob>
#include <KIO/OpenUrlJob>
#include <KLocalizedString>
#include <KOSRelease>
#include <KPluginFactory>

#include <QDir>
#include <QFileInfo>
#include <QProcess>
#include <QUrl>

using namespace Qt::StringLiterals;

K_PLUGIN_CLASS_WITH_JSON(AboutModule, "kcm_@DISTRO_ID@_about.json")

AboutModule::AboutModule(QObject *parent, const KPluginMetaData &data)
    : KQuickConfigModule(parent, data)
    , m_licensesModel(new LicensesModel(this))
    , m_licenses(new QSortFilterProxyModel(this))
{
    setButtons(NoAdditionalButton);

    const KOSRelease release;
    m_name = release.name();
    // "Canopy Beta 1 (0.1.0~beta1)": the release name and the
    // sortable version (ADR-0193).
    m_version = release.versionId().isEmpty() ? release.version() : u"%1 (%2)"_s.arg(release.version(), release.versionId());
    m_logo = release.logo().isEmpty() ? u"@DISTRO_ID@-logo"_s : release.logo();
    m_homeUrl = release.homeUrl();
    m_bugReportUrl = release.bugReportUrl();

    const auto fact = [this](const QString &label, const QString &value) {
        m_facts.append(QVariantMap{{u"label"_s, label}, {u"value"_s, value}});
    };
    fact(i18nc("@label", "Processor"), SystemInfo::processor());
    fact(i18nc("@label", "Memory"), SystemInfo::memory());
    fact(i18nc("@label", "Graphics"), SystemInfo::graphics());
    fact(i18nc("@label", "Environment"), SystemInfo::environment());
    fact(i18nc("@label", "Linux version"), SystemInfo::kernel());

    m_licenses->setSourceModel(m_licensesModel);
    m_licenses->setFilterRole(LicensesModel::PackageRole);
    m_licenses->setFilterCaseSensitivity(Qt::CaseInsensitive);
    connect(m_licensesModel, &LicensesModel::loadingChanged, this, &AboutModule::licensesLoadingChanged);
}

QString AboutModule::name() const
{
    return m_name;
}

QString AboutModule::version() const
{
    return m_version;
}

QString AboutModule::logo() const
{
    return m_logo;
}

QString AboutModule::homeUrl() const
{
    return m_homeUrl;
}

QString AboutModule::bugReportUrl() const
{
    return m_bugReportUrl;
}

QVariantList AboutModule::facts() const
{
    return m_facts;
}

QSortFilterProxyModel *AboutModule::licenses() const
{
    return m_licenses;
}

bool AboutModule::licensesLoading() const
{
    return m_licensesModel->loading();
}

void AboutModule::loadLicenses()
{
    m_licensesModel->load();
}

void AboutModule::openCompatibilityMode()
{
    // Settings is one window: a second launch hands it the page.
    QProcess::startDetached(u"@DISTRO_ID@-settings"_s, {u"kcm_@DISTRO_ID@_x11"_s});
}

void AboutModule::replayWelcome()
{
    QProcess::startDetached(u"@DISTRO_ID@-welcome"_s, {});
}

QString AboutModule::reportState() const
{
    return m_reportState;
}

QString AboutModule::reportPath() const
{
    return m_reportPath;
}

QString AboutModule::reportFileName() const
{
    return QFileInfo(m_reportPath).fileName();
}

QString AboutModule::reportError() const
{
    return m_reportError;
}

void AboutModule::createHardwareReport()
{
    if (m_report) {
        return;
    }
    const QString collector = u"/usr/libexec/@DISTRO_ID@/hardware-report"_s;
    m_reportPath.clear();
    m_reportError.clear();
    if (!QFileInfo(collector).isExecutable()) {
        m_reportState = u"failed"_s;
        m_reportError = i18nc("@info", "The tool that writes the report is missing on this computer. Install the latest updates in Software Update, then try again.");
        Q_EMIT reportChanged();
        return;
    }

    m_report = new QProcess(this);
    m_report->setProgram(collector);
    m_report->setArguments({u"--output"_s, QDir::homePath()});
    m_report->setProcessChannelMode(QProcess::SeparateChannels);
    connect(m_report, &QProcess::finished, this, [this](int exitCode, QProcess::ExitStatus status) {
        const QString out = QString::fromUtf8(m_report->readAllStandardOutput()).trimmed();
        const QString err = QString::fromUtf8(m_report->readAllStandardError()).trimmed();
        const QString path = out.section(u'\n', -1).trimmed();
        if (status == QProcess::NormalExit && exitCode == 0 && QFileInfo::exists(path)) {
            m_reportState = u"done"_s;
            m_reportPath = path;
        } else {
            m_reportState = u"failed"_s;
            // The collector explains a refusal (personal details it could
            // not remove) in its last line; anything else gets the general
            // advice.
            const QString reason = err.section(u'\n', -1).trimmed();
            m_reportError = reason.startsWith(u"The report was not written"_s)
                ? i18nc("@info", "The report was not saved because it still contained personal details that could not be removed. Nothing was sent.")
                : i18nc("@info", "The report could not be created. Make sure there is free space in your home folder, then try again.");
        }
        m_report->deleteLater();
        m_report = nullptr;
        Q_EMIT reportChanged();
    });
    connect(m_report, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        m_reportState = u"failed"_s;
        m_reportError = i18nc("@info", "The report could not be created. Make sure there is free space in your home folder, then try again.");
        m_report->deleteLater();
        m_report = nullptr;
        Q_EMIT reportChanged();
    });
    m_reportState = u"working"_s;
    Q_EMIT reportChanged();
    m_report->start();
}

void AboutModule::showHardwareReport()
{
    if (m_reportPath.isEmpty()) {
        return;
    }
    KIO::highlightInFileManager({QUrl::fromLocalFile(m_reportPath)});
}

void AboutModule::openCopyright(const QString &path)
{
    if (!path.startsWith(u"/usr/share/doc/"_s)) {
        return;
    }
    auto job = new KIO::OpenUrlJob(QUrl::fromLocalFile(path), u"text/plain"_s);
    job->start();
}

#include "aboutmodule.moc"
