# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The QML host of the pictures of "Restart into Windows" (ADR-0483): the
# Actions test's qml-host (KDE's i18n in the context, the shell's
# translation domain), built by shots.sh.
cmake_minimum_required(VERSION 3.25)
project(restart-other-shots LANGUAGES CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Qml Quick QuickControls2)
find_package(KF6 6.10.0 REQUIRED COMPONENTS I18n)

set(DISTRO_ID "selvara" CACHE STRING "DISTRO_ID of branding.env")
add_executable(qml-host ${CMAKE_CURRENT_SOURCE_DIR}/../actions/qml-host.cpp)
target_compile_definitions(qml-host PRIVATE DISTRO_ID="${DISTRO_ID}")
target_link_libraries(qml-host PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::QuickControls2 KF6::I18n KF6::I18nQml)
