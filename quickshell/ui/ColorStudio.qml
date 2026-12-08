// sea-shell — Color Studio & Interactive Color Wheel (Super+Alt+C).
// Interactive HSV Color Wheel + Brightness slider, editable HEX input,
// 1-click HEX/RGB/HSL/OKLCH copy, 5-step tint/shade ramp, Color Harmonies
// (Complementary, Analogous, Triadic, Split, Tetradic), WCAG contrast checker,
// persistent eyedropper history (Super+Shift+C / sea-colorpick.sh), curated
// starter palette, and direct "Set accent".
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

Scope {
    id: root
    property bool shown: false
    property var uiFor: function (scr) { return 1 }
    signal closed()

    property var openOn: null
    property var history: []
    property string activeHex: "#63C7DD"
    property string compareHex: "#0D1117"
    property string copiedBadge: ""

    // HSV state synced with activeHex so dragging Brightness to 0% or Sat to 0%
    // never loses the current Hue angle on the wheel.
    property real hsvH: 191
    property real hsvS: 0.552
    property real hsvV: 0.867
    property string harmonyMode: "analog"
    property string trayTab: "curated"
    property bool _userPickedTab: false

    readonly property var curatedPalette: [
        "#63C7DD", "#3B82F6", "#6366F1", "#8B5CF6",
        "#EC4899", "#F43F5E", "#F97316", "#F59E0B",
        "#10B981", "#14B8A6", "#88C0D0", "#B48EAD",
        "#A3BE8C", "#EBCB8B", "#BF616A", "#94A3B8"
    ]

    SurfaceMotion {
        id: motion
        opened: root.shown
        reduced: Tok.reducedMotion
        enterDuration: 180
        exitDuration: 110
    }

    function open() {
        var fm = Hyprland.focusedMonitor, scrs = Quickshell.screens;
        root.openOn = scrs.length ? scrs[0] : null;
        if (fm) for (var i = 0; i < scrs.length; i++) if (scrs[i].name === fm.name) root.openOn = scrs[i];
        root.shown = true;
        histFile.reload();
    }
    function close() { if (!root.shown) return; root.shown = false; root.closed(); }
    function toggle() { if (root.shown) root.close(); else root.open(); }

    FileView {
        id: histFile
        path: Quickshell.env("HOME") + "/.config/sea-shell/color-history.json"
        watchChanges: true
        printErrors: false
        function apply() {
            try {
                var arr = JSON.parse(text().trim() || "[]");
                if (Array.isArray(arr)) {
                    root.history = arr;
                    if (arr.length > 0 && arr[0].hex) {
                        root.setFromHex(arr[0].hex);
                        if (!root._userPickedTab) root.trayTab = "recent";
                    } else if (!root._userPickedTab) {
                        root.trayTab = "curated";
                    }
                }
            } catch (e) {}
        }
        onLoaded: apply()
        onFileChanged: reload()
    }

    // ---- Color math ----
    function hexToRgb(h) {
        var s = ("" + (h || "#63c7dd")).replace("#", "").trim();
        if (s.length === 3) s = s[0]+s[0]+s[1]+s[1]+s[2]+s[2];
        var n = parseInt(s.slice(0, 6), 16);
        if (isNaN(n)) return { r: 99, g: 199, b: 221 };
        return { r: (n >> 16) & 255, g: (n >> 8) & 255, b: n & 255 };
    }
    function rgbToHex(r, g, b) {
        function p(v) { var s = Math.max(0, Math.min(255, Math.round(v))).toString(16); return s.length < 2 ? "0" + s : s; }
        return ("#" + p(r) + p(g) + p(b)).toUpperCase();
    }
    function rgbToHsv(r, g, b) {
        r /= 255; g /= 255; b /= 255;
        var mx = Math.max(r, g, b), mn = Math.min(r, g, b), d = mx - mn;
        var h = 0, s = mx === 0 ? 0 : d / mx, v = mx;
        if (d !== 0) {
            if (mx === r) h = ((g - b) / d + (g < b ? 6 : 0)) * 60;
            else if (mx === g) h = ((b - r) / d + 2) * 60;
            else h = ((r - g) / d + 4) * 60;
        }
        return { h: (h + 360) % 360, s: s, v: v };
    }
    function hsvToRgb(h, s, v) {
        h = ((h % 360) + 360) % 360;
        s = Math.max(0, Math.min(1, s));
        v = Math.max(0, Math.min(1, v));
        var c = v * s;
        var x = c * (1 - Math.abs(((h / 60) % 2) - 1));
        var m = v - c;
        var rp = 0, gp = 0, bp = 0;
        if (h < 60) { rp = c; gp = x; }
        else if (h < 120) { rp = x; gp = c; }
        else if (h < 180) { gp = c; bp = x; }
        else if (h < 240) { gp = x; bp = c; }
        else if (h < 300) { rp = x; bp = c; }
        else { rp = c; bp = x; }
        return {
            r: Math.round((rp + m) * 255),
            g: Math.round((gp + m) * 255),
            b: Math.round((bp + m) * 255)
        };
    }
    function hsvToHex(h, s, v) {
        var c = hsvToRgb(h, s, v);
        return rgbToHex(c.r, c.g, c.b);
    }
    function setFromHex(hex) {
        var clean = ("" + (hex || "")).trim().replace(/^#/, "");
        if (clean.length === 3) clean = clean[0]+clean[0]+clean[1]+clean[1]+clean[2]+clean[2];
        if (!/^[0-9a-fA-F]{6}$/.test(clean)) return false;
        var norm = "#" + clean.toUpperCase();
        var c = hexToRgb(norm);
        var hsv = rgbToHsv(c.r, c.g, c.b);
        if (hsv.s > 0.005) root.hsvH = hsv.h;
        root.hsvS = hsv.s;
        root.hsvV = hsv.v;
        root.activeHex = norm;
        return true;
    }
    function setFromHsv(h, s, v) {
        root.hsvH = ((h % 360) + 360) % 360;
        root.hsvS = Math.max(0, Math.min(1, s));
        root.hsvV = Math.max(0, Math.min(1, v));
        root.activeHex = hsvToHex(root.hsvH, root.hsvS, root.hsvV);
    }
    function randomizeColor() {
        var h = Math.random() * 360;
        var s = 0.45 + Math.random() * 0.45;
        var v = 0.55 + Math.random() * 0.40;
        setFromHsv(h, s, v);
    }
    function rgbToHsl(r, g, b) {
        r /= 255; g /= 255; b /= 255;
        var mx = Math.max(r, g, b), mn = Math.min(r, g, b), l = (mx + mn) / 2, h = 0, s = 0;
        if (mx !== mn) {
            var d = mx - mn;
            s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn);
            if (mx === r) h = ((g - b) / d + (g < b ? 6 : 0)) / 6;
            else if (mx === g) h = ((b - r) / d + 2) / 6;
            else h = ((r - g) / d + 4) / 6;
        }
        return "hsl(" + Math.round(h * 360) + ", " + Math.round(s * 100) + "%, " + Math.round(l * 100) + "%)";
    }
    function lin(c) { c /= 255; return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); }
    function rgbToOklch(r, g, b) {
        var lr = lin(r), lg = lin(g), lb = lin(b);
        var l = Math.cbrt(0.4122214708*lr + 0.5363325363*lg + 0.0514459929*lb);
        var m = Math.cbrt(0.2119034982*lr + 0.6806995451*lg + 0.1073969566*lb);
        var s = Math.cbrt(0.0883024619*lr + 0.2817188376*lg + 0.6299787005*lb);
        var L = 0.2104542553*l + 0.7936177850*m - 0.0040720468*s;
        var a = 1.9779984951*l - 2.4285922050*m + 0.4505937099*s;
        var bb = 0.0259040371*l + 0.7827717662*m - 0.8086757660*s;
        var C = Math.sqrt(a*a + bb*bb);
        var H = (Math.atan2(bb, a) * 180 / Math.PI + 360) % 360;
        return "oklch(" + (L * 100).toFixed(1) + "% " + C.toFixed(3) + " " + H.toFixed(0) + ")";
    }
    function relLum(h) {
        var c = hexToRgb(h);
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
    }
    function contrast(h1, h2) {
        var l1 = relLum(h1), l2 = relLum(h2);
        return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
    }
    function inkOn(hex) {
        return contrast(hex, "#000000") >= 4.5 ? "#11111B" : "#FFFFFF";
    }
    function rampFor(h) {
        var c = hexToRgb(h), out = [];
        var steps = [-0.45, -0.22, 0, 0.25, 0.50];
        for (var i = 0; i < steps.length; i++) {
            var t = steps[i];
            if (t < 0) out.push(rgbToHex(c.r * (1 + t), c.g * (1 + t), c.b * (1 + t)));
            else out.push(rgbToHex(c.r + (255 - c.r) * t, c.g + (255 - c.g) * t, c.b + (255 - c.b) * t));
        }
        return out;
    }
    function harmoniesFor(h, s, v, mode) {
        var effS = Math.max(0.18, s), effV = Math.max(0.25, v);
        var offsets = [0, 180];
        if (mode === "analog") offsets = [-30, 0, 30, 60];
        else if (mode === "triad") offsets = [0, 120, 240];
        else if (mode === "split") offsets = [0, 150, 210];
        else if (mode === "tetra") offsets = [0, 90, 180, 270];
        var out = [];
        for (var i = 0; i < offsets.length; i++) {
            var deg = (h + offsets[i] + 360) % 360;
            out.push({
                hex: offsets[i] === 0 ? root.activeHex : hsvToHex(deg, effS, effV),
                tag: offsets[i] === 0 ? "Base" : ((offsets[i] > 0 ? "+" : "") + offsets[i] + "°")
            });
        }
        return out;
    }

    function flashBadge(msg) {
        root.copiedBadge = msg;
        copiedClear.restart();
    }
    function copyText(txt) {
        Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | wl-copy", "sh", txt]);
        flashBadge("Copied " + txt);
    }
    Timer { id: copiedClear; interval: 1800; onTriggered: root.copiedBadge = "" }

    function saveToHistory(hex) {
        var hx = ("" + hex).toUpperCase();
        var next = [];
        for (var i = 0; i < root.history.length; i++) {
            var it = root.history[i];
            if (it && it.hex && it.hex.toUpperCase() !== hx) next.push(it);
        }
        next.unshift({ hex: hx, ts: Math.floor(Date.now() / 1000) });
        if (next.length > 48) next = next.slice(0, 48);
        root.history = next;
        root.trayTab = "recent";
        root._userPickedTab = true;
        Quickshell.execDetached(["python3", "-c",
            "import json,os,pathlib,sys,time; hx=sys.argv[1].upper(); " +
            "p=pathlib.Path.home()/'.config/sea-shell/color-history.json'; p.parent.mkdir(parents=True,exist_ok=True); " +
            "arr=json.loads(p.read_text()) if p.is_file() else []; arr=arr if isinstance(arr,list) else []; " +
            "arr=[x for x in arr if isinstance(x,dict) and str(x.get('hex','')).upper()!=hx]; " +
            "arr.insert(0,{'hex':hx,'ts':int(time.time())}); " +
            "t=p.with_suffix('.json.tmp'); t.write_text(json.dumps(arr[:48],indent=2)); os.replace(t,p)",
            hx]);
        flashBadge("Saved " + hx);
    }
    function clearHistory() {
        root.history = [];
        root.trayTab = "curated";
        Quickshell.execDetached(["python3", "-c",
            "import os,pathlib; p=pathlib.Path.home()/'.config/sea-shell/color-history.json'; " +
            "p.parent.mkdir(parents=True,exist_ok=True); t=p.with_suffix('.json.tmp'); t.write_text('[]'); os.replace(t,p)"]);
        flashBadge("Cleared history");
    }

    function applyAsAccent(hex) {
        Quickshell.execDetached(["python3", "-c",
            "import json,os,pathlib,sys; p=pathlib.Path.home()/'.config/sea-shell/appearance.json'; " +
            "p.parent.mkdir(parents=True,exist_ok=True); " +
            "d=json.loads(p.read_text()) if p.is_file() else {}; d['accent']=sys.argv[1]; " +
            "t=p.with_suffix('.json.tmp'); t.write_text(json.dumps(d,indent=2)); os.replace(t,p)",
            hex.toLowerCase()]);
        flashBadge("Applied " + hex + " as accent");
    }

    function pickFromScreen() {
        root.close();
        Quickshell.execDetached(["sh", "-c", "sleep 0.25 && sh \"$HOME/.config/quickshell/sea-shell/sea-colorpick.sh\" && qs -c sea-shell ipc call colors open"]);
    }

    Variants {
        model: (motion.presenting && root.openOn) ? [root.openOn] : []
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            readonly property real ui: root.uiFor(win.screen)
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            WlrLayershell.namespace: "sea-shell:colors"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore

            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, Tok.light ? 0.30 : 0.48)
                opacity: motion.progress
                MouseArea { anchors.fill: parent; onClicked: root.close() }
            }

            Glass {
                id: card
                sheet: true
                anchors.centerIn: parent
                anchors.verticalCenterOffset: (1 - motion.progress) * 10
                width: Math.min(760, (win.width / win.ui) - 48)
                height: Math.min(cardCol.implicitHeight + 36, (win.height / win.ui) - 56)
                radius: Tok.rDrop
                scale: win.ui * (0.975 + 0.025 * motion.progress)
                opacity: motion.progress
                layer.enabled: opacity > 0 && opacity < 1

                FocusScope {
                    id: keyScope
                    anchors.fill: parent
                    focus: root.shown
                    Keys.onEscapePressed: root.close()
                }
                Component.onCompleted: keyScope.forceActiveFocus()
                MouseArea { anchors.fill: parent }

                readonly property var rgb: root.hexToRgb(root.activeHex)
                readonly property string rgbStr: "rgb(" + rgb.r + ", " + rgb.g + ", " + rgb.b + ")"
                readonly property string hslStr: root.rgbToHsl(rgb.r, rgb.g, rgb.b)
                readonly property string oklchStr: root.rgbToOklch(rgb.r, rgb.g, rgb.b)
                readonly property real onWhite: root.contrast(root.activeHex, "#FFFFFF")
                readonly property real onBlack: root.contrast(root.activeHex, "#000000")
                readonly property real onCmp:   root.contrast(root.activeHex, root.compareHex)
                readonly property var harmonies: root.harmoniesFor(root.hsvH, root.hsvS, root.hsvV, root.harmonyMode)

                ColumnLayout {
                    id: cardCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
                    spacing: 14

                    // ---- Masthead ----
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Rectangle {
                            implicitWidth: 32; implicitHeight: 32; radius: 16
                            color: Tok.primaryContainer
                            Sym { anchors.centerIn: parent; text: "palette"; sz: 17; color: Tok.containerInk }
                        }
                        Column {
                            spacing: 0
                            Text { text: "Color Studio"; color: Tok.ink; font.pixelSize: 15; font.family: Tok.sans; font.weight: Font.DemiBold }
                            Text {
                                text: root.copiedBadge !== "" ? root.copiedBadge : "Wheel · Harmonies · WCAG Contrast"
                                color: root.copiedBadge !== "" ? Tok.ok : Tok.ink3
                                font.pixelSize: 11; font.family: root.copiedBadge !== "" ? Tok.mono : Tok.sans
                            }
                        }
                        Item { Layout.fillWidth: true }

                        // Save current swatch
                        Rectangle {
                            implicitHeight: 30; implicitWidth: svRow.implicitWidth + 20; radius: 15
                            color: svMa.containsMouse ? Tok.podFill : Tok.wellFill
                            Behavior on color { ColorAnimation { duration: Tok.mFast } }
                            Row {
                                id: svRow; anchors.centerIn: parent; spacing: 5
                                Sym { anchors.verticalCenter: parent.verticalCenter; text: "bookmark_add"; sz: 15; color: Tok.ink2 }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "Save swatch"; color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium }
                            }
                            MouseArea { id: svMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.saveToHistory(root.activeHex) }
                        }

                        // Eyedropper CTA
                        Rectangle {
                            implicitHeight: 30; implicitWidth: pkRow.implicitWidth + 20; radius: 15
                            color: pkMa.containsMouse ? Qt.lighter(Tok.accent, 1.08) : Tok.accent
                            Row {
                                id: pkRow; anchors.centerIn: parent; spacing: 5
                                Sym { anchors.verticalCenter: parent.verticalCenter; text: "colorize"; sz: 15; color: Tok.accentInk }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "Pick screen"; color: Tok.accentInk; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold }
                            }
                            MouseArea { id: pkMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.pickFromScreen() }
                        }
                    }

                    // ---- Split Studio Body ----
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14

                        // ==== LEFT: Interactive HSV Color Wheel + Value Slider + Editable HEX ====
                        Rectangle {
                            Layout.preferredWidth: 248
                            Layout.fillHeight: true
                            implicitHeight: wheelCol.implicitHeight + 24
                            radius: Tok.rPod
                            color: Tok.wellFill

                            ColumnLayout {
                                id: wheelCol
                                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                                spacing: 11

                                // Interactive HSV Color Wheel (vector-rendered once + GPU V-dimming)
                                Item {
                                    id: wheelBox
                                    Layout.alignment: Qt.AlignHCenter
                                    implicitWidth: 198
                                    implicitHeight: 198

                                    Canvas {
                                        id: wheelCanvas
                                        anchors.fill: parent
                                        antialiasing: true
                                        onPaint: {
                                            var ctx = getContext("2d");
                                            var w = width, h = height;
                                            var cx = w / 2, cy = h / 2, r = Math.min(w, h) / 2 - 2;
                                            ctx.clearRect(0, 0, w, h);
                                            ctx.save();
                                            ctx.beginPath();
                                            ctx.arc(cx, cy, r, 0, Math.PI * 2);
                                            ctx.clip();

                                            // 360 full-brightness hue wedges (overlapping 1.6° to prevent seams)
                                            for (var deg = 0; deg < 360; deg++) {
                                                var a0 = (deg - 0.4) * Math.PI / 180;
                                                var a1 = (deg + 1.2) * Math.PI / 180;
                                                ctx.beginPath();
                                                ctx.moveTo(cx, cy);
                                                ctx.arc(cx, cy, r + 1, a0, a1);
                                                ctx.closePath();
                                                ctx.fillStyle = "hsl(" + deg + ", 100%, 50%)";
                                                ctx.fill();
                                            }

                                            // Radial white center overlay: (1-S)*white + S*hue == exact HSV(H,S,1)
                                            var rg = ctx.createRadialGradient(cx, cy, 0, cx, cy, r);
                                            rg.addColorStop(0, "rgba(255,255,255,1)");
                                            rg.addColorStop(1, "rgba(255,255,255,0)");
                                            ctx.fillStyle = rg;
                                            ctx.fillRect(0, 0, w, h);
                                            ctx.restore();
                                        }
                                    }

                                    // Exact HSV Value dimming layer (zero CPU cost at 120 FPS!)
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: parent.width - 4
                                        height: parent.height - 4
                                        radius: width / 2
                                        color: "#000000"
                                        opacity: Math.max(0, Math.min(1, 1.0 - root.hsvV))
                                    }

                                    // Crisp outer wheel ring
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: parent.width - 4
                                        height: parent.height - 4
                                        radius: width / 2
                                        color: "transparent"
                                        border.width: 1
                                        border.color: Tok.ruleHard
                                    }

                                    // Draggable reticle
                                    readonly property real wheelR: (wheelBox.width / 2) - 2
                                    readonly property real rad: root.hsvH * Math.PI / 180
                                    readonly property real retX: (wheelBox.width / 2) + Math.cos(rad) * root.hsvS * wheelR
                                    readonly property real retY: (wheelBox.height / 2) + Math.sin(rad) * root.hsvS * wheelR

                                    Rectangle {
                                        x: wheelBox.retX - width / 2
                                        y: wheelBox.retY - height / 2
                                        width: 18; height: 18; radius: 9
                                        color: root.activeHex
                                        border.width: 2.5
                                        border.color: "#FFFFFF"
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: -1; radius: width / 2
                                            color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.45)
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.CrossCursor
                                        function pickAt(mx, my) {
                                            var cx = wheelBox.width / 2, cy = wheelBox.height / 2;
                                            var dx = mx - cx, dy = my - cy;
                                            var dist = Math.sqrt(dx * dx + dy * dy);
                                            var s = Math.min(1.0, dist / Math.max(1, wheelBox.wheelR));
                                            var h = (Math.atan2(dy, dx) * 180 / Math.PI + 360) % 360;
                                            root.setFromHsv(h, s, root.hsvV);
                                        }
                                        onPressed: (m) => { keyScope.forceActiveFocus(); pickAt(m.x, m.y); }
                                        onPositionChanged: (m) => { if (pressed) pickAt(m.x, m.y); }
                                    }
                                }

                                // Brightness (Value) slider
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: "Brightness"; color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.Medium }
                                        Item { Layout.fillWidth: true }
                                        Text { text: Math.round(root.hsvV * 100) + "%"; color: Tok.ink2; font.pixelSize: 10; font.family: Tok.mono }
                                    }
                                    Item {
                                        id: valSlider
                                        Layout.fillWidth: true
                                        implicitHeight: 18
                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width; height: 12; radius: 6
                                            border.width: 1; border.color: Tok.ruleHard
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0.0; color: "#000000" }
                                                GradientStop { position: 1.0; color: root.hsvToHex(root.hsvH, root.hsvS, 1.0) }
                                            }
                                        }
                                        Rectangle {
                                            width: 16; height: 16; radius: 8
                                            anchors.verticalCenter: parent.verticalCenter
                                            x: Math.max(0, Math.min(valSlider.width - width, root.hsvV * (valSlider.width - width)))
                                            color: root.activeHex
                                            border.width: 2; border.color: "#FFFFFF"
                                            Rectangle {
                                                anchors.fill: parent; anchors.margins: -1; radius: width / 2
                                                color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.4)
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            function setV(mx) {
                                                var v = Math.max(0, Math.min(1, mx / Math.max(1, valSlider.width)));
                                                root.setFromHsv(root.hsvH, root.hsvS, v);
                                            }
                                            onPressed: (m) => { keyScope.forceActiveFocus(); setV(m.x); }
                                            onPositionChanged: (m) => { if (pressed) setV(m.x); }
                                        }
                                    }
                                }

                                // Direct Editable HEX input + Randomize button
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 32
                                        radius: Tok.r
                                        color: Tok.surface
                                        border.width: 1
                                        border.color: hexIn.activeFocus ? Tok.accent : Tok.ruleHard
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 7
                                            Rectangle {
                                                width: 16; height: 16; radius: 5
                                                color: root.activeHex
                                                border.width: 1; border.color: Tok.ruleHard
                                            }
                                            TextInput {
                                                id: hexIn
                                                Layout.fillWidth: true
                                                text: root.activeHex
                                                color: Tok.ink
                                                selectionColor: Tok.alpha(Tok.accent, 0.30)
                                                font.pixelSize: 12; font.family: Tok.mono; font.weight: Font.DemiBold
                                                maximumLength: 7
                                                selectByMouse: true
                                                onTextEdited: {
                                                    var t = text.trim().replace(/^#/, "");
                                                    if (/^[0-9a-fA-F]{6}$/.test(t)) root.setFromHex(t);
                                                }
                                                onAccepted: {
                                                    if (!root.setFromHex(text)) text = root.activeHex;
                                                    keyScope.forceActiveFocus();
                                                }
                                                Keys.onEscapePressed: { text = root.activeHex; keyScope.forceActiveFocus(); }
                                            }
                                            Connections {
                                                target: root
                                                function onActiveHexChanged() {
                                                    if (!hexIn.activeFocus) hexIn.text = root.activeHex;
                                                }
                                            }
                                        }
                                    }
                                    Rectangle {
                                        implicitWidth: 32; implicitHeight: 32; radius: Tok.r
                                        color: rndMa.containsMouse ? Tok.raised : Tok.surface
                                        border.width: 1; border.color: Tok.ruleHard
                                        Sym { anchors.centerIn: parent; text: "casino"; sz: 16; color: rndMa.containsMouse ? Tok.accent : Tok.ink2 }
                                        MouseArea {
                                            id: rndMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.randomizeColor()
                                        }
                                    }
                                }
                            }
                        }

                        // ==== RIGHT: Formats, Tint/Shade Ramp, Harmonies & WCAG Contrast ====
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 11

                            // 2x2 1-click Copyable Formats
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                columnSpacing: 8
                                rowSpacing: 6
                                Repeater {
                                    model: [
                                        { l: "HEX",   v: root.activeHex },
                                        { l: "RGB",   v: card.rgbStr },
                                        { l: "HSL",   v: card.hslStr },
                                        { l: "OKLCH", v: card.oklchStr }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: 34
                                        radius: Tok.r
                                        color: fmMa.containsMouse ? Tok.raised : Tok.surface
                                        border.width: 1; border.color: fmMa.containsMouse ? Tok.ruleHard : Tok.rule
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 9; anchors.rightMargin: 8; spacing: 6
                                            Column {
                                                Layout.fillWidth: true; spacing: 0
                                                Text { text: modelData.l; color: Tok.ink3; font.pixelSize: 9; font.family: Tok.mono; font.weight: Font.DemiBold }
                                                Text { width: parent.width; text: modelData.v; color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; elide: Text.ElideRight }
                                            }
                                            Sym { text: "content_copy"; sz: 14; color: fmMa.containsMouse ? Tok.accent : Tok.ink3 }
                                        }
                                        MouseArea { id: fmMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.copyText(modelData.v) }
                                    }
                                }
                            }

                            // 5-step Shade / Tint Ramp
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "Shades & Tints"; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold }
                                    Item { Layout.fillWidth: true }
                                    Text { text: "left-click copy · right-click pick"; color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans }
                                }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 6
                                    Repeater {
                                        model: root.rampFor(root.activeHex)
                                        delegate: Rectangle {
                                            required property string modelData
                                            Layout.fillWidth: true; implicitHeight: 34; radius: Tok.rSmall + 1
                                            color: modelData; border.width: 1; border.color: Tok.ruleHard
                                            Text {
                                                anchors.centerIn: parent; text: modelData
                                                color: root.inkOn(modelData)
                                                font.pixelSize: 10; font.family: Tok.mono; font.weight: Font.Medium
                                            }
                                            MouseArea {
                                                anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                                                onClicked: (m) => {
                                                    if (m.button === Qt.RightButton) root.setFromHex(modelData);
                                                    else root.copyText(modelData);
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Color Harmonies (interactive tabs + swatches)
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Text { text: "Harmonies"; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold }
                                    Item { Layout.fillWidth: true }
                                    Rectangle {
                                        implicitHeight: 24
                                        implicitWidth: hmTabs.implicitWidth + 4
                                        radius: 12
                                        color: Tok.sunken
                                        border.width: 1; border.color: Tok.rule
                                        Row {
                                            id: hmTabs; anchors.centerIn: parent; spacing: 2
                                            Repeater {
                                                model: [
                                                    { k: "analog", l: "Analogous" },
                                                    { k: "comp",   l: "Comp" },
                                                    { k: "triad",  l: "Triad" },
                                                    { k: "split",  l: "Split" },
                                                    { k: "tetra",  l: "Tetra" }
                                                ]
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    readonly property bool on: root.harmonyMode === modelData.k
                                                    implicitHeight: 20; implicitWidth: hLbl.implicitWidth + 12; radius: 10
                                                    color: on ? Tok.raised : (hmMa.containsMouse ? Tok.alpha(Tok.ink, 0.06) : "transparent")
                                                    Text {
                                                        id: hLbl; anchors.centerIn: parent; text: modelData.l
                                                        color: on ? Tok.ink : Tok.ink3
                                                        font.pixelSize: 10; font.family: Tok.sans; font.weight: on ? Font.DemiBold : Font.Normal
                                                    }
                                                    MouseArea {
                                                        id: hmMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                        onClicked: root.harmonyMode = modelData.k
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: card.harmonies
                                        delegate: Rectangle {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: 44
                                            radius: Tok.r
                                            color: modelData.hex
                                            border.width: 1; border.color: Tok.ruleHard
                                            Column {
                                                anchors.centerIn: parent; spacing: 1
                                                Text {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    text: modelData.hex
                                                    color: root.inkOn(modelData.hex)
                                                    font.pixelSize: 10; font.family: Tok.mono; font.weight: Font.DemiBold
                                                }
                                                Text {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    text: modelData.tag
                                                    color: root.inkOn(modelData.hex)
                                                    opacity: 0.78
                                                    font.pixelSize: 9; font.family: Tok.sans
                                                }
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: (m) => {
                                                    if (m.button === Qt.RightButton) root.copyText(modelData.hex);
                                                    else root.setFromHex(modelData.hex);
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // WCAG Contrast Checker + Set Accent CTA
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: [
                                        { l: "On White",   r: card.onWhite, bg: "#FFFFFF",       fg: root.activeHex, cmp: false },
                                        { l: "On Black",   r: card.onBlack, bg: "#0D1117",       fg: root.activeHex, cmp: false },
                                        { l: "vs Compare", r: card.onCmp,   bg: root.compareHex, fg: root.activeHex, cmp: true }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property string grade: modelData.r >= 7 ? "AAA" : (modelData.r >= 4.5 ? "AA" : "Fail")
                                        Layout.fillWidth: true; implicitHeight: 40; radius: Tok.r
                                        color: Tok.surface; border.width: 1; border.color: Tok.rule
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 7; anchors.rightMargin: 7; spacing: 6
                                            Rectangle {
                                                width: 24; height: 24; radius: 5; color: modelData.bg; border.width: 1; border.color: Tok.ruleHard
                                                Text { anchors.centerIn: parent; text: "Aa"; color: modelData.fg; font.pixelSize: 10; font.weight: Font.Bold }
                                            }
                                            Column {
                                                Layout.fillWidth: true
                                                Text { text: modelData.l; color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans; elide: Text.ElideRight; width: parent.width }
                                                Text { text: modelData.r.toFixed(1) + ":1 · " + grade; color: grade === "Fail" ? Tok.warn : Tok.ok; font.pixelSize: 10; font.family: Tok.mono; font.weight: Font.DemiBold }
                                            }
                                        }
                                        MouseArea {
                                            visible: modelData.cmp
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                var prev = root.compareHex;
                                                root.compareHex = root.activeHex;
                                                root.setFromHex(prev);
                                            }
                                        }
                                    }
                                }
                                Rectangle {
                                    implicitHeight: 40; implicitWidth: accRow.implicitWidth + 16; radius: Tok.r
                                    color: accMa.containsMouse ? Tok.alpha(Tok.accent, 0.22) : Tok.surface
                                    border.width: 1; border.color: Tok.accent
                                    Row {
                                        id: accRow; anchors.centerIn: parent; spacing: 5
                                        Sym { anchors.verticalCenter: parent.verticalCenter; text: "auto_awesome"; sz: 14; color: Tok.accent }
                                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Set accent"; color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold }
                                    }
                                    MouseArea { id: accMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.applyAsAccent(root.activeHex) }
                                }
                            }
                        }
                    }

                    // ---- Bottom Swatch Shelf: Curated Palette & Recent Picks ----
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Tok.rule }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            // Mode pills: Recent / Curated
                            Rectangle {
                                implicitHeight: 24
                                implicitWidth: trayTabRow.implicitWidth + 4
                                radius: 12
                                color: Tok.sunken
                                border.width: 1; border.color: Tok.rule
                                Row {
                                    id: trayTabRow; anchors.centerIn: parent; spacing: 2
                                    Repeater {
                                        model: [
                                            { k: "recent",  l: "Recent (" + root.history.length + ")" },
                                            { k: "curated", l: "Curated Palette" }
                                        ]
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool on: root.trayTab === modelData.k
                                            implicitHeight: 20; implicitWidth: tLbl.implicitWidth + 14; radius: 10
                                            color: on ? Tok.raised : (tMa.containsMouse ? Tok.alpha(Tok.ink, 0.06) : "transparent")
                                            Text {
                                                id: tLbl; anchors.centerIn: parent; text: modelData.l
                                                color: on ? Tok.ink : Tok.ink3
                                                font.pixelSize: 10; font.family: Tok.sans; font.weight: on ? Font.DemiBold : Font.Normal
                                            }
                                            MouseArea {
                                                id: tMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: { root.trayTab = modelData.k; root._userPickedTab = true; }
                                            }
                                        }
                                    }
                                }
                            }

                            Text {
                                text: "Left-click select · right-click set Compare"
                                color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                visible: root.trayTab === "recent" && root.history.length > 0
                                text: "Clear"
                                color: clrMa.containsMouse ? Tok.crit : Tok.ink3
                                font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium
                                MouseArea { id: clrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.clearHistory() }
                            }
                        }

                        // Curated Palette Swatches (16 balanced swatches in one crisp row)
                        RowLayout {
                            visible: root.trayTab === "curated"
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: root.curatedPalette
                                delegate: Rectangle {
                                    required property string modelData
                                    readonly property bool sel: root.activeHex.toUpperCase() === modelData.toUpperCase()
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    radius: Tok.rSmall + 2
                                    color: modelData
                                    border.width: sel ? 2 : 1
                                    border.color: sel ? Tok.ink : Tok.ruleHard
                                    scale: swMa.containsMouse ? 1.07 : 1.0
                                    Behavior on scale { NumberAnimation { duration: Tok.mMicro } }
                                    MouseArea {
                                        id: swMa; anchors.fill: parent; hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: (m) => {
                                            if (m.button === Qt.RightButton) { root.compareHex = modelData; root.flashBadge("Compare " + modelData); }
                                            else root.setFromHex(modelData);
                                        }
                                    }
                                }
                            }
                        }

                        // Recent Picks (or helpful compact prompt if empty)
                        Item {
                            visible: root.trayTab === "recent"
                            Layout.fillWidth: true
                            implicitHeight: root.history.length > 0 ? Math.min(82, Math.ceil(root.history.length / 15) * 40) : 34

                            Text {
                                visible: root.history.length === 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: "No saved picks yet — click Save swatch above or press Super+Shift+C to sample the screen."
                                color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                            }

                            GridView {
                                visible: root.history.length > 0
                                anchors.fill: parent; clip: true
                                cellWidth: 46; cellHeight: 40
                                model: root.history
                                delegate: Item {
                                    required property var modelData
                                    width: 46; height: 40
                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: 3; radius: Tok.rSmall + 2
                                        color: modelData.hex || "#63c7dd"
                                        border.width: root.activeHex.toUpperCase() === (modelData.hex || "").toUpperCase() ? 2 : 1
                                        border.color: root.activeHex.toUpperCase() === (modelData.hex || "").toUpperCase() ? Tok.ink : Tok.ruleHard
                                        MouseArea {
                                            anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                                            onClicked: (m) => {
                                                if (m.button === Qt.RightButton) { root.compareHex = modelData.hex; root.flashBadge("Compare " + modelData.hex); }
                                                else root.setFromHex(modelData.hex);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
