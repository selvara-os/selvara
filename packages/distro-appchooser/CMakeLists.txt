# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-appchooser LANGUAGES CXX)

# Debian trixie: ECM and KF 6.13, Qt 6.8.2.
find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui Qml Quick)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config I18n)

# Which application answers without asking: no D-Bus, no UI, so it has its
# own test.
add_library(chooserpolicy STATIC src/chooserpolicy.cpp)
target_include_directories(chooserpolicy PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/src)
target_link_libraries(chooserpolicy PUBLIC Qt6::Core)

add_executable(@DISTRO_ID@-appchooser src/main.cpp src/appchooser.cpp)
target_compile_definitions(@DISTRO_ID@-appchooser PRIVATE TRANSLATION_DOMAIN="@DISTRO_ID@-appchooser")

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(@DISTRO_ID@-appchooser
    URI AppChooser
    VERSION 1.0
    QML_FILES src/qml/ChooserWindow.qml
)

target_link_libraries(@DISTRO_ID@-appchooser PRIVATE
    Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml Qt6::Quick
    KF6::ConfigCore KF6::I18n KF6::I18nQml chooserpolicy
)

install(TARGETS @DISTRO_ID@-appchooser ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
# The portal finds the backend by this description and starts it through the
# bus on demand; nothing runs until the first question.
install(FILES data/@DISTRO_ID@.portal DESTINATION ${KDE_INSTALL_DATADIR}/xdg-desktop-portal/portals)
install(FILES data/org.freedesktop.impl.portal.desktop.@DISTRO_ID@.service DESTINATION ${KDE_INSTALL_DBUSSERVICEDIR})
# Plasma's own choice of backends, with the chooser from here.
install(FILES data/kde-portals.conf DESTINATION /etc/xdg/xdg-desktop-portal)

ki18n_install(po)

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    include(ECMAddTests)
    ecm_add_test(autotests/chooserpolicytest.cpp
        TEST_NAME appchooser-policy
        LINK_LIBRARIES Qt6::Test Qt6::Core chooserpolicy)
    target_compile_definitions(appchooser-policy PRIVATE
        TARGET_PORTAL_CONFIG="${CMAKE_CURRENT_SOURCE_DIR}/data/kde-portals.conf")
endif()
