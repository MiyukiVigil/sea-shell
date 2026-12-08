import QtQuick

// Tok v2 Material You × sea-shell dropdown list row.
// Borderless tonal pill row with a soft squircle icon well, active primaryContainer highlight,
// crisp tabular right-side readout/chip, and smooth hover-action reveal.
Rectangle {
    id: r
    property string icon: ""
    property string label: ""
    property string sub: ""                   // second line, e.g. "Paired · 82%"
    property string value: ""                 // right-side tabular reading, e.g. "48k"
    property string chip: ""                  // compact status pill, e.g. "Active"
    property string chipTone: "neutral"       // neutral | ok | warn | crit | accent
    property string tone: "neutral"           // optional icon tint: neutral | ok | warn | crit | accent
    property bool current: false
    property bool busy: false
    property bool dim: false
    property string hoverIcon: ""             // hover-only trailing icon, e.g. "link_off"
    property string hoverTone: "neutral"      // neutral | crit
    property var glide: null                  // optional shared GlideHighlight behind rows
    signal clicked()
    signal hoverAction()

    width: parent ? parent.width : 280
    height: r.sub !== "" ? 48 : 40
    radius: Tok.rRow
    color: r.current
        ? Tok.primaryContainer
        : (r.glide ? "transparent" : ((ma.containsMouse || ha.containsMouse) ? Tok.wellFill : "transparent"))
    border.width: 0
    opacity: r.dim ? 0.52 : 1
    Behavior on color { ColorAnimation { duration: Tok.mMicro } }

    MouseArea {
        id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onEntered: if (r.glide && !r.current) r.glide.track(r)
        onExited: if (r.glide) r.glide.leave(r)
        onClicked: r.clicked()
    }

    // Leading tonal squircle icon well
    Rectangle {
        id: icWell
        anchors.left: parent.left; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
        width: 30; height: 30; radius: 10
        color: r.current ? Tok.accent
             : r.tone === "ok" ? Tok.okWash
             : r.tone === "warn" ? Tok.warnWash
             : r.tone === "crit" ? Tok.critWash
             : r.tone === "accent" ? Tok.primaryContainer
             : Tok.wellFill
        Text {
            id: ic
            anchors.centerIn: parent
            text: r.icon
            font.family: "Material Symbols Rounded"
            font.variableAxes: ({ "FILL": 0, "wght": 500 })
            font.pixelSize: 17
            color: r.current ? Tok.accentInk
                 : r.tone === "ok" ? Tok.ok
                 : r.tone === "warn" ? Tok.warn
                 : r.tone === "crit" ? Tok.crit
                 : r.tone === "accent" ? Tok.containerInk
                 : Tok.ink2
            SequentialAnimation on opacity {
                running: r.busy; loops: Animation.Infinite
                NumberAnimation { to: 0.3; duration: 500 }
                NumberAnimation { to: 1; duration: 500 }
                onRunningChanged: if (!running) ic.opacity = 1
            }
        }
    }

    Row {
        id: right
        anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
        spacing: 6
        visible: !(r.hoverIcon !== "" && (ma.containsMouse || ha.containsMouse))

        Rectangle {
            visible: r.chip !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: chT.implicitWidth + 12; height: 20; radius: 10
            color: r.chipTone === "ok" ? Tok.okWash
                 : r.chipTone === "warn" ? Tok.warnWash
                 : r.chipTone === "crit" ? Tok.critWash
                 : r.chipTone === "accent" ? Tok.pillBg : Tok.wellFill
            Text {
                id: chT; anchors.centerIn: parent; text: r.chip
                color: r.chipTone === "ok" ? Tok.ok
                     : r.chipTone === "warn" ? Tok.warn
                     : r.chipTone === "crit" ? Tok.crit
                     : r.chipTone === "accent" ? Tok.accent : Tok.ink2
                font.family: Tok.sans; font.pixelSize: 10; font.weight: Font.DemiBold
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter; visible: r.value !== ""
            text: r.value
            color: r.current ? Tok.containerInk : Tok.ink2
            font.family: Tok.sans; font.pixelSize: 12; font.weight: r.current ? Font.DemiBold : Font.Normal
            font.features: { "tnum": 1 }
        }
    }

    Column {
        anchors.left: icWell.right; anchors.leftMargin: 10
        anchors.right: right.visible ? right.left : hov.left; anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1
        Text {
            width: parent.width; elide: Text.ElideRight; text: r.label
            color: r.current ? Tok.containerInk : Tok.ink
            font.family: Tok.sans; font.pixelSize: 12; font.weight: r.current ? Font.DemiBold : Font.Medium
        }
        Text {
            visible: r.sub !== ""; width: parent.width; elide: Text.ElideRight; text: r.sub
            color: r.current ? Tok.alpha(Tok.containerInk, 0.72) : Tok.ink3
            font.family: Tok.sans; font.pixelSize: 10
        }
    }

    Rectangle {
        id: hov
        visible: r.hoverIcon !== "" && (ma.containsMouse || ha.containsMouse)
        anchors.right: parent.right; anchors.rightMargin: 7; anchors.verticalCenter: parent.verticalCenter
        width: 28; height: 28; radius: 14
        color: ha.containsMouse ? (r.hoverTone === "crit" ? Tok.critWash : Tok.pillBg) : Tok.wellFill
        Text {
            anchors.centerIn: parent; text: r.hoverIcon
            font.family: "Material Symbols Rounded"
            font.variableAxes: ({ "FILL": 0, "wght": 500 })
            font.pixelSize: 16
            color: ha.containsMouse ? (r.hoverTone === "crit" ? Tok.crit : Tok.accent) : Tok.ink2
        }
        MouseArea { id: ha; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: r.hoverAction() }
    }
}
