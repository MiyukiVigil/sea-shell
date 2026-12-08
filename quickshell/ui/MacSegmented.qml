import QtQuick
import QtQuick.Layouts

// Authentic macOS segmented control: recessed track with elevated active segment.
Rectangle {
    id: seg
    // model: [{ k, l, i? }]
    property var model: []
    property var value: ""
    signal picked(var key)

    Layout.fillWidth: true
    implicitHeight: 34
    radius: 17
    color: Tok.wellFill

    readonly property int selectedIndex: {
        for (var i = 0; i < model.length; i++) {
            if (model[i].k === value) return i;
        }
        return -1;
    }

    // Sliding active capsule
    Rectangle {
        visible: seg.selectedIndex >= 0 && seg.model.length > 0
        y: 3
        height: parent.height - 6
        width: seg.model.length > 0 ? (parent.width - 6) / seg.model.length : 0
        x: 3 + Math.max(0, seg.selectedIndex) * width
        radius: 14
        color: Tok.primaryContainer
        Behavior on x { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 3
        spacing: 0
        Repeater {
            model: seg.model
            delegate: Item {
                id: cell
                required property var modelData
                required property int index
                readonly property bool sel: seg.value === modelData.k
                Layout.fillWidth: true
                Layout.fillHeight: true

                Row {
                    anchors.centerIn: parent
                    spacing: 5
                    Sym {
                        visible: !!(cell.modelData.i && cell.modelData.i.length)
                        anchors.verticalCenter: parent.verticalCenter
                        text: cell.modelData.i || ""
                        sz: 14
                        color: cell.sel ? Tok.containerInk : Tok.ink2
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: cell.modelData.l
                        color: cell.sel ? Tok.containerInk : Tok.ink2
                        font.pixelSize: 12
                        font.family: Tok.sans
                        font.weight: cell.sel ? 600 : 500
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: seg.picked(cell.modelData.k)
                }
            }
        }
    }
}
