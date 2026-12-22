import QtQml
import org.kde.taskmanager as TaskManager

// Asks KWin for a PipeWire stream of an output and prints its node id.
QtObject {
    property var request: TaskManager.ScreencastingRequest {
        id: request
        outputName: Qt.application.arguments[Qt.application.arguments.length - 1]
        onNodeIdChanged: console.log("NODE " + request.nodeId)
    }
}
