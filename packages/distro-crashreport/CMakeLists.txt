# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-crashreport LANGUAGES CXX)

# Debian trixie: ECM and KF 6.13, Qt 6.8.2.
find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui Qml Quick)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config I18n)
find_package(packagekitqt6 1.1 REQUIRED)

# Which crashes are not worth a report (helper processes torn down): no
# D-Bus or UI, so it has its own test.
add_library(helpercrash STATIC src/helpercrash.cpp)
target_include_directories(helpercrash PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/src)
target_link_libraries(helpercrash PUBLIC Qt6::Core)

add_executable(@DISTRO_ID@-crashreport src/main.cpp src/crashmonitor.cpp src/flatpakapplication.cpp src/tracecollector.cpp)
target_compile_definitions(@DISTRO_ID@-crashreport PRIVATE TRANSLATION_DOMAIN="@DISTRO_ID@-crashreport")

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(@DISTRO_ID@-crashreport
    URI CrashReport
    VERSION 1.0
    QML_FILES src/qml/ReportWindow.qml
)

target_link_libraries(@DISTRO_ID@-crashreport PRIVATE
    Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml Qt6::Quick
    KF6::ConfigCore KF6::I18n KF6::I18nQml PK::packagekitqt6 helpercrash
)

install(TARGETS @DISTRO_ID@-crashreport ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES data/@DISTRO_ID@-crashreport.desktop DESTINATION ${KDE_INSTALL_AUTOSTARTDIR})

ki18n_install(po)

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    include(ECMAddTests)
    ecm_add_test(autotests/helpercrashtest.cpp
        TEST_NAME crashreport-helpercrash
        LINK_LIBRARIES Qt6::Test Qt6::Core helpercrash)
    ecm_add_test(autotests/flatpakapplicationtest.cpp src/flatpakapplication.cpp
        TEST_NAME crashreport-flatpakapplication
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(crashreport-flatpakapplication PRIVATE src)
endif()
