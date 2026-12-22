/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "spotlightengine.h"

#include "spotlightanswers.h"

#include <KConfigGroup>
#include <KGlobalAccel>
#include <KLocalizedString>
#include <KRunner/RunnerManager>

#include <QAction>

using namespace Qt::StringLiterals;

SpotlightEngine::SpotlightEngine(QObject *parent)
    : QObject(parent)
    , m_actionsManager(new KRunner::RunnerManager(this))
    , m_answers(new SpotlightAnswers(this))
    , m_toggleAction(new QAction(this))
{
    // Runners that act rather than find: commands, session and power
    // actions, settings, windows, web shortcuts, locations, help.
    m_actionsManager->setAllowedRunners({
        u"krunner_shell"_s,
        u"krunner_sessions"_s,
        u"krunner_powerdevil"_s,
        u"krunner_@DISTRO_ID@_settings"_s,
        u"krunner_@DISTRO_ID@_othersystem"_s,
        u"krunner_kwin"_s,
        u"krunner_webshortcuts"_s,
        u"krunner_kill"_s,
        u"locations"_s,
        u"helprunner"_s,
    });

    m_toggleAction->setObjectName(u"spotlight"_s);
    m_toggleAction->setText(i18nc("@action global shortcut", "Search"));
    applyShortcuts();
    connect(m_toggleAction, &QAction::triggered, this, &SpotlightEngine::toggleRequested);

    // The shortcut scheme is chosen in the Welcome app and Settings.
    m_settings = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
    m_settingsWatcher = KConfigWatcher::create(m_settings);
    connect(m_settingsWatcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"Input"_s) {
            applyShortcuts();
        }
    });
}

// Meta+Space, plus the keys that open KRunner on a stock Plasma desktop,
// since Spotlight replaces it (ADR-0126). The macOS scheme makes Left Alt
// act as Ctrl (ADR-0143), so Command+Space arrives as Ctrl+Space.
void SpotlightEngine::applyShortcuts()
{
    QList<QKeySequence> keys = {
        QKeySequence(Qt::META | Qt::Key_Space),
        QKeySequence(Qt::ALT | Qt::Key_Space),
        QKeySequence(Qt::ALT | Qt::Key_F2),
    };
    const auto config = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
    if (config->group(u"Input"_s).readEntry("ShortcutScheme", u"linux"_s) == u"macos"_s) {
        keys.prepend(QKeySequence(Qt::CTRL | Qt::Key_Space));
    }
    KGlobalAccel::self()->setDefaultShortcut(m_toggleAction, keys, KGlobalAccel::NoAutoloading);
    KGlobalAccel::self()->setShortcut(m_toggleAction, keys, KGlobalAccel::NoAutoloading);
}

QObject *SpotlightEngine::answers() const
{
    return m_answers;
}

KRunner::RunnerManager *SpotlightEngine::actionsManager() const
{
    return m_actionsManager;
}

QString SpotlightEngine::filesRunner() const
{
    return u"baloosearch"_s;
}
