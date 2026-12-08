// sea-shell — Tok v2 Bluetooth dropdown.
import QtQuick

Column {
    id: bt
    property var shellRoot: null
    spacing: 8

    readonly property bool on: !!(shellRoot && shellRoot.btAdapter && shellRoot.btAdapter.enabled)
    readonly property var linked: shellRoot ? shellRoot.btDevices.filter(d => d.connected) : []
    readonly property var paired: shellRoot ? shellRoot.btDevices.filter(d => d.paired || d.bonded || d.connected) : []
    readonly property var nearby: shellRoot ? shellRoot.btDevices.filter(d => !(d.paired || d.bonded || d.connected)) : []

    DropHeader {
        icon: bt.on ? "bluetooth" : "bluetooth_disabled"
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        title: "Bluetooth"
        status: !bt.on ? "Off"
              : bt.linked.length === 1 ? "Connected to " + shellRoot.btName(bt.linked[0])
              : bt.linked.length > 1 ? bt.linked.length + " devices connected"
              : (shellRoot && shellRoot.btAdapter && shellRoot.btAdapter.discovering) ? "Searching for devices…" : "On · nothing connected"
        tone: bt.linked.length ? "ok" : "neutral"
        actionIcon: bt.on ? ((shellRoot && shellRoot.btAdapter && shellRoot.btAdapter.discovering) ? "sync" : "search") : ""
        actionBusy: bt.on && !!(shellRoot && shellRoot.btAdapter && shellRoot.btAdapter.discovering)
        onAction: if (shellRoot && shellRoot.btAdapter) shellRoot.btAdapter.discovering = !shellRoot.btAdapter.discovering
        hasSwitch: !!(shellRoot && shellRoot.btAdapter)
        switchOn: bt.on
        onSwitched: v => { if (shellRoot && shellRoot.btAdapter) shellRoot.btAdapter.enabled = v }
    }

    Column {
        visible: bt.on && bt.paired.length > 0
        width: parent.width; spacing: 4
        DropSection { text: "My devices"; note: bt.paired.length + "" }
        Rectangle {
            width: parent.width; implicitHeight: pCol.implicitHeight + 8
            radius: Tok.rPod; color: Tok.wellFill
            Item {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 4; rightMargin: 4 }
                height: pCol.implicitHeight
                GlideHighlight { id: btPGlide; fill: Tok.podFill; rad: Tok.rRow }
                Column {
                    id: pCol
                    width: parent.width
                    spacing: 3
                    Repeater {
                        model: bt.on ? bt.paired : []
                        delegate: DropRow {
                            required property var modelData
                            glide: btPGlide
                            icon: shellRoot ? shellRoot.btIcon(modelData) : "bluetooth"
                            label: shellRoot ? shellRoot.btName(modelData) : ""
                            sub: modelData.connected ? "Connected" : "Paired"
                            current: modelData.connected
                            busy: modelData.pairing || modelData.state === 2
                            value: modelData.batteryAvailable ? Math.round((modelData.battery || 0) * 100) + "%" : ""
                            hoverIcon: modelData.connected ? "link_off" : ""
                            onClicked: modelData.connected ? null : modelData.connect()
                            onHoverAction: modelData.disconnect()
                        }
                    }
                }
            }
        }
    }

    Column {
        visible: bt.on && bt.nearby.length > 0
        width: parent.width; spacing: 4
        DropSection {
            text: "Nearby"
            note: (shellRoot && shellRoot.btAdapter && shellRoot.btAdapter.discovering) ? "Searching" : ""
        }
        Rectangle {
            width: parent.width; implicitHeight: nCol.implicitHeight + 8
            radius: Tok.rPod; color: Tok.wellFill
            Item {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 4; rightMargin: 4 }
                height: nCol.implicitHeight
                GlideHighlight { id: btNGlide; fill: Tok.podFill; rad: Tok.rRow }
                Column {
                    id: nCol
                    width: parent.width
                    spacing: 3
                    Repeater {
                        model: bt.on ? bt.nearby.slice(0, 6) : []
                        delegate: DropRow {
                            required property var modelData
                            glide: btNGlide
                            icon: shellRoot ? shellRoot.btIcon(modelData) : "bluetooth"
                            label: shellRoot ? shellRoot.btName(modelData) : ""
                            busy: modelData.pairing
                            chip: modelData.pairing ? "Pairing" : "Pair"
                            chipTone: modelData.pairing ? "accent" : "neutral"
                            onClicked: modelData.pair()
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        visible: !bt.on || (shellRoot && shellRoot.btDevices.length === 0)
        width: parent.width; height: 54; radius: Tok.rPod; color: Tok.wellFill
        Text {
            anchors.centerIn: parent; width: parent.width - 24; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
            text: !bt.on ? "Turn Bluetooth on to see your devices."
                : (shellRoot && shellRoot.btAdapter && shellRoot.btAdapter.discovering) ? "Searching for nearby devices…"
                : "No devices yet. Tap search to discover."
            color: Tok.ink3; font.pixelSize: 12; font.family: Tok.sans
        }
    }
}
