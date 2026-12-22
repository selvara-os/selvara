/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "appaudio.h"

#include <PulseAudioQt/Client>
#include <PulseAudioQt/Context>
#include <PulseAudioQt/PulseObject>
#include <PulseAudioQt/Server>
#include <PulseAudioQt/Sink>
#include <PulseAudioQt/SinkInput>
#include <PulseAudioQt/Stream>
#include <PulseAudioQt/VolumeObject>

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QSaveFile>
#include <QStandardPaths>

#include <algorithm>

using namespace Qt::StringLiterals;
using namespace AppAudioMatch;

namespace
{
// A level just asked for stands in for the server's number this long.
constexpr qint64 pendingMs = 700;
constexpr int volumeWriteMs = 40;
// A pause between two turns of the wheel: what was left over goes.
constexpr qint64 wheelPauseMs = 500;
// How many applications keep a choice, and the largest file read.
constexpr int maxRecords = 256;
constexpr qint64 maxFileBytes = 1 << 20;

QByteArray readProc(qint64 pid, const char *name)
{
    QFile file(u"/proc/%1/%2"_s.arg(pid).arg(QLatin1StringView(name)));
    // procfs answers from memory: no disk, no waiting.
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return file.read(8192);
}

qint64 parentOfProcess(qint64 pid)
{
    return parentFromStat(readProc(pid, "stat"));
}

QString stringProperty(const QVariantMap &props, const char *key)
{
    return props.value(QLatin1StringView(key)).toString();
}

QString sinkName(PulseAudioQt::Sink *sink)
{
    return sink->description().isEmpty() ? sink->name() : sink->description();
}
}

AppAudio::AppAudio(QObject *parent, const QString &recordsPath)
    : QObject(parent)
    , m_path(recordsPath.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@/app-audio.json"_s : recordsPath)
{
    m_clock.start();
    m_soundTimer.setSingleShot(true);
    connect(&m_soundTimer, &QTimer::timeout, this, [this] {
        bump();
        scheduleSounding();
    });
    m_writer.setMaxThreadCount(1);
    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(1000);
    connect(&m_saveTimer, &QTimer::timeout, this, &AppAudio::save);
    load();

    auto context = PulseAudioQt::Context::instance();
    connect(context, &PulseAudioQt::Context::sinkInputAdded, this, &AppAudio::addStream);
    connect(context, &PulseAudioQt::Context::sinkInputRemoved, this, &AppAudio::removeStream);
    // The outputs the menu lists.
    connect(context, &PulseAudioQt::Context::sinkAdded, this, &AppAudio::bump);
    connect(context, &PulseAudioQt::Context::sinkRemoved, this, &AppAudio::bump);
    connect(context->server(), &PulseAudioQt::Server::defaultSinkChanged, this, &AppAudio::bump);
    const auto existing = context->sinkInputs();
    for (PulseAudioQt::SinkInput *input : existing) {
        addStream(input);
    }
}

AppAudio::~AppAudio()
{
    m_saveTimer.stop();
    if (m_dirty) {
        write(serialise());
    }
    m_writer.waitForDone();
}

// The streams ---------------------------------------------------------------

StreamIdentity AppAudio::identify(PulseAudioQt::SinkInput *input) const
{
    QVariantMap props = input->properties();
    // What the stream does not say, its client may.
    if (auto client = input->client()) {
        const QVariantMap clientProps = client->properties();
        for (auto it = clientProps.cbegin(); it != clientProps.cend(); ++it) {
            if (!props.contains(it.key())) {
                props.insert(it.key(), it.value());
            }
        }
    }
    StreamIdentity identity;
    const qint64 pid = stringProperty(props, "application.process.id").toLongLong();
    if (pid > 1) {
        identity.processes = ancestry(pid, parentOfProcess);
        identity.unit = applicationUnit(QString::fromUtf8(readProc(pid, "cgroup")));
    }
    identity.appId = stringProperty(props, "application.id");
    if (identity.appId.isEmpty()) {
        identity.appId = stringProperty(props, "pipewire.access.portal.app_id");
    }
    identity.binary = stringProperty(props, "application.process.binary");
    identity.iconName = stringProperty(props, "application.icon_name");
    identity.name = stringProperty(props, "application.name");
    identity.role = stringProperty(props, "media.role");
    return identity;
}

void AppAudio::addStream(PulseAudioQt::SinkInput *input)
{
    if (!input || m_streams.contains(input)) {
        return;
    }
    Tracked tracked;
    tracked.input = input;
    tracked.identity = identify(input);
    tracked.soundingSince = input->isCorked() ? -1 : m_clock.elapsed();
    m_streams.insert(input, tracked);
    connect(input, &PulseAudioQt::Stream::corkedChanged, this, [this, input] {
        if (auto it = m_streams.find(input); it != m_streams.end()) {
            it->soundingSince = input->isCorked() ? -1 : m_clock.elapsed();
            bump();
            scheduleSounding();
        }
    });
    connect(input, &PulseAudioQt::Stream::deviceIndexChanged, this, &AppAudio::bump);
    connect(input, &PulseAudioQt::Stream::hasVolumeChanged, this, &AppAudio::bump);
    connect(input, &PulseAudioQt::VolumeObject::volumeChanged, this, &AppAudio::bumpLevel);
    connect(input, &PulseAudioQt::VolumeObject::mutedChanged, this, &AppAudio::bumpLevel);
    connect(input, &PulseAudioQt::PulseObject::propertiesChanged, this, [this, input]() {
        auto it = m_streams.find(input);
        if (it != m_streams.end()) {
            it->identity = identify(input);
            reconcile();
        }
    });
    reconcile();
    bump();
    scheduleSounding();
}

void AppAudio::scheduleSounding()
{
    const qint64 now = m_clock.elapsed();
    qint64 next = -1;
    for (const Tracked &stream : std::as_const(m_streams)) {
        if (stream.soundingSince < 0) {
            continue;
        }
        const qint64 left = stream.soundingSince + playingDelayMs(stream.identity.role) - now;
        if (left > 0 && (next < 0 || left < next)) {
            next = left;
        }
    }
    if (next >= 0) {
        m_soundTimer.start(int(next) + 10);
    } else {
        m_soundTimer.stop();
    }
}

void AppAudio::removeStream(PulseAudioQt::SinkInput *input)
{
    if (m_streams.remove(input) > 0) {
        bump();
    }
}

void AppAudio::setTask(const QString &appId, const QString &name, const QVariantList &processes, QObject *owner)
{
    const QString key = normalizeAppId(appId);
    if (key.isEmpty()) {
        return;
    }
    TaskIdentity task;
    task.appId = key;
    task.name = name;
    for (const QVariant &pid : processes) {
        const qint64 value = pid.toLongLong();
        if (value > 1 && !task.processes.contains(value)) {
            task.processes.append(value);
        }
    }
    auto &owners = m_owners[key];
    const auto mine = std::find_if(owners.begin(), owners.end(), [owner](const auto &entry) {
        return entry.first == owner;
    });
    if (mine == owners.end()) {
        owners.append({owner, task});
    } else {
        mine->second = task;
    }
    joinOwners(key);
}

void AppAudio::removeTask(const QString &appId, QObject *owner)
{
    const QString key = normalizeAppId(appId);
    const auto owners = m_owners.find(key);
    if (owners == m_owners.end()) {
        return;
    }
    owners->removeIf([owner](const auto &entry) {
        return entry.first == owner;
    });
    joinOwners(key);
}

void AppAudio::joinOwners(const QString &key)
{
    const auto owners = m_owners.value(key);
    if (owners.isEmpty()) {
        m_owners.remove(key);
        if (m_tasks.remove(key) > 0) {
            reconcile();
        }
        return;
    }
    // The name told last, the processes of all of them.
    TaskIdentity task = owners.constLast().second;
    for (const auto &entry : owners) {
        for (const qint64 pid : entry.second.processes) {
            if (!task.processes.contains(pid)) {
                task.processes.append(pid);
            }
        }
    }
    std::sort(task.processes.begin(), task.processes.end());
    const auto old = m_tasks.constFind(key);
    if (old != m_tasks.constEnd() && old->name == task.name && old->processes == task.processes) {
        return;
    }
    m_tasks.insert(key, task);
    reconcile();
}

// Which stream is whose, and what was chosen before for it.
void AppAudio::reconcile()
{
    const QList<TaskIdentity> tasks = m_tasks.values();
    bool changed = false;
    for (auto it = m_streams.begin(); it != m_streams.end(); ++it) {
        QString owner;
        if (it->input && isMediaStream(it->identity)) {
            const int index = bestTask(tasks, it->identity);
            if (index >= 0) {
                owner = tasks.at(index).appId;
            }
        }
        if (owner != it->appId) {
            it->appId = owner;
            it->applied = false;
            changed = true;
        }
        if (!it->applied && !owner.isEmpty()) {
            it->applied = true;
            const auto record = m_records.constFind(owner);
            if (record != m_records.constEnd()) {
                applyRemembered(*it, *record);
            }
        }
    }
    if (changed) {
        bump();
    }
}

// A stream that begins (or that the dock now knows the owner of) takes
// what the user chose for its application. Only what was chosen is
// applied: an application never touched keeps its own volume and device.
void AppAudio::applyRemembered(const Tracked &stream, const Record &record)
{
    PulseAudioQt::SinkInput *input = stream.input;
    if (record.volume >= 0 && input->hasVolume()) {
        input->setVolume(volumeFromPercent(record.volume));
    }
    if (record.muted && input->hasVolume()) {
        input->setMuted(true);
    }
    if (!record.output.isEmpty()) {
        const auto sinks = PulseAudioQt::Context::instance()->sinks();
        for (PulseAudioQt::Sink *sink : sinks) {
            if (sink->name() == record.output) {
                if (input->deviceIndex() != sink->index()) {
                    input->setDeviceIndex(sink->index());
                }
                break;
            }
        }
    }
}

QList<AppAudio::Tracked *> AppAudio::matched(const QString &appId, bool onlyControllable) const
{
    QList<Tracked *> out;
    const QString key = normalizeAppId(appId);
    if (key.isEmpty()) {
        return out;
    }
    for (auto it = m_streams.begin(); it != m_streams.end(); ++it) {
        Tracked *tracked = const_cast<Tracked *>(&it.value());
        if (tracked->input && tracked->appId == key && (!onlyControllable || (tracked->input->hasVolume() && tracked->input->isVolumeWritable()))) {
            out.append(tracked);
        }
    }
    return out;
}

// What the dock shows -------------------------------------------------------

bool AppAudio::playing(const QString &appId) const
{
    const auto streams = matched(appId, false);
    const qint64 now = m_clock.elapsed();
    return std::any_of(streams.cbegin(), streams.cend(), [now](Tracked *s) {
        return !s->input->isCorked() && s->soundingSince >= 0 && now - s->soundingSince >= playingDelayMs(s->identity.role);
    });
}

bool AppAudio::controllable(const QString &appId) const
{
    return !matched(appId, true).isEmpty();
}

QVariantList AppAudio::soundApps() const
{
    QVariantList apps;
    for (const TaskIdentity &task : m_tasks) {
        if (!controllable(task.appId)) {
            continue;
        }
        apps.append(QVariantMap{
            {u"appId"_s, task.appId},
            {u"name"_s, task.name},
            {u"playing"_s, playing(task.appId)},
        });
    }
    std::sort(apps.begin(), apps.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(u"name"_s).toString().localeAwareCompare(b.toMap().value(u"name"_s).toString()) < 0;
    });
    return apps;
}

int AppAudio::volume(const QString &appId) const
{
    const auto pending = m_pending.constFind(normalizeAppId(appId));
    if (pending != m_pending.constEnd() && pending->volume >= 0 && m_clock.elapsed() < pending->until) {
        return pending->volume;
    }
    int loudest = 0;
    for (Tracked *stream : matched(appId, true)) {
        loudest = std::max(loudest, percentFromVolume(stream->input->volume()));
    }
    return loudest;
}

bool AppAudio::muted(const QString &appId) const
{
    const auto pending = m_pending.constFind(normalizeAppId(appId));
    if (pending != m_pending.constEnd() && pending->muted >= 0 && m_clock.elapsed() < pending->until) {
        return pending->muted == 1;
    }
    const auto streams = matched(appId, true);
    return !streams.isEmpty() && std::all_of(streams.cbegin(), streams.cend(), [](Tracked *s) {
        return s->input->isMuted();
    });
}

void AppAudio::setPending(const QString &appId, int volume, int muted)
{
    Pending &pending = m_pending[normalizeAppId(appId)];
    if (volume >= 0) {
        pending.volume = volume;
    }
    if (muted >= 0) {
        pending.muted = muted;
    }
    pending.until = m_clock.elapsed() + pendingMs;
}

// What the user does --------------------------------------------------------

void AppAudio::setVolume(const QString &appId, int percent)
{
    const auto streams = matched(appId, true);
    if (streams.isEmpty()) {
        return;
    }
    percent = std::clamp(percent, 0, maxVolumePercent);
    for (Tracked *stream : streams) {
        stream->input->setVolume(volumeFromPercent(percent));
    }
    setPending(appId, percent, -1);
    remember(appId, [percent](Record &record) {
        record.volume = percent;
    });
    bumpLevel();
}

void AppAudio::setVolumePaced(const QString &appId, int percent)
{
    const QString key = normalizeAppId(appId);
    std::shared_ptr<PacedWrite> &paced = m_paced[key];
    if (!paced) {
        paced = std::make_shared<PacedWrite>(volumeWriteMs, [this, appId](int level) { setVolume(appId, level); });
    }
    paced->set(std::clamp(percent, 0, maxVolumePercent));
}

int AppAudio::step(const QString &appId, int percent)
{
    if (!controllable(appId)) {
        return -1;
    }
    const int level = stepped(volume(appId), percent);
    if (percent > 0 && muted(appId)) {
        toggleMute(appId);
    }
    if (level != volume(appId)) {
        setVolume(appId, level);
    }
    return level;
}

int AppAudio::scroll(const QString &appId, bool touchpad, qreal delta)
{
    if (!controllable(appId)) {
        return -1;
    }
    Wheel &wheel = m_wheels[normalizeAppId(appId)];
    const qint64 now = m_clock.elapsed();
    if (now - wheel.last > wheelPauseMs) {
        wheel.stepper.reset();
    }
    wheel.last = now;
    const int steps = wheel.stepper.add(touchpad ? VolumeStepper::Touchpad : VolumeStepper::Wheel, delta);
    return steps == 0 ? volume(appId) : step(appId, steps);
}

void AppAudio::toggleMute(const QString &appId)
{
    const auto streams = matched(appId, true);
    if (streams.isEmpty()) {
        return;
    }
    const bool mute = !muted(appId);
    for (Tracked *stream : streams) {
        stream->input->setMuted(mute);
    }
    setPending(appId, -1, mute ? 1 : 0);
    remember(appId, [mute](Record &record) {
        record.muted = mute;
    });
    bumpLevel();
}

QVariantList AppAudio::outputs(const QString &appId) const
{
    const auto streams = matched(appId, false);
    const bool automatic = automaticOutput(appId);
    QVariantList list;
    const auto sinks = PulseAudioQt::Context::instance()->sinks();
    for (PulseAudioQt::Sink *sink : sinks) {
        const bool current = !automatic && !streams.isEmpty() && std::all_of(streams.cbegin(), streams.cend(), [sink](Tracked *s) {
            return s->input->deviceIndex() == sink->index();
        });
        list.append(QVariantMap{
            {u"id"_s, int(sink->index())},
            {u"name"_s, sinkName(sink)},
            {u"current"_s, current},
        });
    }
    return list;
}

bool AppAudio::automaticOutput(const QString &appId) const
{
    const auto record = m_records.constFind(normalizeAppId(appId));
    if (record != m_records.constEnd() && !record->output.isEmpty()) {
        return false;
    }
    const auto streams = matched(appId, false);
    PulseAudioQt::Sink *standard = PulseAudioQt::Context::instance()->server()->defaultSink();
    return !streams.isEmpty() && standard && std::all_of(streams.cbegin(), streams.cend(), [standard](Tracked *s) {
        return s->input->deviceIndex() == standard->index();
    });
}

void AppAudio::setOutput(const QString &appId, int sinkId)
{
    PulseAudioQt::Sink *target = nullptr;
    const auto sinks = PulseAudioQt::Context::instance()->sinks();
    for (PulseAudioQt::Sink *sink : sinks) {
        if (int(sink->index()) == sinkId) {
            target = sink;
        }
    }
    const auto streams = matched(appId, false);
    if (!target || streams.isEmpty()) {
        return;
    }
    for (Tracked *stream : streams) {
        stream->input->setDeviceIndex(target->index());
    }
    const QString name = target->name();
    remember(appId, [name](Record &record) {
        record.output = name;
    });
    bump();
}

// The sound server moves a stream to a device and keeps it there; the way
// back is to remove that choice from the stream's node (the sound server's
// own metadata), as pw-metadata does. Without the tool the stream is moved
// to the system's output, where it stays until the next time it starts.
void AppAudio::useAutomaticOutput(const QString &appId)
{
    const auto streams = matched(appId, false);
    if (streams.isEmpty()) {
        return;
    }
    const QString tool = QStandardPaths::findExecutable(u"pw-metadata"_s);
    PulseAudioQt::Sink *standard = PulseAudioQt::Context::instance()->server()->defaultSink();
    for (Tracked *stream : streams) {
        const QString node = stream->input->properties().value(u"object.id"_s).toString();
        bool ok = false;
        node.toUInt(&ok);
        if (!tool.isEmpty() && ok) {
            QProcess::startDetached(tool, {u"-d"_s, node, u"target.object"_s});
            QProcess::startDetached(tool, {u"-d"_s, node, u"target.node"_s});
        } else if (standard) {
            stream->input->setDeviceIndex(standard->index());
        }
    }
    remember(appId, [](Record &record) {
        record.output.clear();
    });
    bump();
}

QVariantMap AppAudio::record(const QString &appId) const
{
    const auto it = m_records.constFind(normalizeAppId(appId));
    if (it == m_records.constEnd()) {
        return {{u"volume"_s, -1}, {u"muted"_s, false}, {u"output"_s, QString()}};
    }
    return {{u"volume"_s, it->volume}, {u"muted"_s, it->muted}, {u"output"_s, it->output}};
}

void AppAudio::bump()
{
    ++m_revision;
    Q_EMIT changed();
}

void AppAudio::bumpLevel()
{
    ++m_levelRevision;
    Q_EMIT levelChanged();
}

// What is kept ----------------------------------------------------------------

void AppAudio::remember(const QString &appId, const std::function<void(Record &)> &change)
{
    const QString key = normalizeAppId(appId);
    if (!m_records.contains(key)) {
        m_recordOrder.append(key);
        while (m_recordOrder.size() > maxRecords) {
            m_records.remove(m_recordOrder.takeFirst());
        }
    }
    Record &record = m_records[key];
    change(record);
    if (record.isDefault()) {
        m_records.remove(key);
        m_recordOrder.removeAll(key);
    }
    scheduleSave();
}

void AppAudio::load()
{
    QFile file(m_path);
    if (!file.open(QIODevice::ReadOnly) || file.size() > maxFileBytes) {
        return;
    }
    QJsonParseError error;
    const QJsonDocument document = QJsonDocument::fromJson(file.readAll(), &error);
    if (error.error != QJsonParseError::NoError || !document.isObject()
        || document.object().value(u"schema"_s).toInt() != 1) {
        return;
    }
    const QJsonObject apps = document.object().value(u"apps"_s).toObject();
    for (auto it = apps.constBegin(); it != apps.constEnd() && m_records.size() < maxRecords; ++it) {
        const QString key = normalizeAppId(it.key());
        const QJsonObject object = it.value().toObject();
        Record record;
        const QJsonValue volume = object.value(u"volume"_s);
        if (volume.isDouble() && volume.toInt(-1) >= 0 && volume.toInt(-1) <= maxVolumePercent) {
            record.volume = volume.toInt();
        }
        record.muted = object.value(u"muted"_s).toBool(false);
        record.output = object.value(u"output"_s).toString();
        if (!key.isEmpty() && !record.isDefault()) {
            m_records.insert(key, record);
            m_recordOrder.append(key);
        }
    }
}

QByteArray AppAudio::serialise() const
{
    QJsonObject apps;
    for (const QString &key : m_recordOrder) {
        const Record record = m_records.value(key);
        QJsonObject object;
        if (record.volume >= 0) {
            object.insert(u"volume"_s, record.volume);
        }
        if (record.muted) {
            object.insert(u"muted"_s, true);
        }
        if (!record.output.isEmpty()) {
            object.insert(u"output"_s, record.output);
        }
        apps.insert(key, object);
    }
    return QJsonDocument(QJsonObject{{u"schema"_s, 1}, {u"apps"_s, apps}}).toJson(QJsonDocument::Compact);
}

void AppAudio::scheduleSave()
{
    m_dirty = true;
    m_saveTimer.start();
}

// The file is written on a thread of its own, one write at a time: the
// shell never waits for the disk.
void AppAudio::save()
{
    m_dirty = false;
    const QByteArray data = serialise();
    m_writer.start([this, data]() {
        write(data);
    });
}

void AppAudio::write(const QByteArray &data)
{
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    QSaveFile file(m_path);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(data);
        file.commit();
    }
}
