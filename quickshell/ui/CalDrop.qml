// sea-shell — Calendar, Upcoming, Timer/Pomodoro & World Clock dropdown (Tok v2).
import QtQuick

Column {
    id: cd
    property var shellRoot: null
    property var nowDate: new Date()
    spacing: 10

    readonly property var dt: nowDate || new Date()
    readonly property int yr: dt.getFullYear()
    readonly property int mo: dt.getMonth()
    readonly property int today: dt.getDate()
    readonly property int lead: new Date(yr, mo, 1).getDay()
    readonly property var days: {
        var arr = [];
        var n = new Date(yr, mo + 1, 0).getDate();
        for (var i = 1; i <= n; i++) arr.push(i);
        return arr;
    }
    readonly property var upcoming: (shellRoot && shellRoot.calUpcoming) ? shellRoot.calUpcoming : []
    readonly property var events: (shellRoot && shellRoot.calEvents) ? shellRoot.calEvents : []

    function folded(k) { return !!(shellRoot && shellRoot.calFolded(k)); }
    function toggleFold(k) { if (shellRoot) shellRoot.calToggleFold(k); }

    component FoldBar: Item {
        id: fb
        property string skey: ""
        property string title: ""
        property string summary: ""
        width: parent.width; height: 22
        Text {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            text: fb.title
            color: Tok.ink3; font.family: Tok.sans; font.pixelSize: 11; font.weight: Font.DemiBold
        }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 4
            Text {
                visible: fb.summary !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: fb.summary
                color: Tok.ink3; font.family: Tok.mono; font.pixelSize: 10; font.features: ({ "tnum": 1 })
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: cd.folded(fb.skey) ? "expand_more" : "expand_less"
                font.family: "Material Symbols Rounded"
                font.variableAxes: ({ "FILL": 0, "wght": 500 })
                font.pixelSize: 15
                color: fbMa.containsMouse ? Tok.accent : Tok.ink3
            }
        }
        MouseArea {
            id: fbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: cd.toggleFold(fb.skey)
        }
    }

    // ---- Header ----
    DropHeader {
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        icon: "calendar_today"
        title: Qt.formatDate(cd.dt, "dddd, d MMMM")
        status: cd.upcoming.length === 0
            ? "Nothing coming up"
            : "Next: " + (cd.upcoming[0].title || "event") + " · " + (shellRoot ? shellRoot.calRel(cd.upcoming[0].date) : "")
        tone: (cd.upcoming.length && shellRoot && shellRoot.calRel(cd.upcoming[0].date) === "today") ? "accent" : "neutral"
        value: Qt.formatTime(cd.dt, "HH:mm")
    }

    // ---- Month Calendar Pod ----
    Rectangle {
        width: parent.width
        height: calPodCol.implicitHeight + 20
        radius: Tok.rPod
        color: Tok.wellFill
        Column {
            id: calPodCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
            spacing: 8

            Item {
                width: parent.width; height: 22
                Text {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    text: Qt.formatDateTime(cd.dt, "MMMM yyyy")
                    color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: Font.Bold
                }
                Text {
                    anchors { right: chevronCal.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    readonly property int todayN: shellRoot ? cd.events.filter(function(e) { return ("" + e.date) === shellRoot.calTodayKey(); }).length : 0
                    readonly property int weekN: {
                        if (!shellRoot) return 0;
                        var end = new Date(cd.yr, cd.mo, cd.today + 6);
                        var ek = end.getFullYear() + "-" + String(end.getMonth() + 1).padStart(2, "0") + "-" + String(end.getDate()).padStart(2, "0");
                        return cd.upcoming.filter(function(e) { return ("" + e.date) <= ek; }).length;
                    }
                    visible: weekN > 0
                    text: [ todayN > 0 ? todayN + " today" : "", weekN > 0 ? weekN + " this week" : "" ].filter(Boolean).join(" · ")
                    color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans
                }
                Text {
                    id: chevronCal
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: cd.folded("cal") ? "expand_more" : "expand_less"
                    font.family: "Material Symbols Rounded"; font.variableAxes: ({ "FILL": 0, "wght": 500 })
                    font.pixelSize: 16; color: mgm.containsMouse ? Tok.accent : Tok.ink3
                }
                MouseArea { id: mgm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cd.toggleFold("cal") }
            }

            Grid {
                visible: !cd.folded("cal")
                anchors.horizontalCenter: parent.horizontalCenter
                columns: 7; spacing: 3
                readonly property real cellW: Math.floor((calPodCol.width - 18) / 7)
                Repeater {
                    model: ["S", "M", "T", "W", "T", "F", "S"]
                    delegate: Text {
                        required property var modelData
                        width: parent.cellW; height: 18
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        text: modelData; color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.DemiBold
                    }
                }
                Repeater {
                    model: cd.lead
                    delegate: Item { width: parent.cellW; height: 26 }
                }
                Repeater {
                    model: cd.days
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool isToday: modelData === cd.today
                        readonly property bool hasEvent: {
                            var dateStr = cd.yr + "-" + String(cd.mo + 1).padStart(2, "0") + "-" + String(modelData).padStart(2, "0");
                            return cd.events.some(function(e) { return e.date === dateStr; });
                        }
                        width: parent.cellW; height: 26; radius: 13
                        color: isToday ? Tok.accent : (hasEvent ? Tok.primaryContainer : "transparent")
                        Text {
                            anchors.centerIn: parent
                            text: parent.modelData
                            color: parent.isToday ? Tok.accentInk : (parent.hasEvent ? Tok.containerInk : Tok.ink)
                            font.pixelSize: 11; font.family: Tok.sans
                            font.weight: (parent.isToday || parent.hasEvent) ? Font.Bold : Font.Normal
                            font.features: ({ "tnum": 1 })
                        }
                        Rectangle {
                            visible: parent.hasEvent && !parent.isToday
                            width: 3.5; height: 3.5; radius: 2; color: Tok.accent
                            anchors { bottom: parent.bottom; bottomMargin: 2; horizontalCenter: parent.horizontalCenter }
                        }
                    }
                }
            }
        }
    }

    // ---- Upcoming Events ----
    Column {
        width: parent.width; spacing: 6
        FoldBar {
            skey: "up"; title: "Upcoming"
            summary: cd.upcoming.length === 0 ? "None"
                : cd.upcoming.length + (cd.upcoming.length > 4 ? " · +" + (cd.upcoming.length - 4) + " more" : "")
        }
        Column {
            width: parent.width; spacing: 5; visible: !cd.folded("up") && cd.upcoming.length > 0
            Repeater {
                model: cd.upcoming.slice(0, 4)
                delegate: Rectangle {
                    id: evRow
                    required property var modelData
                    readonly property string rel: shellRoot ? shellRoot.calRel(modelData.date) : ""
                    readonly property bool soon: evRow.rel === "today" || evRow.rel === "tomorrow"
                    width: parent.width; height: 42; radius: Tok.rRow
                    color: evRow.soon ? Tok.primaryContainer : Tok.wellFill
                    Row {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        spacing: 10
                        Column {
                            anchors.verticalCenter: parent.verticalCenter; width: 28
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: ("" + evRow.modelData.date).slice(8)
                                color: evRow.soon ? Tok.containerInk : Tok.accent
                                font.pixelSize: 15; font.family: Tok.sans; font.weight: Font.Bold; font.features: ({ "tnum": 1 })
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: shellRoot ? Qt.formatDate(shellRoot.calDate(evRow.modelData.date), "MMM").toUpperCase() : ""
                                color: evRow.soon ? Tok.alpha(Tok.containerInk, 0.78) : Tok.ink3
                                font.pixelSize: 8; font.family: Tok.sans; font.weight: Font.DemiBold
                            }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter; width: parent.width - 42; spacing: 1
                            Text {
                                width: parent.width; text: evRow.modelData.title || ""
                                color: evRow.soon ? Tok.containerInk : Tok.ink
                                font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium; elide: Text.ElideRight
                            }
                            Text {
                                text: evRow.rel + " · " + (shellRoot ? Qt.formatDate(shellRoot.calDate(evRow.modelData.date), "ddd") : "") + (evRow.modelData.time ? " · " + evRow.modelData.time : "")
                                color: evRow.soon ? Tok.alpha(Tok.containerInk, 0.78) : Tok.ink3
                                font.pixelSize: 10; font.family: Tok.sans
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- Timer / Pomodoro ----
    Column {
        width: parent.width; spacing: 6
        FoldBar {
            skey: "tmr"
            title: (shellRoot && shellRoot.pomoActive) ? "Pomodoro" : "Timer"
            summary: !shellRoot ? "off"
                : (shellRoot.tmrRunning ? shellRoot.tmrText
                    : (shellRoot.pomoActive ? "session " + (shellRoot.pomoDone + (shellRoot.pomoPhase === "focus" ? 1 : 0)) : "off"))
        }
        Rectangle {
            visible: !cd.folded("tmr")
            width: parent.width
            height: tmrCol.implicitHeight + 20
            radius: Tok.rPod
            color: Tok.wellFill
            Column {
                id: tmrCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                spacing: 8

                // Active countdown
                Column {
                    width: parent.width; spacing: 8; visible: !!(shellRoot && shellRoot.tmrRunning)
                    Row {
                        width: parent.width; spacing: 10
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: shellRoot ? shellRoot.tmrText : "00:00"
                            color: (shellRoot && shellRoot.tmrPaused) ? Tok.warn : Tok.ink
                            font.pixelSize: 28; font.family: Tok.mono; font.weight: Font.Bold; font.features: ({ "tnum": 1 })
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter; spacing: 1
                            Text {
                                text: (shellRoot && shellRoot.pomoActive)
                                    ? (shellRoot.pomoPhase === "focus" ? "Focus" : (shellRoot.pomoPhase === "long" ? "Long break" : "Break"))
                                    : "Timer"
                                color: (shellRoot && shellRoot.pomoActive && shellRoot.pomoPhase !== "focus") ? Tok.ok : Tok.accent
                                font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold
                            }
                            Text {
                                visible: !!(shellRoot && shellRoot.tmrPaused)
                                text: "Paused"; color: Tok.warn; font.pixelSize: 10; font.family: Tok.sans
                            }
                        }
                    }
                    Rectangle {
                        width: parent.width; height: 7; radius: 3.5; color: Tok.track
                        Rectangle {
                            height: parent.height; radius: 3.5
                            width: parent.width * (shellRoot && shellRoot.tmrTotal > 0 ? Math.max(0, Math.min(1, 1 - shellRoot.tmrRemain / shellRoot.tmrTotal)) : 0)
                            color: (shellRoot && shellRoot.pomoActive && shellRoot.pomoPhase !== "focus") ? Tok.ok : Tok.accent
                            Behavior on width { NumberAnimation { duration: 280 } }
                        }
                    }
                    Row {
                        width: parent.width; spacing: 6
                        readonly property int cols: (shellRoot && shellRoot.pomoActive) ? 3 : 2
                        readonly property real bw: (parent.width - (cols - 1) * 6) / cols
                        Rectangle {
                            width: parent.bw; height: 32; radius: 16
                            color: tpMa.containsMouse ? Tok.primaryContainer : Tok.podFill
                            Row {
                                anchors.centerIn: parent; spacing: 5
                                Sym { anchors.verticalCenter: parent.verticalCenter; text: (shellRoot && shellRoot.tmrPaused) ? "play_arrow" : "pause"; sz: 15; color: tpMa.containsMouse ? Tok.containerInk : Tok.ink }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: (shellRoot && shellRoot.tmrPaused) ? "Resume" : "Pause"; color: tpMa.containsMouse ? Tok.containerInk : Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium }
                            }
                            MouseArea { id: tpMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.tmrToggle() }
                        }
                        Rectangle {
                            visible: !!(shellRoot && shellRoot.pomoActive)
                            width: parent.bw; height: 32; radius: 16
                            color: tsMa.containsMouse ? Tok.primaryContainer : Tok.podFill
                            Row {
                                anchors.centerIn: parent; spacing: 4
                                Sym { anchors.verticalCenter: parent.verticalCenter; text: "skip_next"; sz: 15; color: tsMa.containsMouse ? Tok.containerInk : Tok.ink }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "Skip"; color: tsMa.containsMouse ? Tok.containerInk : Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium }
                            }
                            MouseArea { id: tsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.pomoSkip() }
                        }
                        Rectangle {
                            width: parent.bw; height: 32; radius: 16
                            color: txMa.containsMouse ? Tok.alpha(Tok.crit, 0.24) : Tok.podFill
                            Row {
                                anchors.centerIn: parent; spacing: 4
                                Sym { anchors.verticalCenter: parent.verticalCenter; text: "stop"; sz: 15; color: Tok.crit }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "Stop"; color: txMa.containsMouse ? Tok.crit : Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium }
                            }
                            MouseArea { id: txMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.tmrStop() }
                        }
                    }
                }

                // Idle: quick timers + pomodoro CTA
                Column {
                    width: parent.width; spacing: 8; visible: !(shellRoot && shellRoot.tmrRunning)
                    Row {
                        width: parent.width; spacing: 5
                        Repeater {
                            model: [1, 5, 10, 15, 25]
                            delegate: Rectangle {
                                required property var modelData
                                width: (parent.width - 20) / 5; height: 30; radius: 15
                                color: qcMa.containsMouse ? Tok.primaryContainer : Tok.podFill
                                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                Text {
                                    anchors.centerIn: parent; text: modelData + "m"
                                    color: qcMa.containsMouse ? Tok.containerInk : Tok.ink
                                    font.pixelSize: 11; font.family: Tok.mono; font.weight: Font.DemiBold
                                }
                                MouseArea { id: qcMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.timerStartMin(modelData) }
                            }
                        }
                    }
                    Rectangle {
                        width: parent.width; height: 36; radius: 18
                        color: psMa.containsMouse ? Tok.accent : Tok.primaryContainer
                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                        Row {
                            anchors.centerIn: parent; spacing: 7
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: "local_fire_department"; sz: 16; color: psMa.containsMouse ? Tok.accentInk : Tok.containerInk }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Start Pomodoro · " + (shellRoot ? (shellRoot.pomoFocusMin + "/" + shellRoot.pomoBreakMin) : "25/5")
                                color: psMa.containsMouse ? Tok.accentInk : Tok.containerInk
                                font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold
                            }
                        }
                        MouseArea { id: psMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.pomoStart() }
                    }
                    // Compact steppers + DND toggle
                    Item {
                        width: parent.width; height: 24
                        Row {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            spacing: 10
                            Row {
                                spacing: 4
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "Focus"; color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans }
                                Rectangle {
                                    width: 22; height: 22; radius: 11; color: fmMa.containsMouse ? Tok.primaryContainer : Tok.podFill
                                    Sym { anchors.centerIn: parent; text: "remove"; sz: 13; color: Tok.ink }
                                    MouseArea { id: fmMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) { shellRoot.pomoFocusMin = Math.max(5, shellRoot.pomoFocusMin - 5); shellRoot.tmrSaveCfg() } }
                                }
                                Text { anchors.verticalCenter: parent.verticalCenter; width: 22; horizontalAlignment: Text.AlignHCenter; text: shellRoot ? shellRoot.pomoFocusMin : 25; color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; font.weight: Font.DemiBold }
                                Rectangle {
                                    width: 22; height: 22; radius: 11; color: fpMa.containsMouse ? Tok.primaryContainer : Tok.podFill
                                    Sym { anchors.centerIn: parent; text: "add"; sz: 13; color: Tok.ink }
                                    MouseArea { id: fpMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) { shellRoot.pomoFocusMin = Math.min(120, shellRoot.pomoFocusMin + 5); shellRoot.tmrSaveCfg() } }
                                }
                            }
                            Row {
                                spacing: 4
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "Break"; color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans }
                                Rectangle {
                                    width: 22; height: 22; radius: 11; color: bmMa.containsMouse ? Tok.primaryContainer : Tok.podFill
                                    Sym { anchors.centerIn: parent; text: "remove"; sz: 13; color: Tok.ink }
                                    MouseArea { id: bmMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) { shellRoot.pomoBreakMin = Math.max(1, shellRoot.pomoBreakMin - 1); shellRoot.tmrSaveCfg() } }
                                }
                                Text { anchors.verticalCenter: parent.verticalCenter; width: 20; horizontalAlignment: Text.AlignHCenter; text: shellRoot ? shellRoot.pomoBreakMin : 5; color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; font.weight: Font.DemiBold }
                                Rectangle {
                                    width: 22; height: 22; radius: 11; color: bpMa.containsMouse ? Tok.primaryContainer : Tok.podFill
                                    Sym { anchors.centerIn: parent; text: "add"; sz: 13; color: Tok.ink }
                                    MouseArea { id: bpMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) { shellRoot.pomoBreakMin = Math.min(60, shellRoot.pomoBreakMin + 1); shellRoot.tmrSaveCfg() } }
                                }
                            }
                        }
                        Rectangle {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: 28; height: 24; radius: 12
                            color: (shellRoot && shellRoot.pomoDnd) ? Tok.primaryContainer : Tok.podFill
                            Sym { anchors.centerIn: parent; text: (shellRoot && shellRoot.pomoDnd) ? "notifications_off" : "notifications"; sz: 14; color: (shellRoot && shellRoot.pomoDnd) ? Tok.containerInk : Tok.ink3 }
                            MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) { shellRoot.pomoDnd = !shellRoot.pomoDnd; shellRoot.tmrSaveCfg() } }
                        }
                    }
                }
            }
        }
    }

    // ---- World Clock ----
    Column {
        width: parent.width; spacing: 6
        FoldBar {
            skey: "wc"; title: "World clock"
            summary: (shellRoot && shellRoot.wcZones && shellRoot.wcZones.length > 0) ? (shellRoot.wcZones.length + " cities") : "None"
        }
        Rectangle {
            visible: !cd.folded("wc")
            width: parent.width; height: wcPodCol.implicitHeight + 20; radius: Tok.rPod; color: Tok.wellFill
            Column {
                id: wcPodCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                spacing: 6
                Repeater {
                    model: (shellRoot && shellRoot.wcTimes) ? shellRoot.wcTimes : []
                    delegate: Rectangle {
                        required property var modelData
                        width: parent.width; height: 30; radius: Tok.rRow
                        color: wcm.containsMouse ? Tok.podFill : "transparent"
                        Row {
                            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                            spacing: 8
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: "public"; sz: 14; color: Tok.ink3 }
                            Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 122; elide: Text.ElideRight; text: modelData.label; color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.day; color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.time; color: Tok.accent; font.pixelSize: 12; font.family: Tok.mono; font.weight: Font.Bold; font.features: ({ "tnum": 1 }) }
                        }
                        MouseArea { id: wcm; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                        Rectangle {
                            anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                            visible: wcm.containsMouse
                            width: 22; height: 22; radius: 11; color: Tok.alpha(Tok.crit, 0.20)
                            Sym { anchors.centerIn: parent; text: "close"; sz: 13; color: Tok.crit }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.wcRemove(modelData.zone) }
                        }
                    }
                }
                Text {
                    visible: !(shellRoot && shellRoot.wcTimes && shellRoot.wcTimes.length > 0)
                    text: "Add a city below"; color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans; leftPadding: 4
                }
                Flow {
                    width: parent.width; spacing: 5; topPadding: 2
                    Repeater {
                        model: (shellRoot && shellRoot.wcPresets) ? shellRoot.wcPresets : []
                        delegate: Rectangle {
                            required property var modelData
                            visible: !shellRoot || !shellRoot.wcZones || shellRoot.wcZones.indexOf(modelData.z) < 0
                            height: 24; radius: 12; width: visible ? (wcAddRow.implicitWidth + 14) : 0
                            color: wcaMa.containsMouse ? Tok.primaryContainer : Tok.podFill
                            Row {
                                id: wcAddRow; anchors.centerIn: parent; spacing: 3
                                Sym { anchors.verticalCenter: parent.verticalCenter; text: "add"; sz: 12; color: wcaMa.containsMouse ? Tok.containerInk : Tok.accent }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.l; color: wcaMa.containsMouse ? Tok.containerInk : Tok.ink2; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.Medium }
                            }
                            MouseArea { id: wcaMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.wcAdd(modelData.z) }
                        }
                    }
                }
            }
        }
    }
}
