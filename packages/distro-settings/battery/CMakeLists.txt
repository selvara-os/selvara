# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_battery SOURCES batterymodule.cpp powerprofile.cpp batteryhealth.cpp chargelimit.cpp energytoday.cpp ../common/hardware.cpp ../common/hardwarepresence.cpp)
target_include_directories(kcm_@DISTRO_ID@_battery PRIVATE ../common)
target_compile_definitions(kcm_@DISTRO_ID@_battery PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_battery")
target_link_libraries(kcm_@DISTRO_ID@_battery PRIVATE Qt6::Core Qt6::DBus Qt6::Qml KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick KF6::Service PkgConfig::UDEV)

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    include(ECMAddTests)
    # The logic of the page, apart from the module: wording, what the helper
    # printed, the app lists.
    foreach(name batteryhealth chargelimit energytoday)
        ecm_add_test(autotests/${name}test.cpp ${name}.cpp
            TEST_NAME battery-${name}
            LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus KF6::I18n KF6::Service)
        target_include_directories(battery-${name} PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
        target_compile_definitions(battery-${name} PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_battery")
    endforeach()
endif()
