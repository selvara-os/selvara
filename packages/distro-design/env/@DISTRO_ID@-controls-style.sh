# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=sh
# Installed by @DISTRO_ID@-design (ADR-0350). Sourced by startplasma. Qt Quick
# applications (Kirigami ones such as the Store, Screenshot and System
# Monitor) take the @DISTRO_NAME@ controls style instead of the one KDE's
# platform theme would choose (Breeze's); what the style does not draw
# falls back to KDE's desktop style, which draws with the widget style,
# the @DISTRO_NAME@ Kvantum theme. An application that sets its own style
# keeps it.
export QT_QUICK_CONTROLS_STYLE=org.@DISTRO_ID@.controls
