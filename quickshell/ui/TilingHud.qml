// sea-shell 9.0 — Smart Tiling Recipes HUD (Super+Alt+G, Tok v2).
// Press 1-6 or click a visual zone card to snap the current workspace/window cleanly in Hyprland.
import Quickshell
import Quickshell.Wayland
import QtQuick

Scope {
    id: hud
    property bool active: false
    property var uiFor: function (scr) { return 1 }
    signal closed()

    readonly property var recipes: [
        { k: "split50",  n: "1", l: "50 / 50 Split",   sub: "Balanced side-by-side",  bars: [0.5, 0.5] },
        { k: "focus70",  n: "2", l: "70 / 30 Focus",   sub: "Main editor + docs",     bars: [0.7, 0.3] },
        { k: "docs30",   n: "3", l: "30 / 70 Review",  sub: "Sidebar + wide view",    bars: [0.3, 0.7] },
        { k: "master",   n: "4", l: "Master Stack",    sub: "Ultrawide master",       bars: [0.62, 0.38] },
        { k: "center75", n: "5", l: "Focus Float",     sub: "Centered 75% canvas",    bars: [0.12, 0.76, 0.12] },
        { k: "pip",      n: "6", l: "PiP Corner",      sub: "16:9 pinned overlay",    bars: [0.68, 0.32] }
    ]

    function open()   { hud.active = true }
    function close()  { hud.active = false; hud.closed() }
    function toggle() { if (hud.active) hud.close(); else hud.open() }
    function apply(k) {
        var sc = Qt.resolvedUrl("sea-tiling.sh").toString().replace("file://", "");
        Quickshell.execDetached(["sh", sc, k]);
        hud.close();
    }

    PanelWindow {
        id: win
        visible: hud.active
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:tiling"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: hud.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        MouseArea { anchors.fill: parent; onClicked: hud.close() }

        FocusScope {
            anchors.fill: parent; focus: hud.active
            Keys.onEscapePressed: hud.close()
            Keys.onPressed: (e) => {
                if (e.key >= Qt.Key_1 && e.key <= Qt.Key_6) {
                    hud.apply(hud.recipes[e.key - Qt.Key_1].k);
                    e.accepted = true;
                }
            }
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 600)
            height: col.implicitHeight + 36
            radius: Tok.rDrop
            color: Tok.surface
            border.width: 1; border.color: Tok.hairline

            MouseArea { anchors.fill: parent }

            Column {
                id: col
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 18; rightMargin: 18 }
                spacing: 14

                Row {
                    width: parent.width; spacing: 10
                    Rectangle {
                        width: 34; height: 34; radius: 11; color: Tok.primaryContainer
                        Sym { anchors.centerIn: parent; text: "grid_view"; sz: 18; color: Tok.containerInk }
                    }
                    Column {
                        width: parent.width - 76; anchors.verticalCenter: parent.verticalCenter
                        Text { text: "Smart Tiling Recipes"; color: Tok.ink; font.pixelSize: 15; font.family: Tok.sans; font.weight: Font.DemiBold }
                        Text { text: "Press 1–6 or click a recipe to arrange this workspace"; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans }
                    }
                    Rectangle {
                        width: 28; height: 28; radius: 14; color: Tok.wellFill
                        Sym { anchors.centerIn: parent; text: "close"; sz: 16; color: Tok.ink2 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: hud.close() }
                    }
                }

                Grid {
                    width: parent.width; columns: 3; columnSpacing: 10; rowSpacing: 10
                    Repeater {
                        model: hud.recipes
                        delegate: Rectangle {
                            required property var modelData
                            width: (parent.width - 20) / 3; height: 106; radius: Tok.rPod
                            color: zMa.containsMouse ? Tok.primaryContainer : Tok.wellFill
                            border.width: 1; border.color: zMa.containsMouse ? Tok.accent : Tok.hairline
                            Behavior on color { ColorAnimation { duration: Tok.mFast } }

                            Column {
                                anchors { fill: parent; margins: 10 }
                                spacing: 7
                                // Miniature schematic diagram of the tiling ratio
                                Row {
                                    width: parent.width; height: 42; spacing: 4
                                    Repeater {
                                        model: modelData.bars
                                        delegate: Rectangle {
                                            required property real modelData
                                            required property int index
                                            width: Math.max(12, (parent.width - 4 * (parent.children.length - 2)) * modelData)
                                            height: parent.height; radius: 6
                                            color: index === 0 ? Tok.accent : Tok.alpha(Tok.seaTone, 0.55)
                                            opacity: zMa.containsMouse ? 0.95 : 0.72
                                        }
                                    }
                                }
                                Row {
                                    width: parent.width; spacing: 6
                                    Text { text: modelData.n; color: Tok.accent; font.pixelSize: 11; font.family: Tok.mono; font.weight: Font.Bold }
                                    Text { width: parent.width - 16; elide: Text.ElideRight; text: modelData.l; color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold }
                                }
                                Text { width: parent.width; elide: Text.ElideRight; text: modelData.sub; color: Tok.ink2; font.pixelSize: 10; font.family: Tok.sans }
                            }

                            MouseArea {
                                id: zMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: hud.apply(modelData.k)
                            }
                        }
                    }
                }
            }
        }
    }
}
