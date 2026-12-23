# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

cmake_minimum_required(VERSION 3.25)
project(@DISTRO_ID@-shell LANGUAGES C CXX)

# Debian trixie: ECM and KF 6.13, Qt 6.8.2.
find_package(ECM 6.10.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(FeatureSummary)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui DBus Network Qml Quick QuickControls2 Sql Widgets WaylandClient)
option(BUILD_ASSISTANT "Build deferred Assistant and Search Ask for development" OFF)
find_package(KF6 6.10.0 REQUIRED COMPONENTS Config CoreAddons GlobalAccel GuiAddons I18n IconThemes KIO NetworkManagerQt Runner Service Solid WindowSystem)
if(BUILD_ASSISTANT)
    find_package(KF6 6.10.0 REQUIRED COMPONENTS Wallet)
endif()
find_package(KF6PulseAudioQt 1.5 REQUIRED)
find_package(KF6Screen 6.3 REQUIRED)
find_package(LayerShellQt 6.3 REQUIRED)
# Selvara Glass talks to KWin's blur and contrast protocols itself (ADR-0210).
find_package(PlasmaWaylandProtocols 1.14 REQUIRED)
find_package(WaylandScanner REQUIRED)
find_package(Wayland 1.22 REQUIRED COMPONENTS Client)
# The X11 session's window hints and input shapes (ADR-0219).
find_package(XCB REQUIRED COMPONENTS XCB SHAPE)
# The Audio Visualizer widget captures the monitor of the default output.
find_package(PkgConfig REQUIRED)
pkg_check_modules(PIPEWIRE REQUIRED IMPORTED_TARGET libpipewire-0.3>=1.4)

add_executable(@DISTRO_ID@-shell
    src/main.cpp
    src/clipboardhistory.cpp
    src/clipboardcontent.cpp
    src/clipboardowner.cpp
    src/emojimodel.cpp
    src/screenshot.cpp
    src/screenrecorder.cpp
    src/spotlightengine.cpp
    src/spotlightanswers.cpp
    src/spotlightmath.cpp
    src/spotlightunits.cpp
    src/spotlightdates.cpp
    src/superkey.cpp
    src/activewindow.cpp
    src/dockshortcuts.cpp
    src/appsmodel.cpp
    src/controls.cpp
    src/mediaplayer.cpp
    src/artworkaccent.cpp
    src/keepawake.cpp
    src/islandtimer.cpp
    src/taskbarwidgetstore.cpp
    src/agentprovider.cpp
    src/agentwatcher.cpp
    src/agentusage.cpp
    src/agentactivity.cpp
    src/stopwatch.cpp
    src/fileshelf.cpp
    src/timezonewatcher.cpp
    src/localonlynetwork.cpp
    src/appaudiomatch.cpp
    src/appaudio.cpp
    src/mixerrows.cpp
    src/appmixer.cpp
    src/audiodevicenames.cpp
    src/glassarea.cpp
    src/sessioncontrol.cpp
    src/sessionrestore.cpp
    src/memoryguard.cpp
    src/memorypolicy.cpp
    src/unresponsivewindows.cpp
    src/islandservice.cpp
    src/camerawatcher.cpp
    src/capturewatcher.cpp
    src/shellsettings.cpp
    src/screenguard.cpp
    src/shellsurface.cpp
    src/systemstatus.cpp
    src/powerprofile.cpp
    src/systemstats.cpp
    src/launchpadmodel.cpp
    src/displayscale.cpp
    src/traymenus.cpp
    src/perfprobe.cpp
    src/blurredimageprovider.cpp
    src/roundedimageprovider.cpp
    src/backdropband.cpp
    src/spotlightfilter.cpp
    src/unitybadges.cpp
    src/x11shellwindows.cpp
    src/desktopmodel.cpp
    src/desktopfiles.cpp
    src/desktopprefs.cpp
    src/desktopactions.cpp
    src/desktopshortcuts.cpp
    src/desktopwidgets.cpp
    src/bluetoothbattery.cpp
    src/powerdevices.cpp
    src/islandsources.cpp
    src/updatesstatus.cpp
    src/notificationlog.cpp
    src/updatesnotifier.cpp
    src/gpuchoice.cpp
    src/trayhost.cpp
    src/sunclock.cpp
    src/dndschedule.cpp
    src/lockstate.cpp
    src/canopylight.cpp
    src/nightlight.cpp
    src/tiling.cpp
    src/autostart.cpp
    src/actionregistry.cpp
    src/othersystems.cpp
    src/showdesktop.cpp
    src/keyboardcontrol.cpp
    src/systemsounds.cpp
    src/batteryalert.cpp
    src/webdownloads.cpp
    src/taskbarplace.cpp
    src/visualizercore.cpp
    src/monitorcapture.cpp
    src/spectrumsource.cpp
    src/spectrumbars.cpp
)

qt_add_resources(@DISTRO_ID@-shell agent_brand PREFIX /agent-brand BASE data/agent-brand
    FILES data/agent-brand/opencode-logo-transparent-light.svg
          data/agent-brand/opencode-logo-transparent-dark.svg)
qt_add_resources(@DISTRO_ID@-shell power_mode PREFIX /power-mode BASE data/power-mode
    FILES data/power-mode/saver.svg data/power-mode/balanced.svg data/power-mode/performance.svg)

if(BUILD_ASSISTANT)
    # Spotlight Ask and the optional standalone Assistant share one provider
    # client. This static core has no dependency on the shell process or UI.
    add_library(@DISTRO_ID@-assistant-core STATIC
        src/askclient.cpp
        src/askcontext.cpp
        src/askknowledge.cpp
        src/askrequest.cpp
    )
    target_include_directories(@DISTRO_ID@-assistant-core PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/src)
    target_link_libraries(@DISTRO_ID@-assistant-core PUBLIC
        Qt6::Core Qt6::Network KF6::ConfigCore KF6::I18n KF6::Wallet
    )
endif()

ecm_add_wayland_client_protocol(@DISTRO_ID@-shell
    PROTOCOL ${PLASMA_WAYLAND_PROTOCOLS_DIR}/blur.xml
    BASENAME blur)
ecm_add_wayland_client_protocol(@DISTRO_ID@-shell
    PROTOCOL ${PLASMA_WAYLAND_PROTOCOLS_DIR}/contrast.xml
    BASENAME contrast)

# Clipboard ownership that does not depend on keyboard focus.
ecm_add_wayland_client_protocol(@DISTRO_ID@-shell
    PROTOCOL ${CMAKE_CURRENT_SOURCE_DIR}/data/protocols/wlr-data-control-unstable-v1.xml
    BASENAME wlr-data-control-unstable-v1)

# QML compiled ahead of time into the binary: faster start on old
# hardware, and no runtime QML disk cache that could outlive an upgrade.
qt_policy(SET QTP0001 NEW)
set_source_files_properties(src/qml/FocusSession.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
qt_add_qml_module(@DISTRO_ID@-shell
    URI ShellQml
    VERSION 1.0
    QML_FILES
        src/qml/Shell.qml
        src/qml/SoundMarkPolicy.js
        src/qml/Wallpaper.qml
        src/qml/CrossFadeImage.qml
        src/qml/DesktopIcons.qml
        src/qml/DesktopIcon.qml
        src/qml/DesktopTrashQuestion.qml
        src/qml/StartupCurtain.qml
        src/qml/StartupCurtains.qml
        src/qml/ShellPopup.qml
        src/qml/ControlCenter.qml
        src/qml/ControlTile.qml
        src/qml/DndScheduler.qml
        src/qml/ControlSlider.qml
        src/qml/ControlGrid.qml
        src/qml/ControlSlot.qml
        src/qml/ControlGallery.qml
        src/qml/ControlBattery.qml
        src/qml/ControlPowerMode.qml
        src/qml/PowerModeGlyph.qml
        src/qml/ControlMedia.qml
        src/qml/NotificationCard.qml
        src/qml/NotificationOpener.qml
        src/qml/NotificationTarget.js
        src/qml/NotificationPopupPolicy.js
        src/qml/NotificationPopups.qml
        src/qml/PowerMenu.qml
        src/qml/NotificationHistory.qml
        src/qml/StatusButton.qml
        src/qml/BatteryGlyph.qml
        src/qml/BluetoothIcon.js
        src/qml/Dock.qml
        src/qml/BarBubble.qml
        src/qml/TaskbarGeometry.js
        src/qml/TaskbarTrayGrid.qml
        src/qml/TaskbarMenu.qml
        src/qml/DeviceLevels.qml
        src/qml/TaskbarWidgetFace.qml
        src/qml/TaskbarWidgetFit.js
        src/qml/TaskbarWidgetPopover.qml
        src/qml/TaskbarWidgetRow.qml
        src/qml/TrayButton.qml
        src/qml/TrayKeys.js
        src/qml/WeatherSky.qml
        src/qml/TrayMenuPopup.qml
        src/qml/TaskbarActivityColumn.qml
        src/qml/ActivityQueue.qml
        src/qml/DockTask.qml
        src/qml/DockMenu.qml
        src/qml/DockButton.qml
        src/qml/AppGrid.qml
        src/qml/AppTile.qml
        src/qml/AppMenu.qml
        src/qml/InlineMenu.qml
        src/qml/FileResultMenu.qml
        src/qml/AsyncIcon.qml
        src/qml/Launcher.qml
        src/qml/Spotlight.qml
        src/qml/SpotlightAnswerCard.qml
        src/qml/ClipboardPanel.qml
        src/qml/EmojiPanel.qml
        src/qml/ScreenshotBar.qml
        src/qml/ScreenshotPreview.qml
        src/qml/NetworkContent.qml
        src/qml/BluetoothContent.qml
        src/qml/ControlSubPage.qml
        src/qml/KeepAwakeChooser.qml
        src/qml/AppVolumeContent.qml
        src/qml/BatteriesContent.qml
        src/qml/AppVolumeRow.qml
        src/qml/MixerSlider.qml
        src/qml/AudioDeviceList.qml
        src/qml/SoundContent.qml
        src/qml/ShellButton.qml
        src/qml/WidgetHeader.qml
        src/qml/WidgetState.qml
        src/qml/StatusMenu.qml
        src/qml/MenuHeader.qml
        src/qml/MenuSeparator.qml
        src/qml/MenuSectionLabel.qml
        src/qml/MenuItemRow.qml
        src/qml/BluetoothPanel.qml
        src/qml/SoundPanel.qml
        src/qml/DockWindowTile.qml
        src/qml/BarHint.qml
        src/qml/GlassBackground.qml
        src/qml/MenuRow.qml
        src/qml/ConfirmDialog.qml
        src/qml/SessionDialog.qml
        src/qml/ForceQuitPanel.qml
        src/qml/SystemEvents.qml
        src/qml/ActionsMenu.qml
        src/qml/DockMenuRows.qml
        src/qml/WhisperLevel.qml
        src/qml/WhisperMark.qml
        src/qml/WhisperRows.qml
        src/qml/WhisperWheel.qml
        src/qml/LoginRings.qml
        src/qml/WidgetFrame.qml
        src/qml/WidgetLayer.qml
        src/qml/WidgetMenu.qml
        src/qml/DesktopMenu.qml
        src/qml/DesktopMenuPanel.qml
        src/qml/WidgetPicker.qml
        src/qml/WeatherConsent.qml
        src/qml/CalendarWidget.qml
        src/qml/MusicWidget.qml
        src/qml/AudioVisualizerWidget.qml
        src/qml/NotesWidget.qml
        src/qml/WeatherWidget.qml
        src/qml/TaskbarStatus.qml
        src/qml/TaskbarActivity.qml
        src/qml/TaskbarActivityPopover.qml
        src/qml/ActivityArtwork.qml
        src/qml/ActivityFace.qml
        src/qml/ActivityGlyph.qml
        src/qml/ActivityLine.qml
        src/qml/ActivityRing.qml
        src/qml/ActivityWaves.qml
        src/qml/FocusSession.qml
        src/qml/MorphIcon.qml
        src/qml/PillButton.qml
        src/qml/RollingText.qml
        src/qml/TaskbarActivityCard.qml
        src/qml/TaskbarAppMenu.qml
        src/qml/WorldClockWidget.qml
        src/qml/TimerWidget.qml
        src/qml/StopwatchWidget.qml
        src/qml/SystemMonitorWidget.qml
        src/qml/BatteriesWidget.qml
        src/qml/DiskSpaceWidget.qml
        src/qml/PhotosWidget.qml
        src/qml/CalculatorWidget.qml
)

# The Island's ring pulse (ADR-0496, point 3) joins the module once its file
# is in the tree; the ring work lands separately from the dock's.
if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/src/qml/RingPulse.qml)
    qt_target_qml_sources(@DISTRO_ID@-shell QML_FILES src/qml/RingPulse.qml)
endif()

target_link_libraries(@DISTRO_ID@-shell PRIVATE
    Qt6::Core Qt6::Gui Qt6::GuiPrivate Qt6::WaylandClientPrivate Wayland::Client XCB::XCB XCB::SHAPE Qt6::DBus Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickPrivate Qt6::QuickControls2 Qt6::Sql Qt6::Widgets
    KF6::ConfigCore KF6::CoreAddons KF6::I18n KF6::I18nQml KF6::IconThemes LayerShellQt::Interface KF6::NetworkManagerQt KF6::Solid KF6::PulseAudioQt KF6::Service KF6::KIOGui KF6::Runner KF6::GlobalAccel KF6::GuiAddons KF6::WindowSystem KF6::Screen PkgConfig::PIPEWIRE
)
if(BUILD_ASSISTANT)
    target_link_libraries(@DISTRO_ID@-shell PRIVATE @DISTRO_ID@-assistant-core)
    target_compile_definitions(@DISTRO_ID@-shell PRIVATE BUILD_ASSISTANT)
endif()
# KDirModel: the files of the desktop's icons.
target_link_libraries(@DISTRO_ID@-shell PRIVATE KF6::KIOWidgets)


install(TARGETS @DISTRO_ID@-shell ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})

if(BUILD_ASSISTANT)
    # Optional standalone chat. Its binary and desktop entry are packaged
    # separately so removing it cannot affect the shell.
    add_executable(@DISTRO_ID@-assistant
        src/assistantmain.cpp
        src/assistantpreferences.cpp
        src/assistantattachments.cpp
        src/assistantconversationstore.cpp
        src/assistantmarkdown.cpp
        src/assistanttranscript.cpp
    )
    target_compile_definitions(@DISTRO_ID@-assistant PRIVATE
        TRANSLATION_DOMAIN="@DISTRO_ID@-assistant"
        APP_ID="@DISTRO_ID@-assistant"
    )
    qt_policy(SET QTP0001 NEW)
    qt_add_qml_module(@DISTRO_ID@-assistant
        URI AssistantQml
        VERSION 1.0
        QML_FILES src/qml/AssistantWindow.qml
    )
    target_link_libraries(@DISTRO_ID@-assistant PRIVATE
        Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::QuickControls2
        KF6::I18n KF6::I18nQml @DISTRO_ID@-assistant-core
    )
    install(TARGETS @DISTRO_ID@-assistant ${KDE_INSTALL_TARGETS_DEFAULT_ARGS} COMPONENT Assistant)
    install(FILES data/@DISTRO_ID@-assistant.desktop DESTINATION ${KDE_INSTALL_APPDIR} COMPONENT Assistant)
    find_program(MSGFMT_EXECUTABLE msgfmt REQUIRED)
    foreach(language de es fr it nl)
        set(po_file ${CMAKE_CURRENT_SOURCE_DIR}/po-assistant/${language}/@DISTRO_ID@-assistant.po)
        set(mo_file ${CMAKE_CURRENT_BINARY_DIR}/po-assistant/${language}/@DISTRO_ID@-assistant.mo)
        add_custom_command(OUTPUT ${mo_file}
            COMMAND ${CMAKE_COMMAND} -E make_directory ${CMAKE_CURRENT_BINARY_DIR}/po-assistant/${language}
            COMMAND ${MSGFMT_EXECUTABLE} --check --check-format -o ${mo_file} ${po_file}
            DEPENDS ${po_file}
            VERBATIM)
        add_custom_target(assistanttranslation-${language} DEPENDS ${mo_file})
        add_dependencies(@DISTRO_ID@-assistant assistanttranslation-${language})
        install(FILES ${mo_file}
            DESTINATION ${KDE_INSTALL_LOCALEDIR}/${language}/LC_MESSAGES
            COMPONENT Assistant)
    endforeach()

endif()

# The runner that gives Search the pages of Settings (ADR-0437).
kcoreaddons_add_plugin(krunner_@DISTRO_ID@_settings
    SOURCES src/settingsrunner.cpp src/settingspages.cpp src/hardwarepresence.cpp
    INSTALL_NAMESPACE "kf6/krunner")
target_compile_definitions(krunner_@DISTRO_ID@_settings PRIVATE TRANSLATION_DOMAIN="@DISTRO_ID@-shell")
target_link_libraries(krunner_@DISTRO_ID@_settings PRIVATE Qt6::Core Qt6::DBus KF6::CoreAddons KF6::I18n KF6::Runner KF6::KIOGui)

# "Restart into Windows" in Search (ADR-0481).
kcoreaddons_add_plugin(krunner_@DISTRO_ID@_othersystem
    SOURCES src/othersystemrunner.cpp
    INSTALL_NAMESPACE "kf6/krunner")
target_compile_definitions(krunner_@DISTRO_ID@_othersystem PRIVATE TRANSLATION_DOMAIN="@DISTRO_ID@-shell")
target_link_libraries(krunner_@DISTRO_ID@_othersystem PRIVATE Qt6::Core Qt6::DBus KF6::CoreAddons KF6::I18n KF6::Runner)

# KWin grants restricted Wayland interfaces by matching the running
# executable to this file's Exec (ADR-0109).
install(FILES data/@DISTRO_ID@-shell.desktop DESTINATION ${KDE_INSTALL_APPDIR})
# The command of the emoji shortcut opens our panel (diverted in preinst).
install(PROGRAMS data/plasma-emojier DESTINATION ${KDE_INSTALL_BINDIR})

# Session entry, systemd user unit and the drop-in that keeps plasmashell
# out of our session.
configure_file(data/@DISTRO_ID@.desktop.in ${CMAKE_CURRENT_BINARY_DIR}/@DISTRO_ID@.desktop @ONLY)
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/@DISTRO_ID@.desktop DESTINATION ${KDE_INSTALL_DATADIR}/wayland-sessions)
install(FILES data/@DISTRO_ID@-shell.service DESTINATION ${KDE_INSTALL_SYSTEMDUSERUNITDIR})
# Icons of the shell's own controls, used by name like the theme's.
file(GLOB SHELL_ICONS ${CMAKE_CURRENT_SOURCE_DIR}/data/icons/*.svg)
install(FILES ${SHELL_ICONS} DESTINATION ${KDE_INSTALL_FULL_ICONDIR}/hicolor/scalable/actions)
install(FILES data/50-@DISTRO_ID@.conf DESTINATION ${KDE_INSTALL_SYSTEMDUSERUNITDIR}/plasma-plasmashell.service.d)
# The actions the shell itself offers in the Actions menu, declared the way
# any feature declares its own (ADR-0461).
file(GLOB SHELL_ACTIONS ${CMAKE_CURRENT_SOURCE_DIR}/data/actions/*.action)
install(FILES ${SHELL_ACTIONS} DESTINATION ${KDE_INSTALL_DATADIR}/@DISTRO_ID@/actions)
# WirePlumber keeps the volume and the device of a stream by its role, not
# its application: Whisper keeps them per application instead (ADR-0476).
install(FILES data/wireplumber/50-@DISTRO_ID@-whisper.conf DESTINATION ${KDE_INSTALL_DATADIR}/wireplumber/wireplumber.conf.d)
# Applications that start on the dedicated graphics card (ADR-0313).
install(DIRECTORY data/kwin/@DISTRO_ID@-unresponsive DESTINATION ${KDE_INSTALL_DATADIR}/kwin/scripts)
install(FILES data/dedicated-gpu-apps DESTINATION ${KDE_INSTALL_DATADIR}/@DISTRO_ID@)

# Windows apps (docs/beta1-spec.md 22.2, ADR-0351): opens .exe and .msi
# files with Wine, after our question the first time.
# Bottles is installed from the Windows App dialog with libflatpak (the Store
# does the same): GLib's headers use "signals" as a field name, so the Qt
# keywords stay off (they are off for the whole project).
find_package(PkgConfig REQUIRED)
pkg_check_modules(FLATPAK REQUIRED IMPORTED_TARGET flatpak>=1.16)
add_executable(@DISTRO_ID@-windows-app windows/main.cpp windows/peversion.cpp windows/twins.cpp windows/bottles.cpp)
qt_add_resources(@DISTRO_ID@-windows-app windows_qml PREFIX /windows BASE windows/qml FILES windows/qml/Dialog.qml)
target_compile_definitions(@DISTRO_ID@-windows-app PRIVATE TRANSLATION_DOMAIN="@DISTRO_ID@-shell")
target_link_libraries(@DISTRO_ID@-windows-app PRIVATE Qt6::Core Qt6::Gui Qt6::DBus Qt6::Qml Qt6::Quick KF6::I18n KF6::I18nQml KF6::CoreAddons PkgConfig::FLATPAK)
install(TARGETS @DISTRO_ID@-windows-app ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
install(FILES data/@DISTRO_ID@-windows-app.desktop DESTINATION ${KDE_INSTALL_APPDIR})
# .exe as its own file type, so that Files opens it with the handler above
# (Nightly 4, item 80); shared-mime-info's trigger updates the database.
install(FILES data/@DISTRO_ID@-windows-programs.xml DESTINATION ${KDE_INSTALL_DATADIR}/mime/packages)
install(FILES data/@DISTRO_ID@-windows-app.svg DESTINATION ${KDE_INSTALL_FULL_ICONDIR}/hicolor/scalable/apps)

ki18n_install(po)

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    include(ECMAddTests)
    ecm_add_test(autotests/spotlightanswerstest.cpp src/spotlightanswers.cpp src/spotlightmath.cpp src/spotlightunits.cpp src/spotlightdates.cpp
        TEST_NAME spotlightanswerstest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui KF6::I18n)
    target_include_directories(spotlightanswerstest PRIVATE src)
    set_tests_properties(spotlightanswerstest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
    if(BUILD_ASSISTANT)
        ecm_add_test(autotests/askrequesttest.cpp src/askknowledge.cpp src/askrequest.cpp
            TEST_NAME askrequesttest
            LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Network)
        target_include_directories(askrequesttest PRIVATE src)
        ecm_add_test(autotests/askknowledgetest.cpp src/askknowledge.cpp
            TEST_NAME askknowledgetest
            LINK_LIBRARIES Qt6::Test Qt6::Core)
        target_include_directories(askknowledgetest PRIVATE src)
        ecm_add_test(autotests/askclienttest.cpp src/askclient.cpp src/askcontext.cpp src/askknowledge.cpp src/askrequest.cpp
            TEST_NAME askclienttest
            LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Network KF6::ConfigCore KF6::I18n KF6::Wallet)
        target_include_directories(askclienttest PRIVATE src)
        ecm_add_test(autotests/askcontexttest.cpp src/askcontext.cpp
            TEST_NAME askcontexttest
            LINK_LIBRARIES Qt6::Test Qt6::Core)
        target_include_directories(askcontexttest PRIVATE src)
        ecm_add_test(autotests/assistanttranscripttest.cpp src/assistanttranscript.cpp
            TEST_NAME assistanttranscripttest
            LINK_LIBRARIES Qt6::Test Qt6::Core)
        target_include_directories(assistanttranscripttest PRIVATE src)
        ecm_add_test(autotests/assistantconversationstoretest.cpp src/assistantconversationstore.cpp
            TEST_NAME assistantconversationstoretest
            LINK_LIBRARIES Qt6::Test Qt6::Core)
        target_include_directories(assistantconversationstoretest PRIVATE src)
        ecm_add_test(autotests/assistantpreferencestest.cpp src/assistantpreferences.cpp
            TEST_NAME assistantpreferencestest
            LINK_LIBRARIES Qt6::Test Qt6::Core)
        target_include_directories(assistantpreferencestest PRIVATE src)
        ecm_add_test(autotests/assistantmarkdowntest.cpp src/assistantmarkdown.cpp
            TEST_NAME assistantmarkdowntest
            LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui)
        target_include_directories(assistantmarkdowntest PRIVATE src)
        ecm_add_test(autotests/assistantattachmentstest.cpp src/assistantattachments.cpp
            TEST_NAME assistantattachmentstest
            LINK_LIBRARIES Qt6::Test Qt6::Core KF6::I18n)
        target_include_directories(assistantattachmentstest PRIVATE src)
        add_test(NAME assistantqmlsmoketest
            COMMAND ${CMAKE_COMMAND}
                -DASSISTANT_EXECUTABLE=$<TARGET_FILE:@DISTRO_ID@-assistant>
                -DCONFIG_HOME=${CMAKE_CURRENT_BINARY_DIR}/assistant-smoke-config
                -P ${CMAKE_CURRENT_SOURCE_DIR}/autotests/assistantqmlsmoketest.cmake)
        set_tests_properties(assistantqmlsmoketest PROPERTIES
            TIMEOUT 10
            SKIP_REGULAR_EXPRESSION "SKIP: QML runtime dependencies are absent in this build container")
    endif()
    ecm_add_test(autotests/clipboardcontenttest.cpp src/clipboardcontent.cpp
        TEST_NAME clipboardcontenttest
        LINK_LIBRARIES Qt6::Test Qt6::Gui)
    target_include_directories(clipboardcontenttest PRIVATE src)
    ecm_add_test(autotests/emojimodeltest.cpp src/emojimodel.cpp autotests/emojiclipboard.cpp
        TEST_NAME emojimodeltest
        LINK_LIBRARIES Qt6::Test Qt6::Gui KF6::ConfigCore)
    target_include_directories(emojimodeltest PRIVATE src)
    ecm_add_test(autotests/displayscaletest.cpp src/displayscale.cpp
        TEST_NAME displayscaletest
        LINK_LIBRARIES Qt6::Test KF6::ConfigCore KF6::Screen)
    target_include_directories(displayscaletest PRIVATE src)
    ecm_add_test(autotests/visualizercoretest.cpp src/visualizercore.cpp
        TEST_NAME visualizercoretest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui)
    target_include_directories(visualizercoretest PRIVATE src)
    ecm_add_test(autotests/calendartest.cpp src/islandsources.cpp
        TEST_NAME calendartest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(calendartest PRIVATE src)
    # Keep awake against a power service of its own, on a bus of its own;
    # without dbus-run-session the test skips.
    add_executable(keepawaketest autotests/keepawaketest.cpp src/keepawake.cpp)
    target_include_directories(keepawaketest PRIVATE src)
    target_link_libraries(keepawaketest Qt6::Test Qt6::Core Qt6::DBus KF6::I18n)
    find_program(DBUS_RUN_SESSION dbus-run-session)
    if(DBUS_RUN_SESSION)
        add_test(NAME keepawaketest COMMAND ${DBUS_RUN_SESSION} -- $<TARGET_FILE:keepawaketest>)
    else()
        add_test(NAME keepawaketest COMMAND keepawaketest)
    endif()
    ecm_add_test(autotests/islandtimertest.cpp src/islandtimer.cpp
        TEST_NAME islandtimertest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus KF6::I18n)
    target_include_directories(islandtimertest PRIVATE src)
    # The coding agents: their logs read from invented lines, the watcher on
    # folders and a process list of its own, the usage answers.
    ecm_add_test(autotests/agenttest.cpp src/agentprovider.cpp src/agentwatcher.cpp src/agentusage.cpp src/agentactivity.cpp
        TEST_NAME agenttest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Sql KF6::ConfigCore)
    target_include_directories(agenttest PRIVATE src)
    ecm_add_test(autotests/stopwatchtest.cpp src/stopwatch.cpp
        TEST_NAME stopwatchtest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(stopwatchtest PRIVATE src)
    ecm_add_test(autotests/fileshelftest.cpp src/fileshelf.cpp
        TEST_NAME fileshelftest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus KF6::I18n)
    target_include_directories(fileshelftest PRIVATE src)
    # The taskbar's live activity: the screen recording as the status items
    # say it, and the name shown for a media player.
    # The camera indicator: a device opened and closed is seen without
    # polling, and the scan of the processes runs off the main thread (F54).
    ecm_add_test(autotests/camerawatchertest.cpp src/camerawatcher.cpp
        TEST_NAME camerawatchertest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(camerawatchertest PRIVATE src)
    ecm_add_test(autotests/capturewatchertest.cpp src/capturewatcher.cpp
        TEST_NAME capturewatchertest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus)
    target_include_directories(capturewatchertest PRIVATE src)
    # The screen recording of the capture bar: the files it writes and what
    # it asks of the two recording programs.
    ecm_add_test(autotests/screenrecordertest.cpp src/screenrecorder.cpp src/capturewatcher.cpp
        TEST_NAME screenrecordertest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus KF6::I18n KF6::KIOGui)
    target_include_directories(screenrecordertest PRIVATE src)
    ecm_add_test(autotests/mediaplayernametest.cpp src/mediaplayer.cpp src/appsmodel.cpp src/gpuchoice.cpp
        TEST_NAME mediaplayernametest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui Qt6::DBus Qt6::Network KF6::ConfigCore KF6::I18n KF6::IconThemes KF6::KIOCore KF6::KIOGui KF6::Service)
    target_include_directories(mediaplayernametest PRIVATE src)
    ecm_add_test(autotests/sunclocktest.cpp src/sunclock.cpp
        TEST_NAME sunclocktest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus KF6::ConfigCore)
    target_include_directories(sunclocktest PRIVATE src)
    ecm_add_test(autotests/notificationtargettest.cpp
        TEST_NAME notificationtargettest
        LINK_LIBRARIES Qt6::Test Qt6::Qml)
    target_compile_definitions(notificationtargettest PRIVATE
        TARGET_JS="${CMAKE_CURRENT_SOURCE_DIR}/src/qml/NotificationTarget.js")
    ecm_add_test(autotests/notificationpopuppolicytest.cpp src/notificationlog.cpp
        TEST_NAME notificationpopuppolicytest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui Qt6::Qml)
    target_compile_definitions(notificationpopuppolicytest PRIVATE
        TARGET_JS="${CMAKE_CURRENT_SOURCE_DIR}/src/qml/NotificationPopupPolicy.js")
    target_include_directories(notificationpopuppolicytest PRIVATE src)
    ecm_add_test(autotests/screenguardtest.cpp src/screenguard.cpp
        TEST_NAME screenguardtest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui Qt6::GuiPrivate Qt6::Quick Qt6::QuickPrivate Qt6::WaylandClientPrivate Wayland::Client)
    target_include_directories(screenguardtest PRIVATE src)
    set_tests_properties(screenguardtest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
    ecm_add_test(autotests/soundmarkpolicytest.cpp
        TEST_NAME soundmarkpolicytest
        LINK_LIBRARIES Qt6::Test Qt6::Qml)
    target_compile_definitions(soundmarkpolicytest PRIVATE
        TARGET_JS="${CMAKE_CURRENT_SOURCE_DIR}/src/qml/SoundMarkPolicy.js")
    ecm_add_test(autotests/dndscheduletest.cpp src/dndschedule.cpp
        TEST_NAME dndscheduletest
        LINK_LIBRARIES Qt6::Test Qt6::Core KF6::ConfigCore KF6::I18n)
    target_include_directories(dndscheduletest PRIVATE src)
    ecm_add_test(autotests/updatesnotifiertest.cpp src/updatesnotifier.cpp src/updatesstatus.cpp
        TEST_NAME updatesnotifiertest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus KF6::ConfigCore KF6::I18n KF6::KIOGui)
    target_include_directories(updatesnotifiertest PRIVATE src)
    ecm_add_test(autotests/systemsoundstest.cpp src/systemsounds.cpp
        TEST_NAME systemsoundstest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus KF6::ConfigCore)
    target_include_directories(systemsoundstest PRIVATE src)
    ecm_add_test(autotests/batteryalerttest.cpp src/batteryalert.cpp src/systemsounds.cpp
        TEST_NAME batteryalerttest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus KF6::ConfigCore KF6::I18n)
    target_include_directories(batteryalerttest PRIVATE src)
    ecm_add_test(autotests/webdownloadstest.cpp src/webdownloads.cpp
        TEST_NAME webdownloadstest
        LINK_LIBRARIES Qt6::Test Qt6::Core KF6::I18n)
    target_include_directories(webdownloadstest PRIVATE src)
    ecm_add_test(autotests/notificationlogtest.cpp src/notificationlog.cpp
        TEST_NAME notificationlogtest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(notificationlogtest PRIVATE src)
    # The desktop's icons: their order, their places and where the keys go
    # (no desktop needed), then the model on a real folder.
    ecm_add_test(autotests/desktoplayouttest.cpp
        TEST_NAME desktoplayouttest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(desktoplayouttest PRIVATE src)
    ecm_add_test(autotests/desktopmodeltest.cpp src/desktopmodel.cpp src/appsmodel.cpp src/gpuchoice.cpp
        TEST_NAME desktopmodeltest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui Qt6::Widgets Qt6::DBus KF6::ConfigCore KF6::I18n KF6::IconThemes KF6::Service KF6::Solid KF6::KIOCore KF6::KIOGui KF6::KIOWidgets)
    target_include_directories(desktopmodeltest PRIVATE src)
    set_tests_properties(desktopmodeltest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
    ecm_add_test(autotests/artworkaccenttest.cpp src/artworkaccent.cpp
        TEST_NAME artworkaccenttest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui)
    target_include_directories(artworkaccenttest PRIVATE src)
    set_tests_properties(artworkaccenttest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")

    ecm_add_test(autotests/seekholdtest.cpp
        TEST_NAME seekholdtest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(seekholdtest PRIVATE src)

    ecm_add_test(autotests/pacedwritetest.cpp
        TEST_NAME pacedwritetest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(pacedwritetest PRIVATE src)

    ecm_add_test(autotests/systemvolumetest.cpp
        TEST_NAME systemvolumetest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(systemvolumetest PRIVATE src)
    ecm_add_test(autotests/gpuchoicetest.cpp src/gpuchoice.cpp
        TEST_NAME gpuchoicetest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus KF6::ConfigCore KF6::Service)
    target_include_directories(gpuchoicetest PRIVATE src)
    ecm_add_test(autotests/memorypolicytest.cpp src/memorypolicy.cpp
        TEST_NAME memorypolicytest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(memorypolicytest PRIVATE src)
    ecm_add_test(autotests/unresponsivetest.cpp src/unresponsivewindows.cpp
        TEST_NAME unresponsivetest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus)
    target_include_directories(unresponsivetest PRIVATE src)
    ecm_add_test(autotests/memoryguardtest.cpp src/memoryguard.cpp src/memorypolicy.cpp
        TEST_NAME memoryguardtest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui Qt6::DBus KF6::ConfigCore KF6::I18n KF6::Service KF6::GlobalAccel)
    target_include_directories(memoryguardtest PRIVATE src)
    ecm_add_test(autotests/superkeytest.cpp src/superkey.cpp
        TEST_NAME superkeytest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui Qt6::DBus KF6::ConfigCore KF6::I18n KF6::GlobalAccel)
    target_include_directories(superkeytest PRIVATE src)
    target_compile_definitions(gpuchoicetest PRIVATE SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}")
    ecm_add_test(autotests/controllayouttest.cpp
        TEST_NAME controllayouttest
        LINK_LIBRARIES Qt6::Test Qt6::Core KF6::ConfigCore)
    target_include_directories(controllayouttest PRIVATE src)
    ecm_add_test(autotests/crossfadeimagetest.cpp
        TEST_NAME crossfadeimagetest
        LINK_LIBRARIES Qt6::Test Qt6::Gui Qt6::Qml Qt6::Quick)
    target_compile_definitions(crossfadeimagetest PRIVATE
        CROSSFADE_QML="${CMAKE_CURRENT_SOURCE_DIR}/src/qml/CrossFadeImage.qml")
    set_tests_properties(crossfadeimagetest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
    ecm_add_test(autotests/wallpapertest.cpp src/shellsettings.cpp src/sunclock.cpp src/blurredimageprovider.cpp
        TEST_NAME wallpapertest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui Qt6::Quick Qt6::DBus KF6::ConfigCore KF6::ConfigGui KF6::Service KF6::KIOGui)
    target_include_directories(wallpapertest PRIVATE src)
    ecm_add_test(autotests/settingspagestest.cpp src/settingspages.cpp
        TEST_NAME settingspagestest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(settingspagestest PRIVATE src)
    ecm_add_test(autotests/spotlightfiltertest.cpp src/spotlightfilter.cpp src/appsmodel.cpp src/gpuchoice.cpp
        TEST_NAME spotlightfiltertest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui Qt6::DBus KF6::ConfigCore KF6::I18n KF6::IconThemes KF6::KIOCore KF6::KIOGui KF6::Runner KF6::Service)
    target_include_directories(spotlightfiltertest PRIVATE src)
    # "Add to Desktop": links, never copies, duplicates and numbered names.
    ecm_add_test(autotests/desktopshortcutstest.cpp src/desktopshortcuts.cpp src/appsmodel.cpp src/gpuchoice.cpp
        TEST_NAME desktopshortcutstest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui Qt6::DBus KF6::ConfigCore KF6::I18n KF6::IconThemes KF6::KIOCore KF6::KIOGui KF6::Service)
    target_include_directories(desktopshortcutstest PRIVATE src)
    ecm_add_test(autotests/autostarttest.cpp src/autostart.cpp
        TEST_NAME autostarttest
        LINK_LIBRARIES Qt6::Test Qt6::Core KF6::ConfigCore)
    target_include_directories(autostarttest PRIVATE src)
    # "Reopen windows when logging back in" (Nightly 3, Block 3, item 2):
    # the session manager's setting in ksmserverrc.
    ecm_add_test(autotests/sessionrestoretest.cpp src/sessionrestore.cpp
        TEST_NAME sessionrestoretest
        LINK_LIBRARIES Qt6::Test Qt6::Core KF6::ConfigCore)
    target_include_directories(sessionrestoretest PRIVATE src)
    ecm_add_test(autotests/desktopwidgetstest.cpp src/desktopwidgets.cpp src/bluetoothbattery.cpp
        TEST_NAME desktopwidgetstest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus Qt6::Network KF6::ConfigCore)
    target_include_directories(desktopwidgetstest PRIVATE src)
    ecm_add_test(autotests/bluetoothbatterytest.cpp src/bluetoothbattery.cpp
        TEST_NAME bluetoothbatterytest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus)
    target_include_directories(bluetoothbatterytest PRIVATE src)
    # The batteries of mice, keyboards, controllers and headsets from UPower
    # (ADR-0937): the rules on invented properties, and the D-Bus side
    # against a power service of its own on a bus of its own (without
    # dbus-run-session the second part skips).
    add_executable(powerdevicestest autotests/powerdevicestest.cpp src/powerdevices.cpp src/bluetoothbattery.cpp)
    target_include_directories(powerdevicestest PRIVATE src)
    target_link_libraries(powerdevicestest Qt6::Test Qt6::Core Qt6::DBus KF6::I18n)
    if(DBUS_RUN_SESSION)
        add_test(NAME powerdevicestest COMMAND ${DBUS_RUN_SESSION} -- $<TARGET_FILE:powerdevicestest>)
        set_tests_properties(powerdevicestest PROPERTIES ENVIRONMENT "POWERDEVICES_PRIVATE_BUS=1")
    else()
        add_test(NAME powerdevicestest COMMAND powerdevicestest)
    endif()
    # The power mode through power-profiles-daemon (ADR-0945), against a daemon
    # of its own on the private bus dbus-run-session gives (without it the
    # test skips).
    add_executable(powerprofiletest autotests/powerprofiletest.cpp src/powerprofile.cpp)
    target_include_directories(powerprofiletest PRIVATE src)
    target_link_libraries(powerprofiletest Qt6::Test Qt6::Core Qt6::DBus KF6::I18n)
    if(DBUS_RUN_SESSION)
        add_test(NAME powerprofiletest COMMAND ${DBUS_RUN_SESSION} -- $<TARGET_FILE:powerprofiletest>)
        set_tests_properties(powerprofiletest PROPERTIES ENVIRONMENT "POWERPROFILE_PRIVATE_BUS=1")
    else()
        add_test(NAME powerprofiletest COMMAND powerprofiletest)
    endif()
    # The cover with rounded corners, cut on the processor (ADR-0948).
    ecm_add_test(autotests/roundedimageprovidertest.cpp src/roundedimageprovider.cpp
        TEST_NAME roundedimageprovidertest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui Qt6::Quick)
    target_include_directories(roundedimageprovidertest PRIVATE src)
    ecm_add_test(autotests/actionregistrytest.cpp src/actionregistry.cpp
        TEST_NAME actionregistrytest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui Qt6::DBus KF6::ConfigCore KF6::CoreAddons KF6::GlobalAccel KF6::I18n KF6::KIOGui)
    target_include_directories(actionregistrytest PRIVATE src)
    set_tests_properties(actionregistrytest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
    # Restart into another system (ADR-0481): the helper's list, the
    # confirmation request, the restart and its cancellation, the Search
    # matching.
    ecm_add_test(autotests/othersystemstest.cpp src/othersystems.cpp src/othersystemrunner.cpp
        TEST_NAME othersystemstest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus KF6::CoreAddons KF6::I18n KF6::Runner)
    target_include_directories(othersystemstest PRIVATE src)
    ecm_add_test(autotests/traymenustest.cpp src/traymenus.cpp
        TEST_NAME traymenustest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Gui Qt6::Widgets)
    target_include_directories(traymenustest PRIVATE src)
    set_tests_properties(traymenustest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
    # Where popups stand beside a taskbar on each edge (ADR-0898).
    # The taskbar's widgets and background applications (ADR-0918).
    ecm_add_test(autotests/taskbarwidgetstest.cpp src/taskbarwidgetstore.cpp src/islandsources.cpp
        TEST_NAME taskbarwidgetstest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Qml KF6::ConfigCore KF6::I18n)
    target_include_directories(taskbarwidgetstest PRIVATE src)
    target_compile_definitions(taskbarwidgetstest PRIVATE FIT_JS="${CMAKE_CURRENT_SOURCE_DIR}/src/qml/TaskbarWidgetFit.js" KEYS_JS="${CMAKE_CURRENT_SOURCE_DIR}/src/qml/TrayKeys.js")
    ecm_add_test(autotests/taskbargeometrytest.cpp
        TEST_NAME taskbargeometrytest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::Qml)
    target_compile_definitions(taskbargeometrytest PRIVATE GEOMETRY_JS="${CMAKE_CURRENT_SOURCE_DIR}/src/qml/TaskbarGeometry.js")
    # Whisper (ADR-0475): which application a stream of sound belongs to and
    # how a wheel becomes steps of volume need no sound server; the second
    # test talks to a real one (it skips when there is none).
    ecm_add_test(autotests/appaudiomatchtest.cpp src/appaudiomatch.cpp
        TEST_NAME appaudiomatchtest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(appaudiomatchtest PRIVATE src)
    ecm_add_test(autotests/appaudiotest.cpp src/appaudio.cpp src/appaudiomatch.cpp
        TEST_NAME appaudiotest
        LINK_LIBRARIES Qt6::Test Qt6::Core KF6::PulseAudioQt)
    target_include_directories(appaudiotest PRIVATE src)
    ecm_add_test(autotests/mixerrowstest.cpp src/mixerrows.cpp
        TEST_NAME mixerrowstest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(mixerrowstest PRIVATE src)
    # The names and symbols of sound devices in the Sound page (ADR-0946).
    ecm_add_test(autotests/audiodevicenamestest.cpp src/audiodevicenames.cpp
        TEST_NAME audiodevicenamestest
        LINK_LIBRARIES Qt6::Test Qt6::Core KF6::I18n)
    target_include_directories(audiodevicenamestest PRIVATE src)
    # Twins (ADR-0472): the reader of a Windows program's version resource
    # and the matching against the list; the fixtures are made by
    # autotests/data/twins/make-fixtures.py.
    ecm_add_test(autotests/peversiontest.cpp windows/peversion.cpp
        TEST_NAME peversiontest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(peversiontest PRIVATE windows)
    target_compile_definitions(peversiontest PRIVATE SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}")
    # bottles.cpp asks NetworkManager over D-Bus whether the computer is
    # connected before it looks for the app, so the test needs D-Bus too.
    ecm_add_test(autotests/bottlestest.cpp windows/bottles.cpp
        TEST_NAME bottlestest
        LINK_LIBRARIES Qt6::Test Qt6::Core Qt6::DBus KF6::I18n KF6::CoreAddons PkgConfig::FLATPAK)
    target_include_directories(bottlestest PRIVATE windows)
    ecm_add_test(autotests/twinstest.cpp windows/twins.cpp windows/peversion.cpp
        TEST_NAME twinstest
        LINK_LIBRARIES Qt6::Test Qt6::Core)
    target_include_directories(twinstest PRIVATE windows)
    target_compile_definitions(twinstest PRIVATE SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}")
endif()

feature_summary(WHAT ALL FATAL_ON_MISSING_REQUIRED_PACKAGES)
