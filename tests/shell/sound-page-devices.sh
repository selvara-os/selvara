#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The sound devices of the Sound page's pictures (ADR-0946), made in the
# private PipeWire of app-volume-shots.sh (AUDIO_SETUP): null nodes that
# carry what a real sound card tells the sound server (a description, a form
# factor, a bus), so that the names and symbols are the ones a computer
# would get. Nothing of the real session is touched: it runs only inside
# that session, where pw-cli and pactl talk to its own server.
#
# Usage: sound-page-devices.sh [typical|many|one]
#   typical  speakers, a monitor on HDMI stored muted at 6 percent, a USB sound
#            card, a Bluetooth headset; two microphones
#   many     the same plus a headphone jack, a second monitor, and a device
#            the naming rule does not know (the page scrolls)
#   one      only the speakers and one microphone
# The default output is the speakers (nullA), at 65 percent. Levels are set
# with a silent stream running into each device (see with_sink).
set -euo pipefail

set_name="${1:-typical}"

node() {
    # node NAME DESCRIPTION CLASS PROPERTIES...
    local name="$1" description="$2" class="$3"
    shift 3
    pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=${name} node.description=\"${description}\" media.class=${class} object.linger=true audio.position=[FL FR] $* }" > /dev/null
}

# nullA keeps the name app-volume-shots.sh reads its volume from.
node nullA "Built-in Audio Analog Stereo" Audio/Sink device.form-factor=internal device.bus=pci device.api=alsa
if [[ "${set_name}" != one ]]; then
    node alsa_output.pci-0000_01_00.1.hdmi-stereo-extra2 "Navi 31 HDMI/DP Audio Digital Stereo (HDMI 3)" Audio/Sink device.bus=pci device.api=alsa
    node alsa_output.usb-Razer_Razer_USB_Sound_Card-00.analog-stereo "Razer USB Sound Card Analog Stereo" Audio/Sink device.bus=usb device.api=alsa
    node bluez_output.38_18_4C_00_11_22.1 "WH-1000XM4" Audio/Sink device.form-factor=headphone device.bus=bluetooth device.api=bluez5
fi
if [[ "${set_name}" == many ]]; then
    node alsa_output.pci-0000_00_1f.3.analog-stereo-headphones "Family 17h/19h HD Audio Controller Analog Stereo" Audio/Sink device.form-factor=headphone device.bus=pci device.api=alsa
    node alsa_output.pci-0000_01_00.1.hdmi-stereo-extra1 "Navi 31 HDMI/DP Audio Digital Stereo (HDMI 2)" Audio/Sink device.bus=pci device.api=alsa
    node alsa_output.studio "Studio Interface Stereo (Pro)" Audio/Sink device.bus=pci device.api=alsa
fi

node alsa_input.pci-0000_00_1f.3.analog-stereo "Built-in Audio Analog Stereo" Audio/Source device.form-factor=internal device.bus=pci device.api=alsa
if [[ "${set_name}" != one ]]; then
    node alsa_input.usb-Blue_Yeti-00.mono-fallback "Blue Yeti Mono" Audio/Source device.bus=usb device.api=alsa
fi
sleep 1

pactl set-default-sink nullA
pactl set-default-source alsa_input.pci-0000_00_1f.3.analog-stereo

# A null node takes a volume or a mute only while a stream runs into it (a
# real card always does); what is set then stays after the stream has ended.
# So each output gets a silent stream for a moment.
with_sink() {
    # with_sink SINK COMMAND...: the commands run while a stream plays into SINK
    local sink="$1" player
    shift
    pacat -p --raw --rate=44100 --channels=2 --format=s16le --device="${sink}" /dev/zero &
    player=$!
    sleep 1.5
    "$@"
    sleep 0.5
    kill "${player}"
    wait "${player}" 2> /dev/null || true
}
with_source() {
    local source="$1" recorder
    shift
    parec --raw --rate=44100 --channels=2 --format=s16le --device="${source}" > /dev/null 2>&1 &
    recorder=$!
    sleep 1.5
    "$@" || true
    sleep 0.5
    kill "${recorder}"
    wait "${recorder}" 2> /dev/null || true
}
with_sink nullA pactl set-sink-volume nullA 65%
if [[ "${set_name}" != one ]]; then
    # The owner's monitor output was stored muted at 6 percent.
    hdmi=alsa_output.pci-0000_01_00.1.hdmi-stereo-extra2
    with_sink "${hdmi}" bash -c "pactl set-sink-volume ${hdmi} 6% && pactl set-sink-mute ${hdmi} 1"
    usb=alsa_output.usb-Razer_Razer_USB_Sound_Card-00.analog-stereo
    with_sink "${usb}" pactl set-sink-volume "${usb}" 80%
    with_sink bluez_output.38_18_4C_00_11_22.1 pactl set-sink-volume bluez_output.38_18_4C_00_11_22.1 55%
fi
# Best effort: a source takes a level only while it records.
with_source alsa_input.pci-0000_00_1f.3.analog-stereo pactl set-source-volume alsa_input.pci-0000_00_1f.3.analog-stereo 70%
if [[ "${set_name}" != one ]]; then
    with_source alsa_input.usb-Blue_Yeti-00.mono-fallback pactl set-source-volume alsa_input.usb-Blue_Yeti-00.mono-fallback 35%
fi
pactl list short sinks
pactl list short sources
