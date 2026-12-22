/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "controls.h"

#include "audiodevicenames.h"

#include <PulseAudioQt/Context>
#include <PulseAudioQt/Device>
#include <PulseAudioQt/Port>
#include <PulseAudioQt/Server>
#include <PulseAudioQt/Sink>
#include <PulseAudioQt/Source>

#include <KConfigGroup>
#include <KSharedConfig>

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDBusVariant>
#include <QProcess>

#include <functional>

using namespace Qt::StringLiterals;

// AudioControl ---------------------------------------------------------------

namespace
{
// Twenty volume changes a second: Plasma's audio service, which asks for
// the on-screen display after each one, took about fifty a second.
constexpr int volumeInterval = 50;

// A property of a sound device as the server reports it ("device.bus").
QString deviceProperty(const PulseAudioQt::Device *device, const QString &key)
{
    const QVariantMap own = device->properties();
    if (own.contains(key)) {
        return own.value(key).toString();
    }
    return device->pulseProperties().value(key).toString();
}

QString portKind(PulseAudioQt::Port::Type type)
{
    using Type = PulseAudioQt::Port::Type;
    switch (type) {
    case Type::Speaker: return u"speaker"_s;
    case Type::Headphones: return u"headphones"_s;
    case Type::Headset: return u"headset"_s;
    case Type::Line: return u"line"_s;
    case Type::Mic: return u"mic"_s;
    case Type::HDMI: return u"hdmi"_s;
    case Type::SPDIF: return u"spdif"_s;
    case Type::USB: return u"usb"_s;
    case Type::Bluetooth: return u"bluetooth"_s;
    case Type::TV: return u"tv"_s;
    default: return {};
    }
}

AudioDeviceNames::Device describeDevice(const PulseAudioQt::Device *device, bool input)
{
    AudioDeviceNames::Device result;
    result.input = input;
    result.name = device->name();
    result.description = device->description();
    result.formFactor = device->formFactor();
    result.bus = deviceProperty(device, u"device.bus"_s);
    result.api = deviceProperty(device, u"device.api"_s);
    const auto ports = device->ports();
    const quint32 active = device->activePortIndex();
    if (active < quint32(ports.size())) {
        const PulseAudioQt::Port *port = ports.at(int(active));
        result.portName = port->name();
        result.portDescription = port->description();
        result.portType = portKind(port->type());
    }
    return result;
}

// What a monitor of an output is: a source that records what plays, not a
// microphone.
bool isMonitor(const PulseAudioQt::Source *source)
{
    return source->name().endsWith(u".monitor"_s) || deviceProperty(source, u"device.class"_s) == u"monitor"_s;
}

int percentOf(const PulseAudioQt::Device *device)
{
    return qRound(100.0 * device->volume() / PulseAudioQt::normalVolume());
}
}

AudioControl::AudioControl(QObject *parent)
    : QObject(parent)
    , m_paced(volumeInterval, [this](int percent) { writeVolume(percent); })
    , m_inputPaced(volumeInterval, [this](int percent) { writeInputVolume(percent); })
{
    m_paced.settled = [this] { Q_EMIT changed(); };
    m_inputPaced.settled = [this] { Q_EMIT inputsChanged(); };
    for (QTimer *timer : {&m_outputsSoon, &m_inputsSoon}) {
        timer->setSingleShot(true);
        timer->setInterval(0);
    }
    connect(&m_outputsSoon, &QTimer::timeout, this, &AudioControl::outputsChanged);
    connect(&m_inputsSoon, &QTimer::timeout, this, &AudioControl::inputsChanged);
    auto server = PulseAudioQt::Context::instance()->server();
    connect(server, &PulseAudioQt::Server::defaultSinkChanged, this, &AudioControl::attachSink);
    connect(server, &PulseAudioQt::Server::defaultSinkChanged, this, &AudioControl::outputsChanged);
    connect(server, &PulseAudioQt::Server::defaultSourceChanged, this, &AudioControl::attachSource);
    connect(server, &PulseAudioQt::Server::defaultSourceChanged, this, &AudioControl::inputsChanged);
    auto context = PulseAudioQt::Context::instance();
    connect(context, &PulseAudioQt::Context::sinkAdded, this, [this](PulseAudioQt::Sink *sink) {
        watch(sink, false);
        Q_EMIT outputsChanged();
    });
    connect(context, &PulseAudioQt::Context::sinkRemoved, this, &AudioControl::outputsChanged);
    connect(context, &PulseAudioQt::Context::sourceAdded, this, [this](PulseAudioQt::Source *source) {
        watch(source, true);
        Q_EMIT inputsChanged();
    });
    connect(context, &PulseAudioQt::Context::sourceRemoved, this, &AudioControl::inputsChanged);
    const auto sinks = context->sinks();
    for (PulseAudioQt::Sink *sink : sinks) {
        watch(sink, false);
    }
    const auto sources = context->sources();
    for (PulseAudioQt::Source *source : sources) {
        watch(source, true);
    }
    attachSink();
    attachSource();
}

void AudioControl::watch(PulseAudioQt::Device *device, bool input)
{
    // Once for each device and kind of change, however often it is asked.
    const auto soon = input ? &AudioControl::scheduleInputs : &AudioControl::scheduleOutputs;
    connect(device, &PulseAudioQt::Device::descriptionChanged, this, soon, Qt::UniqueConnection);
    connect(device, &PulseAudioQt::Device::formFactorChanged, this, soon, Qt::UniqueConnection);
    connect(device, &PulseAudioQt::Device::portsChanged, this, soon, Qt::UniqueConnection);
    connect(device, &PulseAudioQt::Device::activePortIndexChanged, this, soon, Qt::UniqueConnection);
    connect(device, &PulseAudioQt::Device::volumeChanged, this, soon, Qt::UniqueConnection);
    connect(device, &PulseAudioQt::Device::mutedChanged, this, soon, Qt::UniqueConnection);
}

void AudioControl::scheduleOutputs()
{
    m_outputsSoon.start();
}

void AudioControl::scheduleInputs()
{
    m_inputsSoon.start();
}

QVariantList AudioControl::outputs() const
{
    return devices(false);
}

QVariantList AudioControl::inputs() const
{
    return devices(true);
}

QVariantList AudioControl::devices(bool input) const
{
    // The device and its index on the server.
    QList<std::pair<PulseAudioQt::Device *, int>> list;
    if (input) {
        const auto sources = PulseAudioQt::Context::instance()->sources();
        for (PulseAudioQt::Source *source : sources) {
            if (!isMonitor(source)) {
                list.append({source, int(source->index())});
            }
        }
    } else {
        const auto sinks = PulseAudioQt::Context::instance()->sinks();
        for (PulseAudioQt::Sink *sink : sinks) {
            list.append({sink, int(sink->index())});
        }
    }
    QList<AudioDeviceNames::Described> described;
    QStringList names;
    for (const auto &entry : std::as_const(list)) {
        described.append(AudioDeviceNames::describe(describeDevice(entry.first, input)));
        names.append(described.constLast().name);
    }
    names = AudioDeviceNames::uniqueNames(names);
    const PulseAudioQt::Device *current = input ? static_cast<const PulseAudioQt::Device *>(m_source.data()) : static_cast<const PulseAudioQt::Device *>(m_sink.data());
    QVariantList result;
    for (int i = 0; i < list.size(); ++i) {
        const PulseAudioQt::Device *device = list.at(i).first;
        const int percent = percentOf(device);
        const bool muted = device->isMuted();
        result.append(QVariantMap{
            {u"id"_s, list.at(i).second},
            {u"name"_s, names.at(i)},
            {u"current"_s, device == current},
            {u"icon"_s, described.at(i).icon},
            {u"kind"_s, AudioDeviceNames::kindId(described.at(i).kind)},
            {u"muted"_s, muted},
            {u"volume"_s, percent},
            {u"note"_s, AudioDeviceNames::levelNote(muted, percent)},
        });
    }
    return result;
}

void AudioControl::setOutput(int id)
{
    const auto sinks = PulseAudioQt::Context::instance()->sinks();
    for (PulseAudioQt::Sink *sink : sinks) {
        if (int(sink->index()) == id) {
            PulseAudioQt::Context::instance()->server()->setDefaultSink(sink);
            return;
        }
    }
}

void AudioControl::setInput(int id)
{
    const auto sources = PulseAudioQt::Context::instance()->sources();
    for (PulseAudioQt::Source *source : sources) {
        if (int(source->index()) == id && !isMonitor(source)) {
            PulseAudioQt::Context::instance()->server()->setDefaultSource(source);
            return;
        }
    }
}

void AudioControl::attachSource()
{
    m_inputPaced.cancel();
    m_source = PulseAudioQt::Context::instance()->server()->defaultSource();
    // A monitor is what plays, not what is recorded: no microphone then.
    if (m_source && isMonitor(m_source)) {
        m_source = nullptr;
    }
    if (m_source) {
        watch(m_source, true);
    }
    Q_EMIT inputsChanged();
}

bool AudioControl::inputAvailable() const
{
    return m_source;
}

int AudioControl::inputVolume() const
{
    if (const auto wanted = m_inputPaced.wanted(); wanted && m_source) {
        return *wanted;
    }
    return m_source ? percentOf(m_source) : 0;
}

void AudioControl::setInputVolume(int percent)
{
    if (m_source) {
        m_inputPaced.set(qBound(0, percent, 100));
        Q_EMIT inputsChanged();
    }
}

void AudioControl::writeInputVolume(int percent)
{
    if (m_source) {
        m_source->setVolume(qBound(0, percent, 100) * PulseAudioQt::normalVolume() / 100);
        if (percent > 0 && m_source->isMuted()) {
            m_source->setMuted(false);
        }
    }
}

bool AudioControl::inputMuted() const
{
    return m_source && m_source->isMuted();
}

void AudioControl::setInputMuted(bool muted)
{
    if (m_source) {
        m_source->setMuted(muted);
    }
}

void AudioControl::attachSink()
{
    if (m_sink) {
        disconnect(m_sink, &PulseAudioQt::Sink::volumeChanged, this, &AudioControl::changed);
        disconnect(m_sink, &PulseAudioQt::Sink::mutedChanged, this, &AudioControl::changed);
    }
    m_paced.cancel();
    m_sink = PulseAudioQt::Context::instance()->server()->defaultSink();
    if (m_sink) {
        connect(m_sink, &PulseAudioQt::Sink::volumeChanged, this, &AudioControl::changed);
        connect(m_sink, &PulseAudioQt::Sink::mutedChanged, this, &AudioControl::changed);
        watch(m_sink, false);
    }
    Q_EMIT changed();
}

bool AudioControl::available() const
{
    return m_sink;
}

int AudioControl::volume() const
{
    if (const auto wanted = m_paced.wanted(); wanted && m_sink) {
        return *wanted;
    }
    return m_sink ? qRound(100.0 * m_sink->volume() / PulseAudioQt::normalVolume()) : 0;
}

void AudioControl::setVolume(int percent)
{
    if (m_sink) {
        m_paced.set(qBound(0, percent, 100));
        Q_EMIT changed();
    }
}

void AudioControl::writeVolume(int percent)
{
    if (m_sink) {
        m_sink->setVolume(qBound(0, percent, 100) * PulseAudioQt::normalVolume() / 100);
        if (percent > 0 && m_sink->isMuted()) {
            m_sink->setMuted(false);
        }
    }
}

bool AudioControl::muted() const
{
    return m_sink && m_sink->isMuted();
}

void AudioControl::setMuted(bool muted)
{
    if (m_sink) {
        m_sink->setMuted(muted);
    }
}

// BrightnessControl ----------------------------------------------------------

namespace
{
const QString brightnessService = u"org.kde.ScreenBrightness"_s;
const QString brightnessPath = u"/org/kde/ScreenBrightness"_s;
const QString displayInterface = u"org.kde.ScreenBrightness.Display"_s;

// Reads a property without blocking the GUI thread; the handler runs with
// the value, or an invalid variant when the service did not answer.
void dbusProperty(QObject *context, const QString &service, const QString &path, const QString &interface, const QString &name,
                  std::function<void(const QVariant &)> handler)
{
    auto message = QDBusMessage::createMethodCall(service, path, u"org.freedesktop.DBus.Properties"_s, u"Get"_s);
    message.setArguments({interface, name});
    auto watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message, 2000), context);
    QObject::connect(watcher, &QDBusPendingCallWatcher::finished, context, [handler](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusMessage reply = call->reply();
        if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
            handler(QVariant());
            return;
        }
        handler(reply.arguments().constFirst().value<QDBusVariant>().variant());
    });
}
}

BrightnessControl::BrightnessControl(QObject *parent)
    : QObject(parent)
{
    QDBusConnection::sessionBus().connect(brightnessService,
                                          brightnessPath,
                                          brightnessService,
                                          u"BrightnessChanged"_s,
                                          this,
                                          SLOT(onBrightnessChanged(QString, int, QString, QString)));
    for (const auto &signal : {u"DisplayAdded"_s, u"DisplayRemoved"_s}) {
        QDBusConnection::sessionBus().connect(brightnessService, brightnessPath, brightnessService, signal, this, SLOT(refresh()));
    }
    m_watcher.setConnection(QDBusConnection::sessionBus());
    m_watcher.addWatchedService(brightnessService);
    connect(&m_watcher, &QDBusServiceWatcher::serviceRegistered, this, &BrightnessControl::refresh);
    connect(&m_watcher, &QDBusServiceWatcher::serviceUnregistered, this, &BrightnessControl::refresh);
    refresh();
}

void BrightnessControl::refresh()
{
    // Asynchronous: the shell's main thread never waits on D-Bus (ADR-0172).
    // A newer refresh makes an older answer stale.
    const int generation = ++m_generation;
    dbusProperty(this, brightnessService, brightnessPath, brightnessService, u"DisplaysDBusNames"_s, [this, generation](const QVariant &names) {
        if (generation != m_generation) {
            return;
        }
        const QStringList displays = names.toStringList();
        m_displayPath = displays.isEmpty() ? QString() : brightnessPath + u'/' + displays.constFirst();
        if (m_displayPath.isEmpty()) {
            Q_EMIT changed();
            return;
        }
        const QString path = m_displayPath;
        dbusProperty(this, brightnessService, path, displayInterface, u"MaxBrightness"_s, [this, generation, path](const QVariant &max) {
            if (generation != m_generation) {
                return;
            }
            m_max = max.toInt();
            dbusProperty(this, brightnessService, path, displayInterface, u"Brightness"_s, [this, generation](const QVariant &value) {
                if (generation != m_generation) {
                    return;
                }
                m_value = value.toInt();
                Q_EMIT changed();
            });
        });
    });
}

void BrightnessControl::onBrightnessChanged(const QString &display, int value, const QString &, const QString &)
{
    if (!m_displayPath.endsWith(u'/' + display)) {
        return;
    }
    m_value = value;
    Q_EMIT changed();
}

bool BrightnessControl::available() const
{
    return !m_displayPath.isEmpty() && m_max > 0;
}

int BrightnessControl::brightness() const
{
    return m_max > 0 ? qRound(100.0 * m_value / m_max) : 0;
}

void BrightnessControl::setBrightness(int percent)
{
    if (!available()) {
        return;
    }
    // Never fully dark from the slider: 1% is the minimum.
    const int value = qMax(m_max / 100, qBound(0, percent, 100) * m_max / 100);
    auto message = QDBusMessage::createMethodCall(brightnessService, m_displayPath, displayInterface, u"SetBrightness"_s);
    message.setArguments({value, 0u});
    QDBusConnection::sessionBus().asyncCall(message);
}
