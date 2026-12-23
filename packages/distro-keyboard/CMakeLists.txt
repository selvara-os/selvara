# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-keyboard LANGUAGES C CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(ECMAddTests)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui Qml Quick Test)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config I18n)
find_package(LayerShellQt 6.3 REQUIRED)
find_package(PlasmaWaylandProtocols 1.14 REQUIRED)
find_package(WaylandScanner REQUIRED)
find_package(Wayland 1.22 REQUIRED COMPONENTS Client)
find_package(PkgConfig REQUIRED)
pkg_check_modules(XKBCOMMON REQUIRED IMPORTED_TARGET xkbcommon)

add_executable(@DISTRO_ID@-keyboard
    src/main.cpp
    src/compositor.cpp
    src/controller.cpp
    src/keylabels.cpp
    src/keylogic.cpp
)
ecm_add_wayland_client_protocol(@DISTRO_ID@-keyboard
    PROTOCOL ${PLASMA_WAYLAND_PROTOCOLS_DIR}/fake-input.xml
    BASENAME fake-input)
target_compile_definitions(@DISTRO_ID@-keyboard PRIVATE TRANSLATION_DOMAIN="@DISTRO_ID@-keyboard")
target_link_libraries(@DISTRO_ID@-keyboard PRIVATE
    Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml Qt6::Quick
    KF6::ConfigCore KF6::I18n KF6::I18nQml
    LayerShellQt::Interface Wayland::Client PkgConfig::XKBCOMMON)

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(@DISTRO_ID@-keyboard
    URI SelvaraKeyboard
    VERSION 1.0
    QML_FILES
        src/qml/Main.qml
        src/qml/Key.qml
)

install(TARGETS @DISTRO_ID@-keyboard ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
# KWin grants fake input by matching the running program to this file's Exec.
install(FILES data/@DISTRO_ID@-keyboard.desktop DESTINATION ${KDE_INSTALL_APPDIR})
# Does nothing unless the user turned on "Open at login" (Settings >
# Accessibility).
install(FILES data/@DISTRO_ID@-keyboard-login.desktop DESTINATION ${KDE_INSTALL_AUTOSTARTDIR})
install(FILES man/@DISTRO_ID@-keyboard.1 DESTINATION ${KDE_INSTALL_MANDIR}/man1)
ki18n_install(po)

if(BUILD_TESTING)
    ecm_add_test(autotests/keyboardtest.cpp src/keylabels.cpp src/keylogic.cpp
        TEST_NAME keyboardtest
        LINK_LIBRARIES Qt6::Core Qt6::Test PkgConfig::XKBCOMMON)
    target_include_directories(keyboardtest PRIVATE src)
endif()
