// sea-shell — Game Mode dropdown body (Tok v2 Material You × sea-shell).
import QtQuick

Column {
    id: gd
    property var shellRoot: null
    spacing: 10

    readonly property bool gmOn: !!(gd.shellRoot && gd.shellRoot.gameOn)
    readonly property string gmTier: gd.gmOn ? ((gd.shellRoot && gd.shellRoot.gameTier) || "standard") : "off"
    readonly property var cfg: (gd.shellRoot && gd.shellRoot.gmCfg) ? gd.shellRoot.gmCfg : ({})
    readonly property var pads: (gd.shellRoot && gd.shellRoot.controllers) ? gd.shellRoot.controllers : []

    DropHeader {
        icon: "sports_esports"
        backIcon: (gd.shellRoot && gd.shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (gd.shellRoot) gd.shellRoot.goBackPop()
        title: "Game Mode"
        status: gd.gmOn
            ? (gd.gmTier === "ultra" ? "Ultra · Max FPS & apps paused" : "Standard · Performance & VRR")
            : (gd.shellRoot && gd.shellRoot.gameLive ? ("Running · " + (gd.shellRoot.gameLive.title || "Game")) : "Off · Desktop effects active")
        tone: gd.gmOn ? "accent" : "neutral"
        value: gd.gmOn ? gd.gmTier.toUpperCase() : "OFF"
        actionIcon: "tune"
        onAction: {
            if (gd.shellRoot) {
                gd.shellRoot.openPop = "";
                gd.shellRoot.openSettings(25);
            }
        }
    }

    // 3-tier Game Mode segmented capsule (Off · Standard · Ultra)
    Rectangle {
        width: gd.width; height: 38; radius: 19
        color: Tok.wellFill
        Row {
            anchors.fill: parent; anchors.margins: 4; spacing: 4
            Repeater {
                model: [
                    { k: "off",      l: "Off",      i: "power_settings_new" },
                    { k: "standard", l: "Standard", i: "sports_esports" },
                    { k: "ultra",    l: "Ultra",    i: "bolt" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool sel: gd.gmTier === modelData.k
                    width: (parent.width - 8) / 3
                    height: parent.height
                    radius: height / 2
                    color: sel ? Tok.accent : (tierMa.containsMouse ? Tok.podFill : "transparent")
                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                    Row {
                        anchors.centerIn: parent
                        spacing: 5
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.i
                            font.family: "Material Symbols Rounded"
                            font.variableAxes: ({ "FILL": 0, "wght": 500 })
                            font.pixelSize: 15
                            color: sel ? Tok.accentInk : Tok.ink2
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.l
                            color: sel ? Tok.accentInk : Tok.ink
                            font.family: Tok.sans
                            font.pixelSize: 11
                            font.weight: sel ? Font.DemiBold : Font.Medium
                        }
                    }
                    MouseArea {
                        id: tierMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (gd.shellRoot) gd.shellRoot.setGameModeTier(modelData.k)
                    }
                }
            }
        }
    }

    // Live telemetry strip pod (CPU · GPU · Temp · VRAM)
    Rectangle {
        width: gd.width
        height: 48
        radius: Tok.rPod
        color: Tok.wellFill

        Row {
            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
            Repeater {
                model: [
                    { l: "CPU", v: gd.shellRoot ? (Math.round(gd.shellRoot.cpuUsage) + "%") : "—" },
                    { l: "GPU", v: gd.shellRoot ? (Math.round(gd.shellRoot.gpuUsage) + "%") : "—" },
                    { l: "TEMP", v: gd.shellRoot && gd.shellRoot.gpuTemp > 0 ? (Math.round(gd.shellRoot.gpuTemp) + "°C") : (gd.shellRoot && gd.shellRoot.cpuTemp > 0 ? (Math.round(gd.shellRoot.cpuTemp) + "°C") : "—") },
                    { l: "VRAM", v: gd.shellRoot && gd.shellRoot.gpuMemTotal > 0 ? (gd.shellRoot.gpuMemUsed.toFixed(1) + "G") : "—" }
                ]
                delegate: Column {
                    required property var modelData
                    width: (gd.width - 16) / 4
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.l
                        color: Tok.ink3
                        font.family: Tok.sans
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.4
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.v
                        color: Tok.ink
                        font.family: Tok.mono
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        font.features: ({ "tnum": 1 })
                    }
                }
            }
        }
    }

    DropSection { text: "Game Mode tweaks" }
    Rectangle {
        width: gd.width; height: tweaksCol.implicitHeight + 12; radius: Tok.rPod; color: Tok.wellFill
        Column {
            id: tweaksCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
            spacing: 2
            DropRow {
                icon: "sync"
                label: "Fullscreen VRR"
                sub: "Adaptive sync while Game Mode is on"
                current: gd.cfg.vrr !== false
                value: gd.cfg.vrr !== false ? "ON" : "OFF"
                onClicked: if (gd.shellRoot) gd.shellRoot.patchGmCfg({ vrr: !(gd.cfg.vrr !== false) })
            }
            DropRow {
                icon: "nightlight"
                label: "Pause Night Light"
                sub: "Restore colour accuracy during games"
                current: gd.cfg.disable_night_light !== false
                value: gd.cfg.disable_night_light !== false ? "ON" : "OFF"
                onClicked: if (gd.shellRoot) gd.shellRoot.patchGmCfg({ disable_night_light: !(gd.cfg.disable_night_light !== false) })
            }
            DropRow {
                icon: "speed"
                label: "Max refresh rate"
                sub: "Boost panel to max Hz on play"
                current: gd.cfg.boost_refresh !== false
                value: gd.cfg.boost_refresh !== false ? "ON" : "OFF"
                onClicked: if (gd.shellRoot) gd.shellRoot.patchGmCfg({ boost_refresh: !(gd.cfg.boost_refresh !== false) })
            }
            DropRow {
                icon: "ac_unit"
                label: "Freeze heavy apps"
                sub: "Pause browsers & Electron while playing"
                current: !!gd.cfg.freeze_apps
                value: gd.cfg.freeze_apps ? "ON" : "OFF"
                onClicked: if (gd.shellRoot) gd.shellRoot.patchGmCfg({ freeze_apps: !gd.cfg.freeze_apps })
            }
        }
    }

    DropSection { text: "Console & overlay" }
    Rectangle {
        width: gd.width; height: consoleCol.implicitHeight + 12; radius: Tok.rPod; color: Tok.wellFill
        Item {
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
            height: consoleCol.implicitHeight
            GlideHighlight { id: gmConGlide; fill: Tok.podFill; rad: Tok.rRow }
            Column {
                id: consoleCol
                width: parent.width
                spacing: 2
                DropRow {
                    glide: gmConGlide
                    icon: "dock_to_right"
                    label: "Quick Access overlay"
                    sub: "In-game HUD, fans, audio, capture"
                    onClicked: {
                        if (gd.shellRoot) {
                            gd.shellRoot.openPop = "";
                            gd.shellRoot.toggleQam();
                        }
                    }
                }
                DropRow {
                    glide: gmConGlide
                    icon: "sports_esports"
                    label: "Open Big Picture"
                    sub: gd.pads.length ? (gd.pads.length + " controller" + (gd.pads.length > 1 ? "s" : "") + " ready") : "Console library view"
                    onClicked: {
                        if (gd.shellRoot) {
                            gd.shellRoot.openPop = "";
                            gd.shellRoot.openBigPicture();
                        }
                    }
                }
                DropRow {
                    glide: gmConGlide
                    icon: "dashboard"
                    label: "Gaming Hub"
                    sub: "Library, sessions & launch profiles"
                    onClicked: {
                        if (gd.shellRoot) {
                            gd.shellRoot.openPop = "";
                            gd.shellRoot.openDashboardGaming();
                        }
                    }
                }
            }
        }
    }
}
