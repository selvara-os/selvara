/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "pacedwrite.h"

#include <QDBusInterface>
#include <QDBusServiceWatcher>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QUrl>
#include <QVariantList>

namespace PulseAudioQt
{
class Device;
class Sink;
class Source;
}

// Output volume of the default audio sink, through PulseAudioQt (works with
// PipeWire's PulseAudio server).
class AudioControl : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(int volume READ volume WRITE setVolume NOTIFY changed)
    Q_PROPERTY(bool muted READ muted WRITE setMuted NOTIFY changed)
    // The output devices: maps with "name" (as people say it: "Speakers",
    // "HDMI / monitor"; AudioDeviceNames), "id" (the server's index),
    // "current", "icon" (a symbolic icon), "kind" (audiodevicenames.h),
    // "muted", "volume" (percent) and "note" (empty, or "Muted" or
    // "Quiet: 6%").
    Q_PROPERTY(QVariantList outputs READ outputs NOTIFY outputsChanged)
    // The input devices (microphones; not the monitors of outputs), the same
    // maps. The level of the one in use is inputVolume.
    Q_PROPERTY(QVariantList inputs READ inputs NOTIFY inputsChanged)
    Q_PROPERTY(bool inputAvailable READ inputAvailable NOTIFY inputsChanged)
    Q_PROPERTY(int inputVolume READ inputVolume WRITE setInputVolume NOTIFY inputsChanged)
    Q_PROPERTY(bool inputMuted READ inputMuted WRITE setInputMuted NOTIFY inputsChanged)

public:
    explicit AudioControl(QObject *parent = nullptr);

    QVariantList outputs() const;
    // Sends sound to the output with this id.
    Q_INVOKABLE void setOutput(int id);

    QVariantList inputs() const;
    // Records from the input with this id.
    Q_INVOKABLE void setInput(int id);
    bool inputAvailable() const;
    int inputVolume() const;
    void setInputVolume(int percent);
    bool inputMuted() const;
    void setInputMuted(bool muted);

    bool available() const;
    // 0 to 100 percent of the normal volume.
    int volume() const;
    void setVolume(int percent);
    bool muted() const;
    void setMuted(bool muted);

Q_SIGNALS:
    void changed();
    void outputsChanged();
    void inputsChanged();

private:
    void attachSink();
    void attachSource();
    void writeVolume(int percent);
    void writeInputVolume(int percent);
    // Every device that comes tells when its level, mute, name or plug
    // changes; the lists are told once for all that happens in a moment.
    void watch(PulseAudioQt::Device *device, bool input);
    QVariantList devices(bool input) const;
    void scheduleOutputs();
    void scheduleInputs();

    QPointer<PulseAudioQt::Sink> m_sink;
    QPointer<PulseAudioQt::Source> m_source;
    // A dragged slider writes through this (pacedwrite.h).
    PacedWrite m_paced;
    PacedWrite m_inputPaced;
    QTimer m_outputsSoon;
    QTimer m_inputsSoon;
};

// Brightness of the first display that powerdevil can control
// (org.kde.ScreenBrightness).
class BrightnessControl : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(int brightness READ brightness WRITE setBrightness NOTIFY changed)

public:
    explicit BrightnessControl(QObject *parent = nullptr);

    bool available() const;
    // 0 to 100 percent.
    int brightness() const;
    void setBrightness(int percent);

Q_SIGNALS:
    void changed();

private Q_SLOTS:
    void onBrightnessChanged(const QString &display, int value, const QString &source, const QString &context);
    void refresh();

private:
    // powerdevil may start after the shell.
    QDBusServiceWatcher m_watcher;
    QString m_displayPath;
    int m_value = 0;
    int m_max = 0;
    int m_generation = 0;
};
