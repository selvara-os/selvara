/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "askrequest.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTest>

using namespace Qt::StringLiterals;

class AskRequestTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void attachmentContextIsAddedToUserTextOnlyWhenPresent()
    {
        QCOMPARE(AskProtocol::withAttachmentContext(u"Summarize this"_s, {}), u"Summarize this"_s);
        const QString assembled = AskProtocol::withAttachmentContext(u"Summarize this"_s, u"file data"_s);
        QCOMPARE(assembled, u"Summarize this\n\nfile data"_s);
    }

    void sendConsentPolicy()
    {
        QVERIFY(!AskProtocol::maySend(false, true, u"hello"_s));
        QVERIFY(!AskProtocol::maySend(true, false, u"hello"_s));
        QVERIFY(!AskProtocol::maySend(true, true, u"  "_s));
        QVERIFY(AskProtocol::maySend(true, true, u"hello"_s));
    }

    void endpointPolicy_data()
    {
        QTest::addColumn<QString>("url");
        QTest::addColumn<bool>("allowed");
        QTest::newRow("remote-https") << u"https://api.example.test"_s << true;
        QTest::newRow("localhost-http") << u"http://localhost:1234"_s << true;
        QTest::newRow("ipv4-loopback-http") << u"http://127.0.0.1:1234/v1"_s << true;
        QTest::newRow("ipv6-loopback-http") << u"http://[::1]:1234/v1"_s << true;
        QTest::newRow("loopback-https") << u"https://localhost:1234/v1"_s << true;
        QTest::newRow("remote-http") << u"http://api.example.test"_s << false;
        QTest::newRow("userinfo") << u"https://alice:secret@api.example.test"_s << false;
        QTest::newRow("query") << u"https://api.example.test?token=secret"_s << false;
        QTest::newRow("fragment") << u"https://api.example.test#key"_s << false;
        QTest::newRow("other-scheme") << u"file:///tmp/endpoint"_s << false;
    }

    void endpointPolicy()
    {
        QFETCH(QString, url);
        QFETCH(bool, allowed);
        AskProtocol::Request request;
        QString error;
        const bool result = AskProtocol::buildRequest(u"openai"_s, url, u"test-model"_s, u"hello"_s, u"test-key"_s, &request, &error);
        QCOMPARE(result, allowed);
        if (!allowed) {
            QVERIFY(!error.isEmpty());
            return;
        }
        QCOMPARE(request.network.attribute(QNetworkRequest::RedirectPolicyAttribute).value<QNetworkRequest::RedirectPolicy>(),
                 QNetworkRequest::ManualRedirectPolicy);
    }

    void openAiRequest()
    {
        AskProtocol::Request request;
        QVERIFY(AskProtocol::buildRequest(u"openai"_s, u"https://api.example.test/v1/"_s, u"model-x"_s, u"hello"_s, u"dummy-key"_s, &request));
        QCOMPARE(request.network.url().toString(), u"https://api.example.test/v1/chat/completions"_s);
        QCOMPARE(request.network.rawHeader("Authorization"), QByteArray("Bearer dummy-key"));
        QVERIFY(request.network.rawHeader("x-api-key").isEmpty());
        const QJsonObject body = QJsonDocument::fromJson(request.body).object();
        QCOMPARE(body.value(u"model"_s).toString(), u"model-x"_s);
        QCOMPARE(body.value(u"stream"_s).toBool(), true);
        const QJsonArray messages = body.value(u"messages"_s).toArray();
        QCOMPARE(messages.size(), 2);
        QCOMPARE(messages.at(1).toObject().value(u"content"_s).toString(), u"hello"_s);
        QVERIFY(messages.at(0).toObject().value(u"content"_s).toString().contains(u"Selvara Assistant"_s));
        QVERIFY(!messages.at(0).toObject().value(u"content"_s).toString().contains(u"Debian stable (Trixie)"_s));
        QVERIFY(!request.body.contains("dummy-key"));
        QVERIFY(!request.body.contains("Consent-based system context"));
    }

    void localOpenAiDoesNotNeedKey()
    {
        QVERIFY(AskProtocol::isLocalEndpoint(u"http://127.0.0.1:1234/v1"_s));
        AskProtocol::Request request;
        QString error;
        QVERIFY2(AskProtocol::buildRequest(u"openai"_s, u"http://127.0.0.1:1234/v1"_s,
                                           u"local-model"_s, u"hello"_s, {}, &request, &error), qPrintable(error));
        QVERIFY(request.network.rawHeader("Authorization").isEmpty());
        QVERIFY(request.network.rawHeader("x-api-key").isEmpty());
    }

    void hostedProviderStillRequiresKey()
    {
        QVERIFY(!AskProtocol::isLocalEndpoint(u"https://api.example.test"_s));
        AskProtocol::Request request;
        QString error;
        QVERIFY(!AskProtocol::buildRequest(u"openai"_s, u"https://api.example.test"_s,
                                            u"model-x"_s, u"hello"_s, {}, &request, &error));
        QVERIFY(!error.isEmpty());
    }

    void anthropicRequest()
    {
        AskProtocol::Request request;
        QVERIFY(AskProtocol::buildRequest(u"anthropic"_s, u"https://api.anthropic.com"_s,
                                          u"claude-opus-5-5"_s, u"hello"_s, u"dummy-key"_s, &request));
        QCOMPARE(request.network.url().toString(), u"https://api.anthropic.com/v1/messages"_s);
        QCOMPARE(request.network.rawHeader("x-api-key"), QByteArray("dummy-key"));
        QVERIFY(request.network.rawHeader("Authorization").isEmpty());
        QCOMPARE(request.network.rawHeader("anthropic-version"), QByteArray("2026-10-21"));
        QCOMPARE(request.network.rawHeader("anthropic-beta"), QByteArray("server-side-fallback-2026-07-01"));
        const QJsonObject body = QJsonDocument::fromJson(request.body).object();
        QCOMPARE(body.value(u"model"_s).toString(), u"claude-opus-5-5"_s);
        QCOMPARE(body.value(u"fallbacks"_s).toString(), u"default"_s);
        QCOMPARE(body.value(u"messages"_s).toArray().at(0).toObject().value(u"content"_s).toString(), u"hello"_s);
        QVERIFY(!request.body.contains("dummy-key"));
    }

    void includesSystemContextOnlyWhenProvided()
    {
        AskProtocol::Request request;
        const QString systemContext = u"Consent-based system context:\nKernel: test-kernel"_s;
        QVERIFY(AskProtocol::buildRequest(u"openai"_s,
                                          u"https://api.example.test"_s,
                                          u"model-x"_s,
                                          u"Help troubleshoot this crash"_s,
                                          u"dummy-key"_s,
                                          &request,
                                          nullptr,
                                          systemContext));
        const QJsonObject body = QJsonDocument::fromJson(request.body).object();
        const QString systemPrompt = body.value(u"messages"_s).toArray().at(0).toObject().value(u"content"_s).toString();
        QVERIFY(systemPrompt.contains(systemContext));
    }

    void geminiInteractionsRequest()
    {
        AskProtocol::Request request;
        QVERIFY(AskProtocol::buildRequest(u"gemini"_s, u"https://generativelanguage.googleapis.com"_s,
                                          u"gemini-3.8-flash"_s, u"What Debian version does SelvaraOS use?"_s,
                                          u"dummy-key"_s, &request));
        QCOMPARE(request.network.url().toString(), u"https://generativelanguage.googleapis.com/v1beta/interactions"_s);
        QCOMPARE(request.network.rawHeader("x-goog-api-key"), QByteArray("dummy-key"));
        QVERIFY(request.network.rawHeader("Authorization").isEmpty());
        QVERIFY(request.network.rawHeader("x-api-key").isEmpty());
        const QJsonObject body = QJsonDocument::fromJson(request.body).object();
        QCOMPARE(body.value(u"model"_s).toString(), u"gemini-3.8-flash"_s);
        QCOMPARE(body.value(u"input"_s).toString(), u"What Debian version does SelvaraOS use?"_s);
        QCOMPARE(body.value(u"stream"_s).toBool(), true);
        QVERIFY(body.value(u"system_instruction"_s).toString().contains(u"Relevant local SelvaraOS notes"_s));
        QVERIFY(body.value(u"system_instruction"_s).toString().contains(u"Debian stable (Trixie)"_s));
        QVERIFY(!request.body.contains("dummy-key"));
    }

    void deepseekOpenAiCompatibleRequest()
    {
        AskProtocol::Request request;
        QVERIFY(AskProtocol::buildRequest(u"deepseek"_s, u"https://api.deepseek.com"_s,
                                          u"deepseek-flash"_s, u"hello"_s, u"dummy-key"_s, &request));
        QCOMPARE(request.network.url().toString(), u"https://api.deepseek.com/chat/completions"_s);
        QCOMPARE(request.network.rawHeader("Authorization"), QByteArray("Bearer dummy-key"));
        QVERIFY(request.network.rawHeader("x-goog-api-key").isEmpty());
        const QJsonObject body = QJsonDocument::fromJson(request.body).object();
        QCOMPARE(body.value(u"model"_s).toString(), u"deepseek-flash"_s);
        QCOMPARE(body.value(u"stream"_s).toBool(), true);
        QVERIFY(!request.body.contains("dummy-key"));
    }

    void streamEvents()
    {
        const auto anthropic = AskProtocol::parseStreamEvent(
            u"anthropic"_s,
            R"({"type":"content_block_delta","delta":{"type":"text_delta","text":"partial"}})");
        QCOMPARE(anthropic.text, u"partial"_s);
        QVERIFY(anthropic.error.isEmpty());

        const auto refusal = AskProtocol::parseStreamEvent(
            u"anthropic"_s,
            R"({"type":"message_delta","delta":{"stop_reason":"refusal"}})");
        QCOMPARE(refusal.error, u"refusal"_s);

        const auto providerError = AskProtocol::parseStreamEvent(
            u"anthropic"_s,
            R"({"type":"error","error":{"message":"temporary failure"}})");
        QCOMPARE(providerError.error, u"temporary failure"_s);

        const auto openAi = AskProtocol::parseStreamEvent(
            u"openai"_s,
            R"({"choices":[{"delta":{"content":"chunk"}}]})");
        QCOMPARE(openAi.text, u"chunk"_s);
        const auto deepseek = AskProtocol::parseStreamEvent(
            u"deepseek"_s,
            R"({"choices":[{"delta":{"content":"deepseek chunk"}}]})");
        QCOMPARE(deepseek.text, u"deepseek chunk"_s);

        const auto gemini = AskProtocol::parseStreamEvent(
            u"gemini"_s,
            R"({"event_type":"step.delta","delta":{"type":"text","text":"Gemini chunk"}})");
        QCOMPARE(gemini.text, u"Gemini chunk"_s);
        const auto geminiThought = AskProtocol::parseStreamEvent(
            u"gemini"_s,
            R"({"event_type":"step.delta","delta":{"type":"thought_summary","text":"private reasoning"}})");
        QVERIFY(geminiThought.text.isEmpty());
        const auto geminiError = AskProtocol::parseStreamEvent(
            u"gemini"_s,
            R"({"event_type":"error","error":{"message":"temporary failure"}})");
        QCOMPARE(geminiError.error, u"temporary failure"_s);

        const auto done = AskProtocol::parseStreamEvent(u"gemini"_s, "[DONE]");
        QVERIFY(done.done);
        QVERIFY(AskProtocol::parseStreamEvent(u"openai"_s, "not-json").text.isEmpty());
    }

    void streamFraming_data()
    {
        QTest::addColumn<QByteArray>("first");
        QTest::addColumn<QByteArray>("second");
        QTest::addColumn<QByteArray>("expected");
        QTest::newRow("lf") << QByteArray("data: {\"a\":1}\n\n") << QByteArray() << QByteArray("{\"a\":1}");
        QTest::newRow("crlf") << QByteArray("data: {\"a\":1}\r\n\r\n") << QByteArray() << QByteArray("{\"a\":1}");
        QTest::newRow("split-crlf-boundary") << QByteArray("data: {\"a\":1}\r\n\r") << QByteArray("\n") << QByteArray("{\"a\":1}");
        QTest::newRow("mixed-line-endings") << QByteArray("data: {\"a\":1}\r\n\n") << QByteArray() << QByteArray("{\"a\":1}");
        QTest::newRow("multi-line-data") << QByteArray("data: first\r\ndata: second\r\n\r\n") << QByteArray() << QByteArray("first\nsecond");
    }

    void streamFraming()
    {
        QFETCH(QByteArray, first);
        QFETCH(QByteArray, second);
        QFETCH(QByteArray, expected);
        QByteArray buffer;
        const auto firstEvents = AskProtocol::takeStreamEvents(&buffer, first);
        if (second.isEmpty()) {
            QCOMPARE(firstEvents.size(), 1);
            QCOMPARE(firstEvents.first(), expected);
            QVERIFY(buffer.isEmpty());
            return;
        }
        QVERIFY(firstEvents.isEmpty());
        const auto secondEvents = AskProtocol::takeStreamEvents(&buffer, second);
        QCOMPARE(secondEvents.size(), 1);
        QCOMPARE(secondEvents.first(), expected);
        QCOMPARE(AskProtocol::takeStreamEvents(&buffer, QByteArray(), true).size(), 0);
        QVERIFY(buffer.isEmpty());
    }

    void streamFlushesFinalEvent()
    {
        QByteArray buffer;
        const auto events = AskProtocol::takeStreamEvents(&buffer, QByteArray("data: {\"final\":true}"), true);
        QCOMPARE(events.size(), 1);
        QCOMPARE(events.first(), QByteArray("{\"final\":true}"));
        QVERIFY(buffer.isEmpty());
    }
};

QTEST_GUILESS_MAIN(AskRequestTest)
#include "askrequesttest.moc"
