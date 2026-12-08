// sea-shell 9.0 — Controller & Keyboard Game Radial Wheel (Tok v2).
// Translucent 6-slice radial wheel over fullscreen games for sub-second mid-game actions.
// Trigger via `qs -c sea-shell ipc call radial toggle` (or controller chord / keybind).
import Quickshell
import Quickshell.Wayland
import QtQuick

Scope {
    id: rad
    property bool active: false
    property var uiFor: function (scr) { return 1 }
    property int sel: 0
    signal closed()

    readonly property var slices: [
        { k: "replay", i: "history",          l: "Save Replay",  sub: "Last 30s clip" },
        { k: "hud",    i: "speed",            l: "Mini HUD",     sub: "Toggle sea-shell HUD" },
        { k: "fan",    i: "mode_fan",         l: "Cycle Fans",   sub: "Auto / Quiet / Max" },
        { k: "mic",    i: "mic_off",          l: "Mute Mic",     sub: "Toggle input" },
        { k: "sink",   i: "headphones",       l: "Audio Output", sub: "Switch speaker/headset" },
        { k: "shot",   i: "add_a_photo",      l: "Shot → Phone", sub: "Capture & push" }
    ]

    function open() { rad.sel = 0; rad.active = true }
    function close() { rad.active = false; rad.closed() }
    function toggle() { if (rad.active) rad.close(); else rad.open() }

    function trigger(index) {
        if (index < 0 || index >= rad.slices.length) return;
        var k = rad.slices[index].k;
        var dir = Qt.resolvedUrl(".").toString().replace("file://", "");
        if (k === "replay") {
            Quickshell.execDetached(["sh", "-c", "\"" + dir + "sea-replay.sh\" save && qs -c sea-shell ipc call replaytrim open"]);
        } else if (k === "hud") {
            Quickshell.execDetached(["qs", "-c", "sea-shell", "ipc", "call", "gamehud", "toggle"]);
        } else if (k === "fan") {
            Quickshell.execDetached(["sh", dir + "sea-fancurve.sh", "cycle"]);
        } else if (k === "mic") {
            Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"]);
        } else if (k === "sink") {
            Quickshell.execDetached(["python3", dir + "sea-audio-scenes.py", "cycle-sink"]);
        } else if (k === "shot") {
            Quickshell.execDetached(["sh", "-c", "f=/tmp/sea-game-shot-$(date +%s).png && grim \"$f\" && \"" + dir + "sea-phone.sh\" send \"$f\""]);
        }
        rad.close();
    }

    PanelWindow {
        id: win
        visible: rad.active
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:radial"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: rad.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        MouseArea { anchors.fill: parent; onClicked: rad.close() }

        FocusScope {
            anchors.fill: parent; focus: rad.active
            Keys.onEscapePressed: rad.close()
            Keys.onLeftPressed: rad.sel = (rad.sel + rad.slices.length - 1) % rad.slices.length
            Keys.onRightPressed: rad.sel = (rad.sel + 1) % rad.slices.length
            Keys.onReturnPressed: rad.trigger(rad.sel)
            Keys.onSpacePressed: rad.trigger(rad.sel)
            Keys.onPressed: (e) => {
                if (e.key >= Qt.Key_1 && e.key <= Qt.Key_6) {
                    rad.trigger(e.key - Qt.Key_1);
                    e.accepted = true;
                }
            }
        }

        Item {
            id: wheel
            anchors.centerIn: parent
            width: 390; height: 390

            // Center readout hub
            Rectangle {
                anchors.centerIn: parent
                width: 138; height: 138; radius: 69
                color: Tok.alpha(Tok.surface, 0.94)
                border.width: 2; border.color: Tok.accent
                Column {
                    anchors.centerIn: parent; spacing: 3; width: 118
                    Sym {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: rad.slices[rad.sel].i; sz: 26; color: Tok.accent
                    }
                    Text {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                        text: rad.slices[rad.sel].l
                        color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: Font.Bold
                    }
                    Text {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                        text: rad.slices[rad.sel].sub
                        color: Tok.ink2; font.pixelSize: 10; font.family: Tok.sans
                    }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: rad.trigger(rad.sel) }
            }

            // 6 radial satellite pods
            Repeater {
                model: rad.slices
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    readonly property real angle: (index * Math.PI * 2 / 6) - (Math.PI / 2)
                    readonly property bool active: rad.sel === index
                    width: 108; height: 64; radius: 22
                    x: (wheel.width - width) / 2 + Math.cos(angle) * 142
                    y: (wheel.height - height) / 2 + Math.sin(angle) * 142
                    color: active ? Tok.accent : Tok.alpha(Tok.surface, 0.90)
                    border.width: 1; border.color: active ? Tok.accent : Tok.hairline
                    scale: active ? 1.08 : 1.0
                    Behavior on scale { NumberAnimation { duration: Tok.mFast } }
                    Behavior on color { ColorAnimation { duration: Tok.mFast } }

                    Column {
                        anchors.centerIn: parent; spacing: 2; width: parent.width - 12
                        Sym {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.i; sz: 19
                            color: active ? Tok.accentInk : Tok.ink
                        }
                        Text {
                            width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                            text: modelData.l
                            color: active ? Tok.accentInk : Tok.ink2
                            font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold
                        }
                    }

                    MouseArea {
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onEntered: rad.sel = index
                        onClicked: rad.trigger(index)
                    }
                }
            }
        }
    }
}
