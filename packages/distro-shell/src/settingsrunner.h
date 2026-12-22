/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "settingspages.h"

#include <KRunner/AbstractRunner>

#include <QList>

class HardwarePresence;

// The pages of @DISTRO_NAME@ Settings for Search (ADR-0437): found by their
// names, in the user's language and in English, and by the keywords of
// their modules, best match first, each with the sidebar's monochrome
// symbol. Replaces KDE's own settings runner, whose pages are the KDE
// ones and whose matching knew neither our names nor our symbols.
class SettingsRunner : public KRunner::AbstractRunner
{
    Q_OBJECT

public:
    SettingsRunner(QObject *parent, const KPluginMetaData &metaData);

    void match(KRunner::RunnerContext &context) override;
    void run(const KRunner::RunnerContext &context, const KRunner::QueryMatch &match) override;

protected:
    void init() override;

private:
    QList<SettingsPage> m_pages;
    HardwarePresence *m_hardware = nullptr;
};
