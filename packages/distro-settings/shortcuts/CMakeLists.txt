# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_shortcuts SOURCES shortcutsmodule.cpp)
target_compile_definitions(kcm_@DISTRO_ID@_shortcuts PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_shortcuts")
target_link_libraries(kcm_@DISTRO_ID@_shortcuts PRIVATE Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick KF6::Service)
