/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "othersystemrunner.h"

#include <KLocalizedString>
#include <KPluginFactory>
#include <KPluginMetaData>
#include <KRunner/QueryMatch>
#include <KRunner/RunnerContext>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QProcess>

using namespace Qt::StringLiterals;

OtherSystemRunner::OtherSystemRunner(QObject *parent, const KPluginMetaData &metaData)
    : KRunner::AbstractRunner(parent, metaData)
{
}

// The list once, when Search first needs it: the other systems of a
// computer do not change while it runs.
void OtherSystemRunner::init()
{
    QProcess helper;
    helper.start(u"/usr/libexec/@DISTRO_ID@/other-system"_s, {u"list"_s});
    if (!helper.waitForFinished(5000) || helper.exitStatus() != QProcess::NormalExit || helper.exitCode() != 0) {
        return;
    }
    const QStringList lines = QString::fromUtf8(helper.readAllStandardOutput()).split(u'\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const QStringList fields = line.split(u'\t');
        if (fields.size() != 3 || fields.at(0).isEmpty() || fields.at(2).trimmed().isEmpty()) {
            continue;
        }
        System system;
        system.id = fields.at(0);
        system.name = fields.at(2).trimmed();
        system.text = i18nc("@action search result %1 is another operating system, e.g. Windows", "Restart into %1", system.name);
        system.phrases = {system.text.toLower(), u"restart into %1"_s.arg(system.name).toLower(), system.name.toLower()};
        m_systems.append(system);
    }
}

qreal OtherSystemRunner::score(const QStringList &phrases, const QString &query)
{
    const QString typed = query.simplified().toLower();
    if (typed.size() < 3) {
        return 0;
    }
    qreal best = 0;
    for (const QString &phrase : phrases) {
        if (phrase == typed) {
            return 1;
        }
        if (phrase.startsWith(typed)) {
            best = qMax(best, 0.9);
        } else if (phrase.contains(u' ' + typed)) {
            best = qMax(best, 0.7);
        }
    }
    return best;
}

void OtherSystemRunner::match(KRunner::RunnerContext &context)
{
    QList<KRunner::QueryMatch> matches;
    for (const System &system : std::as_const(m_systems)) {
        const qreal relevance = score(system.phrases, context.query());
        if (relevance <= 0) {
            continue;
        }
        KRunner::QueryMatch match(this);
        match.setId(system.id);
        match.setText(system.text);
        match.setMatchCategory(i18nc("@title:group search results", "System"));
        match.setIconName(u"@DISTRO_ID@-restart-other-symbolic"_s);
        match.setCategoryRelevance(relevance >= 0.9 ? KRunner::QueryMatch::CategoryRelevance::High : KRunner::QueryMatch::CategoryRelevance::Low);
        match.setRelevance(relevance);
        match.setData(system.id);
        matches.append(match);
    }
    context.addMatches(matches);
}

void OtherSystemRunner::run(const KRunner::RunnerContext &, const KRunner::QueryMatch &match)
{
    auto message = QDBusMessage::createMethodCall(u"org.@DISTRO_ID@.Shell"_s, u"/OtherSystems"_s, u"org.@DISTRO_ID@.OtherSystems"_s, u"askRestart"_s);
    message.setArguments({match.data().toString()});
    QDBusConnection::sessionBus().asyncCall(message);
}

K_PLUGIN_CLASS_WITH_JSON(OtherSystemRunner, "othersystemrunner.json")

#include "othersystemrunner.moc"
