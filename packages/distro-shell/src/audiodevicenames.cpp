/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "audiodevicenames.h"

#include <KLocalizedString>

#include <QHash>
#include <QRegularExpression>

using namespace Qt::StringLiterals;

namespace AudioDeviceNames
{
namespace
{
using Pattern = QRegularExpression;

const Pattern &hdmiWords()
{
    static const Pattern pattern(u"\\b(hdmi|displayport|display port)\\b"_s, Pattern::CaseInsensitiveOption);
    return pattern;
}

const Pattern &usbWords()
{
    static const Pattern pattern(u"(^|[^a-z])usb([^a-z]|$)"_s, Pattern::CaseInsensitiveOption);
    return pattern;
}

const Pattern &digitalWords()
{
    static const Pattern pattern(u"\\b(s/?pdif|digital)\\b"_s, Pattern::CaseInsensitiveOption);
    return pattern;
}

// The words of the sound server that mean nothing to a person.
const Pattern &jargonWords()
{
    static const Pattern pattern(u"\\([^)]*\\)|\\b(analog|digital|stereo|mono|duplex|output|input|surround\\s*[0-9](\\.[0-9])?)\\b"_s,
                                 Pattern::CaseInsensitiveOption);
    return pattern;
}

QString cleaned(const QString &description)
{
    QString text = description;
    text.remove(jargonWords());
    return text.simplified();
}

bool contains(const QString &text, const char *word)
{
    return text.contains(QLatin1StringView(word), Qt::CaseInsensitive);
}

QString speakers()
{
    return i18nc("@item a sound device", "Speakers");
}

Described make(const QString &name, Kind kind, const QString &icon)
{
    return {name, kind, icon};
}
}

QString kindId(Kind kind)
{
    switch (kind) {
    case Kind::Speakers: return u"speakers"_s;
    case Kind::Headphones: return u"headphones"_s;
    case Kind::Headset: return u"headset"_s;
    case Kind::Hdmi: return u"hdmi"_s;
    case Kind::Usb: return u"usb"_s;
    case Kind::Bluetooth: return u"bluetooth"_s;
    case Kind::Digital: return u"digital"_s;
    case Kind::Line: return u"line"_s;
    case Kind::Tv: return u"tv"_s;
    case Kind::Webcam: return u"webcam"_s;
    case Kind::Microphone: return u"microphone"_s;
    case Kind::Other: break;
    }
    return u"other"_s;
}

Described describe(const Device &device)
{
    const QString ff = device.formFactor.toLower();
    const QString port = device.portType.toLower();
    const QString all = device.name + u' ' + device.description + u' ' + device.portName + u' ' + device.portDescription;
    const QString micIcon = u"audio-input-microphone-symbolic"_s;
    const QString cardIcon = u"audio-card-symbolic"_s;

    const bool headsetLike = ff == u"headset"_s || port == u"headset"_s || contains(all, "headset");
    const bool headphoneLike = ff == u"headphone"_s || port == u"headphones"_s || contains(all, "headphone");

    // A Bluetooth device keeps the name its owner gave it.
    if (device.bus == u"bluetooth"_s || device.api.startsWith(u"bluez"_s) || device.name.startsWith(u"bluez_"_s)) {
        const QString own = cleaned(device.description);
        const QString name = own.isEmpty() ? i18nc("@item a sound device", "Bluetooth audio") : own;
        // The rune of the shell's own Bluetooth symbol (data/icons), as in
        // the Bluetooth page and the status capsule.
        const QString icon = device.input ? micIcon : headsetLike ? u"audio-headset-symbolic"_s : headphoneLike ? u"audio-headphones-symbolic"_s : u"@DISTRO_ID@-bluetooth-symbolic"_s;
        return make(name, Kind::Bluetooth, icon);
    }
    if (!device.input && (port == u"hdmi"_s || hdmiWords().match(all).hasMatch())) {
        return make(i18nc("@item a sound device: the sound goes to a monitor or TV over HDMI or DisplayPort", "HDMI / monitor"), Kind::Hdmi, u"video-display-symbolic"_s);
    }
    if (device.bus == u"usb"_s || port == u"usb"_s || device.name.contains(u"usb-"_s) || device.name.contains(u".usb"_s) || usbWords().match(device.description).hasMatch()) {
        if (device.input) {
            return make(ff == u"webcam"_s ? i18nc("@item a sound device", "Webcam microphone") : i18nc("@item a sound device", "USB microphone"), Kind::Usb, micIcon);
        }
        const QString name = headsetLike ? i18nc("@item a sound device", "USB headset")
            : headphoneLike              ? i18nc("@item a sound device", "USB headphones")
            : ff == u"speaker"_s         ? i18nc("@item a sound device", "USB speakers")
                                         : i18nc("@item a sound device", "USB audio");
        return make(name, Kind::Usb, headsetLike ? u"audio-headset-symbolic"_s : headphoneLike ? u"audio-headphones-symbolic"_s : cardIcon);
    }
    if (ff == u"tv"_s || port == u"tv"_s) {
        return make(i18nc("@item a sound device", "TV"), Kind::Tv, u"tv-symbolic"_s);
    }
    if (headsetLike) {
        return make(device.input ? i18nc("@item a sound device", "Headset microphone") : i18nc("@item a sound device", "Headset"), Kind::Headset, device.input ? micIcon : u"audio-headset-symbolic"_s);
    }
    if (headphoneLike) {
        return device.input ? make(i18nc("@item a sound device", "Headset microphone"), Kind::Headset, micIcon)
                            : make(i18nc("@item a sound device", "Headphones"), Kind::Headphones, u"audio-headphones-symbolic"_s);
    }
    if (device.input) {
        if (ff == u"webcam"_s || contains(all, "webcam")) {
            return make(i18nc("@item a sound device", "Webcam microphone"), Kind::Webcam, u"camera-web-symbolic"_s);
        }
        if (port == u"line"_s || contains(all, "line-in") || contains(all, "line in")) {
            return make(i18nc("@item a sound device", "Line in"), Kind::Line, micIcon);
        }
        const bool builtIn = ff == u"internal"_s || contains(all, "built-in") || contains(all, "internal");
        return make(builtIn ? i18nc("@item a sound device", "Built-in microphone") : i18nc("@item a sound device", "Microphone"), Kind::Microphone, micIcon);
    }
    if (ff == u"speaker"_s || ff == u"internal"_s || port == u"speaker"_s || contains(all, "speaker")) {
        return make(speakers(), Kind::Speakers, u"audio-speakers-symbolic"_s);
    }
    if (port == u"line"_s || contains(all, "line-out") || contains(all, "line out")) {
        return make(i18nc("@item a sound device", "Line out"), Kind::Line, cardIcon);
    }
    if (port == u"spdif"_s || digitalWords().match(all).hasMatch()) {
        return make(i18nc("@item a sound device", "Digital audio"), Kind::Digital, cardIcon);
    }
    if (contains(all, "analog")) {
        return make(speakers(), Kind::Speakers, u"audio-speakers-symbolic"_s);
    }
    const QString own = cleaned(device.description);
    return make(own.isEmpty() ? i18nc("@item a sound device", "Sound output") : own, Kind::Other, cardIcon);
}

QStringList uniqueNames(const QStringList &names)
{
    QHash<QString, int> seen;
    QStringList result;
    for (const QString &name : names) {
        const int count = ++seen[name];
        result.append(count == 1 ? name : i18nc("@item a sound device named like another one, %1 the name, %2 its number", "%1 %2", name, count));
    }
    return result;
}

bool needsNote(bool muted, int percent)
{
    return muted || percent <= lowPercent;
}

QString levelNote(bool muted, int percent)
{
    if (muted) {
        return i18nc("@info:status a sound device that is turned off", "Muted");
    }
    if (percent <= lowPercent) {
        return i18nc("@info:status a sound device at a very low level, %1 is the level in percent", "Quiet: %1%", percent);
    }
    return {};
}
}
