# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-calculator LANGUAGES CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(ECMAddTests)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Qml Quick Test)
find_package(KF6 6.10.0 REQUIRED COMPONENTS CoreAddons I18n)
find_package(PkgConfig REQUIRED)
pkg_check_modules(MPFR REQUIRED IMPORTED_TARGET mpfr)
pkg_check_modules(GMP REQUIRED IMPORTED_TARGET gmp)

add_executable(@DISTRO_ID@-calculator
    src/main.cpp
    src/calculatorcontroller.cpp
    src/calculatorengine.cpp
)
target_compile_definitions(@DISTRO_ID@-calculator PRIVATE
    TRANSLATION_DOMAIN="@DISTRO_ID@-calculator"
    APP_ID="@DISTRO_ID@-calculator"
    APP_VERSION="@DISTRO_VERSION@")
target_link_libraries(@DISTRO_ID@-calculator PRIVATE
    Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick
    KF6::CoreAddons KF6::I18n KF6::I18nQml
    PkgConfig::MPFR PkgConfig::GMP)
target_compile_options(@DISTRO_ID@-calculator PRIVATE -fexceptions)

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(@DISTRO_ID@-calculator
    URI SelvaraCalculator
    VERSION 1.0
    QML_FILES
        src/qml/Main.qml
        src/qml/CalculatorKey.qml
        src/qml/HistoryPanel.qml
        src/qml/ProgrammerBits.qml
)

install(TARGETS @DISTRO_ID@-calculator ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES data/@DISTRO_ID@-calculator.desktop DESTINATION ${KDE_INSTALL_APPDIR})
install(FILES data/@DISTRO_ID@-calculator.svg DESTINATION ${KDE_INSTALL_ICONDIR}/hicolor/scalable/apps)
install(FILES man/selvara-calculator.1 DESTINATION ${KDE_INSTALL_MANDIR}/man1)
ki18n_install(po)

if(BUILD_TESTING)
    ecm_add_test(autotests/calculatorenginetest.cpp src/calculatorengine.cpp
        TEST_NAME calculatorenginetest
        LINK_LIBRARIES Qt6::Core Qt6::Test PkgConfig::MPFR PkgConfig::GMP)
    target_include_directories(calculatorenginetest PRIVATE src)
    target_compile_options(calculatorenginetest PRIVATE -fexceptions)
    set_tests_properties(calculatorenginetest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endif()
