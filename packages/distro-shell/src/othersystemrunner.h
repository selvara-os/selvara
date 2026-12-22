/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KRunner/AbstractRunner>

#include <QList>
#include <QString>
#include <QStringList>

// "Restart into Windows" in Search (ADR-0481): a result for each other
// system of the computer when the words typed are part of "Restart into
// Windows" (in the user's language or in English) or of the system's
// name. Running it asks the shell for the same confirmation as the system
// menu; nothing restarts without it.
class OtherSystemRunner : public KRunner::AbstractRunner
{
    Q_OBJECT

public:
    OtherSystemRunner(QObject *parent, const KPluginMetaData &metaData);

    struct System {
        QString id;
        QString name;
        // What the result is found by, lower case.
        QStringList phrases;
        QString text;
    };
    // How well query matches the phrases: 0 for no match, 1 for a whole
    // phrase.
    static qreal score(const QStringList &phrases, const QString &query);

    void match(KRunner::RunnerContext &context) override;
    void run(const KRunner::RunnerContext &context, const KRunner::QueryMatch &match) override;

protected:
    void init() override;

private:
    QList<System> m_systems;
};
