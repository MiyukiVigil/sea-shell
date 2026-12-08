// sea-shell — AI Plan Allowance dropdown body (Tok v2 Material You × sea-shell).
// Every meter and percentage represents REMAINING allowance (100% = full, 0% = depleted),
// matching the bar pill and desktop widget.
import QtQuick

Column {
    id: ad
    property var shellRoot: null
    spacing: 10

    readonly property var tools: (shellRoot && shellRoot.aiTools) ? shellRoot.aiTools : []
    readonly property var shown: shellRoot ? shellRoot.aiShown : null
    readonly property var windows: (shown && shown.windows) ? shown.windows : []
    readonly property var days: (shown && shown.days) ? shown.days : []
    readonly property bool isLive: !!(shellRoot && shown && shellRoot.aiIsLive(shown.id))

    readonly property real tightLeft: (shown && shown.unit === "left")
        ? Math.max(0, Math.min(100, Number(shown.today) || 0))
        : 100

    readonly property string tightWindowLabel: {
        var ws = ad.windows;
        if (!ws.length) return "";
        var best = ws[0];
        var bestUsed = Number(best.used) || 0;
        for (var i = 1; i < ws.length; i++) {
            var u = Number(ws[i].used) || 0;
            if (u > bestUsed) { bestUsed = u; best = ws[i]; }
        }
        return best.label || "";
    }

    readonly property real weekPeak: {
        var p = 0;
        for (var i = 0; i < ad.days.length; i++)
            p = Math.max(p, Number(ad.days[i].used) || 0);
        return p;
    }

    function pct(n) {
        if (shellRoot) return shellRoot.aiPct(n);
        var v = Number(n);
        return (isFinite(v) ? v : 0).toFixed(1) + "%";
    }
    function leftOf(w) {
        return Math.max(0, Math.min(100, 100 - (Number(w && w.used) || 0)));
    }
    function barTone(left) {
        return left <= 5 ? Tok.crit : (left <= 20 ? Tok.warn : Tok.accent);
    }
    function textTone(left) {
        return left <= 5 ? Tok.crit : (left <= 20 ? Tok.warn : Tok.ink);
    }
    function paceLabel(raw) {
        var s = String(raw || "");
        return s.replace("full in ", "runs out in ");
    }

    // ---- Header ----
    DropHeader {
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        icon: "auto_awesome"
        title: ad.shown ? (ad.shown.name || "AI usage") : "AI usage"
        status: {
            if (!ad.shown) return "No plans connected";
            var parts = [];
            if (ad.isLive) parts.push("Active now");
            if (ad.tightWindowLabel) parts.push(ad.tightWindowLabel);
            else if (ad.shown.weekLabel) parts.push(ad.shown.weekLabel);
            return parts.length ? parts.join(" · ") : "Remaining allowance";
        }
        tone: !ad.shown ? "neutral"
            : (ad.shown.unit === "left"
                ? (ad.tightLeft <= 5 ? "crit" : (ad.tightLeft <= 20 ? "warn" : (ad.isLive ? "ok" : "accent")))
                : (ad.isLive ? "ok" : "neutral"))
        value: !ad.shown ? ""
            : (ad.shown.unit === "left" ? (ad.pct(ad.shown.today) + " left") : (ad.shown.todayLabel || ""))
        actionIcon: "refresh"
        actionBusy: !!(shellRoot && shellRoot.aiBusy)
        onAction: if (shellRoot) shellRoot.refreshAi()
    }

    // ---- Plan switcher (borderless tonal stadium pills) ----
    Flow {
        id: planFlow
        visible: ad.tools.length > 1
        width: parent.width
        spacing: 6
        Repeater {
            model: Math.min(6, ad.tools.length)
            delegate: Rectangle {
                required property int index
                readonly property var plan: ad.tools[index]
                readonly property bool on: !!(ad.shown && plan && plan.id === ad.shown.id)
                readonly property bool live: !!(shellRoot && plan && shellRoot.aiIsLive(plan.id))
                readonly property real pLeft: (plan && plan.unit === "left") ? Math.max(0, Math.min(100, Number(plan.today) || 0)) : 100
                width: chipRow.implicitWidth + 20
                height: 30
                radius: 15
                color: on ? Tok.primaryContainer : (chipMa.containsMouse ? Tok.podFill : Tok.wellFill)
                Behavior on color { ColorAnimation { duration: Tok.mFast } }

                Row {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: 6
                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        width: (plan && plan.with) ? 22 : 15
                        height: 15
                        AiMark {
                            anchors.fill: parent
                            tool: plan ? plan.id : "claude"
                            also: (plan && plan.with) ? plan.with : ""
                            ink: on ? Tok.containerInk : Tok.ink2
                        }
                        Rectangle {
                            visible: live
                            anchors { right: parent.right; bottom: parent.bottom; rightMargin: -2; bottomMargin: -2 }
                            width: 6; height: 6; radius: 3
                            color: Tok.ok
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: plan ? (plan.name || "") : ""
                        color: on ? Tok.containerInk : Tok.ink2
                        font.pixelSize: 12; font.family: Tok.sans
                        font.weight: on ? Font.DemiBold : Font.Medium
                    }
                    Text {
                        visible: !!(plan && plan.unit === "left")
                        anchors.verticalCenter: parent.verticalCenter
                        text: Math.round(pLeft) + "%"
                        color: pLeft <= 5 ? Tok.crit : (pLeft <= 20 ? Tok.warn : (on ? Tok.containerInk : Tok.ink3))
                        font.pixelSize: 11; font.family: Tok.mono; font.weight: Font.DemiBold
                        font.features: ({ "tnum": 1 })
                    }
                }
                MouseArea {
                    id: chipMa
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: if (shellRoot && plan) shellRoot.setAiFocus(plan.id)
                }
            }
        }
    }

    // ---- Remaining allowance pods ----
    DropSection {
        visible: ad.windows.length > 0
        text: "Remaining allowance"
        note: ad.windows.length + (ad.windows.length === 1 ? " window" : " windows")
    }

    Column {
        width: parent.width
        spacing: 8
        visible: ad.windows.length > 0
        Repeater {
            model: ad.windows
            delegate: Rectangle {
                required property var modelData
                readonly property real rem: ad.leftOf(modelData)
                readonly property color fillCol: ad.barTone(rem)
                readonly property bool isLow: rem <= 20
                readonly property string paceStr: ad.paceLabel(modelData.pace)

                width: parent.width
                height: cardCol.implicitHeight + 20
                radius: Tok.rPod
                color: isLow ? Tok.alpha(fillCol, Tok.light ? 0.10 : 0.14) : Tok.wellFill

                Column {
                    id: cardCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12; topMargin: 10; bottomMargin: 10 }
                    spacing: 7

                    Item {
                        width: parent.width; height: 18
                        Row {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            spacing: 6
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label || ""
                                color: Tok.ink
                                font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold
                            }
                            Rectangle {
                                visible: isLow
                                anchors.verticalCenter: parent.verticalCenter
                                width: lowLbl.implicitWidth + 10; height: 17; radius: 8.5
                                color: Tok.alpha(fillCol, 0.20)
                                Text {
                                    id: lowLbl
                                    anchors.centerIn: parent
                                    text: rem <= 5 ? "CRITICAL" : "LOW"
                                    color: fillCol
                                    font.pixelSize: 9; font.family: Tok.sans; font.weight: Font.Bold; font.letterSpacing: 0.4
                                }
                            }
                        }
                        Row {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            spacing: 3
                            Text {
                                id: pctLbl
                                text: ad.pct(rem)
                                color: ad.textTone(rem)
                                font.pixelSize: 13; font.family: Tok.mono; font.weight: Font.Bold
                                font.features: ({ "tnum": 1 })
                            }
                            Text {
                                anchors.baseline: pctLbl.baseline
                                text: "left"
                                color: Tok.ink3
                                font.pixelSize: 10; font.family: Tok.sans
                            }
                        }
                    }

                    // Thick Material 3 expressive progress bar
                    Rectangle {
                        width: parent.width; height: 8; radius: 4
                        color: Tok.track
                        Rectangle {
                            width: Math.max(rem > 0 ? 6 : 0, parent.width * (rem / 100))
                            height: parent.height; radius: 4
                            color: fillCol
                            Behavior on width { NumberAnimation { duration: Tok.mBase; easing.type: Easing.OutCubic } }
                        }
                    }

                    Column {
                        width: parent.width; spacing: 2
                        visible: (modelData.reset || "").length > 0 || paceStr.length > 0
                        Text {
                            visible: (modelData.reset || "").length > 0
                            width: parent.width
                            text: modelData.reset || ""
                            color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                            elide: Text.ElideRight
                        }
                        Text {
                            visible: paceStr.length > 0
                            width: parent.width
                            text: paceStr
                            color: isLow ? fillCol : Tok.ink3
                            font.pixelSize: 11; font.family: Tok.sans
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }
        }
    }

    // ---- Daily usage chart ----
    DropSection {
        visible: ad.days.length > 1 && ad.weekPeak > 0
        text: "Daily usage"
        note: "This week"
    }
    Rectangle {
        visible: ad.days.length > 1 && ad.weekPeak > 0
        width: parent.width
        height: 82
        radius: Tok.rPod
        color: Tok.wellFill
        Row {
            anchors { fill: parent; margins: 10; topMargin: 9; bottomMargin: 9 }
            Repeater {
                model: ad.days
                delegate: Column {
                    required property var modelData
                    readonly property real used: Number(modelData.used) || 0
                    readonly property real share: ad.weekPeak > 0 ? used / ad.weekPeak : 0
                    width: ad.days.length > 0 ? parent.width / ad.days.length : 0
                    spacing: 4
                    Text {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter
                        text: used > 0 ? (Math.round(used) + "%") : ""
                        color: modelData.today ? Tok.ink : Tok.ink3
                        font.pixelSize: 9; font.family: Tok.mono; font.features: ({ "tnum": 1 })
                    }
                    Item {
                        width: parent.width; height: 32
                        Rectangle {
                            anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                            width: 11; radius: 5.5
                            height: Math.max(4, 32 * share)
                            color: modelData.today ? Tok.accent : Tok.alpha(Tok.accent, 0.36)
                        }
                    }
                    Text {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter
                        text: modelData.label || ""
                        color: modelData.today ? Tok.ink : Tok.ink3
                        font.pixelSize: 10; font.family: Tok.sans
                        font.weight: modelData.today ? Font.DemiBold : Font.Normal
                    }
                }
            }
        }
    }

    // ---- Empty state ----
    Rectangle {
        visible: ad.windows.length === 0
        width: parent.width; height: emptyTxt.implicitHeight + 24
        radius: Tok.rPod; color: Tok.wellFill
        Text {
            id: emptyTxt
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
            wrapMode: Text.WordWrap
            color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans
            text: {
                var all = (shellRoot && shellRoot.aiUsage && shellRoot.aiUsage.tools) ? shellRoot.aiUsage.tools : [];
                if (ad.shown) return "Checking this plan…";
                if (all.length === 0) return "Sign in to Cursor, Claude, Codex, Gemini or Antigravity to track allowance.";
                if (ad.tools.length === 0) return "No plans enabled — turn one on in Settings.";
                return "Checking plan usage…";
            }
        }
    }

    // ---- Footer hint & Settings pill ----
    Item {
        width: parent.width; height: 28
        Text {
            visible: ad.tools.length > 1
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            text: "Scroll pill to switch plans"
            color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans
        }
        Rectangle {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: setRow.implicitWidth + 18; height: 28; radius: 14
            color: setMa.containsMouse ? Tok.podFill : Tok.wellFill
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            Row {
                id: setRow; anchors.centerIn: parent; spacing: 5
                Sym { text: "tune"; sz: 14; color: setMa.containsMouse ? Tok.ink : Tok.ink2; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    text: "Settings"
                    color: setMa.containsMouse ? Tok.ink : Tok.ink2; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            MouseArea {
                id: setMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: if (shellRoot) { shellRoot.openPop = ""; shellRoot.openSettings(12) }
            }
        }
    }
}
