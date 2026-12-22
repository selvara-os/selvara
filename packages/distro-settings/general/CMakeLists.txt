# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

# The General page is also System Settings' start page: System Settings
# opens the module whose id is kcm_landingpage. Plasma's own landing page
# is excluded by @DISTRO_ID@-base, and this one lives in the plasma/kcms
# namespace, which System Settings also reads, so no file is shared with
# plasma-desktop (ADR-0154).
kcmutils_add_qml_kcm(kcm_landingpage SOURCES generalmodule.cpp INSTALL_NAMESPACE plasma/kcms DISABLE_DESKTOP_FILE_GENERATION)
target_compile_definitions(kcm_landingpage PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_general")
target_link_libraries(kcm_landingpage PRIVATE Qt6::Core Qt6::DBus Qt6::Qml KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick)
