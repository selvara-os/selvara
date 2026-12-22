# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-panorama LANGUAGES CXX)

# Debian trixie: ECM and KF 6.13, Qt 6.8.2, KWin 6.3.6.
find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(ECMQmlModule)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Qml)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config I18n)

# The appearance settings Panorama reads inside KWin (src/panoramasettings.h).
ecm_add_qml_module(@DISTRO_ID@panorama URI "org.@DISTRO_ID@.panorama" VERSION 1.0 GENERATE_PLUGIN_SOURCE)
target_sources(@DISTRO_ID@panorama PRIVATE src/panoramasettings.cpp src/panoramasettings.h)
target_include_directories(@DISTRO_ID@panorama PRIVATE src)
target_link_libraries(@DISTRO_ID@panorama PRIVATE Qt6::Core Qt6::Gui Qt6::Qml KF6::ConfigCore)
ecm_finalize_qml_module(@DISTRO_ID@panorama DESTINATION ${KDE_INSTALL_QMLDIR})

# The effect itself: a KWin scene effect written in QML, found by KWin in
# kwin/effects/<id>/ (metadata.json and contents/ui/main.qml, KWin 6.3.6
# src/effect/effectloader.cpp). Its id is the kwinrc key
# [Plugins] @DISTRO_ID@_panoramaEnabled.
install(DIRECTORY effect/ DESTINATION ${KDE_INSTALL_DATADIR}/kwin/effects/@DISTRO_ID@_panorama)

# Panorama replaces KWin's overview only while this package is installed:
# its kwinrc comes first in the configuration path of the session
# (data/@DISTRO_ID@-panorama.sh), the way the window motion does it
# (ADR-0401).
install(FILES data/kwinrc DESTINATION ${KDE_INSTALL_DATADIR}/@DISTRO_ID@/panorama/xdg)
install(FILES data/@DISTRO_ID@-panorama.sh DESTINATION ${KDE_INSTALL_SYSCONFDIR}/xdg/plasma-workspace/env)

ki18n_install(po)

# The entry in the launcher and in Search, which the dock can keep.
install(FILES data/@DISTRO_ID@-panorama.desktop DESTINATION ${KDE_INSTALL_APPDIR})
install(FILES data/@DISTRO_ID@-panorama.svg DESTINATION ${KDE_INSTALL_FULL_ICONDIR}/hicolor/scalable/apps)
