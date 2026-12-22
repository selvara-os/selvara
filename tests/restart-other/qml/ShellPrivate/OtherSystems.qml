// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick

// The shell's OtherSystems (src/othersystems.h) for the pictures: the
// systems are the program's arguments after "systems=" (id:name,...),
// none by default; nothing restarts.
QtObject {
    readonly property var systems: {
        for (const argument of Qt.application.arguments) {
            if (argument.startsWith("systems="))
                return argument.slice(8).split(",").filter(s => s.length > 0).map(s => ({ id: s.split(":")[0], kind: "windows", name: s.split(":")[1] }));
        }
        return [];
    }
    property bool busy: false
    signal restartRequested(string systemId, string name)
    signal restartFailed(string systemId, string name)
    function restartInto(id) {}
}
