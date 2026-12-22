/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "askknowledge.h"

#include <QTest>

using namespace Qt::StringLiterals;

class AskKnowledgeTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void providesArchitectureFactsForRelevantQuestions()
    {
        const QString context = AskKnowledge::contextForQuestion(u"What Debian version does SelvaraOS use?"_s);
        QVERIFY(context.contains(u"SelvaraOS "_s));
        QVERIFY(!context.contains(u"@DISTRO_VERSION"_s));
        QVERIFY(context.contains(u"Debian stable (Trixie)"_s));
        QVERIFY(context.contains(u"KWin"_s));
        QVERIFY(context.contains(u"docs/brief.md"_s));
    }

    void providesPrivacyFactsForRelevantQuestions()
    {
        const QString context = AskKnowledge::contextForQuestion(u"How does the Assistant handle my API key and privacy?"_s);
        QVERIFY(context.contains(u"KWallet"_s));
        QVERIFY(context.contains(u"off by default"_s));
        QVERIFY(context.contains(u"askclient.cpp"_s));
        QVERIFY(context.contains(u"Temporary Chat is not saved"_s));
        QVERIFY(context.contains(u"assistantconversationstore.cpp"_s));
    }

    void providesShortcutFactsForRelevantQuestions()
    {
        const QString context = AskKnowledge::contextForQuestion(u"How do I open Spotlight with a keyboard shortcut?"_s);
        QVERIFY(context.contains(u"Meta+Space"_s));
        QVERIFY(context.contains(u"Alt+F2"_s));
    }

    void providesVerifiedSettingsFacts()
    {
        const QString updates = AskKnowledge::contextForQuestion(u"How do software updates work?"_s);
        QVERIFY(updates.contains(u"once a day"_s));
        QVERIFY(updates.contains(u"without restarting"_s));

        const QString drivers = AskKnowledge::contextForQuestion(u"Where do I check my graphics drivers?"_s);
        QVERIFY(drivers.contains(u"System Drivers"_s));
        QVERIFY(drivers.contains(u"Secure Boot"_s));
    }

    void statesMigrationSourceLimits()
    {
        const QString context = AskKnowledge::contextForQuestion(u"Can I migrate files from Windows?"_s);
        QVERIFY(context.contains(u"read-only"_s));
        QVERIFY(context.contains(u"Windows and macOS migration are not implemented"_s));
    }

    void explainsSnapshotLimitsAndStoreSources()
    {
        const QString recovery = AskKnowledge::contextForQuestion(u"Can I roll back a failed system update?"_s);
        QVERIFY(recovery.contains(u"pre-update snapshot"_s));
        QVERIFY(recovery.contains(u"not available on every filesystem"_s));
        QVERIFY(recovery.contains(u"offline-update"_s));

        const QString store = AskKnowledge::contextForQuestion(u"How do I install Flatpak applications?"_s);
        QVERIFY(store.contains(u"configured Flatpak remotes"_s));
        QVERIFY(store.contains(u"PackageKit"_s));
        QVERIFY(store.contains(u"catalog.cpp"_s));
    }

    void unrelatedQuestionsReceiveNoProductContext()
    {
        QVERIFY(AskKnowledge::contextForQuestion(u"What is the weather in Rome today?"_s).isEmpty());
    }
};

QTEST_GUILESS_MAIN(AskKnowledgeTest)
#include "askknowledgetest.moc"
