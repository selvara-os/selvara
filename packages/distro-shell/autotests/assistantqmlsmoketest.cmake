# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later

file(MAKE_DIRECTORY "${CONFIG_HOME}")
execute_process(
    COMMAND ${CMAKE_COMMAND} -E env
        "QT_QPA_PLATFORM=offscreen"
        "XDG_CONFIG_HOME=${CONFIG_HOME}"
        "${ASSISTANT_EXECUTABLE}"
    TIMEOUT 5
    RESULT_VARIABLE result
    OUTPUT_VARIABLE stdout
    ERROR_VARIABLE stderr
)

if("${result}" MATCHES "timeout")
    return()
endif()

if((stderr MATCHES "org.kde.kirigami" OR stderr MATCHES "org.selvara.design")
   AND stderr MATCHES "is not installed")
    message(STATUS "SKIP: QML runtime dependencies are absent in this build container")
    return()
endif()

message(FATAL_ERROR
    "Selvara Assistant did not stay open after loading its QML root. "
    "Result: ${result}\nstdout:\n${stdout}\nstderr:\n${stderr}")
