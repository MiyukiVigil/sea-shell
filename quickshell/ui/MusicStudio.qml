// sea-shell — Music Studio (Super+Alt+Q)
//
// Three Tok v2 music tools in one lazy-loaded floating studio:
//   0: Ambient Soundscape Mixer (6 offline coastal/cozy loops + presets)
//   1: Live PipeWire 6-Band Equalizer (frequency-response curve + interactive faders + presets)
//   2: Local Listening Journal & Shareable Now-Playing Lyric Cards
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

Scope {
    id: st
    property bool shown: false
    property int tab: 0                 // 0: Soundscapes | 1: Equalizer | 2: Journal
    property var player: null
    signal sfxPlay(string ev)
    signal shareCardRequested()

    readonly property string scapeScript:   Qt.resolvedUrl("sea-soundscape.py").toString().replace("file://", "")
    readonly property string eqScript:      Qt.resolvedUrl("sea-eq.py").toString().replace("file://", "")
    readonly property string journalScript: Qt.resolvedUrl("sea-music-journal.py").toString().replace("file://", "")

    // Soundscape state
    property bool scPlaying: false
    property real scMaster: 0.7
    property string scPreset: ""
    property var scCh: ({ waves: 0, rain: 0, thunder: 0, fire: 0, brown: 0, reef: 0 })

    // EQ state
    property bool eqEnabled: false
    property string eqPreset: "flat"
    property var eqBands: [0, 0, 0, 0, 0, 0]
    readonly property var eqLabels: ["60Hz", "180Hz", "500Hz", "1.5k", "4.5k", "12k"]

    // Journal state
    property int jTotal: 0
    property int jUnique: 0
    property var jTopTracks: []
    property var jTopArtists: []
    property var jRecent: []
    property string note: ""
    Timer { id: noteHide; interval: 2200; repeat: false; onTriggered: st.note = "" }
    function flash(msg) { st.note = msg; noteHide.restart() }

    function refreshAll() {
        scapeGet.running = true;
        eqGet.running = true;
        jourGet.running = true;
    }
    function open(t) {
        if (t !== undefined) st.tab = t;
        st.shown = true;
        st.refreshAll();
        st.sfxPlay("open");
    }
    function close()  { if (!st.shown) return; st.shown = false; st.sfxPlay("close") }
    function toggle() { st.shown ? st.close() : st.open() }

    function applyScapeJson(txt) {
        try {
            var j = JSON.parse(txt.trim() || "{}");
            st.scPlaying = !!j.playing;
            if (j.master !== undefined) st.scMaster = Number(j.master);
            st.scPreset = "" + (j.preset || "");
            if (j.channels) st.scCh = j.channels;
        } catch (e) {}
    }
    function applyEqJson(txt) {
        try {
            var j = JSON.parse(txt.trim() || "{}");
            st.eqEnabled = !!j.enabled;
            st.eqPreset = "" + (j.preset || "flat");
            if (Array.isArray(j.bands) && j.bands.length === 6) {
                st.eqBands = j.bands;
                if (eqCanvas) eqCanvas.requestPaint();
            }
        } catch (e) {}
    }

    Process { id: scapeGet; command: ["python3", st.scapeScript, "get"]; stdout: StdioCollector { onStreamFinished: st.applyScapeJson(text) } }
    Process { id: scapeCmd; stdout: StdioCollector { onStreamFinished: st.applyScapeJson(text) } }
    function runScape(args) {
        scapeCmd.running = false;
        scapeCmd.command = ["python3", st.scapeScript].concat(args);
        scapeCmd.running = true;
    }

    Process { id: eqGet; command: ["python3", st.eqScript, "get"]; stdout: StdioCollector { onStreamFinished: st.applyEqJson(text) } }
    Process { id: eqCmd; stdout: StdioCollector { onStreamFinished: st.applyEqJson(text) } }
    function runEq(args) {
        eqCmd.running = false;
        eqCmd.command = ["python3", st.eqScript].concat(args);
        eqCmd.running = true;
    }

    Process {
        id: jourGet
        command: ["python3", st.journalScript, "stats"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    st.jTotal = Number(j.totalPlays || 0);
                    st.jUnique = Number(j.uniqueTracks || 0);
                    st.jTopTracks = j.topTracks || [];
                    st.jTopArtists = j.topArtists || [];
                    st.jRecent = j.recent || [];
                } catch (e) {}
            }
        }
    }

    SurfaceMotion { id: motion; opened: st.shown; reduced: Tok.reducedMotion }

    PanelWindow {
        id: mWin
        readonly property real ui: Tok.uiFor(mWin.screen)
        readonly property bool live: st.shown || motion.presenting
        visible: live
        anchors { top: true; left: true; bottom: true; right: true }
        implicitWidth: 1; implicitHeight: 1
        mask: live ? allIn : noIn
        Region { id: noIn }
        Region { id: allIn; item: mWin.contentItem }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:music-studio"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: st.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        Binding { target: mWin.contentItem; property: "scale"; value: mWin.ui }

        Rectangle {
            anchors.centerIn: parent
            width: mWin.width / mWin.ui; height: mWin.height / mWin.ui
            color: Qt.rgba(0, 0, 0, Tok.light ? 0.28 : 0.48)
            opacity: motion.progress
            MouseArea { anchors.fill: parent; onClicked: st.close() }

            Item { focus: st.shown; Keys.onEscapePressed: st.close() }

            Glass {
                sheet: true
                anchors.centerIn: parent
                width: 620; height: 520
                radius: 26
                scale: 0.94 + 0.06 * motion.progress
                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    anchors { fill: parent; margins: 20 }
                    spacing: 14

                    // Header + Tabs
                    RowLayout {
                        Layout.fillWidth: true; spacing: 10
                        Rectangle {
                            implicitWidth: 34; implicitHeight: 34; radius: 11
                            color: Tok.alpha(Tok.accent, Tok.light ? 0.14 : 0.22)
                            Sym { anchors.centerIn: parent; text: "equalizer"; sz: 19; color: Tok.accent }
                        }
                        IndText { text: "Music Studio"; sz: Tok.tPanel; font.weight: Font.Bold; color: Tok.ink }
                        Item { Layout.fillWidth: true }

                        Rectangle {
                            implicitHeight: 34; implicitWidth: mTabRow.implicitWidth + 6; radius: 17; color: Tok.wellFill
                            Row {
                                id: mTabRow; anchors.centerIn: parent; spacing: 2
                                Repeater {
                                    model: [
                                        { id: 0, i: "waves",       l: "Soundscapes" },
                                        { id: 1, i: "equalizer",   l: "Equalizer" },
                                        { id: 2, i: "history",     l: "Journal" }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        readonly property bool on: st.tab === modelData.id
                                        height: 28; width: mtIn.implicitWidth + 20; radius: 14
                                        color: on ? Tok.primaryContainer : "transparent"
                                        Row {
                                            id: mtIn; anchors.centerIn: parent; spacing: 5
                                            Sym { anchors.verticalCenter: parent.verticalCenter; text: modelData.i; sz: 14; color: on ? Tok.containerInk : Tok.ink3 }
                                            IndText { anchors.verticalCenter: parent.verticalCenter; text: modelData.l; sz: Tok.tData; font.weight: on ? Font.DemiBold : Font.Medium; color: on ? Tok.containerInk : Tok.ink2 }
                                        }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { st.tab = modelData.id; if (modelData.id === 2) jourGet.running = true; st.sfxPlay("click") } }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            implicitWidth: 30; implicitHeight: 30; radius: 15
                            color: mcMa.containsMouse ? Tok.wellFill : "transparent"
                            Sym { anchors.centerIn: parent; text: "close"; sz: 16; color: Tok.ink3 }
                            MouseArea { id: mcMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: st.close() }
                        }
                    }

                    // ================= TAB 0: AMBIENT SOUNDSCAPE MIXER =================
                    ColumnLayout {
                        visible: st.tab === 0
                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12

                        // Presets + Play/Stop toggle
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Repeater {
                                model: [
                                    { id: "rainy_study",   l: "Rainy Study" },
                                    { id: "midnight_reef", l: "Midnight Reef" },
                                    { id: "cozy_hearth",   l: "Cozy Hearth" },
                                    { id: "deep_focus",    l: "Deep Focus" }
                                ]
                                Rectangle {
                                    required property var modelData
                                    readonly property bool on: st.scPlaying && st.scPreset === modelData.id
                                    implicitHeight: 30; implicitWidth: psL.implicitWidth + 20; radius: 15
                                    color: on ? Tok.primaryContainer : Tok.wellFill
                                    IndText { id: psL; anchors.centerIn: parent; text: modelData.l; sz: 11; font.weight: on ? Font.DemiBold : Font.Medium; color: on ? Tok.containerInk : Tok.ink2 }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: st.runScape(["preset", modelData.id]) }
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitHeight: 32; implicitWidth: plR.implicitWidth + 22; radius: 16
                                color: st.scPlaying ? Tok.accent : Tok.wellFill
                                Row {
                                    id: plR; anchors.centerIn: parent; spacing: 5
                                    Sym { anchors.verticalCenter: parent.verticalCenter; text: st.scPlaying ? "stop" : "play_arrow"; sz: 16; color: st.scPlaying ? Tok.accentInk : Tok.ink }
                                    IndText { anchors.verticalCenter: parent.verticalCenter; text: st.scPlaying ? "Playing" : "Start"; sz: Tok.tData; font.weight: Font.DemiBold; color: st.scPlaying ? Tok.accentInk : Tok.ink }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: st.runScape(["toggle"]) }
                            }
                        }

                        // 6 Layerable Channel Sliders (2×3 grid)
                        GridLayout {
                            Layout.fillWidth: true; Layout.fillHeight: true
                            columns: 2; rowSpacing: 10; columnSpacing: 10
                            Repeater {
                                model: [
                                    { id: "waves",   l: "Ocean Waves",     i: "waves",                 c: "#38bdf8" },
                                    { id: "rain",    l: "Soft Rain",       i: "rainy",                 c: "#60a5fa" },
                                    { id: "thunder", l: "Distant Thunder", i: "thunderstorm",          c: "#818cf8" },
                                    { id: "fire",    l: "Cozy Fireplace",  i: "local_fire_department", c: "#fb923c" },
                                    { id: "brown",   l: "Brown Noise",     i: "graphic_eq",            c: "#a78bfa" },
                                    { id: "reef",    l: "Midnight Reef",   i: "water",                 c: "#2dd4bf" }
                                ]
                                Rectangle {
                                    id: chCard
                                    required property var modelData
                                    readonly property real val: Number(st.scCh[modelData.id] || 0)
                                    Layout.fillWidth: true; Layout.fillHeight: true; radius: 18
                                    color: val > 0.01 ? Tok.podFill : Tok.wellFill
                                    border.width: val > 0.01 ? 1 : 0
                                    border.color: Tok.alpha(modelData.c, 0.45)

                                    ColumnLayout {
                                        anchors { fill: parent; margins: 14 }
                                        spacing: 10
                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            Rectangle {
                                                implicitWidth: 30; implicitHeight: 30; radius: 9
                                                color: Tok.alpha(chCard.modelData.c, Tok.light ? 0.16 : 0.24)
                                                Sym { anchors.centerIn: parent; text: chCard.modelData.i; sz: 17; color: chCard.modelData.c }
                                            }
                                            IndText { Layout.fillWidth: true; text: chCard.modelData.l; sz: Tok.tData; font.weight: Font.DemiBold; color: Tok.ink }
                                            IndText { text: Math.round(chCard.val * 100) + "%"; sz: 11; mono: true; color: chCard.val > 0.01 ? Tok.accent : Tok.ink3 }
                                        }
                                        // Tactile drag/click slider bar
                                        Rectangle {
                                            id: sTrack
                                            Layout.fillWidth: true; implicitHeight: 12; radius: 6; color: Tok.alpha(Tok.ink, 0.09)
                                            Rectangle {
                                                height: parent.height; radius: 6
                                                width: Math.max(chCard.val > 0.01 ? 12 : 0, parent.width * chCard.val)
                                                color: chCard.modelData.c
                                                Behavior on width { NumberAnimation { duration: 90 } }
                                            }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                function pick(mx) {
                                                    var v = Math.max(0, Math.min(1, mx / Math.max(1, width)));
                                                    if (v < 0.04) v = 0;
                                                    var copy = Object.assign({}, st.scCh);
                                                    copy[chCard.modelData.id] = v;
                                                    st.scCh = copy;
                                                    st.runScape(["set-channel", chCard.modelData.id, v.toFixed(2)]);
                                                }
                                                onPressed: (m) => pick(m.x)
                                                onPositionChanged: (m) => { if (pressed) pick(m.x) }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Master Volume Bar
                        RowLayout {
                            Layout.fillWidth: true; spacing: 10
                            Sym { text: "volume_up"; sz: 17; color: Tok.accent }
                            IndText { text: "Master"; sz: Tok.tData; color: Tok.ink2 }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 10; radius: 5; color: Tok.wellFill
                                Rectangle { height: parent.height; radius: 5; width: parent.width * st.scMaster; color: Tok.accent }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    function setM(mx) {
                                        var v = Math.max(0, Math.min(1, mx / Math.max(1, width)));
                                        st.scMaster = v;
                                        st.runScape(["master", v.toFixed(2)]);
                                    }
                                    onPressed: (m) => setM(m.x)
                                    onPositionChanged: (m) => { if (pressed) setM(m.x) }
                                }
                            }
                            IndText { text: Math.round(st.scMaster * 100) + "%"; sz: 11; mono: true; color: Tok.ink2 }
                        }
                    }

                    // ================= TAB 1: LIVE PIPEWIRE 6-BAND EQUALIZER =================
                    ColumnLayout {
                        visible: st.tab === 1
                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12

                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Repeater {
                                model: [
                                    { id: "flat",    l: "Flat" },
                                    { id: "bass",    l: "Bass Boost" },
                                    { id: "vocal",   l: "Vocal" },
                                    { id: "lofi",    l: "Lo-Fi" },
                                    { id: "night",   l: "Night" },
                                    { id: "concert", l: "Concert" }
                                ]
                                Rectangle {
                                    required property var modelData
                                    readonly property bool on: st.eqPreset === modelData.id && (st.eqEnabled || modelData.id === "flat")
                                    implicitHeight: 28; implicitWidth: eqL.implicitWidth + 18; radius: 14
                                    color: on ? Tok.primaryContainer : Tok.wellFill
                                    IndText { id: eqL; anchors.centerIn: parent; text: modelData.l; sz: 11; font.weight: on ? Font.DemiBold : Font.Medium; color: on ? Tok.containerInk : Tok.ink2 }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { st.runEq(["preset", modelData.id]); st.sfxPlay("click") } }
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitHeight: 28; implicitWidth: byL.implicitWidth + 20; radius: 14
                                color: st.eqEnabled ? Tok.alpha(Tok.ok, 0.22) : Tok.wellFill
                                IndText { id: byL; anchors.centerIn: parent; text: st.eqEnabled ? "EQ Active" : "Bypassed"; sz: 11; font.weight: Font.DemiBold; color: st.eqEnabled ? Tok.ok : Tok.ink3 }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: st.runEq(["bypass", st.eqEnabled ? "1" : "0"]) }
                            }
                        }

                        // Live Frequency Response Spline Curve
                        Rectangle {
                            Layout.fillWidth: true; implicitHeight: 116; radius: 18
                            color: Tok.sunken; border.width: 1; border.color: Tok.rule; clip: true
                            Canvas {
                                id: eqCanvas
                                anchors.fill: parent
                                Component.onCompleted: requestPaint()
                                onPaint: {
                                    var ctx = getContext("2d");
                                    ctx.clearRect(0, 0, width, height);
                                    var mid = height / 2;
                                    // 0 dB center line
                                    ctx.strokeStyle = Tok.alpha(Tok.ink, 0.14);
                                    ctx.lineWidth = 1;
                                    ctx.beginPath(); ctx.moveTo(16, mid); ctx.lineTo(width - 16, mid); ctx.stroke();

                                    var pts = [];
                                    for (var i = 0; i < 6; i++) {
                                        var x = 36 + (width - 72) * (i / 5);
                                        var db = st.eqEnabled ? Number(st.eqBands[i] || 0) : 0;
                                        var y = mid - (db / 12.0) * (height * 0.38);
                                        pts.push({ x: x, y: y });
                                    }
                                    // Filled area under curve
                                    ctx.beginPath();
                                    ctx.moveTo(pts[0].x, mid);
                                    ctx.lineTo(pts[0].x, pts[0].y);
                                    for (var k = 0; k < pts.length - 1; k++) {
                                        var mx = (pts[k].x + pts[k + 1].x) / 2;
                                        var my = (pts[k].y + pts[k + 1].y) / 2;
                                        ctx.quadraticCurveTo(pts[k].x, pts[k].y, mx, my);
                                    }
                                    ctx.lineTo(pts[5].x, pts[5].y);
                                    ctx.lineTo(pts[5].x, mid);
                                    ctx.closePath();
                                    ctx.fillStyle = Tok.alpha(Tok.accent, st.eqEnabled ? 0.22 : 0.08);
                                    ctx.fill();

                                    // Curve stroke
                                    ctx.beginPath();
                                    ctx.moveTo(pts[0].x, pts[0].y);
                                    for (var j = 0; j < pts.length - 1; j++) {
                                        var mx2 = (pts[j].x + pts[j + 1].x) / 2;
                                        var my2 = (pts[j].y + pts[j + 1].y) / 2;
                                        ctx.quadraticCurveTo(pts[j].x, pts[j].y, mx2, my2);
                                    }
                                    ctx.lineTo(pts[5].x, pts[5].y);
                                    ctx.strokeStyle = st.eqEnabled ? Tok.accent : Tok.ink3;
                                    ctx.lineWidth = 2.6; ctx.stroke();

                                    // Control dots
                                    for (var d = 0; d < pts.length; d++) {
                                        ctx.beginPath(); ctx.arc(pts[d].x, pts[d].y, 4.5, 0, Math.PI * 2);
                                        ctx.fillStyle = st.eqEnabled ? Tok.accent : Tok.ink3; ctx.fill();
                                    }
                                }
                            }
                        }

                        // 6 Interactive Vertical dB Faders
                        RowLayout {
                            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12
                            Repeater {
                                model: 6
                                ColumnLayout {
                                    id: fCol
                                    required property int index
                                    readonly property real db: Number(st.eqBands[index] || 0)
                                    Layout.fillWidth: true; Layout.fillHeight: true; spacing: 6

                                    IndText {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: (fCol.db > 0 ? "+" : "") + fCol.db.toFixed(1)
                                        sz: 10; mono: true; font.weight: Font.Bold
                                        color: fCol.db !== 0 && st.eqEnabled ? Tok.accent : Tok.ink3
                                    }
                                    Item {
                                        Layout.fillWidth: true; Layout.fillHeight: true
                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: 10; height: parent.height; radius: 5; color: Tok.wellFill
                                            // Zero line tick
                                            Rectangle { anchors.verticalCenter: parent.verticalCenter; x: -4; width: 18; height: 1; color: Tok.rule }
                                            // Active fill from center
                                            Rectangle {
                                                readonly property real frac: fCol.db / 12.0
                                                width: parent.width; radius: 5; color: st.eqEnabled ? Tok.accent : Tok.ink3
                                                y: frac >= 0 ? (parent.height / 2 - frac * parent.height / 2) : (parent.height / 2)
                                                height: Math.max(4, Math.abs(frac) * parent.height / 2)
                                            }
                                            // Handle thumb
                                            Rectangle {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                y: Math.max(0, Math.min(parent.height - 14, (1 - (fCol.db + 12) / 24) * (parent.height - 14)))
                                                width: 18; height: 14; radius: 7
                                                color: Tok.surface; border.width: 2; border.color: Tok.accent
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            function setBand(my) {
                                                var norm = 1 - Math.max(0, Math.min(1, my / Math.max(1, height)));
                                                var dbVal = Math.round((norm * 24 - 12) * 2) / 2;
                                                var arr = st.eqBands.slice();
                                                arr[fCol.index] = dbVal;
                                                st.eqBands = arr;
                                                st.eqEnabled = true;
                                                eqCanvas.requestPaint();
                                                st.runEq(["band", "" + fCol.index, dbVal.toFixed(1)]);
                                            }
                                            onPressed: (m) => setBand(m.y)
                                            onPositionChanged: (m) => { if (pressed) setBand(m.y) }
                                        }
                                    }
                                    IndText { Layout.alignment: Qt.AlignHCenter; text: st.eqLabels[fCol.index]; sz: 11; mono: true; color: Tok.ink2 }
                                }
                            }
                        }
                        IndText { Layout.alignment: Qt.AlignHCenter; text: "Powered natively by PipeWire filter-chain (0% CPU when Bypassed or Flat)"; sz: 10; color: Tok.ink3 }
                    }

                    // ================= TAB 2: LISTENING JOURNAL & SONG CARDS =================
                    ColumnLayout {
                        visible: st.tab === 2
                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12

                        // KPI Summary + Share Current Song Card Button
                        RowLayout {
                            Layout.fillWidth: true; spacing: 10
                            Rectangle {
                                implicitHeight: 46; implicitWidth: 118; radius: 14; color: Tok.wellFill
                                Column {
                                    anchors.centerIn: parent
                                    IndText { anchors.horizontalCenter: parent.horizontalCenter; text: "" + st.jTotal; sz: 18; mono: true; font.weight: Font.Bold; color: Tok.accent }
                                    IndText { anchors.horizontalCenter: parent.horizontalCenter; text: "Total Plays"; sz: 10; color: Tok.ink3 }
                                }
                            }
                            Rectangle {
                                implicitHeight: 46; implicitWidth: 118; radius: 14; color: Tok.wellFill
                                Column {
                                    anchors.centerIn: parent
                                    IndText { anchors.horizontalCenter: parent.horizontalCenter; text: "" + st.jUnique; sz: 18; mono: true; font.weight: Font.Bold; color: Tok.seaTone }
                                    IndText { anchors.horizontalCenter: parent.horizontalCenter; text: "Unique Tracks"; sz: 10; color: Tok.ink3 }
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitHeight: 40; implicitWidth: shCardRow.implicitWidth + 26; radius: 20
                                color: Tok.accent
                                Row {
                                    id: shCardRow; anchors.centerIn: parent; spacing: 6
                                    Sym { anchors.verticalCenter: parent.verticalCenter; text: "share"; sz: 16; color: Tok.accentInk }
                                    IndText { anchors.verticalCenter: parent.verticalCenter; text: "Copy Song Card"; sz: Tok.tData; font.weight: Font.DemiBold; color: Tok.accentInk }
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: { st.shareCardRequested(); st.flash("Song Card copied to clipboard!") }
                                }
                            }
                        }

                        // Top Artists chips
                        Flow {
                            visible: st.jTopArtists.length > 0
                            Layout.fillWidth: true; spacing: 6
                            Repeater {
                                model: st.jTopArtists
                                Rectangle {
                                    required property var modelData
                                    height: 26; width: taR.implicitWidth + 18; radius: 13; color: Tok.primaryContainer
                                    Row {
                                        id: taR; anchors.centerIn: parent; spacing: 5
                                        IndText { text: modelData.artist; sz: 11; font.weight: Font.DemiBold; color: Tok.containerInk }
                                        IndText { text: modelData.plays + "×"; sz: 10; mono: true; color: Tok.alpha(Tok.containerInk, 0.72) }
                                    }
                                }
                            }
                        }

                        // Top Tracks & Recently Played Split
                        RowLayout {
                            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12

                            // Top Tracks
                            Rectangle {
                                Layout.fillWidth: true; Layout.fillHeight: true; radius: 18; color: Tok.wellFill; clip: true
                                ColumnLayout {
                                    anchors { fill: parent; margins: 12 }
                                    spacing: 6
                                    IndText { text: "Most Played"; sz: Tok.tData; font.weight: Font.Bold; color: Tok.ink }
                                    Repeater {
                                        model: st.jTopTracks
                                        RowLayout {
                                            required property var modelData
                                            Layout.fillWidth: true; spacing: 8
                                            ColumnLayout {
                                                Layout.fillWidth: true; spacing: 0
                                                IndText { Layout.fillWidth: true; text: modelData.title; sz: 12; font.weight: Font.Medium; color: Tok.ink; elide: Text.ElideRight }
                                                IndText { Layout.fillWidth: true; text: modelData.artist || ""; sz: 10; color: Tok.ink3; elide: Text.ElideRight }
                                            }
                                            IndText { text: modelData.plays + "×"; sz: 11; mono: true; font.weight: Font.Bold; color: Tok.accent }
                                        }
                                    }
                                    IndText { visible: st.jTopTracks.length === 0; text: "Tracks log automatically as you listen."; sz: 11; color: Tok.ink3 }
                                    Item { Layout.fillHeight: true }
                                }
                            }

                            // Recent History
                            Rectangle {
                                Layout.fillWidth: true; Layout.fillHeight: true; radius: 18; color: Tok.wellFill; clip: true
                                ColumnLayout {
                                    anchors { fill: parent; margins: 12 }
                                    spacing: 6
                                    IndText { text: "Recently Played"; sz: Tok.tData; font.weight: Font.Bold; color: Tok.ink }
                                    Repeater {
                                        model: st.jRecent.slice(0, 7)
                                        ColumnLayout {
                                            required property var modelData
                                            Layout.fillWidth: true; spacing: 0
                                            IndText { Layout.fillWidth: true; text: modelData.title || ""; sz: 12; font.weight: Font.Medium; color: Tok.ink; elide: Text.ElideRight }
                                            IndText { Layout.fillWidth: true; text: modelData.artist || ""; sz: 10; color: Tok.ink3; elide: Text.ElideRight }
                                        }
                                    }
                                    IndText { visible: st.jRecent.length === 0; text: "No listening history yet."; sz: 11; color: Tok.ink3 }
                                    Item { Layout.fillHeight: true }
                                }
                            }
                        }

                        IndText {
                            visible: st.note.length > 0
                            Layout.alignment: Qt.AlignHCenter
                            text: st.note; sz: 11; font.weight: Font.DemiBold; color: Tok.ok
                        }
                    }
                }
            }
        }
    }
}
