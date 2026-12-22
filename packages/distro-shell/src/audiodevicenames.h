/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QString>
#include <QStringList>

// What a sound device is called and drawn as in the Control Center's Sound
// page (ADR-0946). The sound server names a device after its hardware and
// its mode ("Built-in Audio Digital Stereo (HDMI)", "Family 17h/19h HD Audio
// Controller Analog Stereo"); a person looks for "Speakers", "Headphones" or
// "HDMI / monitor". This is a rule on plain text, so it needs no sound
// server and is tested without one.
namespace AudioDeviceNames
{
enum class Kind {
    Speakers,
    Headphones,
    Headset,
    Hdmi,
    Usb,
    Bluetooth,
    Digital,
    Line,
    Tv,
    Webcam,
    Microphone,
    Other,
};

// What the sound server says about one device.
struct Device {
    // An input (a microphone) and not an output.
    bool input = false;
    // The server's own name ("alsa_output.pci-0000_00_1f.3.analog-stereo").
    QString name;
    // Its description ("Built-in Audio Analog Stereo").
    QString description;
    // "speaker", "headphone", "headset", "microphone", "webcam", "internal",
    // "tv" and so on; empty when unknown.
    QString formFactor;
    // "pci", "usb" or "bluetooth"; empty when unknown.
    QString bus;
    // "alsa" or "bluez5"; empty when unknown.
    QString api;
    // The plug in use: the server's name for it, its description, and its
    // kind in lower case ("headphones", "hdmi", "speaker", "mic", "usb").
    QString portName;
    QString portDescription;
    QString portType;
};

struct Described {
    // As people say it, translated.
    QString name;
    Kind kind = Kind::Other;
    // A symbolic icon every icon theme of the system has.
    QString icon;
};

Described describe(const Device &device);

// A short word for the kind ("speakers", "hdmi"), for the tests and for
// labels that must not be translated.
QString kindId(Kind kind);

// The names with a number after each repeat: two monitors on HDMI are
// "HDMI / monitor" and "HDMI / monitor 2", not the same words twice.
QStringList uniqueNames(const QStringList &names);

// At or below this a device is called quiet.
constexpr int lowPercent = 15;

// Whether a device needs a word next to it: muted, or very quiet.
bool needsNote(bool muted, int percent);

// "Muted" or "Quiet: 6%"; empty when the device is as it should be.
QString levelNote(bool muted, int percent);
}
