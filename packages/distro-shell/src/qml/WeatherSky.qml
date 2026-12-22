/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

// The sky of a weather code, in words and as a picture of the theme: for the
// desktop's Weather widget and the taskbar's.
QtObject {
    // WMO weather code to a description and an icon of the theme.
    function describe(code) {
        if (code === 0) return { text: i18nc("@info weather", "Clear"), icon: "weather-clear" };
        if (code === 1) return { text: i18nc("@info weather", "Mostly clear"), icon: "weather-few-clouds" };
        if (code === 2) return { text: i18nc("@info weather", "Partly cloudy"), icon: "weather-few-clouds" };
        if (code === 3) return { text: i18nc("@info weather", "Cloudy"), icon: "weather-overcast" };
        if (code === 45 || code === 48) return { text: i18nc("@info weather", "Fog"), icon: "weather-fog" };
        if (code >= 51 && code <= 57) return { text: i18nc("@info weather", "Drizzle"), icon: "weather-showers-scattered" };
        if (code >= 61 && code <= 67) return { text: i18nc("@info weather", "Rain"), icon: "weather-showers" };
        if (code >= 71 && code <= 77) return { text: i18nc("@info weather", "Snow"), icon: "weather-snow" };
        if (code >= 80 && code <= 82) return { text: i18nc("@info weather", "Showers"), icon: "weather-showers" };
        if (code === 85 || code === 86) return { text: i18nc("@info weather", "Snow showers"), icon: "weather-snow-scattered" };
        if (code >= 95) return { text: i18nc("@info weather", "Thunderstorm"), icon: "weather-storm" };
        return { text: "", icon: "weather-none-available" };
    }
}
