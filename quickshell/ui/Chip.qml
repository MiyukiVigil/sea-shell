import QtQuick
import QtQuick.Layouts

// Refined macOS selectable option pill.
Rectangle {
    id: ch
    scale: chMa.pressed ? 0.97 : 1
    Behavior on scale { NumberAnimation { duration: Tok.mMicro; easing.type: Easing.OutCubic } }
    property string label: ""
    property string icon: ""
    property string labelFont: Tok.sans
    property bool on: false
    signal picked()

    implicitWidth: chRow.implicitWidth + 24
    implicitHeight: 30
    radius: 15
    color: on ? Tok.primaryContainer
         : (chMa.containsMouse ? Tok.podFill : Tok.wellFill)
    Behavior on color { ColorAnimation { duration: Tok.mMicro } }

    Row {
        id: chRow
        anchors.centerIn: parent
        spacing: 5
        Sym {
            visible: ch.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: ch.icon; sz: 14
            color: ch.on ? Tok.containerInk : Tok.ink2
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: Tok.cap(ch.label)
            color: ch.on ? Tok.containerInk : Tok.ink
            font.pixelSize: 12; font.family: ch.labelFont
            font.weight: ch.on ? 600 : 500
        }
    }
    MouseArea {
        id: chMa
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: ch.picked()
    }
}
