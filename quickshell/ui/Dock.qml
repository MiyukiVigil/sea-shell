// sea-shell — dock (Tok v2 Material You × sea-shell).
// Floating app shelf with responsive max-width clamping, optional App Launcher end-cap,
// Tok v2 sea-glass surface, active-app tonal highlight pod, drag-to-reorder pinned apps,
// and a real right-click Tok v2 context menu (per-window switcher, New Window, Pin/Unpin, Close).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Hyprland

Item {
    id: dock

    // ---- configuration (bound from shell.qml) ----
    property bool   dockEnabled: false
    property string edge: "bottom"          // bottom | top | left | right
    property int    iconSize: 40
    property string mode: "always"          // always | autohide | intelligent
    property bool   zoomEnabled: true
    property bool   showRunning: true       // append running apps that are not pinned
    property bool   showLabels: true        // name tooltip on hover
    property bool   showLauncher: true      // optional leading App Launcher button
    property real   surfaceOpacity: 0.8
    property string attnKey: ""
    property int    attnNonce: 0
    property var    cfgMonitors: ({})
    property real   cfgScale: 0

    signal openLauncher()

    readonly property bool vertical: dock.edge === "left" || dock.edge === "right"

    // ---------- per-monitor helpers ----------
    function monDock(name) { var m = name ? dock.cfgMonitors[name] : null; return !(m && m.dock === false); }
    function monScale(name) { var m = name ? dock.cfgMonitors[name] : null; return (m && m.scale > 0) ? m.scale : 0; }
    function uiFor(scr) {
        var mo = (scr && scr.name) ? dock.monScale(scr.name) : 0;
        if (mo > 0) return mo;
        if (dock.cfgScale > 0) return dock.cfgScale;
        var h = (scr && scr.height) ? scr.height : 0;
        if (h <= 0) { var ss = Quickshell.screens; for (var i = 0; i < ss.length; i++) if (ss[i] && ss[i].height > h) h = ss[i].height; }
        if (h <= 1440) return 1.0;
        return Math.min(2.5, h / 1080);
    }

    // ---------- pinned apps (own file: ~/.config/sea-shell/dock.json) ----------
    property var pinned: []
    Process {
        running: true
        command: ["sh","-c","cat \"$HOME/.config/sea-shell/dock.json\" 2>/dev/null"]
        stdout: StdioCollector { id: pinOut; onStreamFinished: {
            try {
                var t = pinOut.text.trim(); if (!t) return;
                var j = JSON.parse(t);
                if (Array.isArray(j.pinned)) dock.pinned = j.pinned;
            } catch (e) {}
        } }
    }
    function savePins() {
        var s = JSON.stringify({ pinned: dock.pinned });
        Quickshell.execDetached(["python3","-c",
            "import sys,os,pathlib; p=pathlib.Path(os.path.expanduser('~/.config/sea-shell'))/'dock.json'; p.parent.mkdir(parents=True,exist_ok=True); p.write_text(sys.argv[1])",
            s]);
    }
    function isPinned(key) { return dock.pinned.indexOf(key) >= 0; }
    function togglePin(key) {
        if (!key) return;
        var p = dock.pinned.slice(), i = p.indexOf(key);
        if (i >= 0) p.splice(i, 1); else p.push(key);
        dock.pinned = p;
        dock.savePins();
        for (var n = 0; n < dock.items.length; n++)
            if (dock.items[n].key === dock.hoverKey) { dock.hoverIndex = n; break; }
    }
    function movePin(fromKey, delta) {
        var p = dock.pinned.slice();
        var i = p.indexOf(fromKey);
        if (i < 0) return;
        var to = Math.max(0, Math.min(p.length - 1, i + delta));
        if (to === i) return;
        p.splice(i, 1);
        p.splice(to, 0, fromKey);
        dock.pinned = p;
        dock.savePins();
    }

    // ---------- desktop entry index ----------
    readonly property var entryIndex: {
        var idx = {}, apps = [];
        try { apps = DesktopEntries.applications.values; } catch (e) { return idx; }
        function put(k, a) {
            var kk = ("" + (k || "")).trim().toLowerCase();
            if (kk !== "" && idx[kk] === undefined) idx[kk] = a;
        }
        for (var i = 0; i < apps.length; i++) {
            var a = apps[i]; if (!a) continue;
            put(a.startupClass, a);
            put(("" + (a.id || "")).replace(/\.desktop$/i, ""), a);
            put(a.name, a);
        }
        for (var j = 0; j < apps.length; j++) {
            var b = apps[j]; if (!b) continue;
            var ex = ("" + (b.execString || "")).trim().split(/\s+/)[0];
            if (ex) put(ex.split("/").pop(), b);
        }
        return idx;
    }
    function entryFor(cls) {
        var idx = dock.entryIndex;
        var k = ("" + (cls || "")).trim().toLowerCase();
        if (k === "") return null;
        var e = null;
        try { e = DesktopEntries.heuristicLookup(cls); } catch (err) {}
        if (e) return e;
        e = idx[k]; if (e) return e;
        var seg = k.split(".");
        if (seg.length > 1) { e = idx[seg[seg.length - 1]]; if (e) return e; }
        var dashed = k.replace(/-(electron|bin|git|stable|desktop)$/, "");
        if (dashed !== k) { e = idx[dashed]; if (e) return e; }
        return null;
    }

    // ---------- running windows, grouped by class ----------
    property int _tick: 0
    Connections {
        target: Hyprland
        ignoreUnknownSignals: true
        function onRawEvent(ev) { dock._tick++; refreshDebounce.restart(); }
    }
    Timer { id: refreshDebounce; interval: 140; repeat: false
        onTriggered: { try { Hyprland.refreshToplevels(); Hyprland.refreshMonitors(); } catch (e) {} } }
    // Gentle heartbeat for window drags in intelligent mode (2.5s instead of 1.2s)
    Timer { interval: 2500; repeat: true; running: dock.dockEnabled && dock.mode === "intelligent"
        onTriggered: { try { Hyprland.refreshToplevels(); dock._tick++; } catch (e) {} } }

    readonly property var groups: {
        var _ = dock._tick;
        var wins = [], map = {}, order = [];
        try { wins = (Hyprland && Hyprland.toplevels) ? Hyprland.toplevels.values : []; } catch (e) { return { map: {}, order: [] }; }
        for (var i = 0; i < wins.length; i++) {
            var t = wins[i];
            if (!t || !t.wayland) continue;
            var cls = ("" + (t.wayland.appId || "")).trim();
            if (cls === "") continue;
            var k = cls.toLowerCase();
            if (!map[k]) { map[k] = { key: k, cls: cls, wins: [] }; order.push(k); }
            map[k].wins.push(t);
        }
        return { map: map, order: order };
    }

    readonly property var items: {
        var g = dock.groups, out = [], seen = {};
        for (var i = 0; i < dock.pinned.length; i++) {
            var k = ("" + dock.pinned[i]).toLowerCase();
            if (seen[k]) continue; seen[k] = true;
            var grp = g.map[k];
            out.push({ key: k, cls: grp ? grp.cls : dock.pinned[i], entry: dock.entryFor(k),
                       wins: grp ? grp.wins : [], count: grp ? grp.wins.length : 0, pinned: true });
        }
        if (dock.showRunning) {
            for (var j = 0; j < g.order.length; j++) {
                var kk = g.order[j];
                if (seen[kk]) continue; seen[kk] = true;
                var gg = g.map[kk];
                out.push({ key: kk, cls: gg.cls, entry: dock.entryFor(kk),
                           wins: gg.wins, count: gg.wins.length, pinned: false });
            }
        }
        return out;
    }

    // ---------- activation & window actions ----------
    function labelFor(it) {
        if (!it) return "";
        if (it.entry && it.entry.name) return it.entry.name;
        return it.cls || "";
    }
    function focusWin(w) {
        if (!w) return;
        try {
            if (w.lastIpcObject && w.lastIpcObject.address)
                Hyprland.dispatch("hl.dsp.focus({ window = 'address:" + w.lastIpcObject.address + "' })");
            else if (w.wayland) w.wayland.activate();
        } catch (e) {}
    }
    function closeWin(w) {
        if (!w) return;
        try {
            if (w.wayland) w.wayland.close();
            else if (w.lastIpcObject && w.lastIpcObject.address)
                Hyprland.dispatch("hl.dsp.close({ window = 'address:" + w.lastIpcObject.address + "' })");
        } catch (e) {}
    }
    function closeAll(it) {
        if (!it || !it.wins) return;
        for (var i = 0; i < it.wins.length; i++) dock.closeWin(it.wins[i]);
    }
    function launchEntry(entry) {
        if (!entry) return;
        var cmd = entry.command;
        if (!entry.runInTerminal && cmd && cmd.length > 0) {
            var argv = ["systemd-run", "--user", "--scope", "--quiet", "--slice=app.slice", "--"];
            for (var i = 0; i < cmd.length; i++) argv.push("" + cmd[i]);
            Quickshell.execDetached(argv);
        } else {
            entry.execute();
        }
    }
    function activate(it) {
        if (!it) return;
        if (it.count === 0) { if (it.entry) dock.launchEntry(it.entry); return; }
        var ws = it.wins.slice();
        ws.sort(function (a, b) {
            var ai = (a && a.lastIpcObject && a.lastIpcObject.focusHistoryID !== undefined) ? a.lastIpcObject.focusHistoryID : 9999;
            var bi = (b && b.lastIpcObject && b.lastIpcObject.focusHistoryID !== undefined) ? b.lastIpcObject.focusHistoryID : 9999;
            return ai - bi;
        });
        var target = ws[0];
        if (ws.length > 1 && target && target.activated) target = ws[1];
        dock.focusWin(target);
    }
    function launchNew(it) { if (it && it.entry) dock.launchEntry(it.entry); }

    // ---------- context menu state (shared across monitors) ----------
    property bool   menuOpen: false
    property var    menuScreen: null
    property string menuKey: ""
    property real   menuAnchorX: 0   // native coords relative to monitor
    property real   menuAnchorY: 0
    readonly property var menuItem: {
        if (!dock.menuOpen || dock.menuKey === "") return null;
        for (var i = 0; i < dock.items.length; i++)
            if (dock.items[i].key === dock.menuKey) return dock.items[i];
        return null;
    }
    function openContextMenu(scr, it, ax, ay) {
        dock.menuScreen = scr;
        dock.menuKey = it.key;
        dock.menuAnchorX = ax;
        dock.menuAnchorY = ay;
        dock.menuOpen = true;
    }
    function closeContextMenu() {
        dock.menuOpen = false;
        dock.menuKey = "";
    }

    // ---------- shared base geometry ----------
    readonly property int pad: 10
    readonly property int gap: 8
    readonly property int tipRoom: 240

    function monGeom(name) {
        try {
            var ms = Hyprland.monitors.values;
            for (var i = 0; i < ms.length; i++) {
                var m = ms[i];
                if (m && m.name === name) {
                    var s = m.scale > 0 ? m.scale : 1;
                    return { x: m.x, y: m.y, w: m.width / s, h: m.height / s };
                }
            }
        } catch (e) {}
        return null;
    }

    // ============ one dock per monitor ============
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: win
            property var modelData
            screen: modelData
            visible: dock.dockEnabled && (dock.items.length > 0 || dock.showLauncher)
                     && dock.monDock(win.modelData ? win.modelData.name : "")
            readonly property real ui: dock.uiFor(win.screen)
            readonly property string monName: win.modelData ? win.modelData.name : ""

            // ---- responsive clamping: shrink icon size smoothly so the dock never exceeds 86% of screen ----
            readonly property real screenAxisN: {
                var scr = win.modelData;
                var px = scr ? (dock.vertical ? scr.height : scr.width) : (dock.vertical ? 1080 : 1920);
                return Math.max(480, px / win.ui);
            }
            readonly property int totalSlots: dock.items.length + (dock.showLauncher ? 1 : 0)
            readonly property real maxCardLen: win.screenAxisN * 0.86
            readonly property int effIcon: {
                var n = Math.max(1, win.totalSlots);
                var maxSlot = Math.floor((win.maxCardLen - dock.pad * 2) / n);
                return Math.max(24, Math.min(dock.iconSize, maxSlot - 12));
            }
            readonly property int slot: win.effIcon + 12
            readonly property int thickness: win.effIcon + dock.pad * 2
            readonly property int headroom: Math.round(win.effIcon * 0.62)
            readonly property int cardLen: win.totalSlots > 0 ? (win.totalSlots * win.slot + dock.pad * 2) : 0

            color: "transparent"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "sea-shell:dock"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            // ---- reveal / hide ----
            property bool hovered: false
            property bool revealed: false
            readonly property bool covered: {
                var _ = dock._tick;
                if (dock.mode !== "intelligent") return false;
                var g = dock.monGeom(win.monName); if (!g) return false;
                var cw = dock.vertical ? (win.thickness * win.ui) : (win.cardLen * win.ui);
                var ch = dock.vertical ? (win.cardLen * win.ui) : (win.thickness * win.ui);
                var gp = dock.gap * win.ui;
                var rx = dock.edge === "left"  ? g.x + gp
                       : dock.edge === "right" ? g.x + g.w - gp - cw
                       : g.x + (g.w - cw) / 2;
                var ry = dock.edge === "top"    ? g.y + gp
                       : dock.edge === "bottom" ? g.y + g.h - gp - ch
                       : g.y + (g.h - ch) / 2;
                var wins = [];
                try { wins = Hyprland.toplevels.values; } catch (e) { return false; }
                for (var i = 0; i < wins.length; i++) {
                    var t = wins[i]; if (!t) continue;
                    if (t.monitor && t.monitor.name && t.monitor.name !== win.monName) continue;
                    try {
                        var mm = Hyprland.monitors.values, aws = -999;
                        for (var q = 0; q < mm.length; q++) if (mm[q].name === win.monName && mm[q].activeWorkspace) aws = mm[q].activeWorkspace.id;
                        if (t.workspace && t.workspace.id !== undefined && t.workspace.id !== aws) continue;
                    } catch (e) {}
                    var o = t.lastIpcObject;
                    if (!o || !o.at || !o.size || o.hidden) continue;
                    var wx = o.at[0], wy = o.at[1], ww = o.size[0], wh = o.size[1];
                    if (wx < rx + cw && wx + ww > rx && wy < ry + ch && wy + wh > ry) return true;
                }
                return false;
            }
            readonly property bool autoHiding: dock.mode === "autohide" || (dock.mode === "intelligent" && win.covered)
            readonly property bool out: !win.autoHiding || win.revealed || win.hovered || (dock.menuOpen && dock.menuScreen === win.screen)

            Timer { id: hideTimer; interval: 500; onTriggered: if (!win.hovered && !dock.menuOpen) win.revealed = false }
            onAutoHidingChanged: if (win.autoHiding && !win.hovered && !dock.menuOpen) hideTimer.restart()

            exclusionMode: win.autoHiding ? ExclusionMode.Ignore : ExclusionMode.Normal
            exclusiveZone: win.autoHiding ? 0 : Math.round((win.thickness + dock.gap) * win.ui)

            mask: (win.autoHiding && !win.out) ? revealRegion : cardRegion
            Region { id: revealRegion; item: revealStrip }
            Region { id: cardRegion; item: inputRect }

            Item {
                id: inputRect
                readonly property real cw: (dock.vertical ? win.thickness : win.cardLen) * win.ui
                readonly property real ch: (dock.vertical ? win.cardLen : win.thickness) * win.ui
                readonly property real g:  dock.gap * win.ui
                width: inputRect.cw
                height: inputRect.ch
                x: dock.edge === "left"  ? inputRect.g
                 : dock.edge === "right" ? win.width - inputRect.g - inputRect.cw
                 : (win.width - inputRect.cw) / 2
                y: dock.edge === "top"    ? inputRect.g
                 : dock.edge === "bottom" ? win.height - inputRect.g - inputRect.ch
                 : (win.height - inputRect.ch) / 2
            }

            anchors.top:    dock.edge === "top"
            anchors.bottom: dock.edge === "bottom"
            anchors.left:   dock.edge === "left"
            anchors.right:  dock.edge === "right"
            implicitWidth:  Math.round((dock.vertical ? (dock.gap + win.thickness + dock.tipRoom)
                                                      : (win.cardLen + dock.tipRoom)) * win.ui)
            implicitHeight: Math.round((dock.vertical ? (win.cardLen + 80)
                                                      : (dock.gap + win.thickness + win.headroom + 8)) * win.ui)

            Item {
                id: revealStrip
                width:  dock.vertical ? 4 * win.ui : parent.width
                height: dock.vertical ? parent.height : 4 * win.ui
                anchors.top:    dock.edge === "top"    ? parent.top    : undefined
                anchors.bottom: dock.edge === "bottom" ? parent.bottom : undefined
                anchors.left:   dock.edge === "left"   ? parent.left   : undefined
                anchors.right:  dock.edge === "right"  ? parent.right  : undefined
                anchors.horizontalCenter: dock.vertical ? undefined : parent.horizontalCenter
                anchors.verticalCenter:   dock.vertical ? parent.verticalCenter : undefined
                HoverHandler { onHoveredChanged: if (hovered) { hideTimer.stop(); win.revealed = true } }
            }

            Item {
                id: scaler
                transform: Scale { origin.x: 0; origin.y: 0; xScale: win.ui; yScale: win.ui }
                width: win.width / win.ui
                height: win.height / win.ui

                // ---- Tok v2 Sea-Glass Floating Dock Capsule ----
                Glass {
                    id: card
                    width:  dock.vertical ? win.thickness : win.cardLen
                    height: dock.vertical ? win.cardLen : win.thickness
                    radius: Math.min(win.thickness / 2, Tok.rDrop + 2)

                    anchors.horizontalCenter: dock.vertical ? undefined : parent.horizontalCenter
                    anchors.verticalCenter:   dock.vertical ? parent.verticalCenter : undefined
                    anchors.top:    dock.edge === "top"    ? parent.top    : undefined
                    anchors.bottom: dock.edge === "bottom" ? parent.bottom : undefined
                    anchors.left:   dock.edge === "left"   ? parent.left   : undefined
                    anchors.right:  dock.edge === "right"  ? parent.right  : undefined
                    anchors.topMargin:    dock.edge === "top"    ? dock.gap : 0
                    anchors.bottomMargin: dock.edge === "bottom" ? dock.gap : 0
                    anchors.leftMargin:   dock.edge === "left"   ? dock.gap : 0
                    anchors.rightMargin:  dock.edge === "right"  ? dock.gap : 0

                    transform: Translate {
                        x: win.out ? 0 : (dock.edge === "right" ? (win.thickness + dock.gap + 6)
                                        : dock.edge === "left"  ? -(win.thickness + dock.gap + 6) : 0)
                        y: win.out ? 0 : (dock.edge === "bottom" ? (win.thickness + dock.gap + 6)
                                        : dock.edge === "top"    ? -(win.thickness + dock.gap + 6) : 0)
                        Behavior on x { NumberAnimation { duration: Tok.reducedMotion ? 0 : 190; easing.type: Easing.OutCubic } }
                        Behavior on y { NumberAnimation { duration: Tok.reducedMotion ? 0 : 190; easing.type: Easing.OutCubic } }
                    }

                    HoverHandler {
                        onHoveredChanged: {
                            win.hovered = hovered;
                            if (hovered) { hideTimer.stop(); win.revealed = true; }
                            else {
                                dock.hoverKey = "";
                                dock.hoverIndex = -1;
                                if (win.autoHiding && !dock.menuOpen) hideTimer.restart();
                            }
                        }
                    }

                    Grid {
                        id: strip
                        anchors.centerIn: parent
                        rows: dock.vertical ? Math.max(1, win.totalSlots) : 1
                        columns: dock.vertical ? 1 : Math.max(1, win.totalSlots)
                        spacing: 0

                        // ---- Optional App Launcher End-Cap ----
                        Item {
                            id: launcherCell
                            visible: dock.showLauncher
                            width:  visible ? (dock.vertical ? win.thickness : win.slot) : 0
                            height: visible ? (dock.vertical ? win.slot : win.thickness) : 0

                            Rectangle {
                                anchors.centerIn: parent
                                width: win.effIcon; height: win.effIcon
                                radius: Math.round(win.effIcon * 0.30)
                                color: launchMa.pressed ? Tok.accent : (launchMa.containsMouse ? Tok.primaryContainer : Tok.wellFill)
                                scale: launchMa.pressed ? 0.90 : (launchMa.containsMouse && dock.zoomEnabled && !Tok.reducedMotion ? 1.12 : 1.0)
                                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                Behavior on scale { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }
                                Text {
                                    anchors.centerIn: parent
                                    text: "apps"
                                    font.family: "Material Symbols Rounded"
                                    font.variableAxes: ({ "FILL": 0, "wght": 500 })
                                    font.pixelSize: Math.round(win.effIcon * 0.56)
                                    color: launchMa.pressed ? Tok.accentInk : (launchMa.containsMouse ? Tok.containerInk : Tok.accent)
                                }
                            }
                            // Subtle trailing divider between Launcher and apps
                            Rectangle {
                                visible: dock.items.length > 0
                                color: Tok.hairline
                                width:  dock.vertical ? win.thickness * 0.48 : 1
                                height: dock.vertical ? 1 : win.thickness * 0.48
                                anchors.right:  dock.vertical ? undefined : parent.right
                                anchors.bottom: dock.vertical ? parent.bottom : undefined
                                anchors.verticalCenter:   dock.vertical ? undefined : parent.verticalCenter
                                anchors.horizontalCenter: dock.vertical ? parent.horizontalCenter : undefined
                            }
                            MouseArea {
                                id: launchMa
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onEntered: { dock.hoverKey = "__launcher__"; dock.hoverIndex = -1; }
                                onExited: if (dock.hoverKey === "__launcher__") { dock.hoverKey = ""; dock.hoverIndex = -1; }
                                onClicked: { dock.closeContextMenu(); dock.openLauncher(); }
                            }
                        }

                        // ---- Pinned & Running App Slots ----
                        Repeater {
                            model: dock.items
                            delegate: Item {
                                id: cellRoot
                                required property var modelData
                                required property int index
                                readonly property int visualIndex: index + (dock.showLauncher ? 1 : 0)
                                width:  dock.vertical ? win.thickness : win.slot
                                height: dock.vertical ? win.slot : win.thickness

                                readonly property bool isHover: dock.hoverKey === cellRoot.modelData.key
                                readonly property bool front: {
                                    var ws = cellRoot.modelData.wins || [];
                                    for (var i = 0; i < ws.length; i++) if (ws[i] && ws[i].activated) return true;
                                    return false;
                                }

                                // Pinned / unpinned divider
                                Rectangle {
                                    visible: cellRoot.index > 0 && !cellRoot.modelData.pinned
                                             && !!dock.items[cellRoot.index - 1] && dock.items[cellRoot.index - 1].pinned
                                    color: Tok.hairline
                                    width:  dock.vertical ? win.thickness * 0.52 : 1
                                    height: dock.vertical ? 1 : win.thickness * 0.52
                                    x: dock.vertical ? (parent.width - width) / 2 : 0
                                    y: dock.vertical ? 0 : (parent.height - height) / 2
                                }

                                // Active / hovered tonal highlight pod (Material You × sea-shell)
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: win.effIcon + 8; height: win.effIcon + 8
                                    radius: Math.round((win.effIcon + 8) * 0.30)
                                    color: cellRoot.front ? Tok.primaryContainer : (cellRoot.isHover ? Tok.wellFill : "transparent")
                                    opacity: cellRoot.front ? 0.85 : (cellRoot.isHover ? 1.0 : 0.0)
                                    Behavior on opacity { NumberAnimation { duration: Tok.mFast } }
                                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                }

                                // Smooth slot-index magnification falloff (disabled when reducedMotion)
                                property real mag: {
                                    if (!dock.zoomEnabled || Tok.reducedMotion || dock.hoverIndex < 0) return 1;
                                    var d = Math.abs(cellRoot.index - dock.hoverIndex);
                                    return d === 0 ? 1.38 : d === 1 ? 1.16 : d === 2 ? 1.05 : 1;
                                }
                                Behavior on mag { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                // Attention pulse ring
                                readonly property bool asking: dock.attnKey !== "" && dock.attnKey === ("" + cellRoot.modelData.key)
                                Rectangle {
                                    id: attnRing
                                    anchors.centerIn: parent
                                    width: win.effIcon + 10; height: win.effIcon + 10
                                    radius: Math.round((win.effIcon + 10) * 0.30)
                                    color: "transparent"
                                    border.width: 2; border.color: Tok.accent
                                    opacity: 0; visible: opacity > 0
                                    SequentialAnimation {
                                        id: attnAnim
                                        running: false; loops: 3
                                        NumberAnimation { target: attnRing; property: "opacity"; from: 0; to: 0.9; duration: 180; easing.type: Easing.OutCubic }
                                        NumberAnimation { target: attnRing; property: "opacity"; from: 0.9; to: 0; duration: 320; easing.type: Easing.InCubic }
                                    }
                                }
                                Connections {
                                    target: dock
                                    function onAttnNonceChanged() { if (cellRoot.asking) attnAnim.restart(); }
                                }

                                Item {
                                    id: iconWrap
                                    width: win.effIcon; height: win.effIcon
                                    anchors.centerIn: parent
                                    scale: cellRoot.mag * (cellMa.pressed ? 0.88 : 1)
                                    Behavior on scale { NumberAnimation { duration: Tok.mMicro; easing.type: Easing.OutCubic } }
                                    property real hop: 0
                                    SequentialAnimation {
                                        id: launchHop
                                        loops: 3
                                        NumberAnimation { target: iconWrap; property: "hop"; from: 0; to: win.effIcon * 0.36; duration: 220; easing.type: Easing.OutQuad }
                                        NumberAnimation { target: iconWrap; property: "hop"; to: 0; duration: 220; easing.type: Easing.InQuad }
                                    }
                                    transform: Translate {
                                        x: dock.edge === "left"  ?  win.effIcon * (cellRoot.mag - 1) * 0.5 + iconWrap.hop
                                         : dock.edge === "right" ? -win.effIcon * (cellRoot.mag - 1) * 0.5 - iconWrap.hop : 0
                                        y: dock.edge === "top"    ?  win.effIcon * (cellRoot.mag - 1) * 0.5 + iconWrap.hop
                                         : dock.edge === "bottom" ? -win.effIcon * (cellRoot.mag - 1) * 0.5 - iconWrap.hop : 0
                                        Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                        Behavior on y { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                    }

                                    readonly property string ip: cellRoot.modelData.entry
                                        ? Quickshell.iconPath(cellRoot.modelData.entry.icon, true) : ""

                                    IconImage {
                                        anchors.fill: parent
                                        visible: iconWrap.ip !== ""
                                        source: iconWrap.ip
                                    }
                                    Rectangle {
                                        anchors.fill: parent
                                        visible: iconWrap.ip === ""
                                        radius: Math.round(win.effIcon * 0.26)
                                        color: Tok.accent
                                        Text {
                                            anchors.centerIn: parent
                                            text: ("" + cellRoot.modelData.cls).substring(0, 1).toUpperCase()
                                            color: Tok.accentInk; font.family: Tok.sans
                                            font.pixelSize: Math.round(win.effIcon * 0.44); font.weight: Font.Bold
                                        }
                                    }
                                }

                                // ---- Running indicator: elongated accent pill for active app, compact dots for background ----
                                Item {
                                    visible: cellRoot.modelData.count > 0
                                    width:  dock.vertical ? 4 : (cellRoot.front ? 14 : runDots.implicitWidth)
                                    height: dock.vertical ? (cellRoot.front ? 14 : runDots.implicitHeight) : 4
                                    anchors.horizontalCenter: dock.vertical ? undefined : parent.horizontalCenter
                                    anchors.verticalCenter:   dock.vertical ? parent.verticalCenter : undefined
                                    anchors.top:    dock.edge === "top"    ? parent.top    : undefined
                                    anchors.bottom: dock.edge === "bottom" ? parent.bottom : undefined
                                    anchors.left:   dock.edge === "left"   ? parent.left   : undefined
                                    anchors.right:  dock.edge === "right"  ? parent.right  : undefined
                                    anchors.margins: 3

                                    // Active app: single elongated accent capsule
                                    Rectangle {
                                        visible: cellRoot.front
                                        anchors.fill: parent
                                        radius: 2
                                        color: Tok.accent
                                    }
                                    // Background running apps: up to 3 compact dots
                                    Grid {
                                        id: runDots
                                        visible: !cellRoot.front
                                        anchors.centerIn: parent
                                        rows: dock.vertical ? Math.min(3, cellRoot.modelData.count) : 1
                                        columns: dock.vertical ? 1 : Math.min(3, cellRoot.modelData.count)
                                        spacing: 3
                                        Repeater {
                                            model: Math.min(3, cellRoot.modelData.count)
                                            delegate: Rectangle {
                                                width: 4; height: 4; radius: 2
                                                color: Tok.alpha(Tok.ink, 0.48)
                                            }
                                        }
                                    }
                                }

                                // ---- Click, Right-Click Context Menu, Middle-Click New Window, Drag-to-Reorder Pinned ----
                                MouseArea {
                                    id: cellMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                    property real pressAxis: 0
                                    property bool dragged: false

                                    onEntered: { dock.hoverKey = cellRoot.modelData.key; dock.hoverIndex = cellRoot.index; }
                                    onExited: if (dock.hoverKey === cellRoot.modelData.key) { dock.hoverKey = ""; dock.hoverIndex = -1; }
                                    onPressed: (m) => {
                                        dragged = false;
                                        if (m.button === Qt.LeftButton && cellRoot.modelData.pinned) {
                                            pressAxis = dock.vertical ? m.y : m.x;
                                        }
                                    }
                                    onPositionChanged: (m) => {
                                        if (!(m.buttons & Qt.LeftButton) || !cellRoot.modelData.pinned) return;
                                        var delta = (dock.vertical ? m.y : m.x) - pressAxis;
                                        if (Math.abs(delta) >= win.slot * 0.55) {
                                            dragged = true;
                                            dock.movePin(cellRoot.modelData.key, delta > 0 ? 1 : -1);
                                            pressAxis = dock.vertical ? m.y : m.x;
                                        }
                                    }
                                    onClicked: (m) => {
                                        if (dragged) { dragged = false; return; }
                                        if (m.button === Qt.LeftButton) {
                                            dock.closeContextMenu();
                                            if (cellRoot.modelData.count === 0 && cellRoot.modelData.entry && !Tok.reducedMotion) launchHop.restart();
                                            dock.activate(cellRoot.modelData);
                                        } else if (m.button === Qt.MiddleButton) {
                                            dock.closeContextMenu();
                                            dock.launchNew(cellRoot.modelData);
                                        } else if (m.button === Qt.RightButton) {
                                            // Anchor menu cleanly to the center of this slot in monitor-local native coords
                                            var scr = win.screen;
                                            var swN = scr ? (scr.width / win.ui) : 1920;
                                            var shN = scr ? (scr.height / win.ui) : 1080;
                                            var ax = dock.vertical
                                                ? (dock.edge === "left" ? (dock.gap + win.thickness + 8) : (swN - dock.gap - win.thickness - 8))
                                                : ((swN - win.cardLen) / 2 + dock.pad + (cellRoot.visualIndex + 0.5) * win.slot);
                                            var ay = dock.vertical
                                                ? ((shN - win.cardLen) / 2 + dock.pad + (cellRoot.visualIndex + 0.5) * win.slot)
                                                : (dock.edge === "top" ? (dock.gap + win.thickness + 8) : (shN - dock.gap - win.thickness - 8));
                                            dock.openContextMenu(win.screen, cellRoot.modelData, ax, ay);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- Crisp 1-Line Tok v2 Hover Tooltip ----
                Rectangle {
                    id: tip
                    visible: dock.showLabels && dock.hoverKey !== "" && win.hovered && win.out && !dock.menuOpen
                    readonly property bool isLauncher: dock.hoverKey === "__launcher__"
                    readonly property var it: {
                        if (isLauncher) return null;
                        for (var i = 0; i < dock.items.length; i++)
                            if (dock.items[i].key === dock.hoverKey) return dock.items[i];
                        return null;
                    }
                    readonly property int anchorSlotIdx: isLauncher ? 0 : (dock.hoverIndex + (dock.showLauncher ? 1 : 0))
                    width: tipRow.implicitWidth + 22
                    height: 30
                    radius: 15
                    color: Tok.light ? Tok.ink : Tok.surfHigh
                    border.width: Tok.light ? 0 : 1
                    border.color: Tok.hairline

                    x: dock.vertical
                       ? (dock.edge === "left" ? card.x + card.width + 8 : card.x - width - 8)
                       : Math.max(4, Math.min(scaler.width - width - 4,
                            card.x + strip.x + (tip.anchorSlotIdx + 0.5) * win.slot - width / 2))
                    y: dock.vertical
                       ? Math.max(4, Math.min(scaler.height - height - 4,
                            card.y + strip.y + (tip.anchorSlotIdx + 0.5) * win.slot - height / 2))
                       : (dock.edge === "top" ? card.y + card.height + 8 : card.y - height - 8)

                    Row {
                        id: tipRow
                        anchors.centerIn: parent
                        spacing: 6
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: tip.isLauncher ? "Applications" : (tip.it ? dock.labelFor(tip.it) : "")
                            color: Tok.light ? Tok.bg : Tok.ink
                            font.family: Tok.sans; font.pixelSize: 12; font.weight: Font.DemiBold
                        }
                        Text {
                            visible: !tip.isLauncher && !!tip.it && tip.it.count > 1
                            anchors.verticalCenter: parent.verticalCenter
                            text: "· " + (tip.it ? tip.it.count : 0)
                            color: Tok.light ? Tok.alpha(Tok.bg, 0.72) : Tok.ink3
                            font.family: Tok.mono; font.pixelSize: 11; font.weight: Font.DemiBold
                            font.features: ({ "tnum": 1 })
                        }
                    }
                }
            }
        }
    }

    // ============ Right-Click Tok v2 Context Menu (Overlay PanelWindow) ============
    PanelWindow {
        id: menuWin
        screen: dock.menuScreen
        visible: dock.menuOpen && dock.menuItem !== null
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:drop"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; left: true; right: true; bottom: true }

        readonly property real ui: dock.uiFor(menuWin.screen)
        readonly property real swN: (menuWin.screen ? menuWin.screen.width : 1920) / menuWin.ui
        readonly property real shN: (menuWin.screen ? menuWin.screen.height : 1080) / menuWin.ui
        readonly property int cardW: 236
        readonly property int cardH: menuCol.implicitHeight + 24

        // Click anywhere outside closes the menu cleanly
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: dock.closeContextMenu()
        }

        Item {
            transform: Scale { origin.x: 0; origin.y: 0; xScale: menuWin.ui; yScale: menuWin.ui }
            width: menuWin.swN
            height: menuWin.shN

            Glass {
                id: menuCard
                width: menuWin.cardW
                height: menuWin.cardH
                radius: Tok.rDrop
                x: {
                    if (dock.edge === "left")  return Math.min(menuWin.swN - width - 10, dock.menuAnchorX);
                    if (dock.edge === "right") return Math.max(10, dock.menuAnchorX - width);
                    return Math.max(10, Math.min(menuWin.swN - width - 10, dock.menuAnchorX - width / 2));
                }
                y: {
                    if (dock.edge === "top")    return Math.min(menuWin.shN - height - 10, dock.menuAnchorY);
                    if (dock.edge === "bottom") return Math.max(10, dock.menuAnchorY - height);
                    return Math.max(10, Math.min(menuWin.shN - height - 10, dock.menuAnchorY - height / 2));
                }

                // Swallow clicks inside the card so the backdrop MouseArea doesn't fire underneath
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

                Column {
                    id: menuCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: 8

                    // Header: app name + count pill
                    Item {
                        width: parent.width; height: 24
                        Text {
                            anchors { left: parent.left; right: cntPill.visible ? cntPill.left : parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            text: dock.labelFor(dock.menuItem)
                            color: Tok.ink; font.family: Tok.sans; font.pixelSize: 13; font.weight: Font.Bold
                            elide: Text.ElideRight
                        }
                        Rectangle {
                            id: cntPill
                            visible: !!(dock.menuItem && dock.menuItem.count > 0)
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: cntT.implicitWidth + 14; height: 20; radius: 10
                            color: Tok.primaryContainer
                            Text {
                                id: cntT; anchors.centerIn: parent
                                text: dock.menuItem ? (dock.menuItem.count + (dock.menuItem.count === 1 ? " window" : " windows")) : ""
                                color: Tok.containerInk; font.family: Tok.sans; font.pixelSize: 10; font.weight: Font.DemiBold
                            }
                        }
                    }

                    // Open windows list (when running)
                    Rectangle {
                        visible: !!(dock.menuItem && dock.menuItem.wins && dock.menuItem.wins.length > 0)
                        width: parent.width
                        height: winListCol.implicitHeight + 10
                        radius: Tok.rPod
                        color: Tok.wellFill
                        Item {
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 5 }
                            height: winListCol.implicitHeight
                            GlideHighlight { id: dockWinGlide; fill: Tok.podFill; rad: Tok.rRow }
                            Column {
                                id: winListCol
                                width: parent.width
                                spacing: 2
                                Repeater {
                                    model: (dock.menuItem && dock.menuItem.wins) ? dock.menuItem.wins.slice(0, 6) : []
                                    delegate: DropRow {
                                        required property var modelData
                                        width: winListCol.width
                                        glide: dockWinGlide
                                        icon: "web_asset"
                                        label: (modelData && modelData.wayland && modelData.wayland.title) ? modelData.wayland.title : dock.labelFor(dock.menuItem)
                                        current: !!(modelData && modelData.activated)
                                        hoverIcon: "close"
                                        hoverTone: "crit"
                                        onClicked: { dock.focusWin(modelData); dock.closeContextMenu(); }
                                        onHoverAction: { dock.closeWin(modelData); dock.closeContextMenu(); }
                                    }
                                }
                            }
                        }
                    }

                    // App actions pod: New Window · Pin / Unpin · Close All
                    Rectangle {
                        width: parent.width
                        height: appActCol.implicitHeight + 10
                        radius: Tok.rPod
                        color: Tok.wellFill
                        Item {
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 5 }
                            height: appActCol.implicitHeight
                            GlideHighlight { id: dockActGlide; fill: Tok.podFill; rad: Tok.rRow }
                            Column {
                                id: appActCol
                                width: parent.width
                                spacing: 2
                                DropRow {
                                    visible: !!(dock.menuItem && dock.menuItem.entry)
                                    glide: dockActGlide
                                    icon: "open_in_new"
                                    label: (dock.menuItem && dock.menuItem.count > 0) ? "New window" : "Open"
                                    onClicked: { dock.launchNew(dock.menuItem); dock.closeContextMenu(); }
                                }
                                DropRow {
                                    glide: dockActGlide
                                    icon: (dock.menuItem && dock.menuItem.pinned) ? "keep_off" : "keep"
                                    label: (dock.menuItem && dock.menuItem.pinned) ? "Remove from Dock" : "Keep in Dock"
                                    onClicked: { if (dock.menuItem) dock.togglePin(dock.menuItem.key); dock.closeContextMenu(); }
                                }
                                DropRow {
                                    visible: !!(dock.menuItem && dock.menuItem.count > 0)
                                    glide: dockActGlide
                                    icon: "volume_off"
                                    label: "Mute / unmute app audio"
                                    onClicked: {
                                        if (dock.menuItem) {
                                            var k = dock.menuItem.key || "";
                                            Quickshell.execDetached(["python3", "-c",
                                                "import subprocess,sys,re; k=sys.argv[1].lower(); " +
                                                "out=subprocess.check_output(['wpctl','status'],text=True); " +
                                                "in_s=False\n" +
                                                "for ln in out.splitlines():\n" +
                                                "  if 'Streams:' in ln: in_s=True; continue\n" +
                                                "  if in_s and k in ln.lower():\n" +
                                                "    m=re.search(r'(\\d+)\\.', ln)\n" +
                                                "    if m: subprocess.run(['wpctl','set-mute',m.group(1),'toggle'])\n",
                                                k]);
                                        }
                                        dock.closeContextMenu();
                                    }
                                }
                                DropRow {
                                    glide: dockActGlide
                                    icon: "folder_special"
                                    label: "Open Downloads stack"
                                    onClicked: {
                                        Quickshell.execDetached(["sh", Qt.resolvedUrl("sea-files-launch.sh").toString().replace("file://", ""), "--new-window", (Quickshell.env("HOME") || "") + "/Downloads"]);
                                        dock.closeContextMenu();
                                    }
                                }
                                DropRow {
                                    visible: !!(dock.menuItem && dock.menuItem.count > 0)
                                    glide: dockActGlide
                                    icon: "close"
                                    label: (dock.menuItem && dock.menuItem.count > 1) ? ("Close all (" + dock.menuItem.count + ")") : "Close"
                                    tone: "crit"
                                    onClicked: { dock.closeAll(dock.menuItem); dock.closeContextMenu(); }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // shared hover state
    property string hoverKey: ""
    property int hoverIndex: -1
}
