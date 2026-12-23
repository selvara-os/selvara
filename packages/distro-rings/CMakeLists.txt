# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-rings LANGUAGES CXX)

# Debian trixie: ECM and KF 6.13, Qt 6.8.2.
find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui Qml Quick Widgets)
find_package(KF6 6.10.0 REQUIRED COMPONENTS CoreAddons I18n KCMUtils)

# What the app and the settings page share: the rings as the session sees
# them (ADR-0465).
add_library(ringscore STATIC src/core/ringscore.cpp)
set_target_properties(ringscore PROPERTIES POSITION_INDEPENDENT_CODE ON)
target_include_directories(ringscore PUBLIC src/core)
target_link_libraries(ringscore PUBLIC Qt6::Core Qt6::DBus)

add_executable(@DISTRO_ID@-rings
    src/app/main.cpp
    src/app/ringfiles.cpp
    src/app/noticewatcher.h
    src/app/noticewatcher.cpp
)
target_compile_definitions(@DISTRO_ID@-rings PRIVATE
    TRANSLATION_DOMAIN="@DISTRO_ID@-rings"
    APP_ID="@DISTRO_ID@-rings"
    APP_VERSION="@DISTRO_VERSION@")

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(@DISTRO_ID@-rings
    URI Rings
    VERSION 1.0
    QML_FILES
        src/app/qml/Main.qml
        src/app/qml/Texts.qml
        src/app/qml/RingsView.qml
        src/app/qml/RingDetails.qml
        src/app/qml/RecoverPage.qml
        src/app/qml/Banner.qml
        src/app/qml/DestructiveButton.qml
)

target_link_libraries(@DISTRO_ID@-rings PRIVATE
    ringscore
    Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Widgets
    KF6::CoreAddons KF6::I18n KF6::I18nQml)

install(TARGETS @DISTRO_ID@-rings ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES data/@DISTRO_ID@-rings.desktop DESTINATION ${KDE_INSTALL_APPDIR})
install(FILES data/@DISTRO_ID@-rings-notice.desktop DESTINATION ${KDE_INSTALL_AUTOSTARTDIR})

# Settings > Rings.
add_subdirectory(src/kcm)

if(BUILD_TESTING)
    find_package(Qt6 6.8 REQUIRED COMPONENTS Test)
    include(ECMAddTests)
    ecm_add_test(autotests/goingbacknewstest.cpp
        TEST_NAME goingbacknewstest
        LINK_LIBRARIES ringscore Qt6::Test)
endif()

ki18n_install(po)
