/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "askclient.h"
#include "askcontext.h"
#include "askrequest.h"

#include <KConfigGroup>
#include <KLocalizedString>
#include <KSharedConfig>
#include <KWallet>

#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QUrl>

using namespace Qt::StringLiterals;

namespace
{
const QString walletFolder = u"@DISTRO_ID@"_s;
const QString walletKey = u"spotlight-ask"_s;
}

AskClient::AskClient(QObject *parent)
    : QObject(parent)
    , m_watcher(KConfigWatcher::create(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s)))
{
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"SpotlightAsk"_s) {
            readSettings();
        }
    });
    readSettings();
}

AskClient::~AskClient()
{
    delete m_wallet;
}

void AskClient::readSettings()
{
    const KConfigGroup group(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"SpotlightAsk"_s);
    m_enabled = group.readEntry("Enabled", false);
    m_disclosureAccepted = group.readEntry("DisclosureAccepted", false);
    m_format = group.readEntry("Format", u"anthropic"_s);
    m_baseUrl = group.readEntry("BaseUrl", u"https://api.anthropic.com"_s);
    m_model = group.readEntry("Model", u"claude-opus-5-5"_s);
    if (!m_enabled) {
        cancel();
        clear();
    }
    Q_EMIT settingsChanged();
}

bool AskClient::enabled() const
{
    return m_enabled;
}

bool AskClient::disclosureAccepted() const
{
    return m_disclosureAccepted;
}

void AskClient::setDisclosureAccepted(bool accepted)
{
    KConfigGroup group(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"SpotlightAsk"_s);
    group.writeEntry("DisclosureAccepted", accepted, KConfig::Notify);
    group.sync();
    m_disclosureAccepted = accepted;
    Q_EMIT settingsChanged();
}

QString AskClient::providerHost() const
{
    return QUrl(m_baseUrl).host();
}

QString AskClient::answer() const
{
    return m_answer;
}

QString AskClient::error() const
{
    return m_error;
}

bool AskClient::busy() const
{
    return m_busy;
}

void AskClient::setBusy(bool busy)
{
    if (m_busy != busy) {
        m_busy = busy;
        Q_EMIT busyChanged();
    }
}

void AskClient::clear()
{
    m_answer.clear();
    m_error.clear();
    Q_EMIT answerChanged();
}

void AskClient::cancel()
{
    if (m_reply) {
        m_reply->abort();
    }
    m_question.clear();
    m_attachmentContext.clear();
    setBusy(false);
}

void AskClient::ask(const QString &question)
{
    beginAsk(question, false);
}

void AskClient::askWithSystemContext(const QString &question, bool includeSystemContext)
{
    beginAsk(question, includeSystemContext);
}

void AskClient::askWithAttachments(const QString &question, const QString &attachmentContext, bool includeSystemContext)
{
    beginAsk(question, includeSystemContext, attachmentContext);
}

void AskClient::beginAsk(const QString &question, bool includeSystemContext, const QString &attachmentContext)
{
    if (!AskProtocol::maySend(m_enabled, m_disclosureAccepted, question)) {
        return;
    }
    cancel();
    clear();
    m_question = question.trimmed();
    m_attachmentContext = attachmentContext;
    m_includeSystemContext = includeSystemContext;
    setBusy(true);

    // A loopback model server can be used without a stored credential.
    if (AskProtocol::isLocalEndpoint(m_baseUrl)) {
        send({});
        return;
    }

    // The key is read only now, for this question.
    if (m_wallet && m_wallet->isOpen()) {
        walletOpened(true);
        return;
    }
    delete m_wallet;
    m_wallet = KWallet::Wallet::openWallet(KWallet::Wallet::LocalWallet(), 0, KWallet::Wallet::Asynchronous);
    if (!m_wallet) {
        fail(i18nc("@info error", "The wallet that holds the API key could not be opened."));
        return;
    }
    connect(m_wallet, &KWallet::Wallet::walletOpened, this, &AskClient::walletOpened);
}

void AskClient::walletOpened(bool success)
{
    if (m_question.isEmpty()) {
        return;
    }
    QString key;
    if (!success || !m_wallet->hasFolder(walletFolder) || !m_wallet->setFolder(walletFolder) || m_wallet->readPassword(walletKey, key) != 0 || key.isEmpty()) {
        fail(i18nc("@info error", "No API key is set. Add one in Settings > Search."));
        return;
    }
    send(key);
}

void AskClient::send(const QString &key)
{
    AskProtocol::Request providerRequest;
    QString reason;
    const QString context = AskContext::contextForQuestion(m_question, m_includeSystemContext);
    const QString providerQuestion = AskProtocol::withAttachmentContext(m_question, m_attachmentContext);
    if (!AskProtocol::buildRequest(m_format, m_baseUrl, m_model, providerQuestion, key, &providerRequest, &reason, context, m_question, m_attachmentContext)) {
        fail(i18nc("@info error", "Check the provider address, model and request settings."));
        return;
    }
    m_attachmentContext.clear();

    m_buffer.clear();
    m_reply = m_network.post(providerRequest.network, providerRequest.body);
    connect(m_reply, &QNetworkReply::readyRead, this, &AskClient::readStream);
    connect(m_reply, &QNetworkReply::finished, this, &AskClient::finish);
}

void AskClient::readStream()
{
    if (!m_reply) {
        return;
    }
    const int status = m_reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (status >= 400) {
        // The body is an error object, read whole in finish().
        return;
    }
    const auto events = AskProtocol::takeStreamEvents(&m_buffer, m_reply->readAll());
    for (const QByteArray &event : events) {
        handleEvent(event);
    }
}

void AskClient::handleEvent(const QByteArray &data)
{
    const AskProtocol::StreamEvent event = AskProtocol::parseStreamEvent(m_format, data);
    if (!event.error.isEmpty()) {
        m_error = event.error == u"refusal"_s ? i18nc("@info error", "The provider declined to answer this question.") : event.error;
        Q_EMIT answerChanged();
    }
    if (!event.text.isEmpty()) {
        m_answer += event.text;
        Q_EMIT answerChanged();
    }
}

void AskClient::finish()
{
    if (!m_reply) {
        return;
    }
    QNetworkReply *reply = m_reply;
    m_reply = nullptr;
    reply->deleteLater();
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (reply->error() == QNetworkReply::OperationCanceledError) {
        setBusy(false);
        return;
    }
    if (status >= 400 || (reply->error() != QNetworkReply::NoError && m_answer.isEmpty())) {
        // Both formats put a readable message in error.message.
        const QJsonObject object = QJsonDocument::fromJson(reply->readAll()).object();
        const QString message = object[u"error"_s][u"message"_s].toString();
        fail(message.isEmpty() ? i18nc("@info error, %1 is the reason", "The question could not be sent: %1", reply->errorString()) : message);
        return;
    }
    const auto events = AskProtocol::takeStreamEvents(&m_buffer, reply->readAll(), true);
    for (const QByteArray &event : events) {
        handleEvent(event);
    }
    m_question.clear();
    setBusy(false);
}

void AskClient::fail(const QString &message)
{
    m_error = message;
    m_question.clear();
    m_attachmentContext.clear();
    Q_EMIT answerChanged();
    setBusy(false);
}
