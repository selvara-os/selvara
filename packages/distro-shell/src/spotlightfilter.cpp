/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "spotlightfilter.h"

#include "appsmodel.h"

#include <KLocalizedString>
#include <KRunner/AbstractRunner>
#include <KRunner/QueryMatch>
#include <KRunner/ResultsModel>

#include <QRegularExpression>
#include <QStandardPaths>
#include <QUrl>

using namespace Qt::StringLiterals;

AppsModel *SpotlightFilter::apps() const
{
    return m_apps;
}

void SpotlightFilter::setApps(AppsModel *apps)
{
    if (apps == m_apps) {
        return;
    }
    if (m_apps) {
        disconnect(m_apps, nullptr, this, nullptr);
    }
    m_apps = apps;
    if (m_apps) {
        connect(m_apps, &AppsModel::applicationsChanged, this, &SpotlightFilter::invalidateRowsFilter);
    }
    invalidateRowsFilter();
    // Kept sorted as results arrive (lessThan: the Store last).
    sort(0);
    Q_EMIT appsChanged();
}

bool SpotlightFilter::run(const QModelIndex &index)
{
    bool ran = false;
    QMetaObject::invokeMethod(sourceModel(), "run", Q_RETURN_ARG(bool, ran), Q_ARG(QModelIndex, mapToSource(index)));
    return ran;
}

bool SpotlightFilter::runAction(const QModelIndex &index, int actionNumber)
{
    bool ran = false;
    QMetaObject::invokeMethod(sourceModel(), "runAction", Q_RETURN_ARG(bool, ran), Q_ARG(QModelIndex, mapToSource(index)), Q_ARG(int, actionNumber));
    return ran;
}

bool SpotlightFilter::excludeApplications() const
{
    return m_excludeApplications;
}

void SpotlightFilter::setExcludeApplications(bool exclude)
{
    if (exclude == m_excludeApplications) {
        return;
    }
    m_excludeApplications = exclude;
    invalidateRowsFilter();
    Q_EMIT excludeApplicationsChanged();
}

bool SpotlightFilter::hideCalculations() const
{
    return m_hideCalculations;
}

void SpotlightFilter::setHideCalculations(bool hide)
{
    if (hide == m_hideCalculations) {
        return;
    }
    m_hideCalculations = hide;
    invalidateRowsFilter();
    Q_EMIT hideCalculationsChanged();
}

namespace
{
const QString storeRunner = u"krunner_appstream"_s;
// KDE's settings runner lists the pages of KDE's own System Settings; ours
// lists the pages of @DISTRO_NAME@ Settings (ADR-0437).
const QString kdeSettingsRunner = u"krunner_systemsettings"_s;
const QString ourSettingsRunner = u"krunner_@DISTRO_ID@_settings"_s;
const QString shellRunner = u"krunner_shell"_s;
}

// What the user typed reads as a command: more than one word, a path, or
// a shell operator. A single plain word ("wall", "set") is a word, not a
// command, whatever program of that name there is (ADR-0437).
bool SpotlightFilter::looksLikeCommand(const QString &query)
{
    const QString text = query.trimmed();
    if (text.isEmpty()) {
        return false;
    }
    static const QRegularExpression command(u"\\s|^[/~.]|[|&;<>$]"_s);
    return command.match(text).hasMatch();
}

bool SpotlightFilter::offersCommand(const QString &query)
{
    if (looksLikeCommand(query)) {
        return true;
    }
    const QString word = query.trimmed();
    // Not the programs that by their bare name write to everybody or stop
    // the computer: one press of Enter must not do that.
    static const QStringList never{u"wall"_s, u"set"_s, u"reboot"_s, u"halt"_s, u"poweroff"_s, u"shutdown"_s};
    static const QRegularExpression name(u"^[a-z0-9][a-z0-9._+-]+$"_s);
    return name.match(word).hasMatch() && !never.contains(word) && !QStandardPaths::findExecutable(word).isEmpty();
}

QString SpotlightFilter::runnerId(const QModelIndex &sourceIndex) const
{
    const auto match = sourceIndex.data(KRunner::ResultsModel::QueryMatchRole).value<KRunner::QueryMatch>();
    return match.isValid() && match.runner() ? match.runner()->id() : QString();
}

QVariant SpotlightFilter::data(const QModelIndex &index, int role) const
{
    const QModelIndex source = mapToSource(index);
    const QString runner = runnerId(source);
    // The page's symbol by its name, which the row draws as a monochrome
    // mask (a QIcon would draw as the file's own colour).
    if (role == Qt::DecorationRole && runner == ourSettingsRunner) {
        return source.data(KRunner::ResultsModel::QueryMatchRole).value<KRunner::QueryMatch>().iconName();
    }
    if (role == KRunner::ResultsModel::CategoryRole) {
        if (runner == storeRunner) {
            return i18nc("@title:group search results from the app store", "Store");
        }
        if (runner == shellRunner) {
            return i18nc("@title:group search results that run a typed command", "Run a Command");
        }
    }
    return QSortFilterProxyModel::data(index, role);
}

// Everything that is installed or on this computer first, then the Store,
// and a command to run last of all: it never ranks first.
int SpotlightFilter::rank(const QModelIndex &sourceIndex) const
{
    const QString runner = runnerId(sourceIndex);
    return runner == shellRunner ? 2 : runner == storeRunner ? 1 : 0;
}

bool SpotlightFilter::lessThan(const QModelIndex &left, const QModelIndex &right) const
{
    const int leftRank = rank(left);
    const int rightRank = rank(right);
    if (leftRank != rightRank) {
        return leftRank < rightRank;
    }
    return left.row() < right.row();
}

bool SpotlightFilter::filterAcceptsRow(int sourceRow, const QModelIndex &sourceParent) const
{
    const QModelIndex source = sourceModel()->index(sourceRow, 0, sourceParent);
    const QString runner = runnerId(source);
    if (runner == kdeSettingsRunner) {
        return false;
    }
    // Search's own answer card says it: no second row for the same sum.
    if (m_hideCalculations && (runner == u"calculator"_s || runner == u"unitconverter"_s)) {
        return false;
    }
    if (runner == shellRunner) {
        return offersCommand(sourceModel()->property("queryString").toString());
    }
    if (runner == storeRunner) {
        // Only what has the typed text in its name: the store's own search
        // also matches descriptions ("Get KDocker" for "firef").
        const QString query = sourceModel()->property("queryString").toString().trimmed();
        const QString name = source.data(Qt::DisplayRole).toString();
        // KDE's theme tools (Plasma, Breeze, Oxygen, Kvantum) have no place
        // in a system without those themes (ADR-0350).
        static const QRegularExpression kdeThemes(u"\\b(Plasma|Breeze|Oxygen|Kvantum)\\b"_s);
        return query.size() >= 2 && name.contains(query, Qt::CaseInsensitive) && !kdeThemes.match(name).hasMatch();
    }
    if (!m_apps) {
        return true;
    }
    // KRunner's results carry their URLs in the "urls" role, a
    // QList<QUrl> (KRunner::QueryMatch::urls()).
    const int urlsRole = sourceModel()->roleNames().key("urls", -1);
    if (urlsRole < 0) {
        return true;
    }
    const auto urls = sourceModel()->index(sourceRow, 0, sourceParent).data(urlsRole).value<QList<QUrl>>();
    for (const QUrl &url : urls) {
        if (const QString desktopId = AppsModel::desktopIdForUrl(url); !desktopId.isEmpty()) {
            if (m_excludeApplications) {
                return false;
            }
            return m_apps->isShown(desktopId);
        }
    }
    return true;
}
