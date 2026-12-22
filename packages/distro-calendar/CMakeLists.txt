# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-calendar LANGUAGES CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(ECMAddTests)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui Qml Quick Test Widgets)
find_package(KF6 6.10.0 REQUIRED COMPONENTS CoreAddons DBusAddons I18n)
find_package(KF6CalendarCore 6.10.0 REQUIRED)

add_library(calendarcore STATIC
    src/core/calendararchive.cpp
    src/core/calendarstore.cpp
)
target_include_directories(calendarcore PUBLIC src)
target_link_libraries(calendarcore PUBLIC Qt6::Core Qt6::DBus KF6::CalendarCore KF6::I18n)

add_executable(@DISTRO_ID@-calendar
    src/main.cpp
    src/backend.cpp
)
target_compile_definitions(@DISTRO_ID@-calendar PRIVATE
    TRANSLATION_DOMAIN="@DISTRO_ID@-calendar"
    APP_ID="@DISTRO_ID@-calendar"
    APP_NAME="@DISTRO_BRAND@ Calendar"
    APP_VERSION="@DISTRO_VERSION@")

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(@DISTRO_ID@-calendar
    URI SelvaraCalendar
    VERSION 1.0
    QML_FILES
        src/qml/Main.qml
        src/qml/EventEditor.qml
        src/qml/CalendarGrid.qml
        src/qml/WeekView.qml
        src/qml/DayView.qml
        src/qml/Lanes.js
)

target_link_libraries(@DISTRO_ID@-calendar PRIVATE
    calendarcore Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Widgets
    KF6::CoreAddons KF6::DBusAddons KF6::I18n)

install(TARGETS @DISTRO_ID@-calendar ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES data/@DISTRO_ID@-calendar.desktop DESTINATION ${KDE_INSTALL_APPDIR})
install(FILES data/@DISTRO_ID@-calendar.svg DESTINATION ${KDE_INSTALL_ICONDIR}/hicolor/scalable/apps)
install(FILES data/@DISTRO_ID@-calendar-reminder.service DESTINATION ${KDE_INSTALL_SYSTEMDUSERUNITDIR})
ki18n_install(po)

if(BUILD_TESTING)
    ecm_add_test(autotests/calendarstoretest.cpp
        TEST_NAME calendarstoretest
        LINK_LIBRARIES calendarcore Qt6::Test)
    set_tests_properties(calendarstoretest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endif()
