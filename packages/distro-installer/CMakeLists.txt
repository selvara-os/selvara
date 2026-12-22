# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The installer's own Calamares view modules: the notice pages (ADR-0204)
# and the Disk page (ADR-0410).
cmake_minimum_required(VERSION 3.20)
project(@DISTRO_ID@-installer-modules LANGUAGES CXX)

add_subdirectory(notice)
add_subdirectory(disk)
