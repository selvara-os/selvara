# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_users SOURCES usersmodule.cpp usersparse.cpp)
target_compile_definitions(kcm_@DISTRO_ID@_users PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_users")
target_link_libraries(kcm_@DISTRO_ID@_users PRIVATE Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick)

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    include(ECMAddTests)
    # The reading and deciding of the page, apart from the module.
    ecm_add_test(autotests/usersparsetest.cpp usersparse.cpp
        TEST_NAME users-parse
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui KF6::ConfigCore KF6::I18n)
    target_include_directories(users-parse PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_compile_definitions(users-parse PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_users")
endif()
