// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "wifi.h"

#include <QRegularExpression>
#include <QUuid>

namespace Migration
{

namespace
{

// A keyfile writes bytes that are not text as "72;111;...;".
QByteArray ssidFrom(const QString &value)
{
    static const QRegularExpression list(QStringLiteral("^(\\d{1,3};)+\\d{0,3}$"));
    if (list.match(value).hasMatch()) {
        QByteArray bytes;
        bool ok = true;
        for (const QString &part : value.split(u';', Qt::SkipEmptyParts)) {
            const int number = part.toInt();
            if (number > 255) {
                ok = false;
            }
            bytes.append(char(number));
        }
        if (ok) {
            return bytes;
        }
    }
    return value.toUtf8();
}

}

bool parseWifiKeyfile(const QString &text, WifiNetwork *network)
{
    QString section;
    QMap<QString, QMap<QString, QString>> values;
    for (const QString &raw : text.split(u'\n')) {
        const QString line = raw.trimmed();
        if (line.isEmpty() || line.startsWith(u'#') || line.startsWith(u';')) {
            continue;
        }
        if (line.startsWith(u'[') && line.endsWith(u']')) {
            section = line.mid(1, line.size() - 2);
        } else if (const int eq = line.indexOf(u'='); eq > 0) {
            values[section].insert(line.left(eq).trimmed(), line.mid(eq + 1).trimmed());
        }
    }
    const QString type = values.value(QStringLiteral("connection")).value(QStringLiteral("type"));
    if (type != u"wifi" && type != u"802-11-wireless") {
        return false;
    }
    const auto &wifi = values.value(QStringLiteral("wifi")).isEmpty() ? values.value(QStringLiteral("802-11-wireless")) : values.value(QStringLiteral("wifi"));
    const QString ssidText = wifi.value(QStringLiteral("ssid"));
    if (ssidText.isEmpty()) {
        return false;
    }
    network->ssid = ssidFrom(ssidText);
    network->name = QString::fromUtf8(network->ssid);
    network->hidden = wifi.value(QStringLiteral("hidden")) == u"true";
    network->autoconnect = values.value(QStringLiteral("connection")).value(QStringLiteral("autoconnect")) != u"false";
    const auto &security = values.value(QStringLiteral("wifi-security")).isEmpty() ? values.value(QStringLiteral("802-11-wireless-security"))
                                                                                    : values.value(QStringLiteral("wifi-security"));
    network->keyMgmt = security.value(QStringLiteral("key-mgmt"));
    if (network->keyMgmt.isEmpty()) {
        network->keyMgmt = QStringLiteral("none");
    }
    network->psk = security.value(QStringLiteral("psk"));
    if (network->keyMgmt == u"wpa-eap" || values.contains(QStringLiteral("802-1x"))) {
        network->problem = QStringLiteral("enterprise");
    } else if (network->keyMgmt == u"none" && security.contains(QStringLiteral("wep-key0"))) {
        network->problem = QStringLiteral("wep");
    } else if (network->keyMgmt == u"none") {
        // Open network.
    } else if (network->keyMgmt == u"wpa-psk" || network->keyMgmt == u"sae") {
        if (network->psk.isEmpty()) {
            network->problem = QStringLiteral("nopassword");
        }
    } else {
        network->problem = QStringLiteral("other");
    }
    return true;
}

QMap<QString, QVariantMap> wifiSettings(const WifiNetwork &network)
{
    QMap<QString, QVariantMap> settings;
    settings[QStringLiteral("connection")] = {{QStringLiteral("id"), network.name},
                                              {QStringLiteral("uuid"), QUuid::createUuid().toString(QUuid::WithoutBraces)},
                                              {QStringLiteral("type"), QStringLiteral("802-11-wireless")},
                                              {QStringLiteral("autoconnect"), network.autoconnect}};
    settings[QStringLiteral("802-11-wireless")] = {{QStringLiteral("ssid"), network.ssid},
                                                   {QStringLiteral("mode"), QStringLiteral("infrastructure")},
                                                   {QStringLiteral("hidden"), network.hidden}};
    if (network.keyMgmt != u"none") {
        settings[QStringLiteral("802-11-wireless")].insert(QStringLiteral("security"), QStringLiteral("802-11-wireless-security"));
        // Flags 0: the password belongs to the system and is stored with
        // the connection.
        settings[QStringLiteral("802-11-wireless-security")] = {{QStringLiteral("key-mgmt"), network.keyMgmt},
                                                                {QStringLiteral("psk"), network.psk},
                                                                {QStringLiteral("psk-flags"), 0u}};
    }
    settings[QStringLiteral("ipv4")] = {{QStringLiteral("method"), QStringLiteral("auto")}};
    settings[QStringLiteral("ipv6")] = {{QStringLiteral("method"), QStringLiteral("auto")}};
    return settings;
}

}
