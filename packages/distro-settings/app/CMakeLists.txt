# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

# @DISTRO_NAME@ Settings, the application (ADR-0167).
add_executable(@DISTRO_ID@-settings main.cpp settingsbackend.cpp ../common/hardwarepresence.cpp)
target_include_directories(@DISTRO_ID@-settings PRIVATE ../common)
target_compile_definitions(@DISTRO_ID@-settings PRIVATE TRANSLATION_DOMAIN="@DISTRO_ID@-settings")

if(BUILD_ASSISTANT)
    target_compile_definitions(@DISTRO_ID@-settings PRIVATE BUILD_ASSISTANT)
endif()

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(@DISTRO_ID@-settings
    URI SettingsApp
    VERSION 1.0
    QML_FILES
        qml/Main.qml
        qml/NetworkPage.qml
        qml/NetworkSecurityPolicy.js
        qml/HomePage.qml
        qml/SectionTabs.qml
    RESOURCES
        icons/home.svg
        icons/network.svg
        icons/appearance.svg
        icons/desktop.svg
        icons/displays.svg
        icons/keyboard.svg
        icons/apps.svg
        icons/privacy.svg
        icons/updates.svg
        icons/power.svg
        icons/system.svg
        icons/accessibility.svg
)

target_link_libraries(@DISTRO_ID@-settings PRIVATE
    Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Widgets
    KF6::ConfigCore KF6::CoreAddons KF6::DBusAddons KF6::I18n KF6::I18nQml KF6::KCMUtils KF6::KCMUtilsQuick KF6::WindowSystem
)

install(TARGETS @DISTRO_ID@-settings ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES @DISTRO_ID@-settings.desktop DESTINATION ${KDE_INSTALL_APPDIR})

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    include(ECMAddTests)
    ecm_add_test(autotests/networksecuritypolicytest.cpp
        TEST_NAME networksecuritypolicytest
        LINK_LIBRARIES Qt6::Test Qt6::Qml)
    target_compile_definitions(networksecuritypolicytest PRIVATE
        TARGET_JS="${CMAKE_CURRENT_SOURCE_DIR}/qml/NetworkSecurityPolicy.js")
    # Pages for hardware the computer does not have.
    ecm_add_test(autotests/hardwarepresencetest.cpp ../common/hardwarepresence.cpp
        TEST_NAME hardwarepresencetest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus)
    target_include_directories(hardwarepresencetest PRIVATE ../common)
endif()

# The pages of Settings, for the shell's Search (ADR-0437), one
# "id<TAB>name<TAB>symbol<TAB>hidden" a line: the English name (translated
# in this application's domain), the monochrome symbol of the sidebar and
# whether the page is hidden from the sidebar. Read from the tables in
# settingsbackend.cpp, so the two never differ.
file(READ settingsbackend.cpp settings_source)
string(REGEX MATCHALL "\\{u\"kcm_[A-Za-z0-9_@]+\"_s, u\"[a-z0-9-]+\"_s\\}" settings_symbols "${settings_source}")
foreach(entry IN LISTS settings_symbols)
    string(REGEX REPLACE "^\\{u\"(kcm_[A-Za-z0-9_@]+)\"_s, u\"([a-z0-9-]+)\"_s\\}$" "\\1" symbol_id "${entry}")
    string(REGEX REPLACE "^\\{u\"(kcm_[A-Za-z0-9_@]+)\"_s, u\"([a-z0-9-]+)\"_s\\}$" "\\2" symbol_name "${entry}")
    set(symbol_of_${symbol_id} "${symbol_name}-symbolic")
endforeach()
string(REGEX MATCHALL "\\{\"kcm_[A-Za-z0-9_@]+\", kli18nc\\(\"@title settings page\", \"[^\"]+\"\\)(, true)?\\}" settings_pages "${settings_source}")
set(settings_pages_text "")
foreach(page IN LISTS settings_pages)
    string(REGEX REPLACE "^\\{\"(kcm_[A-Za-z0-9_@]+)\", kli18nc\\(\"@title settings page\", \"([^\"]+)\"\\)(, true)?\\}$" "\\1" page_id "${page}")
    string(REGEX REPLACE "^\\{\"(kcm_[A-Za-z0-9_@]+)\", kli18nc\\(\"@title settings page\", \"([^\"]+)\"\\)(, true)?\\}$" "\\2" page_name "${page}")
    if(NOT BUILD_ASSISTANT AND page_id STREQUAL "kcm_@DISTRO_ID@_spotlight")
        continue()
    endif()
    set(page_hidden 0)
    if(page MATCHES ", true\\}$")
        set(page_hidden 1)
    endif()
    string(APPEND settings_pages_text "${page_id}\t${page_name}\t${symbol_of_${page_id}}\t${page_hidden}\n")
endforeach()
file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/pages.tsv "${settings_pages_text}")
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/pages.tsv DESTINATION ${KDE_INSTALL_DATADIR}/@DISTRO_ID@-settings)
