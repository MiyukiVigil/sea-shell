// Settings → Phone Link (sea-link v2: Cloudflare E2EE Relay + Zero-Copy Rust Screen Cast).
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

ColumnLayout {
    id: pg
    property int tabIdx: 14
    visible: root.tab === 14
    Layout.fillWidth: true
    spacing: 14

    property var snap: ({
        daemon: "checking",
        relay_url: "https://sea-relay.miyukivigil.workers.dev",
        relay_connected: false,
        relay_rtt_ms: 0,
        cast_port: 17170,
        pairing: { active: false, code: "", qr_uri: "", qr_png: "", expires_at_ms: 0 },
        devices: [],
        last_error: ""
    })
    property int qrTick: 0
    property int castMaxDim: 1280
    property int castFps: 60
    property bool castHevc: true
    property bool castAudio: false
    property string actionMsg: ""
    property string ringingDevId: ""
    property string otaUrl: ""
    property int otaTick: 0
    readonly property string otaQrPng: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/sea-link-apk.png"
    Timer { id: pgRingReset; interval: 15000; onTriggered: pg.ringingDevId = "" }

    // Live zero-hang NDJSON stream from `sea-link-ctl watch`
    Process {
        id: watchProc
        command: ["sea-link-ctl", "watch"]
        running: pg.visible
        stdout: SplitParser {
            onRead: data => {
                try {
                    var j = JSON.parse(data.trim());
                    if (j && j.daemon) {
                        var oldCode = (pg.snap && pg.snap.pairing) ? pg.snap.pairing.code : "";
                        pg.snap = j;
                        if (j.pairing && j.pairing.code && j.pairing.code !== oldCode) {
                            pg.qrTick++;
                        }
                    }
                } catch (e) {}
            }
        }
    }

    // Fallback poll if daemon restarts
    Timer {
        interval: 2500
        repeat: true
        running: pg.visible && !watchProc.running
        onTriggered: {
            watchProc.running = true;
            if (!statusProc.running) statusProc.running = true;
        }
    }

    Process {
        id: statusProc
        command: ["sea-link-ctl", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var r = JSON.parse(this.text.trim() || "{}");
                    if (r && r.ok && r.snapshot) pg.snap = r.snapshot;
                } catch (e) {}
            }
        }
    }

    Process {
        id: cmdProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var r = JSON.parse(this.text.trim() || "{}");
                    if (r && r.snapshot) {
                        pg.snap = r.snapshot;
                        pg.qrTick++;
                    }
                    if (r && r.message) {
                        pg.actionMsg = r.message;
                        if (r.message.indexOf("http://") === 0) {
                            pg.otaUrl = r.message;
                            pg.otaTick++;
                        }
                    }
                    else if (r && r.error) pg.actionMsg = r.error;
                } catch (e) {}
            }
        }
    }

    function runCtl(args) {
        if (cmdProc.running) return;
        cmdProc.command = ["sea-link-ctl"].concat(args);
        cmdProc.running = true;
    }

    function launchCast(deviceId) {
        var args = [
            Quickshell.env("HOME") + "/.local/bin/sea-cast-view",
            "--device", deviceId,
            "--max-dim", String(pg.castMaxDim),
            "--fps", String(pg.castFps),
            "--bitrate", String(pg.castMaxDim >= 1920 ? 12000 : 8000)
        ];
        if (pg.castHevc) args.push("--hevc");
        if (pg.castAudio) args.push("--audio");
        Quickshell.execDetached(args);
        pg.actionMsg = "Launched zero-copy Rust viewer for " + deviceId;
    }

    MacHeaderCard {
        icon: "devices"
        badgeColor: "#32ADE6"
        title: "Phone Link · Sea Link v2"
        description: "Always-on Cloudflare E2EE Relay (works on 5G, Wi-Fi, or USB), instant PC controls with ACKs, Sea Guard pool sync, and zero-copy GPU Rust screen casting."
    }

    // ---- Cloudflare Relay Status & Pairing Card (Pure Tok v2) ----
    Section { title: "Cloudflare Relay & Pairing"; icon: "cloud_done" }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: pairCardCol.implicitHeight + 32
        radius: Tok.rPod
        color: root.cardFill

        ColumnLayout {
            id: pairCardCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "Connect an Android Phone"
                        color: Tok.ink; font.pixelSize: Tok.tBody; font.weight: 700; font.family: Tok.sans
                    }
                    Text {
                        text: pg.snap.relay_connected
                              ? ("Cloudflare E2EE Relay connected" + (pg.snap.relay_rtt_ms > 0 ? (" · " + pg.snap.relay_rtt_ms + "ms") : "") + " · AES-256-GCM")
                              : (pg.snap.last_error || "Connecting to Cloudflare Relay…")
                        color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.mono
                        elide: Text.ElideRight; Layout.fillWidth: true
                    }
                }

                // Semantic relay status pill
                Rectangle {
                    radius: Tok.rSmall
                    color: pg.snap.relay_connected ? Tok.okWash : Tok.warnWash
                    implicitHeight: 24; implicitWidth: relayPillRow.implicitWidth + 16
                    RowLayout {
                        id: relayPillRow; anchors.centerIn: parent; spacing: 5
                        Rectangle { width: 6; height: 6; radius: 3; color: pg.snap.relay_connected ? Tok.ok : Tok.warn }
                        Text {
                            text: pg.snap.relay_connected ? "Online" : "Connecting"
                            color: pg.snap.relay_connected ? Tok.ok : Tok.warn
                            font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.sans
                        }
                    }
                }

                // Pair / Cancel button
                Rectangle {
                    radius: Tok.r
                    color: (pg.snap.pairing && pg.snap.pairing.active) ? Tok.wellFill : Tok.accent
                    implicitHeight: 34; implicitWidth: pairBtnRow.implicitWidth + 24
                    RowLayout {
                        id: pairBtnRow; anchors.centerIn: parent; spacing: 6
                        Sym {
                            text: (pg.snap.pairing && pg.snap.pairing.active) ? "close" : "qr_code_2"
                            sz: 16
                            color: (pg.snap.pairing && pg.snap.pairing.active) ? Tok.ink : Tok.accentInk
                        }
                        Text {
                            text: (pg.snap.pairing && pg.snap.pairing.active) ? "Cancel" : "Pair Phone"
                            color: (pg.snap.pairing && pg.snap.pairing.active) ? Tok.ink : Tok.accentInk
                            font.pixelSize: Tok.tData; font.weight: 600; font.family: Tok.sans
                        }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (pg.snap.pairing && pg.snap.pairing.active) pg.runCtl(["pair-cancel"]);
                            else pg.runCtl(["pair-start"]);
                        }
                    }
                }
            }

            // Active Pairing Box: QR Code + Big 6-Character Fallback Code
            Rectangle {
                visible: pg.snap.pairing && pg.snap.pairing.active
                Layout.fillWidth: true
                implicitHeight: qrRow.implicitHeight + 28
                radius: Tok.rRow
                color: Tok.wellFill

                RowLayout {
                    id: qrRow
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                    spacing: 18

                    Rectangle {
                        width: 148; height: 148; radius: Tok.rRow; color: "#ffffff"
                        Image {
                            anchors.fill: parent; anchors.margins: 8
                            source: (pg.snap.pairing && pg.snap.pairing.qr_png)
                                    ? ("file://" + pg.snap.pairing.qr_png + "?t=" + pg.qrTick)
                                    : ""
                            fillMode: Image.PreserveAspectFit
                            cache: false
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 8
                        Text {
                            text: "Scan QR or enter 6-character code in Sea Link"
                            color: Tok.ink; font.pixelSize: Tok.tDense; font.weight: 600; font.family: Tok.sans
                            wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }
                        Rectangle {
                            radius: Tok.r
                            color: Tok.pillBg
                            implicitHeight: 46; implicitWidth: codeTxt.implicitWidth + 32
                            Text {
                                id: codeTxt; anchors.centerIn: parent
                                text: (pg.snap.pairing && pg.snap.pairing.code) ? pg.snap.pairing.code : "------"
                                color: Tok.accent
                                font.pixelSize: 24; font.weight: 700; font.family: Tok.mono; font.letterSpacing: 5
                            }
                        }
                        Text {
                            text: "Works over 5G, Wi-Fi, or USB · Expires in 2 minutes"
                            color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.sans
                        }
                    }
                }
            }

            Text {
                visible: pg.actionMsg.length > 0
                text: pg.actionMsg
                color: Tok.accent; font.pixelSize: Tok.tLabel; font.family: Tok.mono
            }
        }
    }

    // ---- Paired Devices (live reactive list) ----
    Section { title: "Paired Phones"; icon: "smartphone" }

    Rectangle {
        visible: !pg.snap.devices || pg.snap.devices.length === 0
        Layout.fillWidth: true
        implicitHeight: 68
        radius: Tok.rPod
        color: root.cardFill
        ColumnLayout {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 16; rightMargin: 16 }
            spacing: 2
            Text { text: "No phones paired with Sea Link v2 yet"; color: Tok.ink2; font.pixelSize: Tok.tDense; font.weight: 600; font.family: Tok.sans }
            Text { text: "Click 'Pair Phone' above and scan the QR or type the 6-character code in the Sea Link Android app."; color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.sans; wrapMode: Text.WordWrap; Layout.fillWidth: true }
        }
    }

    Repeater {
        model: pg.snap.devices || []
        delegate: Rectangle {
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: devCol.implicitHeight + 28
            radius: Tok.rPod
            color: root.cardFill

            ColumnLayout {
                id: devCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    Sym { text: "smartphone"; sz: 22; color: modelData.online ? Tok.accent : Tok.ink3 }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 1
                        Text {
                            Layout.fillWidth: true; elide: Text.ElideRight
                            text: modelData.device_name || modelData.device_id
                            color: Tok.ink; font.pixelSize: Tok.tBody; font.weight: 700; font.family: Tok.sans
                        }
                        Text {
                            Layout.fillWidth: true; elide: Text.ElideRight
                            text: (modelData.online ? "Online" : "Offline")
                                  + (modelData.battery >= 0 ? (" · " + modelData.battery + "%" + (modelData.charging ? " ⚡" : "")) : "")
                                  + (modelData.network ? (" · " + modelData.network) : "")
                            color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.mono
                        }
                    }

                    // Cast button
                    Rectangle {
                        radius: Tok.r; color: modelData.online ? Tok.accent : Tok.wellFill
                        implicitHeight: 32; implicitWidth: castBtnTxt.implicitWidth + 24
                        Text {
                            id: castBtnTxt; anchors.centerIn: parent
                            text: "Cast Screen"
                            color: modelData.online ? Tok.accentInk : Tok.ink3
                            font.pixelSize: Tok.tData; font.weight: 600; font.family: Tok.sans
                        }
                        MouseArea {
                            anchors.fill: parent; enabled: modelData.online; cursorShape: Qt.PointingHandCursor
                            onClicked: pg.launchCast(modelData.device_id)
                        }
                    }

                    // Ring / Stop toggle button
                    Rectangle {
                        readonly property bool isRinging: pg.ringingDevId === modelData.device_id
                        radius: Tok.r; color: isRinging ? Tok.crit : Tok.wellFill
                        implicitHeight: 32; implicitWidth: ringTxt.implicitWidth + 20
                        Text {
                            id: ringTxt; anchors.centerIn: parent
                            text: parent.isRinging ? "Stop Ring" : "Ring"
                            color: parent.isRinging ? "#ffffff" : Tok.ink2
                            font.pixelSize: Tok.tData; font.weight: parent.isRinging ? 600 : 400; font.family: Tok.sans
                        }
                        MouseArea {
                            anchors.fill: parent; enabled: modelData.online; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (pg.ringingDevId === modelData.device_id) {
                                    pg.ringingDevId = "";
                                    pgRingReset.stop();
                                    pg.runCtl(["ring", modelData.device_id, "stop"]);
                                } else {
                                    pg.ringingDevId = modelData.device_id;
                                    pgRingReset.restart();
                                    pg.runCtl(["ring", modelData.device_id, "start"]);
                                }
                            }
                        }
                    }

                    // Unpair button
                    Rectangle {
                        radius: Tok.r; color: Tok.critWash
                        implicitHeight: 32; implicitWidth: rmTxt.implicitWidth + 18
                        Text { id: rmTxt; anchors.centerIn: parent; text: "Remove"; color: Tok.crit; font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.sans }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: pg.runCtl(["unpair", modelData.device_id])
                        }
                    }
                }
            }
        }
    }

    // ---- Zero-Copy Rust Screen Cast Preferences ----
    Section { title: "Zero-Copy Rust Screen Cast"; icon: "cast" }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: castPrefCol.implicitHeight + 28
        radius: Tok.rPod
        color: root.cardFill

        ColumnLayout {
            id: castPrefCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 12

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Text { text: "Resolution"; color: Tok.ink; font.pixelSize: Tok.tDense; font.family: Tok.sans; Layout.fillWidth: true }
                Repeater {
                    model: [{ l: "720p", v: 960 }, { l: "1080p", v: 1280 }, { l: "Native", v: 1920 }]
                    delegate: Chip {
                        required property var modelData
                        label: modelData.l; on: pg.castMaxDim === modelData.v
                        onPicked: pg.castMaxDim = modelData.v
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Tok.hairline }

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Text { text: "Frame rate"; color: Tok.ink; font.pixelSize: Tok.tDense; font.family: Tok.sans; Layout.fillWidth: true }
                Repeater {
                    model: [60, 90]
                    delegate: Chip {
                        required property var modelData
                        label: modelData + " fps"; on: pg.castFps === modelData
                        onPicked: pg.castFps = modelData
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Tok.hairline }

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Text { text: "Hardware codec"; color: Tok.ink; font.pixelSize: Tok.tDense; font.family: Tok.sans; Layout.fillWidth: true }
                Chip { label: "HEVC (H.265)"; on: pg.castHevc; onPicked: pg.castHevc = true }
                Chip { label: "H.264"; on: !pg.castHevc; onPicked: pg.castHevc = false }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Tok.hairline }

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Text { text: "Forward phone audio"; color: Tok.ink; font.pixelSize: Tok.tDense; font.family: Tok.sans; Layout.fillWidth: true }
                Chip { label: pg.castAudio ? "On" : "Off"; on: pg.castAudio; onPicked: pg.castAudio = !pg.castAudio }
            }
        }
    }

    // ---- Android App Installer & Wireless OTA Updater ----
    Section { title: "Android App · Install & Update"; icon: "system_update" }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: apkCol.implicitHeight + 28
        radius: Tok.rPod
        color: root.cardFill
        clip: true

        ColumnLayout {
            id: apkCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 12

            Text {
                text: "Install or update the Sea Link Android app directly from sea-shell — over USB (adb) or wirelessly over Wi-Fi OTA (pushes a 1-tap download link straight to your phones)."
                color: Tok.ink2; font.pixelSize: Tok.tLabel; font.family: Tok.sans; wrapMode: Text.WordWrap; Layout.fillWidth: true
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                // Push via USB (adb)
                Rectangle {
                    radius: Tok.r; color: Tok.accent
                    implicitHeight: 34; implicitWidth: usbBtnRow.implicitWidth + 22
                    RowLayout {
                        id: usbBtnRow; anchors.centerIn: parent; spacing: 6
                        Sym { text: "usb"; sz: 16; color: Tok.accentInk }
                        Text { text: "Install via USB"; color: Tok.accentInk; font.pixelSize: Tok.tData; font.weight: 600; font.family: Tok.sans }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { pg.actionMsg = "Installing APK to connected USB phone(s)…"; pg.runCtl(["push-apk-usb"]) }
                    }
                }

                // Wireless OTA Push to Paired Phones
                Rectangle {
                    radius: Tok.r; color: Tok.primaryContainer
                    implicitHeight: 34; implicitWidth: otaBtnRow.implicitWidth + 22
                    RowLayout {
                        id: otaBtnRow; anchors.centerIn: parent; spacing: 6
                        Sym { text: "wifi_tethering"; sz: 16; color: Tok.containerInk }
                        Text { text: "Push Wireless OTA"; color: Tok.containerInk; font.pixelSize: Tok.tData; font.weight: 600; font.family: Tok.sans }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { pg.actionMsg = "Starting wireless OTA server & pushing link to phones…"; pg.runCtl(["serve-apk-ota", "--push"]) }
                    }
                }

                // Show QR only (for new phone)
                Rectangle {
                    radius: Tok.r; color: Tok.wellFill
                    implicitHeight: 34; implicitWidth: qrOtaTxt.implicitWidth + 20
                    Text { id: qrOtaTxt; anchors.centerIn: parent; text: "APK QR"; color: Tok.ink2; font.pixelSize: Tok.tData; font.family: Tok.sans }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: pg.runCtl(["serve-apk-ota"])
                    }
                }

                Item { Layout.fillWidth: true }
            }

            // Wireless OTA QR & Link pod
            Rectangle {
                visible: pg.otaUrl.length > 0
                Layout.fillWidth: true
                implicitHeight: otaRow.implicitHeight + 24
                radius: Tok.rRow
                color: Tok.wellFill

                RowLayout {
                    id: otaRow
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: 14
                    Rectangle {
                        width: 112; height: 112; radius: Tok.rSmall; color: "#ffffff"
                        Image {
                            anchors.fill: parent; anchors.margins: 6
                            source: "file://" + pg.otaQrPng + "?t=" + pg.otaTick
                            fillMode: Image.PreserveAspectFit; cache: false
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 4
                        Text { text: "Wireless OTA APK Ready (3 min)"; color: Tok.ink; font.pixelSize: Tok.tDense; font.weight: 600; font.family: Tok.sans }
                        Text { text: pg.otaUrl; color: Tok.accent; font.pixelSize: Tok.tLabel; font.family: Tok.mono; wrapMode: Text.WrapAnywhere; Layout.fillWidth: true }
                        Text { text: "Scan with any Android phone camera on your Wi-Fi to download & install Sea Link."; color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.sans; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                    }
                }
            }
        }
    }
}
