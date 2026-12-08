// sea-shell — Tok v2 Wi-Fi, VPN & Share QR dropdown.
import QtQuick
import Quickshell
import Quickshell.Io

Column {
    id: wf
    property var shellRoot: null
    property bool shown: false
    property bool expanded: false
    property bool qrOpen: false
    property var qrInfo: null
    property int qrNonce: 0
    spacing: 8

    readonly property string qrScript: Qt.resolvedUrl("sea-wifi-qr.sh").toString().replace("file://", "")

    onShownChanged: {
        if (!shown) {
            qrOpen = false;
            if (shellRoot && shellRoot.openPop !== "wifi") shellRoot.wifiCancelDraft();
        }
    }

    function toggleQr() {
        if (qrOpen) { qrOpen = false; return; }
        qrOpen = true;
        qrProc.running = false;
        qrProc.running = true;
    }

    Process {
        id: qrProc
        command: ["sh", wf.qrScript]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    wf.qrInfo = JSON.parse(text.trim() || "{}");
                    wf.qrNonce++;
                } catch (e) {
                    wf.qrInfo = { ok: false, err: "QR unavailable" };
                }
            }
        }
    }

    DropHeader {
        icon: (shellRoot && shellRoot.wifiOn) ? "wifi" : "wifi_off"
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        title: "Wi-Fi"
        status: !shellRoot ? ""
            : shellRoot.wifiBusy ? "Connecting to " + shellRoot.wifiConnectingTo + "…"
            : shellRoot.wifiOn ? "Connected to " + shellRoot.ssid : "Choose a network"
        tone: !shellRoot ? "neutral" : shellRoot.wifiBusy ? "accent" : shellRoot.wifiOn ? "ok" : "neutral"
        actionIcon: "refresh"
        actionBusy: !!(shellRoot && shellRoot.wifiScanning)
        onAction: if (shellRoot) shellRoot.wifiRescan(true)
    }

    // ---- Share Wi-Fi QR action pill when connected ----
    Rectangle {
        visible: !!(shellRoot && shellRoot.wifiOn)
        width: parent.width; height: 32; radius: 16
        color: wf.qrOpen ? Tok.accent : (qrm.containsMouse ? Tok.pillBg : Tok.wellFill)
        Behavior on color { ColorAnimation { duration: Tok.mFast } }
        Row {
            anchors.centerIn: parent; spacing: 6
            Sym { anchors.verticalCenter: parent.verticalCenter; text: "qr_code_2"; sz: 15; color: wf.qrOpen ? Tok.accentInk : Tok.accent }
            Text { anchors.verticalCenter: parent.verticalCenter; text: wf.qrOpen ? "Hide Wi-Fi QR" : "Share Wi-Fi via QR"; color: wf.qrOpen ? Tok.accentInk : Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium }
        }
        MouseArea { id: qrm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: wf.toggleQr() }
    }

    // ---- Scannable Wi-Fi Join QR card ----
    Rectangle {
        visible: wf.qrOpen
        width: parent.width; implicitHeight: qrCol.implicitHeight + 20
        radius: Tok.rPod; color: Tok.primaryContainer
        Column {
            id: qrCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
            spacing: 8
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                text: (wf.qrInfo && wf.qrInfo.ok) ? ("Scan to join " + wf.qrInfo.ssid) : ((wf.qrInfo && wf.qrInfo.err) || "Generating QR…")
                color: Tok.containerInk; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold
            }
            Rectangle {
                visible: !!(wf.qrInfo && wf.qrInfo.ok && wf.qrInfo.qr)
                anchors.horizontalCenter: parent.horizontalCenter
                width: 164; height: 164; radius: Tok.rRow; color: "#ffffff"; clip: true
                Image {
                    anchors.fill: parent; anchors.margins: 6
                    source: (wf.qrInfo && wf.qrInfo.qr) ? (Tok.fileUrl(wf.qrInfo.qr) + "?" + wf.qrNonce) : ""
                    fillMode: Image.PreserveAspectFit; cache: false
                }
            }
        }
    }

    WifiJoinCard {
        width: parent.width
        visible: !!(shellRoot && shellRoot.wifiPwFor.length > 0)
        ssid: shellRoot ? shellRoot.wifiPwFor : ""
        draft: shellRoot ? shellRoot.wifiDraft : ""
        busy: !!(shellRoot && shellRoot.wifiJoining)
        enterprise: !!(shellRoot && shellRoot.wifiPwEnterprise)
        identityDraft: shellRoot ? shellRoot.wifiIdentity : ""
        message: shellRoot ? shellRoot.wifiJoinMessage : ""
        failed: !!(shellRoot && shellRoot.wifiJoinFailed)
        surface: Tok.primaryContainer; ink: Tok.ink; muted: Tok.ink2
        accent: Tok.accent; accentInk: Tok.accentInk; danger: Tok.crit
        fontFamily: Tok.sans; rounding: Tok.rPod
        onEdited: value => { if (shellRoot) shellRoot.wifiDraft = value }
        onIdentityEdited: value => { if (shellRoot) shellRoot.wifiIdentity = value }
        onSubmitted: value => { if (shellRoot) shellRoot.wifiJoin(shellRoot.wifiPwFor, value) }
        onCancelled: { if (shellRoot) shellRoot.wifiCancelDraft() }
    }

    // ---- Networks pod ----
    Column {
        width: parent.width; spacing: 4
        DropSection {
            text: (shellRoot && shellRoot.wifiScanning) ? "Scanning…" : "Networks"
            note: (shellRoot && shellRoot.wifiList.length) ? shellRoot.wifiList.length + "" : ""
        }
        Rectangle {
            width: parent.width
            implicitHeight: netCol.implicitHeight + 8
            radius: Tok.rPod; color: Tok.wellFill
            Item {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 4; rightMargin: 4 }
                height: netCol.implicitHeight
                GlideHighlight { id: wifiGlide; fill: Tok.podFill; rad: Tok.rRow }
                Column {
                    id: netCol
                    width: parent.width
                    spacing: 3
                    Repeater {
                        model: !shellRoot ? [] : (wf.expanded ? shellRoot.wifiList : shellRoot.wifiList.slice(0, 4))
                        delegate: DropRow {
                            id: netRow
                            required property var modelData
                            glide: wifiGlide
                            readonly property bool asking: !!(shellRoot && shellRoot.wifiPwFor === netRow.modelData.ssid)
                            readonly property bool joining: !!(shellRoot && shellRoot.wifiConnectingTo === netRow.modelData.ssid)
                            readonly property bool saved: !!(shellRoot && shellRoot.wifiSaved.indexOf(netRow.modelData.ssid) >= 0)
                            readonly property string secLbl: shellRoot ? shellRoot.wifiSecLabel(netRow.modelData.sec) : ""
                            icon: netRow.joining ? "wifi"
                                : netRow.modelData.signal > 66 ? "signal_wifi_4_bar" : netRow.modelData.signal > 33 ? "network_wifi_3_bar" : "network_wifi_1_bar"
                            label: netRow.modelData.ssid
                            current: !!netRow.modelData.active || netRow.asking
                            busy: netRow.joining
                            value: netRow.modelData.signal + "%"
                            chip: netRow.joining ? "Joining"
                                : (netRow.secLbl === "OPEN" || netRow.secLbl === "WEP") ? netRow.secLbl
                                : netRow.modelData.active ? ""
                                : netRow.saved ? "Saved" : netRow.secLbl
                            chipTone: netRow.joining ? "accent"
                                : (netRow.secLbl === "OPEN" || netRow.secLbl === "WEP") ? "warn"
                                : netRow.saved ? "accent" : "neutral"
                            hoverIcon: netRow.saved ? "delete" : ""
                            hoverTone: "crit"
                            onClicked: {
                                if (!shellRoot || netRow.modelData.active || netRow.joining) return;
                                if (netRow.asking) shellRoot.wifiCancelDraft();
                                else shellRoot.wifiConnect(netRow.modelData.ssid, netRow.modelData.secure);
                            }
                            onHoverAction: if (shellRoot) shellRoot.wifiForget(netRow.modelData.ssid)
                        }
                    }
                    Text {
                        visible: !!(shellRoot && shellRoot.wifiList.length === 0)
                        width: parent.width; horizontalAlignment: Text.AlignHCenter; topPadding: 10; bottomPadding: 10
                        text: (shellRoot && shellRoot.wifiScanning) ? "Scanning…" : "No networks in range"
                        color: Tok.ink3; font.pixelSize: 12; font.family: Tok.sans
                    }
                }
            }
        }
        Rectangle {
            visible: !!(shellRoot && shellRoot.wifiList.length > 4)
            width: parent.width; height: 28; radius: 14
            color: moreWifi.containsMouse ? Tok.wellFill : "transparent"
            Text {
                anchors.centerIn: parent
                text: wf.expanded ? "Show fewer networks" : "Show all networks"
                color: Tok.ink2; font.family: Tok.sans; font.pixelSize: 12; font.weight: Font.Medium
            }
            MouseArea { id: moreWifi; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: wf.expanded = !wf.expanded }
        }
    }

    // ---- VPN & WARP pod ----
    Column {
        width: parent.width; spacing: 4
        DropSection { text: "Privacy & VPN" }
        Rectangle {
            width: parent.width; implicitHeight: vpnCol.implicitHeight + 12
            radius: Tok.rPod; color: Tok.wellFill
            Column {
                id: vpnCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                spacing: 6
                Item {
                    width: parent.width; height: 32
                    Row {
                        anchors { verticalCenter: parent.verticalCenter; left: parent.left }
                        spacing: 8
                        Rectangle {
                            width: 26; height: 26; radius: 9; anchors.verticalCenter: parent.verticalCenter
                            color: (shellRoot && shellRoot.warpConnected) ? Tok.okWash : Tok.podFill
                            Sym { anchors.centerIn: parent; text: "security"; sz: 15; color: (shellRoot && shellRoot.warpConnected) ? Tok.ok : Tok.ink2 }
                        }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Cloudflare WARP"; color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium }
                    }
                    IndToggle {
                        anchors { verticalCenter: parent.verticalCenter; right: parent.right }
                        on: !!(shellRoot && shellRoot.warpConnected)
                        onToggled: if (shellRoot) shellRoot.warpToggle()
                    }
                }
                Flow {
                    visible: !!(shellRoot && shellRoot.warpConnected)
                    width: parent.width; spacing: 5
                    Repeater {
                        model: ["warp", "doh", "warp+doh", "tunnel_only"]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool cur: !!(shellRoot && shellRoot.warpMode === modelData)
                            height: 22; radius: 11; width: modeTxt.implicitWidth + 14
                            color: cur ? Tok.ok : (modeMa.containsMouse ? Tok.podFill : Tok.alpha(Tok.ink, 0.05))
                            Text { id: modeTxt; anchors.centerIn: parent; text: modelData; color: cur ? "#ffffff" : Tok.ink2; font.pixelSize: 10; font.family: Tok.sans; font.weight: cur ? Font.Bold : Font.Normal }
                            MouseArea { id: modeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.warpSetMode(modelData) }
                        }
                    }
                }
                Repeater {
                    model: shellRoot ? shellRoot.vpnList : []
                    delegate: Item {
                        required property var modelData
                        readonly property bool connecting: modelData.state === "activating" || (shellRoot && shellRoot.vpnActionName === modelData.name)
                        readonly property bool failed: !!(shellRoot && shellRoot.vpnFailedName === modelData.name)
                        width: parent.width; height: 34
                        Row {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            spacing: 8
                            Rectangle {
                                width: 26; height: 26; radius: 9; anchors.verticalCenter: parent.verticalCenter
                                color: modelData.active ? Tok.pillBg : Tok.podFill
                                Sym { anchors.centerIn: parent; text: "vpn_key"; sz: 14; color: modelData.active ? Tok.accent : (failed ? Tok.crit : Tok.ink2) }
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter; spacing: 0
                                Text { text: modelData.name; color: failed ? Tok.crit : Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: modelData.active ? Font.DemiBold : Font.Medium; elide: Text.ElideRight }
                                Text {
                                    visible: connecting || failed || modelData.active
                                    text: connecting ? "Connecting…" : (failed ? "Failed" : "Connected")
                                    color: connecting ? Tok.ink2 : (failed ? Tok.crit : Tok.ok)
                                    font.pixelSize: 10; font.family: Tok.sans
                                }
                            }
                        }
                        IndToggle {
                            anchors { verticalCenter: parent.verticalCenter; right: parent.right }
                            on: !!modelData.active
                            onToggled: if (shellRoot && !connecting) shellRoot.vpnToggle(modelData.name)
                        }
                    }
                }
            }
        }
    }
}
