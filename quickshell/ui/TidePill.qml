// sea-shell — The Tide Pill: unified morphing Live Activities capsule for the center bar.
// Unifies Recording, Screen-Share Privacy Guard, active Buoys, Pomodoro/Timer, and Atmosphere
// shader into one smooth capsule. Scroll or right-click to cycle when multiple activities run.
import QtQuick

Rectangle {
    id: pill
    property var shellRoot: null
    property var barRef: null
    property string uiFont: Tok.sans
    property int pillH: 26
    property string pillShape: "pill"
    property int padH: 9
    property int selectedIdx: 0

    readonly property var activities: {
        var out = [];
        if (!shellRoot) return out;
        if (shellRoot.recordingActive) {
            out.push({
                kind: "rec",
                icon: shellRoot.recDiscardArmed ? "delete" : "fiber_manual_record",
                label: shellRoot.recDiscardArmed ? "Discard?" : (shellRoot.recordingTime || "REC"),
                tone: shellRoot.recDiscardArmed ? Tok.warn : Tok.crit,
                progress: -1,
                pulse: true
            });
        }
        if (shellRoot.privacyGuard) {
            out.push({
                kind: "privacy",
                icon: "shield_lock",
                label: "Share Safe",
                tone: Tok.ok,
                progress: -1,
                pulse: false
            });
        }
        if (shellRoot.buoys && shellRoot.buoys.length > 0) {
            var b = shellRoot.buoys[0];
            var extra = (shellRoot.activeBuoyCount || 0) > 1 ? (" +" + (shellRoot.activeBuoyCount - 1)) : "";
            out.push({
                kind: "buoy",
                icon: b.icon || "waves",
                label: (b.label || "Activity") + extra,
                tone: b.state === "error" ? Tok.crit : (b.state === "done" ? Tok.ok : Tok.accent),
                progress: (typeof b.progress === "number" && b.progress >= 0) ? Math.min(1, b.progress) : -1,
                pulse: b.state === "running"
            });
        }
        if (shellRoot.tmrRunning) {
            var isBreak = shellRoot.pomoActive && shellRoot.pomoPhase !== "focus";
            out.push({
                kind: "timer",
                icon: shellRoot.pomoActive ? (isBreak ? "coffee" : "local_fire_department") : "timer",
                label: shellRoot.tmrText || "00:00",
                tone: shellRoot.tmrPaused ? Tok.warn : (isBreak ? Tok.ok : Tok.seaTone),
                progress: (shellRoot.timerReading && shellRoot.timerReading.total > 0)
                    ? Math.max(0, Math.min(1, 1 - (shellRoot.timerReading.remain / shellRoot.timerReading.total)))
                    : -1,
                pulse: !shellRoot.tmrPaused
            });
        }
        if (shellRoot.atmoPreset && shellRoot.atmoPreset !== "off") {
            var names = { sunset: "Sunset", paper: "Paper", tide: "Tide", crt: "CRT", colorblind: "Assist" };
            out.push({
                kind: "atmo",
                icon: "auto_awesome",
                label: names[shellRoot.atmoPreset] || shellRoot.atmoPreset,
                tone: Tok.accent,
                progress: -1,
                pulse: false
            });
        }
        return out;
    }

    readonly property var current: activities.length > 0
        ? activities[Math.max(0, selectedIdx) % activities.length]
        : null

    visible: activities.length > 0
    height: pill.pillH
    width: visible ? Math.min(220, contentRow.implicitWidth + pill.padH * 2 + 2) : 0
    radius: pill.pillShape === "soft" ? Tok.r : height / 2
    clip: true
    scale: ma.pressed ? 0.95 : 1.0

    readonly property color curTone: current ? current.tone : Tok.accent
    color: ma.containsMouse
        ? Tok.alpha(curTone, 0.24)
        : Tok.alpha(curTone, 0.14)
    border.width: 1
    border.color: Tok.alpha(curTone, ma.containsMouse ? 0.52 : 0.30)

    Behavior on width {
        enabled: !Tok.reducedMotion
        NumberAnimation { duration: 200; easing.type: Easing.Bezier; easing.bezierCurve: Tok.mEnter }
    }
    Behavior on color { ColorAnimation { duration: Tok.mFast } }
    Behavior on border.color { ColorAnimation { duration: Tok.mFast } }
    Behavior on scale { NumberAnimation { duration: Tok.mMicro; easing.type: Easing.OutCubic } }

    // Subtle bottom progress hairline when a Buoy or Timer has determinate progress
    Rectangle {
        visible: !!(pill.current && pill.current.progress >= 0)
        anchors.left: parent.left; anchors.bottom: parent.bottom
        height: 2; radius: 1
        width: pill.current && pill.current.progress >= 0 ? pill.width * pill.current.progress : 0
        color: pill.curTone
        opacity: 0.85
        Behavior on width { enabled: !Tok.reducedMotion; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    }

    Row {
        id: contentRow
        anchors.centerIn: parent
        spacing: 6

        Sym {
            anchors.verticalCenter: parent.verticalCenter
            text: pill.current ? pill.current.icon : "waves"
            sz: 14
            color: pill.curTone
            opacity: (pill.current && pill.current.pulse) ? pulseVal : 1.0
            property real pulseVal: 1.0
            SequentialAnimation on pulseVal {
                running: pill.visible && !Tok.reducedMotion && !!(pill.current && pill.current.pulse)
                loops: Animation.Infinite
                NumberAnimation { to: 0.45; duration: 750; easing.type: Easing.InOutSine }
                NumberAnimation { to: 1.0;  duration: 750; easing.type: Easing.InOutSine }
            }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: pill.current ? pill.current.label : ""
            color: Tok.ink
            font.pixelSize: Tok.tData
            font.family: pill.uiFont
            font.weight: Font.Medium
            font.features: ({ "tnum": 1 })
            elide: Text.ElideRight
            maximumLineCount: 1
            width: Math.min(implicitWidth, 130)
        }

        // Stacked badge when 2+ live activities are running simultaneously
        Rectangle {
            visible: pill.activities.length > 1
            anchors.verticalCenter: parent.verticalCenter
            height: 16; radius: 8
            width: countTxt.implicitWidth + 10
            color: Tok.alpha(pill.curTone, 0.22)
            Text {
                id: countTxt
                anchors.centerIn: parent
                text: "+" + (pill.activities.length - 1)
                color: pill.curTone
                font.pixelSize: 10
                font.family: pill.uiFont
                font.weight: Font.Bold
                font.features: ({ "tnum": 1 })
            }
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onWheel: (w) => {
            if (pill.activities.length > 1) {
                pill.selectedIdx = (pill.selectedIdx + (w.angleDelta.y < 0 ? 1 : pill.activities.length - 1)) % pill.activities.length;
            }
        }
        onClicked: (e) => {
            if (!pill.shellRoot || !pill.current) return;
            if (e.button === Qt.RightButton && pill.activities.length > 1) {
                pill.selectedIdx = (pill.selectedIdx + 1) % pill.activities.length;
                return;
            }
            var k = pill.current.kind;
            if (k === "rec") {
                pill.shellRoot.stopRecordingFromPill();
            } else if (k === "privacy") {
                pill.shellRoot.privacyGuardManual = false;
            } else if (k === "buoy") {
                pill.shellRoot.openBar = pill.barRef;
                pill.shellRoot.openPop = (pill.shellRoot.openPop === "buoy") ? "" : "buoy";
            } else if (k === "timer") {
                pill.shellRoot.openBar = pill.barRef;
                pill.shellRoot.openPop = (pill.shellRoot.openPop === "cal") ? "" : "cal";
            } else if (k === "atmo") {
                pill.shellRoot.openBar = pill.barRef;
                pill.shellRoot.openPop = (pill.shellRoot.openPop === "cc") ? "" : "cc";
            }
        }
    }
}
