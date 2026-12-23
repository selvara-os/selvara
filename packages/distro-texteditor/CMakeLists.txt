# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-text-editor LANGUAGES CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(ECMAddTests)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Widgets Test)
find_package(KF6 6.10.0 REQUIRED COMPONENTS ConfigWidgets CoreAddons I18n TextEditor WindowSystem XmlGui)

add_executable(@DISTRO_ID@-text-editor
    src/main.cpp
    src/editorwindow.cpp
    src/documenttab.cpp
    src/versionstore.cpp
)
target_compile_definitions(@DISTRO_ID@-text-editor PRIVATE
    TRANSLATION_DOMAIN="@DISTRO_ID@-text-editor"
    APP_ID="@DISTRO_ID@-text-editor"
    APP_NAME="@DISTRO_BRAND@ Text Editor"
    APP_VERSION="@DISTRO_VERSION@")
target_link_libraries(@DISTRO_ID@-text-editor PRIVATE
    Qt6::Core Qt6::Gui Qt6::Widgets
    KF6::ConfigWidgets KF6::CoreAddons KF6::I18n KF6::TextEditor KF6::WindowSystem KF6::XmlGui)

install(TARGETS @DISTRO_ID@-text-editor ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES data/@DISTRO_ID@-text-editor.desktop DESTINATION ${KDE_INSTALL_APPDIR})
# The editing area on our colours: KTextEditor takes the theme whose
# background is the one of the palette.
install(FILES data/themes/@DISTRO_ID@-dark.theme data/themes/@DISTRO_ID@-light.theme
    DESTINATION ${KDE_INSTALL_DATADIR}/org.kde.syntax-highlighting/themes)
ki18n_install(po)

if(BUILD_TESTING)
    ecm_add_test(autotests/documenttabtest.cpp
        src/documenttab.cpp src/versionstore.cpp
        TEST_NAME documenttabtest
        LINK_LIBRARIES Qt6::Core Qt6::Gui Qt6::Widgets Qt6::Test
            KF6::ConfigWidgets KF6::CoreAddons KF6::I18n KF6::TextEditor KF6::WindowSystem KF6::XmlGui)
    target_include_directories(documenttabtest PRIVATE src)
    set_tests_properties(documenttabtest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
    ecm_add_test(autotests/editorwindowtest.cpp
        src/editorwindow.cpp src/documenttab.cpp src/versionstore.cpp
        TEST_NAME editorwindowtest
        LINK_LIBRARIES Qt6::Core Qt6::Gui Qt6::Widgets Qt6::Test
            KF6::ConfigWidgets KF6::CoreAddons KF6::I18n KF6::TextEditor KF6::WindowSystem KF6::XmlGui)
    target_include_directories(editorwindowtest PRIVATE src)
    target_compile_definitions(editorwindowtest PRIVATE
        TRANSLATION_DOMAIN="selvara-text-editor"
        APP_ID="selvara-text-editor"
        APP_NAME="Selvara Text Editor"
        APP_VERSION="0.1.0")
    set_tests_properties(editorwindowtest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endif()
