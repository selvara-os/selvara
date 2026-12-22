# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The tests of the Actions registry that need a session bus and the
# shortcut daemon, and the fixture that stands in for the shell for the
# pictures of Settings. Built by run.sh against the rendered sources of
# distro-shell (SHELL_SRC).
cmake_minimum_required(VERSION 3.25)
project(actions-tests LANGUAGES CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui DBus Qml Quick QuickControls2 Test)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config CoreAddons GlobalAccel I18n KIO)

set(SHELL_SRC "" CACHE PATH "The rendered source directory of distro-shell")
set(DISTRO_ID "selvara" CACHE STRING "DISTRO_ID of branding.env")

# The package's own unit test, built again here to be shown failing on a
# broken registry (run.sh --broken).
add_executable(actionregistrytest ${SHELL_SRC}/autotests/actionregistrytest.cpp ${SHELL_SRC}/src/actionregistry.cpp)
target_include_directories(actionregistrytest PRIVATE ${SHELL_SRC}/src)
target_link_libraries(actionregistrytest PRIVATE Qt6::Core Qt6::Gui Qt6::DBus Qt6::Test KF6::ConfigCore KF6::CoreAddons KF6::GlobalAccel KF6::I18n KF6::KIOGui)

foreach(name actionservicetest actions-fixture)
    add_executable(${name} ${name}.cpp ${SHELL_SRC}/src/actionregistry.cpp)
    target_include_directories(${name} PRIVATE ${SHELL_SRC}/src)
    target_compile_definitions(${name} PRIVATE DISTRO_ID="${DISTRO_ID}")
    target_link_libraries(${name} PRIVATE Qt6::Core Qt6::Gui Qt6::DBus Qt6::Test KF6::ConfigCore KF6::CoreAddons KF6::GlobalAccel KF6::I18n KF6::KIOGui)
endforeach()

add_executable(qml-host qml-host.cpp)
target_compile_definitions(qml-host PRIVATE DISTRO_ID="${DISTRO_ID}")
target_link_libraries(qml-host PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::QuickControls2 KF6::I18n KF6::I18nQml)
