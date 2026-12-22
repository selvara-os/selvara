// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "DiskViewStep.h"

#include "Config.h"
#include "core/DeviceModel.h"
#include "core/PartUtils.h"
#include "core/PartitionCoreModule.h"
#include "gui/PartitionPage.h"

#include "GlobalStorage.h"
#include "JobQueue.h"
#include "utils/Logger.h"
#include "utils/Variant.h"

#include <kpmcore/core/partition.h>

#include <QMessageBox>
#include <QStackedWidget>
#include <QtConcurrent/QtConcurrent>

CALAMARES_PLUGIN_FACTORY_DEFINITION(DiskViewStepFactory, registerPlugin<DiskViewStep>();)

namespace
{
Calamares::Locale::TranslatedString translated(const QVariantMap &map, const QString &key, const QString &fallback)
{
    return map.contains(key) ? Calamares::Locale::TranslatedString(map, key) : Calamares::Locale::TranslatedString(fallback);
}
}

DiskViewStep::DiskViewStep(QObject *parent)
    : Calamares::QmlViewStep(parent)
    , m_config(new Config(this))
    , m_core(new PartitionCoreModule(this))
    , m_choice(new DiskChoice(m_config, m_core, this))
    , m_name(QStringLiteral("Disk"))
    , m_noStartTitle(QString())
    , m_noStartText(QString())
{
    connect(m_choice, &DiskChoice::nextEnabledChanged, this, [this] {
        Q_EMIT nextStatusChanged(isNextEnabled());
    });
    connect(m_core, &PartitionCoreModule::hasRootMountPointChanged, this, [this] {
        Q_EMIT nextStatusChanged(isNextEnabled());
    });
}

DiskViewStep::~DiskViewStep()
{
    if (m_stack && !m_stack->parent()) {
        delete m_stack;
    }
}

QString DiskViewStep::prettyName() const
{
    return m_name.get();
}

QString DiskViewStep::prettyStatus() const
{
    // The page writes the summary in the page's language; the manual path
    // has no plain description, so it lists the engine's own steps.
    if (m_choice->action() != QLatin1String("manual") || !m_choice->summary().isEmpty()) {
        return m_choice->summary();
    }
    QStringList lines;
    for (const auto &job : m_core->jobs(m_config)) {
        const QString line = job->prettyDescription();
        if (!line.isEmpty()) {
            lines.append(line);
        }
    }
    return lines.join(QStringLiteral("<br/>"));
}

QWidget *DiskViewStep::widget()
{
    if (!m_stack) {
        m_stack = new QStackedWidget;
        m_stack->setContentsMargins(0, 0, 0, 0);
        m_stack->addWidget(QmlViewStep::widget());
    }
    return m_stack;
}

bool DiskViewStep::manualShown() const
{
    return m_stack && m_manualPage && m_stack->currentWidget() == m_manualPage;
}

void DiskViewStep::next()
{
    // "Choose the parts yourself" hands over to Calamares' own manual page.
    if (!manualShown() && m_choice->action() == QLatin1String("manual")) {
        m_config->setInstallChoice(Config::InstallChoice::Manual);
        if (!m_manualPage) {
            m_manualPage = new PartitionPage(m_core, *m_config);
            m_stack->addWidget(m_manualPage);
        }
        m_stack->setCurrentWidget(m_manualPage);
        m_manualPage->selectDeviceByIndex(qMax(0, m_choice->disk()));
        if (m_core->isDirty()) {
            m_manualPage->onRevertClicked();
        }
        Q_EMIT nextStatusChanged(isNextEnabled());
    }
}

void DiskViewStep::back()
{
    if (manualShown()) {
        m_stack->setCurrentIndex(0);
        m_manualPage->deleteLater();
        m_manualPage = nullptr;
        if (m_core->isDirty()) {
            m_core->revertAllDevices();
        }
        Q_EMIT nextStatusChanged(isNextEnabled());
    }
}

bool DiskViewStep::isNextEnabled() const
{
    if (manualShown()) {
        return m_core->hasRootMountPoint();
    }
    return m_choice->nextEnabled();
}

bool DiskViewStep::isBackEnabled() const
{
    return true;
}

bool DiskViewStep::isAtBeginning() const
{
    return !manualShown();
}

bool DiskViewStep::isAtEnd() const
{
    return manualShown() || m_choice->action() != QLatin1String("manual");
}

void DiskViewStep::onActivate()
{
    m_config->fillGSSecondaryConfiguration();
    QmlViewStep::onActivate();
}

void DiskViewStep::onLeave()
{
    if (manualShown()) {
        warnManualLayout();
        return;
    }
    const QString action = m_choice->action();
    if (action == QLatin1String("erase")) {
        m_config->setInstallChoice(Config::InstallChoice::Erase);
    } else if (action == QLatin1String("replace")) {
        m_config->setInstallChoice(Config::InstallChoice::Replace);
    } else if (action == QLatin1String("alongside")) {
        m_config->setInstallChoice(Config::InstallChoice::Alongside);
    }
    if (action != QLatin1String("manual")) {
        m_choice->apply();
    }
    QmlViewStep::onLeave();
}

// The manual page's one check that matters for starting the computer, in
// our words: on UEFI, a part must hold the start-up files.
void DiskViewStep::warnManualLayout()
{
    if (!PartUtils::isEfiSystem()) {
        return;
    }
    const QString espMountPoint = Calamares::JobQueue::instance()->globalStorage()->value(QStringLiteral("efiSystemPartition")).toString();
    if (m_core->findPartitionByMountPoint(espMountPoint)) {
        return;
    }
    QMessageBox box(QMessageBox::Warning, m_noStartTitle.get(), m_noStartText.get().arg(espMountPoint), QMessageBox::Ok, m_manualPage);
    box.exec();
}

void DiskViewStep::setConfigurationMap(const QVariantMap &configurationMap)
{
    // As PartitionViewStep::setConfigurationMap.
    m_config->setConfigurationMap(configurationMap);
    auto *gs = Calamares::JobQueue::instance()->globalStorage();
    if (configurationMap.contains(QStringLiteral("swapPartitionName"))) {
        gs->insert(QStringLiteral("swapPartitionName"), Calamares::getString(configurationMap, QStringLiteral("swapPartitionName")));
    }
    gs->insert(QStringLiteral("drawNestedPartitions"), Calamares::getBool(configurationMap, QStringLiteral("drawNestedPartitions"), false));
    gs->insert(QStringLiteral("alwaysShowPartitionLabels"), Calamares::getBool(configurationMap, QStringLiteral("alwaysShowPartitionLabels"), true));
    gs->insert(QStringLiteral("enableLuksAutomatedPartitioning"),
               Calamares::getBool(configurationMap, QStringLiteral("enableLuksAutomatedPartitioning"), true));
    gs->insert(QStringLiteral("defaultPartitionTableType"), Calamares::getString(configurationMap, QStringLiteral("defaultPartitionTableType")));

    bool textsFound = false;
    const QVariantMap texts = Calamares::getSubMap(configurationMap, QStringLiteral("texts"), textsFound);
    m_name = translated(texts, QStringLiteral("step"), QStringLiteral("Disk"));
    m_noStartTitle = translated(texts, QStringLiteral("noStartTitle"), QStringLiteral("Nothing starts the computer"));
    m_noStartText = translated(texts,
                               QStringLiteral("noStartText"),
                               QStringLiteral("Choose a part of at least 300 MB for the start-up files, used at %1. Without it the computer may not start."));

    // The disks are read in the background, as Calamares does.
    m_future = new QFutureWatcher<void>(this);
    connect(m_future, &QFutureWatcher<void>::finished, this, [this] {
        m_choice->loaded();
        m_future->deleteLater();
        m_future = nullptr;
    });
    m_future->setFuture(QtConcurrent::run([this] {
        m_core->init();
    }));
    m_core->partitionLayout().init(m_config->defaultFsType(), configurationMap.value(QStringLiteral("partitionLayout")).toList());
    m_core->dirFSRestrictLayout().init(configurationMap.value(QStringLiteral("directoryFilesystemRestrictions")).toList());

    QmlViewStep::setConfigurationMap(configurationMap);
}

Calamares::JobList DiskViewStep::jobs() const
{
    return m_core->jobs(m_config);
}

Calamares::RequirementsList DiskViewStep::checkRequirements()
{
    if (m_future) {
        m_future->waitForFinished();
    }
    Calamares::RequirementsList list;
    // The same requirement as Calamares' page, so the first page explains it
    // in our words (reqDisk).
    list.append({QLatin1String("partitions"),
                 [] {
                     return tr("has at least one disk device available.");
                 },
                 [] {
                     return tr("There are no partitions to install on.");
                 },
                 m_core->deviceModel()->rowCount() > 0,
                 true});
    return list;
}

QObject *DiskViewStep::getConfig()
{
    return m_choice;
}
