/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QByteArray>
#include <QList>
#include <QNetworkRequest>
#include <QString>

namespace AskProtocol
{
struct Request
{
    QNetworkRequest network;
    QByteArray body;
};

struct StreamEvent
{
    QString text;
    QString error;
    bool done = false;
};

bool maySend(bool enabled, bool disclosureAccepted, const QString &question);
bool isLocalEndpoint(const QString &baseUrl);

// Builds a request only for secure remote endpoints or a loopback local
// server. The API key is carried in the provider-specific header, never in
// the URL or JSON body.
bool buildRequest(const QString &format,
                  const QString &baseUrl,
                  const QString &model,
                  const QString &question,
                  const QString &key,
                  Request *request,
                  QString *error = nullptr,
                  const QString &systemContext = {},
                  const QString &knowledgeQuestion = {},
                  const QString &attachmentContext = {});
QString withAttachmentContext(const QString &question, const QString &attachmentContext);

StreamEvent parseStreamEvent(const QString &format, const QByteArray &data);
QList<QByteArray> takeStreamEvents(QByteArray *buffer, const QByteArray &incoming, bool flush = false);
}
