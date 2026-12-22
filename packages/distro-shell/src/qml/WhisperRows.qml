/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

// The sound rows of the dock menu of an application that has sound to
// control (Whisper, ADR-0475): its volume as a slider, a Mute switch that
// leaves the menu open, and the group "Output" with one row for each
// device and "Automatic". They are the way to the same actions for a
// person with no wheel: the menu opens from the keyboard.
//
// state: { volume, muted, automatic, outputs: [{ id, name, current }] }
// actions: { setVolume(percent), toggleMute(), useAutomatic(), setOutput(id) }
QtObject {
    id: rows

    function build(state, actions) {
        const out = [
            { kind: "separator" },
            {
                kind: "slider",
                text: i18nc("@label:slider the volume of one application", "Volume"),
                iconName: state.muted ? "audio-volume-muted" : "audio-volume-high",
                value: state.volume,
                setValue: actions.setVolume,
            },
            {
                text: i18nc("@action:inmenu switch that silences one application", "Mute"),
                checkable: true,
                checked: state.muted,
                keepOpen: true,
                run: actions.toggleMute,
            },
        ];
        // With one device there is nothing to choose.
        if (state.outputs.length > 1) {
            const choices = [{
                text: i18nc("@item:inmenu the application's sound follows the main output", "Automatic"),
                checkable: true,
                checked: state.automatic,
                run: actions.useAutomatic,
            }];
            for (const device of state.outputs) {
                choices.push({
                    text: device.name,
                    checkable: true,
                    checked: device.current,
                    run: () => actions.setOutput(device.id),
                });
            }
            out.push({
                text: i18nc("@action:inmenu submenu of a dock icon, where the application's sound goes", "Output"),
                children: choices,
            });
        }
        return out;
    }
}
