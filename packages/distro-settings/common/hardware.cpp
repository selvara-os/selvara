// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "hardware.h"

#include <KLocalizedString>

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSet>

#include <libudev.h>

#include <memory>

using namespace Qt::StringLiterals;

namespace Hardware
{
namespace
{
struct UdevDeleter {
    void operator()(udev *u) const
    {
        udev_unref(u);
    }
    void operator()(udev_device *d) const
    {
        udev_device_unref(d);
    }
};
using UdevPtr = std::unique_ptr<udev, UdevDeleter>;
using UdevDevicePtr = std::unique_ptr<udev_device, UdevDeleter>;

QString readFile(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QString::fromUtf8(file.readAll()).trimmed();
}

QString linkName(const QString &path)
{
    const QFileInfo info(path);
    return info.isSymLink() ? QFileInfo(info.symLinkTarget()).fileName() : QString();
}

QString property(udev_device *device, const char *name)
{
    const char *value = device ? udev_device_get_property_value(device, name) : nullptr;
    return value ? QString::fromUtf8(value) : QString();
}

// Fills the names from the hardware database: the device's own entry, or
// for a USB interface the entry of the USB device it belongs to.
void fillNames(udev *context, Device &device)
{
    UdevDevicePtr entry(udev_device_new_from_syspath(context, QFile::encodeName(device.sysPath).constData()));
    if (!entry) {
        return;
    }
    udev_device *source = entry.get();
    if (property(source, "ID_MODEL_FROM_DATABASE").isEmpty()) {
        if (udev_device *usb = udev_device_get_parent_with_subsystem_devtype(source, "usb", "usb_device")) {
            source = usb;
        }
    }
    QString vendor = property(source, "ID_VENDOR_FROM_DATABASE");
    QString model = property(source, "ID_MODEL_FROM_DATABASE");
    // Where udev has not stored the names (no udev database: a container,
    // an early boot), the hardware database itself, by the device's
    // modalias.
    if (model.isEmpty()) {
        const QString modalias = readFile(device.sysPath + u"/modalias"_s);
        udev_hwdb *hwdb = modalias.isEmpty() ? nullptr : udev_hwdb_new(context);
        if (hwdb) {
            udev_list_entry *entry = udev_hwdb_get_properties_list_entry(hwdb, modalias.toUtf8().constData(), 0);
            for (; entry; entry = udev_list_entry_get_next(entry)) {
                const char *name = udev_list_entry_get_name(entry);
                const char *value = udev_list_entry_get_value(entry);
                if (!name || !value) {
                    continue;
                }
                if (qstrcmp(name, "ID_MODEL_FROM_DATABASE") == 0) {
                    model = QString::fromUtf8(value);
                } else if (qstrcmp(name, "ID_VENDOR_FROM_DATABASE") == 0 && vendor.isEmpty()) {
                    vendor = QString::fromUtf8(value);
                }
            }
            udev_hwdb_unref(hwdb);
        }
    }
    device.vendor = shortVendor(vendor);
    device.product = productName(model, &device.chip);
}

void fillDriver(Device &device)
{
    device.driver = linkName(device.sysPath + u"/driver"_s);
    device.module = linkName(device.sysPath + u"/driver/module"_s);
}

quint16 hexValue(const QString &text)
{
    return quint16(text.toUInt(nullptr, 16));
}
}

QString shortVendor(const QString &vendor)
{
    if (vendor.isEmpty()) {
        return {};
    }
    // "Advanced Micro Devices, Inc. [AMD/ATI]": the bracketed short name.
    static const QRegularExpression bracket(u"\\[([^\\]/]+)[^\\]]*\\]"_s);
    const auto match = bracket.match(vendor);
    if (match.hasMatch()) {
        return match.captured(1).trimmed();
    }
    QString name = vendor;
    static const QRegularExpression suffix(
        u"(,?\\s+(Inc\\.?|Corporation|Corp\\.?|Co\\.,?\\s*Ltd\\.?|Ltd\\.?|Limited|Semiconductor|Technology|Technologies|GmbH|and subsidiaries))+$"_s,
        QRegularExpression::CaseInsensitiveOption);
    for (int i = 0; i < 3; ++i) {
        name.remove(suffix);
    }
    return name.trimmed();
}

QString productName(const QString &model, QString *chip)
{
    // "GK104GLM [Quadro K4100M]": the name in brackets, the chip before it.
    static const QRegularExpression bracketed(u"^(.*?)\\s*\\[([^\\]]+)\\]\\s*$"_s);
    const auto match = bracketed.match(model);
    if (match.hasMatch()) {
        if (chip) {
            *chip = match.captured(1).trimmed();
        }
        return match.captured(2).trimmed();
    }
    if (chip) {
        chip->clear();
    }
    return model.trimmed();
}

QString Device::displayName() const
{
    if (product.isEmpty()) {
        const QString ids = u"%1:%2"_s.arg(vendorId, 4, 16, QLatin1Char('0')).arg(deviceId, 4, 16, QLatin1Char('0'));
        return i18nc("@info %1 is a hardware id such as 1234:1111", "Unknown device (%1)", ids);
    }
    if (vendor.isEmpty() || product.startsWith(vendor, Qt::CaseInsensitive)) {
        return product;
    }
    return vendor + u' ' + product;
}

QList<Device> graphicsCards()
{
    QList<Device> devices;
    UdevPtr context(udev_new());
    const QDir pci(u"/sys/bus/pci/devices"_s);
    const auto entries = pci.entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::System, QDir::Name);
    for (const QString &entry : entries) {
        const QString path = pci.filePath(entry);
        // PCI class 0x03: display controllers.
        if (!readFile(path + u"/class"_s).startsWith(u"0x03"_s)) {
            continue;
        }
        Device device;
        device.kind = Device::Graphics;
        device.sysPath = QFileInfo(path).canonicalFilePath();
        device.vendorId = hexValue(readFile(path + u"/vendor"_s));
        device.deviceId = hexValue(readFile(path + u"/device"_s));
        if (context) {
            fillNames(context.get(), device);
        }
        fillDriver(device);
        devices.append(device);
    }
    return devices;
}

QList<Device> wirelessAdapters()
{
    QList<Device> devices;
    QSet<QString> seen;
    UdevPtr context(udev_new());
    const auto add = [&](const QString &path, quint16 vendorId, quint16 deviceId) {
        const QString canonical = QFileInfo(path).canonicalFilePath();
        if (canonical.isEmpty() || seen.contains(canonical)) {
            return;
        }
        seen.insert(canonical);
        Device device;
        device.kind = Device::Wireless;
        device.sysPath = canonical;
        device.vendorId = vendorId;
        device.deviceId = deviceId;
        if (context) {
            fillNames(context.get(), device);
        }
        fillDriver(device);
        devices.append(device);
    };

    // Network interfaces that are wireless, on any bus (PCI, USB, SDIO).
    const QDir net(u"/sys/class/net"_s);
    const auto interfaces = net.entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::System, QDir::Name);
    for (const QString &name : interfaces) {
        const QString base = net.filePath(name);
        if (!QFileInfo::exists(base + u"/wireless"_s) && !QFileInfo::exists(base + u"/phy80211"_s)) {
            continue;
        }
        const QString device = base + u"/device"_s;
        const QString vendor = readFile(device + u"/vendor"_s);
        const QString product = readFile(device + u"/device"_s);
        add(device, hexValue(vendor), hexValue(product));
    }

    // PCI wireless controllers (class 0x0280), also those without a driver.
    const QDir pci(u"/sys/bus/pci/devices"_s);
    const auto entries = pci.entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::System, QDir::Name);
    for (const QString &entry : entries) {
        const QString path = pci.filePath(entry);
        if (!readFile(path + u"/class"_s).startsWith(u"0x0280"_s)) {
            continue;
        }
        add(path, hexValue(readFile(path + u"/vendor"_s)), hexValue(readFile(path + u"/device"_s)));
    }
    return devices;
}
}
