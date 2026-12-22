# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_about
    SOURCES
        aboutmodule.cpp
        licensesmodel.cpp
        systeminfo.cpp
        ../common/hardware.cpp
)

target_include_directories(kcm_@DISTRO_ID@_about PRIVATE ../common)

target_compile_definitions(kcm_@DISTRO_ID@_about PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_about")

target_link_libraries(kcm_@DISTRO_ID@_about PRIVATE
    Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Concurrent
    KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick KF6::KIOGui
    PkgConfig::UDEV
)
