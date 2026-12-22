/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QSortFilterProxyModel>

class AppsModel;

// Spotlight's results without the applications the launcher does not show
// (KDE's System Settings, which Settings replaces, helpers, the other
// terminal, ADR-0159), so both list the same applications.
//
// Settings pages: only the pages of @DISTRO_NAME@ Settings, from our own
// runner (settingsrunner.h), never KDE's own pages (ADR-0437). Applications
// that are not installed: under "Store", after everything else, only when
// their name holds what was typed, so Return never installs something by
// accident (ADR-0349). The command runner shows only for input that looks
// like a command and comes last of all (ADR-0437).
class SpotlightFilter : public QSortFilterProxyModel
{
    Q_OBJECT
    Q_PROPERTY(AppsModel *apps READ apps WRITE setApps NOTIFY appsChanged)
    // Leaves out every application (Search shows them in its own grid,
    // ADR-0220); settings pages stay.
    Q_PROPERTY(bool excludeApplications READ excludeApplications WRITE setExcludeApplications NOTIFY excludeApplicationsChanged)
    // Leaves out KRunner's sums and conversions while Search's answer card
    // shows its own.
    Q_PROPERTY(bool hideCalculations READ hideCalculations WRITE setHideCalculations NOTIFY hideCalculationsChanged)

public:
    using QSortFilterProxyModel::QSortFilterProxyModel;

    AppsModel *apps() const;
    // KRunner's ResultsModel::run and runAction, through the filter.
    Q_INVOKABLE bool run(const QModelIndex &index);
    Q_INVOKABLE bool runAction(const QModelIndex &index, int actionNumber);
    void setApps(AppsModel *apps);
    bool excludeApplications() const;
    void setExcludeApplications(bool exclude);
    bool hideCalculations() const;
    void setHideCalculations(bool hide);
    QVariant data(const QModelIndex &index, int role) const override;
    // Whether typed text reads as a command rather than a word.
    static bool looksLikeCommand(const QString &query);
    // A command, or the exact name of a program on this computer: "echo"
    // offers to run it, last of all.
    static bool offersCommand(const QString &query);

Q_SIGNALS:
    void appsChanged();
    void excludeApplicationsChanged();
    void hideCalculationsChanged();

protected:
    bool filterAcceptsRow(int sourceRow, const QModelIndex &sourceParent) const override;
    bool lessThan(const QModelIndex &left, const QModelIndex &right) const override;

private:
    QString runnerId(const QModelIndex &sourceIndex) const;
    int rank(const QModelIndex &sourceIndex) const;

    AppsModel *m_apps = nullptr;
    bool m_excludeApplications = false;
    bool m_hideCalculations = false;
};
