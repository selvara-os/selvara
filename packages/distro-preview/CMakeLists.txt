# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-preview LANGUAGES CXX)

find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui Qml Quick Widgets)
find_package(KF6 6.10.0 REQUIRED COMPONENTS CoreAddons I18n)
find_package(PkgConfig REQUIRED)
pkg_check_modules(POPPLER REQUIRED IMPORTED_TARGET poppler-qt6)

add_executable(@DISTRO_ID@-preview
    src/main.cpp
    src/previewbackend.cpp
    src/imageprovider.cpp
)
target_compile_definitions(@DISTRO_ID@-preview PRIVATE
    TRANSLATION_DOMAIN="@DISTRO_ID@-preview"
    APP_ID="@DISTRO_ID@-preview"
    APP_VERSION="@DISTRO_VERSION@")

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(@DISTRO_ID@-preview
    URI Preview
    VERSION 1.0
    QML_FILES
        src/qml/Main.qml
        src/qml/Placeholder.qml
        src/qml/ToolbarButton.qml
        src/qml/ImageView.qml
        src/qml/PdfView.qml
        src/qml/PageSidebar.qml
        src/qml/ExportDialog.qml
        src/qml/ResizeDialog.qml
        src/qml/SignatureDialog.qml
)

target_link_libraries(@DISTRO_ID@-preview PRIVATE
    Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Widgets
    KF6::CoreAddons KF6::I18n KF6::I18nQml PkgConfig::POPPLER)

install(TARGETS @DISTRO_ID@-preview ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES data/@DISTRO_ID@-preview.desktop DESTINATION ${KDE_INSTALL_APPDIR})
ki18n_install(po)
