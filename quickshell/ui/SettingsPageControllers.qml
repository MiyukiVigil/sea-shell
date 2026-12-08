// Settings -> Controllers. Live vector outline tester for Switch Pro, Switch 2 Pro,
// DualSense, Xbox Series, and generic controllers, plus battery, rumble, lightbar LEDs,
// and shell notification settings.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: ctrlPage
    property int tabIdx: 37
    visible: root.tab === 37
    Layout.fillWidth: true
    spacing: 14

    readonly property bool pageActive: root.shown && root.tab === 37

    property var pads: []
    property string selectedId: ""
    property string outlineOverride: "auto"   // auto | switch2_pro | switch_pro | dualsense | xbox_series | generic
    property var statesById: ({})             // id -> { axes, buttons, extra }
    property real maxLeftDrift: 0
    property real maxRightDrift: 0
    property color previewLightbar: Tok.accent
    property string lastButtonText: ""

    property var ctrlCfg: ({ notifications: true, barPill: true, paddles: { gl: "a", gr: "b", c: "qam" } })
    property var bpCfg: ({ home: true })
    readonly property var paddleChoices: [
        { k: "qam",        l: "Quick Access" },
        { k: "screenshot", l: "Screenshot" },
        { k: "record",     l: "Record" },
        { k: "gamemode",   l: "Game Mode" },
        { k: "mic_mute",   l: "Mute Mic" },
        { k: "vol_up",     l: "Vol +" },
        { k: "vol_down",   l: "Vol −" },
        { k: "a",          l: "A / Confirm" },
        { k: "b",          l: "B / Back" },
        { k: "x",          l: "X" },
        { k: "y",          l: "Y" },
        { k: "l",          l: "L / LB" },
        { k: "r",          l: "R / RB" },
        { k: "menu",       l: "Menu / +" },
        { k: "none",       l: "Off" }
    ]
    function paddleVal(k) {
        var p = ctrlPage.ctrlCfg && ctrlPage.ctrlCfg.paddles ? ctrlPage.ctrlCfg.paddles : ({ gl: "a", gr: "b", c: "qam" });
        return p[k] || (k === "gl" ? "a" : k === "gr" ? "b" : "qam");
    }
    function setPaddle(k, val) {
        var cur = Object.assign({ gl: "a", gr: "b", c: "qam" }, ctrlPage.ctrlCfg.paddles || {});
        cur[k] = val;
        ctrlPage.saveCtrlCfg({ paddles: cur });
    }

    function familyLabel(fam) {
        if (fam === "switch2_pro") return "Switch 2 Pro";
        if (fam === "switch_pro")  return "Switch Pro";
        if (fam === "dualsense")   return "DualSense";
        if (fam === "xbox_series") return "Xbox Series";
        if (fam === "steamdeck")   return "Steam Deck";
        return "Generic";
    }

    function busLabel(bus) {
        return bus === "bluetooth" ? "Bluetooth" : bus === "usb" ? "USB" : "Wired";
    }

    function matchBtDev(pad) {
        if (!pad) return null;
        var ds = root.btDevices || [];
        var u = (pad.uniq || "").toLowerCase();
        for (var i = 0; i < ds.length; i++) {
            var d = ds[i];
            if (!d) continue;
            if (u && d.address && d.address.toLowerCase() === u) return d;
        }
        for (var j = 0; j < ds.length; j++) {
            var d2 = ds[j];
            if (!d2 || !d2.connected) continue;
            if (d2.name === pad.name || d2.deviceName === pad.name) return d2;
        }
        return null;
    }

    function padBattery(pad) {
        if (!pad) return null;
        if (pad.battery) return pad.battery;
        var bt = matchBtDev(pad);
        if (bt && bt.batteryAvailable)
            return { pct: Math.round((bt.battery || 0) * 100), status: "Unknown" };
        return null;
    }

    function batColor(b) {
        if (!b) return Tok.ink3;
        if (b.status === "Charging" || b.status === "Full") return Tok.ok;
        if (b.pct <= 10) return Tok.crit;
        if (b.pct <= 20) return Tok.warn;
        return Tok.accent;
    }

    readonly property var activePad: {
        for (var i = 0; i < ctrlPage.pads.length; i++)
            if (ctrlPage.pads[i].id === ctrlPage.selectedId) return ctrlPage.pads[i];
        return ctrlPage.pads.length ? ctrlPage.pads[0] : null;
    }

    readonly property var activeBtDev: ctrlPage.matchBtDev(ctrlPage.activePad)
    readonly property var activeBat: ctrlPage.padBattery(ctrlPage.activePad)
    readonly property var activeState: {
        var p = ctrlPage.activePad;
        if (!p || !ctrlPage.statesById[p.id])
            return { axes: { lx: 0, ly: 0, rx: 0, ry: 0, lt: 0, rt: 0, hx: 0, hy: 0 }, buttons: {}, buttonList: [], extra: [] };
        return ctrlPage.statesById[p.id];
    }

    readonly property string activeOutline: {
        if (ctrlPage.outlineOverride !== "auto") return ctrlPage.outlineOverride;
        if (ctrlPage.activePad && ctrlPage.activePad.family) {
            var f = ctrlPage.activePad.family;
            if (f === "switch2_pro" || f === "switch_pro" || f === "dualsense" || f === "xbox_series")
                return f;
        }
        return "generic";
    }

    readonly property var activeRgbLed: {
        var p = ctrlPage.activePad;
        if (!p || !p.leds) return null;
        for (var i = 0; i < p.leds.length; i++)
            if (p.leds[i].kind === "rgb") return p.leds[i];
        return null;
    }

    readonly property var activeAnyLed: {
        var p = ctrlPage.activePad;
        if (!p || !p.leds || !p.leds.length) return null;
        return ctrlPage.activeRgbLed || p.leds[0];
    }

    readonly property color effectiveLightbar: {
        var led = ctrlPage.activeRgbLed;
        if (led && led.color && led.color.length === 3)
            return Qt.rgba(led.color[0] / 255, led.color[1] / 255, led.color[2] / 255, 1);
        return ctrlPage.previewLightbar;
    }

    function sendCmd(cmd) {
        if (inspectProc.running) inspectProc.write(cmd + "\n");
    }

    function triggerRumble(strongPct, weakPct, ms) {
        var p = ctrlPage.activePad;
        if (!p) return;
        ctrlPage.sendCmd("rumble " + p.id + " " + strongPct + " " + weakPct + " " + ms);
    }

    function setLedColor(r, g, b) {
        ctrlPage.previewLightbar = Qt.rgba(r / 255, g / 255, b / 255, 1);
        var p = ctrlPage.activePad;
        if (p) ctrlPage.sendCmd("led " + p.id + " " + r + " " + g + " " + b);
    }

    function setLedBrightness(pct) {
        var p = ctrlPage.activePad;
        if (p) ctrlPage.sendCmd("led_brightness " + p.id + " " + Math.round(pct));
    }

    function handleLine(line) {
        var m;
        try { m = JSON.parse(line); } catch (e) { return; }
        if (m.t === "pads") {
            ctrlPage.pads = m.pads || [];
            if (ctrlPage.pads.length && !ctrlPage.pads.some(function (p) { return p.id === ctrlPage.selectedId; }))
                ctrlPage.selectedId = ctrlPage.pads[0].id;
            return;
        }
        if (m.t === "state" && m.id) {
            var bmap = {};
            var blist = m.buttons || [];
            for (var i = 0; i < blist.length; i++) bmap[blist[i]] = true;
            var ax = m.axes || ({ lx: 0, ly: 0, rx: 0, ry: 0, lt: 0, rt: 0, hx: 0, hy: 0 });
            var next = Object.assign({}, ctrlPage.statesById);
            next[m.id] = { axes: ax, buttons: bmap, buttonList: blist, extra: m.extra || [] };
            ctrlPage.statesById = next;
            if (ctrlPage.activePad && m.id === ctrlPage.activePad.id) {
                var lm = Math.sqrt(ax.lx * ax.lx + ax.ly * ax.ly);
                var rm = Math.sqrt(ax.rx * ax.rx + ax.ry * ax.ry);
                if (lm < 0.30 && lm > ctrlPage.maxLeftDrift) ctrlPage.maxLeftDrift = lm;
                if (rm < 0.30 && rm > ctrlPage.maxRightDrift) ctrlPage.maxRightDrift = rm;
                if (blist.length) ctrlPage.lastButtonText = blist.join(" + ").toUpperCase();
                else if ((m.extra || []).length) ctrlPage.lastButtonText = m.extra.join(" + ");
            }
        }
    }

    function saveCtrlCfg(patch) {
        ctrlPage.ctrlCfg = Object.assign({}, ctrlPage.ctrlCfg, patch);
        ctrlCfgFile.setText(JSON.stringify(ctrlPage.ctrlCfg));
    }

    function saveBpCfg(patch) {
        ctrlPage.bpCfg = Object.assign({}, ctrlPage.bpCfg, patch);
        bpCfgFile.setText(JSON.stringify(ctrlPage.bpCfg));
    }

    FileView {
        id: ctrlCfgFile
        path: Quickshell.env("HOME") + "/.config/sea-shell/controllers.json"
        printErrors: false
        watchChanges: true
        onLoaded: {
            try { ctrlPage.ctrlCfg = Object.assign({ notifications: true, barPill: true }, JSON.parse(text())); } catch (e) {}
        }
        onFileChanged: reload()
    }

    FileView {
        id: bpCfgFile
        path: Quickshell.env("HOME") + "/.config/sea-shell/bigpicture.json"
        printErrors: false
        watchChanges: true
        onLoaded: {
            try { ctrlPage.bpCfg = Object.assign({ home: true }, JSON.parse(text())); } catch (e) {}
        }
        onFileChanged: reload()
    }

    // Small handoff delay so shell.qml's background gamepad daemon releases usbfs on pause first.
    property bool inspectArmed: false
    onPageActiveChanged: {
        if (ctrlPage.pageActive) inspectArmTimer.restart();
        else { inspectArmTimer.stop(); ctrlPage.inspectArmed = false; }
    }
    Timer { id: inspectArmTimer; interval: 260; onTriggered: if (ctrlPage.pageActive) ctrlPage.inspectArmed = true }

    // Live telemetry daemon — runs ONLY while Settings is open on the Controllers tab.
    Process {
        id: inspectProc
        running: ctrlPage.inspectArmed
        command: ["sh", Qt.resolvedUrl("sea-gamepad.sh").toString().replace("file://", ""), "--inspect"]
        stdinEnabled: true
        stdout: SplitParser { onRead: data => ctrlPage.handleLine(data) }
    }

    MacHeaderCard {
        icon: "sports_esports"
        badgeColor: "#5856D6"
        title: "Controllers"
        description: "Inspect live buttons, analog sticks, triggers, and battery on Switch Pro, Switch 2 Pro, DualSense, Xbox Series, or any other gamepad."
    }

    // ==================== CONNECTED CONTROLLERS ====================
    Section { title: "Connected"; icon: "sports_esports" }
    MacList {
        visible: ctrlPage.pads.length === 0
        Item {
            Layout.fillWidth: true
            implicitHeight: 62
            RowLayout {
                anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                spacing: 12
                Sym { text: "sports_esports"; sz: 20; color: Tok.ink3; Layout.alignment: Qt.AlignVCenter }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 2
                    Text { text: "No controller connected"; color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: 500 }
                    Text {
                        text: "Plug in over USB or pair via Bluetooth. You can still preview controller outlines below."
                        color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans; wrapMode: Text.WordWrap; Layout.fillWidth: true
                    }
                }
                Chip {
                    Layout.alignment: Qt.AlignVCenter
                    label: "Bluetooth"
                    icon: "bluetooth"
                    on: false
                    onPicked: root.showTab(9)
                }
            }
        }
    }

    MacList {
        id: padMacList
        visible: ctrlPage.pads.length > 0
        Repeater {
            model: ctrlPage.pads
            delegate: ColumnLayout {
                required property var modelData
                required property int index
                readonly property bool isSel: ctrlPage.activePad && ctrlPage.activePad.id === modelData.id
                readonly property var bat: ctrlPage.padBattery(modelData)
                readonly property var bt: ctrlPage.matchBtDev(modelData)
                Layout.fillWidth: true
                spacing: 0

                MacDivider { visible: index > 0 }

                Rectangle {
                    id: padRowRect
                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    Layout.rightMargin: 6
                    Layout.topMargin: index === 0 ? 4 : 2
                    Layout.bottomMargin: index === ctrlPage.pads.length - 1 ? 4 : 2
                    implicitHeight: 62
                    radius: Tok.r
                    color: (isSel && ctrlPage.pads.length > 1) ? Tok.accentWash : "transparent"
                    border.width: (isSel && ctrlPage.pads.length > 1) ? 1 : 0
                    border.color: Tok.alpha(Tok.accent, 0.35)
                    Behavior on color { ColorAnimation { duration: Tok.mFast } }

                    MouseArea {
                        id: padRowMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: if (!(isSel && ctrlPage.pads.length > 1)) padMacList._glide.track(padRowRect)
                        onExited: padMacList._glide.leave(padRowRect)
                        onClicked: {
                            padMacList._glide.reset();
                            ctrlPage.selectedId = modelData.id;
                            ctrlPage.maxLeftDrift = 0;
                            ctrlPage.maxRightDrift = 0;
                        }
                    }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        spacing: 12

                        Rectangle {
                            width: 34; height: 34; radius: Tok.r
                            color: isSel ? Tok.accent : Tok.sunken
                            border.width: 1; border.color: isSel ? Tok.accent : Tok.rule
                            Sym {
                                anchors.centerIn: parent
                                text: "sports_esports"; sz: 18
                                color: isSel ? Tok.accentInk : Tok.ink2
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            RowLayout {
                                spacing: 6
                                Text {
                                    text: modelData.name || "Controller"
                                    color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: 600
                                    elide: Text.ElideRight; Layout.maximumWidth: 260
                                }
                                IndChip { text: ctrlPage.familyLabel(modelData.family); tone: isSel ? "accent" : "neutral" }
                                IndChip { visible: modelData.busy === "usbfs"; text: "Held by another app"; tone: "warn" }
                            }
                            Text {
                                text: modelData.busy === "usbfs"
                                      ? "USB claimed via usbfs (e.g. Steam) — close it to test live here"
                                      : (ctrlPage.busLabel(modelData.bus)
                                         + (modelData.vendor && modelData.vendor !== "0000" ? "  ·  " + modelData.vendor + ":" + modelData.product : "")
                                         + "  ·  " + modelData.id)
                                color: modelData.busy === "usbfs" ? Tok.warn : Tok.ink3
                                font.pixelSize: 11; font.family: Tok.mono
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                        }

                        // Battery badge
                        ColumnLayout {
                            visible: !!bat
                            spacing: 3
                            Layout.alignment: Qt.AlignVCenter
                            RowLayout {
                                spacing: 4
                                Layout.alignment: Qt.AlignRight
                                Sym {
                                    text: bat && (bat.status === "Charging" || bat.status === "Full") ? "battery_charging_full" : "battery_5_bar"
                                    sz: 14; color: ctrlPage.batColor(bat)
                                }
                                Text {
                                    text: bat ? (bat.pct + "%" + (bat.status === "Charging" ? " · Charging" : bat.status === "Full" ? " · Full" : "")) : ""
                                    color: ctrlPage.batColor(bat)
                                    font.pixelSize: 12; font.family: Tok.mono; font.weight: 600
                                }
                            }
                            Rectangle {
                                width: 72; height: 4; radius: 2; color: Tok.alpha(Tok.ink, 0.12)
                                Layout.alignment: Qt.AlignRight
                                Rectangle {
                                    height: parent.height; radius: 2
                                    width: parent.width * (bat ? Math.max(0.04, Math.min(1, bat.pct / 100)) : 0)
                                    color: ctrlPage.batColor(bat)
                                }
                            }
                        }

                        Chip {
                            visible: !!(bt && bt.connected)
                            label: "Disconnect"
                            icon: "bluetooth_disabled"
                            on: false
                            onPicked: if (bt) bt.disconnect()
                        }
                    }
                }
            }
        }
    }

    // ==================== INTERACTIVE CONTROLLER TESTER ====================
    Section { title: "Interactive tester"; icon: "gamepad" }
    MacList {
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            // Outline layout selector bar
            RowLayout {
                Layout.fillWidth: true
                Layout.margins: 12
                spacing: 6

                Text {
                    text: "Outline"
                    color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans; font.weight: 500
                    Layout.rightMargin: 4
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: [
                            { k: "auto",        l: "Auto" },
                            { k: "switch2_pro", l: "Switch 2 Pro" },
                            { k: "switch_pro",  l: "Switch Pro" },
                            { k: "dualsense",   l: "DualSense" },
                            { k: "xbox_series", l: "Xbox Series" },
                            { k: "generic",     l: "Generic" }
                        ]
                        delegate: Chip {
                            required property var modelData
                            label: modelData.l
                            on: ctrlPage.outlineOverride === modelData.k
                            onPicked: ctrlPage.outlineOverride = modelData.k
                        }
                    }
                }
            }

            MacDivider {}

            // Main vector silhouette stage
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 332
                color: Tok.sunken

                // Top status overlay (live/preview badge + active inputs)
                RowLayout {
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: 8

                    Row {
                        spacing: 6
                        Rectangle {
                            width: 7; height: 7; radius: 4
                            anchors.verticalCenter: parent.verticalCenter
                            color: !ctrlPage.activePad ? Tok.ink3
                                 : (ctrlPage.activePad.busy === "usbfs" ? Tok.warn : Tok.ok)
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: !ctrlPage.activePad
                                  ? ("PREVIEW  ·  " + ctrlPage.familyLabel(ctrlPage.activeOutline))
                                  : (ctrlPage.activePad.busy === "usbfs"
                                     ? ("USB BUSY  ·  " + ctrlPage.familyLabel(ctrlPage.activeOutline))
                                     : ("LIVE  ·  " + ctrlPage.familyLabel(ctrlPage.activeOutline)))
                            color: Tok.ink2; font.pixelSize: 11; font.family: Tok.mono; font.weight: 600
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        visible: ctrlPage.activeState.buttonList.length > 0 || ctrlPage.lastButtonText !== ""
                        text: ctrlPage.activeState.buttonList.length > 0
                              ? ctrlPage.activeState.buttonList.join(" + ").toUpperCase()
                              : ("Last: " + ctrlPage.lastButtonText)
                        color: ctrlPage.activeState.buttonList.length > 0 ? Tok.accent : Tok.ink3
                        font.pixelSize: 11; font.family: Tok.mono; font.weight: 600
                    }
                }

                ControllerOutline {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 8
                    width: Math.min(parent.width - 28, 490)
                    height: 292
                    family: ctrlPage.activeOutline
                    axes: ctrlPage.activeState.axes
                    buttons: ctrlPage.activeState.buttons
                    lightbarColor: ctrlPage.effectiveLightbar
                    live: ctrlPage.activePad !== null
                }
            }

            MacDivider {}

            // Live stick, trigger & drift readouts
            RowLayout {
                Layout.fillWidth: true
                Layout.margins: 14
                spacing: 14

                ColumnLayout {
                    Layout.fillWidth: true; spacing: 3
                    Text { text: "LEFT STICK"; color: Tok.ink3; font.pixelSize: 10; font.family: Tok.mono; font.weight: 600 }
                    Text {
                        readonly property var ax: ctrlPage.activeState.axes
                        text: "X " + (ax.lx >= 0 ? "+" : "") + ax.lx.toFixed(2) + "   Y " + (ax.ly >= 0 ? "+" : "") + ax.ly.toFixed(2)
                        color: Tok.ink; font.pixelSize: 12; font.family: Tok.mono
                    }
                    Text {
                        text: "Idle drift " + Math.round(ctrlPage.maxLeftDrift * 100) + "%"
                        color: ctrlPage.maxLeftDrift > 0.12 ? Tok.warn : Tok.ink3
                        font.pixelSize: 10; font.family: Tok.mono
                    }
                }

                Rectangle { width: 1; Layout.fillHeight: true; color: Tok.rule }

                ColumnLayout {
                    Layout.fillWidth: true; spacing: 3
                    Text { text: "RIGHT STICK"; color: Tok.ink3; font.pixelSize: 10; font.family: Tok.mono; font.weight: 600 }
                    Text {
                        readonly property var ax: ctrlPage.activeState.axes
                        text: "X " + (ax.rx >= 0 ? "+" : "") + ax.rx.toFixed(2) + "   Y " + (ax.ry >= 0 ? "+" : "") + ax.ry.toFixed(2)
                        color: Tok.ink; font.pixelSize: 12; font.family: Tok.mono
                    }
                    Text {
                        text: "Idle drift " + Math.round(ctrlPage.maxRightDrift * 100) + "%"
                        color: ctrlPage.maxRightDrift > 0.12 ? Tok.warn : Tok.ink3
                        font.pixelSize: 10; font.family: Tok.mono
                    }
                }

                Rectangle { width: 1; Layout.fillHeight: true; color: Tok.rule }

                ColumnLayout {
                    Layout.fillWidth: true; spacing: 3
                    Text { text: "TRIGGERS"; color: Tok.ink3; font.pixelSize: 10; font.family: Tok.mono; font.weight: 600 }
                    Text {
                        readonly property var ax: ctrlPage.activeState.axes
                        text: "L " + Math.round((ax.lt || 0) * 100) + "%   R " + Math.round((ax.rt || 0) * 100) + "%"
                        color: Tok.ink; font.pixelSize: 12; font.family: Tok.mono
                    }
                    Text {
                        text: ctrlPage.activeState.extra.length ? ("Extra: " + ctrlPage.activeState.extra.join(", ")) : "All buttons mapped"
                        color: ctrlPage.activeState.extra.length ? Tok.accent : Tok.ink3
                        font.pixelSize: 10; font.family: Tok.mono; elide: Text.ElideRight; Layout.fillWidth: true
                    }
                }

                IndBtn {
                    text: "Reset"
                    enabled: ctrlPage.maxLeftDrift > 0 || ctrlPage.maxRightDrift > 0 || ctrlPage.lastButtonText !== ""
                    onActivated: {
                        ctrlPage.maxLeftDrift = 0;
                        ctrlPage.maxRightDrift = 0;
                        ctrlPage.lastButtonText = "";
                    }
                }
            }
        }
    }

    // ==================== VIBRATION & LIGHTBAR ====================
    Section { title: "Vibration & lightbar"; icon: "vibration" }
    MacList {
        // Rumble motor test row
        Item {
            Layout.fillWidth: true; implicitHeight: 54
            RowLayout {
                anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                spacing: 10
                Sym { text: "vibration"; sz: 18; color: Tok.ink2; Layout.alignment: Qt.AlignVCenter }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 1
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: "Rumble motors"; color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: 500 }
                    Text {
                        Layout.fillWidth: true; elide: Text.ElideRight
                        text: !ctrlPage.activePad ? "Connect a controller to test vibration"
                              : (ctrlPage.activePad.rumble ? "Send a short force-feedback pulse to each motor"
                                                           : "This controller does not expose writable FF_RUMBLE")
                        color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                    }
                }
                IndBtn {
                    text: "Weak"
                    enabled: !!(ctrlPage.activePad && ctrlPage.activePad.rumble)
                    onActivated: ctrlPage.triggerRumble(0, 80, 260)
                }
                IndBtn {
                    text: "Strong"
                    enabled: !!(ctrlPage.activePad && ctrlPage.activePad.rumble)
                    onActivated: ctrlPage.triggerRumble(85, 0, 260)
                }
                IndBtn {
                    text: "Both"
                    rank: "primary"
                    enabled: !!(ctrlPage.activePad && ctrlPage.activePad.rumble)
                    onActivated: ctrlPage.triggerRumble(75, 75, 320)
                }
            }
        }

        MacDivider { visible: ctrlPage.activeRgbLed !== null || ctrlPage.activeOutline === "dualsense" }

        // Lightbar RGB swatches (live on DualSense / DS4, or preview on DualSense outline)
        Item {
            visible: ctrlPage.activeRgbLed !== null || ctrlPage.activeOutline === "dualsense"
            Layout.fillWidth: true; implicitHeight: 54
            RowLayout {
                anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                spacing: 10
                Sym { text: "lightbulb"; sz: 18; color: ctrlPage.effectiveLightbar; Layout.alignment: Qt.AlignVCenter }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 1
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: "Lightbar colour"; color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: 500 }
                    Text {
                        Layout.fillWidth: true; elide: Text.ElideRight
                        text: ctrlPage.activeRgbLed
                              ? (ctrlPage.activeRgbLed.writable ? "Writes directly to the controller's RGB LED" : "LED is read-only (needs udev write permission)")
                              : "Previewing lightbar tint on the DualSense outline"
                        color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                    }
                }
                Row {
                    spacing: 6
                    Layout.alignment: Qt.AlignVCenter
                    Repeater {
                        model: [
                            { l: "Accent", c: Tok.accent, r: Math.round(Tok.accent.r * 255), g: Math.round(Tok.accent.g * 255), b: Math.round(Tok.accent.b * 255) },
                            { l: "Blue",   c: "#007AFF", r: 0,   g: 122, b: 255 },
                            { l: "Mint",   c: "#34C759", r: 52,  g: 199, b: 89  },
                            { l: "Amber",  c: "#FF9F0A", r: 255, g: 159, b: 10  },
                            { l: "Coral",  c: "#FF375F", r: 255, g: 55,  b: 95  },
                            { l: "White",  c: "#EAEAEA", r: 235, g: 235, b: 235 },
                            { l: "Off",    c: "#222222", r: 0,   g: 0,   b: 0   }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            width: 22; height: 22; radius: 11
                            color: modelData.c
                            border.width: swMa.containsMouse ? 2 : 1
                            border.color: swMa.containsMouse ? Tok.ink : Tok.ruleHard
                            MouseArea {
                                id: swMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: ctrlPage.setLedColor(modelData.r, modelData.g, modelData.b)
                            }
                        }
                    }
                }
            }
        }

        MacDivider { visible: ctrlPage.activeAnyLed !== null && ctrlPage.activeAnyLed.writable }

        SliderRow {
            visible: ctrlPage.activeAnyLed !== null && ctrlPage.activeAnyLed.writable
            icon: "brightness_6"
            label: "LED brightness"
            value: ctrlPage.activeAnyLed ? (ctrlPage.activeAnyLed.brightness || 0) / 100.0 : 0.5
            readout: ctrlPage.activeAnyLed ? ((ctrlPage.activeAnyLed.brightness || 0) + "%") : "—"
            onMoved: (v) => ctrlPage.setLedBrightness(Math.round(v * 100))
        }
    }

    // ==================== BACK PADDLES & C BUTTON (SWITCH 2 PRO) ====================
    Section { title: "Back paddles & C button"; icon: "tune" }
    MacList {
        Repeater {
            model: [
                { k: "gl", l: "GL · Left grip paddle",  sub: "Rear left handle button on Switch 2 Pro & paddle controllers" },
                { k: "gr", l: "GR · Right grip paddle", sub: "Rear right handle button on Switch 2 Pro & paddle controllers" },
                { k: "c",  l: "C · GameChat button",    sub: "Bottom-center C button on Switch 2 Pro (Quick Access by default)" }
            ]
            delegate: ColumnLayout {
                id: paddleRow
                required property var modelData
                required property int index
                readonly property string pKey: modelData.k
                Layout.fillWidth: true
                spacing: 0
                MacDivider { visible: index > 0 }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.margins: 12
                    spacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 1
                        Text { text: paddleRow.modelData.l; color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: 500 }
                        Text { text: paddleRow.modelData.sub; color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: ctrlPage.paddleChoices
                            delegate: Chip {
                                required property var modelData
                                label: modelData.l
                                on: ctrlPage.paddleVal(paddleRow.pKey) === modelData.k
                                onPicked: ctrlPage.setPaddle(paddleRow.pKey, modelData.k)
                            }
                        }
                    }
                }
            }
        }
    }

    // ==================== NOTIFICATIONS & SHORTCUTS ====================
    Section { title: "Notifications & shortcuts"; icon: "notifications" }
    ToggleCard {
        icon: "battery_alert"
        title: "Controller notifications"
        desc: "Show a toast when a controller connects, disconnects, or drops below 20% / 10% battery"
        on: ctrlPage.ctrlCfg.notifications !== false
        onToggled: ctrlPage.saveCtrlCfg({ notifications: !(ctrlPage.ctrlCfg.notifications !== false) })
    }
    ToggleCard {
        icon: "view_agenda"
        title: "Show controller pill in menu bar"
        desc: "Displays a transient battery and status pill in the bar whenever a controller is connected"
        on: ctrlPage.ctrlCfg.barPill !== false
        onToggled: ctrlPage.saveCtrlCfg({ barPill: !(ctrlPage.ctrlCfg.barPill !== false) })
    }
    ToggleCard {
        icon: "home"
        title: "Home button opens Big Picture"
        desc: "Pressing Guide / PS / Home on the desktop opens sea-shell Big Picture"
        on: ctrlPage.bpCfg.home !== false
        onToggled: ctrlPage.saveBpCfg({ home: !(ctrlPage.bpCfg.home !== false) })
    }
}
