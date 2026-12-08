import QtQuick
import QtQuick.Layouts

// Clean macOS action row inside a settings card.
RowLayout {
    id: r2
    property string icon: ""
    property string label: ""
    property string cmd: ""
    property bool quitAfter: false
    property color tint: Tok.accent
    readonly property var _glide: (parent && parent._glide) ? parent._glide
        : (parent && parent.parent && parent.parent._glide) ? parent.parent._glide
        : (parent && parent.parent && parent.parent.parent && parent.parent.parent._glide) ? parent.parent.parent._glide : null
    Layout.fillWidth: true

    Rectangle {
        id: r2Bg
        Layout.fillWidth: true
        implicitHeight: 38
        radius: 8
        color: r2._glide ? "transparent" : (rma.containsMouse ? root.rowHover : "transparent")
        Behavior on color { ColorAnimation { duration: Tok.mMicro } }

        RowLayout {
            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
            spacing: 10
            Sym { text: r2.icon; sz: 17; color: r2.tint }
            Text {
                text: r2.label
                color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans
                elide: Text.ElideRight; Layout.fillWidth: true
            }
            Sym { text: "chevron_right"; sz: 16; color: Tok.ink3 }
        }
        MouseArea {
            id: rma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: if (r2._glide) r2._glide.track(r2Bg)
            onExited: if (r2._glide) r2._glide.leave(r2Bg)
            onClicked: {
                if (r2._glide) r2._glide.reset();
                root.run(r2.cmd);
                if (r2.quitAfter) root.closePanel();
            }
        }
    }
}
