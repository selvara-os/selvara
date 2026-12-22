# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-monitor LANGUAGES CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(ECMAddTests)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui Network Qml Quick Widgets Test)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config CoreAddons DBusAddons I18n KIO Service WindowSystem)
# Ending processes of other users and changing priorities, with the system's
# password prompt (ADR-0916).
find_package(KSysGuard 6.3 REQUIRED)

add_library(monitorcore STATIC
    src/core/procparse.cpp
    src/core/grouping.cpp
    src/core/sampler.cpp
    src/core/autostart.cpp
)
target_include_directories(monitorcore PUBLIC src)
target_link_libraries(monitorcore PUBLIC Qt6::Core Qt6::Network)

add_executable(@DISTRO_ID@-monitor
    src/main.cpp
    src/backend.cpp
    src/rowsmodel.cpp
    src/services.cpp
)
target_compile_definitions(@DISTRO_ID@-monitor PRIVATE
    TRANSLATION_DOMAIN="@DISTRO_ID@-monitor"
    APP_ID="@DISTRO_ID@-monitor"
    APP_VERSION="@DISTRO_VERSION@")

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(@DISTRO_ID@-monitor
    URI ActivityMonitor
    VERSION 1.0
    QML_FILES
        src/qml/Main.qml
        src/qml/NavItem.qml
        src/qml/DataTable.qml
        src/qml/PerformancePage.qml
        src/qml/Graph.qml
        src/qml/Sheet.qml
)

target_link_libraries(@DISTRO_ID@-monitor PRIVATE
    monitorcore
    Qt6::DBus Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Widgets
    KF6::ConfigCore KF6::CoreAddons KF6::DBusAddons KF6::I18n KF6::I18nQml KF6::KIOCore KF6::KIOGui KF6::Service
    KF6::WindowSystem KSysGuard::ProcessCore)

install(TARGETS @DISTRO_ID@-monitor ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES data/@DISTRO_ID@-monitor.desktop DESTINATION ${KDE_INSTALL_APPDIR})
# Read by the global shortcut service, which gives the app its key.
install(FILES data/@DISTRO_ID@-monitor.desktop DESTINATION ${KDE_INSTALL_DATADIR}/kglobalaccel)
ki18n_install(po)

if(BUILD_TESTING)
    ecm_add_test(autotests/coretest.cpp TEST_NAME coretest LINK_LIBRARIES monitorcore Qt6::Test)
endif()
