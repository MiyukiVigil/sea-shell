// sea-shell — Power & Session dropdown (Tok v2 Material You × sea-shell).
// Lock & Suspend act immediately; Log out, Restart & Shut down require a brief hold.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.UPower

Column {
    id: pd
    property var shellRoot: null
    property bool active: false
    signal openFullMenu()
    spacing: 10

    property string up: ""
    property string laterAt: ""
    property string holdL: ""
    property real holdP: 0

    function go(c) {
        if (shellRoot) shellRoot.openPop = "";
        Quickshell.execDetached(["sh", "-c", c]);
    }
    function release() {
        if (holdP >= 0.999) return;
        pwrHold.stop();
        holdL = "";
        holdP = 0;
    }

    onActiveChanged: {
        release();
        if (active) { upProc.running = true; pwrLater.running = true; }
    }

    NumberAnimation {
        id: pwrHold; target: pd; property: "holdP"; from: 0; to: 1; duration: 750; easing.type: Easing.InOutQuad
        property string cmd: ""
        onFinished: if (pd.holdL !== "" && pd.holdP >= 0.999) { pd.holdL = ""; pd.holdP = 0; pd.go(cmd) }
    }

    Process {
        id: upProc
        command: ["awk", "{s=int($1); printf \"%dh %02dm\", s/3600, (s%3600)/60}", "/proc/uptime"]
        stdout: StdioCollector { onStreamFinished: pd.up = text.trim() }
    }
    Process {
        id: pwrLater
        command: ["systemctl", "--user", "show", "sea-shutdown.timer", "-p", "ActiveState", "-p", "NextElapseUSecRealtime", "--value"]
        stdout: StdioCollector {
            onStreamFinished: {
                var l = text.trim().split("\n");
                var m = (l[1] || "").match(/(\d\d:\d\d):\d\d/);
                pd.laterAt = (l[0] === "active" && m) ? m[1] : "";
            }
        }
    }

    // ---- User profile hero pod ----
    Rectangle {
        width: parent.width; height: Math.max(60, profCard.implicitHeight - 10); radius: Tok.rPod; color: Tok.wellFill
        ProfileCard {
            id: profCard
            anchors.fill: parent
            compact: true; flat: true
            profile: shellRoot ? shellRoot.userProfile : ({})
            subtitle: "Up " + (pd.up || "—") + (UPower.displayDevice && UPower.displayDevice.isLaptopBattery
                ? "  ·  " + Math.round((UPower.displayDevice.percentage || 0) * 100) + "%" : "")
        }
    }

    // ---- Instant actions (Lock & Suspend) ----
    Row {
        width: parent.width; spacing: 8
        Repeater {
            model: [
                { i: "lock",    l: "Lock",    c: (shellRoot ? shellRoot.seaScripts : "") + "sea-lock.sh" },
                { i: "bedtime", l: "Suspend", c: "systemctl suspend" }
            ]
            delegate: Rectangle {
                required property var modelData
                width: (pd.width - 8) / 2; height: 60; radius: qma.containsMouse ? 24 : Tok.rPod
                color: qma.pressed ? Tok.accent : (qma.containsMouse ? Tok.primaryContainer : Tok.wellFill)
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                Behavior on radius { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }
                Column {
                    anchors.centerIn: parent; spacing: 4
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.i
                        font.family: "Material Symbols Rounded"; font.variableAxes: ({ "FILL": 0, "wght": 500 })
                        font.pixelSize: 21
                        color: qma.pressed ? Tok.accentInk : (qma.containsMouse ? Tok.containerInk : Tok.ink2)
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.l
                        color: qma.pressed ? Tok.accentInk : (qma.containsMouse ? Tok.containerInk : Tok.ink)
                        font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold
                    }
                }
                MouseArea {
                    id: qma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: pd.go(modelData.c)
                }
            }
        }
    }

    // ---- Destructive hold-to-confirm pod ----
    Rectangle {
        width: parent.width; height: holdCol.implicitHeight + 12; radius: Tok.rPod; color: Tok.wellFill
        Item {
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
            height: holdCol.implicitHeight
            GlideHighlight { id: pwrGlide; fill: Tok.podFill; rad: Tok.rRow }
            Column {
                id: holdCol
                width: parent.width
                spacing: 2
                Repeater {
                    model: [
                        { i: "logout",             l: "Log out",   c: "systemctl --user is-active -q 'wayland-wm@*.service' && uwsm stop || { hyprctl dispatch 'hl.dsp.exit()'; sleep 3; loginctl terminate-session self; }", col: Tok.warn },
                        { i: "restart_alt",        l: "Restart",   c: "systemctl reboot", col: Tok.warn },
                        { i: "power_settings_new", l: "Shut down", c: "systemctl poweroff", col: Tok.crit }
                    ]
                    delegate: Rectangle {
                        id: pwrRow; required property var modelData
                        readonly property bool held: pd.holdL === modelData.l
                        width: parent.width; height: 40; radius: Tok.rRow
                        color: "transparent"

                        ClippingRectangle {
                            visible: pwrRow.held
                            anchors.fill: parent
                            radius: pwrRow.radius
                            color: "transparent"
                            Rectangle {
                                width: parent.width * pd.holdP
                                height: parent.height
                                color: Qt.rgba(modelData.col.r, modelData.col.g, modelData.col.b, 0.26)
                            }
                        }

                        Row {
                            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                            spacing: 10
                            Rectangle {
                                width: 28; height: 28; radius: 9; anchors.verticalCenter: parent.verticalCenter
                                color: (held || pw.containsMouse) ? Tok.alpha(modelData.col, 0.18) : Tok.alpha(Tok.ink, 0.06)
                                Text {
                                    anchors.centerIn: parent; text: modelData.i
                                    font.family: "Material Symbols Rounded"; font.variableAxes: ({ "FILL": 0, "wght": 500 })
                                    font.pixelSize: 16
                                    color: (held || pw.containsMouse) ? modelData.col : Tok.ink2
                                }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: held ? ("Keep holding to " + modelData.l.toLowerCase()) : modelData.l
                                color: held ? modelData.col : Tok.ink
                                font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium
                            }
                        }
                        Rectangle {
                            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            visible: pw.containsMouse && !held
                            width: holdChipT.implicitWidth + 12; height: 20; radius: 10
                            color: Tok.alpha(modelData.col, 0.14)
                            Text { id: holdChipT; anchors.centerIn: parent; text: "Hold"; color: modelData.col; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.DemiBold }
                        }
                        MouseArea {
                            id: pw; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onEntered: pwrGlide.track(pwrRow)
                            onExited: pwrGlide.leave(pwrRow)
                            onPressed: { pd.holdL = modelData.l; pwrHold.cmd = modelData.c; pwrHold.restart() }
                            onReleased: pd.release()
                            onCanceled: pd.release()
                        }
                    }
                }
            }
        }
    }

    // ---- Footer: scheduled shutdown cancel + More options ----
    Item {
        width: parent.width; height: 28
        Row {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            visible: pd.laterAt !== ""
            spacing: 6
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Off at " + pd.laterAt; color: Tok.warn; font.pixelSize: 11; font.family: Tok.mono; font.weight: Font.DemiBold
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: cxT.implicitWidth + 14; height: 24; radius: 12
                color: cxMa.containsMouse ? Tok.alpha(Tok.crit, 0.22) : Tok.wellFill
                Text { id: cxT; anchors.centerIn: parent; text: "Cancel"; color: Tok.ink; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.DemiBold }
                MouseArea {
                    id: cxMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Quickshell.execDetached(["sh", "-c", "systemctl --user stop sea-shutdown.timer && notify-send -i system-shutdown 'Shutdown cancelled'"]);
                        pd.laterAt = "";
                    }
                }
            }
        }
        Rectangle {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: moreLbl.implicitWidth + 18; height: 28; radius: 14
            color: moreMa.containsMouse ? Tok.podFill : Tok.wellFill
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            Text {
                id: moreLbl; anchors.centerIn: parent
                text: "More options ›"; color: moreMa.containsMouse ? Tok.ink : Tok.ink2
                font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium
            }
            MouseArea {
                id: moreMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: { if (shellRoot) shellRoot.openPop = ""; pd.openFullMenu() }
            }
        }
    }
}
