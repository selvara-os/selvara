# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-welcome LANGUAGES CXX)

# Debian trixie: ECM and KF 6.13, Qt 6.8.2.
find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui OpenGL Qml Quick Widgets)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config CoreAddons I18n KCMUtils KIO)

add_executable(@DISTRO_ID@-welcome src/main.cpp src/welcomebackend.cpp src/batterycare.cpp src/whatsnewbackend.cpp src/terminalchoice.cpp)
target_compile_definitions(@DISTRO_ID@-welcome PRIVATE
    TRANSLATION_DOMAIN="@DISTRO_ID@-welcome"
    PLASMA_CHANGEICONS="${KDE_INSTALL_FULL_LIBEXECDIR}/plasma-changeicons"
    AUTO_UPDATES_HELPER="/usr/libexec/@DISTRO_ID@/auto-updates")

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(@DISTRO_ID@-welcome
    URI Welcome
    VERSION 1.0
    QML_FILES
        src/qml/PositionCard.qml
        src/qml/Main.qml
        src/qml/Page.qml
        src/qml/ChoiceCard.qml
        src/qml/Hello.qml
        src/qml/AppOverview.qml
        src/qml/WhatsNew.qml
)

target_link_libraries(@DISTRO_ID@-welcome PRIVATE
    Qt6::Core Qt6::DBus Qt6::Gui Qt6::OpenGL Qt6::Qml Qt6::Quick Qt6::Widgets
    KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::I18nQml KF6::KCMUtilsQuick KF6::KIOGui
)

install(TARGETS @DISTRO_ID@-welcome ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES data/@DISTRO_ID@-welcome.desktop DESTINATION ${KDE_INSTALL_APPDIR})
# At every login until the user finishes it once (--first-run). The file
# is named after the application on purpose: Plasma's session restore on
# Wayland (plasma-fallback-session-restore) relaunches every app that had a
# window at logout, without arguments, unless an autostart file has the
# same name as the app. Welcome left open at logout would otherwise come
# back at every login, finished or not.
install(FILES data/@DISTRO_ID@-welcome-autostart.desktop DESTINATION ${KDE_INSTALL_AUTOSTARTDIR} RENAME @DISTRO_ID@-welcome.desktop)

install(FILES data/@DISTRO_ID@-whatsnew-autostart.desktop DESTINATION ${KDE_INSTALL_AUTOSTARTDIR})

ki18n_install(po)

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    qt_add_executable(safegraphicstest autotests/safegraphicstest.cpp)
    target_include_directories(safegraphicstest PRIVATE src)
    target_link_libraries(safegraphicstest PRIVATE Qt6::Core Qt6::Test)
    add_test(NAME safegraphicstest COMMAND safegraphicstest)
    qt_add_executable(terminalchoicetest autotests/terminalchoicetest.cpp src/terminalchoice.cpp)
    target_include_directories(terminalchoicetest PRIVATE src)
    target_link_libraries(terminalchoicetest PRIVATE Qt6::Core Qt6::Test KF6::ConfigCore)
    add_test(NAME terminalchoicetest COMMAND terminalchoicetest)
    add_test(NAME welcome-transfer-step
        COMMAND ${CMAKE_COMMAND}
            -DMAIN_QML=${CMAKE_CURRENT_SOURCE_DIR}/src/qml/Main.qml
            -P ${CMAKE_CURRENT_SOURCE_DIR}/autotests/check-transfer-step.cmake)
endif()
