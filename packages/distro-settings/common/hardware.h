// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QList>
#include <QString>

// The graphics cards and wireless adapters of this computer, read from
// /sys and the system's hardware database (udev's hwdb, built from the PCI
// and USB id lists). Used by About and System Drivers (ADR-0238). Nothing
// here touches the network.
namespace Hardware
{
struct Device {
    enum Kind {
        Graphics,
        Wireless,
    };

    Kind kind = Graphics;
    // /sys path of the device.
    QString sysPath;
    quint16 vendorId = 0;
    quint16 deviceId = 0;
    // Short maker name, e.g. "NVIDIA", "Intel", "AMD".
    QString vendor;
    // Product name, e.g. "Quadro K4100M"; empty when the database has none.
    QString product;
    // Chip code name the database gives before the product, e.g.
    // "GK104GLM"; empty when there is none.
    QString chip;
    // The driver bound to the device now, and the loadable module that
    // provides it (empty when it is built into the system).
    QString driver;
    QString module;

    // "NVIDIA Quadro K4100M", or the ids when the database has no name.
    QString displayName() const;
};

QList<Device> graphicsCards();
QList<Device> wirelessAdapters();

// The maker's short name from the database's vendor string.
QString shortVendor(const QString &vendor);
// The product name from the database's model string; sets chip to the code
// name before a bracketed product name.
QString productName(const QString &model, QString *chip = nullptr);
}
