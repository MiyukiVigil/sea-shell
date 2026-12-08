// sea-shell 9.0 — Tide Marks: Local Activity Scrubber & Session Rewind (Super+Alt+T).
// Zero-pixel local breadcrumb timeline letting you jump back to workspaces & apps from earlier today.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

Scope {
    id: tm
    property bool active: false
    property var uiFor: function (scr) { return 1 }
    property var groups: []
    property int totalCount: 0
    property int hoursWindow: 12
    property string query: ""
    signal closed()

    readonly property string scriptPath: Qt.resolvedUrl("sea-tidemarks.py").toString().replace("file://", "")

    function open() {
        tm.active = true;
        tm.refresh();
    }
    function close() {
        tm.active = false;
        tm.closed();
    }
    function toggle() { if (tm.active) tm.close(); else tm.open() }
    function refresh() {
        loadProc.command = ["python3", tm.scriptPath, "timeline", "--hours", String(tm.hoursWindow)];
        loadProc.running = false;
        loadProc.running = true;
    }

    Process {
        id: loadProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    tm.groups = j.groups || [];
                    tm.totalCount = j.count || 0;
                } catch (e) { tm.groups = []; }
            }
        }
    }

    PanelWindow {
        id: win
        visible: tm.active
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:tidemarks"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: tm.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        MouseArea { anchors.fill: parent; onClicked: tm.close() }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - 64, 720)
            height: Math.min(parent.height - 96, 560)
            radius: Tok.rDrop
            color: Tok.surface
            border.width: 1; border.color: Tok.hairline

            MouseArea { anchors.fill: parent }

            Column {
                anchors { fill: parent; margins: 18 }
                spacing: 12

                Row {
                    width: parent.width; spacing: 10
                    Rectangle {
                        width: 36; height: 36; radius: 12; color: Tok.primaryContainer
                        Sym { anchors.centerIn: parent; text: "history"; sz: 20; color: Tok.containerInk }
                    }
                    Column {
                        width: parent.width - 210; spacing: 1; anchors.verticalCenter: parent.verticalCenter
                        Text { text: "Tide Marks"; color: Tok.ink; font.pixelSize: 16; font.family: Tok.sans; font.weight: Font.DemiBold }
                        Text { text: tm.totalCount + " local breadcrumbs · zero pixels stored"; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans }
                    }
                    Row {
                        spacing: 4; anchors.verticalCenter: parent.verticalCenter
                        Repeater {
                            model: [4, 12, 24]
                            delegate: Rectangle {
                                required property int modelData
                                width: 40; height: 28; radius: 14
                                color: tm.hoursWindow === modelData ? Tok.primaryContainer : Tok.wellFill
                                Text {
                                    anchors.centerIn: parent; text: modelData + "h"
                                    color: tm.hoursWindow === modelData ? Tok.containerInk : Tok.ink2
                                    font.pixelSize: 11; font.family: Tok.mono; font.weight: Font.DemiBold
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: { tm.hoursWindow = modelData; tm.refresh(); }
                                }
                            }
                        }
                        Rectangle {
                            width: 28; height: 28; radius: 14; color: Tok.wellFill
                            Sym { anchors.centerIn: parent; text: "close"; sz: 16; color: Tok.ink2 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: tm.close() }
                        }
                    }
                }

                // Filter box
                Rectangle {
                    width: parent.width; height: 36; radius: 18; color: Tok.wellFill
                    border.width: 1; border.color: qIn.activeFocus ? Tok.accent : Tok.hairline
                    Row {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                        spacing: 8
                        Sym { anchors.verticalCenter: parent.verticalCenter; text: "search"; sz: 16; color: Tok.ink3 }
                        TextInput {
                            id: qIn; width: parent.width - 28; anchors.verticalCenter: parent.verticalCenter
                            color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans
                            onTextChanged: tm.query = text.trim().toLowerCase()
                            Keys.onEscapePressed: tm.close()
                            Text { visible: !qIn.text; text: "Filter apps, window titles, or workspaces…"; color: Tok.ink3; font.pixelSize: 12; font.family: Tok.sans }
                        }
                    }
                }

                // Timeline list
                Flickable {
                    width: parent.width
                    height: parent.height - 104
                    contentHeight: listCol.implicitHeight
                    clip: true

                    Column {
                        id: listCol
                        width: parent.width; spacing: 12

                        Text {
                            visible: tm.groups.length === 0
                            width: parent.width; horizontalAlignment: Text.AlignHCenter; topPadding: 60
                            text: "No Tide Marks recorded in this window yet."
                            color: Tok.ink3; font.pixelSize: 13; font.family: Tok.sans
                        }

                        Repeater {
                            model: tm.groups
                            delegate: Column {
                                required property var modelData
                                width: parent.width; spacing: 6
                                Text {
                                    text: modelData.hour
                                    color: Tok.seaTone; font.pixelSize: 11; font.family: Tok.mono; font.weight: Font.Bold
                                }
                                Repeater {
                                    model: modelData.items || []
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool shown: tm.query === ""
                                            || (modelData.app || "").toLowerCase().indexOf(tm.query) >= 0
                                            || (modelData.title || "").toLowerCase().indexOf(tm.query) >= 0
                                            || (modelData.ws || "").toLowerCase().indexOf(tm.query) >= 0
                                        visible: shown
                                        width: parent.width; height: shown ? 42 : 0; radius: Tok.rRow
                                        color: rMa.containsMouse ? Tok.podFill : Tok.wellFill
                                        Behavior on color { ColorAnimation { duration: Tok.mFast } }

                                        Row {
                                            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                                            spacing: 10
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: modelData.clock || ""
                                                color: Tok.ink3; font.pixelSize: 11; font.family: Tok.mono
                                                width: 40
                                            }
                                            Rectangle {
                                                visible: (modelData.ws || "") !== ""
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: wsTxt.implicitWidth + 12; height: 20; radius: 10
                                                color: Tok.primaryContainer
                                                Text { id: wsTxt; anchors.centerIn: parent; text: "WS " + modelData.ws; color: Tok.containerInk; font.pixelSize: 10; font.family: Tok.mono; font.weight: Font.Bold }
                                            }
                                            Column {
                                                width: parent.width - 130; anchors.verticalCenter: parent.verticalCenter
                                                Text {
                                                    width: parent.width; elide: Text.ElideRight
                                                    text: modelData.title || modelData.app || "Activity"
                                                    color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium
                                                }
                                                Text {
                                                    width: parent.width; elide: Text.ElideRight
                                                    text: modelData.app || ""
                                                    color: Tok.ink3; font.pixelSize: 10; font.family: Tok.mono
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: rMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (modelData.addr && modelData.addr.indexOf("0x") === 0) {
                                                    Quickshell.execDetached(["hyprctl", "dispatch", "focuswindow", "address:" + modelData.addr]);
                                                } else if (modelData.ws) {
                                                    Quickshell.execDetached(["hyprctl", "dispatch", "workspace", String(modelData.ws)]);
                                                }
                                                tm.close();
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
