/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "audiodevicenames.h"

#include <QTest>

using namespace Qt::StringLiterals;
using namespace AudioDeviceNames;

// The names and symbols of sound devices in the Control Center's Sound page
// (ADR-0946): what the sound server says becomes what people say.
class AudioDeviceNamesTest : public QObject
{
    Q_OBJECT

    static Device output(const QString &description, const QString &name = {})
    {
        Device device;
        device.description = description;
        device.name = name;
        return device;
    }

    static Device input(const QString &description, const QString &name = {})
    {
        Device device = output(description, name);
        device.input = true;
        return device;
    }

private Q_SLOTS:
    void initTestCase()
    {
        // The words are tested in English whatever this computer speaks.
        qputenv("LANGUAGE", "C");
    }

    void theSpeakersOfAComputer()
    {
        const Described plain = describe(output(u"Built-in Audio Analog Stereo"_s, u"alsa_output.pci-0000_00_1f.3.analog-stereo"_s));
        QCOMPARE(plain.name, u"Speakers"_s);
        QCOMPARE(plain.kind, Kind::Speakers);
        QCOMPARE(plain.icon, u"audio-speakers-symbolic"_s);
        QCOMPARE(describe(output(u"Family 17h/19h/1ah HD Audio Controller Analog Stereo"_s)).name, u"Speakers"_s);
        Device speaker = output(u"Whatever"_s);
        speaker.formFactor = u"internal"_s;
        QCOMPARE(describe(speaker).kind, Kind::Speakers);
    }

    void headphonesFromThePlugOrTheFormFactor()
    {
        Device byPort = output(u"Built-in Audio Analog Stereo"_s);
        byPort.portType = u"headphones"_s;
        byPort.portDescription = u"Headphones"_s;
        const Described described = describe(byPort);
        QCOMPARE(described.name, u"Headphones"_s);
        QCOMPARE(described.kind, Kind::Headphones);
        QCOMPARE(described.icon, u"audio-headphones-symbolic"_s);
        Device byForm = output(u"Something Analog Stereo"_s);
        byForm.formFactor = u"headphone"_s;
        QCOMPARE(describe(byForm).kind, Kind::Headphones);
    }

    void aHeadsetIsNotJustHeadphones()
    {
        Device headset = output(u"Logitech Analog Stereo"_s);
        headset.formFactor = u"headset"_s;
        QCOMPARE(describe(headset).name, u"Headset"_s);
        QCOMPARE(describe(headset).icon, u"audio-headset-symbolic"_s);
        headset.input = true;
        QCOMPARE(describe(headset).name, u"Headset microphone"_s);
        QCOMPARE(describe(headset).icon, u"audio-input-microphone-symbolic"_s);
    }

    void hdmiAndDisplayPortAreAMonitor()
    {
        for (const QString &description : {u"Built-in Audio Digital Stereo (HDMI)"_s, u"Navi 31 HDMI/DP Audio Digital Stereo (HDMI 3)"_s,
                                           u"GA104 High Definition Audio Controller Digital Stereo (HDMI)"_s, u"Display Port Digital Stereo"_s}) {
            const Described described = describe(output(description));
            QVERIFY2(described.name == u"HDMI / monitor"_s, qPrintable(description));
            QCOMPARE(described.kind, Kind::Hdmi);
            QCOMPARE(described.icon, u"video-display-symbolic"_s);
        }
        // The server's own name is enough too.
        QCOMPARE(describe(output(u"Digital Stereo"_s, u"alsa_output.pci-0000_01_00.1.hdmi-stereo-extra1"_s)).kind, Kind::Hdmi);
        Device byPort = output(u"Digital Stereo"_s);
        byPort.portType = u"hdmi"_s;
        QCOMPARE(describe(byPort).kind, Kind::Hdmi);
    }

    void usbDevices()
    {
        Device usb = output(u"Razer USB Sound Card Analog Stereo"_s, u"alsa_output.usb-Razer_Razer_USB_Sound_Card-00.analog-stereo"_s);
        usb.bus = u"usb"_s;
        QCOMPARE(describe(usb).name, u"USB audio"_s);
        QCOMPARE(describe(usb).kind, Kind::Usb);
        usb.formFactor = u"headphone"_s;
        QCOMPARE(describe(usb).name, u"USB headphones"_s);
        usb.formFactor = u"headset"_s;
        QCOMPARE(describe(usb).name, u"USB headset"_s);
        // Without the bus, the name still says it.
        QCOMPARE(describe(output(u"Analog Stereo"_s, u"alsa_output.usb-Foo-00.analog-stereo"_s)).name, u"USB audio"_s);
        Device microphone = input(u"Blue Yeti Mono"_s, u"alsa_input.usb-Blue_Yeti-00.mono-fallback"_s);
        QCOMPARE(describe(microphone).name, u"USB microphone"_s);
    }

    void bluetoothKeepsTheNameOfTheDevice()
    {
        Device buds = output(u"WH-1000XM4"_s, u"bluez_output.38_18_4C_00_11_22.1"_s);
        buds.formFactor = u"headphone"_s;
        const Described described = describe(buds);
        QCOMPARE(described.name, u"WH-1000XM4"_s);
        QCOMPARE(described.kind, Kind::Bluetooth);
        QCOMPARE(described.icon, u"audio-headphones-symbolic"_s);
        Device speaker = output(u"JBL Flip 5"_s);
        speaker.api = u"bluez5"_s;
        QCOMPARE(describe(speaker).icon, u"@DISTRO_ID@-bluetooth-symbolic"_s);
        // A name that is only the mode of the link becomes a plain word.
        Device bare = output(u"Stereo"_s);
        bare.bus = u"bluetooth"_s;
        QCOMPARE(describe(bare).name, u"Bluetooth audio"_s);
    }

    void microphones()
    {
        QCOMPARE(describe(input(u"Built-in Audio Analog Stereo"_s)).name, u"Built-in microphone"_s);
        QCOMPARE(describe(input(u"Some Capture Card Analog Stereo"_s)).name, u"Microphone"_s);
        Device internal = input(u"Family 17h/19h HD Audio Controller Digital Microphone"_s);
        internal.formFactor = u"internal"_s;
        QCOMPARE(describe(internal).name, u"Built-in microphone"_s);
        QCOMPARE(describe(internal).kind, Kind::Microphone);
        Device camera = input(u"HD Webcam C910 Analog Stereo"_s);
        camera.formFactor = u"webcam"_s;
        QCOMPARE(describe(camera).name, u"Webcam microphone"_s);
        Device line = input(u"Built-in Audio Analog Stereo"_s);
        line.portType = u"line"_s;
        QCOMPARE(describe(line).name, u"Line in"_s);
    }

    void digitalAndLineOutputs()
    {
        Device spdif = output(u"Built-in Audio Digital Stereo (IEC958)"_s);
        spdif.portType = u"spdif"_s;
        QCOMPARE(describe(spdif).name, u"Digital audio"_s);
        Device line = output(u"Sound Card"_s);
        line.portType = u"line"_s;
        QCOMPARE(describe(line).name, u"Line out"_s);
    }

    void anUnknownDeviceLosesTheJargon()
    {
        QCOMPARE(describe(output(u"Studio Monitor 8 Pro"_s)).name, u"Studio Monitor 8 Pro"_s);
        QCOMPARE(describe(output(u"Studio Interface Stereo (Pro)"_s)).name, u"Studio Interface"_s);
        // Only jargon: a plain word instead of nothing.
        const Described bare = describe(output(u"Stereo (Duplex)"_s));
        QCOMPARE(bare.name, u"Sound output"_s);
        QCOMPARE(bare.kind, Kind::Other);
        QCOMPARE(bare.icon, u"audio-card-symbolic"_s);
        // No word of the server's list is left in a name.
        for (const QString &description : {u"Analog Stereo"_s, u"Digital Stereo (HDMI)"_s, u"Mono Output"_s, u"Surround 5.1 Input"_s}) {
            const QString name = describe(output(description)).name;
            for (const QString &jargon : {u"Analog"_s, u"Stereo"_s, u"Mono"_s, u"Surround"_s, u"Duplex"_s}) {
                QVERIFY2(!name.contains(jargon, Qt::CaseInsensitive), qPrintable(description + u" -> "_s + name));
            }
        }
    }

    void everyKindHasAnId()
    {
        QCOMPARE(kindId(Kind::Hdmi), u"hdmi"_s);
        QCOMPARE(kindId(Kind::Other), u"other"_s);
        QCOMPARE(kindId(Kind::Microphone), u"microphone"_s);
    }

    void repeatedNamesGetANumber()
    {
        QCOMPARE(uniqueNames({u"Speakers"_s, u"HDMI / monitor"_s, u"HDMI / monitor"_s, u"HDMI / monitor"_s, u"USB audio"_s}),
                 QStringList({u"Speakers"_s, u"HDMI / monitor"_s, u"HDMI / monitor 2"_s, u"HDMI / monitor 3"_s, u"USB audio"_s}));
        QVERIFY(uniqueNames({}).isEmpty());
    }

    void aNoteForMutedAndQuietDevices()
    {
        // The owner's HDMI output was stored muted at 6 percent.
        QCOMPARE(levelNote(true, 6), u"Muted"_s);
        QCOMPARE(levelNote(false, 6), u"Quiet: 6%"_s);
        QCOMPARE(levelNote(false, lowPercent), u"Quiet: 15%"_s);
        QVERIFY(levelNote(false, lowPercent + 1).isEmpty());
        QVERIFY(levelNote(false, 100).isEmpty());
        QVERIFY(needsNote(true, 80));
        QVERIFY(needsNote(false, 0));
        QVERIFY(!needsNote(false, 50));
    }
};

QTEST_GUILESS_MAIN(AudioDeviceNamesTest)
#include "audiodevicenamestest.moc"
