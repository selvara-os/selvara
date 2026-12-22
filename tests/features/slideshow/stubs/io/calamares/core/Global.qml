// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Calamares' global storage as the slideshow reads it: no language chosen
// (the test's own language is used) and the copying step.
pragma Singleton
import QtQuick

QtObject {
    function value(key) {
        return key === "installStep" ? "copy" : null;
    }
}
