// sea-shell — Native Rust Phone Link dropdown (sea-phone) · Tok v2 Material You × sea-shell.
import QtQuick
import Quickshell.Widgets

Column {
    id: pd
    property var shellRoot: null
    spacing: 10

    readonly property var snap: (shellRoot && shellRoot.phoneSnap) ? shellRoot.phoneSnap : ({})
    readonly property var devices: (shellRoot && shellRoot.phoneDevices) ? shellRoot.phoneDevices : []
    readonly property var linkDevices: (shellRoot && shellRoot.linkDevices) ? shellRoot.linkDevices : []
    readonly property var dev: shellRoot ? shellRoot.phoneDev : null
    readonly property bool lanOnline: !!(shellRoot && shellRoot.phoneActive)
    readonly property bool linkOnline: !!(shellRoot && shellRoot.linkActive)
    readonly property bool online: !!(shellRoot && shellRoot.phoneLinkActive)
    readonly property var notifs: (shellRoot && shellRoot.phoneNotifs) ? shellRoot.phoneNotifs : []
    readonly property var call: (shellRoot && shellRoot.phoneCall) ? shellRoot.phoneCall : null
    readonly property var hubItems: (pd.snap && pd.snap.hub_items) ? pd.snap.hub_items : []

    property bool smsOpen: false
    property string replyOpenId: ""

    function devIcon(d) {
        if (!d) return "phonelink_off";
        return d.type === "phone" ? "smartphone"
            : (d.type === "tablet" ? "tablet_android" : "devices");
    }
    function statusLine(d) {
        if (shellRoot && shellRoot.phoneLinkActive)
            return shellRoot.phoneLinkSub || "Connected";
        if (d && d.is_paired && !d.is_reachable)
            return "Offline · open app on phone";
        if (pd.linkDevices.length > 0)
            return "Offline";
        if (!d) return "No phone paired yet";
        var parts = ["Connected"];
        if (d.network) parts.push(d.network);
        if (d.mirroring) parts.push("Mirroring");
        return parts.join(" · ");
    }

    // ---- Header ----
    DropHeader {
        icon: (shellRoot && shellRoot.phoneLinkIcon) ? shellRoot.phoneLinkIcon : pd.devIcon(pd.dev)
        title: (shellRoot && shellRoot.phoneLinkName) ? shellRoot.phoneLinkName : (pd.dev ? (pd.dev.name || "Phone Link") : "Phone Link")
        status: pd.statusLine(pd.dev)
        tone: pd.online ? ((shellRoot && shellRoot.phoneLinkBattery >= 0 && shellRoot.phoneLinkBattery <= 15 && !shellRoot.phoneLinkCharging) ? "warn" : "ok") : "neutral"
        value: (pd.online && shellRoot && shellRoot.phoneLinkBattery >= 0)
            ? (shellRoot.phoneLinkBattery + "%" + (shellRoot.phoneLinkCharging ? " ⚡" : ""))
            : ""
        actionIcon: "settings"
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        onAction: if (shellRoot) { shellRoot.openPop = ""; shellRoot.openSettings(14) }
    }

    // ---- Sea Link peers (Cloudflare relay) when LAN sea-phone is quiet ----
    Rectangle {
        visible: pd.linkDevices.length > 0
        width: parent.width
        height: linkCol.implicitHeight + 16
        radius: Tok.rPod
        color: Tok.wellFill
        Column {
            id: linkCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
            spacing: 6
            Text {
                text: "Sea Link"
                color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.DemiBold
            }
            Repeater {
                model: pd.linkDevices
                delegate: DropRow {
                    required property var modelData
                    width: linkCol.width
                    icon: modelData.online
                        ? ((modelData.device_type === "tablet") ? "tablet_android" : "smartphone")
                        : "phonelink_off"
                    label: modelData.device_name || "Phone"
                    sub: modelData.online
                        ? ((modelData.network || modelData.transport || "Online") + (modelData.charging ? " · Charging" : ""))
                        : "Offline"
                    value: (modelData.online && modelData.battery >= 0) ? (modelData.battery + "%") : ""
                    tone: modelData.online ? "ok" : "neutral"
                    onClicked: if (shellRoot) { shellRoot.openPop = ""; shellRoot.openSettings(14) }
                }
            }
        }
    }

    // ---- Device Switcher (when > 1 device) ----
    Flow {
        visible: pd.devices.length > 1
        width: parent.width; spacing: 6
        Repeater {
            model: pd.devices
            delegate: Rectangle {
                required property var modelData
                readonly property bool sel: !!(pd.dev && pd.dev.id === modelData.id)
                width: dRow.implicitWidth + 18; height: 28; radius: 14
                color: sel ? Tok.primaryContainer : (dMa.containsMouse ? Tok.podFill : Tok.wellFill)
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                Row {
                    id: dRow; anchors.centerIn: parent; spacing: 6
                    Rectangle {
                        width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter
                        color: modelData.is_reachable ? Tok.ok : Tok.ink3
                    }
                    Text {
                        text: modelData.name || "Phone"
                        color: sel ? Tok.containerInk : Tok.ink2
                        font.pixelSize: 11; font.family: Tok.sans; font.weight: sel ? Font.DemiBold : Font.Medium
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                MouseArea {
                    id: dMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: if (shellRoot) shellRoot.phoneSel = modelData.id
                }
            }
        }
    }

    // ---- Incoming / Active Call Banner ----
    Rectangle {
        visible: pd.call !== null
        width: parent.width
        height: callCol.implicitHeight + 22
        radius: Tok.rPod
        color: Tok.alpha(Tok.ok, Tok.light ? 0.14 : 0.18)
        Column {
            id: callCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 11 }
            spacing: 9
            Row {
                width: parent.width; spacing: 10
                Rectangle {
                    width: 34; height: 34; radius: 11; color: Tok.alpha(Tok.ok, 0.22)
                    anchors.verticalCenter: parent.verticalCenter
                    Sym { anchors.centerIn: parent; text: "call"; sz: 18; color: Tok.ok }
                }
                Column {
                    width: parent.width - 44; spacing: 1; anchors.verticalCenter: parent.verticalCenter
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: pd.call ? (pd.call.caller || pd.call.number || "Incoming call") : ""
                        color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: Font.DemiBold
                    }
                    Text {
                        text: pd.call ? (pd.call.state === "ringing" ? "Incoming call" : pd.call.state) : ""
                        color: Tok.ok; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium
                    }
                }
            }
            Row {
                width: parent.width; spacing: 8
                Rectangle {
                    width: (parent.width - 8) / 2; height: 32; radius: 16
                    color: silMa.containsMouse ? Tok.podFill : Tok.wellFill
                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                    Text { anchors.centerIn: parent; text: "Silence"; color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold }
                    MouseArea {
                        id: silMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: if (shellRoot && pd.call) shellRoot.phoneRun(["--device", pd.call.device_id, "--call-action", "silence"])
                    }
                }
                Rectangle {
                    width: (parent.width - 8) / 2; height: 32; radius: 16
                    color: decMa.containsMouse ? Tok.crit : Tok.alpha(Tok.crit, 0.20)
                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                    Text { anchors.centerIn: parent; text: "Decline"; color: decMa.containsMouse ? "#ffffff" : Tok.crit; font.pixelSize: 11; font.family: Tok.sans; font.bold: true }
                    MouseArea {
                        id: decMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: if (shellRoot && pd.call) shellRoot.phoneRun(["--device", pd.call.device_id, "--call-action", "decline"])
                    }
                }
            }
        }
    }

    // ---- Primary CTA Row: Screen Mirror + Sea Files ----
    Row {
        visible: pd.online
        width: parent.width; spacing: 8

        Rectangle {
            width: parent.width - 114; height: 42; radius: 21
            color: mirMa.containsMouse ? Tok.accent : Tok.primaryContainer
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            Row {
                anchors.centerIn: parent; spacing: 7
                Sym {
                    text: "screen_share"; sz: 18
                    color: mirMa.containsMouse ? Tok.accentInk : Tok.containerInk
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: (pd.dev && pd.dev.mirroring) ? "Mirror (Live)" : "Screen Mirror"
                    color: mirMa.containsMouse ? Tok.accentInk : Tok.containerInk
                    font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            MouseArea {
                id: mirMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: if (shellRoot && pd.dev) { shellRoot.openPop = ""; shellRoot.phoneMirror(pd.dev.id) }
            }
        }

        Rectangle {
            width: 106; height: 42; radius: 21
            color: fmMa.containsMouse ? Tok.podFill : Tok.wellFill
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            Row {
                anchors.centerIn: parent; spacing: 5
                Sym { text: "folder_open"; sz: 16; color: Tok.accent; anchors.verticalCenter: parent.verticalCenter }
                Text { text: "Sea Files"; color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
            }
            MouseArea {
                id: fmMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: if (shellRoot) { shellRoot.openPop = ""; shellRoot.phoneRun(["--open-files"]) }
            }
        }
    }

    // ---- Quick Actions Grid (borderless tonal pods) ----
    Grid {
        id: actGrid
        visible: pd.online
        width: parent.width
        columns: 3; columnSpacing: 6; rowSpacing: 6
        readonly property real cw: (width - columnSpacing * 2) / 3

        Repeater {
            model: [
                { k: "ring",  i: "ring_volume",         l: "Ring" },
                { k: "clip",  i: "content_paste_go",    l: "Clipboard" },
                { k: "cimg",  i: "add_photo_alternate", l: "Push Image" },
                { k: "file",  i: "upload_file",         l: "Send Files" },
                { k: "hub",   i: "photo_library",       l: "Open Hub" },
                { k: "sms",   i: "sms",                 l: "Quick SMS" }
            ]
            delegate: Rectangle {
                required property var modelData
                readonly property bool activeChip: modelData.k === "sms" && pd.smsOpen
                width: actGrid.cw; height: 50; radius: activeChip ? 25 : Tok.rPod
                color: activeChip ? Tok.primaryContainer : (aMa.containsMouse ? Tok.podFill : Tok.wellFill)
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                Behavior on radius { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }
                Column {
                    anchors.centerIn: parent; spacing: 3
                    Sym { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.i; sz: 17; color: activeChip ? Tok.containerInk : (aMa.containsMouse ? Tok.ink : Tok.ink2) }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.l; color: activeChip ? Tok.containerInk : Tok.ink2; font.pixelSize: 10; font.family: Tok.sans; font.weight: activeChip ? Font.DemiBold : Font.Medium }
                }
                MouseArea {
                    id: aMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!shellRoot || !pd.dev) return;
                        var id = pd.dev.id;
                        if (modelData.k === "ring") shellRoot.phoneRun(["--device", id, "--ring"]);
                        else if (modelData.k === "clip") shellRoot.phoneRun(["--device", id, "--send-clipboard"]);
                        else if (modelData.k === "cimg") shellRoot.phoneRun(["--device", id, "--send-clipboard-image"]);
                        else if (modelData.k === "file") { shellRoot.openPop = ""; shellRoot.phoneRun(["--send-file-pick", id]); }
                        else if (modelData.k === "hub") { shellRoot.openPop = ""; shellRoot.phoneMirror(id); }
                        else if (modelData.k === "sms") pd.smsOpen = !pd.smsOpen;
                    }
                }
            }
        }
    }

    // ---- Sea Hub Live Media Strip ----
    Rectangle {
        visible: pd.online && pd.hubItems.length > 0
        width: parent.width; height: hubCol.implicitHeight + 18
        radius: Tok.rPod; color: Tok.wellFill
        Column {
            id: hubCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10; topMargin: 9; bottomMargin: 9 }
            spacing: 7
            Row {
                width: parent.width
                Text {
                    width: parent.width - 64
                    text: "Sea Hub · Recent media"
                    color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: "Open ›"
                    color: Tok.accent; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold
                    anchors.verticalCenter: parent.verticalCenter
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: if (shellRoot && pd.dev) { shellRoot.openPop = ""; shellRoot.phoneMirror(pd.dev.id) }
                    }
                }
            }
            Row {
                width: parent.width; spacing: 6
                readonly property real tw: (width - 18) / 4
                Repeater {
                    model: pd.hubItems.slice(0, 4)
                    delegate: ClippingRectangle {
                        required property var modelData
                        width: parent.tw; height: parent.tw; radius: 10
                        color: Tok.podFill
                        Image {
                            anchors.fill: parent
                            visible: !!(modelData.thumb_path && modelData.thumb_path !== "")
                            source: (modelData.thumb_path && modelData.thumb_path !== "") ? ("file://" + modelData.thumb_path) : ""
                            fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false
                        }
                        Sym {
                            anchors.centerIn: parent
                            visible: !(modelData.thumb_path && modelData.thumb_path !== "")
                            text: "description"; sz: 20; color: Tok.ink3
                        }
                        MouseArea {
                            id: hubMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: if (shellRoot && pd.dev) { shellRoot.openPop = ""; shellRoot.phoneMirror(pd.dev.id) }
                        }
                    }
                }
            }
        }
    }

    // ---- Inline Quick SMS Composer ----
    Rectangle {
        visible: pd.online && pd.smsOpen
        width: parent.width
        height: smsCol.implicitHeight + 20
        radius: Tok.rPod; color: Tok.wellFill
        Column {
            id: smsCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
            spacing: 7
            Rectangle {
                width: parent.width; height: 32; radius: 10; color: Tok.podFill
                TextInput {
                    id: smsTo
                    anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; clip: true
                    Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "Phone number…"; color: Tok.ink3; font: parent.font; visible: smsTo.text === "" }
                }
            }
            Row {
                width: parent.width; spacing: 6
                Rectangle {
                    width: parent.width - 62; height: 32; radius: 10; color: Tok.podFill
                    TextInput {
                        id: smsBody
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        verticalAlignment: TextInput.AlignVCenter
                        color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; clip: true
                        onAccepted: sendSmsBtn.fire()
                        Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "Message…"; color: Tok.ink3; font: parent.font; visible: smsBody.text === "" }
                    }
                }
                Rectangle {
                    id: sendSmsBtn
                    function fire() {
                        if (!shellRoot || !pd.dev || smsTo.text.trim() === "" || smsBody.text.trim() === "") return;
                        shellRoot.phoneRun(["--device", pd.dev.id, "--sms-to", smsTo.text.trim(), "--sms-body", smsBody.text.trim()]);
                        smsBody.text = ""; pd.smsOpen = false;
                    }
                    width: 56; height: 32; radius: 16
                    color: Tok.accent
                    Text { anchors.centerIn: parent; text: "Send"; color: Tok.accentInk; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sendSmsBtn.fire() }
                }
            }
        }
    }

    // ---- Phone Notifications with Inline Reply ----
    DropSection {
        visible: pd.online
        text: "Phone notifications"
        note: pd.notifs.length > 0 ? String(pd.notifs.length) : "Clear"
    }

    Column {
        visible: pd.online && pd.notifs.length > 0
        width: parent.width; spacing: 6
        Repeater {
            model: pd.notifs.slice(0, 6)
            delegate: Rectangle {
                required property var modelData
                readonly property bool replying: pd.replyOpenId === modelData.id
                width: parent.width
                height: nCol.implicitHeight + 18
                radius: Tok.rPod
                color: replying ? Tok.podFill : Tok.wellFill
                Behavior on color { ColorAnimation { duration: Tok.mFast } }

                Column {
                    id: nCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10; topMargin: 9; bottomMargin: 9 }
                    spacing: 6
                    Row {
                        width: parent.width; spacing: 9
                        Image {
                            visible: (modelData.icon_path || "") !== ""
                            source: (modelData.icon_path || "") !== "" ? ("file://" + modelData.icon_path) : ""
                            width: 24; height: 24; sourceSize: Qt.size(24, 24); fillMode: Image.PreserveAspectFit
                            anchors.top: parent.top; anchors.topMargin: 2
                        }
                        Rectangle {
                            visible: (modelData.icon_path || "") === ""
                            width: 26; height: 26; radius: 8; color: Tok.primaryContainer
                            Sym { anchors.centerIn: parent; text: "notifications"; sz: 14; color: Tok.containerInk }
                        }
                        Column {
                            width: parent.width - 80; spacing: 2
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: (modelData.title || modelData.app || "Notification") + (modelData.title && modelData.app ? (" · " + modelData.app) : "")
                                color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold
                            }
                            Text {
                                visible: (modelData.body || "") !== ""
                                width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                                text: modelData.body || ""
                                color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans
                            }
                        }
                        Row {
                            spacing: 2
                            Rectangle {
                                visible: !!modelData.can_reply
                                width: 24; height: 24; radius: 12
                                color: rpMa.containsMouse || replying ? Tok.primaryContainer : "transparent"
                                Sym { anchors.centerIn: parent; text: "reply"; sz: 14; color: replying ? Tok.containerInk : Tok.ink2 }
                                MouseArea {
                                    id: rpMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: pd.replyOpenId = replying ? "" : modelData.id
                                }
                            }
                            Rectangle {
                                width: 24; height: 24; radius: 12
                                color: dmMa.containsMouse ? Tok.podFill : "transparent"
                                Sym { anchors.centerIn: parent; text: "close"; sz: 13; color: Tok.ink3 }
                                MouseArea {
                                    id: dmMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: if (shellRoot) shellRoot.phoneDismiss(modelData.device_id, modelData.id)
                                }
                            }
                        }
                    }

                    Row {
                        visible: replying
                        width: parent.width; spacing: 6
                        Rectangle {
                            width: parent.width - 56; height: 30; radius: 10
                            color: Tok.alpha(Tok.ink, Tok.light ? 0.06 : 0.10)
                            TextInput {
                                id: replyIn
                                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                verticalAlignment: TextInput.AlignVCenter
                                color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans; clip: true
                                onVisibleChanged: if (visible) forceActiveFocus()
                                onAccepted: sendReplyBtn.fire()
                                Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "Type a reply…"; color: Tok.ink3; font: parent.font; visible: replyIn.text === "" }
                            }
                        }
                        Rectangle {
                            id: sendReplyBtn
                            function fire() {
                                var t = replyIn.text.trim();
                                if (!shellRoot || t === "") return;
                                shellRoot.phoneReply(modelData.device_id, modelData.id, t);
                                replyIn.text = ""; pd.replyOpenId = "";
                            }
                            width: 50; height: 30; radius: 15; color: Tok.accent
                            Text { anchors.centerIn: parent; text: "Send"; color: Tok.accentInk; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sendReplyBtn.fire() }
                        }
                    }
                }
            }
        }
    }

    // ---- Unpaired / Offline Call-to-Action ----
    Rectangle {
        visible: !pd.online
        width: parent.width
        height: emptyCol.implicitHeight + 24
        radius: Tok.rPod; color: Tok.wellFill
        Column {
            id: emptyCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 10
            Text {
                width: parent.width; wrapMode: Text.WordWrap
                text: pd.devices.length === 0
                    ? "Pair your Android phone with sea-phone to mirror its screen, reply to notifications, sync clipboard and transfer files."
                    : "Open the sea-phone app on your phone (same Wi-Fi or USB cable) to reconnect."
                color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans
            }
            Rectangle {
                width: parent.width; height: 36; radius: 18
                color: pairMa.containsMouse ? Tok.accent : Tok.primaryContainer
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                Row {
                    anchors.centerIn: parent; spacing: 7
                    Sym { text: "qr_code_2"; sz: 17; color: pairMa.containsMouse ? Tok.accentInk : Tok.containerInk; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: "Pair with QR Code"; color: pairMa.containsMouse ? Tok.accentInk : Tok.containerInk; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                }
                MouseArea {
                    id: pairMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: if (shellRoot) { shellRoot.openPop = ""; shellRoot.openSettings(14) }
                }
            }
        }
    }
}
