// sea-shell — Tok v2 Battery, Power & Hybrid dGPU Wake Monitor dropdown.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

Column {
    id: bd
    property var shellRoot: null
    property bool charging: false
    property int pct: 0
    property bool active: false
    spacing: 8

    readonly property string dgpuScript: Qt.resolvedUrl("sea-dgpu.py").toString().replace("file://", "")
    property var dgpuInfo: ({ ok: false, has_dgpu: false, gpu: {}, holders: [], charge_limit: { supported: false } })

    function refreshDgpu() { if (!dgpuProc.running) dgpuProc.running = true; }
    onActiveChanged: if (active) refreshDgpu()
    Component.onCompleted: if (active) refreshDgpu()

    Process {
        id: dgpuProc
        command: ["python3", bd.dgpuScript]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j && j.ok) bd.dgpuInfo = j;
                } catch (e) {}
            }
        }
    }

    function setChargeLimit(lim) {
        Quickshell.execDetached(["python3", bd.dgpuScript, "--limit", "" + lim]);
        limitRefresh.restart();
    }
    Timer { id: limitRefresh; interval: 350; onTriggered: bd.refreshDgpu() }

    function span(sec) {
        if (!(sec > 0)) return "";
        var h = Math.floor(sec / 3600), m = Math.round((sec % 3600) / 60);
        return h > 0 ? h + " h " + m + " min" : m + " min";
    }
    readonly property var dev: UPower.displayDevice
    readonly property string eta: !dev ? "" : bd.charging
        ? (dev.timeToFull > 0 ? "Full in " + span(dev.timeToFull) : "")
        : (dev.timeToEmpty > 0 ? span(dev.timeToEmpty) + " left" : "")
    readonly property color batAccent: bd.charging ? Tok.ok : bd.pct <= 15 ? Tok.crit : bd.pct <= 30 ? Tok.warn : Tok.accent

    // ---- Material You × sea-shell Battery Hero Card ----
    Rectangle {
        width: parent.width; height: 90
        radius: Tok.rPod; color: Tok.primaryContainer; clip: true
        TideWave {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 36; bottomRadius: Tok.rPod
            color1: Tok.alpha(bd.batAccent, 0.14); color2: Tok.alpha(Tok.seaTone, 0.10)
            level: 0.48; amp: 3.5; phase: 0.7
        }
        Row {
            anchors { fill: parent; margins: 13 }
            spacing: 14
            BatteryRing {
                anchors.verticalCenter: parent.verticalCenter
                width: 60; height: 60; stroke: 6
                ink: Tok.ink; track: Tok.track; well: Tok.podFill
                value: bd.pct; icon: "laptop_chromebook"; charging: bd.charging; tint: bd.batAccent
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 74; spacing: 4
                Row {
                    spacing: 8
                    Text {
                        text: bd.pct + "%"
                        color: Tok.containerInk; font.family: Tok.sans; font.pixelSize: 26; font.weight: Font.Bold
                        font.features: { "tnum": 1 }
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: stLbl.implicitWidth + 14; height: 21; radius: 10.5
                        color: Tok.podFill
                        Text {
                            id: stLbl; anchors.centerIn: parent
                            text: bd.charging ? (bd.pct >= 100 ? "Full" : "Charging") : "On battery"
                            color: bd.batAccent; font.family: Tok.sans; font.pixelSize: 10; font.weight: Font.Bold
                        }
                    }
                }
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: bd.eta || (bd.charging ? "Plugged in" : "Discharging")
                    color: Tok.alpha(Tok.containerInk, 0.78); font.family: Tok.sans; font.pixelSize: 12
                }
            }
        }
    }

    // ---- Power profiles pod ----
    Column {
        width: parent.width; spacing: 4
        DropSection { text: "Power profile" }
        Rectangle {
            width: parent.width; implicitHeight: profCol.implicitHeight + 8
            radius: Tok.rPod; color: Tok.wellFill
            Column {
                id: profCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 4; rightMargin: 4 }
                spacing: 3
                Repeater {
                    model: [
                        { k: "performance", i: "speed",   l: "Performance", d: "Fastest, fans and battery work harder" },
                        { k: "balanced",    i: "balance", l: "Balanced",    d: "The everyday default" },
                        { k: "power-saver", i: "eco",     l: "Power saver", d: "Slower, quieter, longer on battery" }
                    ]
                    delegate: DropRow {
                        required property var modelData
                        icon: modelData.i; label: modelData.l; sub: modelData.d
                        current: !!(shellRoot && shellRoot.powerProfile === modelData.k)
                        onClicked: if (shellRoot) shellRoot.setProfile(modelData.k)
                    }
                }
                DropRow {
                    icon: "auto_awesome"
                    label: "Auto battery saver"
                    sub: "Power saver + 60 Hz on battery"
                    current: !!(shellRoot && shellRoot.cfgAutoPowerBattery)
                    chip: (shellRoot && shellRoot.cfgAutoPowerBattery) ? "ON" : "OFF"
                    chipTone: (shellRoot && shellRoot.cfgAutoPowerBattery) ? "accent" : "neutral"
                    onClicked: if (shellRoot) shellRoot.toggleAutoPowerBattery()
                }
            }
        }
    }

    // ---- Hybrid dGPU wake monitor ----
    readonly property bool hasDgpu: !!(bd.dgpuInfo && bd.dgpuInfo.has_dgpu)
    readonly property string dgpuState: (bd.dgpuInfo && bd.dgpuInfo.gpu && bd.dgpuInfo.gpu.runtime_status) || "unknown"
    readonly property bool dgpuAwake: bd.dgpuState === "active"
    readonly property var dgpuHolders: (bd.dgpuInfo && bd.dgpuInfo.holders) || []

    Column {
        visible: bd.hasDgpu
        width: parent.width; spacing: 4
        DropSection {
            text: ((bd.dgpuInfo && bd.dgpuInfo.gpu && bd.dgpuInfo.gpu.vendor) || "dGPU") + " power"
            note: bd.dgpuAwake ? "Awake" : (bd.dgpuState === "suspended" ? "Sleeping · 0 W" : bd.dgpuState)
        }
        Rectangle {
            width: parent.width; implicitHeight: dgpuCol.implicitHeight + 18
            radius: Tok.rPod
            color: bd.dgpuAwake ? Tok.warnWash : Tok.okWash
            Column {
                id: dgpuCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 11; rightMargin: 11 }
                spacing: 6
                Row {
                    width: parent.width; spacing: 7
                    Rectangle { width: 8; height: 8; radius: 4; anchors.verticalCenter: parent.verticalCenter; color: bd.dgpuAwake ? Tok.warn : Tok.ok }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: bd.dgpuAwake
                            ? (bd.dgpuHolders.length > 0 ? "Kept awake by " + bd.dgpuHolders.length + (bd.dgpuHolders.length === 1 ? " app" : " apps") : "Active")
                            : "Suspended (saving battery)"
                        color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold
                    }
                }
                Flow {
                    visible: bd.dgpuAwake && bd.dgpuHolders.length > 0
                    width: parent.width; spacing: 5
                    Repeater {
                        model: bd.dgpuHolders
                        delegate: Rectangle {
                            required property var modelData
                            implicitHeight: 22; implicitWidth: hTxt.implicitWidth + 14; radius: 11
                            color: Tok.podFill
                            Text {
                                id: hTxt; anchors.centerIn: parent
                                text: modelData.name + (modelData.count > 1 ? " ×" + modelData.count : "")
                                color: Tok.ink2; font.pixelSize: 10; font.family: Tok.mono
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- Charge limit ----
    readonly property var chLim: (bd.dgpuInfo && bd.dgpuInfo.charge_limit) || ({ supported: false })
    Column {
        visible: !!bd.chLim.supported
        width: parent.width; spacing: 4
        DropSection { text: "Charge limit"; note: bd.chLim.limit > 0 ? bd.chLim.limit + "%" : "" }
        Rectangle {
            width: parent.width; height: 38; radius: Tok.rPod; color: Tok.wellFill
            Row {
                anchors.fill: parent; anchors.margins: 4; spacing: 4
                Repeater {
                    model: [60, 80, 100]
                    delegate: Rectangle {
                        required property int modelData
                        readonly property bool cur: bd.chLim.limit === modelData
                        width: (parent.width - 8) / 3; height: parent.height; radius: cur ? 13 : Tok.rRow
                        color: cur ? Tok.accent : (clMa.containsMouse ? Tok.podFill : "transparent")
                        Text {
                            anchors.centerIn: parent; text: modelData + "%"
                            color: cur ? Tok.accentInk : Tok.ink2
                            font.pixelSize: 12; font.family: Tok.sans; font.weight: cur ? Font.Bold : Font.Medium; font.features: { "tnum": 1 }
                        }
                        MouseArea {
                            id: clMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            enabled: !!bd.chLim.writable; onClicked: bd.setChargeLimit(modelData)
                        }
                    }
                }
            }
        }
    }

    // ---- Battery wear health ----
    Rectangle {
        visible: !!(shellRoot && shellRoot.batHealth >= 0)
        width: parent.width; implicitHeight: hRow.height + 8
        radius: Tok.rPod; color: Tok.wellFill
        DropRow {
            id: hRow
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 4; rightMargin: 4 }
            icon: "battery_profile"
            label: (shellRoot ? shellRoot.batHealth : 0) + "% original capacity"
            sub: (shellRoot && shellRoot.batCycles >= 0) ? shellRoot.batCycles + " charge cycles" : "Battery health"
            chip: !shellRoot ? "" : (shellRoot.batHealth >= 80 ? "Good" : (shellRoot.batHealth >= 60 ? "Worn" : "Low"))
            chipTone: !shellRoot ? "neutral" : (shellRoot.batHealth >= 80 ? "ok" : (shellRoot.batHealth >= 60 ? "warn" : "crit"))
            onClicked: if (shellRoot) { shellRoot.openPop = ""; shellRoot.openSettings(6) }
        }
    }
}
