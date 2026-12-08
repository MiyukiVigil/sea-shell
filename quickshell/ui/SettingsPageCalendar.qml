// Settings → Calendar. Built the first time it is opened; see PageLoader in settings.qml.
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    property int tabIdx: 11
    visible: root.tab === 11; Layout.fillWidth: true; spacing: 14

    MacHeaderCard {
        icon: "calendar_month"
        badgeColor: "#FF3B30"
        title: "Calendar & Reminders"
        description: "Import .ics files, subscribe to remote calendars, and configure upcoming event reminders."
    }

    // header + live count
    Section { title: "Calendar"; icon: "calendar_month" }
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        Text { text: "Calendar"; color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans }
        Item { Layout.fillWidth: true }
        Rectangle { visible: root.calEvents.length > 0; implicitHeight: 22; implicitWidth: cntTxt.width + 18; radius: 11
            color: Tok.primaryContainer
            Text { id: cntTxt; anchors.centerIn: parent; text: root.calEvents.length + (root.calEvents.length===1 ? " event" : " events")
                color: Tok.containerInk; font.pixelSize: 11; font.family: Tok.sans; font.bold: true } }
    }

    // ---- import card ----
    Rectangle {
        Layout.fillWidth: true; radius: Tok.rPod; implicitHeight: impCol.implicitHeight + 24
        color: "transparent"
        ColumnLayout {
            id: impCol
            anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
            Text { text: "Import events"; color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans; font.bold: true }
            // url + import link
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 36; radius: 18
                    color: Tok.wellFill
                    border.width: calUrlIn.activeFocus ? 1 : 0
                    border.color: Tok.alpha(Tok.accent, 0.55)
                    RowLayout { anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                        Sym { text: "link"; sz: 15; color: Tok.ink3 }
                        TextInput {
                            id: calUrlIn
                            Layout.fillWidth: true
                            verticalAlignment: TextInput.AlignVCenter
                            color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans
                            clip: true; selectByMouse: true; selectionColor: Tok.alpha(Tok.accent, 0.35)
                            Text { anchors.verticalCenter: parent.verticalCenter; visible: calUrlIn.text === ""
                                text: "Paste an .ics link…"; color: Tok.ink3; font.pixelSize: 12; font.family: Tok.sans }
                            Keys.onReturnPressed: { if (calUrlIn.text.trim()) { root.importICS(calUrlIn.text.trim()); calUrlIn.text = ""; } } } }
                }
                Rectangle {
                    implicitWidth: 108; implicitHeight: 36; radius: 18
                    color: calUrlMa.containsMouse ? Tok.accent : Tok.primaryContainer
                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                    RowLayout { anchors.centerIn: parent; spacing: 6
                        Sym { text: "download"; sz: 15; color: calUrlMa.containsMouse ? Tok.accentInk : Tok.containerInk }
                        Text { text: "Import"; color: calUrlMa.containsMouse ? Tok.accentInk : Tok.containerInk; font.pixelSize: 11; font.family: Tok.sans; font.bold: true } }
                    MouseArea { id: calUrlMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { if (calUrlIn.text.trim()) { root.importICS(calUrlIn.text.trim()); calUrlIn.text = ""; } } } }
            }
            // file picker + clear
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 36; radius: 18
                    color: calImpMa.containsMouse ? Tok.accent : Tok.primaryContainer
                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                    RowLayout { anchors.centerIn: parent; spacing: 6
                        Sym { text: "upload_file"; sz: 15; color: calImpMa.containsMouse ? Tok.accentInk : Tok.containerInk }
                        Text { text: "Import .ics file"; color: calImpMa.containsMouse ? Tok.accentInk : Tok.containerInk; font.pixelSize: 11; font.family: Tok.sans; font.bold: true } }
                    MouseArea { id: calImpMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: root.pickFile("Select Calendar iCalendar (.ics) File", "iCalendar (*.ics) | *.ics", function(path) { root.importICS(path); }) } }
                Rectangle {
                    implicitWidth: 128; implicitHeight: 36; radius: 18
                    visible: root.calEvents.length > 0
                    color: calClrMa.containsMouse ? Tok.crit : Tok.critWash
                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                    RowLayout { anchors.centerIn: parent; spacing: 6
                        Sym { text: "delete_sweep"; sz: 15; color: calClrMa.containsMouse ? "#ffffff" : Tok.crit }
                        Text { text: "Clear all"; color: calClrMa.containsMouse ? "#ffffff" : Tok.crit; font.pixelSize: 11; font.family: Tok.sans; font.bold: true } }
                    MouseArea { id: calClrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: root.clearEvents() } }
            }
            Text { visible: root.calMsg !== ""; text: root.calMsg; color: Tok.accent; font.pixelSize: 11; font.family: Tok.sans; Layout.fillWidth: true; wrapMode: Text.Wrap }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: Tok.ink3
                font.pixelSize: 11
                font.family: Tok.sans
                text: "Paste the secret iCal (.ics) URL from Google Calendar (Settings → your calendar → Integrate calendar), or any other HTTPS .ics feed. No OAuth — the link is enough."
            }
        }
    }

    // ---- subscriptions (imported links are remembered & auto-refreshed) ----
    RowLayout { Layout.fillWidth: true; spacing: 8; visible: root.calSubs.length > 0
        Text { text: "Subscriptions"; color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans; font.bold: true }
        Rectangle { Layout.fillWidth: true; height: 1; color: Tok.hairline }
        Sym { text: "sync"; sz: 14; color: resyncMa.containsMouse ? Tok.accent : Tok.ink3
            MouseArea { id: resyncMa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.calMsg = "re-syncing subscriptions…"; root.calMutate(["--resync"]) } } }
        Text { text: "Re-sync"; color: resyncMa.containsMouse ? Tok.accent : Tok.ink3; font.pixelSize: 11; font.family: Tok.sans }
    }
    Repeater {
        model: root.calSubs
        delegate: Rectangle {
            required property var modelData
            Layout.fillWidth: true; implicitHeight: 34; radius: Tok.rRow
            color: Tok.wellFill
            RowLayout { anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 8
                Sym { text: "link"; sz: 14; color: Tok.accent }
                Text { text: modelData; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans; elide: Text.ElideMiddle; Layout.fillWidth: true }
                Sym { text: "close"; sz: 15; color: unsubMa.containsMouse ? Tok.crit : Tok.ink3
                    MouseArea { id: unsubMa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.calMutate(["--unsub", modelData]) } } }
        }
    }

    // ---- reminders ----
    RowLayout { Layout.fillWidth: true; spacing: 8; Layout.topMargin: 2
        Text { text: "Reminders"; color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans; font.bold: true }
        Rectangle { Layout.fillWidth: true; height: 1; color: Tok.hairline }
    }
    ToggleCard {
        icon: "notifications_active"
        title: "Notify before events"
        desc: "timed: " + root.calLead + " min ahead · all-day: at 8:00 am"
        on: root.calRemind
        onToggled: root.calMutate(["--set","remind", root.calRemind ? "false" : "true"])
    }
    RowLayout { Layout.fillWidth: true; spacing: 6; visible: root.calRemind
        Text { text: "Lead"; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans; Layout.rightMargin: 4 }
        Repeater { model: [10, 15, 30, 60]
            delegate: Chip { required property var modelData
                label: modelData + "m"; on: root.calLead === modelData
                onPicked: root.calMutate(["--set","lead", "" + modelData]) } }
        Item { Layout.fillWidth: true }
    }

    // ---- events list header + refresh ----
    RowLayout {
        Layout.fillWidth: true; spacing: 8; Layout.topMargin: 2
        Text { text: "Events"; color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans; font.bold: true }
        Rectangle { Layout.fillWidth: true; height: 1; color: Tok.hairline }
        Sym { text: "refresh"; sz: 15; color: calRefMa.containsMouse ? Tok.accent : Tok.ink3
            MouseArea { id: calRefMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: reloadEventsProc.running = true } }
    }

    Text { visible: root.calEvents.length === 0; text: "No events yet. Import an .ics file or link above.";
        color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans; Layout.fillWidth: true; wrapMode: Text.Wrap }

    Repeater {
        model: root.calSorted
        delegate: Rectangle {
            required property var modelData
            readonly property var rel: root.evRel(modelData.date)
            Layout.fillWidth: true; implicitHeight: bodyRow.implicitHeight + 16; radius: Tok.rRow
            opacity: rel.past ? 0.45 : 1
            color: rel.soon ? Tok.podFill : Tok.wellFill
            RowLayout {
                id: bodyRow
                anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 10; anchors.rightMargin: 12; spacing: 12
                // date chip
                Rectangle {
                    implicitWidth: 44; implicitHeight: 44; radius: Tok.rSmall + 2
                    color: rel.soon ? Tok.accent : Tok.primaryContainer
                    ColumnLayout { anchors.centerIn: parent; spacing: 0
                        Text { Layout.alignment: Qt.AlignHCenter; text: Qt.formatDate(root.evDate(modelData.date), "ddd").toUpperCase()
                            color: rel.soon ? Tok.accentInk : Tok.containerInk; font.pixelSize: 10; font.family: Tok.sans; font.bold: true }
                        Text { Layout.alignment: Qt.AlignHCenter; text: (""+modelData.date).slice(8)
                            color: rel.soon ? Tok.accentInk : Tok.containerInk; font.pixelSize: 17; font.family: Tok.sans; font.bold: true } }
                }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 2
                    Text { text: modelData.title; color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.bold: true
                        Layout.fillWidth: true; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
                    RowLayout { spacing: 6
                        Text { text: rel.t; color: rel.past ? Tok.ink3 : Tok.accent; font.pixelSize: 11; font.family: Tok.sans; font.bold: true }
                        Text { visible: !!modelData.time; text: "· " + (modelData.time||""); color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans }
                        Text { text: "· " + Qt.formatDate(root.evDate(modelData.date), "d MMM yyyy"); color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans }
                    }
                }
                Sym { text: "close"; sz: 16; Layout.alignment: Qt.AlignVCenter
                    color: delMa.containsMouse ? Tok.crit : Tok.ink3
                    MouseArea { id: delMa; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: root.calMutate(["--delete", root.evKey(modelData)]) } }
            }
        }
    }
}
