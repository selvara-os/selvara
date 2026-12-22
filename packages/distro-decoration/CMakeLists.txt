# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-decoration LANGUAGES CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# DBus, Quick and Widgets are in KWin::kwin's link interface.
find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui Quick Svg Widgets)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config CoreAddons)
# KWin 6.3 loads decorations through KDecoration3 (libkdecorations3-dev).
find_package(KDecoration3 6.3 REQUIRED)
# KWin's own interfaces (kwin-dev): which window is under the pointer.
find_package(KWin REQUIRED)
find_package(Python3 REQUIRED COMPONENTS Interpreter)

# The symbols, the shadows and theme.conf, generated from the dot grids.
set(GENERATED ${CMAKE_CURRENT_BINARY_DIR}/data/@DISTRO_ID@/decoration)
add_custom_command(
    OUTPUT ${GENERATED}/theme.conf
    COMMAND ${Python3_EXECUTABLE} -I ${CMAKE_CURRENT_SOURCE_DIR}/tools/dot-buttons.py ${GENERATED}
    DEPENDS tools/dot-buttons.py
    COMMENT "Generating the dot-matrix window buttons")
add_custom_target(dot-buttons ALL DEPENDS ${GENERATED}/theme.conf)

# The plugin id is the file name: library=org.@DISTRO_ID@.decoration in
# [org.kde.kdecoration2] of kwinrc.
kcoreaddons_add_plugin(org.@DISTRO_ID@.decoration
    SOURCES
        src/decoration.cpp
        src/button.cpp
        src/pointertracker.cpp
        src/spring.cpp
        src/theme.cpp
    INSTALL_NAMESPACE "org.kde.kdecoration3")

target_compile_definitions(org.@DISTRO_ID@.decoration PRIVATE DISTRO_ID="@DISTRO_ID@")
target_link_libraries(org.@DISTRO_ID@.decoration PRIVATE
    KDecoration3::KDecoration
    KWin::kwin
    Qt6::Core
    Qt6::Gui
    Qt6::Svg
    KF6::ConfigCore
    KF6::ConfigGui
    KF6::CoreAddons)
add_dependencies(org.@DISTRO_ID@.decoration dot-buttons)

install(DIRECTORY ${GENERATED}/ DESTINATION ${KDE_INSTALL_DATADIR}/@DISTRO_ID@/decoration)

if(BUILD_TESTING)
    # The decoration drawn offscreen at every scale of the design; the
    # check fails when a dot leaves its whole-pixel square.
    add_executable(render-decoration tests/render-decoration.cpp)
    target_link_libraries(render-decoration PRIVATE
        KDecoration3::KDecoration
        KDecoration3::KDecoration3Private
        KF6::ConfigCore
        KF6::CoreAddons
        Qt6::Gui)
    add_test(NAME dot-buttons
        COMMAND ${Python3_EXECUTABLE} -I ${CMAKE_CURRENT_SOURCE_DIR}/tests/check-dot-buttons.py
            --generator ${CMAKE_CURRENT_SOURCE_DIR}/tools/dot-buttons.py
            --render $<TARGET_FILE:render-decoration>
            --plugin $<TARGET_FILE:org.@DISTRO_ID@.decoration>
            --out ${CMAKE_CURRENT_BINARY_DIR}/renders)
    set_tests_properties(dot-buttons PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endif()
