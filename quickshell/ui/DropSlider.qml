import QtQuick

// Tok v2 Material 3 Expressive thick pill slider (Android Quick Settings volume/brightness style).
// Embeds the clickable icon inside the filled accent capsule with a crisp tabular readout on the right.
Item {
    id: sl
    property real value: 0
    property string icon: ""
    property bool muted: false
    property bool iconClickable: false
    property string readout: Math.round(clamp(value) * 100) + "%"
    property color fill: muted ? Tok.crit : Tok.accent
    property color fillInk: muted ? "#ffffff" : Tok.accentInk
    signal moved(real v)
    signal iconClicked()

    width: parent ? parent.width : 280
    height: 34
    implicitHeight: 34

    function clamp(v) { return Math.max(0, Math.min(1, isFinite(v) ? v : 0)) }
    readonly property real frac: clamp(value)

    // Full-capsule track
    Rectangle {
        id: track
        anchors.left: parent.left
        anchors.right: valLbl.visible ? valLbl.left : parent.right
        anchors.rightMargin: valLbl.visible ? 8 : 0
        anchors.verticalCenter: parent.verticalCenter
        height: 32; radius: 16
        color: Tok.wellFill
        clip: true

        // Filled accent capsule (never narrower than 32px so the icon always sits cleanly inside)
        Rectangle {
            readonly property real minW: 32
            width: Math.max(minW, minW + (track.width - minW) * sl.frac)
            height: parent.height; radius: 16
            color: sl.fill
            opacity: sl.muted ? 0.55 : 1
            Behavior on color { ColorAnimation { duration: Tok.mFast } }

            // Subtle trailing vertical grab pill inside the bar
            Rectangle {
                visible: parent.width > 42
                anchors.right: parent.right; anchors.rightMargin: 7
                anchors.verticalCenter: parent.verticalCenter
                width: 3; height: 12; radius: 1.5
                color: Tok.alpha(sl.fillInk, 0.55)
            }
        }

        // Drag area across the full track
        MouseArea {
            id: dragMa
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            function updateFrom(px) {
                var minW = 32;
                var usable = Math.max(1, track.width - minW);
                var v = sl.clamp((px - minW * 0.5) / usable);
                sl.moved(v);
            }
            onPressed: e => {
                if (sl.iconClickable && e.x <= 32) { sl.iconClicked(); return; }
                updateFrom(e.x);
            }
            onPositionChanged: e => { if (pressed && !(sl.iconClickable && e.x <= 24 && !dragMoved)) { dragMoved = true; updateFrom(e.x) } }
            onReleased: dragMoved = false
            property bool dragMoved: false
        }

        // Embedded icon on the left
        Text {
            visible: sl.icon !== ""
            x: 8; anchors.verticalCenter: parent.verticalCenter
            text: sl.icon
            font.family: "Material Symbols Rounded"
            font.variableAxes: ({ "FILL": 0, "wght": 500 })
            font.pixelSize: 17
            color: sl.fillInk
        }
    }

    Text {
        id: valLbl
        visible: sl.readout !== ""
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: 38; horizontalAlignment: Text.AlignRight
        text: sl.readout
        color: sl.muted ? Tok.crit : Tok.ink2
        font.family: Tok.sans; font.pixelSize: 12; font.weight: Font.DemiBold
        font.features: { "tnum": 1 }
    }
}
