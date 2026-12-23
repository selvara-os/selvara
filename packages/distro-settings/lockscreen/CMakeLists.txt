# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_lockscreen SOURCES
    lockscreenmodule.cpp
    ../lockclock/lockclockconfig.cpp
    ../wallpaper/wallpapermodel.cpp
)
target_include_directories(kcm_@DISTRO_ID@_lockscreen PRIVATE ../lockclock ../wallpaper)
target_compile_definitions(kcm_@DISTRO_ID@_lockscreen PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_lockscreen")
target_link_libraries(kcm_@DISTRO_ID@_lockscreen PRIVATE
    Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml Qt6::Quick
    KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick KF6::Service
)
