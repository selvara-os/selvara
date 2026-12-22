// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick

// The full names of our applications, as app-names gives them.
QtObject {
    function fullAppName(id, fallback) { return "Selvara " + fallback; }
}
