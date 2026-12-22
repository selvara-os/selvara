# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-window-motion LANGUAGES CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui Quick Widgets)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config CoreAddons)
# KWin's effect interface (kwin-dev), which brings epoxy for the GL calls.
find_package(KWin REQUIRED)
find_package(KDecoration3 REQUIRED)

# The plugin's file name is the effect's name in kwinrc ([Plugins]
# @DISTRO_ID@_window_motionEnabled) and on KWin's D-Bus interface.
kcoreaddons_add_plugin(@DISTRO_ID@_window_motion
    SOURCES
        src/main.cpp
        src/windowmotion.cpp
        src/spring.cpp
    INSTALL_NAMESPACE "kwin/effects/plugins")

# The factory macro declares the plugin's QObject: moc has to look at it.
set_property(TARGET @DISTRO_ID@_window_motion APPEND PROPERTY
    AUTOMOC_MACRO_NAMES "KWIN_EFFECT_FACTORY_SUPPORTED")

qt_add_resources(@DISTRO_ID@_window_motion "shaders"
    PREFIX "/effects/@DISTRO_ID@-window-motion"
    BASE src/shaders
    FILES
        src/shaders/motion.frag
        src/shaders/motion_core.frag)

target_compile_definitions(@DISTRO_ID@_window_motion PRIVATE
    DISTRO_ID="@DISTRO_ID@")

target_link_libraries(@DISTRO_ID@_window_motion PRIVATE
    KWin::kwin
    KDecoration3::KDecoration
    Qt6::Core
    Qt6::Gui
    KF6::ConfigCore
    KF6::CoreAddons)

# The effect replaces KWin's scale and magic lamp only while this package
# is installed: its kwinrc comes first in the configuration path of the
# session (data/@DISTRO_ID@-window-motion.sh), so removing the package
# brings back the stock behaviour.
# A snapped window that cannot shrink to its place stays above the taskbar.
install(FILES snap-room/metadata.json DESTINATION ${KDE_INSTALL_DATADIR}/kwin/scripts/@DISTRO_ID@_snap_room)
install(FILES snap-room/contents/code/main.js DESTINATION ${KDE_INSTALL_DATADIR}/kwin/scripts/@DISTRO_ID@_snap_room/contents/code)
install(FILES data/kwinrc
        DESTINATION ${KDE_INSTALL_DATADIR}/@DISTRO_ID@/window-motion/xdg)
install(FILES data/@DISTRO_ID@-window-motion.sh
        DESTINATION ${KDE_INSTALL_SYSCONFDIR}/xdg/plasma-workspace/env)
