/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "islandservice.h"

#include "appsmodel.h"
#include "camerawatcher.h"
#include "capturewatcher.h"
#include "screenrecorder.h"

#include <KConfig>
#include <KConfigGroup>
#include <KConfigWatcher>
#include <KGlobalAccel>
#include <KLocalizedString>
#include <KService>
#include <KSharedConfig>
#include <PulseAudioQt/Client>
#include <PulseAudioQt/Context>
#include <PulseAudioQt/Server>
#include <PulseAudioQt/Sink>
#include <PulseAudioQt/Source>
#include <PulseAudioQt/SourceOutput>

#include <QAction>
#include <functional>
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QKeySequence>
#include <QTimer>

#include <unistd.h>

using namespace Qt::StringLiterals;

namespace
{
constexpr int volumeStep = 5;

int percentOf(qint64 volume)
{
    return qRound(100.0 * volume / PulseAudioQt::normalVolume());
}

qint64 volumeOf(int percent)
{
    return qBound(0, percent, 100) * PulseAudioQt::normalVolume() / 100;
}

// The name of the application a process belongs to: the Flatpak's, else
// the desktop entry named like the program, else the program's own name.
QString applicationOfProcess(uint pid, const QString &program)
{
    QString id = program;
    const QString flatpakInfo = u"/proc/%1/root/.flatpak-info"_s.arg(pid);
    if (QFileInfo::exists(flatpakInfo)) {
        const KConfig info(flatpakInfo, KConfig::SimpleConfig);
        id = info.group(u"Application"_s).readEntry("name", program);
    }
    KService::Ptr service = KService::serviceByDesktopName(id);
    if (!service) {
        service = KService::serviceByStorageId(id + u".desktop"_s);
    }
    return service ? AppsModel::appName(service->storageId(), service->name()) : id;
}
}

IslandService::IslandService(QObject *parent)
    : QObject(parent)
    , m_privacyTimer(new QTimer(this))
{
    connect(this, &IslandService::osdText, this, [this] {
        m_sinceOsd.start();
    });
    connect(this, &IslandService::osdProgress, this, [this] {
        m_sinceOsd.start();
    });
    QDBusConnection::sessionBus().registerObject(u"/org/kde/osdService"_s, this,
                                                 QDBusConnection::ExportScriptableSignals | QDBusConnection::ExportAllSlots);
    setupVolumeKeys();
    setupIslandKey();

    m_capture = new CaptureWatcher(this);
    connect(m_capture, &CaptureWatcher::changed, this, &IslandService::captureChanged);
    m_powerWatcher = KConfigWatcher::create(KSharedConfig::openConfig(u"powerdevilrc"_s));
    connect(m_powerWatcher.data(), &KConfigWatcher::configChanged, this, &IslandService::readLowBatteryLevel);
    readLowBatteryLevel();

    auto context = PulseAudioQt::Context::instance();
    connect(context, &PulseAudioQt::Context::sourceOutputAdded, this, &IslandService::checkPrivacy);
    connect(context, &PulseAudioQt::Context::sourceOutputRemoved, this, &IslandService::checkPrivacy);
    connect(context->server(), &PulseAudioQt::Server::defaultSourceChanged, this, &IslandService::watchSource);
    watchSource();
    // Cameras: the device files are watched and the processes scanned off
    // this thread (camerawatcher.h, F54).
    m_camera = new CameraWatcher(this);
    connect(m_camera, &CameraWatcher::changed, this, &IslandService::checkPrivacy);
    // A recording stream that pauses or resumes (corked) has no signal of
    // its own: the sound server's state, already in memory, is read again
    // every few seconds. Nothing here touches the disk.
    m_privacyTimer->setInterval(3000);
    connect(m_privacyTimer, &QTimer::timeout, this, &IslandService::checkPrivacy);
    m_privacyTimer->start();
    checkPrivacy();
}

bool IslandService::microphoneInUse() const
{
    return m_microphoneInUse;
}

bool IslandService::microphoneByScreenRecording() const
{
    return m_microphoneByScreenRecording;
}

void IslandService::setScreenRecorder(ScreenRecorder *recorder)
{
    m_screenRecorder = recorder;
}

CaptureWatcher *IslandService::captureWatcher() const
{
    return m_capture;
}

QString IslandService::defaultMicrophone() const
{
    const auto server = PulseAudioQt::Context::instance()->server();
    const PulseAudioQt::Source *source = server ? server->defaultSource() : nullptr;
    // With no microphone the default can be what an output plays, which
    // must never be recorded as the microphone.
    return source && !source->name().endsWith(u".monitor"_s) ? source->name() : QString();
}

bool IslandService::cameraInUse() const
{
    return m_cameraInUse;
}

QString IslandService::recordingApp() const
{
    return m_recordingApp;
}

int IslandService::recordingPid() const
{
    return m_recordingPid;
}

qint64 IslandService::recordingSince() const
{
    return m_recordingSince;
}

bool IslandService::microphoneMuted() const
{
    return m_microphoneMuted;
}

QString IslandService::cameraApp() const
{
    return m_cameraApp;
}

bool IslandService::screenRecording() const
{
    return m_capture->recording();
}

qint64 IslandService::screenRecordingSince() const
{
    return m_capture->recordingSince();
}

QString IslandService::screenSharingText() const
{
    return m_capture->sharingText();
}

int IslandService::lowBatteryLevel() const
{
    return m_lowBatteryLevel;
}

void IslandService::readLowBatteryLevel()
{
    // PowerDevil 6.3: powerdevilrc, [BatteryManagement], BatteryLowLevel,
    // 10 when not set.
    const int level = m_powerWatcher->config()->group(u"BatteryManagement"_s).readEntry("BatteryLowLevel", 10);
    if (level != m_lowBatteryLevel) {
        m_lowBatteryLevel = level;
        Q_EMIT lowBatteryLevelChanged();
    }
}

void IslandService::stopScreenRecording()
{
    if (m_screenRecorder) {
        m_screenRecorder->stop();
    } else {
        m_capture->stopRecording();
    }
}

void IslandService::announceBluetoothDevice(const QString &address)
{
    Q_EMIT bluetoothDeviceConnected(address);
}

void IslandService::announceCharging()
{
    Q_EMIT chargingStarted();
}

void IslandService::announce(const QString &icon, const QString &text)
{
    if (m_sinceOsd.isValid() && m_sinceOsd.elapsed() < 1500) {
        return;
    }
    Q_EMIT osdText(icon, text);
}

// The mute state of the default microphone, followed as it changes. A
// source is connected once (the old code asked for a unique connection with
// a lambda, which Qt refuses).
void IslandService::watchSource()
{
    auto server = PulseAudioQt::Context::instance()->server();
    PulseAudioQt::Source *source = server ? server->defaultSource() : nullptr;
    if (source && source != m_watchedSource) {
        m_watchedSource = source;
        connect(source, &PulseAudioQt::Source::mutedChanged, this, &IslandService::updateMicrophoneMuted);
    }
    updateMicrophoneMuted();
}

void IslandService::updateMicrophoneMuted()
{
    auto server = PulseAudioQt::Context::instance()->server();
    const PulseAudioQt::Source *source = server ? server->defaultSource() : nullptr;
    const bool muted = source && source->isMuted();
    if (muted != m_microphoneMuted) {
        m_microphoneMuted = muted;
        Q_EMIT microphoneMutedChanged();
    }
}

void IslandService::checkPrivacy()
{
    // A recording stream of another program (the shell's own level meters
    // are excluded).
    bool microphone = false;
    QString recordingApp;
    int recordingPid = 0;
    // The screen recording's own streams, told apart by its process.
    const qint64 soundPid = m_screenRecorder ? m_screenRecorder->soundProcessId() : 0;
    bool ownMicrophone = false;
    int ownMicrophonePid = 0;
    const auto outputs = PulseAudioQt::Context::instance()->sourceOutputs();
    for (const PulseAudioQt::SourceOutput *output : outputs) {
        const PulseAudioQt::Client *client = output->client();
        const QString name = client ? client->name() : QString();
        if (name != QCoreApplication::applicationName() && !output->isVirtualStream() && !output->isCorked()) {
            // PipeWire's and PulseAudio's client property.
            const int pid = client ? client->properties().value(u"application.process.id"_s).toString().toInt() : 0;
            if (soundPid > 0 && pid == soundPid) {
                // What the computer plays is not the microphone.
                if (name != ScreenRecorder::systemSoundClientName()) {
                    ownMicrophone = true;
                    ownMicrophonePid = pid;
                }
                continue;
            }
            microphone = true;
            recordingApp = name;
            recordingPid = pid;
            break;
        }
    }
    const bool byScreenRecording = ownMicrophone && !microphone;
    if (byScreenRecording) {
        microphone = true;
        recordingApp = ScreenRecorder::microphoneClientName();
        recordingPid = ownMicrophonePid;
    }

    // The camera, as last found by its watcher (the scan of the processes
    // runs off this thread, only when a camera is opened or closed).
    const CameraWatcher::Holder holder = m_camera->holder();
    const bool camera = holder.inUse;
    QString cameraApp;
    if (holder.pid > 0) {
        // The name is looked up once for as long as the same program holds
        // the camera.
        if (holder.program != m_cameraProgram) {
            m_cameraProgram = holder.program;
            m_cameraProgramName = applicationOfProcess(holder.pid, holder.program);
        }
        cameraApp = m_cameraProgramName;
    }

    if (microphone != m_microphoneInUse || camera != m_cameraInUse || cameraApp != m_cameraApp || recordingApp != m_recordingApp
        || recordingPid != m_recordingPid || byScreenRecording != m_microphoneByScreenRecording) {
        if (microphone && !m_microphoneInUse) {
            m_recordingSince = QDateTime::currentMSecsSinceEpoch();
        } else if (!microphone) {
            m_recordingSince = 0;
        }
        m_microphoneInUse = microphone;
        m_microphoneByScreenRecording = byScreenRecording;
        m_cameraInUse = camera;
        m_cameraApp = cameraApp;
        m_recordingApp = recordingApp;
        m_recordingPid = recordingPid;
        Q_EMIT privacyChanged();
    }
}

void IslandService::setupVolumeKeys()
{
    struct Key {
        const char *id;
        KLocalizedString text;
        QList<QKeySequence> keys;
        std::function<void()> run;
    };
    const QList<Key> keys = {
        {"increase_volume", ki18nc("@action global shortcut", "Increase Volume"), {QKeySequence(Qt::Key_VolumeUp)}, [this] { changeVolume(volumeStep); }},
        {"decrease_volume", ki18nc("@action global shortcut", "Decrease Volume"), {QKeySequence(Qt::Key_VolumeDown)}, [this] { changeVolume(-volumeStep); }},
        {"increase_volume_small", ki18nc("@action global shortcut", "Increase Volume by 1%"), {QKeySequence(Qt::SHIFT | Qt::Key_VolumeUp)}, [this] { changeVolume(1); }},
        {"decrease_volume_small", ki18nc("@action global shortcut", "Decrease Volume by 1%"), {QKeySequence(Qt::SHIFT | Qt::Key_VolumeDown)}, [this] { changeVolume(-1); }},
        {"mute", ki18nc("@action global shortcut", "Mute"), {QKeySequence(Qt::Key_VolumeMute)}, [this] { toggleMute(); }},
        {"increase_microphone_volume", ki18nc("@action global shortcut", "Increase Microphone Volume"), {QKeySequence(Qt::Key_MicVolumeUp)}, [this] { changeMicrophoneVolume(volumeStep); }},
        {"decrease_microphone_volume", ki18nc("@action global shortcut", "Decrease Microphone Volume"), {QKeySequence(Qt::Key_MicVolumeDown)}, [this] { changeMicrophoneVolume(-volumeStep); }},
        {"mic_mute", ki18nc("@action global shortcut", "Mute Microphone"), {QKeySequence(Qt::Key_MicMute), QKeySequence(Qt::META | Qt::Key_VolumeMute)}, [this] { toggleMicrophoneMute(); }},
    };
    for (const Key &key : keys) {
        auto action = new QAction(this);
        action->setObjectName(QString::fromLatin1(key.id));
        action->setText(key.text.toString());
        // The component of Plasma's audio applet, so existing user
        // shortcuts apply.
        action->setProperty("componentName", u"kmix"_s);
        action->setProperty("componentDisplayName", i18nc("@title global shortcut component", "Audio Volume"));
        KGlobalAccel::self()->setDefaultShortcut(action, key.keys);
        KGlobalAccel::self()->setShortcut(action, key.keys);
        connect(action, &QAction::triggered, this, key.run);
    }
}

// The Activity Island from the keyboard (ADR-0498): Meta+Alt+I opens and
// closes it, with the focus on its first control. Neither KWin 6.3.6 nor
// plasma-workspace 6.3.6 nor our shortcut schemes use the keys.
void IslandService::setupIslandKey()
{
    auto action = new QAction(this);
    action->setObjectName(u"toggle_activity_island"_s);
    action->setText(i18nc("@action global shortcut", "Show Live Activities"));
    const QList<QKeySequence> keys{QKeySequence(Qt::META | Qt::ALT | Qt::Key_I)};
    KGlobalAccel::self()->setDefaultShortcut(action, keys);
    KGlobalAccel::self()->setShortcut(action, keys);
    connect(action, &QAction::triggered, this, &IslandService::islandToggleRequested);
}

void IslandService::changeVolume(int step)
{
    auto sink = PulseAudioQt::Context::instance()->server()->defaultSink();
    if (!sink) {
        return;
    }
    const int percent = qBound(0, percentOf(sink->volume()) + step, 100);
    sink->setVolume(volumeOf(percent));
    if (sink->isMuted() && step > 0) {
        sink->setMuted(false);
    }
    volumeChanged(percent, 100);
}

void IslandService::toggleMute()
{
    auto sink = PulseAudioQt::Context::instance()->server()->defaultSink();
    if (!sink) {
        return;
    }
    // What was asked for: the sound server answers later, and reading the
    // state back at once gave the old one, so the screen said the opposite.
    const bool muted = !sink->isMuted();
    sink->setMuted(muted);
    volumeChanged(muted ? 0 : percentOf(sink->volume()), 100);
}

void IslandService::changeMicrophoneVolume(int step)
{
    auto source = PulseAudioQt::Context::instance()->server()->defaultSource();
    if (!source) {
        return;
    }
    const int percent = qBound(0, percentOf(source->volume()) + step, 100);
    source->setVolume(volumeOf(percent));
    microphoneVolumeChanged(percent);
}

void IslandService::toggleMicrophoneMute()
{
    auto source = PulseAudioQt::Context::instance()->server()->defaultSource();
    if (!source) {
        return;
    }
    // As for the volume: say what was asked for, not the old state.
    const bool muted = !source->isMuted();
    source->setMuted(muted);
    Q_EMIT osdText(muted ? u"microphone-sensitivity-muted-symbolic"_s : u"microphone-sensitivity-high-symbolic"_s,
                   muted ? i18nc("@info:status", "Microphone muted") : i18nc("@info:status", "Microphone on"));
}

void IslandService::brightnessChanged(int percent)
{
    Q_EMIT osdProgress(u"display-brightness-symbolic"_s, percent, 100, QString());
}

void IslandService::screenBrightnessChanged(int percent, const QString &, const QString &displayLabel, int, const QRect &)
{
    Q_EMIT osdProgress(u"display-brightness-symbolic"_s, percent, 100, displayLabel);
}

void IslandService::keyboardBrightnessChanged(int percent)
{
    Q_EMIT osdProgress(u"input-keyboard-brightness-symbolic"_s, percent, 100, QString());
}

void IslandService::volumeChanged(int percent)
{
    volumeChanged(percent, 100);
}

void IslandService::volumeChanged(int percent, int maximumPercent)
{
    const QString icon = percent <= 0 ? u"audio-volume-muted-symbolic"_s
        : percent < 34                 ? u"audio-volume-low-symbolic"_s
        : percent < 67                 ? u"audio-volume-medium-symbolic"_s
                                       : u"audio-volume-high-symbolic"_s;
    Q_EMIT osdProgress(icon, percent, maximumPercent, QString());
}

void IslandService::microphoneVolumeChanged(int percent)
{
    Q_EMIT osdProgress(percent <= 0 ? u"microphone-sensitivity-muted-symbolic"_s : u"microphone-sensitivity-high-symbolic"_s, percent, 100, QString());
}

void IslandService::mediaPlayerVolumeChanged(int percent, const QString &playerName, const QString &playerIconName)
{
    Q_EMIT osdProgress(playerIconName.isEmpty() ? u"audio-volume-high-symbolic"_s : playerIconName, percent, 100, playerName);
}

void IslandService::kbdLayoutChanged(const QString &layoutName)
{
    Q_EMIT osdText(u"input-keyboard-symbolic"_s, layoutName);
}

void IslandService::virtualDesktopChanged(const QString &currentVirtualDesktopName)
{
    Q_EMIT osdText(u"virtual-desktops-symbolic"_s, currentVirtualDesktopName);
}

void IslandService::touchpadEnabledChanged(bool touchpadEnabled)
{
    Q_EMIT osdText(touchpadEnabled ? u"input-touchpad-on-symbolic"_s : u"input-touchpad-off-symbolic"_s,
                   touchpadEnabled ? i18nc("@info:status", "Touchpad on") : i18nc("@info:status", "Touchpad off"));
}

void IslandService::wifiEnabledChanged(bool wifiEnabled)
{
    Q_EMIT osdText(wifiEnabled ? u"network-wireless-on-symbolic"_s : u"network-wireless-off-symbolic"_s,
                   wifiEnabled ? i18nc("@info:status", "Wi-Fi on") : i18nc("@info:status", "Wi-Fi off"));
}

void IslandService::bluetoothEnabledChanged(bool bluetoothEnabled)
{
    Q_EMIT osdText(bluetoothEnabled ? u"@DISTRO_ID@-bluetooth-symbolic"_s : u"@DISTRO_ID@-bluetooth-off-symbolic"_s,
                   bluetoothEnabled ? i18nc("@info:status", "Bluetooth on") : i18nc("@info:status", "Bluetooth off"));
}

void IslandService::wwanEnabledChanged(bool wwanEnabled)
{
    Q_EMIT osdText(wwanEnabled ? u"network-mobile-on-symbolic"_s : u"network-mobile-off-symbolic"_s,
                   wwanEnabled ? i18nc("@info:status", "Mobile network on") : i18nc("@info:status", "Mobile network off"));
}

void IslandService::virtualKeyboardEnabledChanged(bool virtualKeyboardEnabled)
{
    Q_EMIT osdText(u"input-keyboard-virtual-symbolic"_s,
                   virtualKeyboardEnabled ? i18nc("@info:status", "On-screen keyboard on") : i18nc("@info:status", "On-screen keyboard off"));
}

void IslandService::powerManagementInhibitedChanged(bool inhibited)
{
    Q_EMIT osdText(u"system-suspend-inhibited-symbolic"_s,
                   inhibited ? i18nc("@info:status", "Sleep and screen locking blocked") : i18nc("@info:status", "Sleep and screen locking allowed"));
}

void IslandService::powerProfileChanged(const QString &profile)
{
    const QString text = profile == u"power-saver"_s ? i18nc("@info:status power profile", "Power saver")
        : profile == u"performance"_s                ? i18nc("@info:status power profile", "Performance")
                                                     : i18nc("@info:status power profile", "Balanced");
    Q_EMIT osdText(u"battery-profile-performance-symbolic"_s, text);
}

void IslandService::showText(const QString &icon, const QString &text)
{
    Q_EMIT osdText(icon, text);
}
