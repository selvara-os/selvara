# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_drivers
    SOURCES
        driversmodule.cpp
        ../common/hardware.cpp
)

target_include_directories(kcm_@DISTRO_ID@_drivers PRIVATE ../common)
target_compile_definitions(kcm_@DISTRO_ID@_drivers PRIVATE
    TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_drivers"
    DRIVER_INSTALL_HELPER="/usr/libexec/@DISTRO_ID@/driver-install"
    DRIVER_KEY_HELPER="/usr/libexec/@DISTRO_ID@/driver-key"
    OWN_APT_SOURCE="/etc/apt/sources.list.d/@DISTRO_ID@.sources")

target_link_libraries(kcm_@DISTRO_ID@_drivers PRIVATE
    Qt6::Core Qt6::Qml Qt6::Concurrent Qt6::DBus updateclassify
    KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick
    PkgConfig::UDEV
)
