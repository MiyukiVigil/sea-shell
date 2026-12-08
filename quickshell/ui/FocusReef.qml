// sea-shell — Deep Work / Focus Reef Pomodoro Overlay (Super+Alt+F).
// Links DND, Soundscapes, Buoy top-bar progress, and gentle distraction nudging.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

Scope {
    id: fr
    property bool shown: false
    property bool active: false
    property string label: "Deep Work"
    property int remaining: 1500
    property int minutes: 25
    property int progress: 0
    property string pickedSound: "off"
    property string nudgeText: ""
    property bool awardedThisSession: false

    readonly property string reefScript: Qt.resolvedUrl("sea-focus-reef.py").toString().replace("file://", "")

    function open() { fr.shown = true; refresh(); }
    function close() { fr.shown = false; }
    function toggle() { fr.shown ? close() : open(); }
    function refresh() { if (!stProc.running) stProc.running = true; }
    function fmt(sec) {
        var m = Math.floor(sec / 60), s = sec % 60;
        return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s;
    }
    function startSession(mins, lbl) {
        fr.minutes = mins;
        fr.label = lbl;
        fr.awardedThisSession = false;
        cmdProc.command = ["python3", fr.reefScript, "start", "" + mins, lbl, fr.pickedSound];
        cmdProc.running = false; cmdProc.running = true;
    }
    function stopSession() {
        cmdProc.command = ["python3", fr.reefScript, "stop"];
        cmdProc.running = false; cmdProc.running = true;
    }

    Timer {
        interval: 1000
        repeat: true
        running: fr.active
        onTriggered: {
            if (fr.remaining > 0) {
                fr.remaining -= 1;
                fr.progress = Math.round(100 * (1 - fr.remaining / Math.max(1, fr.minutes * 60)));
                ringCv.requestPaint();
            } else {
                if (!fr.awardedThisSession && fr.minutes >= 10) {
                    fr.awardedThisSession = true;
                    Quickshell.execDetached(["sea-guard-ctl", "focus-complete", "" + fr.minutes]);
                    var earned = Math.max(1, Math.floor((fr.minutes + 24) / 25)) * 5;
                    Quickshell.execDetached([
                        "notify-send", "-a", "Focus Reef",
                        "Focus Complete · +" + earned + " Tide Pearls!",
                        "Your Coastal Reef is thriving."
                    ]);
                }
                fr.refresh();
            }
        }
    }
    Timer {
        interval: 8000
        repeat: true
        running: fr.active
        onTriggered: if (!nudgeProc.running) nudgeProc.running = true
    }

    Process {
        id: stProc
        command: ["python3", fr.reefScript, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j && j.ok) {
                        fr.active = !!j.active;
                        fr.label = j.label || "Deep Work";
                        fr.remaining = j.remaining || (j.minutes || 25) * 60;
                        fr.minutes = j.minutes || 25;
                        fr.progress = j.progress || 0;
                        ringCv.requestPaint();
                    }
                } catch (e) {}
            }
        }
    }
    Process {
        id: cmdProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j && j.ok) {
                        fr.active = !!j.active;
                        fr.label = j.label || "Deep Work";
                        fr.remaining = j.remaining || (j.minutes || 25) * 60;
                        fr.minutes = j.minutes || 25;
                        fr.progress = j.progress || 0;
                        ringCv.requestPaint();
                    }
                } catch (e) {}
            }
        }
    }
    Process {
        id: nudgeProc
        command: ["python3", fr.reefScript, "check-distraction"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j && j.distracted) {
                        fr.nudgeText = "Stay in flow — " + (j.match || "distraction") + " open";
                        nudgeHide.restart();
                    }
                } catch (e) {}
            }
        }
    }
    Timer { id: nudgeHide; interval: 4500; onTriggered: fr.nudgeText = "" }

    SurfaceMotion { id: motion; opened: fr.shown; reduced: Tok.reducedMotion }

    // Gentle floating distraction nudge banner (non-blocking)
    PanelWindow {
        visible: fr.nudgeText !== "" && !fr.shown
        anchors { top: true }
        margins { top: 46 }
        implicitWidth: nudgePill.implicitWidth + 8
        implicitHeight: 40
        mask: Region {}
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:focusnudge"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        Rectangle {
            id: nudgePill
            anchors.centerIn: parent
            implicitWidth: nRow.implicitWidth + 24; height: 34; radius: 17
            color: Tok.warnWash; border.width: 1; border.color: Tok.warn
            Row {
                id: nRow; anchors.centerIn: parent; spacing: 8
                Text { text: "self_improvement"; font.family: "Material Symbols Rounded"; font.pixelSize: 16; color: Tok.warn }
                IndText { text: fr.nudgeText; sz: Tok.tData; font.weight: Font.DemiBold; color: Tok.ink }
            }
        }
    }

    PanelWindow {
        id: win
        readonly property real ui: Tok.uiFor(win.screen)
        readonly property bool live: fr.shown || motion.presenting
        visible: live
        anchors { top: true; left: true; bottom: true; right: true }
        implicitWidth: 1; implicitHeight: 1
        mask: live ? allIn : noIn
        Region { id: noIn }
        Region { id: allIn; item: win.contentItem }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:focusreef"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: fr.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        Binding { target: win.contentItem; property: "scale"; value: win.ui }

        Rectangle {
            anchors.centerIn: parent
            width: win.width / win.ui; height: win.height / win.ui
            color: Qt.rgba(0, 0, 0, Tok.light ? 0.24 : 0.44)
            opacity: motion.progress
            MouseArea { anchors.fill: parent; onClicked: fr.close() }

            FocusScope {
                anchors.fill: parent; focus: fr.shown
                Keys.onEscapePressed: fr.close()

                Glass {
                    sheet: true
                    anchors.centerIn: parent
                    width: 400
                    height: col.implicitHeight + 36
                    radius: Tok.rDrop
                    scale: 0.96 + 0.04 * motion.progress
                    MouseArea { anchors.fill: parent }

                    ColumnLayout {
                        id: col
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
                        spacing: 14

                        RowLayout {
                            Layout.fillWidth: true
                            IndText { text: "Focus Reef"; sz: Tok.tPanel; font.weight: Font.Bold }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitHeight: 22; implicitWidth: stTag.implicitWidth + 14; radius: 11
                                color: fr.active ? Tok.okWash : Tok.wellFill
                                IndText { id: stTag; anchors.centerIn: parent; text: fr.active ? "In Flow · DND On" : "Ready"; sz: Tok.tLabel; font.weight: Font.DemiBold; color: fr.active ? Tok.ok : Tok.ink3 }
                            }
                        }

                        // Circular Pomodoro timer ring
                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            width: 150; height: 150
                            Canvas {
                                id: ringCv
                                anchors.fill: parent
                                onPaint: {
                                    var c = getContext("2d");
                                    c.clearRect(0, 0, width, height);
                                    var cx = width / 2, cy = height / 2, r = 64;
                                    c.lineWidth = 8; c.lineCap = "round";
                                    c.beginPath(); c.arc(cx, cy, r, 0, Math.PI * 2);
                                    c.strokeStyle = Tok.track; c.stroke();
                                    if (fr.active && fr.progress > 0) {
                                        c.beginPath();
                                        c.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * (fr.progress / 100));
                                        c.strokeStyle = Tok.accent; c.stroke();
                                    }
                                }
                            }
                            Column {
                                anchors.centerIn: parent; spacing: 2
                                IndText { anchors.horizontalCenter: parent.horizontalCenter; text: fr.fmt(fr.remaining); sz: 28; mono: true; font.weight: Font.Bold }
                                IndText { anchors.horizontalCenter: parent.horizontalCenter; text: fr.label; sz: Tok.tLabel; color: Tok.ink3 }
                            }
                        }

                        // Presets
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Repeater {
                                model: [
                                    { m: 25, l: "25m (+5)" },
                                    { m: 50, l: "50m (+10)" },
                                    { m: 5,  l: "5m Break" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true; implicitHeight: 34; radius: 17
                                    color: prMa.containsMouse ? Tok.primaryContainer : Tok.wellFill
                                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                    IndText { anchors.centerIn: parent; text: modelData.l; sz: Tok.tData; font.weight: Font.Medium
                                        color: prMa.containsMouse ? Tok.containerInk : Tok.ink }
                                    MouseArea { id: prMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: fr.startSession(modelData.m, modelData.l) }
                                }
                            }
                        }

                        // Ambient soundscape pairing
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            IndText { text: "Sound"; sz: Tok.tLabel; color: Tok.ink3 }
                            Repeater {
                                model: [
                                    { k: "off",   l: "Off" },
                                    { k: "rain",  l: "Rain" },
                                    { k: "surf",  l: "Surf" },
                                    { k: "brown", l: "Brown" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool on: fr.pickedSound === modelData.k
                                    Layout.fillWidth: true; implicitHeight: 28; radius: 14
                                    color: on ? Tok.primaryContainer : (snMa.containsMouse ? Tok.podFill : Tok.wellFill)
                                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                    IndText { anchors.centerIn: parent; text: modelData.l; sz: Tok.tLabel; font.weight: on ? Font.DemiBold : Font.Normal
                                        color: on ? Tok.containerInk : Tok.ink2 }
                                    MouseArea { id: snMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: fr.pickedSound = modelData.k }
                                }
                            }
                        }

                        Rectangle {
                            visible: fr.active
                            Layout.fillWidth: true; implicitHeight: 36; radius: 18
                            color: stpMa.containsMouse ? Tok.crit : Tok.critWash
                            Behavior on color { ColorAnimation { duration: Tok.mFast } }
                            IndText { anchors.centerIn: parent; text: "End Focus Session"; sz: Tok.tData; font.weight: Font.DemiBold
                                color: stpMa.containsMouse ? "#ffffff" : Tok.crit }
                            MouseArea { id: stpMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: fr.stopSession() }
                        }
                    }
                }
            }
        }
    }
}
