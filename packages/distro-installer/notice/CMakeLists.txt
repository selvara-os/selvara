# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
#
# A Calamares view module that shows a notice page (ADR-0204): a title, a
# text, optionally the other systems found on the computer, and optionally
# a checkbox that must be ticked before Next is enabled.
cmake_minimum_required(VERSION 3.20)
project(@DISTRO_ID@-notice LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

# Calamares' exported targets name these dependencies before its config
# file looks them up, so they are found first.
find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Widgets Svg QuickWidgets)
find_package(KF6CoreAddons REQUIRED)
list(APPEND CMAKE_MODULE_PATH "/usr/lib/${CMAKE_LIBRARY_ARCHITECTURE}/cmake/Calamares")
find_package(YAMLCPP REQUIRED)
find_package(Calamares REQUIRED)

add_library(calamares_viewmodule_@DISTRO_ID@_notice MODULE NoticeViewStep.cpp)
target_compile_definitions(calamares_viewmodule_@DISTRO_ID@_notice PRIVATE PLUGINDLLEXPORT_PRO)
target_link_libraries(calamares_viewmodule_@DISTRO_ID@_notice PRIVATE
    Calamares::calamaresui Calamares::calamares Qt6::Widgets)
set_target_properties(calamares_viewmodule_@DISTRO_ID@_notice PROPERTIES PREFIX "lib")

install(TARGETS calamares_viewmodule_@DISTRO_ID@_notice
    DESTINATION lib/calamares/modules/@DISTRO_ID@-notice)
install(FILES module.desc DESTINATION lib/calamares/modules/@DISTRO_ID@-notice)
