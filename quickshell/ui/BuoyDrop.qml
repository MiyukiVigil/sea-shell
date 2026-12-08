// sea-shell 9.0 — Buoys Live Activity Popover (Tok v2 Material You × sea-shell).
// Lists active long-running tasks (builds, file transfers, updates, phone sync) and recent completions.
import QtQuick
import Quickshell

Column {
    id: bd
    property var shellRoot: null
    spacing: 10

    readonly property var items: (shellRoot && shellRoot.buoys) ? shellRoot.buoys : []
    readonly property int activeCount: {
        var n = 0;
        for (var i = 0; i < bd.items.length; i++) if (bd.items[i].state === "running") n++;
        return n;
    }

    function fmtElapsed(ms) {
        var s = Math.max(0, Math.floor((Date.now() - ms) / 1000));
        if (s < 60) return s + "s";
        var m = Math.floor(s / 60);
        return m + "m " + (s % 60) + "s";
    }

    DropHeader {
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        icon: "tsunami"
        title: "Live Buoys"
        status: bd.activeCount > 0
            ? (bd.activeCount + " active task" + (bd.activeCount > 1 ? "s" : ""))
            : (bd.items.length > 0 ? "Recent completions" : "All calm · no active jobs")
        tone: bd.activeCount > 0 ? "accent" : "neutral"
        value: bd.activeCount > 0 ? String(bd.activeCount) : ""
        actionIcon: bd.items.length > 0 ? "clear_all" : ""
        onAction: if (shellRoot) shellRoot.clearBuoys()
    }

    Rectangle {
        visible: bd.items.length === 0
        width: parent.width; height: 76; radius: Tok.rPod; color: Tok.wellFill
        Column {
            anchors.centerIn: parent; spacing: 4
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "No background jobs floating"
                color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Long builds, sea-files transfers & CLI hooks appear here"
                color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans
            }
        }
    }

    Column {
        visible: bd.items.length > 0
        width: parent.width; spacing: 6
        Repeater {
            model: bd.items
            delegate: Rectangle {
                required property var modelData
                readonly property bool running: modelData.state === "running"
                readonly property bool failed: modelData.state === "fail"
                readonly property color toneCol: running ? Tok.accent : (failed ? Tok.crit : Tok.ok)
                width: parent.width
                height: rowCol.implicitHeight + 18
                radius: Tok.rPod
                color: bMa.containsMouse ? Tok.podFill : Tok.wellFill
                Behavior on color { ColorAnimation { duration: Tok.mFast } }

                Column {
                    id: rowCol
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                    spacing: 6

                    Row {
                        width: parent.width; spacing: 9
                        Rectangle {
                            width: 30; height: 30; radius: 10
                            color: Tok.alpha(toneCol, Tok.light ? 0.14 : 0.22)
                            anchors.verticalCenter: parent.verticalCenter
                            Sym {
                                anchors.centerIn: parent
                                text: running ? "waves" : (failed ? "error" : "check_circle")
                                sz: 16; color: toneCol
                            }
                        }
                        Column {
                            width: parent.width - 76; spacing: 1; anchors.verticalCenter: parent.verticalCenter
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: modelData.label || "Task"
                                color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold
                            }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: running
                                    ? ((modelData.pct > 0 ? modelData.pct + "% · " : "") + bd.fmtElapsed(modelData.startedAt))
                                    : (failed ? "Exited with error" : "Completed")
                                color: running ? Tok.ink2 : toneCol
                                font.pixelSize: 10; font.family: Tok.mono
                            }
                        }
                        Rectangle {
                            width: 26; height: 26; radius: 13
                            anchors.verticalCenter: parent.verticalCenter
                            color: xMa.containsMouse ? Tok.alpha(Tok.crit, 0.20) : "transparent"
                            Sym { anchors.centerIn: parent; text: "close"; sz: 14; color: xMa.containsMouse ? Tok.crit : Tok.ink3 }
                            MouseArea {
                                id: xMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: if (shellRoot) shellRoot.dismissBuoy(modelData.id)
                            }
                        }
                    }

                    // Progress track when running and percentage reported
                    Rectangle {
                        visible: running && modelData.pct > 0
                        width: parent.width; height: 5; radius: 3; color: Tok.track
                        Rectangle {
                            width: parent.width * Math.max(0.03, Math.min(1.0, (modelData.pct || 0) / 100.0))
                            height: parent.height; radius: 3; color: Tok.accent
                            Behavior on width { NumberAnimation { duration: Tok.mFast } }
                        }
                    }
                }

                MouseArea {
                    id: bMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; z: -1
                    onClicked: {
                        if (!shellRoot) return;
                        if (modelData.source && modelData.source.indexOf("0x") === 0) {
                            Quickshell.execDetached(["hyprctl", "dispatch", "focuswindow", "address:" + modelData.source]);
                            shellRoot.openPop = "";
                        } else if (modelData.source === "sea-files") {
                            Quickshell.execDetached(["hyprctl", "dispatch", "focuswindow", "class:org.seashell.Files"]);
                            shellRoot.openPop = "";
                        }
                    }
                }
            }
        }
    }
}
