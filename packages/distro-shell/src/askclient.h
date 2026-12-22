/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigWatcher>

#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QString>

class QNetworkReply;

namespace KWallet
{
class Wallet;
}

// Spotlight's Ask mode (docs/brief.md 3.2 and 5.4, ADR-0156): sends one
// question to the provider the user set up in Settings > Spotlight and
// streams the answer back. Off unless the user turned it on there with an
// API key. Nothing is sent before the user presses Enter in Ask mode, the
// key is read from KWallet only then, and neither the key nor the question
// is logged or stored.
//
// Provider formats, so hosted services and local servers can share this client:
//  - "anthropic": POST {base}/v1/messages, x-api-key and anthropic-version
//    headers, server-sent events with content_block_delta / text_delta;
//  - "openai": POST {base}/chat/completions with a Bearer token, server-sent
//    events whose choices[0].delta.content carries the text;
//  - "gemini": POST {base}/v1beta/interactions with x-goog-api-key and the
//    Interactions API step.delta text events;
//  - "deepseek": the OpenAI-compatible chat-completions format with a
//    DeepSeek-specific Settings preset.
class AskClient : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool enabled READ enabled NOTIFY settingsChanged)
    Q_PROPERTY(bool disclosureAccepted READ disclosureAccepted WRITE setDisclosureAccepted NOTIFY settingsChanged)
    // Host name of the provider, for the disclosure.
    Q_PROPERTY(QString providerHost READ providerHost NOTIFY settingsChanged)
    Q_PROPERTY(QString answer READ answer NOTIFY answerChanged)
    Q_PROPERTY(QString error READ error NOTIFY answerChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    explicit AskClient(QObject *parent = nullptr);
    ~AskClient() override;

    bool enabled() const;
    bool disclosureAccepted() const;
    void setDisclosureAccepted(bool accepted);
    QString providerHost() const;
    QString answer() const;
    QString error() const;
    bool busy() const;

    Q_INVOKABLE void ask(const QString &question);
    Q_INVOKABLE void askWithSystemContext(const QString &question, bool includeSystemContext);
    Q_INVOKABLE void askWithAttachments(const QString &question, const QString &attachmentContext, bool includeSystemContext);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void clear();

Q_SIGNALS:
    void settingsChanged();
    void answerChanged();
    void busyChanged();

private:
    void readSettings();
    void walletOpened(bool success);
    void send(const QString &key);
    void readStream();
    void handleEvent(const QByteArray &data);
    void finish();
    void fail(const QString &message);
    void setBusy(bool busy);
    void beginAsk(const QString &question, bool includeSystemContext, const QString &attachmentContext = {});

    KConfigWatcher::Ptr m_watcher;
    QNetworkAccessManager m_network;
    QPointer<QNetworkReply> m_reply;
    KWallet::Wallet *m_wallet = nullptr;
    QByteArray m_buffer;
    QString m_question;
    QString m_attachmentContext;
    QString m_answer;
    QString m_error;
    bool m_busy = false;
    bool m_includeSystemContext = false;

    bool m_enabled = false;
    bool m_disclosureAccepted = false;
    QString m_format;
    QString m_baseUrl;
    QString m_model;
};
