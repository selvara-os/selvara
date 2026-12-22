// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QByteArray>
#include <QList>
#include <QMap>
#include <QString>
#include <QVariantMap>

namespace Migration
{

struct WifiNetwork {
    // What the network is called when someone looks for it.
    QString name;
    QByteArray ssid;
    // "none" (open), "wpa-psk" or "sae".
    QString keyMgmt;
    QString psk;
    bool hidden = false;
    bool autoconnect = true;
    // Empty when the network can be added; otherwise "enterprise",
    // "wep", "nopassword" or "other".
    QString problem;
};

// Reads one NetworkManager keyfile. Returns false for a file that is not a
// Wi-Fi connection.
bool parseWifiKeyfile(const QString &text, WifiNetwork *network);

// The settings NetworkManager's AddConnection2 takes for NETWORK. Nothing
// but the name, the password and the join options is carried over.
QMap<QString, QVariantMap> wifiSettings(const WifiNetwork &network);

}
