# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
# The plugin the module's qmldir names is there under the name Qt looks for.
file(READ "${DIR}/qmldir" qmldir)
if(NOT qmldir MATCHES "plugin ${NAME}[ \n]")
    message(FATAL_ERROR "qmldir names no plugin ${NAME}")
endif()
if(NOT EXISTS "${DIR}/lib${NAME}.so")
    message(FATAL_ERROR "${DIR}/lib${NAME}.so is missing")
endif()
