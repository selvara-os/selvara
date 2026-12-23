# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-design LANGUAGES CXX)

# Debian trixie: ECM and KF 6.13, Qt 6.8.2.
find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(ECMQmlModule)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui Qml Quick ShaderTools)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config WindowSystem)

ecm_add_qml_module(@DISTRO_ID@design URI "org.@DISTRO_ID@.design" VERSION 1.0 GENERATE_PLUGIN_SOURCE)
target_sources(@DISTRO_ID@design PRIVATE src/appearance.cpp src/appearance.h src/greetersupport.cpp src/greetersupport.h
    src/motionclock.cpp src/motionclock.h src/spring.cpp src/spring.h src/windowblur.cpp src/windowblur.h src/wheelscroll.cpp src/wheelscroll.h src/worddelete.cpp src/worddelete.h)
target_include_directories(@DISTRO_ID@design PRIVATE src)
set_source_files_properties(src/Tokens.qml src/ImageTokens.qml src/Motion.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
ecm_target_qml_sources(@DISTRO_ID@design SOURCES src/Tokens.qml src/ImageTokens.qml src/Motion.qml src/SettingsGroup.qml src/SettingsRow.qml src/SettingsColumn.qml src/SegmentedControl.qml
    src/Give.qml src/Entrance.qml src/SlidingHighlight.qml
    src/Glass.qml src/Shadow.qml src/Popover.qml src/FocusBlur.qml src/SearchField.qml src/PanelSlider.qml src/DriveUsageBar.qml src/ShortcutField.qml)
# Private Qt: writing a property past its interceptor (the spring) and
# asking which render loop Qt Quick picked (the frame driver).
target_link_libraries(@DISTRO_ID@design PRIVATE Qt6::Core Qt6::DBus Qt6::Gui Qt6::Qml Qt6::QmlPrivate Qt6::Quick Qt6::QuickPrivate KF6::ConfigCore KF6::WindowSystem)
# Plasma's helper that switches the icon theme and tells running
# applications (plasma-workspace).
target_compile_definitions(@DISTRO_ID@design PRIVATE PLASMA_CHANGEICONS="${KDE_INSTALL_FULL_LIBEXECDIR}/plasma-changeicons")

# The grain of the glass surfaces (tools/grain.py).
qt6_add_resources(@DISTRO_ID@design "@DISTRO_ID@design_assets" PREFIX "/@DISTRO_ID@/design" BASE assets FILES assets/grain.png)
# The glass surface (shaders/glass.frag).
qt6_add_shaders(@DISTRO_ID@design "@DISTRO_ID@design_shaders" BATCHABLE PRECOMPILE PREFIX "/@DISTRO_ID@/design" FILES shaders/glass.frag)

ecm_finalize_qml_module(@DISTRO_ID@design DESTINATION ${KDE_INSTALL_QMLDIR})

# The style of the controls (switch, slider, button, combo box, fields):
# a Qt Quick Controls style our applications select, with KDE's desktop
# style behind it for the controls it does not draw itself.
ecm_add_qml_module(@DISTRO_ID@controls URI "org.@DISTRO_ID@.controls" VERSION 1.0 NO_PLUGIN IMPORTS org.kde.desktop/auto)
ecm_target_qml_sources(@DISTRO_ID@controls SOURCES
    controls/Button.qml controls/CheckBox.qml controls/ComboBox.qml controls/RadioButton.qml controls/ScrollBar.qml
    controls/Slider.qml controls/SpinBox.qml controls/Switch.qml controls/TextField.qml controls/ToolButton.qml controls/ToolTip.qml)
ecm_finalize_qml_module(@DISTRO_ID@controls DESTINATION ${KDE_INSTALL_QMLDIR})

if(BUILD_TESTING)
    find_package(Python3 REQUIRED COMPONENTS Interpreter)
    add_test(NAME glass-noise-addressing
        COMMAND ${Python3_EXECUTABLE} -I ${CMAKE_CURRENT_SOURCE_DIR}/tests/glass-noise-addressing.py
            ${CMAKE_CURRENT_SOURCE_DIR}/shaders/glass.frag
            ${CMAKE_CURRENT_SOURCE_DIR}/src/Glass.qml)
    add_test(NAME glass-render-output
        COMMAND ${Python3_EXECUTABLE} -I ${CMAKE_CURRENT_SOURCE_DIR}/tests/glass-render.py
            ${CMAKE_CURRENT_SOURCE_DIR}/shaders/glass.frag
            ${CMAKE_CURRENT_SOURCE_DIR}/assets/grain.png)
    set_tests_properties(glass-render-output PROPERTIES SKIP_RETURN_CODE 77 TIMEOUT 20)
endif()

# Kirigami looks for its platform plugin (the colours and fonts of KDE's
# settings) under the name of the controls style: ours is KDE's desktop
# one.
install(CODE "
    file(MAKE_DIRECTORY \"\$ENV{DESTDIR}${KDE_INSTALL_FULL_PLUGINDIR}/kf6/kirigami/platform\")
    file(CREATE_LINK org.kde.desktop.so \"\$ENV{DESTDIR}${KDE_INSTALL_FULL_PLUGINDIR}/kf6/kirigami/platform/org.@DISTRO_ID@.controls.so\" SYMBOLIC)
")

# System defaults of the shared settings; users override them in
# ~/.config/@DISTRO_ID@rc.
install(FILES config/@DISTRO_ID@rc DESTINATION ${KDE_INSTALL_CONFDIR})

# The names given to applications (ADR-0159), read by the shell and our apps.
install(FILES config/app-names DESTINATION ${KDE_INSTALL_DATADIR}/@DISTRO_ID@)
# Qt Quick applications take the @DISTRO_NAME@ controls style (ADR-0350).
install(FILES env/@DISTRO_ID@-controls-style.sh DESTINATION ${KDE_INSTALL_CONFDIR}/plasma-workspace/env)
