# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The half of Quick Look's dialog plugin that every Qt program loads must stay
# small: QtCore and QtGui, never widgets, QML, D-Bus or KDE libraries. And the
# session's environment file must keep a value that was already there.
execute_process(COMMAND objdump -p ${STUB} OUTPUT_VARIABLE headers RESULT_VARIABLE status)
if(NOT status EQUAL 0)
    message(FATAL_ERROR "objdump failed on ${STUB}")
endif()
string(REGEX MATCHALL "NEEDED +lib[^\n]+" needed "${headers}")
foreach(line IN LISTS needed)
    if(line MATCHES "libQt6(Widgets|DBus|Qml|Quick)|libKF6")
        message(FATAL_ERROR "the stub loaded into every program links: ${line}")
    endif()
endforeach()
file(STRINGS ${ENVFILE} assignment REGEX "^QT_QPA_GENERIC_PLUGINS=")
if(NOT assignment MATCHES "\\$\\{QT_QPA_GENERIC_PLUGINS:\\+\\$QT_QPA_GENERIC_PLUGINS,\\}")
    message(FATAL_ERROR "the environment file replaces an existing value: ${assignment}")
endif()
