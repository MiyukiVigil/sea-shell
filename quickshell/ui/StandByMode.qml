// sea-shell — StandBy Desk-Clock Mode (Super+Alt+B)
//
// Full-screen ambient nightstand / desk display with 4 swipeable Tok v2 faces:
//   0: Split-Flap Flip Clock · 1: Ocean Tide & Live Moon Phase · 2: Vinyl Now Playing · 3: Desk Hub
// Press ← / → to switch faces, Space/Esc or click Exit to leave immediately.
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

Scope {
    id: sb
    property bool shown: false
    property int face: 0                // 0 Flip | 1 Tide & Moon | 2 Vinyl | 3 Desk Hub
    property var player: null
    property string wxTemp: ""
    property string wxCond: ""
    property int batPct: -1
    property bool batCharging: false
    property real cpuTemp: 0
    signal sfxPlay(string ev)

    property string hh: "00"
    property string mm: "00"
    property string ss: "00"
    property string dateStr: ""
    property real moonAge: 0            // 0..29.53 days
    property string moonName: ""
    property int moonIllum: 0

    function refreshClock() {
        var now = new Date();
        sb.hh = (now.getHours() < 10 ? "0" : "") + now.getHours();
        sb.mm = (now.getMinutes() < 10 ? "0" : "") + now.getMinutes();
        sb.ss = (now.getSeconds() < 10 ? "0" : "") + now.getSeconds();
        sb.dateStr = Qt.formatDate(now, "dddd, d MMMM");
        // Accurate synodic moon phase from known new moon reference (2000-01-06 18:14 UTC)
        var synodic = 29.53058867;
        var days = (now.getTime() / 86400000) - 10962.7597;
        var age = ((days % synodic) + synodic) % synodic;
        sb.moonAge = age;
        sb.moonIllum = Math.round((1 - Math.cos(2 * Math.PI * age / synodic)) * 50);
        if (age < 1.85 || age > 27.68) sb.moonName = "New Moon";
        else if (age < 5.54)  sb.moonName = "Waxing Crescent";
        else if (age < 9.23)  sb.moonName = "First Quarter";
        else if (age < 12.92) sb.moonName = "Waxing Gibbous";
        else if (age < 16.61) sb.moonName = "Full Moon";
        else if (age < 20.30) sb.moonName = "Waning Gibbous";
        else if (age < 23.99) sb.moonName = "Last Quarter";
        else sb.moonName = "Waning Crescent";
    }

    function open()   { sb.refreshClock(); sb.shown = true; sb.sfxPlay("open") }
    function close()  { if (!sb.shown) return; sb.shown = false; sb.sfxPlay("close") }
    function toggle() { sb.shown ? sb.close() : sb.open() }
    function stepFace(d) {
        sb.face = (sb.face + d + 4) % 4;
        sb.sfxPlay("click");
    }

    Timer { interval: 1000; running: sb.shown; repeat: true; onTriggered: sb.refreshClock() }

    SurfaceMotion { id: motion; opened: sb.shown; reduced: Tok.reducedMotion }

    PanelWindow {
        id: sWin
        readonly property real ui: Tok.uiFor(sWin.screen)
        readonly property bool live: sb.shown || motion.presenting
        visible: live
        anchors { top: true; left: true; bottom: true; right: true }
        implicitWidth: 1; implicitHeight: 1
        mask: live ? allIn : noIn
        Region { id: noIn }
        Region { id: allIn; item: sWin.contentItem }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:standby"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: sb.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        Binding { target: sWin.contentItem; property: "scale"; value: sWin.ui }

        Rectangle {
            id: stage
            anchors.centerIn: parent
            width: sWin.width / sWin.ui; height: sWin.height / sWin.ui
            color: Tok.light ? Qt.tint("#0b0f17", Tok.alpha(Tok.accent, 0.08)) : "#080b10"
            opacity: motion.progress

            // Soft ambient accent aura
            Rectangle {
                anchors.centerIn: parent
                width: Math.min(parent.width, parent.height) * 0.9
                height: width; radius: width / 2
                color: Tok.alpha(Tok.accent, 0.07)
            }

            Item {
                focus: sb.shown
                Keys.onEscapePressed: sb.close()
                Keys.onLeftPressed: sb.stepFace(-1)
                Keys.onRightPressed: sb.stepFace(1)
                Keys.onSpacePressed: {
                    if (sb.face === 2 && sb.player) sb.player.togglePlaying();
                    else sb.stepFace(1);
                }
            }

            // Top status strip
            RowLayout {
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 28 }
                Row {
                    spacing: 10
                    Rectangle {
                        height: 28; width: dtRow.implicitWidth + 20; radius: 14
                        color: Qt.rgba(1, 1, 1, 0.07)
                        Row {
                            id: dtRow; anchors.centerIn: parent; spacing: 6
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: "bedtime"; sz: 15; color: Tok.accent }
                            IndText { anchors.verticalCenter: parent.verticalCenter; text: sb.dateStr; sz: Tok.tData; color: "#e8eef7" }
                        }
                    }
                    Rectangle {
                        visible: sb.wxTemp.length > 0
                        height: 28; width: wxRow.implicitWidth + 20; radius: 14
                        color: Qt.rgba(1, 1, 1, 0.07)
                        Row {
                            id: wxRow; anchors.centerIn: parent; spacing: 6
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: "partly_cloudy_day"; sz: 15; color: Tok.seaTone }
                            IndText { anchors.verticalCenter: parent.verticalCenter; text: sb.wxTemp + (sb.wxCond ? " · " + sb.wxCond : ""); sz: Tok.tData; color: "#d4dce8" }
                        }
                    }
                }
                Item { Layout.fillWidth: true }
                Row {
                    spacing: 10
                    Rectangle {
                        visible: sb.batPct >= 0
                        height: 28; width: btRow.implicitWidth + 18; radius: 14
                        color: Qt.rgba(1, 1, 1, 0.07)
                        Row {
                            id: btRow; anchors.centerIn: parent; spacing: 5
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: sb.batCharging ? "battery_charging_full" : "battery_full"; sz: 15; color: sb.batCharging ? Tok.ok : "#d4dce8" }
                            IndText { anchors.verticalCenter: parent.verticalCenter; text: sb.batPct + "%"; sz: Tok.tData; mono: true; color: "#e8eef7" }
                        }
                    }
                    Rectangle {
                        height: 28; width: exRow.implicitWidth + 20; radius: 14
                        color: exMa.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.08)
                        Row {
                            id: exRow; anchors.centerIn: parent; spacing: 5
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: "close"; sz: 14; color: "#e8eef7" }
                            IndText { anchors.verticalCenter: parent.verticalCenter; text: "Exit"; sz: Tok.tData; color: "#e8eef7" }
                        }
                        MouseArea { id: exMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sb.close() }
                    }
                }
            }

            // ================= FACE 0: SPLIT-FLAP FLIP CLOCK =================
            Row {
                visible: sb.face === 0
                anchors.centerIn: parent
                spacing: 22

                Repeater {
                    model: [sb.hh, sb.mm]
                    Rectangle {
                        required property string modelData
                        width: 248; height: 264; radius: 32
                        color: "#141923"
                        border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.08)
                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            font.family: Tok.mono; font.pixelSize: 156; font.weight: Font.Bold
                            color: "#f2f6ff"
                        }
                        // Split-flap crease
                        Rectangle {
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                            height: 3; color: "#070a0f"
                        }
                    }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 14
                    Rectangle {
                        width: 82; height: 82; radius: 22
                        color: Tok.alpha(Tok.accent, 0.22)
                        border.width: 1; border.color: Tok.alpha(Tok.accent, 0.5)
                        Text {
                            anchors.centerIn: parent
                            text: sb.ss
                            font.family: Tok.mono; font.pixelSize: 34; font.weight: Font.Bold
                            color: Tok.accent
                        }
                    }
                    IndText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "SECONDS"; sz: 10; mono: true; color: "#7f8aa3"
                    }
                }
            }

            // ================= FACE 1: OCEAN TIDE & LIVE MOON PHASE =================
            Item {
                visible: sb.face === 1
                anchors.centerIn: parent
                width: 680; height: 340

                RowLayout {
                    anchors.fill: parent; spacing: 44

                    // Live lunar disc drawn via Canvas
                    Item {
                        Layout.preferredWidth: 220; Layout.preferredHeight: 220
                        Canvas {
                            id: moonCanvas
                            anchors.fill: parent
                            property real age: sb.moonAge
                            onAgeChanged: requestPaint()
                            Component.onCompleted: requestPaint()
                            onPaint: {
                                var ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                var r = 90, cx = width / 2, cy = height / 2;
                                // Dark side
                                ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2);
                                ctx.fillStyle = "#171d29"; ctx.fill();
                                // Lit portion based on synodic phase (Qt Canvas-safe scaled arc, zero ellipse quirk)
                                var phase = (sb.moonAge / 29.53058867) * Math.PI * 2;
                                var waxing = sb.moonAge <= 14.765;
                                var k = Math.cos(phase); // +1 new, 0 quarter, -1 full
                                ctx.save();
                                ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2); ctx.clip();
                                // 1. Lit semicircle (right half while waxing, left half while waning)
                                ctx.fillStyle = "#eef4ff";
                                ctx.beginPath();
                                ctx.arc(cx, cy, r, waxing ? -Math.PI / 2 : Math.PI / 2, waxing ? Math.PI / 2 : -Math.PI / 2, false);
                                ctx.closePath();
                                ctx.fill();
                                // 2. Terminator semi-ellipse: adds light when gibbous (k < 0), masks dark when crescent (k > 0)
                                ctx.save();
                                ctx.translate(cx, cy);
                                ctx.scale(Math.max(0.001, Math.abs(k)), 1);
                                ctx.beginPath();
                                ctx.arc(0, 0, r, 0, Math.PI * 2);
                                ctx.fillStyle = (k < 0) ? "#eef4ff" : "#171d29";
                                ctx.fill();
                                ctx.restore();
                                ctx.restore();
                                // Outer rim
                                ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2);
                                ctx.lineWidth = 2; ctx.strokeStyle = Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, 0.45);
                                ctx.stroke();
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 10
                        Text {
                            text: sb.hh + ":" + sb.mm
                            font.family: Tok.mono; font.pixelSize: 96; font.weight: Font.Bold
                            color: "#f2f6ff"
                        }
                        IndText { text: sb.moonName + " · " + sb.moonIllum + "% illuminated"; sz: Tok.tPanel; font.weight: Font.DemiBold; color: Tok.accent }
                        IndText { text: sb.dateStr + (sb.wxTemp ? "  ·  " + sb.wxTemp : ""); sz: Tok.tBody; color: "#9aa6bf" }
                    }
                }
            }

            // ================= FACE 2: NOW PLAYING VINYL =================
            Row {
                visible: sb.face === 2
                anchors.centerIn: parent
                spacing: 48

                Rectangle {
                    id: sbVinyl
                    width: 260; height: 260; radius: 130
                    color: "#151820"; border.width: 2; border.color: "#2c3140"
                    RotationAnimator on rotation {
                        from: sbVinyl.rotation; to: sbVinyl.rotation + 360
                        duration: 3800; loops: Animation.Infinite
                        running: sb.shown && sb.face === 2 && !!(sb.player && sb.player.isPlaying) && !Tok.reducedMotion
                    }
                    Repeater {
                        model: [112, 96, 80, 64]
                        Rectangle {
                            required property int modelData
                            anchors.centerIn: parent; width: modelData * 2; height: modelData * 2; radius: modelData
                            color: "transparent"; border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.06)
                        }
                    }
                    ClippingRectangle {
                        anchors.centerIn: parent; width: 110; height: 110; radius: 55; color: Tok.primaryContainer
                        Image {
                            anchors.fill: parent
                            visible: !!(sb.player && sb.player.trackArtUrl)
                            source: sb.player && sb.player.trackArtUrl ? ("" + sb.player.trackArtUrl) : ""
                            fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 220
                        }
                        Sym { anchors.centerIn: parent; visible: !(sb.player && sb.player.trackArtUrl); text: "music_note"; sz: 42; color: Tok.containerInk }
                    }
                    Rectangle { anchors.centerIn: parent; width: 14; height: 14; radius: 7; color: "#080b10" }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12; width: 340
                    Text { text: sb.hh + ":" + sb.mm; font.family: Tok.mono; font.pixelSize: 44; font.weight: Font.Bold; color: Tok.accent }
                    IndText {
                        width: parent.width; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.WordWrap
                        text: (sb.player && sb.player.trackTitle) ? ("" + sb.player.trackTitle) : "No music playing"
                        sz: 24; font.weight: Font.Bold; color: "#f2f6ff"
                    }
                    IndText {
                        width: parent.width; elide: Text.ElideRight
                        text: (sb.player && sb.player.trackArtist) ? ("" + sb.player.trackArtist) : "Start any media player"
                        sz: 15; color: "#9aa6bf"
                    }
                    Row {
                        spacing: 14; topPadding: 8
                        Rectangle {
                            width: 44; height: 44; radius: 22; color: Qt.rgba(1, 1, 1, 0.08)
                            Sym { anchors.centerIn: parent; text: "skip_previous"; sz: 22; color: "#eef4ff" }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (sb.player) sb.player.previous() }
                        }
                        Rectangle {
                            width: 52; height: 52; radius: 26; color: Tok.accent
                            Sym { anchors.centerIn: parent; text: (sb.player && sb.player.isPlaying) ? "pause" : "play_arrow"; sz: 26; color: Tok.accentInk }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (sb.player) sb.player.togglePlaying() }
                        }
                        Rectangle {
                            width: 44; height: 44; radius: 22; color: Qt.rgba(1, 1, 1, 0.08)
                            Sym { anchors.centerIn: parent; text: "skip_next"; sz: 22; color: "#eef4ff" }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (sb.player) sb.player.next() }
                        }
                    }
                }
            }

            // ================= FACE 3: DESK HUB (Clock + Weather + Telemetry) =================
            Row {
                visible: sb.face === 3
                anchors.centerIn: parent
                spacing: 24

                Rectangle {
                    width: 320; height: 240; radius: 28; color: "#131822"; border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.08)
                    Column {
                        anchors.centerIn: parent; spacing: 8
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: sb.hh + ":" + sb.mm; font.family: Tok.mono; font.pixelSize: 72; font.weight: Font.Bold; color: "#f2f6ff" }
                        IndText { anchors.horizontalCenter: parent.horizontalCenter; text: sb.dateStr; sz: 14; color: Tok.accent }
                    }
                }
                Rectangle {
                    width: 320; height: 240; radius: 28; color: "#131822"; border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.08)
                    Column {
                        anchors.centerIn: parent; spacing: 10
                        Sym { anchors.horizontalCenter: parent.horizontalCenter; text: "partly_cloudy_day"; sz: 42; color: Tok.seaTone }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: sb.wxTemp || "--°"; font.family: Tok.mono; font.pixelSize: 44; font.weight: Font.Bold; color: "#f2f6ff" }
                        IndText { anchors.horizontalCenter: parent.horizontalCenter; text: sb.wxCond || "Weather idle"; sz: 13; color: "#9aa6bf" }
                        IndText { anchors.horizontalCenter: parent.horizontalCenter; text: (sb.cpuTemp > 0 ? ("CPU " + Math.round(sb.cpuTemp) + "°C") : "") + (sb.batPct >= 0 ? ("  ·  Battery " + sb.batPct + "%") : ""); sz: 12; mono: true; color: "#7f8aa3" }
                    }
                }
            }

            // Bottom Face Switcher Pills
            Row {
                anchors { bottom: parent.bottom; bottomMargin: 32; horizontalCenter: parent.horizontalCenter }
                spacing: 8
                Repeater {
                    model: [
                        { id: 0, icon: "schedule", label: "Flip Clock" },
                        { id: 1, icon: "dark_mode", label: "Tide & Moon" },
                        { id: 2, icon: "album", label: "Vinyl" },
                        { id: 3, icon: "dashboard", label: "Desk Hub" }
                    ]
                    Rectangle {
                        required property var modelData
                        readonly property bool on: sb.face === modelData.id
                        height: 34; width: fRow.implicitWidth + 24; radius: 17
                        color: on ? Tok.accent : Qt.rgba(1, 1, 1, 0.08)
                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                        Row {
                            id: fRow; anchors.centerIn: parent; spacing: 6
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: modelData.icon; sz: 15; color: on ? Tok.accentInk : "#c6d0e3" }
                            IndText { anchors.verticalCenter: parent.verticalCenter; text: modelData.label; sz: Tok.tData; font.weight: on ? Font.DemiBold : Font.Medium; color: on ? Tok.accentInk : "#c6d0e3" }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { sb.face = modelData.id; sb.sfxPlay("click") } }
                    }
                }
            }
        }
    }
}
