/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigWatcher>
#include <KRunner/RunnerManager>
#include <KSharedConfig>
#include <QObject>

class QAction;
class SpotlightAnswers;

// Search engines and the global shortcut of Spotlight (docs/brief.md 5.4).
// Results come from KRunner: all runners for the default view, Baloo for
// Files (ResultsModel.singleRunner in QML), and a separate manager limited
// to command-like runners for Actions.
class SpotlightEngine : public QObject
{
    Q_OBJECT
    Q_PROPERTY(KRunner::RunnerManager *actionsManager READ actionsManager CONSTANT)
    Q_PROPERTY(QString filesRunner READ filesRunner CONSTANT)
    Q_PROPERTY(QObject *answers READ answers CONSTANT)

public:
    explicit SpotlightEngine(QObject *parent = nullptr);

    KRunner::RunnerManager *actionsManager() const;
    QString filesRunner() const;
    // Sums, conversions, dates and clocks (SpotlightAnswers).
    QObject *answers() const;

Q_SIGNALS:
    // The global shortcut (Meta+Space by default) was pressed.
    void toggleRequested();

private:
    void applyShortcuts();

    KRunner::RunnerManager *m_actionsManager;
    SpotlightAnswers *m_answers;
    KSharedConfig::Ptr m_settings;
    KConfigWatcher::Ptr m_settingsWatcher;
    QAction *m_toggleAction;
};
