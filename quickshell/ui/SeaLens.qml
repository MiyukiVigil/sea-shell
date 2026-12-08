// sea-shell 9.0 — Sea Lens: Selection-Aware Contextual Micro-Bar (Super+Shift+Space).
// Reads Wayland primary selection or clipboard, detects type (color, timestamp, URL, path,
// JSON, Base64, image, text), and offers instant 1-click contextual actions.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

Scope {
    id: lens
    property bool active: false
    property var uiFor: function (scr) { return 1 }
    property var data: ({ ok: false, kind: "", title: "", preview: "", raw: "", swatch: "", actions: [] })
    property string feedback: ""
    signal closed()

    readonly property string lensScript: Qt.resolvedUrl("sea-lens.py").toString().replace("file://", "")

    function open() {
        lens.feedback = "";
        lens.active = true;
        inspectProc.running = false;
        inspectProc.running = true;
    }
    function close() {
        lens.active = false;
        lens.closed();
    }
    function toggle() { if (lens.active) lens.close(); else lens.open() }

    Process {
        id: inspectProc
        command: ["python3", lens.lensScript, "inspect"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { lens.data = JSON.parse(text.trim() || "{}"); }
                catch (e) { lens.data = { ok: false, title: "Error", preview: "Could not read selection", actions: [] }; }
            }
        }
    }

    Process {
        id: actProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    lens.feedback = j.message || "Done";
                } catch (e) { lens.feedback = "Done"; }
                autoClose.restart();
            }
        }
    }
    Timer { id: autoClose; interval: 650; onTriggered: lens.close() }

    function runAction(actId) {
        actProc.command = ["python3", lens.lensScript, "run", actId, lens.data.raw || ""];
        actProc.running = false;
        actProc.running = true;
    }

    PanelWindow {
        id: win
        visible: lens.active
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:lens"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: lens.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        MouseArea {
            anchors.fill: parent
            onClicked: lens.close()
        }

        FocusScope {
            anchors.fill: parent
            focus: lens.active
            Keys.onEscapePressed: lens.close()
            Keys.onPressed: (e) => {
                var acts = (lens.data && lens.data.actions) ? lens.data.actions : [];
                if (e.key >= Qt.Key_1 && e.key <= Qt.Key_9) {
                    var idx = e.key - Qt.Key_1;
                    if (idx < acts.length) {
                        lens.runAction(acts[idx].id);
                        e.accepted = true;
                    }
                }
            }
        }

        Rectangle {
            id: card
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: Math.round(parent.height * 0.22)
            width: Math.min(parent.width - 40, Math.max(400, col.implicitWidth + 32))
            height: col.implicitHeight + 28
            radius: Tok.rDrop
            color: Tok.surface
            border.width: 1
            border.color: Tok.hairline

            MouseArea { anchors.fill: parent }

            Column {
                id: col
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 16; rightMargin: 16 }
                spacing: 12

                // Header + Preview
                Row {
                    width: parent.width; spacing: 10
                    Rectangle {
                        width: 34; height: 34; radius: 11
                        color: (lens.data && lens.data.swatch) ? lens.data.swatch : Tok.primaryContainer
                        border.width: (lens.data && lens.data.swatch) ? 1 : 0
                        border.color: Tok.hairline
                        anchors.verticalCenter: parent.verticalCenter
                        Sym {
                            visible: !(lens.data && lens.data.swatch)
                            anchors.centerIn: parent; sz: 18; color: Tok.containerInk
                            text: {
                                var k = lens.data ? lens.data.kind : "";
                                if (k === "url") return "link";
                                if (k === "path") return "folder_open";
                                if (k === "timestamp") return "schedule";
                                if (k === "json") return "data_object";
                                if (k === "base64") return "lock_open";
                                if (k === "image") return "image";
                                return "auto_awesome";
                            }
                        }
                    }
                    Column {
                        width: parent.width - 78; spacing: 2; anchors.verticalCenter: parent.verticalCenter
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: (lens.data && lens.data.title) ? lens.data.title : "Sea Lens"
                            color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: Font.DemiBold
                        }
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: lens.feedback !== "" ? lens.feedback : ((lens.data && lens.data.preview) ? lens.data.preview : "Reading selection…")
                            color: lens.feedback !== "" ? Tok.ok : Tok.ink2
                            font.pixelSize: 12; font.family: Tok.mono
                        }
                    }
                    Rectangle {
                        width: 28; height: 28; radius: 14
                        anchors.verticalCenter: parent.verticalCenter
                        color: cMa.containsMouse ? Tok.wellFill : "transparent"
                        Sym { anchors.centerIn: parent; text: "close"; sz: 16; color: Tok.ink3 }
                        MouseArea { id: cMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: lens.close() }
                    }
                }

                // Contextual action chips (1..N keyboard shortcuts!)
                Flow {
                    width: parent.width; spacing: 8
                    visible: lens.data && lens.data.actions && lens.data.actions.length > 0
                    Repeater {
                        model: (lens.data && lens.data.actions) ? lens.data.actions : []
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            width: aRow.implicitWidth + 22; height: 34; radius: 17
                            color: aMa.containsMouse ? Tok.accent : Tok.primaryContainer
                            Behavior on color { ColorAnimation { duration: Tok.mFast } }
                            Row {
                                id: aRow; anchors.centerIn: parent; spacing: 6
                                Sym { text: modelData.icon || "bolt"; sz: 15; color: aMa.containsMouse ? Tok.accentInk : Tok.containerInk; anchors.verticalCenter: parent.verticalCenter }
                                Text { text: modelData.label; color: aMa.containsMouse ? Tok.accentInk : Tok.containerInk; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                                Text { text: String(index + 1); color: Tok.alpha(aMa.containsMouse ? Tok.accentInk : Tok.containerInk, 0.55); font.pixelSize: 10; font.family: Tok.mono; anchors.verticalCenter: parent.verticalCenter }
                            }
                            MouseArea {
                                id: aMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: lens.runAction(modelData.id)
                            }
                        }
                    }
                }
            }
        }
    }
}
