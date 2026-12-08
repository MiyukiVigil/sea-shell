// sea-shell — Full-Screen Concert / Album Immersion Visualizer (Super+Alt+J)
//
// Apple Music / Canvas-style music stage with:
//  · Drifting blurred album-art colour backdrop
//  · Large beat-pulsing cover art + full transport + 1-click Share Song Card
//  · 4 live CAVA visualizers: Ocean Tide Wave · Radial Beat Halo · Symmetric Bars · Bass Starfield
//  · Large auto-scrolling synced karaoke lyrics (click any line to seek!)
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

Scope {
    id: conc
    property bool shown: false
    property int vizMode: 0             // 0: Tide Wave | 1: Radial Halo | 2: Symmetric Bars | 3: Bass Starfield
    property var player: null
    property var viz: []
    property var lyrics: []
    property int lyrIdx: -1
    property string lyricsState: "idle"
    signal sfxPlay(string ev)
    signal shareCardRequested()
    signal requestLyrics()

    readonly property bool playing: !!(conc.player && conc.player.isPlaying)
    readonly property string title: (conc.player && conc.player.trackTitle) ? ("" + conc.player.trackTitle) : "Nothing playing"
    readonly property string artist: (conc.player && conc.player.trackArtist) ? ("" + conc.player.trackArtist) : "Play music to start Concert Mode"
    readonly property string album: (conc.player && conc.player.trackAlbum) ? ("" + conc.player.trackAlbum) : ""
    readonly property string artUrl: (conc.player && conc.player.trackArtUrl) ? ("" + conc.player.trackArtUrl) : ""

    function open()   { conc.shown = true; conc.requestLyrics(); conc.sfxPlay("open") }
    function close()  { if (!conc.shown) return; conc.shown = false; conc.sfxPlay("close") }
    function toggle() { conc.shown ? conc.close() : conc.open() }

    property real phase: 0
    property real bass: 0
    property var smoothBars: []
    property var stars: []

    function seedStars() {
        var arr = [];
        for (var i = 0; i < 42; i++) {
            arr.push({
                ang: Math.random() * Math.PI * 2,
                dist: 0.08 + Math.random() * 0.92,
                r: 1.8 + Math.random() * 3.0,
                spd: 0.004 + Math.random() * 0.008
            });
        }
        conc.stars = arr;
    }
    Component.onCompleted: conc.seedStars()

    Timer {
        interval: 30; running: conc.shown && !Tok.reducedMotion; repeat: true
        onTriggered: {
            conc.phase += 0.055;
            // Temporal smoothing (fast attack, silky release) + gentle spatial blur across CAVA bars
            var raw = (conc.viz && conc.viz.length) ? conc.viz : [];
            var count = Math.max(16, raw.length);
            var prev = conc.smoothBars;
            var next = new Array(count);
            for (var i = 0; i < count; i++) {
                var target = 0.04;
                if (raw.length && conc.playing) {
                    target = Math.max(0.03, Math.min(1.0, Number(raw[Math.floor(i * raw.length / count)] || 0) / 100.0));
                } else if (conc.playing) {
                    target = 0.14 + 0.16 * Math.abs(Math.sin(conc.phase * 1.4 + i * 0.45));
                }
                var old = (prev && i < prev.length) ? prev[i] : target;
                var rate = target > old ? 0.34 : 0.14;
                next[i] = old + (target - old) * rate;
            }
            // Light 3-tap spatial smoothing so adjacent frequency bands flow instead of stepping
            var blurred = new Array(count);
            for (var j = 0; j < count; j++) {
                var a = next[Math.max(0, j - 1)];
                var c = next[j];
                var d = next[Math.min(count - 1, j + 1)];
                blurred[j] = a * 0.25 + c * 0.50 + d * 0.25;
            }
            conc.smoothBars = blurred;

            // Compute live bass energy from first 4 smoothed bars
            var b = 0;
            for (var bi = 0; bi < Math.min(4, blurred.length); bi++) b += blurred[bi];
            b = Math.min(1, b / 4.0);
            conc.bass = conc.bass * 0.65 + b * 0.35;

            if (conc.vizMode === 3) {
                var st = conc.stars;
                for (var s = 0; s < st.length; s++) {
                    st[s].dist += st[s].spd * (1 + conc.bass * 4.5);
                    if (st[s].dist > 1.05) { st[s].dist = 0.05; st[s].ang = Math.random() * Math.PI * 2 }
                }
            }
            if (stageViz) stageViz.requestPaint();
        }
    }

    SurfaceMotion { id: motion; opened: conc.shown; reduced: Tok.reducedMotion }

    PanelWindow {
        id: cWin
        readonly property real ui: Tok.uiFor(cWin.screen)
        readonly property bool live: conc.shown || motion.presenting
        visible: live
        anchors { top: true; left: true; bottom: true; right: true }
        implicitWidth: 1; implicitHeight: 1
        mask: live ? allIn : noIn
        Region { id: noIn }
        Region { id: allIn; item: cWin.contentItem }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:concert"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: conc.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        Binding { target: cWin.contentItem; property: "scale"; value: cWin.ui }

        Rectangle {
            id: backdrop
            anchors.centerIn: parent
            width: cWin.width / cWin.ui; height: cWin.height / cWin.ui
            color: "#090c14"
            opacity: motion.progress

            // Drifting blurred album-art atmospheric wash
            Image {
                anchors.fill: parent
                visible: conc.artUrl.length > 0
                source: conc.artUrl
                fillMode: Image.PreserveAspectCrop
                smooth: true
                sourceSize.width: 32; sourceSize.height: 32
                opacity: 0.36
                scale: 1.08 + 0.05 * Math.sin(conc.phase * 0.25)
            }
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(8/255, 11/255, 18/255, 0.62) }
                    GradientStop { position: 1.0; color: Qt.rgba(8/255, 11/255, 18/255, 0.90) }
                }
            }

            // Full-stage live CAVA Visualizer Canvas
            Canvas {
                id: stageViz
                anchors.fill: parent
                onPaint: {
                    var ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    var bars = (conc.smoothBars && conc.smoothBars.length) ? conc.smoothBars : [];
                    var n = Math.max(16, bars.length);
                    // Smooth cosine-interpolated frequency sampler at normalized t in [0, 1]
                    function sampleSmooth(t) {
                        if (!bars.length) return 0.05;
                        var f = Math.max(0, Math.min(1, t)) * (bars.length - 1);
                        var i0 = Math.floor(f);
                        var i1 = Math.min(bars.length - 1, i0 + 1);
                        var mu = 0.5 - 0.5 * Math.cos((f - i0) * Math.PI);
                        return bars[i0] * (1 - mu) + bars[i1] * mu;
                    }
                    function barVal(i) { return sampleSmooth(i / Math.max(1, n - 1)); }

                    if (conc.vizMode === 0) {
                        // Silky 3-layer liquid Ocean Tide Waves with quadratic Bezier curves & crest glow
                        var layers = [
                            { base: 132, amp: 88,  freq: 2.3, spd: 0.75, off: 0.0, mirror: false, col: Tok.accent,  aTop: 0.26, aBot: 0.04, glow: 0.22 },
                            { base: 96,  amp: 68,  freq: 3.1, spd: 1.15, off: 1.9, mirror: true,  col: Tok.seaTone, aTop: 0.34, aBot: 0.08, glow: 0.28 },
                            { base: 62,  amp: 46,  freq: 4.0, spd: 1.55, off: 3.7, mirror: false, col: Tok.accent,  aTop: 0.40, aBot: 0.14, glow: 0.45 }
                        ];
                        var ptsN = 18;
                        for (var li = 0; li < layers.length; li++) {
                            var L = layers[li];
                            var pts = [];
                            for (var pi = 0; pi <= ptsN; pi++) {
                                var t = pi / ptsN;
                                var px = t * width;
                                // Gentle edge-tapered envelope + symmetric spectrum sampling so bass/mids ripple organically
                                var st = L.mirror ? Math.abs(2 * t - 1) : (1 - Math.abs(2 * t - 1));
                                var energy = sampleSmooth(st * 0.85);
                                var swell = Math.sin(t * Math.PI * L.freq + conc.phase * L.spd + L.off) * (12 + energy * 18)
                                          + Math.sin(t * Math.PI * (L.freq * 1.7) - conc.phase * (L.spd * 0.8) + L.off * 0.6) * 7;
                                var py = height - L.base - energy * L.amp - swell;
                                pts.push({ x: px, y: py });
                            }

                            // Fill smooth Bezier wave body with vertical translucent gradient
                            var grad = ctx.createLinearGradient(0, height - L.base - L.amp - 30, 0, height);
                            grad.addColorStop(0.0, Qt.rgba(L.col.r, L.col.g, L.col.b, L.aTop));
                            grad.addColorStop(1.0, Qt.rgba(L.col.r, L.col.g, L.col.b, L.aBot));

                            ctx.beginPath();
                            ctx.moveTo(0, height);
                            ctx.lineTo(pts[0].x, pts[0].y);
                            for (var k = 0; k < pts.length - 1; k++) {
                                var mx = (pts[k].x + pts[k + 1].x) * 0.5;
                                var my = (pts[k].y + pts[k + 1].y) * 0.5;
                                ctx.quadraticCurveTo(pts[k].x, pts[k].y, mx, my);
                            }
                            ctx.lineTo(pts[pts.length - 1].x, pts[pts.length - 1].y);
                            ctx.lineTo(width, height);
                            ctx.closePath();
                            ctx.fillStyle = grad;
                            ctx.fill();

                            // Subtle luminous crest line along the wave ridge
                            ctx.beginPath();
                            ctx.moveTo(pts[0].x, pts[0].y);
                            for (var c = 0; c < pts.length - 1; c++) {
                                var cmx = (pts[c].x + pts[c + 1].x) * 0.5;
                                var cmy = (pts[c].y + pts[c + 1].y) * 0.5;
                                ctx.quadraticCurveTo(pts[c].x, pts[c].y, cmx, cmy);
                            }
                            ctx.lineTo(pts[pts.length - 1].x, pts[pts.length - 1].y);
                            ctx.strokeStyle = Qt.rgba(
                                Math.min(1, L.col.r + 0.25),
                                Math.min(1, L.col.g + 0.25),
                                Math.min(1, L.col.b + 0.25),
                                L.glow
                            );
                            ctx.lineWidth = li === 2 ? 2.0 : 1.3;
                            ctx.stroke();
                        }
                    } else if (conc.vizMode === 1) {
                        // Radial Beat Halo centered on left cover stage
                        var stageW = Math.min(1180, width - 140);
                        var cx = (width - stageW) / 2 + 190, cy = height * 0.44, r0 = 175;
                        for (var k = 0; k < 48; k++) {
                            var ang = (k / 48) * Math.PI * 2 + conc.phase * 0.15;
                            var v = barVal(k % n);
                            var len = 10 + v * 95;
                            ctx.strokeStyle = Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, 0.28 + v * 0.62);
                            ctx.lineWidth = 4; ctx.lineCap = "round";
                            ctx.beginPath();
                            ctx.moveTo(cx + Math.cos(ang) * r0, cy + Math.sin(ang) * r0);
                            ctx.lineTo(cx + Math.cos(ang) * (r0 + len), cy + Math.sin(ang) * (r0 + len));
                            ctx.stroke();
                        }
                    } else if (conc.vizMode === 2) {
                        // Symmetric Studio Bars across bottom
                        var cnt = 36;
                        var step = (width - 160) / cnt;
                        for (var m = 0; m < cnt; m++) {
                            var sym = Math.abs(m - cnt / 2) / (cnt / 2);
                            var bv = barVal(Math.floor(sym * (n - 1)));
                            var bh = 8 + bv * 150;
                            ctx.fillStyle = Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, 0.35 + bv * 0.55);
                            ctx.fillRect(80 + m * step, height - 30 - bh, Math.max(4, step - 6), bh);
                        }
                    } else {
                        // Bass-Reactive Coastal Starfield
                        var scx = width / 2, scy = height / 2, rad = Math.max(width, height) * 0.58;
                        for (var si = 0; si < conc.stars.length; si++) {
                            var st = conc.stars[si];
                            var sx = scx + Math.cos(st.ang) * st.dist * rad;
                            var sy = scy + Math.sin(st.ang) * st.dist * rad;
                            ctx.beginPath(); ctx.arc(sx, sy, st.r * (0.6 + st.dist + conc.bass * 1.4), 0, Math.PI * 2);
                            ctx.fillStyle = Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, Math.min(0.85, st.dist * 0.85));
                            ctx.fill();
                        }
                    }
                }
            }

            Item {
                focus: conc.shown
                Keys.onEscapePressed: conc.close()
                Keys.onSpacePressed: if (conc.player) { conc.player.togglePlaying(); conc.sfxPlay("click") }
                Keys.onLeftPressed: if (conc.player) conc.player.previous()
                Keys.onRightPressed: if (conc.player) conc.player.next()
            }

            // Top Visualizer Mode Switcher + Share Card + Exit
            RowLayout {
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 28 }
                spacing: 10
                Row {
                    spacing: 6
                    Repeater {
                        model: [
                            { id: 0, i: "waves",       l: "Tide Wave" },
                            { id: 1, i: "album",       l: "Radial Halo" },
                            { id: 2, i: "graphic_eq",  l: "Spectrum" },
                            { id: 3, i: "auto_awesome",l: "Starfield" }
                        ]
                        Rectangle {
                            required property var modelData
                            readonly property bool on: conc.vizMode === modelData.id
                            height: 32; width: vr.implicitWidth + 22; radius: 16
                            color: on ? Tok.accent : Qt.rgba(1, 1, 1, 0.10)
                            Row {
                                id: vr; anchors.centerIn: parent; spacing: 6
                                Sym { anchors.verticalCenter: parent.verticalCenter; text: modelData.i; sz: 15; color: on ? Tok.accentInk : "#dce4f5" }
                                IndText { anchors.verticalCenter: parent.verticalCenter; text: modelData.l; sz: Tok.tData; font.weight: on ? Font.DemiBold : Font.Medium; color: on ? Tok.accentInk : "#dce4f5" }
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { conc.vizMode = modelData.id; conc.sfxPlay("click") } }
                        }
                    }
                }
                Item { Layout.fillWidth: true }
                Rectangle {
                    implicitHeight: 32; implicitWidth: shRow.implicitWidth + 22; radius: 16
                    color: Qt.rgba(1, 1, 1, 0.10)
                    Row {
                        id: shRow; anchors.centerIn: parent; spacing: 6
                        Sym { anchors.verticalCenter: parent.verticalCenter; text: "share"; sz: 15; color: "#eef4ff" }
                        IndText { anchors.verticalCenter: parent.verticalCenter; text: "Copy Song Card"; sz: Tok.tData; color: "#eef4ff" }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: conc.shareCardRequested() }
                }
                Rectangle {
                    implicitHeight: 32; implicitWidth: exRow.implicitWidth + 20; radius: 16
                    color: Qt.rgba(1, 1, 1, 0.10)
                    Row {
                        id: exRow; anchors.centerIn: parent; spacing: 5
                        Sym { anchors.verticalCenter: parent.verticalCenter; text: "close"; sz: 15; color: "#eef4ff" }
                        IndText { anchors.verticalCenter: parent.verticalCenter; text: "Exit"; sz: Tok.tData; color: "#eef4ff" }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: conc.close() }
                }
            }

            // Main Stage Split: Cover + Controls (left) · Big Karaoke Lyrics (right)
            RowLayout {
                anchors.centerIn: parent
                width: Math.min(1180, parent.width - 140)
                height: Math.min(640, parent.height - 190)
                spacing: 72

                // Left Stage
                ColumnLayout {
                    Layout.preferredWidth: 380
                    Layout.maximumWidth: 380
                    Layout.fillWidth: false
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 16

                    ClippingRectangle {
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: 320; implicitHeight: 320; radius: 28
                        color: Tok.primaryContainer
                        border.width: 2; border.color: Qt.rgba(1, 1, 1, 0.16)
                        scale: 1.0 + conc.bass * 0.045
                        Image {
                            anchors.fill: parent
                            visible: conc.artUrl.length > 0
                            source: conc.artUrl
                            fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 512
                        }
                        Sym { anchors.centerIn: parent; visible: !conc.artUrl.length; text: "music_note"; sz: 82; color: Tok.containerInk }
                    }

                    IndText {
                        Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter
                        text: conc.title; sz: 24; font.weight: Font.Bold; color: "#f4f7ff"
                        elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.WordWrap
                    }
                    IndText {
                        Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter
                        text: conc.artist + (conc.album.length ? (" · " + conc.album) : "")
                        sz: 14; color: "#a5b2cc"; elide: Text.ElideRight
                    }

                    // Transport Controls
                    Row {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 18; topPadding: 6
                        Rectangle {
                            width: 46; height: 46; radius: 23; color: Qt.rgba(1, 1, 1, 0.10)
                            Sym { anchors.centerIn: parent; text: "skip_previous"; sz: 24; color: "#f4f7ff" }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (conc.player) conc.player.previous() }
                        }
                        Rectangle {
                            width: 60; height: 60; radius: 30; color: Tok.accent
                            Sym { anchors.centerIn: parent; text: conc.playing ? "pause" : "play_arrow"; sz: 30; color: Tok.accentInk }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (conc.player) conc.player.togglePlaying() }
                        }
                        Rectangle {
                            width: 46; height: 46; radius: 23; color: Qt.rgba(1, 1, 1, 0.10)
                            Sym { anchors.centerIn: parent; text: "skip_next"; sz: 24; color: "#f4f7ff" }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (conc.player) conc.player.next() }
                        }
                    }
                }

                // Right Stage: Large Glowing Synced Lyrics
                Item {
                    Layout.fillWidth: true; Layout.fillHeight: true

                    ListView {
                        id: bigLyr
                        anchors.fill: parent; clip: true
                        visible: conc.lyrics.length > 0
                        model: conc.lyrics
                        spacing: 18
                        topMargin: height * 0.32
                        bottomMargin: height * 0.42
                        currentIndex: Math.max(0, conc.lyrIdx)
                        highlightMoveDuration: 340
                        preferredHighlightBegin: height * 0.34
                        preferredHighlightEnd: height * 0.46
                        highlightRangeMode: ListView.StrictlyEnforceRange

                        delegate: Item {
                            required property var modelData
                            required property int index
                            readonly property bool cur: index === conc.lyrIdx
                            width: bigLyr.width
                            height: lyrLineT.implicitHeight + 8
                            Text {
                                id: lyrLineT
                                width: parent.width
                                text: modelData.l || ""
                                wrapMode: Text.WordWrap
                                font.family: Tok.sans
                                font.pixelSize: cur ? 30 : 21
                                font.weight: cur ? Font.Bold : Font.Medium
                                color: cur ? "#ffffff" : Qt.rgba(0.75, 0.81, 0.94, index < conc.lyrIdx ? 0.30 : 0.46)
                                Behavior on font.pixelSize { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 220 } }
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: if (conc.player && conc.player.canSeek) { try { conc.player.position = modelData.t } catch (e) {} }
                            }
                        }
                    }

                    // Fallback when track has no synced lyrics
                    Column {
                        visible: conc.lyrics.length === 0
                        anchors.centerIn: parent; spacing: 10
                        Sym { anchors.horizontalCenter: parent.horizontalCenter; text: "lyrics"; sz: 44; color: Qt.rgba(1, 1, 1, 0.25) }
                        IndText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: conc.lyricsState === "loading" ? "Searching synced lyrics…" : "Instrumental / no synced lyrics found"
                            sz: 16; color: "#8d9bb8"
                        }
                    }
                }
            }
        }
    }
}
