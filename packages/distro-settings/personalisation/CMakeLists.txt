# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_personalisation SOURCES personalisationmodule.cpp ../lockclock/lockclockconfig.cpp)
target_include_directories(kcm_@DISTRO_ID@_personalisation PRIVATE ../lockclock)
target_compile_definitions(kcm_@DISTRO_ID@_personalisation PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_personalisation")
target_link_libraries(kcm_@DISTRO_ID@_personalisation PRIVATE Qt6::Core Qt6::Gui Qt6::Qml KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick)
