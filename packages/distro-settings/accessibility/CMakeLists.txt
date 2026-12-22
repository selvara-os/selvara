# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_accessibility SOURCES accessibilitymodule.cpp)
target_compile_definitions(kcm_@DISTRO_ID@_accessibility PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_accessibility")
target_link_libraries(kcm_@DISTRO_ID@_accessibility PRIVATE Qt6::Core Qt6::DBus Qt6::Qml KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick)
