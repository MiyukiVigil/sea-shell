// sea-shell — Interactive Visual Fan Curve Editor for sea-fand (Settings → Battery & Power).
// Drag temperature→RPM control points directly on a Tok v2 Canvas, or pick Quiet / Auto / Max presets.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

ColumnLayout {
    id: fce
    Layout.fillWidth: true
    spacing: 10

    property string mode: "auto"
    property var points: [
        { t: 50, r: 2400 },
        { t: 65, r: 3000 },
        { t: 75, r: 3600 },
        { t: 85, r: 4400 },
        { t: 92, r: 5400 },
        { t: 98, r: 7200 }
    ]
    property int dragging: -1
    property string statusMsg: ""

    readonly property string fanSh: Qt.resolvedUrl("sea-fancurve.sh").toString().replace("file://", "")
    readonly property string cfgPath: (Quickshell.env("HOME") || "") + "/.config/sea-shell/fan-curve.json"

    Component.onCompleted: loadProc.running = true

    Process {
        id: loadProc
        command: ["sh", "-c", "cat \"$HOME/.config/sea-shell/fan-curve.json\" 2>/dev/null; echo '---MODE---'; cat /var/lib/sea-fan/mode 2>/dev/null || echo auto"]
        stdout: StdioCollector {
            onStreamFinished: {
                var parts = text.split("---MODE---");
                if (parts.length >= 2) {
                    var m = parts[1].trim();
                    if (m) fce.mode = m;
                }
                try {
                    var arr = JSON.parse((parts[0] || "").trim());
                    if (Array.isArray(arr) && arr.length >= 2) {
                        var out = [];
                        for (var i = 0; i < arr.length; i++) {
                            if (Array.isArray(arr[i]) && arr[i].length >= 2)
                                out.push({ t: Number(arr[i][0]), r: Number(arr[i][1]) });
                        }
                        if (out.length >= 2) fce.points = out;
                    }
                } catch (e) {}
                cv.requestPaint();
            }
        }
    }

    function applyPreset(m) {
        fce.mode = m;
        if (m === "quiet") {
            fce.points = [{t:60,r:2200},{t:75,r:2700},{t:85,r:3400},{t:92,r:4200},{t:96,r:4800},{t:99,r:7000}];
        } else if (m === "max") {
            fce.points = [{t:50,r:5500},{t:65,r:6100},{t:75,r:6500},{t:82,r:7200},{t:88,r:8000},{t:95,r:8000}];
        } else if (m === "auto") {
            fce.points = [{t:50,r:2400},{t:65,r:3000},{t:75,r:3600},{t:85,r:4200},{t:92,r:5200},{t:96,r:6500},{t:99,r:8000}];
        }
        cv.requestPaint();
        Quickshell.execDetached(["sh", fce.fanSh, m]);
        fce.statusMsg = "Applied " + m + " preset";
    }

    function saveCustom() {
        fce.mode = "custom";
        var arr = [];
        for (var i = 0; i < fce.points.length; i++) arr.push([Math.round(fce.points[i].t), Math.round(fce.points[i].r)]);
        var s = JSON.stringify(arr);
        Quickshell.execDetached(["python3", "-c",
            "import sys,os,pathlib,subprocess\n" +
            "p=pathlib.Path(os.path.expanduser('~/.config/sea-shell/fan-curve.json')); p.parent.mkdir(parents=True,exist_ok=True); p.write_text(sys.argv[1]+'\\n')\n" +
            "try: pathlib.Path('/var/lib/sea-fan/custom.json').write_text(sys.argv[1]+'\\n')\n" +
            "except Exception: pass\n",
            s
        ]);
        Quickshell.execDetached(["sh", fce.fanSh, "custom"]);
        fce.statusMsg = "Saved custom fan curve";
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        MacSegmented {
            value: fce.mode
            model: [
                { k: "quiet",  i: "volume_mute", l: "Quiet" },
                { k: "auto",   i: "mode_fan",    l: "Balanced" },
                { k: "max",    i: "bolt",        l: "Max" },
                { k: "custom", i: "tune",        l: "Custom" }
            ]
            onPicked: (k) => { if (k === "custom") fce.saveCustom(); else fce.applyPreset(k); }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 164
        radius: Tok.rPod
        color: Tok.wellFill
        border.width: 1; border.color: Tok.hairline

        Canvas {
            id: cv
            anchors { fill: parent; margins: 12 }
            readonly property real padL: 38
            readonly property real padR: 12
            readonly property real padT: 10
            readonly property real padB: 22
            function xForT(t) { return padL + ((t - 40) / 60) * Math.max(1, width - padL - padR); }
            function yForR(r) { return padT + (1 - (r - 1500) / 6500) * Math.max(1, height - padT - padB); }
            function tForX(x) { return Math.max(40, Math.min(100, 40 + ((x - padL) / Math.max(1, width - padL - padR)) * 60)); }
            function rForY(y) { return Math.max(1800, Math.min(8000, 1500 + (1 - (y - padT) / Math.max(1, height - padT - padB)) * 6500)); }

            Connections { target: Tok; function onChanged() { cv.requestPaint() } }
            onPaint: {
                var c = getContext("2d");
                c.clearRect(0, 0, width, height);
                var w = width - padL - padR, h = height - padT - padB;
                // Gridlines
                c.lineWidth = 1;
                c.strokeStyle = Tok.alpha(Tok.ink, Tok.light ? 0.08 : 0.10);
                c.fillStyle = Tok.ink3;
                c.font = "10px monospace";
                for (var g = 0; g <= 3; g++) {
                    var gy = Math.round(padT + h * g / 3) + 0.5;
                    c.beginPath(); c.moveTo(padL, gy); c.lineTo(width - padR, gy); c.stroke();
                    var rpm = Math.round(8000 - g * (6500 / 3));
                    c.fillText((rpm / 1000).toFixed(1) + "k", 2, gy + 3);
                }
                for (var t = 40; t <= 100; t += 20) {
                    var gx = Math.round(xForT(t)) + 0.5;
                    c.beginPath(); c.moveTo(gx, padT); c.lineTo(gx, padT + h); c.stroke();
                    c.fillText(t + "°C", gx - 12, height - 4);
                }
                var pts = fce.points;
                if (!pts || pts.length < 2) return;
                // Fill wash
                var grad = c.createLinearGradient(0, padT, 0, padT + h);
                grad.addColorStop(0, Tok.alpha(Tok.accent, 0.24));
                grad.addColorStop(1, Tok.alpha(Tok.accent, 0.0));
                c.beginPath();
                c.moveTo(xForT(pts[0].t), padT + h);
                for (var i = 0; i < pts.length; i++) c.lineTo(xForT(pts[i].t), yForR(pts[i].r));
                c.lineTo(xForT(pts[pts.length - 1].t), padT + h);
                c.closePath(); c.fillStyle = grad; c.fill();
                // Curve line
                c.beginPath();
                for (var j = 0; j < pts.length; j++) {
                    var px = xForT(pts[j].t), py = yForR(pts[j].r);
                    if (j === 0) c.moveTo(px, py); else c.lineTo(px, py);
                }
                c.lineWidth = 2.2; c.strokeStyle = Tok.accent; c.stroke();
                // Draggable handles
                for (var k = 0; k < pts.length; k++) {
                    var hx = xForT(pts[k].t), hy = yForR(pts[k].r);
                    c.beginPath(); c.arc(hx, hy, fce.dragging === k ? 6.5 : 5, 0, Math.PI * 2);
                    c.fillStyle = fce.dragging === k ? Tok.accent : Tok.surface; c.fill();
                    c.lineWidth = 2; c.strokeStyle = Tok.accent; c.stroke();
                }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: (e) => {
                    var best = -1, bestD = 22;
                    for (var i = 0; i < fce.points.length; i++) {
                        var dx = cv.xForT(fce.points[i].t) - e.x;
                        var dy = cv.yForR(fce.points[i].r) - e.y;
                        var d = Math.sqrt(dx * dx + dy * dy);
                        if (d < bestD) { bestD = d; best = i; }
                    }
                    fce.dragging = best;
                    cv.requestPaint();
                }
                onPositionChanged: (e) => {
                    if (fce.dragging < 0) return;
                    var arr = fce.points.slice();
                    var i = fce.dragging;
                    var minT = i > 0 ? arr[i - 1].t + 3 : 42;
                    var maxT = i < arr.length - 1 ? arr[i + 1].t - 3 : 99;
                    var nt = Math.max(minT, Math.min(maxT, cv.tForX(e.x)));
                    var nr = Math.round(cv.rForY(e.y) / 100) * 100;
                    // Safety floor at >=97°C
                    if (nt >= 97 && nr < 6500) nr = 6500;
                    arr[i] = { t: Math.round(nt), r: nr };
                    fce.points = arr;
                    fce.mode = "custom";
                    cv.requestPaint();
                }
                onReleased: {
                    if (fce.dragging >= 0) {
                        fce.dragging = -1;
                        fce.saveCustom();
                        cv.requestPaint();
                    }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        IndText {
            text: fce.statusMsg || "Drag any point to tune temperature → RPM (safety clamp ≥97°C)"
            sz: Tok.tLabel; color: Tok.ink3; Layout.fillWidth: true
        }
    }
}
