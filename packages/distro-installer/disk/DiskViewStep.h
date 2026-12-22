// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The Disk page (ADR-0410): our own QML page on Calamares' partitioning
// engine. The view step replaces the stock `partition` module's page but
// keeps its engine: Config, PartitionCoreModule, PartitionActions and the
// partitioning jobs come from the installed Calamares partition plugin
// (libcalamares_viewmodule_partition.so, built with SHARED_LIB and default
// symbol visibility), compiled against the headers of the same Calamares
// version in upstream/.

#pragma once

#include "DiskChoice.h"

#include "locale/TranslatableConfiguration.h"
#include "utils/PluginFactory.h"
#include "viewpages/QmlViewStep.h"

#include <QFutureWatcher>
#include <QPointer>

class Config;
class PartitionCoreModule;
class PartitionPage;
class QStackedWidget;

class PLUGINDLLEXPORT DiskViewStep : public Calamares::QmlViewStep
{
    Q_OBJECT

public:
    explicit DiskViewStep(QObject *parent = nullptr);
    ~DiskViewStep() override;

    QString prettyName() const override;
    QString prettyStatus() const override;
    QWidget *widget() override;

    void next() override;
    void back() override;

    bool isNextEnabled() const override;
    bool isBackEnabled() const override;
    bool isAtBeginning() const override;
    bool isAtEnd() const override;

    void onActivate() override;
    void onLeave() override;

    void setConfigurationMap(const QVariantMap &configurationMap) override;
    Calamares::JobList jobs() const override;
    Calamares::RequirementsList checkRequirements() override;

protected:
    QObject *getConfig() override;

private:
    bool manualShown() const;
    void warnManualLayout();

    Config *m_config;
    PartitionCoreModule *m_core;
    DiskChoice *m_choice;
    QStackedWidget *m_stack = nullptr;
    QPointer<PartitionPage> m_manualPage;
    QFutureWatcher<void> *m_future = nullptr;
    Calamares::Locale::TranslatedString m_name;
    Calamares::Locale::TranslatedString m_noStartTitle;
    Calamares::Locale::TranslatedString m_noStartText;
};

CALAMARES_PLUGIN_FACTORY_DECLARATION(DiskViewStepFactory)
