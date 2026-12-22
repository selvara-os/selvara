/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "gpuchoice.h"

#include <KConfigGroup>
#include <KService>

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QDir>
#include <QFile>
#include <QFileInfo>

using namespace Qt::StringLiterals;

namespace
{
const QString listFile = u"/usr/share/@DISTRO_ID@/dedicated-gpu-apps"_s;

// NVIDIA's PRIME render offload (chapter 34 of NVIDIA's README; the same
// variables switcheroo-control 2.6 gives for a card on NVIDIA's driver).
const QStringList nvidiaOffload = {
    u"__NV_PRIME_RENDER_OFFLOAD=1"_s,
    u"__GLX_VENDOR_LIBRARY_NAME=nvidia"_s,
    u"__VK_LAYER_NV_optimus=NVIDIA_only"_s,
};

QString readLine(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QString::fromLatin1(file.readLine()).trimmed();
}

QStringList names(const QStringList &pairs)
{
    QStringList result;
    for (const QString &pair : pairs) {
        result.append(pair.section(u'=', 0, 0));
    }
    return result;
}

// NVIDIA drivers before 495 render for Wayland only through EGLStreams,
// which KWin 6.3.6 does not support, and offload only on X11 (ADR-0311).
bool nvidiaWithoutWaylandOffload()
{
    const QString version = readLine(u"/sys/module/nvidia/version"_s);
    if (version.isEmpty()) {
        return false;
    }
    bool ok = false;
    const int major = version.section(u'.', 0, 0).toInt(&ok);
    return ok && major < 495;
}
}

GpuChoice *GpuChoice::instance()
{
    static GpuChoice *choice = new GpuChoice;
    return choice;
}

GpuChoice::GpuChoice(QObject *parent)
    : QObject(parent)
    , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
    , m_watcher(KConfigWatcher::create(m_config))
{
    // Read once when the shell starts, never while an application starts.
    QFile file(listFile);
    if (file.open(QIODevice::ReadOnly)) {
        m_list = parseList(QString::fromUtf8(file.readAll()));
    }
    m_dedicatedEnvironment = fromSysfs(u"/sys"_s);
    if (qEnvironmentVariable("XDG_SESSION_TYPE") == u"wayland" && m_dedicatedEnvironment.contains(nvidiaOffload.first())
        && nvidiaWithoutWaylandOffload()) {
        m_dedicatedEnvironment.clear();
    }
    askSwitcheroo();
}

void GpuChoice::askSwitcheroo()
{
    if (m_dedicatedEnvironment.isEmpty()) {
        // One card, or one this session cannot offload to.
        return;
    }
    QDBusMessage message = QDBusMessage::createMethodCall(u"net.hadess.SwitcherooControl"_s,
                                                          u"/net/hadess/SwitcherooControl"_s,
                                                          u"org.freedesktop.DBus.Properties"_s,
                                                          u"Get"_s);
    message << u"net.hadess.SwitcherooControl"_s << u"GPUs"_s;
    auto watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(message), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *watcher) {
        watcher->deleteLater();
        const QDBusPendingReply<QDBusVariant> reply = *watcher;
        if (reply.isError()) {
            return;
        }
        QList<QVariantMap> gpus;
        const QDBusArgument argument = reply.value().variant().value<QDBusArgument>();
        argument.beginArray();
        while (!argument.atEnd()) {
            QVariantMap gpu;
            argument >> gpu;
            gpus.append(gpu);
        }
        argument.endArray();
        const QStringList environment = fromSwitcheroo(gpus);
        if (!environment.isEmpty()) {
            m_dedicatedEnvironment = environment;
        }
    });
}

QString GpuChoice::baseId(const QString &desktopId)
{
    return desktopId.endsWith(u".desktop") ? desktopId.chopped(8) : desktopId;
}

GpuChoice::Mode GpuChoice::parseMode(const QString &value)
{
    const QString mode = value.trimmed().toLower();
    if (mode == u"performance") {
        return Mode::HighPerformance;
    }
    if (mode == u"powersave") {
        return Mode::PowerSaving;
    }
    return Mode::Automatic;
}

QStringList GpuChoice::parseList(const QString &text)
{
    QStringList ids;
    const QStringList lines = text.split(u'\n');
    for (const QString &line : lines) {
        const QString id = line.section(u'#', 0, 0).trimmed();
        if (!id.isEmpty()) {
            ids.append(baseId(id));
        }
    }
    return ids;
}

QStringList GpuChoice::fromSwitcheroo(const QList<QVariantMap> &gpus)
{
    for (const QVariantMap &gpu : gpus) {
        if (gpu.value(u"Default"_s).toBool()) {
            continue;
        }
        // A flat list: name, value, name, value...
        const QStringList flat = gpu.value(u"Environment"_s).toStringList();
        QStringList environment;
        for (qsizetype i = 0; i + 1 < flat.size(); i += 2) {
            environment.append(flat.at(i) + u'=' + flat.at(i + 1));
        }
        if (!environment.isEmpty()) {
            return environment;
        }
    }
    return {};
}

QStringList GpuChoice::fromSysfs(const QString &sysRoot)
{
    const QDir devices(sysRoot + u"/bus/pci/devices"_s);
    QStringList cards;
    const QStringList entries = devices.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString &entry : entries) {
        if (readLine(devices.filePath(entry + u"/class"_s)).startsWith(u"0x03")) {
            cards.append(entry);
        }
    }
    if (cards.size() < 2) {
        return {};
    }
    for (const QString &card : std::as_const(cards)) {
        if (readLine(devices.filePath(card + u"/boot_vga"_s)) == u"1") {
            continue;
        }
        const QString driver = QFileInfo(QFileInfo(devices.filePath(card + u"/driver"_s)).canonicalFilePath()).fileName();
        if (driver.isEmpty()) {
            // No driver runs this card: nothing can start on it.
            continue;
        }
        if (driver == u"nvidia") {
            return nvidiaOffload;
        }
        // Mesa's name for a card, as switcheroo-control gives it.
        QString slot = card;
        slot.replace(u':', u'_').replace(u'.', u'_');
        return {u"DRI_PRIME=pci-"_s + slot};
    }
    return {};
}

GpuChoice::Environment
GpuChoice::decide(Mode mode, bool automaticDedicated, bool desktopFilePrefersDedicated, const QStringList &dedicatedEnvironment)
{
    if (dedicatedEnvironment.isEmpty()) {
        return {};
    }
    switch (mode) {
    case Mode::HighPerformance:
        return {dedicatedEnvironment, {}};
    case Mode::PowerSaving:
        // Only an application KIO would put on the dedicated card by itself
        // needs the variables removed.
        if (desktopFilePrefersDedicated) {
            return {{}, names(dedicatedEnvironment)};
        }
        return {};
    case Mode::Automatic:
        break;
    }
    if (automaticDedicated || desktopFilePrefersDedicated) {
        return {dedicatedEnvironment, {}};
    }
    return {};
}

bool GpuChoice::hasDedicatedGpu() const
{
    return !m_dedicatedEnvironment.isEmpty();
}

GpuChoice::Mode GpuChoice::modeFor(const QString &desktopId) const
{
    const KConfigGroup apps = KConfigGroup(m_config, u"Graphics"_s).group(u"Apps"_s);
    const QString base = baseId(desktopId);
    QString value = apps.readEntry(base + u".desktop"_s, QString());
    if (value.isEmpty()) {
        value = apps.readEntry(base, QString());
    }
    return parseMode(value);
}

bool GpuChoice::automaticChoosesDedicated(const QString &desktopId) const
{
    if (m_list.contains(baseId(desktopId))) {
        return true;
    }
    const KService::Ptr service = KService::serviceByStorageId(desktopId);
    return service && service->runOnDiscreteGpu();
}

GpuChoice::Environment GpuChoice::environmentFor(const QString &desktopId) const
{
    return environmentFor(desktopId, modeFor(desktopId));
}

GpuChoice::Environment GpuChoice::environmentFor(const QString &desktopId, Mode forced) const
{
    if (m_dedicatedEnvironment.isEmpty()) {
        return {};
    }
    const KService::Ptr service = KService::serviceByStorageId(desktopId);
    const bool prefers = service && service->runOnDiscreteGpu();
    return decide(forced, m_list.contains(baseId(desktopId)), prefers, m_dedicatedEnvironment);
}
