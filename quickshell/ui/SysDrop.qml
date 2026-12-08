// sea-shell — System Monitor dropdown (Tok v2 Material You × sea-shell).
import QtQuick

Column {
    id: sd
    property var shellRoot: null
    spacing: 10

    readonly property real cpuU: shellRoot ? Math.max(0, Math.min(100, Number(shellRoot.cpuUsage) || 0)) : 0
    readonly property real cpuT: shellRoot ? (Number(shellRoot.cpuTemp) || 0) : 0
    readonly property real ramP: shellRoot ? Math.max(0, Math.min(100, Number(shellRoot.memPct) || 0)) : 0
    readonly property real ramU: shellRoot ? (Number(shellRoot.memUsed) || 0) : 0
    readonly property real ramTot: shellRoot ? (Number(shellRoot.memTotal) || 0) : 0
    readonly property bool hasGpu: !!(shellRoot && shellRoot.hasGpu)
    readonly property real gpuU: shellRoot ? Math.max(0, Math.min(100, Number(shellRoot.gpuUsage) || 0)) : 0
    readonly property real gpuT: shellRoot ? (Number(shellRoot.gpuTemp) || 0) : 0
    readonly property real vramU: shellRoot ? (Number(shellRoot.gpuMemUsed) || 0) : 0
    readonly property real vramTot: shellRoot ? (Number(shellRoot.gpuMemTotal) || 0) : 0
    readonly property real gpuW: shellRoot ? (Number(shellRoot.gpuPower) || 0) : 0

    function loadColor(v) {
        return v >= 90 ? Tok.crit : (v >= 70 ? Tok.warn : Tok.accent);
    }

    DropHeader {
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        icon: "monitoring"
        title: "System"
        status: sd.hasGpu && shellRoot && shellRoot.gpuName ? shellRoot.gpuName : "Live telemetry"
        tone: sd.cpuU >= 90 ? "crit" : (sd.cpuU >= 70 ? "warn" : "accent")
        value: sd.cpuT > 0 ? (Math.round(sd.cpuT) + "°C") : ""
    }

    // ---- Radial dial row (CPU · RAM · GPU) matching Desktop System widget ----
    Row {
        width: parent.width; spacing: 8
        readonly property int nCols: sd.hasGpu ? 3 : 2
        readonly property real tileW: (width - (nCols - 1) * 8) / nCols

        Repeater {
            model: sd.hasGpu
                ? [ { k: "CPU", v: sd.cpuU, col: sd.loadColor(sd.cpuU) },
                    { k: "RAM", v: sd.ramP, col: Tok.accent },
                    { k: "GPU", v: sd.gpuU, col: sd.loadColor(sd.gpuU) } ]
                : [ { k: "CPU", v: sd.cpuU, col: sd.loadColor(sd.cpuU) },
                    { k: "RAM", v: sd.ramP, col: Tok.accent } ]
            delegate: Rectangle {
                required property var modelData
                width: parent.tileW; height: 92; radius: Tok.rPod; color: Tok.wellFill
                BatteryRing {
                    anchors.centerIn: parent
                    width: 68; height: 68
                    value: modelData.v
                    tint: modelData.col
                    track: Tok.track
                    stroke: 6
                    Column {
                        anchors.centerIn: parent; spacing: 0
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Math.round(modelData.v) + "%"
                            color: Tok.ink; font.family: Tok.mono; font.pixelSize: 13; font.weight: Font.Bold
                            font.features: ({ "tnum": 1 })
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.k
                            color: Tok.ink3; font.family: Tok.sans; font.pixelSize: 9; font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }
    }

    // ---- Detailed metric bars pod ----
    Rectangle {
        width: parent.width; height: barsCol.implicitHeight + 20; radius: Tok.rPod; color: Tok.wellFill
        Column {
            id: barsCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12; topMargin: 10; bottomMargin: 10 }
            spacing: 10

            // CPU
            Column {
                width: parent.width; spacing: 5
                Item {
                    width: parent.width; height: 15
                    Text { anchors.left: parent.left; text: "Processor"; color: Tok.ink2; font.family: Tok.sans; font.pixelSize: 11; font.weight: Font.Medium }
                    Text { anchors.right: parent.right; text: Math.round(sd.cpuU) + "%" + (sd.cpuT > 0 ? (" · " + Math.round(sd.cpuT) + "°C") : ""); color: Tok.ink; font.family: Tok.mono; font.pixelSize: 11; font.weight: Font.DemiBold; font.features: ({ "tnum": 1 }) }
                }
                Rectangle {
                    width: parent.width; height: 7; radius: 3.5; color: Tok.track
                    Rectangle { width: parent.width * (sd.cpuU / 100); height: parent.height; radius: 3.5; color: sd.loadColor(sd.cpuU); Behavior on width { NumberAnimation { duration: 240 } } }
                }
            }

            // RAM
            Column {
                width: parent.width; spacing: 5
                Item {
                    width: parent.width; height: 15
                    Text { anchors.left: parent.left; text: "Memory"; color: Tok.ink2; font.family: Tok.sans; font.pixelSize: 11; font.weight: Font.Medium }
                    Text { anchors.right: parent.right; text: sd.ramU.toFixed(1) + " / " + sd.ramTot.toFixed(1) + " GB"; color: Tok.ink; font.family: Tok.mono; font.pixelSize: 11; font.weight: Font.DemiBold; font.features: ({ "tnum": 1 }) }
                }
                Rectangle {
                    width: parent.width; height: 7; radius: 3.5; color: Tok.track
                    Rectangle { width: parent.width * (sd.ramP / 100); height: parent.height; radius: 3.5; color: Tok.accent; Behavior on width { NumberAnimation { duration: 240 } } }
                }
            }

            // GPU & VRAM (only when discrete GPU present)
            Column {
                visible: sd.hasGpu
                width: parent.width; spacing: 10
                Rectangle { width: parent.width; height: 1; color: Tok.hairline }
                Column {
                    width: parent.width; spacing: 5
                    Item {
                        width: parent.width; height: 15
                        Text { anchors.left: parent.left; text: "Graphics"; color: Tok.ink2; font.family: Tok.sans; font.pixelSize: 11; font.weight: Font.Medium }
                        Text { anchors.right: parent.right; text: Math.round(sd.gpuU) + "%" + (sd.gpuT > 0 ? (" · " + Math.round(sd.gpuT) + "°C") : ""); color: Tok.ink; font.family: Tok.mono; font.pixelSize: 11; font.weight: Font.DemiBold; font.features: ({ "tnum": 1 }) }
                    }
                    Rectangle {
                        width: parent.width; height: 7; radius: 3.5; color: Tok.track
                        Rectangle { width: parent.width * (sd.gpuU / 100); height: parent.height; radius: 3.5; color: sd.loadColor(sd.gpuU); Behavior on width { NumberAnimation { duration: 240 } } }
                    }
                }
                Column {
                    visible: sd.vramTot > 0
                    width: parent.width; spacing: 5
                    Item {
                        width: parent.width; height: 15
                        Text { anchors.left: parent.left; text: "VRAM"; color: Tok.ink2; font.family: Tok.sans; font.pixelSize: 11; font.weight: Font.Medium }
                        Text { anchors.right: parent.right; text: sd.vramU.toFixed(1) + " / " + sd.vramTot.toFixed(1) + " GB"; color: Tok.ink; font.family: Tok.mono; font.pixelSize: 11; font.weight: Font.DemiBold; font.features: ({ "tnum": 1 }) }
                    }
                    Rectangle {
                        width: parent.width; height: 7; radius: 3.5; color: Tok.track
                        Rectangle { width: parent.width * (sd.vramTot > 0 ? Math.min(1, sd.vramU / sd.vramTot) : 0); height: parent.height; radius: 3.5; color: Tok.seaTone; Behavior on width { NumberAnimation { duration: 240 } } }
                    }
                }
                Item {
                    visible: sd.gpuW > 0
                    width: parent.width; height: 16
                    Text { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "GPU power draw"; color: Tok.ink3; font.family: Tok.sans; font.pixelSize: 11 }
                    Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: sd.gpuW.toFixed(1) + " W"; color: Tok.ink; font.family: Tok.mono; font.pixelSize: 11; font.weight: Font.DemiBold; font.features: ({ "tnum": 1 }) }
                }
            }
        }
    }
}
