file(READ "${MAIN_QML}" main_qml)

foreach(required
        "pageId: \"transfer-data\""
        "title: i18nc(\"@title\", \"Transfer Your Data\")"
        "Backend.openApp(\"migration\")"
        "i18nc(\"@action:button\", \"Set Up as New\")")
    string(FIND "${main_qml}" "${required}" position)
    if(position EQUAL -1)
        message(FATAL_ERROR "Welcome transfer-step contract missing: ${required}")
    endif()
endforeach()

string(FIND "${main_qml}" "pageId: \"transfer-data\"" transfer_position)
string(FIND "${main_qml}" "pageId: \"done\"" done_position)
if(done_position EQUAL -1 OR transfer_position GREATER done_position)
    message(FATAL_ERROR "The optional transfer step must appear before the final setup page")
endif()
