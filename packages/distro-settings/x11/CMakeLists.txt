# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_x11 SOURCES x11module.cpp)
target_compile_definitions(kcm_@DISTRO_ID@_x11 PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_x11")
target_link_libraries(kcm_@DISTRO_ID@_x11 PRIVATE Qt6::Core Qt6::Gui Qt6::Qml KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick)
