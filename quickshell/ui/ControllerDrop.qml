// sea-shell — Connected Controllers dropdown body (Tok v2 Material You × sea-shell).
import QtQuick

Column {
    id: cd
    property var shellRoot: null
    property var pads: []
    spacing: 10

    function familyLabel(fam) {
        if (fam === "switch2_pro") return "Switch 2 Pro";
        if (fam === "switch_pro")  return "Switch Pro";
        if (fam === "dualsense")   return "DualSense";
        if (fam === "xbox_series") return "Xbox Series";
        if (fam === "steamdeck")   return "Steam Deck";
        return "Controller";
    }

    function busLabel(bus) {
        return bus === "bluetooth" ? "Bluetooth" : bus === "usb" ? "USB" : "Wired";
    }

    function batTone(b) {
        if (!b) return "neutral";
        if (b.status === "Charging" || b.status === "Full") return "ok";
        if (b.pct <= 10) return "crit";
        if (b.pct <= 20) return "warn";
        return "accent";
    }

    function batColor(b) {
        var t = batTone(b);
        return t === "ok" ? Tok.ok : t === "crit" ? Tok.crit : t === "warn" ? Tok.warn : Tok.accent;
    }

    readonly property var lowestBat: {
        var best = null;
        for (var i = 0; i < cd.pads.length; i++) {
            var b = cd.pads[i].battery;
            if (!b) continue;
            if (!best || b.pct < best.pct) best = b;
        }
        return best;
    }

    DropHeader {
        backIcon: (cd.shellRoot && cd.shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (cd.shellRoot) cd.shellRoot.goBackPop()
        icon: "sports_esports"
        title: cd.pads.length > 1 ? "Controllers" : "Controller"
        status: cd.pads.length === 0
            ? "No controller connected"
            : (cd.pads.length === 1
                ? cd.familyLabel(cd.pads[0].family) + " · " + cd.busLabel(cd.pads[0].bus)
                : cd.pads.length + " connected")
        tone: cd.batTone(cd.lowestBat)
        value: cd.lowestBat ? (cd.lowestBat.pct + "%") : ""
        actionIcon: "tune"
        onAction: {
            if (cd.shellRoot) {
                cd.shellRoot.openPop = "";
                cd.shellRoot.openSettings(37);
            }
        }
    }

    Column {
        width: parent.width; spacing: 8
        visible: cd.pads.length > 0
        Repeater {
            model: cd.pads
            delegate: Rectangle {
                required property var modelData
                required property int index
                readonly property var b: modelData.battery || null
                readonly property bool canPing: !!modelData.rumble && !modelData.busy
                readonly property bool canDisc: !!(modelData.btDev && modelData.btDev.connected)
                width: cd.width
                implicitHeight: padCol.implicitHeight + 20
                radius: Tok.rPod
                color: Tok.wellFill

                Column {
                    id: padCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 11; topMargin: 10; bottomMargin: 10 }
                    spacing: 9

                    Row {
                        width: parent.width
                        spacing: 10

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 36; height: 36; radius: 11
                            color: Tok.alpha(cd.batColor(b), Tok.light ? 0.14 : 0.20)
                            Text {
                                anchors.centerIn: parent
                                text: "sports_esports"
                                font.family: "Material Symbols Rounded"
                                font.variableAxes: ({ "FILL": 0, "wght": 500 })
                                font.pixelSize: 19
                                color: cd.batColor(b)
                            }
                        }

                        Column {
                            width: parent.width - 46 - (rightCluster.visible ? rightCluster.implicitWidth + 8 : 0)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: modelData.name || "Controller"
                                color: Tok.ink
                                font.family: Tok.sans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: modelData.busy === "usbfs"
                                      ? (cd.familyLabel(modelData.family) + " · USB · Held by app")
                                      : (cd.familyLabel(modelData.family) + " · " + cd.busLabel(modelData.bus)
                                         + (b ? (" · " + b.pct + "%" + (b.status === "Charging" ? " ⚡" : "")) : ""))
                                color: modelData.busy === "usbfs" ? Tok.warn : Tok.ink3
                                font.family: Tok.sans
                                font.pixelSize: 10
                            }
                        }

                        Row {
                            id: rightCluster
                            visible: canPing || canDisc
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 5

                            Rectangle {
                                visible: canPing
                                width: 30; height: 30; radius: 15
                                color: pingMa.containsMouse ? Tok.primaryContainer : Tok.podFill
                                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                Text {
                                    anchors.centerIn: parent
                                    text: "vibration"
                                    font.family: "Material Symbols Rounded"
                                    font.variableAxes: ({ "FILL": 0, "wght": 500 })
                                    font.pixelSize: 16
                                    color: pingMa.containsMouse ? Tok.containerInk : Tok.ink2
                                }
                                MouseArea {
                                    id: pingMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: if (cd.shellRoot) cd.shellRoot.rumbleController(modelData.id, 75, 75, 260)
                                }
                            }

                            Rectangle {
                                visible: canDisc
                                width: 30; height: 30; radius: 15
                                color: discMa.containsMouse ? Tok.alpha(Tok.crit, 0.22) : Tok.podFill
                                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                Text {
                                    anchors.centerIn: parent
                                    text: "bluetooth_disabled"
                                    font.family: "Material Symbols Rounded"
                                    font.variableAxes: ({ "FILL": 0, "wght": 500 })
                                    font.pixelSize: 16
                                    color: discMa.containsMouse ? Tok.crit : Tok.ink2
                                }
                                MouseArea {
                                    id: discMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: if (modelData.btDev) modelData.btDev.disconnect()
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: !!b
                        width: parent.width
                        height: 6; radius: 3
                        color: Tok.track
                        Rectangle {
                            height: parent.height; radius: 3
                            width: parent.width * (b ? Math.max(0.04, Math.min(1, b.pct / 100)) : 0)
                            color: cd.batColor(b)
                            Behavior on width { NumberAnimation { duration: Tok.mBase; easing.type: Tok.mEase } }
                        }
                    }
                }
            }
        }
    }

    DropSection { text: "Actions" }

    Rectangle {
        width: parent.width
        height: actCol.implicitHeight + 12
        radius: Tok.rPod
        color: Tok.wellFill
        Column {
            id: actCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
            spacing: 2
            DropRow {
                icon: "gamepad"
                label: "Controller tester & settings"
                sub: "Live button, stick, trigger & rumble test"
                onClicked: {
                    if (cd.shellRoot) {
                        cd.shellRoot.openPop = "";
                        cd.shellRoot.openSettings(37);
                    }
                }
            }
            DropRow {
                icon: "sports_esports"
                label: "Open Big Picture"
                sub: "Console-style controller view"
                onClicked: {
                    if (cd.shellRoot) {
                        cd.shellRoot.openPop = "";
                        cd.shellRoot.openBigPicture();
                    }
                }
            }
        }
    }
}
