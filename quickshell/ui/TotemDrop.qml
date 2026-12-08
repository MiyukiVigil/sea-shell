// sea-shell — Totem 2FA Authenticator dropdown (Tok v2 Material You × sea-shell).
import QtQuick

Column {
    id: td
    property var shellRoot: null
    spacing: 10

    readonly property var filtered: (shellRoot && shellRoot.totemFiltered) ? shellRoot.totemFiltered : []
    readonly property var st: (shellRoot && shellRoot.totemStatus) ? shellRoot.totemStatus : null
    readonly property string code: shellRoot ? (shellRoot.totemCode || "") : ""
    readonly property int codeLeft: shellRoot ? (shellRoot.totemCodeLeft || 0) : 0

    DropHeader {
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        icon: "passkey"
        title: "Totem"
        status: shellRoot ? shellRoot.totemNotice : "Authenticator"
        tone: (td.st && td.st.paired) ? "ok" : "warn"
        actionIcon: "refresh"
        actionBusy: !!(shellRoot && shellRoot.totemBusy)
        onAction: if (shellRoot) { shellRoot.refreshTotemStatus(); shellRoot.refreshTotemAccounts(); }
    }

    // ---- Pill Search Input ----
    Rectangle {
        width: parent.width; height: 34; radius: 17
        color: Tok.wellFill
        Row {
            anchors { fill: parent; leftMargin: 11; rightMargin: 11 }
            spacing: 7
            Sym { anchors.verticalCenter: parent.verticalCenter; text: "search"; sz: 15; color: Tok.ink3 }
            Item {
                width: parent.width - 22; height: parent.height
                TextInput {
                    id: totemSearch
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; clip: true
                    selectionColor: Tok.accent; selectedTextColor: Tok.accentInk
                    onTextChanged: if (shellRoot) shellRoot.totemQuery = text
                    Keys.onReturnPressed: {
                        if (shellRoot && td.filtered.length === 1 && td.filtered[0].policy !== "never")
                            shellRoot.fetchTotemCode(td.filtered[0].id);
                    }
                    Text {
                        anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                        visible: !totemSearch.text && !totemSearch.activeFocus
                        text: "Search accounts…"
                        color: Tok.ink3; font.pixelSize: 12; font.family: Tok.sans
                    }
                }
            }
        }
    }

    // ---- Active OTP Hero Card ----
    Rectangle {
        visible: td.code !== ""
        width: parent.width; height: 54; radius: Tok.rPod
        color: Tok.primaryContainer
        Row {
            anchors.centerIn: parent; spacing: 12
            Text {
                text: td.code.length === 6 ? (td.code.slice(0, 3) + " " + td.code.slice(3)) : td.code
                color: Tok.containerInk; font.pixelSize: 24; font.family: Tok.mono; font.weight: Font.Bold
                font.features: ({ "tnum": 1 })
            }
            Rectangle {
                visible: td.codeLeft > 0
                anchors.verticalCenter: parent.verticalCenter
                width: secLbl.implicitWidth + 12; height: 22; radius: 11
                color: Tok.alpha(Tok.containerInk, 0.14)
                Text {
                    id: secLbl; anchors.centerIn: parent
                    text: td.codeLeft + "s"; color: Tok.containerInk
                    font.pixelSize: 11; font.family: Tok.mono; font.weight: Font.DemiBold; font.features: ({ "tnum": 1 })
                }
            }
        }
    }

    // ---- Scrollable Accounts Pod ----
    Rectangle {
        visible: td.filtered.length > 0
        width: parent.width; height: Math.min(288, totemListCol.implicitHeight) + 12
        radius: Tok.rPod; color: Tok.wellFill
        Flickable {
            id: totemFlick
            anchors { fill: parent; margins: 6 }
            contentHeight: totemListCol.implicitHeight
            contentWidth: width
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            Column {
                id: totemListCol
                width: totemFlick.width; spacing: 2
                Repeater {
                    model: td.filtered.slice(0, 24)
                    delegate: Rectangle {
                        required property var modelData
                        width: totemListCol.width
                        height: (modelData.subtitle || modelData.label) ? 46 : 38
                        radius: Tok.rRow
                        color: rowMa.containsMouse ? Tok.podFill : "transparent"
                        opacity: modelData.policy === "never" ? 0.55 : 1
                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                        MouseArea {
                            id: rowMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!shellRoot) return;
                                if (modelData.policy === "never") { shellRoot.totemNotice = "Phone-only account"; return; }
                                shellRoot.fetchTotemCode(modelData.id);
                            }
                        }
                        TotemBrand {
                            id: brand
                            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                            logo: modelData.logo || null
                            fallback: (modelData.title || "?").charAt(0)
                        }
                        Column {
                            anchors {
                                left: brand.right; leftMargin: 10
                                right: chipBox.visible ? chipBox.left : parent.right; rightMargin: 8
                                verticalCenter: parent.verticalCenter
                            }
                            spacing: 1
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: modelData.title || modelData.issuer || "Account"
                                color: Tok.ink; font.family: Tok.sans; font.pixelSize: 12; font.weight: Font.Medium
                            }
                            Text {
                                visible: !!(modelData.subtitle || modelData.label)
                                width: parent.width; elide: Text.ElideRight
                                text: modelData.subtitle || modelData.label || ""
                                color: Tok.ink3; font.family: Tok.sans; font.pixelSize: 10
                            }
                        }
                        Rectangle {
                            id: chipBox
                            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            visible: modelData.policy === "ask" || modelData.policy === "never"
                            width: chipLbl.implicitWidth + 12; height: 20; radius: 10
                            color: Tok.podFill
                            Text {
                                id: chipLbl; anchors.centerIn: parent
                                text: modelData.policy === "ask" ? "ASK" : "PHONE"
                                color: Tok.ink2; font.family: Tok.mono; font.pixelSize: 9; font.weight: Font.Bold
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- Empty state ----
    Rectangle {
        visible: !(shellRoot && shellRoot.totemBusy) && td.filtered.length === 0
        width: parent.width; height: emptyT.implicitHeight + 20; radius: Tok.rPod; color: Tok.wellFill
        Text {
            id: emptyT
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
            wrapMode: Text.WordWrap
            text: (td.st && td.st.missing)
                ? "Build the CLI: cargo build -p totem-cli --release"
                : ((td.st && td.st.paired) ? "No matching accounts." : "Pair a phone in the Totem app.")
            color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans
        }
    }

    // ---- Footer pills ----
    Row {
        width: parent.width; spacing: 8
        Rectangle {
            height: 30; radius: 15; width: openLbl.implicitWidth + 20
            color: opMa.containsMouse ? Tok.podFill : Tok.wellFill
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            Text { id: openLbl; anchors.centerIn: parent; text: "Open Totem"; color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium }
            MouseArea { id: opMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.openTotemApp() }
        }
        Rectangle {
            height: 30; radius: 15; width: setLbl.implicitWidth + 20
            color: stMa.containsMouse ? Tok.podFill : Tok.wellFill
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            Text { id: setLbl; anchors.centerIn: parent; text: "Settings"; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium }
            MouseArea { id: stMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) { shellRoot.openPop = ""; shellRoot.openSettings(36) } }
        }
    }
}
