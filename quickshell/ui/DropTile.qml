import QtQuick

// Tok v2 Material 3 Expressive quick-toggle tile.
// Morphs from rounded rectangle (off) to stadium pill (active), supports live subtitle and
// optional right drill-down chevron (e.g. Wi-Fi, Bluetooth, Game mode).
Rectangle {
    id: tile
    property string icon: ""
    property string label: ""
    property string sub: ""
    property bool active: false
    property bool hasMenu: false
    property bool tonal: false        // true: primaryContainer instead of full accent when active
    signal clicked()
    signal menuClicked()

    height: 52
    radius: tile.active ? 26 : Tok.rPod
    color: tile.active
        ? (tile.tonal ? Tok.primaryContainer : Tok.accent)
        : (ma.containsMouse || menuMa.containsMouse ? Tok.podFill : Tok.wellFill)
    border.width: 0
    scale: ma.pressed ? 0.97 : 1.0
    Behavior on radius { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: Tok.mFast } }
    Behavior on scale { NumberAnimation { duration: Tok.mMicro; easing.type: Easing.OutCubic } }

    readonly property color fg: tile.active ? (tile.tonal ? Tok.containerInk : Tok.accentInk) : Tok.ink
    readonly property color fgSub: tile.active ? Tok.alpha(fg, 0.78) : Tok.ink3

    MouseArea {
        id: ma
        anchors.fill: parent
        anchors.rightMargin: tile.hasMenu ? 30 : 0
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: tile.clicked()
    }

    // Icon badge
    Rectangle {
        id: icBox
        anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
        width: 30; height: 30; radius: tile.active ? 15 : 10
        color: tile.active ? Tok.alpha(tile.fg, 0.14) : Tok.alpha(Tok.ink, 0.05)
        Behavior on radius { NumberAnimation { duration: Tok.mFast } }
        Text {
            anchors.centerIn: parent; text: tile.icon
            font.family: "Material Symbols Rounded"
            font.variableAxes: ({ "FILL": 0, "wght": 500 })
            font.pixelSize: 17; color: tile.active ? tile.fg : Tok.ink2
        }
    }

    Column {
        anchors.left: icBox.right; anchors.leftMargin: 8
        anchors.right: tile.hasMenu ? menuBtn.left : parent.right; anchors.rightMargin: tile.hasMenu ? 2 : 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0
        Text {
            width: parent.width; elide: Text.ElideRight; text: tile.label
            color: tile.fg; font.family: Tok.sans; font.pixelSize: 12; font.weight: Font.DemiBold
        }
        Text {
            visible: tile.sub !== ""
            width: parent.width; elide: Text.ElideRight; text: tile.sub
            color: tile.fgSub; font.family: Tok.sans; font.pixelSize: 10
        }
    }

    // Optional right drill-down chevron
    Item {
        id: menuBtn
        visible: tile.hasMenu
        anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
        width: 30
        Rectangle {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            width: 1; height: 18; color: Tok.alpha(tile.fg, 0.16)
        }
        Text {
            anchors.centerIn: parent; text: "chevron_right"
            font.family: "Material Symbols Rounded"
            font.variableAxes: ({ "FILL": 0, "wght": 500 })
            font.pixelSize: 16; color: tile.fgSub
        }
        MouseArea {
            id: menuMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: tile.menuClicked()
        }
    }
}
