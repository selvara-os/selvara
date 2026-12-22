# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The program that draws the pictures of Whisper and tries its keyboard
# (tests/whisper/shots.sh): the real QML of the dock menu and of the level
# and the mark, with the real translations, offscreen.
cmake_minimum_required(VERSION 3.25)
project(whisper-shots LANGUAGES CXX)
find_package(ECM REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})
find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Qml Quick)
find_package(KF6 REQUIRED COMPONENTS I18n)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_AUTOMOC ON)
add_executable(whisper-shots main.cpp)
target_link_libraries(whisper-shots PRIVATE Qt6::Core Qt6::Gui Qt6::GuiPrivate Qt6::Qml Qt6::Quick KF6::I18n KF6::I18nQml)
