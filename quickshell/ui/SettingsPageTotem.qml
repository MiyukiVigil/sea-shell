// Settings → Totem. Pairing status, relay URL, forget phone, bar toggle, open desktop app.
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    property int tabIdx: 36
    visible: root.tab === 36
    Layout.fillWidth: true
    spacing: 14

    MacHeaderCard {
        icon: "password"
        badgeColor: "#AF52DE"
        title: "Totem"
        description: "Pull 2FA codes from your phone without unlocking it. Pair once, then use the bar pill or this page."
    }

    Section { title: "Status"; icon: "phonelink_lock" }
    MacList {
        Item {
            Layout.fillWidth: true
            implicitHeight: statusCol.implicitHeight + 24
            ColumnLayout {
                id: statusCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    Rectangle {
                        implicitWidth: 40; implicitHeight: 40; radius: 10
                        color: root.totemInfo.paired ? Qt.rgba(0.686, 0.322, 0.871, 0.18) : Tok.alpha(Tok.ink, 0.08)
                        Sym {
                            anchors.centerIn: parent; sz: 22
                            text: root.totemInfo.missing ? "key_off"
                                : (root.totemInfo.paired ? "password" : "phonelink_lock")
                            color: root.totemInfo.paired ? "#AF52DE" : Tok.ink3
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text {
                            text: root.totemInfo.missing
                                ? "CLI not found"
                                : (root.totemInfo.paired ? "Paired" : "Not paired")
                            color: Tok.ink; font.pixelSize: 14; font.family: Tok.sans; font.weight: 600
                        }
                        Text {
                            Layout.fillWidth: true; wrapMode: Text.WordWrap
                            text: root.totemStatusLine
                            color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                        }
                    }
                    Chip {
                        label: "Refresh"
                        icon: "sync"
                        onPicked: root.reloadTotem()
                    }
                }
                Text {
                    visible: root.totemMsg !== ""
                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                    text: root.totemMsg
                    color: root.totemMsgBad ? Tok.crit : Tok.ink3
                    font.pixelSize: 11; font.family: Tok.sans
                }
            }
        }

        MacDivider { visible: root.totemPhones.length > 0 }

        Repeater {
            model: root.totemPhones
            delegate: Item {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 52
                RowLayout {
                    anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                    spacing: 12
                    Sym { text: "smartphone"; sz: 20; color: "#AF52DE"; Layout.alignment: Qt.AlignVCenter }
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 1
                        Text {
                            text: modelData.name || "Phone"
                            color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: 500
                            elide: Text.ElideRight; Layout.fillWidth: true
                        }
                        Text {
                            text: modelData.id || ""
                            color: Tok.ink3; font.pixelSize: 10; font.family: Tok.mono
                            elide: Text.ElideMiddle; Layout.fillWidth: true
                        }
                    }
                    Chip {
                        label: "Forget"
                        icon: "link_off"
                        onPicked: root.totemUnpair(modelData.name || modelData.id)
                    }
                }
            }
        }

        Item {
            visible: !root.totemInfo.missing && root.totemPhones.length === 0
            Layout.fillWidth: true
            implicitHeight: 64
            ColumnLayout {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                spacing: 4
                Text {
                    text: "No phone paired on this PC."
                    color: Tok.ink3; font.pixelSize: 12; font.family: Tok.sans
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                    text: "Open the Totem desktop app, set the relay below if needed, then scan the QR from Totem on your phone → Settings → Pair with a PC."
                    color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                }
            }
        }
    }

    Section { title: "Relay"; icon: "cloud" }
    MacList {
        Item {
            Layout.fillWidth: true
            implicitHeight: relayCol.implicitHeight + 24
            ColumnLayout {
                id: relayCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                spacing: 10
                Text {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                    text: "WebSocket URL your PC and phone both use (Cloudflare Worker or LAN)."
                    color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    IndField {
                        id: relayField
                        Layout.fillWidth: true
                        mono: true
                        placeholder: "wss://totem-relay.example.workers.dev/v1/ws"
                        text: root.totemRelayDraft
                        onAccepted: (v) => root.totemSaveRelay(v)
                        onTextChanged: root.totemRelayDraft = text
                    }
                    Chip {
                        label: "Save"
                        icon: "save"
                        onPicked: root.totemSaveRelay(relayField.text)
                    }
                }
                RowLayout {
                    spacing: 8
                    Chip {
                        label: "Cloudflare default"
                        icon: "bolt"
                        onPicked: {
                            var u = "wss://totem-relay.miyukivigil.workers.dev/v1/ws"
                            relayField.text = u
                            root.totemSaveRelay(u)
                        }
                    }
                    Item { Layout.fillWidth: true }
                }
            }
        }
    }

    Section { title: "Actions"; icon: "tune" }
    MacList {
        Item {
            Layout.fillWidth: true; implicitHeight: 52
            RowLayout {
                anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                spacing: 12
                Sym { text: "open_in_new"; sz: 18; color: Tok.ink2; Layout.alignment: Qt.AlignVCenter }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 1
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: "Open Totem app"; color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans }
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: "Desktop popup for pairing QR and account list"; color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans }
                }
                Chip { label: "Open"; icon: "launch"; onPicked: root.totemOpenApp() }
            }
        }
        MacDivider {}
        Item {
            Layout.fillWidth: true; implicitHeight: 52
            RowLayout {
                anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                spacing: 12
                Sym { text: "restart_alt"; sz: 18; color: Tok.ink2; Layout.alignment: Qt.AlignVCenter }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 1
                    Text { text: "Clear pairing on this PC"; color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans }
                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        text: "Forget every phone here, then re-pair. Also remove this PC under Paired PCs on the phone."
                        color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                    }
                }
                Chip { label: "Reset"; icon: "link_off"; onPicked: root.totemResetPairing() }
            }
        }
    }

    Section { title: "Menu bar"; icon: "view_agenda" }
    MacList {
        ToggleCard {
            icon: "password"
            title: "Show Totem in the menu bar"
            desc: "Search accounts and copy codes from the bar pill."
            on: root.wgTotem
            onToggled: { root.wgTotem = !root.wgTotem; root.saveAppearance() }
        }
    }
}
