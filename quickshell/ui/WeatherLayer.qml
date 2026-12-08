// sea-shell — Live Weather Desktop Layer + Workspace Water Ripples
//
// Sits behind all windows on WlrLayer.Bottom (100% click-through).
// Reads live weather condition from shell.qml (auto mode) or user override (rain | snow | foam),
// and paints lightweight raindrops, snow flurries, or coastal sparkles + workspace-switch ripples.
// Uses native Qt Quick scene-graph Rectangles instead of a full-screen software Canvas so it
// never allocates a 1920x1080 QImage backing store or uploads full-frame textures on the CPU.
// Stops its timer completely whenever clear/off, fullscreen, or in Game Mode (0% idle CPU).
import Quickshell
import Quickshell.Wayland
import QtQuick

Scope {
    id: wl
    property bool active: false
    property string mode: "auto"          // auto | rain | snow | foam | off
    property string wxCond: ""            // live weather text from shell.qml
    property bool gameOn: false
    property bool ripplesEnabled: true

    readonly property string resolvedEffect: {
        if (!wl.active || wl.gameOn || Tok.reducedMotion) return "off";
        if (wl.mode !== "auto") return wl.mode;
        var c = (wl.wxCond || "").toLowerCase();
        if (c.indexOf("rain") >= 0 || c.indexOf("drizzle") >= 0 || c.indexOf("shower") >= 0 || c.indexOf("storm") >= 0 || c.indexOf("thunder") >= 0)
            return "rain";
        if (c.indexOf("snow") >= 0 || c.indexOf("sleet") >= 0 || c.indexOf("blizzard") >= 0 || c.indexOf("ice") >= 0)
            return "snow";
        return "off";
    }

    property var ripples: []              // [{ x, y, r, maxR, a }]
    function pulseRipple() {
        if (!wl.active || !wl.ripplesEnabled || wl.gameOn || Tok.reducedMotion) return;
        var arr = wl.ripples.slice();
        arr.push({
            x: 0.25 + Math.random() * 0.5,
            y: 0.25 + Math.random() * 0.5,
            r: 14,
            maxR: 260,
            a: 0.55
        });
        wl.ripples = arr.slice(-4);
        if (!tick.running) tick.start();
    }

    readonly property bool animating: wl.resolvedEffect !== "off" || wl.ripples.length > 0

    PanelWindow {
        id: wWin
        visible: wl.active && wl.animating && !wl.gameOn
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:weatherlayer"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}

        property var drops: []
        property real phase: 0

        function seedDrops() {
            var eff = wl.resolvedEffect;
            var n = eff === "rain" ? 58 : (eff === "snow" ? 42 : (eff === "foam" ? 28 : 0));
            var arr = [];
            for (var i = 0; i < n; i++) {
                arr.push({
                    x: Math.random(),
                    y: Math.random(),
                    s: 0.6 + Math.random() * 0.9,
                    p: Math.random() * Math.PI * 2
                });
            }
            wWin.drops = arr;
        }
        Connections {
            target: wl
            function onResolvedEffectChanged() { wWin.seedDrops() }
        }
        Component.onCompleted: wWin.seedDrops()

        Timer {
            id: tick
            interval: 33
            running: wl.active && wl.animating && !wl.gameOn
            repeat: true
            onTriggered: {
                wWin.phase += 0.033;
                var eff = wl.resolvedEffect;
                var ds = wWin.drops;
                var w = wWin.width, h = wWin.height;
                for (var i = 0; i < ds.length; i++) {
                    var d = ds[i];
                    if (eff === "rain") {
                        d.y += 0.024 * d.s;
                        d.x -= 0.004 * d.s;
                    } else if (eff === "snow") {
                        d.y += 0.0028 * d.s;
                        d.x += Math.sin(wWin.phase * 1.4 + d.p) * 0.0007;
                    } else if (eff === "foam") {
                        d.y -= 0.0022 * d.s;
                        d.x += Math.sin(wWin.phase * 1.1 + d.p) * 0.0008;
                    }
                    if (d.y > 1.04) { d.y = -0.04; d.x = Math.random(); }
                    if (d.y < -0.04) { d.y = 1.04; d.x = Math.random(); }
                    if (d.x < -0.04) d.x = 1.04;
                    if (d.x > 1.04) d.x = -0.04;

                    var it = dropRep.itemAt(i);
                    if (it) {
                        it.x = d.x * w;
                        it.y = d.y * h;
                        if (eff === "foam")
                            it.opacity = 0.28 * (0.35 + 0.65 * Math.abs(Math.sin(wWin.phase * 1.8 + d.p)));
                    }
                }
                if (wl.ripples.length) {
                    var next = [];
                    for (var r = 0; r < wl.ripples.length; r++) {
                        var rp = wl.ripples[r];
                        rp.r += (rp.maxR - rp.r) * 0.11 + 3;
                        rp.a *= 0.92;
                        if (rp.a > 0.02) next.push(rp);
                    }
                    wl.ripples = next;
                }
            }
        }

        Repeater {
            id: dropRep
            model: wWin.drops.length
            delegate: Rectangle {
                required property int index
                readonly property var d: wWin.drops[index] || ({ x: 0, y: 0, s: 1, p: 0 })
                readonly property string eff: wl.resolvedEffect
                x: d.x * wWin.width
                y: d.y * wWin.height
                width: eff === "rain" ? (1.0 + d.s * 0.6)
                     : eff === "snow" ? (1.8 + d.s * 2.4) * 2
                     : (2.0 + d.s * 3.0) * 2
                height: eff === "rain" ? (18.4 * d.s) : width
                radius: width * 0.5
                rotation: eff === "rain" ? 12.5 : 0
                antialiasing: true
                color: eff === "snow" ? "#ffffff" : Tok.accent
                opacity: eff === "rain" ? (Tok.light ? 0.32 : 0.28)
                       : eff === "snow" ? ((Tok.light ? 0.65 : 0.45) * Math.min(1, d.s))
                       : 0.28
            }
        }

        Repeater {
            model: wl.ripples
            delegate: Item {
                required property var modelData
                readonly property real rad: modelData.r || 14
                x: (modelData.x || 0.5) * wWin.width - rad
                y: (modelData.y || 0.5) * wWin.height - rad
                width: rad * 2
                height: rad * 2
                Rectangle {
                    anchors.fill: parent
                    radius: parent.rad
                    color: "transparent"
                    border.width: 2
                    border.color: Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, modelData.a || 0)
                    antialiasing: true
                }
                Rectangle {
                    visible: parent.rad > 28
                    anchors.centerIn: parent
                    width: parent.rad * 1.36
                    height: width
                    radius: width * 0.5
                    color: "transparent"
                    border.width: 1.2
                    border.color: Qt.rgba(Tok.seaTone.r, Tok.seaTone.g, Tok.seaTone.b, (modelData.a || 0) * 0.7)
                    antialiasing: true
                }
            }
        }
    }
}
