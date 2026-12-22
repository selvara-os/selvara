/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "assistanttranscript.h"

#include <QSignalSpy>
#include <QTest>

class AssistantTranscriptTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void messagesAreKeptOnlyInTheLiveModel();
    void streamedAssistantTextUpdatesOneEntry();
    void userAndAssistantMessagesRoundTripWithoutChangingContent();
    void clearDeletesTheWholeTemporaryChat();
};

void AssistantTranscriptTest::messagesAreKeptOnlyInTheLiveModel()
{
    AssistantTranscript transcript;
    QCOMPARE(transcript.count(), 0);

    const int userRow = transcript.appendUserMessage(QStringLiteral("How do I update?"));
    const int answerRow = transcript.appendAssistantMessage();
    QCOMPARE(userRow, 0);
    QCOMPARE(answerRow, 1);
    QCOMPARE(transcript.count(), 2);
    QCOMPARE(transcript.data(transcript.index(userRow), AssistantTranscript::AuthorRole).toString(), QStringLiteral("user"));
    QCOMPARE(transcript.data(transcript.index(userRow), AssistantTranscript::TextRole).toString(), QStringLiteral("How do I update?"));
    QCOMPARE(transcript.data(transcript.index(answerRow), AssistantTranscript::AuthorRole).toString(), QStringLiteral("assistant"));
    QVERIFY(transcript.data(transcript.index(answerRow), AssistantTranscript::TextRole).toString().isEmpty());
}

void AssistantTranscriptTest::streamedAssistantTextUpdatesOneEntry()
{
    AssistantTranscript transcript;
    transcript.appendUserMessage(QStringLiteral("Question"));
    const int answerRow = transcript.appendAssistantMessage();
    QSignalSpy changed(&transcript, &QAbstractItemModel::dataChanged);
    QVERIFY(changed.isValid());

    transcript.updateMessage(answerRow, QStringLiteral("First"));
    transcript.updateMessage(answerRow, QStringLiteral("First and second"));

    QCOMPARE(transcript.count(), 2);
    QCOMPARE(changed.size(), 2);
    QCOMPARE(transcript.data(transcript.index(answerRow), AssistantTranscript::TextRole).toString(), QStringLiteral("First and second"));
}

void AssistantTranscriptTest::userAndAssistantMessagesRoundTripWithoutChangingContent()
{
    AssistantTranscript transcript;
    const QString userText = QStringLiteral("Please explain this setting.");
    const QString assistantText = QStringLiteral("### Ready\n\n```qml\ncolor: \"red\"\n```\n\nUse [the docs](https://example.invalid).");
    transcript.appendUserMessage(userText);
    const int answerRow = transcript.appendAssistantMessage();
    transcript.updateMessage(answerRow, assistantText);

    const QVariantList serialized = transcript.messages();
    transcript.clear();
    transcript.replaceMessages(serialized);

    QCOMPARE(transcript.count(), 2);
    QCOMPARE(transcript.data(transcript.index(0), AssistantTranscript::AuthorRole).toString(), QStringLiteral("user"));
    QCOMPARE(transcript.data(transcript.index(0), AssistantTranscript::TextRole).toString(), userText);
    QCOMPARE(transcript.data(transcript.index(1), AssistantTranscript::AuthorRole).toString(), QStringLiteral("assistant"));
    QCOMPARE(transcript.data(transcript.index(1), AssistantTranscript::TextRole).toString(), assistantText);
}

void AssistantTranscriptTest::clearDeletesTheWholeTemporaryChat()
{
    AssistantTranscript transcript;
    transcript.appendUserMessage(QStringLiteral("Private prompt"));
    const int answerRow = transcript.appendAssistantMessage();
    transcript.updateMessage(answerRow, QStringLiteral("Private answer"));
    QSignalSpy changed(&transcript, &AssistantTranscript::countChanged);
    QVERIFY(changed.isValid());

    transcript.clear();
    transcript.clear();

    QCOMPARE(transcript.count(), 0);
    QCOMPARE(changed.size(), 1);
    QVERIFY(!transcript.index(0).isValid());
}

QTEST_MAIN(AssistantTranscriptTest)
#include "assistanttranscripttest.moc"
