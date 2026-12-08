// sea-shell — Dashboard "Sensors" tab (Tok v2 interactive telemetry & spinning cooling deck).
// Tinted squircle section badges, elevated thermal pods with live heat bars, RPM-scaled spinning
// fan rotors + live fan preset controls, clickable network copy rows, clickable disk mounts,
// and a circular Tok v2 battery health ring.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

Item {
    id: hub
    property bool active: false
    property var sensors: ({})
    property real netRx: 0
    property real netTx: 0
    property var netRxHist: []
    property var netTxHist: []
    property var diskReadHist: []
    property var diskWriteHist: []
    property var cpuTempHist: []
    property var gpuTempHist: []

    property string fanMode: "auto"
    property string copiedKey: ""
    readonly property string fanScript: Qt.resolvedUrl("sea-fancurve.sh").toString().replace("file://", "")
    readonly property string filesScript: Qt.resolvedUrl("sea-files-launch.sh").toString().replace("file://", "")

    Process {
        id: fanModeProc
        command: ["sh", "-c", "cat /var/lib/sea-fan/mode 2>/dev/null || echo auto"]
        stdout: StdioCollector {
            onStreamFinished: {
                var m = text.trim();
                if (m) hub.fanMode = m;
            }
        }
    }
    onActiveChanged: if (active) { fanModeProc.running = false; fanModeProc.running = true; }
    Component.onCompleted: if (active) fanModeProc.running = true

    function setFanMode(m) {
        hub.fanMode = m;
        Quickshell.execDetached(["sh", hub.fanScript, m]);
    }
    function copyNetVal(key, val) {
        if (!val || val === "—") return;
        Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" | wl-copy", "sh", "" + val]);
        hub.copiedKey = key;
        copyReset.restart();
    }
    Timer { id: copyReset; interval: 1400; onTriggered: hub.copiedKey = "" }

    // ---- Tok v2 surface & harmonic palette tokens ----
    readonly property int   historyLen: 30
    readonly property color cardFill:   Tok.wellFill
    readonly property color cardEdge:   Tok.hairline
    readonly property color wellFill:   Tok.podFill
    readonly property color rowHover:   Tok.podFill
    readonly property color track:      Tok.track
    readonly property real  cardRad:    Tok.rPod

    function tileColor(turn) {
        var h = ((Tok._h + turn) % 1 + 1) % 1;
        return Qt.hsla(h, Tok._achromatic ? 0 : 0.48, Tok.light ? 0.44 : 0.62, 1);
    }
    readonly property color colPrimary:   Tok.accent
    readonly property color colSecondary: hub.tileColor(0.28)
    readonly property color colTertiary:  hub.tileColor(-0.14)
    readonly property color colQuat:      hub.tileColor(0.14)

    function rateFmt(bps) {
        bps = Number(bps) || 0;
        if (bps >= 1073741824) return (bps / 1073741824).toFixed(1) + " GB/s";
        if (bps >= 1048576)    return (bps / 1048576).toFixed(1) + " MB/s";
        if (bps >= 1024)       return Math.round(bps / 1024) + " KB/s";
        return Math.round(bps) + " B/s";
    }
    function bytesFmt(b) {
        b = Number(b) || 0;
        if (b >= 1099511627776) return (b / 1099511627776).toFixed(2) + " TiB";
        if (b >= 1073741824)    return (b / 1073741824).toFixed(1) + " GiB";
        if (b >= 1048576)       return Math.round(b / 1048576) + " MiB";
        if (b >= 1024)          return Math.round(b / 1024) + " KiB";
        return Math.round(b) + " B";
    }
    function tempTone(c)   { return c >= 85 ? "crit" : (c >= 72 ? "warn" : (c <= 46 ? "cool" : "neutral")) }
    function tempColor(c)  { return c >= 85 ? Tok.crit : (c >= 72 ? Tok.warn : (c <= 46 ? Tok.seaTone : Tok.ink)) }
    function coreColor(p)  { return p >= 88 ? Tok.crit : (p >= 70 ? Tok.warn : Tok.accent) }
    function peakOf(a, b, floor) {
        var m = floor || 1;
        for (var i = 0; i < (a ? a.length : 0); i++) if (a[i] > m) m = a[i];
        for (var j = 0; j < (b ? b.length : 0); j++) if (b[j] > m) m = b[j];
        return m;
    }
    function restartUnit(unit, scope) {
        if (scope === "user") Quickshell.execDetached(["systemctl", "--user", "restart", unit]);
        else Quickshell.execDetached(["pkexec", "systemctl", "restart", unit]);
    }
    function openUnitLogs(unit, scope) {
        var cmd = scope === "user"
            ? ("journalctl --user -u " + unit + " -n 80 --no-pager; echo; read -n 1 -s -r -p 'Press any key to close...'")
            : ("journalctl -u " + unit + " -n 80 --no-pager; echo; read -n 1 -s -r -p 'Press any key to close...'");
        Quickshell.execDetached(["kitty", "-e", "sh", "-c", cmd]);
    }

    component Sym: Text {
        property int sz: 16
        font.family: "Material Symbols Rounded"
        font.pixelSize: sz
        color: Tok.ink2
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }

    // Tok v2 Group component with tinted squircle icon badge + title + optional right pill
    component Group: ColumnLayout {
        id: grp
        property string title: ""
        property string icon: ""
        property color iconTint: Tok.accent
        property string note: ""
        property bool notePill: false
        default property alias content: body.data
        Layout.fillWidth: true
        spacing: Tok.s2

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 2; Layout.rightMargin: 2
            spacing: Tok.s2
            Rectangle {
                visible: grp.icon !== ""
                implicitWidth: 22; implicitHeight: 22; radius: 7
                color: Tok.alpha(grp.iconTint, Tok.light ? 0.14 : 0.22)
                Sym { anchors.centerIn: parent; text: grp.icon; sz: 14; color: grp.iconTint }
            }
            IndText { text: grp.title; sz: Tok.tDense; font.weight: Font.DemiBold; color: Tok.ink }
            Item { Layout.fillWidth: true }
            Rectangle {
                visible: grp.note !== "" && grp.notePill
                implicitWidth: pillNoteTxt.implicitWidth + 14
                implicitHeight: 22
                radius: 11
                color: Tok.pillBg
                IndText { id: pillNoteTxt; anchors.centerIn: parent; text: grp.note; sz: Tok.tLabel; mono: true; color: Tok.ink2 }
            }
            IndText {
                visible: grp.note !== "" && !grp.notePill
                text: grp.note; sz: Tok.tData; color: Tok.ink3
                font.features: ({ "tnum": 1 })
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: body.implicitHeight + Tok.s4 * 2
            radius: hub.cardRad
            color: hub.cardFill

            ColumnLayout {
                id: body
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tok.s4 }
                spacing: Tok.s2
            }
        }
    }

    // Right-anchored Tok Trace chart with soft area wash, gridlines, and live terminal dots
    component TraceWell: Rectangle {
        id: tw
        property var series: []
        property real minVal: 0
        property real maxVal: 100
        property string topLabel: ""
        property string midLabel: ""
        property string botLabel: ""
        Layout.fillWidth: true
        implicitHeight: 82
        radius: Tok.rRow
        color: hub.wellFill
        clip: true

        Canvas {
            id: cv
            anchors { fill: parent; leftMargin: 4; rightMargin: tw.topLabel !== "" ? 54 : 6 }
            antialiasing: true
            Connections { target: Tok; function onChanged() { cv.requestPaint() } }
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                var c = getContext("2d");
                c.clearRect(0, 0, width, height);
                var padT = 8, padB = 6, h = Math.max(1, height - padT - padB);
                var span = Math.max(0.001, tw.maxVal - tw.minVal);

                c.lineWidth = 1;
                c.strokeStyle = Tok.alpha(Tok.ink, Tok.light ? 0.06 : 0.08);
                for (var q = 0; q <= 2; q++) {
                    var gy = Math.round(padT + h * q / 2) + 0.5;
                    c.beginPath(); c.moveTo(0, gy); c.lineTo(width, gy); c.stroke();
                }

                for (var s = 0; s < tw.series.length; s++) {
                    var v = tw.series[s].values || [], col = tw.series[s].color;
                    if (v.length === 0) continue;
                    var step = (width - 6) / Math.max(1, hub.historyLen - 1), pts = [];
                    for (var i = 0; i < v.length; i++) {
                        var px = Math.min(width - 4, width - 4 - (v.length - 1 - i) * step);
                        var norm = Math.max(0, Math.min(1, ((v[i] || 0) - tw.minVal) / span));
                        var py = padT + h - norm * h;
                        pts.push([px, py]);
                    }
                    if (pts.length >= 2) {
                        var g = c.createLinearGradient(0, padT, 0, padT + h);
                        g.addColorStop(0, Qt.rgba(col.r, col.g, col.b, Tok.light ? 0.16 : 0.24));
                        g.addColorStop(1, Qt.rgba(col.r, col.g, col.b, 0.0));
                        c.beginPath(); c.moveTo(pts[0][0], padT + h);
                        for (var j = 0; j < pts.length; j++) c.lineTo(pts[j][0], pts[j][1]);
                        c.lineTo(pts[pts.length - 1][0], padT + h); c.closePath();
                        c.fillStyle = g; c.fill();

                        c.beginPath();
                        for (var k = 0; k < pts.length; k++) {
                            if (k === 0) c.moveTo(pts[k][0], pts[k][1]);
                            else c.lineTo(pts[k][0], pts[k][1]);
                        }
                        c.lineWidth = 2; c.lineJoin = "round"; c.lineCap = "round";
                        c.strokeStyle = col; c.stroke();
                    }
                    var last = pts[pts.length - 1];
                    c.beginPath(); c.arc(last[0], last[1], 3.2, 0, Math.PI * 2);
                    c.fillStyle = col; c.fill();
                }
            }
        }
        onSeriesChanged: cv.requestPaint()
        onMaxValChanged: cv.requestPaint()

        IndText { visible: tw.topLabel !== ""; anchors { top: parent.top; right: parent.right; topMargin: 3; rightMargin: 6 }
            text: tw.topLabel; sz: 9; mono: true; color: Tok.ink3; opacity: 0.72 }
        IndText { visible: tw.midLabel !== ""; anchors { verticalCenter: parent.verticalCenter; right: parent.right; rightMargin: 6 }
            text: tw.midLabel; sz: 9; mono: true; color: Tok.ink3; opacity: 0.65 }
        IndText { visible: tw.botLabel !== ""; anchors { bottom: parent.bottom; right: parent.right; bottomMargin: 2; rightMargin: 6 }
            text: tw.botLabel; sz: 9; mono: true; color: Tok.ink3; opacity: 0.65 }
    }

    component LegendPill: Rectangle {
        id: lp
        property string label: ""
        property string value: ""
        property color dotColor: Tok.accent
        implicitHeight: 22
        implicitWidth: lpRow.implicitWidth + 14
        radius: 11
        color: Tok.alpha(lp.dotColor, Tok.light ? 0.10 : 0.16)
        Row {
            id: lpRow; anchors.centerIn: parent; spacing: 5
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; radius: 3.5; color: lp.dotColor }
            IndText { text: lp.label; sz: Tok.tLabel; color: Tok.ink2; font.weight: Font.Medium }
            IndText { text: lp.value; sz: Tok.tLabel; mono: true; color: lp.dotColor; font.weight: Font.DemiBold }
        }
    }

    component ThinBar: Rectangle {
        property real amount: 0
        property color fill: Tok.accent
        Layout.fillWidth: true
        implicitHeight: 5
        radius: 2.5
        color: hub.track
        Rectangle {
            height: parent.height
            radius: parent.radius
            width: Math.max(0, Math.min(parent.width, parent.width * parent.amount))
            color: parent.fill
            Behavior on width { NumberAnimation { duration: Tok.mBase; easing.type: Easing.OutCubic } }
        }
    }

    readonly property var cores:  (hub.sensors && hub.sensors.cores)  ? hub.sensors.cores  : []
    readonly property var temps:  (hub.sensors && hub.sensors.temps)  ? hub.sensors.temps  : []
    readonly property var fans:   (hub.sensors && hub.sensors.fans)   ? hub.sensors.fans   : []
    readonly property var sched:  (hub.sensors && hub.sensors.sched)  ? hub.sensors.sched  : ({})
    readonly property var dgpu:   (hub.sensors && hub.sensors.dgpu)   ? hub.sensors.dgpu   : ({})
    readonly property var disk:   (hub.sensors && hub.sensors.disk)   ? hub.sensors.disk   : ({})
    readonly property var mem:    (hub.sensors && hub.sensors.mem)    ? hub.sensors.mem    : ({})
    readonly property var zram:   (hub.sensors && hub.sensors.zram)   ? hub.sensors.zram   : ({})
    readonly property var bat:    (hub.sensors && hub.sensors.battery)? hub.sensors.battery: ({})
    readonly property var net:    (hub.sensors && hub.sensors.net)    ? hub.sensors.net    : ({})
    readonly property var boot:   (hub.sensors && hub.sensors.boot)   ? hub.sensors.boot   : ({})
    readonly property var failed: (hub.sensors && hub.sensors.failed) ? hub.sensors.failed : []
    readonly property real liveRx: (hub.net && hub.net.rx_bps !== undefined) ? hub.net.rx_bps : hub.netRx
    readonly property real liveTx: (hub.net && hub.net.tx_bps !== undefined) ? hub.net.tx_bps : hub.netTx
    readonly property real diskPeak: hub.peakOf(hub.diskReadHist, hub.diskWriteHist, 1048576)
    readonly property real netPeak:  hub.peakOf(hub.netRxHist, hub.netTxHist, 65536)
    property int hoveredCore: -1

    Flickable {
        id: scroll
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: mainRow.implicitHeight + 12
        boundsBehavior: Flickable.StopAtBounds

        RowLayout {
            id: mainRow
            width: scroll.width - (scroll.contentHeight > scroll.height ? 8 : 0)
            spacing: Tok.s6

            // ================= LEFT COLUMN (3/5): Thermals & Spinning Fans, Per-Core, Disk I/O, Boot =================
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: 3
                spacing: Tok.s4

                // ---- 1. Thermals & Live Spinning Cooling ----
                Group {
                    title: "Thermals & cooling"
                    icon: "device_thermostat"
                    iconTint: hub.colQuat
                    note: (hub.sensors && hub.sensors.cpu_ghz > 0 ? (hub.sensors.cpu_ghz.toFixed(2) + " GHz") : "")
                        + (hub.sensors && hub.sensors.cpu_pkg_w ? (" · " + hub.sensors.cpu_pkg_w + " W") : "")
                    notePill: true

                    // Elevated Tok v2 sensor mini-pods with dynamic heat bars
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: Tok.s2
                        rowSpacing: Tok.s2
                        visible: hub.temps.length > 0

                        Repeater {
                            model: hub.temps
                            delegate: Rectangle {
                                required property var modelData
                                readonly property real tVal: Number(modelData.temp) || 0
                                readonly property string tn: hub.tempTone(tVal)
                                readonly property color icCol: tn === "crit" ? Tok.crit : (tn === "warn" ? Tok.warn : (tn === "cool" ? Tok.seaTone : Tok.accent))
                                Layout.fillWidth: true
                                implicitHeight: 58
                                radius: Tok.rRow
                                color: hub.wellFill

                                ColumnLayout {
                                    anchors { fill: parent; leftMargin: 10; rightMargin: 10; topMargin: 8; bottomMargin: 7 }
                                    spacing: 5
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Rectangle {
                                            implicitWidth: 30; implicitHeight: 30; radius: 10
                                            color: Tok.alpha(icCol, Tok.light ? 0.14 : 0.22)
                                            Sym {
                                                anchors.centerIn: parent; sz: 16; color: icCol
                                                text: modelData.kind === "cpu" ? "developer_board"
                                                    : modelData.kind === "gpu" ? "view_in_ar"
                                                    : modelData.kind === "disk" ? "hard_drive"
                                                    : modelData.kind === "ram" ? "memory"
                                                    : "wifi"
                                            }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 0
                                            IndText { text: modelData.label; sz: 10; color: Tok.ink3; elide: Text.ElideRight; Layout.fillWidth: true }
                                            IndText {
                                                text: Math.round(tVal) + "°C"
                                                sz: Tok.tBody; mono: true; font.weight: Font.Bold
                                                color: hub.tempColor(tVal)
                                            }
                                        }
                                    }
                                    // Subtle thermal fill bar along bottom of tile
                                    Rectangle {
                                        Layout.fillWidth: true; implicitHeight: 3; radius: 1.5; color: hub.track
                                        Rectangle {
                                            height: parent.height; radius: 1.5
                                            width: Math.max(4, parent.width * Math.max(0, Math.min(1, (tVal - 25) / 75)))
                                            color: icCol
                                            Behavior on width { NumberAnimation { duration: Tok.mBase; easing.type: Easing.OutCubic } }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Live Spinning Fan Cards + Interactive Fan Curve Preset Bar
                    RowLayout {
                        visible: hub.fans.length > 0 || !!(hub.dgpu && hub.dgpu.present)
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        spacing: Tok.s2

                        Repeater {
                            model: hub.fans
                            delegate: Rectangle {
                                id: fanCard
                                required property var modelData
                                readonly property int rpm: Number(modelData.rpm) || 0
                                readonly property real pct: Math.max(0, Math.min(1, rpm / 7500))
                                readonly property color tone: rpm > 5200 ? Tok.warn : (rpm > 0 ? Tok.accent : Tok.ink3)
                                Layout.fillWidth: true
                                implicitHeight: 54
                                radius: Tok.rRow
                                color: hub.wellFill

                                RowLayout {
                                    anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                    spacing: 10
                                    // Live spinning fan rotor (speed scales smoothly with real RPM)
                                    Rectangle {
                                        implicitWidth: 34; implicitHeight: 34; radius: 17
                                        color: Tok.alpha(fanCard.tone, Tok.light ? 0.13 : 0.22)
                                        Sym {
                                            id: fanRotor
                                            anchors.centerIn: parent
                                            text: "toys_fan"; sz: 20
                                            color: fanCard.tone
                                            RotationAnimator on rotation {
                                                from: 0; to: 360
                                                loops: Animation.Infinite
                                                running: hub.active && fanCard.rpm > 0 && !Tok.reducedMotion
                                                duration: Math.max(260, Math.min(2600, Math.round(2400000 / Math.max(900, fanCard.rpm))))
                                            }
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 3
                                        RowLayout {
                                            Layout.fillWidth: true
                                            IndText { text: modelData.label; sz: 10; color: Tok.ink3; font.weight: Font.Medium; Layout.fillWidth: true }
                                            IndText {
                                                text: fanCard.rpm > 0 ? (fanCard.rpm + " RPM") : "Idle"
                                                sz: Tok.tData; mono: true; font.weight: Font.DemiBold
                                                color: fanCard.rpm > 5200 ? Tok.warn : Tok.ink
                                            }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true; implicitHeight: 4; radius: 2; color: hub.track
                                            Rectangle {
                                                height: parent.height; radius: 2
                                                width: Math.max(fanCard.rpm > 0 ? 5 : 0, parent.width * fanCard.pct)
                                                color: fanCard.tone
                                                Behavior on width { NumberAnimation { duration: Tok.mBase; easing.type: Easing.OutCubic } }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Compact dGPU State Card
                        Rectangle {
                            visible: !!(hub.dgpu && hub.dgpu.present)
                            Layout.fillWidth: true
                            implicitHeight: 54
                            radius: Tok.rRow
                            color: hub.wellFill
                            RowLayout {
                                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                spacing: 9
                                Rectangle {
                                    implicitWidth: 32; implicitHeight: 32; radius: 11
                                    color: Tok.alpha(hub.dgpu.awake ? Tok.accent : Tok.ok, Tok.light ? 0.14 : 0.22)
                                    Sym { anchors.centerIn: parent; text: hub.dgpu.awake ? "bolt" : "bedtime"; sz: 17; color: hub.dgpu.awake ? Tok.accent : Tok.ok }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 1
                                    IndText { text: "dGPU"; sz: 10; color: Tok.ink3 }
                                    IndText {
                                        text: (hub.dgpu.label || "") + (hub.dgpu.power ? (" · " + hub.dgpu.power) : "")
                                        sz: Tok.tData; mono: true; font.weight: Font.DemiBold; color: Tok.ink
                                        elide: Text.ElideRight; Layout.fillWidth: true
                                    }
                                }
                            }
                        }
                    }

                    // Interactive Fan Curve Quick Switcher (Quiet · Balanced · Max · Custom)
                    RowLayout {
                        visible: hub.fans.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        spacing: Tok.s2
                        IndText { text: "Fan curve"; sz: Tok.tLabel; color: Tok.ink3 }
                        Rectangle {
                            id: fanSegWrap
                            Layout.fillWidth: true
                            implicitHeight: 30; radius: 15
                            color: hub.wellFill
                            clip: true
                            GlideHighlight { id: fanSegGlide; fill: Tok.alpha(Tok.ink, Tok.light ? 0.06 : 0.10); rad: 12; z: 0 }
                            RowLayout {
                                anchors { fill: parent; margins: 3 }
                                spacing: 2; z: 1
                                Repeater {
                                    model: [
                                        { k: "quiet",  i: "volume_mute", l: "Quiet" },
                                        { k: "auto",   i: "toys_fan",    l: "Balanced" },
                                        { k: "max",    i: "bolt",        l: "Max" },
                                        { k: "custom", i: "tune",        l: "Custom" }
                                    ]
                                    delegate: Rectangle {
                                        id: fmBtn
                                        required property var modelData
                                        readonly property bool on: hub.fanMode === modelData.k
                                        Layout.fillWidth: true; Layout.fillHeight: true; radius: 12
                                        color: on ? Tok.primaryContainer : "transparent"
                                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                        Row {
                                            anchors.centerIn: parent; spacing: 4
                                            Sym { anchors.verticalCenter: parent.verticalCenter; text: modelData.i; sz: 13; color: fmBtn.on ? Tok.containerInk : Tok.ink3 }
                                            IndText { anchors.verticalCenter: parent.verticalCenter; text: modelData.l; sz: 11
                                                font.weight: fmBtn.on ? Font.DemiBold : Font.Medium; color: fmBtn.on ? Tok.containerInk : Tok.ink2 }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onEntered: if (!fmBtn.on) fanSegGlide.track(fmBtn)
                                            onExited: fanSegGlide.leave(fmBtn)
                                            onClicked: { fanSegGlide.reset(); hub.setFanMode(modelData.k) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- 2. Per-Core CPU & Scheduler ----
                Group {
                    title: "Per-core CPU"
                    icon: "developer_board"
                    iconTint: Tok.accent
                    note: hub.sched.scx ? hub.sched.scx : "EEVDF"
                    notePill: true

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tok.s2
                        IndText {
                            text: {
                                if (hub.hoveredCore >= 0 && hub.hoveredCore < hub.cores.length) {
                                    var c = hub.cores[hub.hoveredCore];
                                    return "Thread " + c.id + " · " + c.pct + "% · " + (c.mhz > 0 ? (c.mhz / 1000).toFixed(2) + " GHz" : "—");
                                }
                                var p = [];
                                if (hub.sched.driver) p.push(hub.sched.driver);
                                if (hub.sched.governor) p.push(hub.sched.governor);
                                if (hub.sched.epp) p.push("EPP " + hub.sched.epp);
                                return p.join(" · ");
                            }
                            sz: Tok.tLabel; mono: hub.hoveredCore >= 0
                            color: hub.hoveredCore >= 0 ? Tok.ink : Tok.ink3
                            Layout.fillWidth: true; elide: Text.ElideRight
                        }
                        IndText { text: hub.cores.length + " threads"; sz: Tok.tLabel; mono: true; color: Tok.ink3 }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 90
                        radius: Tok.rRow
                        color: hub.wellFill

                        RowLayout {
                            anchors { fill: parent; margins: 8 }
                            spacing: 4
                            Repeater {
                                model: hub.cores
                                delegate: Item {
                                    id: coreSlot
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true

                                    Rectangle {
                                        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: coreLbl.top; bottomMargin: 4 }
                                        radius: 4
                                        color: hub.hoveredCore === coreSlot.index ? Tok.alpha(Tok.accent, 0.14) : hub.track
                                        Rectangle {
                                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                            height: Math.max(2, parent.height * Math.max(0, Math.min(1, (coreSlot.modelData.pct || 0) / 100)))
                                            radius: 4
                                            color: hub.coreColor(coreSlot.modelData.pct || 0)
                                            Behavior on height { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                                        }
                                    }
                                    IndText {
                                        id: coreLbl
                                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                                        text: coreSlot.index; sz: 9; mono: true
                                        font.weight: hub.hoveredCore === coreSlot.index ? Font.Bold : Font.Normal
                                        color: hub.hoveredCore === coreSlot.index ? Tok.accent : Tok.ink3
                                    }
                                    MouseArea {
                                        anchors.fill: parent; hoverEnabled: true
                                        onEntered: hub.hoveredCore = coreSlot.index
                                        onExited: if (hub.hoveredCore === coreSlot.index) hub.hoveredCore = -1
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- 3. Disk I/O & Clickable Storage Mounts ----
                Group {
                    title: "Disk I/O"
                    icon: "hard_drive"
                    iconTint: hub.colTertiary
                    note: hub.disk.model ? hub.disk.model : (hub.disk.dev || "NVMe")
                    notePill: true

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tok.s2
                        IndText {
                            text: (hub.disk.iops || 0) + " IOPS · R " + hub.bytesFmt(hub.disk.read_total || 0) + " · W " + hub.bytesFmt(hub.disk.write_total || 0)
                            sz: Tok.tLabel; mono: true; color: Tok.ink3
                            Layout.fillWidth: true; elide: Text.ElideRight
                        }
                        LegendPill { label: "Read";  value: hub.rateFmt(hub.disk.read_bps || 0);  dotColor: hub.colPrimary }
                        LegendPill { label: "Write"; value: hub.rateFmt(hub.disk.write_bps || 0); dotColor: hub.colTertiary }
                    }

                    TraceWell {
                        series: [
                            { values: hub.diskWriteHist, color: hub.colTertiary },
                            { values: hub.diskReadHist,  color: hub.colPrimary }
                        ]
                        minVal: 0
                        maxVal: hub.diskPeak
                        topLabel: hub.rateFmt(hub.diskPeak)
                        midLabel: hub.rateFmt(hub.diskPeak / 2)
                        botLabel: "0"
                    }

                    Item {
                        visible: (hub.disk.mounts || []).length > 0
                        Layout.fillWidth: true; Layout.topMargin: 2
                        implicitHeight: mntCol.implicitHeight
                        GlideHighlight { id: mntGlide; fill: hub.wellFill; rad: Tok.rRow; z: 0 }
                        ColumnLayout {
                            id: mntCol
                            anchors { left: parent.left; right: parent.right; top: parent.top }
                            spacing: 2; z: 1
                            Repeater {
                                model: hub.disk.mounts || []
                                delegate: Item {
                                    id: mntRow
                                    required property var modelData
                                    Layout.fillWidth: true; implicitHeight: 28
                                    RowLayout {
                                        anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                                        spacing: Tok.s2
                                        Sym {
                                            text: modelData.mount === "/" ? "computer" : (modelData.mount.indexOf("boot") >= 0 ? "settings_applications" : "usb")
                                            sz: 14; color: hub.colTertiary
                                        }
                                        IndText { text: modelData.mount; sz: Tok.tData; mono: true; font.weight: Font.Medium; color: Tok.ink; Layout.preferredWidth: 56; elide: Text.ElideRight }
                                        ThinBar {
                                            amount: (modelData.pct || 0) / 100
                                            fill: modelData.pct >= 90 ? Tok.crit : (modelData.pct >= 78 ? Tok.warn : hub.colTertiary)
                                        }
                                        IndText {
                                            text: modelData.used_gib + " / " + modelData.total_gib + " GiB"
                                            sz: Tok.tLabel; mono: true; color: Tok.ink2
                                        }
                                        IndText {
                                            text: modelData.pct + "%"
                                            sz: Tok.tLabel; mono: true; color: Tok.ink3; Layout.preferredWidth: 30; horizontalAlignment: Text.AlignRight
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onEntered: mntGlide.track(mntRow)
                                        onExited: mntGlide.leave(mntRow)
                                        onClicked: Quickshell.execDetached(["sh", hub.filesScript, "--new-window", modelData.mount])
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- 4. Boot & Systemd Services ----
                Group {
                    title: "Boot & services"
                    icon: "rocket_launch"
                    iconTint: hub.failed.length > 0 ? Tok.crit : Tok.ok
                    note: hub.boot.total ? ("Boot " + hub.boot.total) : (hub.failed.length > 0 ? (hub.failed.length + " failed") : "Healthy")
                    notePill: true

                    IndText {
                        visible: !!(hub.boot.breakdown)
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        text: hub.boot.breakdown || ""
                        sz: Tok.tLabel; mono: true; color: Tok.ink3
                    }

                    ColumnLayout {
                        visible: (hub.boot.blame || []).length > 0
                        Layout.fillWidth: true; spacing: 3
                        Repeater {
                            model: hub.boot.blame || []
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true; spacing: Tok.s2
                                Sym { text: "schedule"; sz: 13; color: Tok.ink3 }
                                IndText { text: modelData.unit; sz: Tok.tLabel; mono: true; color: Tok.ink2; Layout.fillWidth: true; elide: Text.ElideRight }
                                IndText { text: modelData.time; sz: Tok.tLabel; mono: true; color: Tok.ink3 }
                            }
                        }
                    }

                    Rectangle { visible: (hub.boot.blame || []).length > 0; Layout.fillWidth: true; implicitHeight: 1; color: Tok.rule }

                    RowLayout {
                        visible: hub.failed.length === 0
                        Layout.fillWidth: true; spacing: 8
                        Sym { text: "verified"; sz: 15; color: Tok.ok }
                        IndText { text: "All system and user systemd services are healthy."; sz: Tok.tLabel; color: Tok.ink2 }
                    }

                    Repeater {
                        model: hub.failed
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true; implicitHeight: 36; radius: Tok.rRow
                            color: Tok.critWash
                            RowLayout {
                                anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                                spacing: 8
                                Sym { text: "error"; sz: 15; color: Tok.crit }
                                IndText { text: modelData.unit + " (" + modelData.scope + ")"; sz: Tok.tLabel; mono: true; color: Tok.ink; Layout.fillWidth: true; elide: Text.ElideRight }
                                Rectangle {
                                    implicitHeight: 22; implicitWidth: lgLbl.implicitWidth + 14; radius: 11
                                    color: lgMa.containsMouse ? Tok.podFill : Tok.pillBg
                                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                    IndText { id: lgLbl; anchors.centerIn: parent; text: "Logs"; sz: 10; color: Tok.ink2; font.weight: Font.Medium }
                                    MouseArea { id: lgMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: hub.openUnitLogs(modelData.unit, modelData.scope) }
                                }
                                Rectangle {
                                    implicitHeight: 22; implicitWidth: rsLbl.implicitWidth + 12; radius: 11
                                    color: rsMa.containsMouse ? Tok.crit : Tok.alpha(Tok.crit, 0.16)
                                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                    IndText { id: rsLbl; anchors.centerIn: parent; text: "Restart"; sz: 10; font.weight: Font.DemiBold; color: rsMa.containsMouse ? "white" : Tok.crit }
                                    MouseArea { id: rsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: hub.restartUnit(modelData.unit, modelData.scope) }
                                }
                            }
                        }
                    }
                }
            }

            // ================= RIGHT COLUMN (2/5): Network, Thermal Trace, Battery Ring, Memory =================
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: 2
                spacing: Tok.s4

                // ---- 1. Network & Live Traffic (click any IP/DNS to copy) ----
                Group {
                    title: "Network"
                    icon: "wifi"
                    iconTint: hub.colPrimary
                    note: hub.net.vpn ? ("VPN · " + hub.net.vpn) : (hub.net.iface || "Offline")
                    notePill: true

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tok.s2
                        LegendPill { label: "↓"; value: hub.rateFmt(hub.liveRx); dotColor: hub.colPrimary }
                        LegendPill { label: "↑"; value: hub.rateFmt(hub.liveTx); dotColor: hub.colSecondary }
                        Item { Layout.fillWidth: true }
                        IndText {
                            visible: (hub.net.rx_total || 0) > 0
                            text: hub.bytesFmt(hub.net.rx_total || 0) + " / " + hub.bytesFmt(hub.net.tx_total || 0)
                            sz: 10; mono: true; color: Tok.ink3
                        }
                    }

                    TraceWell {
                        series: [
                            { values: hub.netTxHist, color: hub.colSecondary },
                            { values: hub.netRxHist, color: hub.colPrimary }
                        ]
                        minVal: 0
                        maxVal: hub.netPeak
                        topLabel: hub.rateFmt(hub.netPeak)
                        midLabel: hub.rateFmt(hub.netPeak / 2)
                        botLabel: "0"
                    }

                    Item {
                        Layout.fillWidth: true
                        implicitHeight: netInfoCol.implicitHeight
                        GlideHighlight { id: netGlide; fill: hub.wellFill; rad: 8; z: 0 }
                        ColumnLayout {
                            id: netInfoCol
                            anchors { left: parent.left; right: parent.right; top: parent.top }
                            spacing: 2; z: 1
                            Repeater {
                                model: [
                                    { k: "wifi", i: "wifi",   l: "Wi-Fi",    v: hub.net.wifi_ssid ? (hub.net.wifi_ssid + (hub.net.wifi_freq ? " · " + hub.net.wifi_freq : "")) : "" },
                                    { k: "link", i: "speed",  l: "Link",     v: [hub.net.wifi_rate || "", hub.net.wifi_sig || ""].filter(Boolean).join(" · ") },
                                    { k: "ip",   i: "lan",    l: "Local IP", v: hub.net.ip || "—" },
                                    { k: "gw",   i: "router", l: "Gateway",  v: hub.net.gw || "—" },
                                    { k: "dns",  i: "dns",    l: "DNS",      v: hub.net.dns || "—" }
                                ]
                                delegate: Item {
                                    id: nRow
                                    required property var modelData
                                    visible: modelData.v !== ""
                                    Layout.fillWidth: true; implicitHeight: 26
                                    RowLayout {
                                        anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                                        spacing: 8
                                        Sym { text: modelData.i; sz: 15; color: Tok.accent }
                                        IndText { text: modelData.l; sz: Tok.tLabel; color: Tok.ink3; Layout.preferredWidth: 54 }
                                        IndText {
                                            text: hub.copiedKey === modelData.k ? "Copied!" : modelData.v
                                            sz: Tok.tData; mono: true
                                            color: hub.copiedKey === modelData.k ? Tok.ok : Tok.ink
                                            Layout.fillWidth: true; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onEntered: netGlide.track(nRow)
                                        onExited: netGlide.leave(nRow)
                                        onClicked: hub.copyNetVal(modelData.k, modelData.v)
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- 2. Thermal History ----
                Group {
                    title: "Thermal history"
                    icon: "show_chart"
                    iconTint: hub.colQuat
                    note: "Last minute"

                    RowLayout {
                        Layout.fillWidth: true; spacing: Tok.s2
                        IndText {
                            visible: hub.cpuTempHist.length < 3
                            text: "Sampling…"; sz: Tok.tLabel; color: Tok.ink3
                        }
                        Item { Layout.fillWidth: true }
                        LegendPill {
                            visible: (hub.sensors && hub.sensors.cpu_temp > 0)
                            label: "CPU"
                            value: ((hub.sensors && hub.sensors.cpu_temp) ? hub.sensors.cpu_temp : 0) + "°C"
                            dotColor: hub.colQuat
                        }
                        LegendPill {
                            visible: (hub.sensors && hub.sensors.gpu_temp > 0)
                            label: "GPU"
                            value: ((hub.sensors && hub.sensors.gpu_temp) ? hub.sensors.gpu_temp : 0) + "°C"
                            dotColor: hub.colPrimary
                        }
                    }

                    TraceWell {
                        series: [
                            { values: hub.gpuTempHist, color: hub.colPrimary },
                            { values: hub.cpuTempHist, color: hub.colQuat }
                        ]
                        minVal: 25
                        maxVal: 100
                        topLabel: "100°C"
                        midLabel: "62°C"
                        botLabel: "25°C"
                    }
                }

                // ---- 3. Battery Health with Visual Ring ----
                Group {
                    visible: !!(hub.bat && hub.bat.present)
                    title: "Battery health"
                    icon: "battery_charging_full"
                    iconTint: (hub.bat.health_pct || 100) < 70 ? Tok.warn : Tok.ok
                    note: hub.bat.health_pct ? (hub.bat.health_pct + "% of design") : ""
                    notePill: true

                    RowLayout {
                        Layout.fillWidth: true; spacing: Tok.s3
                        // Compact visual health ring
                        Item {
                            implicitWidth: 54; implicitHeight: 54
                            Canvas {
                                id: batRingCv
                                anchors.fill: parent
                                readonly property real pct: Number(hub.bat.health_pct) || 0
                                onPctChanged: requestPaint()
                                Connections { target: Tok; function onChanged() { batRingCv.requestPaint() } }
                                onPaint: {
                                    var c = getContext("2d");
                                    c.clearRect(0, 0, width, height);
                                    var cx = width / 2, cy = height / 2, r = 22;
                                    c.lineWidth = 5; c.lineCap = "round";
                                    c.beginPath(); c.arc(cx, cy, r, 0, Math.PI * 2);
                                    c.strokeStyle = hub.track; c.stroke();
                                    if (pct > 0) {
                                        c.beginPath();
                                        c.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.min(1, pct / 100));
                                        c.strokeStyle = pct < 70 ? Tok.warn : Tok.ok; c.stroke();
                                    }
                                }
                            }
                            IndText {
                                anchors.centerIn: parent
                                text: (hub.bat.health_pct || 0) + "%"
                                sz: 12; mono: true; font.weight: Font.Bold
                                color: (hub.bat.health_pct || 100) < 70 ? Tok.warn : Tok.ink
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            RowLayout {
                                Layout.fillWidth: true
                                IndText { text: hub.bat.model || "Laptop battery"; sz: Tok.tDense; font.weight: Font.DemiBold; color: Tok.ink; Layout.fillWidth: true }
                                IndText { text: (hub.bat.pct || 0) + "%"; sz: 18; mono: true; font.weight: Font.Bold; color: Tok.accent }
                            }
                            IndText {
                                text: [
                                    hub.bat.status || "",
                                    hub.bat.power_w > 0 ? (hub.bat.power_w + " W") : "",
                                    hub.bat.cycles > 0 ? (hub.bat.cycles + " cycles") : ""
                                ].filter(Boolean).join(" · ")
                                sz: Tok.tLabel; color: Tok.ink3
                            }
                            IndText {
                                text: (hub.bat.wh_full > 0 && hub.bat.wh_design > 0)
                                    ? ("Capacity " + hub.bat.wh_full + " / " + hub.bat.wh_design + " Wh") : ""
                                sz: Tok.tLabel; mono: true; color: Tok.ink2
                            }
                        }
                    }
                }

                // ---- 4. Memory & zram ----
                Group {
                    title: "Memory & zram"
                    icon: "memory"
                    iconTint: hub.colSecondary
                    note: (hub.zram && hub.zram.present && hub.zram.ratio > 0)
                        ? ("zram " + hub.zram.ratio + "×")
                        : ((hub.mem.used_gib || 0) + " / " + (hub.mem.total_gib || 0) + " GiB")
                    notePill: true

                    ColumnLayout {
                        visible: (hub.mem.total_gib || 0) > 0
                        Layout.fillWidth: true; spacing: 6
                        ClippingRectangle {
                            id: memTrack
                            Layout.fillWidth: true; implicitHeight: 8; radius: 4
                            color: hub.track
                            Row {
                                anchors.fill: parent
                                Rectangle {
                                    width: memTrack.width * Math.max(0, Math.min(1, (hub.mem.used_pct || 0) / 100))
                                    height: parent.height
                                    color: hub.colPrimary
                                    Behavior on width { NumberAnimation { duration: Tok.mBase; easing.type: Easing.OutCubic } }
                                }
                                Rectangle {
                                    width: memTrack.width * Math.max(0, Math.min(1, (hub.mem.cache_pct || 0) / 100))
                                    height: parent.height
                                    color: hub.colSecondary
                                    Behavior on width { NumberAnimation { duration: Tok.mBase; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: Tok.s2
                            Row { spacing: 5
                                Rectangle { width: 7; height: 7; radius: 3.5; color: hub.colPrimary; anchors.verticalCenter: parent.verticalCenter }
                                IndText { text: "Active " + (hub.mem.used_gib || 0) + "G"; sz: Tok.tLabel; mono: true; color: Tok.ink2 } }
                            Row { spacing: 5
                                Rectangle { width: 7; height: 7; radius: 3.5; color: hub.colSecondary; anchors.verticalCenter: parent.verticalCenter }
                                IndText { text: "Cache " + (hub.mem.cache_gib || 0) + "G"; sz: Tok.tLabel; mono: true; color: Tok.ink2 } }
                            Item { Layout.fillWidth: true }
                            IndText { text: "Free " + (hub.mem.free_gib || 0) + "G"; sz: Tok.tLabel; mono: true; color: Tok.ink3 }
                        }
                    }

                    Rectangle { visible: !!(hub.zram && hub.zram.present); Layout.fillWidth: true; implicitHeight: 1; color: Tok.rule }

                    ColumnLayout {
                        visible: !!(hub.zram && hub.zram.present)
                        Layout.fillWidth: true; spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
                            IndText { text: "zram pool"; sz: Tok.tLabel; color: Tok.ink3; Layout.fillWidth: true }
                            IndText { text: (hub.zram.algo || "zstd") + " · " + (hub.zram.disk_gib || 0) + " GiB"; sz: Tok.tData; mono: true; color: Tok.ink }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            IndText { text: "Compressed"; sz: Tok.tLabel; color: Tok.ink3; Layout.fillWidth: true }
                            IndText {
                                text: (hub.zram.orig_mib || 0) + " MiB → " + (hub.zram.comp_mib || 0) + " MiB"
                                sz: Tok.tData; mono: true; color: Tok.ink
                            }
                        }
                    }
                }
            }
        }

        // Subtle right-edge scroll thumb when needed
        Rectangle {
            visible: scroll.contentHeight > scroll.height
            anchors.right: parent.right
            anchors.rightMargin: 1
            width: 3; radius: 1.5
            color: Tok.alpha(Tok.ink, scroll.moving ? 0.34 : 0.16)
            height: Math.max(24, scroll.height * (scroll.height / Math.max(1, scroll.contentHeight)))
            y: (scroll.height - height) * (scroll.contentY / Math.max(1, scroll.contentHeight - scroll.height))
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
        }
    }
}
