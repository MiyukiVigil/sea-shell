import QtQuick

// Tok v2 Material You × sea-shell dropdown header.
// Displays an optional leading tonal icon badge (or back arrow), crisp title + status caption,
// and on the right a tabular value pill, rounded action button, or Material 3 pill switch.
Column {
    id: h
    property string icon: ""                  // optional Material Symbols Rounded glyph badge
    property string backIcon: ""              // optional back button for nested drill-down views
    property string title: ""
    property string status: ""
    property string tone: "neutral"           // neutral | ok | warn | crit | accent
    property string value: ""                 // right-side tabular reading pill, e.g. "82%"
    property string actionIcon: ""            // right-side action button, e.g. "refresh"
    property bool actionBusy: false
    property bool hasSwitch: false
    property bool switchOn: false
    signal action()
    signal back()
    signal switched(bool on)

    width: parent ? parent.width : 280
    spacing: 4

    Item {
        width: parent.width
        height: 32

        Row {
            anchors.left: parent.left
            anchors.right: rightCtrls.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            // Optional back button (for drill-down sub-views)
            Rectangle {
                visible: h.backIcon !== ""
                width: 28; height: 28; radius: 14
                anchors.verticalCenter: parent.verticalCenter
                color: bkMa.containsMouse ? Tok.pillBg : Tok.wellFill
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                Text {
                    anchors.centerIn: parent; text: h.backIcon
                    font.family: "Material Symbols Rounded"
                    font.variableAxes: ({ "FILL": 0, "wght": 500 })
                    font.pixelSize: 17; color: bkMa.containsMouse ? Tok.accent : Tok.ink
                }
                MouseArea { id: bkMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: h.back() }
            }

            // Optional leading tonal squircle icon badge
            Rectangle {
                visible: h.icon !== "" && h.backIcon === ""
                width: 28; height: 28; radius: 10
                anchors.verticalCenter: parent.verticalCenter
                color: h.tone === "ok" ? Tok.okWash : h.tone === "warn" ? Tok.warnWash : h.tone === "crit" ? Tok.critWash : Tok.pillBg
                Text {
                    anchors.centerIn: parent; text: h.icon
                    font.family: "Material Symbols Rounded"
                    font.variableAxes: ({ "FILL": 0, "wght": 500 })
                    font.pixelSize: 16
                    color: h.tone === "ok" ? Tok.ok : h.tone === "warn" ? Tok.warn : h.tone === "crit" ? Tok.crit : Tok.accent
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(40, parent.width - (h.icon !== "" || h.backIcon !== "" ? 36 : 0))
                spacing: 0
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: h.title; color: Tok.ink
                    font.family: Tok.sans; font.pixelSize: 16; font.weight: Font.Bold
                }
                Text {
                    visible: h.status !== ""
                    width: parent.width; elide: Text.ElideRight
                    text: h.status
                    color: h.tone === "ok" ? Tok.ok : h.tone === "warn" ? Tok.warn : h.tone === "crit" ? Tok.crit : h.tone === "accent" ? Tok.accent : Tok.ink2
                    font.family: Tok.sans; font.pixelSize: 12; font.weight: h.tone !== "neutral" ? Font.Medium : Font.Normal
                }
            }
        }

        Row {
            id: rightCtrls
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            // Tabular value pill badge
            Rectangle {
                visible: h.value !== ""
                anchors.verticalCenter: parent.verticalCenter
                width: valT.implicitWidth + 14; height: 24; radius: 12
                color: h.tone === "ok" ? Tok.okWash : h.tone === "warn" ? Tok.warnWash : h.tone === "crit" ? Tok.critWash : Tok.pillBg
                Text {
                    id: valT; anchors.centerIn: parent; text: h.value
                    color: h.tone === "ok" ? Tok.ok : h.tone === "warn" ? Tok.warn : h.tone === "crit" ? Tok.crit : Tok.accent
                    font.family: Tok.sans; font.pixelSize: 12; font.weight: Font.Bold; font.features: { "tnum": 1 }
                }
            }

            // Rounded action button (e.g. refresh / settings)
            Rectangle {
                visible: h.actionIcon !== ""
                anchors.verticalCenter: parent.verticalCenter
                width: 28; height: 28; radius: 14
                color: am.containsMouse ? Tok.pillBg : Tok.wellFill
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                Text {
                    id: ai; anchors.centerIn: parent; text: h.actionIcon
                    font.family: "Material Symbols Rounded"
                    font.variableAxes: ({ "FILL": 0, "wght": 500 })
                    font.pixelSize: 16; color: am.containsMouse ? Tok.accent : Tok.ink2
                    RotationAnimation on rotation {
                        running: h.actionBusy; from: 0; to: 360; duration: 1000; loops: Animation.Infinite
                        onRunningChanged: if (!running) ai.rotation = 0
                    }
                }
                MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: h.action() }
            }

            // Material 3 pill switch
            Item {
                visible: h.hasSwitch
                anchors.verticalCenter: parent.verticalCenter
                width: 42; height: 24
                Rectangle {
                    anchors.fill: parent; radius: 12
                    color: h.switchOn ? Tok.accent : Tok.wellFill
                    border.width: h.switchOn ? 0 : 1.5
                    border.color: Tok.alpha(Tok.ink, 0.24)
                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                    Rectangle {
                        readonly property real sz: h.switchOn ? 18 : 14
                        width: sz; height: sz; radius: sz / 2
                        anchors.verticalCenter: parent.verticalCenter
                        x: h.switchOn ? parent.width - sz - 3 : 4
                        color: h.switchOn ? Tok.accentInk : Tok.ink2
                        Behavior on x { NumberAnimation { duration: Tok.mFast; easing.type: Easing.Bezier; easing.bezierCurve: Tok.mMove } }
                        Behavior on width { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }
                    }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: h.switched(!h.switchOn) }
            }
        }
    }

    Item { width: 1; height: 2 }
}
