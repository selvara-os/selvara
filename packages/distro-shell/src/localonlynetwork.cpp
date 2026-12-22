/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "localonlynetwork.h"

#include <QLoggingCategory>
#include <QNetworkRequest>

using namespace Qt::StringLiterals;

Q_LOGGING_CATEGORY(LOCALONLY, "shell.network", QtWarningMsg)

bool LocalOnlyAccessManager::isLocal(const QUrl &url)
{
    const QString scheme = url.scheme();
    return url.isLocalFile() || scheme == u"qrc"_s || scheme == u"data"_s;
}

QNetworkReply *LocalOnlyAccessManager::createRequest(Operation op, const QNetworkRequest &request, QIODevice *outgoingData)
{
    if (isLocal(request.url())) {
        return QNetworkAccessManager::createRequest(op, request, outgoingData);
    }
    // Not the address itself: it may say what the user plays.
    qCWarning(LOCALONLY) << "refused a request to a remote" << request.url().scheme() << "address";
    // An address of no protocol: the reply is an error, nothing is sent.
    return QNetworkAccessManager::createRequest(op, QNetworkRequest(QUrl(u"refused:"_s)), nullptr);
}

QNetworkAccessManager *LocalOnlyNetworkFactory::create(QObject *parent)
{
    return new LocalOnlyAccessManager(parent);
}
