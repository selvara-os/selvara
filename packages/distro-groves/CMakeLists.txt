# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-groves LANGUAGES CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(FindPkgConfig)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config CoreAddons)
pkg_check_modules(PipeWire REQUIRED IMPORTED_TARGET libpipewire-0.3)

# The parts without a connection to the session, shared with the tests.
add_library(groves_sleep_core STATIC
    src/cgroup.cpp
    src/rules.cpp
    src/sockets.cpp
    src/unitname.cpp)
target_include_directories(groves_sleep_core PUBLIC src)
target_link_libraries(groves_sleep_core PUBLIC Qt6::Core)

# Apps of inactive Groves asleep (docs/features/groves.md, ADR-0479).
add_executable(@DISTRO_ID@-groves-sleep
    src/main.cpp
    src/mediawatch.cpp
    src/sleepservice.cpp
    src/systemd.cpp)
target_compile_definitions(@DISTRO_ID@-groves-sleep PRIVATE DISTRO_ID="@DISTRO_ID@")
target_link_libraries(@DISTRO_ID@-groves-sleep PRIVATE
    groves_sleep_core
    Qt6::Core
    Qt6::DBus
    KF6::ConfigCore
    KF6::CoreAddons
    PkgConfig::PipeWire)
install(TARGETS @DISTRO_ID@-groves-sleep DESTINATION ${KDE_INSTALL_LIBEXECDIR})

set(SLEEP_EXECUTABLE ${KDE_INSTALL_FULL_LIBEXECDIR}/@DISTRO_ID@-groves-sleep)
configure_file(data/org.@DISTRO_ID@.Groves.Sleep.service.in
    ${CMAKE_CURRENT_BINARY_DIR}/org.@DISTRO_ID@.Groves.Sleep.service @ONLY)
configure_file(data/@DISTRO_ID@-groves-sleep.service.in
    ${CMAKE_CURRENT_BINARY_DIR}/@DISTRO_ID@-groves-sleep.service @ONLY)
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/org.@DISTRO_ID@.Groves.Sleep.service
    DESTINATION ${KDE_INSTALL_DBUSSERVICEDIR})
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/@DISTRO_ID@-groves-sleep.service
    DESTINATION ${KDE_INSTALL_SYSTEMDUSERUNITDIR})

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Network Test)
    include(ECMAddTests)
    ecm_add_test(autotests/unitnametest.cpp
        TEST_NAME unitnametest
        LINK_LIBRARIES Qt6::Test groves_sleep_core)
    ecm_add_test(autotests/rulestest.cpp
        TEST_NAME rulestest
        LINK_LIBRARIES Qt6::Test groves_sleep_core)
    ecm_add_test(autotests/socketstest.cpp
        TEST_NAME socketstest
        LINK_LIBRARIES Qt6::Test Qt6::Network groves_sleep_core)
endif()
