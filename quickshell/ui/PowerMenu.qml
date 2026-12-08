// sea-shell — power / session menu (SUPER+ESC), a component. Esc or click-outside closes.
// Complete split-bento rework:
//   Left:  Primary actions (instant Lock / Suspend on top, hold-to-confirm Log out / Restart / Shut down below)
//   Right: Dedicated Boot & Modes vertical command panel (scales cleanly for EAC Kernel, UEFI, Soft Reboot, Hibernate, Big Picture)
//   Foot:  Live action description + open-windows warning on left, segmented shutdown timer on right
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects

Scope {
    id: root
    property bool shown: false
    property url sticker: ""
    signal closed()

    property bool screensMoved: false
    Connections { target: Quickshell; function onScreensChanged() { root.screensMoved = true } }
    function placeOn(w) {
        var f = Hyprland.focusedMonitor, s = Quickshell.screens, t = null;
        for (var i = 0; f && i < s.length; i++) if (s[i].name === f.name) t = s[i];
        if (!t && s.length) t = s[0];
        if (t && (t !== w.screen || root.screensMoved || !w.backingWindowVisible || !w.visible)) {
            w.visible = false;
            w.screen = t;
            w.visible = true;
        }
        root.screensMoved = false;
    }
    function open() {
        root.placeOn(win);
        root.sel = 0; root.holding = null; root.hoveredExtra = null; root.holdP = 0;
        root.nowDate = new Date();
        upProc.running = true; appsProc.running = true; laterProc.running = true;
        root.shown = true;
    }
    function close() {
        holdAnim.stop();
        root.holding = null; root.hoveredExtra = null; root.holdP = 0;
        root.shown = false;
        root.closed();
    }
    function toggle() { if (root.shown) root.close(); else root.open() }

    property var userProfile: ({})
    FileView {
        path: Quickshell.env("HOME") + "/.config/sea-shell/profile.json"
        watchChanges: true
        onLoaded: { try { root.userProfile = JSON.parse(text()) } catch (e) {} }
        onFileChanged: reload()
    }

    property int sel: 0
    property string up: ""
    property string kernelTag: ""
    property bool kernelIsEac: false
    property date nowDate: new Date()
    Timer { interval: 15000; running: root.shown; repeat: true; onTriggered: root.nowDate = new Date() }

    property real cfgScale: 0
    property var  cfgMonitors: ({})
    function uiFor(scr) {
        var mo = (scr && scr.name && root.cfgMonitors[scr.name]) ? root.cfgMonitors[scr.name].scale : 0;
        if (mo > 0) return mo;
        if (root.cfgScale > 0) return root.cfgScale;
        var h = (scr && scr.height) ? scr.height : 0;
        if (h <= 1440) return 1.0;
        return Math.min(2.5, h / 1080);
    }
    Process {
        running: true
        command: ["sh", "-c", "cat \"$HOME/.config/sea-shell/appearance.json\" 2>/dev/null"]
        stdout: StdioCollector {
            id: apOut
            onStreamFinished: {
                try {
                    var j = JSON.parse(apOut.text);
                    if (j.scale !== undefined) root.cfgScale = j.scale;
                    if (j.monitors) root.cfgMonitors = j.monitors;
                } catch (e) {}
            }
        }
    }

    // Primary 5 actions: [0..1] quick instant actions, [2..4] hold-to-confirm session/power actions
    property var actions: [
        { i: "lock",               l: "Lock",      sub: "Keep everything open", k: Qt.Key_L, c: "~/.config/quickshell/sea-shell/sea-lock.sh", hold: false, what: "Locks the screen immediately." },
        { i: "bedtime",            l: "Suspend",   sub: "Sleep to RAM",         k: Qt.Key_S, c: "systemctl suspend", hold: false, what: "Sleeps the machine; everything stays open." },
        { i: "logout",             l: "Log out",   sub: "End session",          k: Qt.Key_O, c: "systemctl --user is-active -q 'wayland-wm@*.service' && uwsm stop || { hyprctl dispatch 'hl.dsp.exit()'; sleep 3; loginctl terminate-session self; }", hold: true, what: "Signs out and closes open windows." },
        { i: "restart_alt",        l: "Restart",   sub: "Reboot PC",            k: Qt.Key_R, c: "systemctl reboot", hold: true, what: "Restarts the computer." },
        { i: "power_settings_new", l: "Shut down", sub: "Power off",            k: Qt.Key_P, c: "systemctl poweroff", hold: true, crit: true, what: "Turns the computer off completely." }
    ]

    // Right-column Boot & Modes panel items (dynamically populated based on machine capabilities)
    readonly property var eacBoot:      ({ id: "eac",  i: "verified_user",  l: "EAC Kernel",  sub: "Easy Anti-Cheat boot", k: Qt.Key_E, c: "~/.config/quickshell/sea-shell/sea-eac-boot.sh", hold: true,  tone: "ok",     what: "Reboots once into the Easy Anti-Cheat kernel via eac-setup boot." })
    readonly property var firmware:     ({ id: "uefi", i: "memory",         l: "UEFI Setup",  sub: "Enter BIOS / firmware",k: Qt.Key_F, c: "systemctl reboot --firmware-setup", hold: true, tone: "warn", what: "Restarts straight into the UEFI firmware setup." })
    readonly property var softBoot:     ({ id: "soft", i: "bolt",           l: "Soft Reboot", sub: "Skip BIOS / POST",     k: Qt.Key_B, c: "systemctl soft-reboot", hold: true,  tone: "warn",   what: "Restarts Linux userspace quickly without full firmware POST." })
    readonly property var hibernateAct: ({ id: "hib",  i: "ac_unit",        l: "Hibernate",   sub: "Save RAM to disk",     k: Qt.Key_H, c: "systemctl hibernate", hold: true,  tone: "accent", what: "Saves memory to disk and powers off." })
    readonly property var bigPic:       ({ id: "bp",   i: "sports_esports", l: "Big Picture", sub: "Controller gaming UI", k: Qt.Key_G, c: "qs -c sea-shell ipc call bigpicture open", hold: false, tone: "accent", what: "Opens the controller-friendly Big Picture gaming view." })

    readonly property var extraActions: {
        var list = [];
        if (root.hasEacBoot) list.push(root.eacBoot);
        if (root.efi) list.push(root.firmware);
        list.push(root.softBoot);
        if (root.canHibernate) list.push(root.hibernateAct);
        list.push(root.bigPic);
        return list;
    }

    property var hoveredExtra: null
    function run(c) { Quickshell.execDetached(["sh", "-c", c]); root.close() }

    // ---------- hold to confirm ----------
    property var holding: null
    property real holdP: 0
    NumberAnimation {
        id: holdAnim; target: root; property: "holdP"; from: 0; to: 1
        duration: 750; easing.type: Easing.InOutQuad
        onFinished: if (root.holding && root.holdP >= 0.999) root.run(root.holding.c)
    }
    NumberAnimation {
        id: holdBack; target: root; property: "holdP"; to: 0
        duration: Tok.reducedMotion ? 0 : 160; easing.type: Easing.OutCubic
    }
    function press(a) {
        if (!a.hold) { root.run(a.c); return }
        holdBack.stop(); root.holding = a; holdAnim.restart();
    }
    function release() {
        if (!root.holding || root.holdP >= 0.999) return;
        holdAnim.stop(); root.holding = null; holdBack.restart();
    }
    readonly property var showing: root.holding || root.hoveredExtra || root.actions[root.sel]

    // ---------- live machine state ----------
    Process {
        id: upProc
        command: ["awk", "{s=int($1); printf \"%dh %02dm\", s/3600, (s%3600)/60}", "/proc/uptime"]
        stdout: StdioCollector { onStreamFinished: root.up = text.trim() }
    }
    Process {
        running: true
        command: ["uname", "-r"]
        stdout: StdioCollector {
            onStreamFinished: {
                var r = text.trim();
                root.kernelTag = r;
                root.kernelIsEac = /(^|[-_])eac($|[-_])/i.test(r);
            }
        }
    }
    readonly property string batt: {
        var d = UPower.displayDevice;
        if (!d || !d.isLaptopBattery) return "";
        return Math.round((d.percentage || 0) * 100) + "%" + (UPower.onBattery ? "" : " · charging");
    }

    property var apps: []
    Process {
        id: appsProc
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var cs = JSON.parse(text), seen = {}, out = [];
                    for (var i = 0; i < cs.length; i++) {
                        var c = cs[i], k = (c.class || c.initialClass || "").trim();
                        if (!k || c.mapped === false) continue;
                        if (seen[k]) { seen[k].n++; continue }
                        seen[k] = { k: k, n: 1 };
                        out.push(seen[k]);
                    }
                    root.apps = out;
                } catch (err) {}
            }
        }
    }

    property bool efi: false
    Process { running: true; command: ["test", "-d", "/sys/firmware/efi"]; onExited: code => root.efi = code === 0 }
    property bool canHibernate: false
    Process {
        running: true
        command: ["sh", "-c", "awk '/SwapTotal/{exit ($2>0 ? 0 : 1)}' /proc/meminfo"]
        onExited: code => root.canHibernate = code === 0
    }
    property bool hasEacBoot: false
    Process {
        running: true
        command: ["sh", "-c", "command -v eac-setup >/dev/null 2>&1 && ls -d /usr/lib/modules/*eac* >/dev/null 2>&1 && ! uname -r | grep -qiE '(^|[-_])eac($|[-_])'"]
        onExited: code => root.hasEacBoot = code === 0
    }

    // ---------- shut down later ----------
    property string laterAt: ""
    Process {
        id: laterProc
        command: ["systemctl", "--user", "show", "sea-shutdown.timer", "-p", "ActiveState", "-p", "NextElapseUSecRealtime", "--value"]
        stdout: StdioCollector {
            onStreamFinished: {
                var l = text.trim().split("\n");
                var m = (l[1] || "").match(/(\d\d:\d\d):\d\d/);
                root.laterAt = l[0] === "active" && m ? m[1] : "";
            }
        }
    }
    function later(min) {
        Quickshell.execDetached(["sh", "-c",
            "systemctl --user stop sea-shutdown.timer 2>/dev/null; systemd-run --user --unit=sea-shutdown --on-active=" + min + "m --timer-property=AccuracySec=1s systemctl poweroff"
            + " && notify-send -i system-shutdown 'Shutting down in " + (min >= 60 ? min / 60 + " h" : min + " min") + "' 'Open the power menu to cancel'"]);
        root.close();
    }
    function cancelLater() {
        Quickshell.execDetached(["sh", "-c", "systemctl --user stop sea-shutdown.timer && notify-send -i system-shutdown 'Shutdown cancelled'"]);
        root.laterAt = "";
    }

    PanelWindow {
        id: win
        readonly property real ui: root.uiFor(win.screen)
        readonly property bool live: root.shown || stage.fadeP > 0
        anchors { top: true; left: true; bottom: win.live; right: win.live }
        implicitWidth: 1; implicitHeight: 1
        mask: win.live ? allInput : noInput
        Region { id: noInput }
        Region { id: allInput; item: win.contentItem }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:power"
        WlrLayershell.layer: (win.live) ? WlrLayer.Overlay : WlrLayer.Bottom
        Connections {
            target: win.WlrLayershell
            function onLayerChanged() {
                if (!win.visible) return;
                win.visible = false;
                win.visible = Qt.binding(function() { return true; });
            }
        }
        WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        Binding { target: win.contentItem; property: "scale"; value: win.ui }

        Item {
            id: stage
            anchors.fill: parent
            readonly property real fadeP: card.opacity
            visible: root.shown || card.opacity > 0

            // Soft darkened backdrop scrim (fades independently)
            Rectangle {
                anchors.centerIn: parent
                width: win.contentItem.width / win.ui
                height: win.contentItem.height / win.ui
                color: Qt.rgba(0.03, 0.04, 0.07, 0.62)
                opacity: card.opacity
                MouseArea { anchors.fill: parent; onClicked: root.close() }
            }

            // Keyboard controller
            Item {
                anchors.fill: parent; focus: root.shown
                function keyAction(k) {
                    for (var i = 0; i < root.actions.length; i++) if (k === root.actions[i].k) return root.actions[i];
                    for (var j = 0; j < root.extraActions.length; j++) if (k === root.extraActions[j].k) return root.extraActions[j];
                    return null;
                }
                Keys.onPressed: (e) => {
                    e.accepted = true;
                    if (e.isAutoRepeat) return;
                    if (e.key === Qt.Key_Escape) { if (root.holding) root.release(); else root.close(); return }
                    if (root.holding) return;
                    var n = root.actions.length;
                    if (e.key === Qt.Key_Left  || e.key === Qt.Key_Backtab) { root.sel = (root.sel + n - 1) % n; return }
                    if (e.key === Qt.Key_Right || e.key === Qt.Key_Tab)     { root.sel = (root.sel + 1) % n; return }
                    if (e.key === Qt.Key_Down) { root.sel = root.sel < 2 ? Math.min(4, root.sel + 2) : root.sel; return }
                    if (e.key === Qt.Key_Up)   { root.sel = root.sel >= 2 ? Math.min(1, root.sel - 2) : root.sel; return }
                    if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { root.press(root.actions[root.sel]); return }
                    if (e.key >= Qt.Key_1 && e.key <= Qt.Key_5) { root.sel = e.key - Qt.Key_1; root.press(root.actions[root.sel]); return }
                    var a = keyAction(e.key);
                    if (a) { var i = root.actions.indexOf(a); if (i >= 0) root.sel = i; root.press(a) }
                }
                Keys.onReleased: (e) => { if (!e.isAutoRepeat) { e.accepted = true; root.release() } }
            }

            // ==================== MAIN BENTO CARD (Tok v2 Glass) ====================
            Glass {
                id: card
                sheet: true
                anchors.centerIn: parent
                width: 752
                height: body.implicitHeight + 44
                radius: Tok.rDrop + 2
                opacity: root.shown ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Tok.reducedMotion ? 0 : (root.shown ? 130 : 90); easing.type: Easing.OutCubic } }
                layer.enabled: opacity > 0 && opacity < 1
                scale: root.shown ? 1.0 : 0.96
                Behavior on scale { NumberAnimation { duration: Tok.reducedMotion ? 0 : 140; easing.type: Easing.OutCubic } }

                MouseArea { anchors.fill: parent }

                Column {
                    id: body
                    x: 22; y: 22
                    width: parent.width - 44
                    spacing: 16

                    // -------- 1. Top Masthead: Identity + Status Pills + Live Clock --------
                    Item {
                        width: parent.width
                        height: 58

                        Rectangle {
                            id: face
                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            width: 50; height: 50; radius: 25
                            color: Tok.primaryContainer
                            Text { anchors.centerIn: parent; text: "person"; font.family: "Material Symbols Rounded"; font.variableAxes: ({ "FILL": 0, "wght": 500 }); font.pixelSize: 24; color: Tok.containerInk }
                            Image {
                                id: faceImg; anchors.fill: parent; visible: false
                                source: root.userProfile.avatar ? "file://" + root.userProfile.avatar : ""
                                fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 128
                            }
                            MultiEffect {
                                anchors.fill: parent; source: faceImg; visible: faceImg.status === Image.Ready
                                maskEnabled: true; maskSource: faceMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1
                            }
                            Rectangle { id: faceMask; anchors.fill: parent; radius: 25; visible: false; layer.enabled: true }
                        }

                        Column {
                            anchors.left: face.right; anchors.leftMargin: 14
                            anchors.right: clockCol.left; anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            Text {
                                id: nameT
                                width: parent.width
                                elide: Text.ElideRight
                                text: root.userProfile.name || Quickshell.env("USER") || ""
                                FontMetrics { id: plainName; font.family: Tok.sans; font.pixelSize: 100; font.weight: Font.DemiBold }
                                FontMetrics { id: chosenName; font.family: root.userProfile.font || Tok.sans; font.pixelSize: 100; font.weight: Font.DemiBold }
                                readonly property real opticalScale: {
                                    var a = plainName.tightBoundingRect(text).width, b = chosenName.tightBoundingRect(text).width;
                                    if (!(a > 0 && b > 0 && plainName.xHeight > 0 && chosenName.xHeight > 0)) return 1;
                                    return Math.max(1, Math.min(2, Math.sqrt(plainName.xHeight / chosenName.xHeight * a / b)));
                                }
                                font.family: root.userProfile.font || Tok.sans
                                font.weight: Font.DemiBold
                                font.pixelSize: Math.round(Math.min(22, (root.userProfile.nameSize || 20) * 0.75) * opticalScale)
                                color: root.userProfile.color || Tok.ink
                                layer.enabled: root.userProfile.glow === true
                                layer.effect: MultiEffect { shadowEnabled: true; shadowColor: root.userProfile.color || Tok.accent; shadowBlur: 0.6; shadowOpacity: 0.6 }
                            }

                            Row {
                                spacing: 8
                                Row {
                                    visible: root.up !== ""
                                    spacing: 4
                                    Text { text: "schedule"; font.family: "Material Symbols Rounded"; font.variableAxes: ({ "FILL": 0, "wght": 500 }); font.pixelSize: 13; color: Tok.ink3; anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: "Up " + root.up; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans; anchors.verticalCenter: parent.verticalCenter }
                                }
                                Text { visible: root.up !== "" && root.batt !== ""; text: "·"; color: Tok.ink3; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
                                Row {
                                    visible: root.batt !== ""
                                    spacing: 4
                                    Text { text: "battery_full"; font.family: "Material Symbols Rounded"; font.variableAxes: ({ "FILL": 0, "wght": 500 }); font.pixelSize: 13; color: Tok.ok; anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: root.batt; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans; anchors.verticalCenter: parent.verticalCenter }
                                }
                                Rectangle {
                                    visible: root.kernelIsEac
                                    width: eacOnRow.implicitWidth + 12; height: 20; radius: 10
                                    color: Tok.okWash
                                    anchors.verticalCenter: parent.verticalCenter
                                    Row {
                                        id: eacOnRow; anchors.centerIn: parent; spacing: 4
                                        Image {
                                            source: Qt.resolvedUrl("brand-eac.png")
                                            width: 12; height: 12; fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                        Text { text: "EAC Active"; color: Tok.ok; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                                    }
                                }
                            }
                        }

                        Column {
                            id: clockCol
                            anchors.right: parent.right
                            anchors.rightMargin: root.sticker.toString().length > 0 ? 64 : 4
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1
                            Text {
                                anchors.right: parent.right
                                text: Qt.formatTime(root.nowDate, "HH:mm")
                                color: Tok.ink; font.pixelSize: 22; font.family: Tok.mono; font.weight: Font.Bold; font.features: ({ "tnum": 1 })
                            }
                            Text {
                                anchors.right: parent.right
                                text: Qt.formatDate(root.nowDate, "ddd, d MMM")
                                color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                            }
                        }
                    }

                    // -------- 2. Main Split Bento Grid --------
                    Row {
                        width: parent.width
                        spacing: 14

                        Column {
                            id: leftCol
                            width: 428
                            spacing: 10

                            // Top 2-Up: Instant actions (Lock & Suspend)
                            Row {
                                width: parent.width
                                spacing: 10
                                Repeater {
                                    model: [0, 1]
                                    delegate: Rectangle {
                                        id: quickTile
                                        required property int modelData
                                        readonly property var act: root.actions[modelData]
                                        readonly property bool cur: root.sel === modelData
                                        width: (leftCol.width - 10) / 2
                                        height: 98
                                        radius: cur ? 24 : Tok.rPod
                                        scale: quickMa.pressed ? 0.975 : (cur ? 1.015 : 1.0)
                                        color: cur ? Tok.primaryContainer : Tok.wellFill
                                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                        Behavior on radius { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }
                                        Behavior on scale { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }

                                        Row {
                                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 16; rightMargin: 14 }
                                            spacing: 13

                                            Rectangle {
                                                width: 44; height: 44; radius: quickTile.cur ? 22 : 14
                                                anchors.verticalCenter: parent.verticalCenter
                                                color: quickTile.cur ? Tok.accent : Tok.podFill
                                                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                                Behavior on radius { NumberAnimation { duration: Tok.mFast } }
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: quickTile.act.i
                                                    font.family: "Material Symbols Rounded"; font.variableAxes: ({ "FILL": 0, "wght": 500 }); font.pixelSize: 22
                                                    color: quickTile.cur ? Tok.accentInk : Tok.accent
                                                }
                                            }
                                            Column {
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 2
                                                Text {
                                                    text: quickTile.act.l
                                                    color: quickTile.cur ? Tok.containerInk : Tok.ink; font.pixelSize: 15; font.family: Tok.sans; font.weight: Font.DemiBold
                                                }
                                                Text {
                                                    text: quickTile.act.sub
                                                    color: quickTile.cur ? Tok.alpha(Tok.containerInk, 0.74) : Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                                                }
                                            }
                                        }

                                        Rectangle {
                                            anchors { top: parent.top; right: parent.right; margins: 10 }
                                            width: 22; height: 20; radius: 6
                                            color: quickTile.cur ? Tok.alpha(Tok.containerInk, 0.14) : Tok.podFill
                                            Text {
                                                anchors.centerIn: parent
                                                text: String.fromCharCode(quickTile.act.k)
                                                color: quickTile.cur ? Tok.containerInk : Tok.ink3
                                                font.pixelSize: 10; font.family: Tok.mono; font.weight: Font.Bold
                                            }
                                        }

                                        MouseArea {
                                            id: quickMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onEntered: if (!root.holding) { root.hoveredExtra = null; root.sel = quickTile.modelData }
                                            onClicked: { root.sel = quickTile.modelData; root.press(quickTile.act) }
                                        }
                                    }
                                }
                            }

                            // Bottom 3-Up: Hold-to-confirm Power Actions
                            Row {
                                width: parent.width
                                spacing: 10
                                Repeater {
                                    model: [2, 3, 4]
                                    delegate: Rectangle {
                                        id: holdTile
                                        required property int modelData
                                        readonly property var act: root.actions[modelData]
                                        readonly property bool cur: root.sel === modelData
                                        readonly property bool held: root.holding === act
                                        readonly property color tint: act.crit ? Tok.crit : (modelData === 3 ? Tok.warn : Tok.accent)
                                        width: (leftCol.width - 20) / 3
                                        height: 136
                                        radius: (cur || held) ? 24 : Tok.rPod
                                        scale: held ? 0.965 : (cur ? 1.02 : 1.0)
                                        color: held
                                            ? Tok.alpha(tint, 0.24)
                                            : (cur ? Tok.alpha(tint, 0.14) : Tok.wellFill)
                                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                        Behavior on radius { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }
                                        Behavior on scale { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }

                                        Item {
                                            anchors.horizontalCenter: parent.horizontalCenter; y: 16
                                            width: 54; height: 54
                                            Rectangle {
                                                anchors.fill: parent; radius: 27; color: Tok.alpha(holdTile.tint, holdTile.cur ? 0.18 : 0.10)
                                            }
                                            Shape {
                                                anchors.fill: parent
                                                visible: holdTile.held && root.holdP > 0
                                                preferredRendererType: Shape.CurveRenderer
                                                ShapePath {
                                                    strokeColor: holdTile.tint; strokeWidth: 3.5; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                                    PathAngleArc { centerX: 27; centerY: 27; radiusX: 25; radiusY: 25; startAngle: -90; sweepAngle: 360 * root.holdP }
                                                }
                                            }
                                            Text {
                                                anchors.centerIn: parent
                                                text: holdTile.act.i
                                                font.family: "Material Symbols Rounded"; font.variableAxes: ({ "FILL": 0, "wght": 500 }); font.pixelSize: 25
                                                color: (holdTile.cur || holdTile.held || holdTile.act.crit) ? holdTile.tint : Tok.ink2
                                            }
                                        }

                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter; y: 80
                                            text: holdTile.act.l
                                            color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: Font.DemiBold
                                        }
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter; y: 101
                                            text: "hold " + String.fromCharCode(holdTile.act.k).toLowerCase()
                                            color: holdTile.cur ? holdTile.tint : Tok.ink3
                                            font.pixelSize: 10; font.family: Tok.mono
                                        }

                                        MouseArea {
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onEntered: if (!root.holding) { root.hoveredExtra = null; root.sel = holdTile.modelData }
                                            onPressed: { root.sel = holdTile.modelData; root.press(holdTile.act) }
                                            onReleased: root.release()
                                            onCanceled: root.release()
                                        }
                                    }
                                }
                            }
                        }

                        // ==== RIGHT BENTO: Boot & Modes Tonal Pod ====
                        Rectangle {
                            width: body.width - leftCol.width - 14
                            height: Math.max(leftCol.implicitHeight, rightInner.implicitHeight + 24)
                            radius: Tok.rPod
                            color: Tok.wellFill

                            Column {
                                id: rightInner
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                                spacing: 7

                                Text {
                                    text: "Boot & modes"
                                    color: Tok.ink3
                                    font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold
                                    leftPadding: 4
                                }

                                Column {
                                    width: parent.width
                                    spacing: 5
                                    Repeater {
                                        model: root.extraActions
                                        delegate: Rectangle {
                                            id: cmdRow
                                            required property var modelData
                                            readonly property bool held: root.holding === modelData
                                            readonly property color rowTone: modelData.tone === "ok" ? Tok.ok
                                                : (modelData.tone === "warn" ? Tok.warn : Tok.accent)
                                            width: parent.width
                                            height: root.extraActions.length >= 5 ? 38 : 42
                                            radius: Tok.rRow
                                            color: held ? Tok.alpha(rowTone, 0.20)
                                                 : (cmdMa.containsMouse ? Tok.podFill : "transparent")
                                            Behavior on color { ColorAnimation { duration: Tok.mFast } }

                                            ClippingRectangle {
                                                visible: cmdRow.held && root.holdP > 0
                                                anchors.fill: parent
                                                radius: cmdRow.radius
                                                color: "transparent"
                                                Rectangle {
                                                    width: parent.width * root.holdP
                                                    height: parent.height
                                                    color: Tok.alpha(cmdRow.rowTone, 0.30)
                                                }
                                                Rectangle {
                                                    anchors { left: parent.left; bottom: parent.bottom }
                                                    width: parent.width * root.holdP
                                                    height: 3
                                                    color: cmdRow.rowTone
                                                }
                                            }

                                            Row {
                                                anchors { left: parent.left; right: keyBadge.left; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                                                spacing: 9

                                                Rectangle {
                                                    width: 26; height: 26; radius: 8
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    color: Tok.alpha(cmdRow.rowTone, 0.16)
                                                    Image {
                                                        visible: cmdRow.modelData.id === "eac"
                                                        anchors.centerIn: parent
                                                        source: Qt.resolvedUrl("brand-eac.png")
                                                        width: 18; height: 18; fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true
                                                    }
                                                    Text {
                                                        visible: cmdRow.modelData.id !== "eac"
                                                        anchors.centerIn: parent
                                                        text: cmdRow.modelData.i
                                                        font.family: "Material Symbols Rounded"; font.variableAxes: ({ "FILL": 0, "wght": 500 }); font.pixelSize: 15
                                                        color: cmdRow.rowTone
                                                    }
                                                }
                                                Column {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    spacing: 0
                                                    Text {
                                                        text: cmdRow.modelData.l
                                                        color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold
                                                    }
                                                    Text {
                                                        visible: root.extraActions.length <= 4
                                                        text: cmdRow.modelData.sub
                                                        color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans
                                                    }
                                                }
                                            }

                                            Rectangle {
                                                id: keyBadge
                                                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                                width: keyLbl.implicitWidth + 10; height: 20; radius: 6
                                                color: cmdRow.held ? Tok.alpha(cmdRow.rowTone, 0.22) : Tok.podFill
                                                Text {
                                                    id: keyLbl; anchors.centerIn: parent
                                                    text: (cmdRow.modelData.hold ? "hold " : "") + String.fromCharCode(cmdRow.modelData.k).toLowerCase()
                                                    color: cmdRow.held ? cmdRow.rowTone : Tok.ink3
                                                    font.pixelSize: 9; font.family: Tok.mono; font.weight: Font.DemiBold
                                                }
                                            }

                                            MouseArea {
                                                id: cmdMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onEntered: root.hoveredExtra = cmdRow.modelData
                                                onExited: if (root.hoveredExtra === cmdRow.modelData) root.hoveredExtra = null
                                                onPressed: root.press(cmdRow.modelData)
                                                onReleased: root.release()
                                                onCanceled: root.release()
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // -------- 3. Context Status + Open Windows + Segmented Shutdown Timer --------
                    Rectangle { width: parent.width; height: 1; color: Tok.hairline }

                    Column {
                        width: parent.width
                        spacing: 10

                        Item {
                            width: parent.width
                            height: 32

                            Row {
                                anchors.left: parent.left; anchors.right: timerSeg.left; anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 7
                                Rectangle {
                                    width: 7; height: 7; radius: 3.5; anchors.verticalCenter: parent.verticalCenter
                                    color: root.holding ? (root.holding.crit ? Tok.crit : Tok.warn) : (root.showing.hold ? Tok.warn : Tok.accent)
                                }
                                Text {
                                    width: parent.width - 16
                                    elide: Text.ElideRight
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.holding
                                        ? ("Keep holding to " + root.holding.l.toLowerCase() + " — release to cancel")
                                        : (root.showing.what + (root.showing.hold ? " (hold to confirm)" : ""))
                                    color: root.holding ? (root.holding.crit ? Tok.crit : Tok.warn) : Tok.ink2
                                    font.pixelSize: 12; font.family: Tok.sans
                                }
                            }

                            Rectangle {
                                id: timerSeg
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                width: timerRow.implicitWidth + 12
                                height: 32; radius: 16
                                color: root.laterAt ? Tok.warnWash : Tok.wellFill

                                Row {
                                    id: timerRow; anchors.centerIn: parent; spacing: 3
                                    Row {
                                        spacing: 4; leftPadding: 6; rightPadding: 4
                                        anchors.verticalCenter: parent.verticalCenter
                                        Text {
                                            text: "timer"; font.family: "Material Symbols Rounded"; font.variableAxes: ({ "FILL": 0, "wght": 500 }); font.pixelSize: 15
                                            color: root.laterAt ? Tok.warn : Tok.ink3; anchors.verticalCenter: parent.verticalCenter
                                        }
                                        Text {
                                            visible: root.laterAt !== ""
                                            text: root.laterAt
                                            color: Tok.warn; font.pixelSize: 11; font.family: Tok.mono; font.weight: Font.Bold
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }
                                    Repeater {
                                        model: root.laterAt
                                            ? [{ l: "Cancel", m: 0 }]
                                            : [{ l: "15m", m: 15 }, { l: "30m", m: 30 }, { l: "1h", m: 60 }, { l: "2h", m: 120 }]
                                        delegate: Rectangle {
                                            required property var modelData
                                            width: lt.implicitWidth + 14; height: 24; radius: 12
                                            anchors.verticalCenter: parent.verticalCenter
                                            color: lma.containsMouse
                                                ? (root.laterAt ? Tok.alpha(Tok.warn, 0.25) : Tok.primaryContainer)
                                                : "transparent"
                                            Text {
                                                id: lt; anchors.centerIn: parent; text: modelData.l
                                                color: root.laterAt ? Tok.warn : (lma.containsMouse ? Tok.containerInk : Tok.ink2)
                                                font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold
                                            }
                                            MouseArea {
                                                id: lma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: modelData.m ? root.later(modelData.m) : root.cancelLater()
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Item {
                            width: parent.width; height: 26
                            visible: root.apps.length > 0
                            readonly property bool closing: !!root.showing.hold
                            Row {
                                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                opacity: parent.closing ? 1.0 : 0.65
                                Behavior on opacity { NumberAnimation { duration: Tok.mFast } }
                                Text {
                                    height: 26; verticalAlignment: Text.AlignVCenter; rightPadding: 2
                                    text: parent.parent.closing ? "Will close:" : "Open apps:"
                                    color: parent.parent.closing ? Tok.warn : Tok.ink3
                                    font.pixelSize: 11; font.family: Tok.sans
                                    font.weight: parent.parent.closing ? Font.DemiBold : Font.Normal
                                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                }
                                Repeater {
                                    model: root.apps.slice(0, 6)
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property var entry: DesktopEntries.applications.values.length >= 0 ? DesktopEntries.heuristicLookup(modelData.k) : null
                                        readonly property string iconSrc: {
                                            var p = entry && entry.icon ? Quickshell.iconPath(entry.icon, true) : "";
                                            if (p !== "") return p;
                                            return Quickshell.iconPath((modelData.k || "").toLowerCase(), true);
                                        }
                                        width: chip.implicitWidth + 14; height: 24; radius: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: Tok.wellFill
                                        Row {
                                            id: chip; anchors.centerIn: parent; spacing: 5
                                            IconImage {
                                                width: 15; height: 15; anchors.verticalCenter: parent.verticalCenter
                                                source: parent.parent.iconSrc
                                                visible: parent.parent.iconSrc !== ""
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: (entry && entry.name ? entry.name : modelData.k) + (modelData.n > 1 ? " ×" + modelData.n : "")
                                                color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans
                                                width: Math.min(implicitWidth, 110); elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }
                                Text {
                                    visible: root.apps.length > 6
                                    height: 26; verticalAlignment: Text.AlignVCenter
                                    text: "+" + (root.apps.length - 6) + " more"
                                    color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                                }
                            }
                        }
                    }
                }
            }

            // Subtle floating keyboard legend beneath the card
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: card.bottom; anchors.topMargin: 14
                opacity: card.opacity
                text: "←→↑↓ select · ⏎ confirm · l s o r p · e f b h g · esc to close"
                color: Qt.rgba(1, 1, 1, 0.58)
                font.pixelSize: 11; font.family: Tok.sans
            }

            // Optional corner sticker (Settings → Appearance → Stickers)
            AnimatedImage {
                visible: root.sticker.toString().length > 0
                anchors.right: card.right; anchors.rightMargin: -28
                anchors.top: card.top; anchors.topMargin: -34
                width: 92; height: 92; rotation: 8
                opacity: card.opacity
                source: root.sticker
                playing: root.shown && !Tok.reducedMotion
                fillMode: Image.PreserveAspectFit; smooth: true
                layer.enabled: true
                layer.effect: MultiEffect { shadowEnabled: true; shadowColor: Qt.rgba(0, 0, 0, 0.35); shadowBlur: 0.45; shadowVerticalOffset: 4 }
            }
        }
    }
}
