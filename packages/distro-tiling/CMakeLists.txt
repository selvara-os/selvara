# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-tiling LANGUAGES CXX)

# Debian trixie: ECM and KF 6.13, Qt 6.8.2, KWin 6.3.6.
find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui Widgets)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config I18n KIO Service)
find_package(PkgConfig REQUIRED)
pkg_check_modules(XKB REQUIRED IMPORTED_TARGET xkbcommon)

# The shortcut sets: started by D-Bus, ends on its own (ADR-0906).
add_executable(@DISTRO_ID@-tiling-keys keys/main.cpp)
target_link_libraries(@DISTRO_ID@-tiling-keys Qt6::DBus Qt6::Widgets KF6::ConfigCore KF6::KIOGui KF6::Service PkgConfig::XKB)
install(TARGETS @DISTRO_ID@-tiling-keys DESTINATION ${KDE_INSTALL_LIBEXECDIR})
configure_file(keys/org.@DISTRO_ID@.TilingKeys.service.in ${CMAKE_CURRENT_BINARY_DIR}/org.@DISTRO_ID@.TilingKeys.service @ONLY)
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/org.@DISTRO_ID@.TilingKeys.service DESTINATION ${KDE_INSTALL_DBUSSERVICEDIR})

# The layout: a KWin declarative script, found by KWin in
# kwin/scripts/<id>/ (metadata.json and contents/ui/main.qml, KWin 6.3.6
# src/scripting/scripting.cpp queryScriptsToLoad). Always loaded; it
# arranges windows only while kwinrc [Script-@DISTRO_ID@_tiling] Enabled
# is true, so its shortcuts stay listed in Settings.
install(DIRECTORY script/ DESTINATION ${KDE_INSTALL_DATADIR}/kwin/scripts/@DISTRO_ID@_tiling)

# The motion: a KWin JavaScript effect in kwin/effects/<id>/
# (contents/code/main.js), off by default and loaded with the option.
install(DIRECTORY effect/ DESTINATION ${KDE_INSTALL_DATADIR}/kwin/effects/@DISTRO_ID@_tiling_motion)

ki18n_install(po)

include(CTest)
if(BUILD_TESTING)
    find_program(QML_RUNTIME qml PATHS /usr/lib/qt6/bin NO_DEFAULT_PATH REQUIRED)
    add_test(NAME layout COMMAND ${QML_RUNTIME} ${CMAKE_CURRENT_SOURCE_DIR}/autotests/tst_layout.qml)
    set_tests_properties(layout PROPERTIES
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_FORCE_STDERR_LOGGING=1"
        FAIL_REGULAR_EXPRESSION "FAIL "
        TIMEOUT 60)
endif()
