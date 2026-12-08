// sea-shell — Tok v2 Notification Centre dropdown.
import QtQuick

Column {
    id: nd
    property var shellRoot: null
    property bool shown: false
    spacing: 8

    onShownChanged: {
        if (shellRoot) {
            shellRoot.notifCursor = -1;
            shellRoot.notifOpen = ({});
            if (!shown) shellRoot.notifQuery = "";
        }
    }

    DropHeader {
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        icon: (shellRoot && shellRoot.silenced) ? "do_not_disturb_on" : "notifications"
        title: "Notifications"
        status: (shellRoot && shellRoot.silenced)
            ? ((shellRoot.quietNow && !shellRoot.dnd) ? "Quiet hours active" : "Do not disturb on")
            : (shellRoot && shellRoot.notes.length > 0 ? shellRoot.notes.length + " waiting" : "All caught up")
        tone: (shellRoot && shellRoot.silenced) ? "warn" : "neutral"
        value: (shellRoot && shellRoot.notes.length > 0) ? String(shellRoot.notes.length) : ""
    }

    // ---- Quick action pills: DND + Clear all ----
    Row {
        width: parent.width; spacing: 6
        Rectangle {
            readonly property bool sil: !!(shellRoot && shellRoot.silenced)
            height: 30; radius: 15
            width: (shellRoot && shellRoot.notes.length > 0) ? (parent.width - 6) / 2 : parent.width
            color: sil ? Tok.warnWash : (dndMa.containsMouse ? Tok.pillBg : Tok.wellFill)
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            Row {
                anchors.centerIn: parent; spacing: 5
                Sym { anchors.verticalCenter: parent.verticalCenter; text: parent.parent.sil ? "do_not_disturb_on" : "do_not_disturb_off"; sz: 15; color: parent.parent.sil ? Tok.warn : Tok.ink2 }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (shellRoot && shellRoot.quietNow && !shellRoot.dnd) ? "Quiet mode" : (parent.parent.sil ? "DND on" : "Do not disturb")
                    color: parent.parent.sil ? Tok.warn : Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium
                }
            }
            MouseArea { id: dndMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.toggleSilence() }
        }
        Rectangle {
            visible: !!(shellRoot && shellRoot.notes.length > 0)
            height: 30; radius: 15; width: (parent.width - 6) / 2
            color: clrMa.containsMouse ? Tok.critWash : Tok.wellFill
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            Row {
                anchors.centerIn: parent; spacing: 5
                Sym { anchors.verticalCenter: parent.verticalCenter; text: "clear_all"; sz: 15; color: clrMa.containsMouse ? Tok.crit : Tok.ink2 }
                Text { anchors.verticalCenter: parent.verticalCenter; text: "Clear all"; color: clrMa.containsMouse ? Tok.crit : Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium }
            }
            MouseArea { id: clrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.noteClear() }
        }
    }

    // ---- Harbor 2.0: Searchable notification history ----
    Rectangle {
        visible: !!(shellRoot && shellRoot.notes.length > 0)
        width: parent.width; height: 32; radius: 16
        color: Tok.wellFill
        border.width: searchInput.activeFocus ? 1 : 0
        border.color: Tok.alpha(Tok.accent, 0.55)
        Row {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 8 }
            spacing: 6
            Sym { anchors.verticalCenter: parent.verticalCenter; text: "search"; sz: 15; color: searchInput.activeFocus ? Tok.accent : Tok.ink3 }
            Item {
                width: parent.width - 42; height: 22; anchors.verticalCenter: parent.verticalCenter; clip: true
                TextInput {
                    id: searchInput
                    anchors.fill: parent
                    verticalAlignment: TextInput.AlignVCenter
                    color: Tok.ink
                    selectionColor: Tok.primaryContainer
                    selectedTextColor: Tok.containerInk
                    font.pixelSize: 12; font.family: Tok.sans
                    text: shellRoot ? shellRoot.notifQuery : ""
                    onTextChanged: if (shellRoot && shellRoot.notifQuery !== text) shellRoot.notifQuery = text
                    Keys.onEscapePressed: { text = ""; focus = false }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: searchInput.text === ""
                    text: "Search notifications…"
                    color: Tok.ink3; font.pixelSize: 12; font.family: Tok.sans
                }
            }
            Sym {
                visible: searchInput.text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: "close"; sz: 14; color: Tok.ink3
                MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: { searchInput.text = ""; if (shellRoot) shellRoot.notifQuery = "" } }
            }
        }
    }

    // ---- Muted & Priority filter chips ----
    Column {
        width: parent.width; spacing: 4; visible: !!(shellRoot && shellRoot.mutedApps.length > 0)
        DropSection { text: "Muted apps" }
        Flow {
            width: parent.width; spacing: 5
            Repeater {
                model: shellRoot ? shellRoot.mutedApps : []
                delegate: Rectangle {
                    required property var modelData
                    height: 24; radius: 12; width: mchip.implicitWidth + 16
                    color: Tok.warnWash
                    Row {
                        id: mchip; anchors.centerIn: parent; spacing: 4
                        Sym { anchors.verticalCenter: parent.verticalCenter; text: "notifications_off"; sz: 12; color: Tok.warn }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: modelData; color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans }
                        Sym { anchors.verticalCenter: parent.verticalCenter; text: "close"; sz: 12; color: Tok.ink3 }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.toggleMute(modelData) }
                }
            }
        }
    }

    Column {
        width: parent.width; spacing: 4; visible: !!(shellRoot && shellRoot.priorityApps.length > 0)
        DropSection { text: "Priority · bypass DND" }
        Flow {
            width: parent.width; spacing: 5
            Repeater {
                model: shellRoot ? shellRoot.priorityApps : []
                delegate: Rectangle {
                    required property var modelData
                    height: 24; radius: 12; width: pchip.implicitWidth + 16
                    color: Tok.pillBg
                    Row {
                        id: pchip; anchors.centerIn: parent; spacing: 4
                        Sym { anchors.verticalCenter: parent.verticalCenter; text: "star"; sz: 12; color: Tok.accent }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: modelData; color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans }
                        Sym { anchors.verticalCenter: parent.verticalCenter; text: "close"; sz: 12; color: Tok.ink3 }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.togglePriority(modelData) }
                }
            }
        }
    }

    // ---- Undo banner ----
    Rectangle {
        visible: !!(shellRoot && shellRoot.noteUndo)
        width: parent.width; height: 34; radius: Tok.rRow; color: Tok.primaryContainer
        Text {
            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            text: (shellRoot && shellRoot.noteUndo) ? shellRoot.noteUndo.label : ""
            color: Tok.containerInk; font.pixelSize: 12; font.family: Tok.sans
        }
        Text {
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            text: "Undo"; color: Tok.accent; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Bold
            MouseArea { anchors.fill: parent; anchors.margins: -8; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.noteUndoNow() }
        }
    }

    // ---- Empty state pod ----
    Rectangle {
        visible: !!(shellRoot && shellRoot.notes.length === 0)
        width: parent.width; height: 84; radius: Tok.rPod; color: Tok.wellFill
        Column {
            anchors.centerIn: parent; spacing: 6
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 36; height: 36; radius: 13; color: Tok.primaryContainer
                Sym { anchors.centerIn: parent; text: "done_all"; sz: 19; color: Tok.accent }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "All caught up"; color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium }
        }
    }

    // ---- Grouped notification list ----
    Flickable {
        id: notifFlick
        width: parent.width
        height: Math.min(390, listCol.implicitHeight)
        contentHeight: listCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        visible: !!(shellRoot && shellRoot.notes.length > 0)
        focus: nd.shown
        Keys.onPressed: e => {
            if (!shellRoot) return;
            var n = shellRoot.noteGroups.length, c = shellRoot.notifCursor;
            if (e.key === Qt.Key_Z && (e.modifiers & Qt.ControlModifier)) { shellRoot.noteUndoNow(); e.accepted = true; return }
            if (!n) return;
            if (e.key === Qt.Key_Down) { shellRoot.notifCursor = c < 0 ? 0 : Math.min(n - 1, c + 1) }
            else if (e.key === Qt.Key_Up) { shellRoot.notifCursor = c < 0 ? 0 : Math.max(0, c - 1) }
            else if (c < 0) return;
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) {
                var app = shellRoot.noteGroups[c].app, o = Object.assign({}, shellRoot.notifOpen); o[app] = !o[app]; shellRoot.notifOpen = o;
            }
            else if (e.key === Qt.Key_Delete) {
                shellRoot.noteRemoveApp(shellRoot.noteGroups[c].app); shellRoot.notifCursor = Math.min(c, shellRoot.noteGroups.length - 1);
            }
            else if (e.key === Qt.Key_M) shellRoot.toggleMute(shellRoot.noteGroups[c].app)
            else if (e.key === Qt.Key_P) shellRoot.togglePriority(shellRoot.noteGroups[c].app)
            else if (e.key === Qt.Key_Escape) shellRoot.openPop = ""
            else return;
            e.accepted = true;
            var it = groupRep.itemAt(shellRoot.notifCursor);
            if (it) notifFlick.contentY = Math.max(0, Math.min(it.y, it.y + it.height - notifFlick.height, notifFlick.contentHeight - notifFlick.height));
        }

        Column {
            id: listCol; width: parent.width; spacing: 8
            Repeater {
                id: groupRep
                model: shellRoot ? shellRoot.noteGroups : []
                delegate: NotifGroup {
                    required property var modelData
                    required property int index
                    width: listCol.width
                    group: modelData
                    expanded: !!(shellRoot && shellRoot.notifOpen[modelData.app])
                    current: !!(shellRoot && shellRoot.notifCursor === index)
                    muted: !!(shellRoot && shellRoot.isMuted(modelData.app))
                    priority: !!(shellRoot && shellRoot.isPriority(modelData.app))
                    isLive: k => shellRoot ? shellRoot.noteLive(k) : false
                    onToggle: { var o = Object.assign({}, shellRoot.notifOpen); o[modelData.app] = !o[modelData.app]; shellRoot.notifOpen = o }
                    onDismissAll: shellRoot.noteRemoveApp(modelData.app)
                    onDismiss: k => shellRoot.noteRemove(k)
                    onMute: shellRoot.toggleMute(modelData.app)
                    onPrioritize: shellRoot.togglePriority(modelData.app)
                    onInvoke: (k, i) => shellRoot.noteInvoke(k, i)
                    onCopyOtp: code => shellRoot.copyOtp(code, 0)
                }
            }
        }
    }
}
