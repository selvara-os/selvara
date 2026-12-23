// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The installer's look (ADR-0257): the same colours, radii, spacing and
// type as the rest of @DISTRO_NAME@ (the design tokens), dark, with the
// accent colour of the session.
pragma Singleton
import QtQuick
import io.calamares.core 1.0
import org.@DISTRO_ID@.design
import "i18n.js" as T

QtObject {
    // From the @DISTRO_NAME@ design tokens; the installer is always dark.
    readonly property color window: Tokens.preview.contentDark
    readonly property color sidebar: Qt.darker(Tokens.preview.contentDark, 1.18)
    readonly property color surface: Tokens.color.control
    readonly property color surfaceHover: Tokens.color.controlHover
    readonly property color border: Tokens.color.border
    readonly property color text: Tokens.color.text
    readonly property color textSecondary: Tokens.color.textSecondary
    readonly property color textTertiary: Tokens.color.textTertiary
    readonly property color selection: Tokens.color.selectionTint
    readonly property color accent: Tokens.color.accent
    readonly property color accentHover: Qt.lighter(Tokens.color.accent, 1.12)
    readonly property color textOnAccent: Tokens.textOn(Tokens.color.accent)
    readonly property color destructive: Tokens.color.destructive
    readonly property color destructiveText: Tokens.color.destructiveText
    // The colours the Disk page tells the parts of a disk apart with.
    readonly property var accents: Tokens.accents
    readonly property color warning: Tokens.color.warning

    readonly property string font: Tokens.font.family
    // Technical values: sizes and the like (ADR-0372).
    readonly property string dataFont: Tokens.font.data
    readonly property var tabular: Tokens.font.tabular
    readonly property int body: Tokens.font.body
    readonly property int headline: Tokens.font.headline
    readonly property int title: Tokens.font.title + 2
    readonly property int largeTitle: Tokens.font.largeTitle + 2

    readonly property int radiusS: Tokens.radius.s
    readonly property int radiusM: Tokens.radius.m
    readonly property int radiusL: Tokens.radius.l

    readonly property int spacingS: Tokens.spacing.s
    readonly property int spacingM: Tokens.spacing.m
    readonly property int spacingL: Tokens.spacing.l
    readonly property int spacingXL: Tokens.spacing.xl
    readonly property int spacingXXL: Tokens.spacing.xxl

    // The motion tokens: they follow the animation level the user chose
    // (Reduce motion included), like every other @DISTRO_NAME@ app.
    readonly property int fast: Tokens.motion.fast
    readonly property int normal: Tokens.motion.normal
    readonly property int slow: Tokens.motion.slow
    readonly property int easing: Tokens.motion.easing
    readonly property int easingEmphasized: Tokens.motion.easingEmphasized

    // The language chosen on the first page; Calamares keeps it in its
    // global storage (localeConf.LANG).
    function locale() {
        var conf = Global.value("localeConf");
        return (conf && conf.LANG) ? conf.LANG : Qt.locale().name;
    }
    function tr(key) {
        return T.tr(key, locale());
    }
}
