# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_nightlight SOURCES nightlightmodule.cpp nightlightconfig.cpp)
target_compile_definitions(kcm_@DISTRO_ID@_nightlight PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_nightlight")
target_link_libraries(kcm_@DISTRO_ID@_nightlight PRIVATE Qt6::Core Qt6::DBus Qt6::Qml KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick)

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    include(ECMAddTests)
    ecm_add_test(autotests/nightlightconfigtest.cpp nightlightconfig.cpp
        TEST_NAME nightlight-config
        LINK_LIBRARIES Qt6::Test Qt6::Core KF6::ConfigCore)
    target_include_directories(nightlight-config PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
endif()
