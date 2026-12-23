# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_desktops SOURCES desktopsmodule.cpp desktopsconfig.cpp)
target_compile_definitions(kcm_@DISTRO_ID@_desktops PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_desktops")
target_link_libraries(kcm_@DISTRO_ID@_desktops PRIVATE Qt6::Core Qt6::DBus Qt6::Qml KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick)

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    include(ECMAddTests)
    ecm_add_test(autotests/desktopsconfigtest.cpp desktopsconfig.cpp
        TEST_NAME desktops-config
        LINK_LIBRARIES Qt6::Test Qt6::Core KF6::ConfigCore)
    target_include_directories(desktops-config PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
endif()
