// sea-shell — Tok v2 Material You × sea-shell Control Center dropdown.
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

Column {
    id: cc
    property var shellRoot: null
    property var audioSink: null
    spacing: 10

    DropHeader {
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        icon: "tune"
        title: "Quick settings"
        status: shellRoot && shellRoot.gameOn
            ? (shellRoot.cfgSuspendShellGaming ? "Game mode · Zero-shell" : "Game mode · Hibernated")
            : (shellRoot ? (shellRoot.powerProfile === "power-saver" ? "Power saver" : shellRoot.powerProfile === "performance" ? "Performance" : "Balanced") : "")
        tone: shellRoot && shellRoot.gameOn ? "accent" : "neutral"
        actionIcon: "settings"
        onAction: if (shellRoot) { shellRoot.openPop = ""; shellRoot.openSettings(0) }
    }

    // ---- 2x4 expressive Material You quick-toggle tiles ----
    Grid {
        width: parent.width
        columns: 2
        columnSpacing: 8
        rowSpacing: 8
        Repeater {
            model: [
                { k: "wifi",  onI: "wifi",              offI: "wifi_off",           l: "Wi-Fi",          pop: "wifi" },
                { k: "bt",    onI: "bluetooth",         offI: "bluetooth_disabled", l: "Bluetooth",      pop: "bt" },
                { k: "dark",  onI: "dark_mode",         offI: "light_mode",         l: "Appearance",     pop: "" },
                { k: "dnd",   onI: "do_not_disturb_on", offI: "do_not_disturb_off", l: "Do not disturb", pop: "" },
                { k: "caf",   onI: "coffee",            offI: "coffee",             l: "Caffeine",       pop: "" },
                { k: "night", onI: "nightlight",        offI: "nightlight",         l: "Night light",    pop: "" },
                { k: "game",  onI: "sports_esports",    offI: "sports_esports",     l: "Game mode",      pop: "game" },
                { k: "ultra", onI: "bolt",              offI: "bolt",               l: shellRoot && shellRoot.cfgSuspendShellGaming ? "Zero-shell" : "Hibernate", pop: "" }
            ]
            delegate: DropTile {
                required property var modelData
                width: (parent.width - 8) / 2
                active: modelData.k === "ultra"
                    ? !!(shellRoot && shellRoot.cfgSuspendShellGaming)
                    : !!(shellRoot && shellRoot.ccActive(modelData.k))
                icon: active ? modelData.onI : modelData.offI
                label: modelData.l
                sub: {
                    if (!shellRoot) return "";
                    if (modelData.k === "wifi") return shellRoot.wifiOn ? (shellRoot.ssid || "Connected") : "Off";
                    if (modelData.k === "bt") {
                        var on = !!(shellRoot.btAdapter && shellRoot.btAdapter.enabled);
                        if (!on) return "Off";
                        return shellRoot.btActive ? shellRoot.btName(shellRoot.btActive) : "On";
                    }
                    if (modelData.k === "dark") return active ? "Dark" : "Light";
                    if (modelData.k === "dnd") return active ? "Silent" : "Off";
                    if (modelData.k === "caf") return active ? "Stay awake" : "Off";
                    if (modelData.k === "night") return active ? "Warm" : "Off";
                    if (modelData.k === "game") return active ? "Active" : "Off";
                    if (modelData.k === "ultra") return active ? "Minimal RAM" : "Standard";
                    return "";
                }
                hasMenu: modelData.pop !== ""
                onClicked: {
                    if (!shellRoot) return;
                    if (modelData.k === "ultra") shellRoot.toggleSuspendShellGaming();
                    else shellRoot.ccToggle(modelData.k);
                }
                onMenuClicked: if (shellRoot && modelData.pop !== "") { shellRoot.popBack = "cc"; shellRoot.openPop = modelData.pop }
            }
        }
    }

    // ---- Thick Material 3 sliders pod: Volume + Brightness ----
    Rectangle {
        visible: cc.audioSink !== null || !!(shellRoot && shellRoot.brMax > 0)
        width: parent.width
        implicitHeight: slCol.implicitHeight + 16
        radius: Tok.rPod
        color: Tok.wellFill
        Column {
            id: slCol
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
            spacing: 8
            DropSlider {
                visible: cc.audioSink !== null
                width: parent.width
                value: cc.audioSink ? cc.audioSink.volume : 0
                muted: !!(cc.audioSink && cc.audioSink.muted)
                iconClickable: true
                icon: muted ? "volume_off" : (value < 0.5 ? "volume_down" : "volume_up")
                readout: muted ? "Mute" : Math.round(value * 100) + "%"
                onIconClicked: if (cc.audioSink) cc.audioSink.muted = !cc.audioSink.muted
                onMoved: v => { if (cc.audioSink) { cc.audioSink.muted = false; cc.audioSink.volume = v } }
            }
            DropSlider {
                visible: !!(shellRoot && shellRoot.brMax > 0)
                width: parent.width
                value: shellRoot ? Math.max(0.05, shellRoot.brVal) : 0.5
                icon: "brightness_6"
                fill: Tok.seaTone
                onMoved: v => {
                    var pct = Math.max(5, Math.min(100, Math.round(v * 100)));
                    if (shellRoot) shellRoot.brVal = pct / 100;
                    Quickshell.execDetached(["brightnessctl", "set", pct + "%"]);
                }
            }
        }
    }

    // ---- Power profile segmented capsule ----
    Column {
        width: parent.width; spacing: 4
        DropSection { text: "Power profile" }
        Rectangle {
            width: parent.width; height: 44; radius: Tok.rPod; color: Tok.wellFill
            Row {
                anchors.fill: parent; anchors.margins: 4; spacing: 4
                Repeater {
                    model: [
                        { k: "power-saver", i: "eco",     l: "Saver" },
                        { k: "balanced",    i: "balance", l: "Balanced" },
                        { k: "performance", i: "bolt",    l: "Perf" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool sel: !!(shellRoot && shellRoot.powerProfile === modelData.k)
                        width: (parent.width - 8) / 3; height: parent.height
                        radius: sel ? 14 : Tok.rRow
                        color: sel ? Tok.accent : (ppMa.containsMouse ? Tok.podFill : "transparent")
                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                        Row {
                            anchors.centerIn: parent; spacing: 5
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: modelData.i; sz: 15; color: sel ? Tok.accentInk : Tok.ink2 }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.l; color: sel ? Tok.accentInk : Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; font.weight: sel ? Font.DemiBold : Font.Medium }
                        }
                        MouseArea { id: ppMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: if (shellRoot) shellRoot.setProfile(modelData.k) }
                    }
                }
            }
        }
    }

    // ---- Fan preset segmented capsule ----
    Column {
        visible: !!(shellRoot && shellRoot.hasFanCurve)
        width: parent.width; spacing: 4
        DropSection { text: "Fans"; note: "game mode" }
        Rectangle {
            width: parent.width; height: 44; radius: Tok.rPod; color: Tok.wellFill
            Row {
                anchors.fill: parent; anchors.margins: 4; spacing: 4
                Repeater {
                    model: [
                        { k: "auto",  i: "auto_mode", l: "Auto" },
                        { k: "quiet", i: "mode_fan",  l: "Quiet" },
                        { k: "max",   i: "speed",     l: "Max" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool sel: !!(shellRoot && shellRoot.fanMode === modelData.k)
                        width: (parent.width - 8) / 3; height: parent.height
                        radius: sel ? 14 : Tok.rRow
                        color: sel ? Tok.accent : (fnMa.containsMouse ? Tok.podFill : "transparent")
                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                        Row {
                            anchors.centerIn: parent; spacing: 5
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: modelData.i; sz: 15; color: sel ? Tok.accentInk : Tok.ink2 }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.l; color: sel ? Tok.accentInk : Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; font.weight: sel ? Font.DemiBold : Font.Medium }
                        }
                        MouseArea { id: fnMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: if (shellRoot) shellRoot.setFanMode(modelData.k) }
                    }
                }
            }
        }
    }

    // ---- Atmosphere Shader Studio quick strip ----
    Column {
        width: parent.width; spacing: 4
        DropSection { text: "Atmosphere"; note: (shellRoot && shellRoot.atmoPreset && shellRoot.atmoPreset !== "off") ? shellRoot.atmoPreset : "shader" }
        Rectangle {
            width: parent.width; height: 38; radius: Tok.rPod; color: Tok.wellFill
            Row {
                anchors.fill: parent; anchors.margins: 4; spacing: 3
                Repeater {
                    model: [
                        { k: "off",   l: "Off" },
                        { k: "sunset", l: "Sunset" },
                        { k: "tide",  l: "Tide" },
                        { k: "paper", l: "Paper" },
                        { k: "crt",   l: "CRT" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool sel: !!(shellRoot && (shellRoot.atmoPreset || "off") === modelData.k)
                        width: (parent.width - 12) / 5; height: parent.height
                        radius: sel ? 12 : Tok.rRow
                        color: sel ? Tok.accent : (atMa.containsMouse ? Tok.podFill : "transparent")
                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                        Text {
                            anchors.centerIn: parent
                            text: modelData.l
                            color: sel ? Tok.accentInk : Tok.ink2
                            font.pixelSize: 11; font.family: Tok.sans; font.weight: sel ? Font.DemiBold : Font.Medium
                        }
                        MouseArea {
                            id: atMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: if (shellRoot) shellRoot.setAtmosphere(modelData.k)
                        }
                    }
                }
            }
        }
    }

    // ---- Footer quick pills: Share Safe · AI · Dashboard · Sound · Power ----
    Row {
        width: parent.width; spacing: 5
        Repeater {
            model: [
                { k: "privacy", i: "shield_lock",        l: "Safe" },
                { k: "nav",     i: "auto_awesome",       l: "AI" },
                { k: "dash",    i: "space_dashboard",    l: "Dash" },
                { k: "vol",     i: "graphic_eq",         l: "Mixer" },
                { k: "pwr",     i: "power_settings_new", l: "Power" }
            ]
            delegate: Rectangle {
                required property var modelData
                readonly property bool lit: (modelData.k === "privacy" && !!(shellRoot && shellRoot.privacyGuard))
                    || (modelData.k === "nav" && !!(shellRoot && shellRoot.navigatorOpen))
                width: (parent.width - 20) / 5; height: 34; radius: 17
                color: lit ? Tok.alpha(modelData.k === "nav" ? Tok.accent : Tok.ok, 0.22) : (ftMa.containsMouse ? Tok.pillBg : Tok.wellFill)
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                Row {
                    anchors.centerIn: parent; spacing: 3
                    Sym { anchors.verticalCenter: parent.verticalCenter; text: modelData.i; sz: 14; color: lit ? (modelData.k === "nav" ? Tok.accent : Tok.ok) : (ftMa.containsMouse ? Tok.accent : Tok.ink2) }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.l; color: lit ? (modelData.k === "nav" ? Tok.accent : Tok.ok) : Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: lit ? Font.DemiBold : Font.Medium }
                }
                MouseArea {
                    id: ftMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!shellRoot) return;
                        if (modelData.k === "privacy") shellRoot.ccToggle("privacy");
                        else if (modelData.k === "nav") { shellRoot.openPop = ""; shellRoot.toggleNavigator(); }
                        else if (modelData.k === "dash") { shellRoot.openPop = ""; shellRoot.toggleDashboard(); }
                        else if (modelData.k === "vol") { shellRoot.popBack = "cc"; shellRoot.openPop = "vol" }
                        else { shellRoot.popBack = "cc"; shellRoot.openPop = "pwr" }
                    }
                }
            }
        }
    }
}
