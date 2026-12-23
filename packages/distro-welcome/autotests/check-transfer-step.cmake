file(READ "${MAIN_QML}" main_qml)

foreach(required
        "pageId: \"transfer-data\""
        "title: i18nc(\"@title\", \"Bring your things with you\")"
        "Backend.openApp(\"migration\")"
        "i18nc(\"@action:button\", \"Bring My Things\")")
    string(FIND "${main_qml}" "${required}" position)
    if(position EQUAL -1)
        message(FATAL_ERROR "Welcome transfer-step contract missing: ${required}")
    endif()
endforeach()

string(FIND "${main_qml}" "pageId: \"transfer-data\"" transfer_position)
string(FIND "${main_qml}" "pageId: \"appearance\"" appearance_position)
if(appearance_position EQUAL -1 OR transfer_position GREATER appearance_position)
    message(FATAL_ERROR "The optional transfer step must come right after the greeting")
endif()
