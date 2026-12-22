# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

# The screens of the session are read and written with libkscreen (Debian's
# libkscreen-dev 4:6.3.4, the library the session's own screen handling uses
# for KWin 6.3.6).
find_package(KF6Screen REQUIRED)

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_displays SOURCES displaysmodule.cpp displaylayout.cpp)
target_compile_definitions(kcm_@DISTRO_ID@_displays PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_displays")
target_link_libraries(kcm_@DISTRO_ID@_displays PRIVATE Qt6::Core Qt6::DBus Qt6::Qml KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick KF6::Screen)

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    include(ECMAddTests)
    # What the page decides on its own, apart from the screen library: the
    # sizes and refresh rates of a display, a scale as a percentage, where a
    # display lands when dragged.
    ecm_add_test(autotests/displaylayouttest.cpp displaylayout.cpp
        TEST_NAME displays-layout
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(displays-layout PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
endif()
