/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QPointer>
#include <QRect>
#include <QSharedPointer>

class CameraWatcher;
class CaptureWatcher;
class KConfigWatcher;
class QAction;
class QTimer;
class ScreenRecorder;

// Everything the island at the top of the screen shows besides media and transfers
// (ADR-0136):
// - the on-screen display requests other KDE components send to
//   org.kde.osdService on org.kde.plasmashell (PowerDevil for brightness,
//   KWin for virtual desktops, the keyboard daemon for layouts...), which
//   plasmashell would answer in a Plasma session;
// - the volume and microphone keys, under the same global shortcut
//   component as Plasma's audio applet ("kmix"), so the keys and the
//   user's shortcuts keep working without plasmashell;
// - the privacy indicators: an application is recording from a microphone,
//   or has a camera device open;
// - what the taskbar's live activity shows besides these: a screen
//   recording and what is shared (capturewatcher.h), the level at which the
//   battery counts as low, and the short events of the shell's own side (a
//   Bluetooth device connected, charging started).
class IslandService : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.osdService")
    Q_PROPERTY(bool microphoneInUse READ microphoneInUse NOTIFY privacyChanged)
    Q_PROPERTY(bool cameraInUse READ cameraInUse NOTIFY privacyChanged)
    // The program recording from the microphone, for the call activity of
    // the taskbar (its name as it gives it to the sound server, and its
    // process), and since when, in milliseconds since the epoch; empty and
    // 0 while nothing records.
    Q_PROPERTY(QString recordingApp READ recordingApp NOTIFY privacyChanged)
    Q_PROPERTY(int recordingPid READ recordingPid NOTIFY privacyChanged)
    Q_PROPERTY(qint64 recordingSince READ recordingSince NOTIFY privacyChanged)
    // The only one recording from the microphone is the shell's own screen
    // recording: the indicators show it, and it is not a call.
    Q_PROPERTY(bool microphoneByScreenRecording READ microphoneByScreenRecording NOTIFY privacyChanged)
    // The default microphone is muted.
    Q_PROPERTY(bool microphoneMuted READ microphoneMuted NOTIFY microphoneMutedChanged)
    // The program that has the camera open, by the name of its
    // application; empty while no camera is open and when only the media
    // server holds it, which does not say for whom.
    Q_PROPERTY(QString cameraApp READ cameraApp NOTIFY privacyChanged)
    // The screen is being recorded with Spectacle, and since when (0 when
    // the start was not seen).
    Q_PROPERTY(bool screenRecording READ screenRecording NOTIFY captureChanged)
    Q_PROPERTY(qint64 screenRecordingSince READ screenRecordingSince NOTIFY captureChanged)
    // The desktop portal's words about the screen being shared.
    Q_PROPERTY(QString screenSharingText READ screenSharingText NOTIFY captureChanged)
    // Powerdevil's low battery level, in percent.
    Q_PROPERTY(int lowBatteryLevel READ lowBatteryLevel NOTIFY lowBatteryLevelChanged)

public:
    explicit IslandService(QObject *parent = nullptr);

    bool microphoneInUse() const;
    bool cameraInUse() const;
    QString recordingApp() const;
    int recordingPid() const;
    qint64 recordingSince() const;
    bool microphoneByScreenRecording() const;
    bool microphoneMuted() const;
    QString cameraApp() const;
    bool screenRecording() const;
    qint64 screenRecordingSince() const;
    QString screenSharingText() const;
    int lowBatteryLevel() const;

    // Finishes the screen recording.
    Q_INVOKABLE void stopScreenRecording();
    // The screen recording of the capture bar (screenrecorder.h): its sound
    // ends with the stop, and its system audio is not a microphone.
    void setScreenRecorder(ScreenRecorder *recorder);
    CaptureWatcher *captureWatcher() const;
    // The sound server's name of the default microphone, empty with none.
    QString defaultMicrophone() const;
    // Short events for the taskbar's live activity (SystemEvents.qml).
    Q_INVOKABLE void announceBluetoothDevice(const QString &address);
    Q_INVOKABLE void announceCharging();

    // Mutes or unmutes the default microphone (the microphone key).
    Q_INVOKABLE void toggleMicrophoneMute();

public Q_SLOTS:
    // org.kde.osdService, as plasma-workspace 6.3 defines it.
    void brightnessChanged(int percent);
    void screenBrightnessChanged(int percent, const QString &displayId, const QString &displayLabel, int priority, const QRect &screenRect);
    void keyboardBrightnessChanged(int percent);
    void volumeChanged(int percent);
    void volumeChanged(int percent, int maximumPercent);
    void microphoneVolumeChanged(int percent);
    void mediaPlayerVolumeChanged(int percent, const QString &playerName, const QString &playerIconName);
    void kbdLayoutChanged(const QString &layoutName);
    void virtualDesktopChanged(const QString &currentVirtualDesktopName);
    void touchpadEnabledChanged(bool touchpadEnabled);
    void wifiEnabledChanged(bool wifiEnabled);
    void bluetoothEnabledChanged(bool bluetoothEnabled);
    void wwanEnabledChanged(bool wwanEnabled);
    void virtualKeyboardEnabledChanged(bool virtualKeyboardEnabled);
    void powerManagementInhibitedChanged(bool inhibited);
    void powerProfileChanged(const QString &profile);
    void showText(const QString &icon, const QString &text);

public:
    // A system switch changed from the shell's own side (Do Not Disturb,
    // Wi-Fi, Bluetooth, airplane mode, the theme): shown like an on-screen
    // display, unless the system just showed one itself (Plasma's services
    // announce some of them), so that one change never shows twice.
    Q_INVOKABLE void announce(const QString &icon, const QString &text);

Q_SIGNALS:
    // For the island: a value from 0 to maximum, or -1 for text only.
    Q_SCRIPTABLE void osdProgress(const QString &icon, int percent, int maximumPercent, const QString &additionalText);
    Q_SCRIPTABLE void osdText(const QString &icon, const QString &text);
    void privacyChanged();
    void microphoneMutedChanged();
    void captureChanged();
    void lowBatteryLevelChanged();
    void bluetoothDeviceConnected(const QString &address);
    void chargingStarted();
    // The island's keyboard shortcut was pressed.
    void islandToggleRequested();

private:
    void setupVolumeKeys();
    void setupIslandKey();
    void changeVolume(int step);
    void toggleMute();
    void changeMicrophoneVolume(int step);
    void checkPrivacy();
    void watchSource();
    void updateMicrophoneMuted();
    void readLowBatteryLevel();

    QTimer *m_privacyTimer;
    bool m_microphoneInUse = false;
    bool m_cameraInUse = false;
    QString m_recordingApp;
    int m_recordingPid = 0;
    qint64 m_recordingSince = 0;
    bool m_microphoneMuted = false;
    bool m_microphoneByScreenRecording = false;
    QPointer<ScreenRecorder> m_screenRecorder;
    QPointer<QObject> m_watchedSource;
    QElapsedTimer m_sinceOsd;
    QString m_cameraApp;
    // The program last seen with the camera, and its application's name.
    QString m_cameraProgram;
    QString m_cameraProgramName;
    CaptureWatcher *m_capture = nullptr;
    CameraWatcher *m_camera = nullptr;
    QSharedPointer<KConfigWatcher> m_powerWatcher;
    int m_lowBatteryLevel = 10;
};
