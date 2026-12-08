// sea-shell — System Updates dropdown (Tok v2 Material You × sea-shell).
import QtQuick

Column {
    id: ud
    property var shellRoot: null
    spacing: 10

    readonly property bool checking: !!(shellRoot && shellRoot.updChecking)
    readonly property int repoN: shellRoot ? (shellRoot.updRepo || 0) : 0
    readonly property int aurN: shellRoot ? (shellRoot.updAur || 0) : 0
    readonly property int total: shellRoot ? (shellRoot.updTotal || 0) : 0
    readonly property var list: (shellRoot && shellRoot.updList) ? shellRoot.updList : []

    DropHeader {
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        icon: "system_update_alt"
        title: "Updates"
        status: ud.checking ? "Checking repositories…" : (ud.total === 0 ? "System is up to date" : (ud.repoN + " repo · " + ud.aurN + " AUR"))
        tone: ud.total > 0 ? "accent" : "ok"
        value: ud.total > 0 ? String(ud.total) : "OK"
        actionIcon: "refresh"
        actionBusy: ud.checking
        onAction: if (shellRoot) shellRoot.updRefresh()
    }

    // ---- Empty state ----
    Rectangle {
        visible: ud.total === 0 && !ud.checking
        width: parent.width; height: 52; radius: Tok.rPod; color: Tok.wellFill
        Row {
            anchors.centerIn: parent; spacing: 8
            Sym { anchors.verticalCenter: parent.verticalCenter; text: "verified"; sz: 18; color: Tok.ok }
            Text { anchors.verticalCenter: parent.verticalCenter; text: "Everything is up to date"; color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium }
        }
    }

    // ---- Pending packages pod ----
    Rectangle {
        visible: ud.list.length > 0
        width: parent.width; height: pkgCol.implicitHeight + 18; radius: Tok.rPod; color: Tok.wellFill
        Column {
            id: pkgCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10; topMargin: 9; bottomMargin: 9 }
            spacing: 6
            Repeater {
                model: Math.min(12, ud.list.length)
                delegate: Row {
                    required property int index
                    readonly property var u: ud.list[index]
                    width: pkgCol.width; spacing: 8
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 18; height: 16; radius: 5
                        color: u.src === "A" ? Tok.alpha(Tok.warn, 0.22) : Tok.primaryContainer
                        Text {
                            anchors.centerIn: parent; text: u.src
                            font.pixelSize: 9; font.family: Tok.mono; font.weight: Font.Bold
                            color: u.src === "A" ? Tok.warn : Tok.containerInk
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(80, parent.width - 146); elide: Text.ElideRight
                        text: u.name; color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; font.weight: Font.Medium
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 112; elide: Text.ElideLeft; horizontalAlignment: Text.AlignRight
                        text: u.nw; color: Tok.ink3; font.pixelSize: 10; font.family: Tok.mono
                    }
                }
            }
            Text {
                visible: ud.list.length > 12
                text: "+" + (ud.list.length - 12) + " more packages"
                color: Tok.ink3; font.pixelSize: 10; font.family: Tok.mono; topPadding: 2
            }
        }
    }

    // ---- Action pills ----
    Row {
        width: parent.width; spacing: 8
        Rectangle {
            width: (parent.width - 8) * 0.62; height: 38; radius: 19
            color: updGoMa.containsMouse ? Tok.accent : Tok.primaryContainer
            opacity: ud.total > 0 ? 1 : 0.45
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            Row {
                anchors.centerIn: parent; spacing: 7
                Sym { anchors.verticalCenter: parent.verticalCenter; text: "download"; sz: 16; color: updGoMa.containsMouse ? Tok.accentInk : Tok.containerInk }
                Text { anchors.verticalCenter: parent.verticalCenter; text: "Update now"; color: updGoMa.containsMouse ? Tok.accentInk : Tok.containerInk; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold }
            }
            MouseArea {
                id: updGoMa; anchors.fill: parent; hoverEnabled: true
                enabled: ud.total > 0
                cursorShape: Qt.PointingHandCursor
                onClicked: if (shellRoot) shellRoot.updRun()
            }
        }
        Rectangle {
            width: (parent.width - 8) * 0.38; height: 38; radius: 19
            color: updReMa.containsMouse ? Tok.podFill : Tok.wellFill
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            Row {
                anchors.centerIn: parent; spacing: 6
                Sym { anchors.verticalCenter: parent.verticalCenter; text: "refresh"; sz: 16; color: Tok.ink2 }
                Text { anchors.verticalCenter: parent.verticalCenter; text: "Check"; color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium }
            }
            MouseArea {
                id: updReMa; anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (shellRoot) shellRoot.updRefresh()
            }
        }
    }
}
