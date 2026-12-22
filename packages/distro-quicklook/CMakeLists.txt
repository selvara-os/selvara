# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-quicklook LANGUAGES CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(CTest)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Concurrent Core DBus Gui Qml Quick Widgets)
if(BUILD_TESTING)
    find_package(Qt6 6.8 REQUIRED COMPONENTS Test)
endif()
find_package(KF6 6.10.0 REQUIRED COMPONENTS CoreAddons I18n KIO Service SyntaxHighlighting)
find_package(LayerShellQt 6.3 REQUIRED)
find_package(PkgConfig REQUIRED)
pkg_check_modules(POPPLER REQUIRED IMPORTED_TARGET poppler-qt6)
pkg_check_modules(WAYLAND_CLIENT REQUIRED IMPORTED_TARGET wayland-client)

qt_policy(SET QTP0001 NEW)

# What the Quick Look program and the view inside Files share: the file
# shown and the files it moves through.
add_library(quicklookcore STATIC src/quicklookbackend.cpp src/hostframedriver.cpp)
set_target_properties(quicklookcore PROPERTIES POSITION_INDEPENDENT_CODE ON)
target_compile_definitions(quicklookcore PUBLIC TRANSLATION_DOMAIN="@DISTRO_ID@-quicklook")
target_include_directories(quicklookcore PUBLIC src)
target_link_libraries(quicklookcore PUBLIC
    Qt6::Concurrent Qt6::Core Qt6::Gui Qt6::Quick
    KF6::CoreAddons KF6::I18n KF6::Service KF6::SyntaxHighlighting PkgConfig::POPPLER)

# The QML module org.@DISTRO_ID@.quicklook: the panel and its content, and
# the view Files hosts inside its window. One plugin, loaded at run time.
set(quicklook_module_dir ${CMAKE_BINARY_DIR}/qml/org/@DISTRO_ID@/quicklook)
qt_add_qml_module(@DISTRO_ID@quicklookview
    URI org.@DISTRO_ID@.quicklook
    VERSION 1.0
    PLUGIN_TARGET @DISTRO_ID@quicklookview
    NO_GENERATE_PLUGIN_SOURCE
    CLASS_NAME QuickLookViewPlugin
    OUTPUT_DIRECTORY ${quicklook_module_dir}
    QML_FILES
        src/qml/InWindowView.qml
        src/qml/LookPanel.qml
        src/qml/ChromeLayers.qml
    SOURCES
        src/viewplugin.cpp
)
target_link_libraries(@DISTRO_ID@quicklookview PRIVATE quicklookcore Qt6::Qml Qt6::Quick KF6::I18nQml)
# The qmldir names a plugin, which Qt looks for as lib<name>.so; KDE's CMake
# settings would leave the prefix out.
set_target_properties(@DISTRO_ID@quicklookview PROPERTIES PREFIX "lib")
# The module loads here, so a package whose view Files cannot load is not made.
if(BUILD_TESTING)
    add_test(NAME module-files
        COMMAND ${CMAKE_COMMAND} -DDIR=${quicklook_module_dir} -DNAME=@DISTRO_ID@quicklookview -P ${CMAKE_CURRENT_SOURCE_DIR}/autotests/modulefiles.cmake)
endif()
install(TARGETS @DISTRO_ID@quicklookview LIBRARY DESTINATION ${KDE_INSTALL_QMLDIR}/org/@DISTRO_ID@/quicklook)
install(FILES ${quicklook_module_dir}/qmldir ${quicklook_module_dir}/@DISTRO_ID@quicklookview.qmltypes
    DESTINATION ${KDE_INSTALL_QMLDIR}/org/@DISTRO_ID@/quicklook)

# Quick Look in open and save dialogs (ADR-0925): a generic plugin every Qt
# program of the session loads, and the code it loads only for a file dialog.
add_library(@DISTRO_ID@quicklookdialog MODULE src/dialog/dialogplugin.cpp)
target_link_libraries(@DISTRO_ID@quicklookdialog PRIVATE Qt6::Core Qt6::Gui)
add_library(@DISTRO_ID@quicklookfiledialog MODULE src/dialog/filedialoglook.cpp)
target_link_libraries(@DISTRO_ID@quicklookfiledialog PRIVATE Qt6::DBus Qt6::Widgets KF6::KIOCore KF6::KIOFileWidgets KF6::KIOWidgets)
# Laid out as installed, so the test below loads them as a program would.
set_target_properties(@DISTRO_ID@quicklookdialog PROPERTIES LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/plugins/generic)
set_target_properties(@DISTRO_ID@quicklookfiledialog PROPERTIES LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/plugins/@DISTRO_ID@)
install(TARGETS @DISTRO_ID@quicklookdialog LIBRARY DESTINATION ${KDE_INSTALL_PLUGINDIR}/generic)
install(TARGETS @DISTRO_ID@quicklookfiledialog LIBRARY DESTINATION ${KDE_INSTALL_PLUGINDIR}/@DISTRO_ID@)
install(FILES data/90-@DISTRO_ID@-quicklook-dialog.conf DESTINATION lib/environment.d)
if(BUILD_TESTING)
    add_test(NAME dialog-plugins
        COMMAND ${CMAKE_COMMAND} -DSTUB=$<TARGET_FILE:@DISTRO_ID@quicklookdialog>
            -DENVFILE=${CMAKE_CURRENT_SOURCE_DIR}/data/90-@DISTRO_ID@-quicklook-dialog.conf
            -P ${CMAKE_CURRENT_SOURCE_DIR}/autotests/dialogplugins.cmake)
    add_executable(quicklookdialogexittest autotests/dialogexittest.cpp)
    target_link_libraries(quicklookdialogexittest PRIVATE Qt6::Widgets KF6::KIOFileWidgets)
    add_dependencies(quicklookdialogexittest @DISTRO_ID@quicklookdialog @DISTRO_ID@quicklookfiledialog)
    add_test(NAME dialog-exit COMMAND quicklookdialogexittest)
    set_tests_properties(dialog-exit PROPERTIES TIMEOUT 60 ENVIRONMENT
        "QT_QPA_PLATFORM=offscreen;QT_PLUGIN_PATH=${CMAKE_BINARY_DIR}/plugins;QT_QPA_GENERIC_PLUGINS=@DISTRO_ID@quicklookdialog")
endif()

add_executable(@DISTRO_ID@-quicklook
    src/main.cpp
    src/layershellwindow.cpp
    src/quicklookservice.cpp
)
target_compile_definitions(@DISTRO_ID@-quicklook PRIVATE
    APP_ID="@DISTRO_ID@-quicklook"
    APP_VERSION="@DISTRO_VERSION@")

qt_add_qml_module(@DISTRO_ID@-quicklook
    URI QuickLook
    VERSION 1.0
    QML_FILES
        src/qml/Main.qml
)

target_link_libraries(@DISTRO_ID@-quicklook PRIVATE
    quicklookcore
    Qt6::DBus Qt6::Qml Qt6::Widgets
    KF6::I18nQml
    LayerShellQt::Interface PkgConfig::WAYLAND_CLIENT Qt6::GuiPrivate)

if(BUILD_TESTING)
    add_executable(quicklookbackendtest autotests/backendtest.cpp)
    target_link_libraries(quicklookbackendtest PRIVATE quicklookcore Qt6::Test)
    add_test(NAME backend COMMAND quicklookbackendtest)
    add_executable(hostframedrivertest autotests/hostframedrivertest.cpp)
    target_link_libraries(hostframedrivertest PRIVATE quicklookcore Qt6::Test)
    add_test(NAME host-frame-driver COMMAND hostframedrivertest)
    set_tests_properties(host-frame-driver PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen TIMEOUT 60)
    set_tests_properties(backend PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen TIMEOUT 60)
endif()

install(TARGETS @DISTRO_ID@-quicklook ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES data/@DISTRO_ID@-quicklook.desktop DESTINATION ${KDE_INSTALL_APPDIR})
# Started by D-Bus when Files first asks, then kept running between looks.
install(FILES data/org.@DISTRO_ID@.QuickLook.service DESTINATION ${KDE_INSTALL_DBUSSERVICEDIR})
ki18n_install(po)
