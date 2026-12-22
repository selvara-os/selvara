# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-migration LANGUAGES CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Concurrent DBus Gui Qml Quick Sql Widgets Test)
find_package(KF6 6.10.0 REQUIRED COMPONENTS CoreAddons I18n)
find_package(packagekitqt6 1.1 REQUIRED)

add_library(migrationcore STATIC
    src/core/fsutil.cpp
    src/core/selection.cpp
    src/core/pickmodel.cpp
    src/core/folderimport.cpp
    src/core/inspector.cpp
    src/core/bookmarks.cpp
    src/core/wifi.cpp
    src/core/browserimport.cpp
)
target_include_directories(migrationcore PUBLIC src)
target_link_libraries(migrationcore PUBLIC Qt6::Core Qt6::Sql)

add_executable(@DISTRO_ID@-migration
    src/main.cpp
    src/backend.cpp
    src/diskscan.cpp
)
target_compile_definitions(@DISTRO_ID@-migration PRIVATE
    TRANSLATION_DOMAIN="@DISTRO_ID@-migration"
    APP_ID="@DISTRO_ID@-migration"
    APP_VERSION="@DISTRO_VERSION@")

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(@DISTRO_ID@-migration
    URI Migration
    VERSION 1.0
    QML_FILES
        src/qml/Main.qml
        src/qml/PageFrame.qml
        src/qml/CheckRow.qml
        src/qml/FilePicker.qml
)

target_link_libraries(@DISTRO_ID@-migration PRIVATE
    migrationcore
    Qt6::Concurrent Qt6::DBus Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Widgets
    KF6::CoreAddons KF6::I18n KF6::I18nQml PK::packagekitqt6)

# Reads the saved Wi-Fi connections of another system as the administrator.
add_executable(@DISTRO_ID@-migration-helper helper/helper.cpp)
set_target_properties(@DISTRO_ID@-migration-helper PROPERTIES OUTPUT_NAME migration-helper)

add_executable(coretest autotests/coretest.cpp)
target_link_libraries(coretest PRIVATE migrationcore Qt6::Test)
set_target_properties(coretest PROPERTIES AUTOMOC ON)
enable_testing()
add_test(NAME coretest COMMAND coretest)

install(TARGETS @DISTRO_ID@-migration ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(TARGETS @DISTRO_ID@-migration-helper DESTINATION /usr/libexec/@DISTRO_ID@)
install(FILES data/@DISTRO_ID@-migration.desktop DESTINATION ${KDE_INSTALL_APPDIR})
install(FILES data/org.@DISTRO_ID@.migration.policy DESTINATION ${KDE_INSTALL_DATADIR}/polkit-1/actions)
ki18n_install(po)
