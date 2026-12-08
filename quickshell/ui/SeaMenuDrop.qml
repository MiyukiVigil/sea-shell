// sea-shell — Sea System Menu dropdown (Tok v2 Material You × sea-shell).
// Uses a single zero-jump GlideHighlight pill behind rows so moving between items glides smoothly.
import QtQuick

Item {
    id: sm
    property var shellRoot: null
    implicitWidth: 230
    implicitHeight: smCol.implicitHeight

    GlideHighlight {
        id: smGlide
        fill: Tok.primaryContainer
        rad: Tok.rRow
    }

    Column {
        id: smCol
        width: sm.width
        spacing: 2

        Repeater {
            model: (shellRoot && shellRoot.seaMenuItems) ? shellRoot.seaMenuItems : []
            delegate: Item {
                id: smRow
                required property var modelData
                readonly property bool isSep: !!modelData.sep
                readonly property bool lit: !smRow.isSep && smGlide._shown && smGlide._target === smRow
                width: smCol.width
                height: isSep ? 10 : 32

                Rectangle {
                    visible: smRow.isSep
                    anchors.verticalCenter: parent.verticalCenter
                    x: 10; width: Math.max(0, parent.width - 20); height: 1
                    color: Tok.hairline
                }
                SeaLogo {
                    visible: !smRow.isSep && smRow.modelData.id === "about"
                    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                    size: 16; accent: smRow.lit ? Tok.containerInk : Tok.accent
                }
                Text {
                    visible: !smRow.isSep && smRow.modelData.id !== "about"
                    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                    text: modelData.icon || ""
                    font.family: "Material Symbols Rounded"
                    font.variableAxes: ({ "FILL": 0, "wght": 500 })
                    font.pixelSize: 16
                    color: smRow.lit ? Tok.containerInk : Tok.ink2
                    Behavior on color { ColorAnimation { duration: Tok.mMicro } }
                }
                Text {
                    visible: !smRow.isSep
                    anchors {
                        left: parent.left; leftMargin: 36
                        right: smKeyBadge.visible ? smKeyBadge.left : parent.right; rightMargin: 10
                        verticalCenter: parent.verticalCenter
                    }
                    elide: Text.ElideRight
                    text: modelData.label || ""
                    color: smRow.lit ? Tok.containerInk : Tok.ink
                    font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium
                    Behavior on color { ColorAnimation { duration: Tok.mMicro } }
                }
                Rectangle {
                    id: smKeyBadge
                    visible: !smRow.isSep && !!modelData.key
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    width: smKeyT.implicitWidth + 10; height: 20; radius: 6
                    color: smRow.lit ? Tok.alpha(Tok.containerInk, 0.14) : Tok.wellFill
                    Behavior on color { ColorAnimation { duration: Tok.mMicro } }
                    Text {
                        id: smKeyT; anchors.centerIn: parent
                        text: modelData.key || ""
                        color: smRow.lit ? Tok.containerInk : Tok.ink3
                        font.pixelSize: 10; font.family: Tok.mono; font.weight: Font.Medium
                    }
                }
                MouseArea {
                    id: smMa; anchors.fill: parent; hoverEnabled: true
                    enabled: !smRow.isSep
                    cursorShape: Qt.PointingHandCursor
                    onEntered: smGlide.track(smRow)
                    onExited: smGlide.leave(smRow)
                    onClicked: {
                        smGlide.reset();
                        if (shellRoot) shellRoot.seaMenuRun(modelData.id);
                    }
                }
            }
        }
    }
}
