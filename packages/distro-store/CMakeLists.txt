# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-store LANGUAGES CXX)

# Debian trixie: ECM and KF 6.13, Qt 6.8.2, AppStream 1.0.5, libflatpak
# 1.16, PackageKit-Qt 1.1.2.
find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
# GLib's headers use "signals" as a field name.
add_definitions(-DQT_NO_KEYWORDS)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Concurrent DBus Gui Network Qml Quick Widgets)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Archive Config CoreAddons DBusAddons I18n KIO Service)
find_package(AppStreamQt 1.0 REQUIRED)
find_package(packagekitqt6 1.1 REQUIRED)
find_package(PkgConfig REQUIRED)
pkg_check_modules(FLATPAK REQUIRED IMPORTED_TARGET flatpak>=1.16)
pkg_check_modules(APPSTREAM REQUIRED IMPORTED_TARGET appstream>=1.0)
# Reads what is inside an AppImage without running it.
pkg_check_modules(APPIMAGE REQUIRED IMPORTED_TARGET libappimage)

# The catalog and its sources, shared by the app and its test harness.
add_library(storecore STATIC
    src/app.cpp
    src/applist.cpp
    src/appstreamloader.cpp
    src/catalog.cpp
    src/flatpakbackend.cpp
    src/glrefs.cpp
    src/packagekitbackend.cpp
)
target_compile_definitions(storecore PUBLIC TRANSLATION_DOMAIN="@DISTRO_ID@-store"
    UPDATES_COUNT_HELPER="/usr/libexec/@DISTRO_ID@/updates-count")
target_include_directories(storecore PUBLIC src)
target_link_libraries(storecore PUBLIC
    Qt6::Core Qt6::Concurrent Qt6::DBus Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick
    KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::KIOGui KF6::Service
    AppStreamQt PK::packagekitqt6 PkgConfig::FLATPAK PkgConfig::APPSTREAM)

# The pages.
qt_policy(SET QTP0001 NEW)
qt_add_qml_module(storeui
    URI StoreApp
    VERSION 1.0
    STATIC
    QML_FILES
        src/qml/Main.qml
        src/qml/PageHost.qml
        src/qml/HomePage.qml
        src/qml/ListPage.qml
        src/qml/AppPage.qml
        src/qml/UpdatesPage.qml
        src/qml/AppTile.qml
        src/qml/AppRow.qml
        src/qml/AppIcon.qml
        src/qml/ActionButton.qml
        src/qml/SectionTitle.qml
        src/qml/Notice.qml
        src/qml/ErrorDetails.qml
        src/qml/SidebarItem.qml
        src/qml/ProgressLine.qml
        src/qml/Screenshots.qml
        src/qml/EmptyState.qml
)

# Opening a file with the Store: a .deb, an AppImage, a .flatpakref or
# .flatpak, an archive (docs/features/install-file.md).
add_library(installercore STATIC
    src/installer/fileinfo.cpp
    src/installer/fileinstaller.cpp
)
target_include_directories(installercore PUBLIC src src/installer)
target_link_libraries(installercore PUBLIC storecore KF6::Archive KF6::KIOGui KF6::Service PkgConfig::APPIMAGE Qt6::Concurrent)

qt_add_qml_module(installerui
    URI InstallerApp
    VERSION 1.0
    STATIC
    OUTPUT_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}/InstallerApp
    QML_FILES
        src/installer/qml/Dialog.qml
        src/installer/qml/DialogButton.qml
        src/installer/qml/FadingText.qml
        src/installer/qml/PhasePage.qml
        src/installer/qml/ProgressBar.qml
        src/installer/qml/StatusBadge.qml
)

add_executable(@DISTRO_ID@-install-file src/installer/main.cpp)
target_link_libraries(@DISTRO_ID@-install-file PRIVATE installercore installeruiplugin Qt6::Widgets KF6::DBusAddons KF6::I18nQml)

add_executable(@DISTRO_ID@-store src/main.cpp)
target_link_libraries(@DISTRO_ID@-store PRIVATE storecore storeuiplugin Qt6::Widgets KF6::DBusAddons KF6::I18nQml)

# The test harness (not installed): screenshots of every page, offscreen,
# and installing or removing an app through the catalog.
if(BUILD_TESTING)
    add_executable(storecheck tests/storecheck.cpp)
    target_link_libraries(storecheck PRIVATE storecore storeuiplugin KF6::I18nQml)

    find_package(Qt6 REQUIRED COMPONENTS Test)
    qt_add_executable(glrefscheck tests/glrefscheck.cpp src/glrefs.cpp)
    target_include_directories(glrefscheck PRIVATE src)
    target_link_libraries(glrefscheck PRIVATE Qt6::Core Qt6::Test)
    set_target_properties(glrefscheck PROPERTIES AUTOMOC ON)
    add_test(NAME glrefscheck COMMAND glrefscheck)

    # The file installer's behaviour: already installed (with made-up dpkg and
    # flatpak programs), every failure's words, the window's buttons and Esc
    # ending the program, Open through KIO. The window tests need the design
    # package's QML module and are skipped without it.
    qt_add_executable(installercheck tests/installercheck.cpp)
    target_link_libraries(installercheck PRIVATE installercore installeruiplugin Qt6::Test Qt6::Quick Qt6::Qml KF6::I18nQml)
    target_compile_definitions(installercheck PRIVATE BANNED_WORDS_FILE="${CMAKE_CURRENT_SOURCE_DIR}/../../tests/lint/banned-words.txt")
    set_target_properties(installercheck PROPERTIES AUTOMOC ON)
    add_test(NAME installercheck COMMAND installercheck)
    set_tests_properties(installercheck PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")

    # Pictures of the installer's window, state by state (not installed).
    qt_add_executable(installershots tests/installershots.cpp)
    target_link_libraries(installershots PRIVATE installercore installeruiplugin Qt6::Quick Qt6::Qml KF6::I18nQml)

    qt_add_executable(archivekindcheck tests/archivekindcheck.cpp)
    target_link_libraries(archivekindcheck PRIVATE installercore Qt6::Test)
    set_target_properties(archivekindcheck PROPERTIES AUTOMOC ON)
    add_test(NAME archivekindcheck COMMAND archivekindcheck)
endif()

install(TARGETS @DISTRO_ID@-store @DISTRO_ID@-install-file ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES data/@DISTRO_ID@-store.desktop data/@DISTRO_ID@-install-file.desktop DESTINATION ${KDE_INSTALL_APPDIR})
install(FILES data/@DISTRO_ID@-appimage.xml DESTINATION ${KDE_INSTALL_MIMEDIR})
install(FILES data/featured DESTINATION ${KDE_INSTALL_DATADIR}/@DISTRO_ID@-store)
ki18n_install(po)
