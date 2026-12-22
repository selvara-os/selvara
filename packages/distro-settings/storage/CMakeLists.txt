# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

kcmutils_add_qml_kcm(kcm_@DISTRO_ID@_storage SOURCES storagemodule.cpp storageparse.cpp)
target_compile_definitions(kcm_@DISTRO_ID@_storage PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_storage")
target_link_libraries(kcm_@DISTRO_ID@_storage PRIVATE Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml KF6::CoreAddons KF6::I18n KF6::KCMUtilsQuick)

# The page, the list of apps and the question before a drive is erased.
install(FILES ui/main.qml ui/AppsPanel.qml ui/FormatDialog.qml
    DESTINATION ${KDE_INSTALL_DATADIR}/@DISTRO_ID@-settings/qml)

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    include(ECMAddTests)
    # The reading of what lsblk, flatpak and dpkg print, apart from the module.
    ecm_add_test(autotests/storageparsetest.cpp storageparse.cpp
        TEST_NAME storage-parse
        LINK_LIBRARIES Qt6::Test Qt6::Core KF6::CoreAddons KF6::I18n)
    target_include_directories(storage-parse PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_compile_definitions(storage-parse PRIVATE TRANSLATION_DOMAIN="kcm_@DISTRO_ID@_storage")
endif()
