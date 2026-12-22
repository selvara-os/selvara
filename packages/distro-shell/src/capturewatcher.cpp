/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "capturewatcher.h"

#include <QDBusArgument>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QPointer>
#include <QTimer>

using namespace Qt::StringLiterals;

namespace
{
const QString watcherService = u"org.kde.StatusNotifierWatcher"_s;
const QString watcherPath = u"/StatusNotifierWatcher"_s;
const QString itemInterface = u"org.kde.StatusNotifierItem"_s;
const QString propertiesInterface = u"org.freedesktop.DBus.Properties"_s;
const QString recorderProgram = u"spectacle"_s;
const QString portalProgram = u"xdg-desktop-portal-kde"_s;

QDBusMessage propertyCall(const QString &service, const QString &path, const QString &interface, const QString &property)
{
    QDBusMessage message = QDBusMessage::createMethodCall(service, path, propertiesInterface, u"Get"_s);
    message << interface << property;
    return message;
}

// The tooltip of a status item, (sa(iiay)ss): its text, else its title.
QString toolTipWords(const QVariant &value)
{
    if (!value.canConvert<QDBusArgument>()) {
        return {};
    }
    const auto argument = value.value<QDBusArgument>();
    if (argument.currentSignature() != u"(sa(iiay)ss)"_s) {
        return {};
    }
    QString icon;
    QString title;
    QString text;
    argument.beginStructure();
    argument >> icon;
    argument.beginArray();
    while (!argument.atEnd()) {
        int width = 0;
        int height = 0;
        QByteArray bytes;
        argument.beginStructure();
        argument >> width >> height >> bytes;
        argument.endStructure();
    }
    argument.endArray();
    argument >> title >> text;
    argument.endStructure();
    return (text.isEmpty() ? title : text).simplified();
}
}

// One status item of Spectacle or of the portal.
class CaptureItem : public QObject
{
public:
    using QObject::QObject;

    QString address;
    QString service;
    QString path;
    // False for the portal's item.
    bool recorder = false;
    // Registered while the watcher was already listening.
    bool seenStarting = false;
    bool active = false;
    // When it was seen to become active, 0 when that was not seen.
    qint64 activeSince = 0;
    bool read = false;
    QString words;
    QTimer refresh;
};

CaptureWatcher::CaptureWatcher(QObject *parent, const QDBusConnection &bus, ProgramOf programOf)
    : QObject(parent)
    , m_bus(bus)
    , m_programOf(programOf ? std::move(programOf) : ProgramOf(&CaptureWatcher::programOfProcess))
{
    m_bus.connect(watcherService, watcherPath, watcherService, u"StatusNotifierItemRegistered"_s, this, SLOT(onRegistered(QString)));
    m_bus.connect(watcherService, watcherPath, watcherService, u"StatusNotifierItemUnregistered"_s, this, SLOT(onUnregistered(QString)));
    // The watcher can start after the shell, and restart.
    auto *owner = new QDBusServiceWatcher(watcherService, m_bus, QDBusServiceWatcher::WatchForRegistration, this);
    connect(owner, &QDBusServiceWatcher::serviceRegistered, this, &CaptureWatcher::listItems);
    listItems();
}

bool CaptureWatcher::recording() const
{
    return m_recording;
}

qint64 CaptureWatcher::recordingSince() const
{
    return m_recordingSince;
}

QString CaptureWatcher::sharingText() const
{
    return m_sharingText;
}

QString CaptureWatcher::programOfProcess(uint pid)
{
    QString program = QFileInfo(u"/proc/%1/exe"_s.arg(pid)).symLinkTarget();
    // The file was replaced by an update while the program runs.
    const QString deleted = u" (deleted)"_s;
    if (program.endsWith(deleted)) {
        program.chop(deleted.size());
    }
    if (program.isEmpty()) {
        QFile commandLine(u"/proc/%1/cmdline"_s.arg(pid));
        if (commandLine.open(QIODevice::ReadOnly)) {
            const QByteArray all = commandLine.readAll();
            program = QString::fromLocal8Bit(all.left(all.indexOf('\0')));
        }
    }
    return QFileInfo(program).fileName();
}

void CaptureWatcher::listItems()
{
    const auto message = propertyCall(watcherService, watcherPath, watcherService, u"RegisteredStatusNotifierItems"_s);
    auto *pending = new QDBusPendingCallWatcher(m_bus.asyncCall(message), this);
    connect(pending, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *self) {
        self->deleteLater();
        const QDBusPendingReply<QDBusVariant> reply = *self;
        if (reply.isError()) {
            return;
        }
        const QStringList addresses = reply.value().variant().toStringList();
        for (const QString &address : addresses) {
            addItem(address, false);
        }
    });
}

void CaptureWatcher::onRegistered(const QString &address)
{
    addItem(address, true);
}

void CaptureWatcher::onUnregistered(const QString &address)
{
    removeItem(address);
}

void CaptureWatcher::addItem(const QString &address, bool seenStarting)
{
    for (const CaptureItem *item : std::as_const(m_items)) {
        if (item->address == address) {
            return;
        }
    }
    auto *item = new CaptureItem(this);
    item->address = address;
    // "service/path", or a service name alone at the standard path.
    const int slash = address.indexOf(u'/');
    item->service = slash > 0 ? address.left(slash) : address;
    item->path = slash > 0 ? address.mid(slash) : u"/StatusNotifierItem"_s;
    item->seenStarting = seenStarting;
    m_items.append(item);

    auto *gone = new QDBusServiceWatcher(item->service, m_bus, QDBusServiceWatcher::WatchForUnregistration, item);
    connect(gone, &QDBusServiceWatcher::serviceUnregistered, this, [this, address] {
        removeItem(address);
    });

    QDBusMessage ask = QDBusMessage::createMethodCall(u"org.freedesktop.DBus"_s, u"/org/freedesktop/DBus"_s, u"org.freedesktop.DBus"_s,
                                                      u"GetConnectionUnixProcessID"_s);
    ask << item->service;
    auto *pending = new QDBusPendingCallWatcher(m_bus.asyncCall(ask), item);
    connect(pending, &QDBusPendingCallWatcher::finished, this, [this, item](QDBusPendingCallWatcher *self) {
        self->deleteLater();
        const QDBusPendingReply<uint> reply = *self;
        const QString program = reply.isError() ? QString() : m_programOf(reply.value());
        if (program != recorderProgram && program != portalProgram) {
            // Any other application's icon is the tray's business.
            m_items.removeOne(item);
            item->deleteLater();
            return;
        }
        item->recorder = program == recorderProgram;
        follow(item);
    });
}

void CaptureWatcher::follow(CaptureItem *item)
{
    item->refresh.setSingleShot(true);
    item->refresh.setInterval(30);
    connect(&item->refresh, &QTimer::timeout, this, [this, item] {
        read(item);
    });
    m_bus.connect(item->service, item->path, itemInterface, u"NewStatus"_s, &item->refresh, SLOT(start()));
    // The recorder's tooltip counts the seconds: it is not read.
    if (!item->recorder) {
        m_bus.connect(item->service, item->path, itemInterface, u"NewToolTip"_s, &item->refresh, SLOT(start()));
    }
    read(item);
}

void CaptureWatcher::read(CaptureItem *item)
{
    auto *status = new QDBusPendingCallWatcher(m_bus.asyncCall(propertyCall(item->service, item->path, itemInterface, u"Status"_s)), item);
    connect(status, &QDBusPendingCallWatcher::finished, this, [this, item](QDBusPendingCallWatcher *self) {
        self->deleteLater();
        const QDBusPendingReply<QDBusVariant> reply = *self;
        if (reply.isError()) {
            return;
        }
        const bool active = reply.value().variant().toString() != u"Passive"_s;
        if (active && !item->active) {
            // The start is known only when the item appeared, or woke,
            // under the watcher's eyes.
            item->activeSince = item->seenStarting || item->read ? QDateTime::currentMSecsSinceEpoch() : 0;
        }
        item->active = active;
        item->read = true;
        update();
    });
    if (item->recorder) {
        return;
    }
    auto *tip = new QDBusPendingCallWatcher(m_bus.asyncCall(propertyCall(item->service, item->path, itemInterface, u"ToolTip"_s)), item);
    connect(tip, &QDBusPendingCallWatcher::finished, this, [this, item](QDBusPendingCallWatcher *self) {
        self->deleteLater();
        const QDBusPendingReply<QDBusVariant> reply = *self;
        if (!reply.isError()) {
            item->words = toolTipWords(reply.value().variant());
            update();
        }
    });
}

void CaptureWatcher::removeItem(const QString &address)
{
    for (CaptureItem *item : std::as_const(m_items)) {
        if (item->address == address) {
            m_items.removeOne(item);
            m_bus.disconnect(item->service, item->path, itemInterface, u"NewStatus"_s, &item->refresh, SLOT(start()));
            if (!item->recorder) {
                m_bus.disconnect(item->service, item->path, itemInterface, u"NewToolTip"_s, &item->refresh, SLOT(start()));
            }
            item->deleteLater();
            update();
            return;
        }
    }
}

void CaptureWatcher::update()
{
    bool recording = false;
    qint64 since = 0;
    QString sharing;
    for (const CaptureItem *item : std::as_const(m_items)) {
        if (!item->active) {
            continue;
        }
        if (item->recorder) {
            recording = true;
            since = item->activeSince;
        } else if (sharing.isEmpty()) {
            sharing = item->words;
        }
    }
    if (recording == m_recording && since == m_recordingSince && sharing == m_sharingText) {
        return;
    }
    m_recording = recording;
    m_recordingSince = since;
    m_sharingText = sharing;
    Q_EMIT changed();
}

void CaptureWatcher::stopRecording()
{
    for (const CaptureItem *item : std::as_const(m_items)) {
        if (item->recorder && item->active) {
            QDBusMessage message = QDBusMessage::createMethodCall(item->service, item->path, itemInterface, u"Activate"_s);
            message << 0 << 0;
            m_bus.asyncCall(message);
        }
    }
}
