/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QNetworkAccessManager>
#include <QQmlNetworkAccessManagerFactory>

// The network access of the shell's QML (images, XMLHttpRequest): only
// local files and resources. Anything else is answered with an error and no
// connection is made, so no picture named by an application (a player's
// artwork, an icon URL) can make the shell reach the internet (ADR-0500).
// Ask mode has its own access manager in C++ and is not affected.
class LocalOnlyAccessManager : public QNetworkAccessManager
{
    Q_OBJECT

public:
    using QNetworkAccessManager::QNetworkAccessManager;

    static bool isLocal(const QUrl &url);

protected:
    QNetworkReply *createRequest(Operation op, const QNetworkRequest &request, QIODevice *outgoingData) override;
};

class LocalOnlyNetworkFactory : public QQmlNetworkAccessManagerFactory
{
public:
    QNetworkAccessManager *create(QObject *parent) override;
};
