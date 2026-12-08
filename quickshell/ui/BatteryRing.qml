import QtQuick
import QtQuick.Shapes

// A Material You battery ring around the device's symbol, for the Batteries widget
// (MaterialWidget.qml). Its own file because an inline component added to a loaded file
// does not survive Quickshell's hot reload.
Item {
    id: ring
    property real value: 0
    property string icon: ""
    property color tint: "#63c7dd"
    property color track: Qt.rgba(0.5, 0.5, 0.5, 0.22)
    property color well: "transparent"
    property color ink: "white"
    property real stroke: 6
    property bool charging: false
    // what is drawn: eases toward value so a new reading sweeps rather than jumps
    property real shown: value
    Behavior on shown { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }

    Rectangle {
        visible: ring.well.a > 0.001
        anchors.centerIn: parent
        width: Math.max(0, ring.width - ring.stroke * 2.4)
        height: width
        radius: width / 2
        color: ring.well
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        visible: ring.width > ring.stroke * 2
        ShapePath {
            strokeColor: ring.track; strokeWidth: ring.stroke
            fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: ring.width / 2; centerY: ring.height / 2
                radiusX: ring.width / 2 - ring.stroke / 2; radiusY: radiusX
                startAngle: 0; sweepAngle: 360
            }
        }
        ShapePath {
            strokeColor: ring.tint; strokeWidth: ring.stroke
            fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: ring.width / 2; centerY: ring.height / 2
                radiusX: ring.width / 2 - ring.stroke / 2; radiusY: radiusX
                startAngle: -90
                sweepAngle: 3.6 * Math.max(1.5, Math.min(100, ring.shown))
            }
        }
    }

    Text {
        anchors.centerIn: parent
        text: ring.icon
        color: ring.ink
        font.family: "Material Symbols Rounded"
        font.variableAxes: ({ "FILL": 0, "wght": 500 })
        font.pixelSize: ring.width * 0.36
    }

    // Subtle charging spark badge tucked at the bottom rim of the ring
    Rectangle {
        visible: ring.charging && ring.width >= 44
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: -ring.stroke * 0.15
        width: Math.max(14, ring.width * 0.24)
        height: width
        radius: width / 2
        color: ring.tint
        Text {
            anchors.centerIn: parent
            text: "bolt"
            color: "#ffffff"
            font.family: "Material Symbols Rounded"
            font.variableAxes: ({ "FILL": 0, "wght": 600 })
            font.pixelSize: parent.width * 0.72
        }
    }
}
