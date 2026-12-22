# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The Disk page (ADR-0410): a Calamares view module named `partition` that
# shows our QML page and drives the partitioning engine of Calamares'
# own partition plugin, which it links. upstream/ holds that plugin's
# headers, unchanged, from the Calamares release the plugin was built from.
cmake_minimum_required(VERSION 3.20)
project(@DISTRO_ID@-disk LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Widgets Svg Qml Quick QuickWidgets Concurrent)
find_package(KF6CoreAddons REQUIRED)
list(APPEND CMAKE_MODULE_PATH "/usr/lib/${CMAKE_LIBRARY_ARCHITECTURE}/cmake/Calamares")
find_package(YAMLCPP REQUIRED)
find_package(Calamares REQUIRED)
find_package(KPMcore REQUIRED)

# The headers must match the plugin exactly: same Calamares release.
set(UPSTREAM_CALAMARES_VERSION 3.3.14)
if(NOT Calamares_VERSION VERSION_EQUAL UPSTREAM_CALAMARES_VERSION)
    message(FATAL_ERROR "Calamares ${Calamares_VERSION} found; disk/upstream holds the ${UPSTREAM_CALAMARES_VERSION} headers (see disk/upstream/README.md)")
endif()

set(PARTITION_PLUGIN_DIR "/usr/lib/${CMAKE_LIBRARY_ARCHITECTURE}/calamares/modules/partition")
find_library(PARTITION_PLUGIN calamares_viewmodule_partition PATHS "${PARTITION_PLUGIN_DIR}" NO_DEFAULT_PATH REQUIRED)

add_library(calamares_viewmodule_@DISTRO_ID@_disk MODULE DiskViewStep.cpp DiskChoice.cpp)
target_include_directories(calamares_viewmodule_@DISTRO_ID@_disk PRIVATE upstream)
target_compile_definitions(calamares_viewmodule_@DISTRO_ID@_disk PRIVATE PLUGINDLLEXPORT_PRO)
target_link_libraries(calamares_viewmodule_@DISTRO_ID@_disk PRIVATE
    Calamares::calamaresui Calamares::calamares kpmcore
    Qt6::Widgets Qt6::Quick Qt6::Concurrent "${PARTITION_PLUGIN}")
set_target_properties(calamares_viewmodule_@DISTRO_ID@_disk PROPERTIES
    PREFIX "lib"
    INSTALL_RPATH "${PARTITION_PLUGIN_DIR}"
    BUILD_RPATH "${PARTITION_PLUGIN_DIR}")

install(TARGETS calamares_viewmodule_@DISTRO_ID@_disk DESTINATION lib/calamares/modules/partition)
install(FILES module.desc DESTINATION lib/calamares/modules/partition)
