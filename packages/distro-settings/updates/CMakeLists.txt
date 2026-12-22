# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_updates SOURCES updatesmodule.cpp installnow.cpp)
target_compile_definitions(kcm_@DISTRO_ID@_updates PRIVATE
    TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_updates"
    AUTO_UPDATES_HELPER="/usr/libexec/@DISTRO_ID@/auto-updates"
    CHANNEL_HELPER="/usr/libexec/@DISTRO_ID@/channel")
target_link_libraries(kcm_@DISTRO_ID@_updates PRIVATE Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml PK::packagekitqt6 updateclassify KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick)

add_subdirectory(classify)
