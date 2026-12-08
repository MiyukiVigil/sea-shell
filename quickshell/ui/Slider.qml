import QtQuick
import QtQuick.Layouts

// Authentic macOS slim slider (0..1)
Item {
    id: sl
    property real value: 0
    property color fill: Tok.accent
    signal moved(real v)
    implicitHeight: 22
    Layout.fillWidth: true
    function clamp(v) { return Math.max(0, Math.min(1, v)) }

    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width; height: 8; radius: 4
        color: Tok.track
        Rectangle {
            width: Math.max(8, track.width * sl.clamp(sl.value))
            height: parent.height; radius: 4
            color: sl.fill
        }
    }

    Rectangle {
        id: thumb
        width: 18; height: 18; radius: 9
        scale: slMa.pressed ? 1.12 : 1.0
        Behavior on scale { NumberAnimation { duration: Tok.mMicro; easing.type: Easing.OutCubic } }
        color: sl.fill
        anchors.verticalCenter: parent.verticalCenter
        x: Math.max(0, Math.min(sl.width - width, (sl.width - width) * sl.clamp(sl.value)))
        Rectangle {
            anchors.centerIn: parent
            width: 8; height: 8; radius: 4
            color: Tok.accentInk
        }
    }

    MouseArea {
        id: slMa
        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
        onPressed: (e) => { var v = sl.clamp(e.x / Math.max(1, sl.width)); sl.value = v; sl.moved(v) }
        onPositionChanged: (e) => { if (pressed) { var v = sl.clamp(e.x / Math.max(1, sl.width)); sl.value = v; sl.moved(v) } }
    }
}
