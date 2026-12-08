// sea-shell — Juicy Micro-Arcade (Super+Alt+A & Gaming Hub Arcade button)
//
// Three animated, richly tactile zero-dependency break games:
//   0: 2048 Tide (spring tile pops, directional bump, floating +score, Undo, ocean→coral tiers)
//   1: Reef Runner (parallax sunlit ocean, swaying kelp, double-jump bubble burst, pearls, shake)
//   2: Reflex Reactor (radar pulse rings, radial shockwave, live 5-round latency bar chart, rank)
import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

Scope {
    id: arc
    property bool shown: false
    property int gameTab: 0             // 0: 2048 | 1: Reef Runner | 2: Reflex
    signal sfxPlay(string ev)

    function open(tab) {
        if (tab !== undefined) arc.gameTab = tab;
        arc.shown = true;
        if (arc.gameTab === 0 && g2048.score === 0 && g2048.isEmpty()) g2048.reset();
        arc.sfxPlay("open");
    }
    function close()  { if (!arc.shown) return; arc.shown = false; runnerTick.stop(); reflexWait.stop(); reflexPulse.stop(); arc.sfxPlay("close") }
    function toggle() { arc.shown ? arc.close() : arc.open() }

    // ================= GAME 0: 2048 TIDE =================
    QtObject {
        id: g2048
        property var board: [0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0]
        property var prevBoard: null
        property int prevScore: 0
        property var popFlags: [0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0]  // increments to trigger pop anim
        property int score: 0
        property int best: 0
        property bool over: false
        property string gainText: ""
        property real bumpX: 0
        property real bumpY: 0

        function isEmpty() {
            for (var i = 0; i < 16; i++) if (board[i] !== 0) return false;
            return true;
        }
        function spawn(b, pops) {
            var empties = [];
            for (var i = 0; i < 16; i++) if (b[i] === 0) empties.push(i);
            if (!empties.length) return;
            var pick = empties[Math.floor(Math.random() * empties.length)];
            b[pick] = Math.random() < 0.9 ? 2 : 4;
            if (pops) pops[pick] = (pops[pick] || 0) + 1;
        }
        function reset() {
            var b = [0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0];
            var p = [0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0];
            spawn(b, p); spawn(b, p);
            board = b; popFlags = p; prevBoard = null; score = 0; over = false; gainText = "";
        }
        function undo() {
            if (!prevBoard) return;
            board = prevBoard.slice();
            score = prevScore;
            prevBoard = null;
            over = false;
            arc.sfxPlay("click");
        }
        function slideLine(line) {
            var nz = line.filter(function(v) { return v !== 0 });
            var out = [], merged = [], gain = 0;
            for (var i = 0; i < nz.length; i++) {
                if (i + 1 < nz.length && nz[i] === nz[i + 1]) {
                    var m = nz[i] * 2; out.push(m); merged.push(out.length - 1); gain += m; i++;
                } else {
                    out.push(nz[i]);
                }
            }
            while (out.length < 4) out.push(0);
            return { line: out, merged: merged, gain: gain };
        }
        function canMove(b) {
            for (var i = 0; i < 16; i++) if (b[i] === 0) return true;
            for (var r = 0; r < 4; r++) {
                for (var c = 0; c < 4; c++) {
                    var v = b[r * 4 + c];
                    if (c < 3 && b[r * 4 + c + 1] === v) return true;
                    if (r < 3 && b[(r + 1) * 4 + c] === v) return true;
                }
            }
            return false;
        }
        function move(dir) {
            if (over) return;
            var snap = board.slice(), snapSc = score;
            var b = board.slice(), pops = popFlags.slice(), moved = false, gained = 0;
            for (var k = 0; k < 4; k++) {
                var idxs = [];
                for (var j = 0; j < 4; j++) {
                    if (dir === "left")  idxs.push(k * 4 + j);
                    if (dir === "right") idxs.push(k * 4 + (3 - j));
                    if (dir === "up")    idxs.push(j * 4 + k);
                    if (dir === "down")  idxs.push((3 - j) * 4 + k);
                }
                var res = slideLine(idxs.map(function(i) { return b[i] }));
                gained += res.gain;
                for (var m = 0; m < 4; m++) {
                    if (b[idxs[m]] !== res.line[m]) moved = true;
                    b[idxs[m]] = res.line[m];
                }
                for (var mi = 0; mi < res.merged.length; mi++) {
                    var cell = idxs[res.merged[mi]];
                    pops[cell] = (pops[cell] || 0) + 1;
                }
            }
            // Directional tactile recoil bump
            bumpX = dir === "left" ? -7 : (dir === "right" ? 7 : 0);
            bumpY = dir === "up" ? -7 : (dir === "down" ? 7 : 0);
            bumpReset.restart();
            if (!moved) return;

            prevBoard = snap; prevScore = snapSc;
            spawn(b, pops);
            board = b; popFlags = pops;
            score += gained;
            if (score > best) best = score;
            over = !canMove(b);
            if (gained > 0) {
                gainText = "+" + gained;
                gainPopAnim.restart();
            }
            arc.sfxPlay(gained >= 32 ? "complete" : (gained > 0 ? "click" : "workspace"));
        }
        function tileBg(v) {
            var map = {
                0:    Tok.wellFill,
                2:    Tok.light ? "#e8eef8" : "#222938",
                4:    Tok.light ? "#d5e4f7" : "#29354a",
                8:    "#4fa3d1",
                16:   "#3686c8",
                32:   "#4a6bd6",
                64:   "#6b5ce0",
                128:  "#eab344",
                256:  "#f28e36",
                512:  "#ef644e",
                1024: "#e04277",
                2048: "#2dd4bf"
            };
            return map[v] || "#2dd4bf";
        }
        function tileInk(v) {
            if (v <= 4) return Tok.ink;
            return "#ffffff";
        }
    }
    Timer { id: bumpReset; interval: 85; repeat: false; onTriggered: { g2048.bumpX = 0; g2048.bumpY = 0 } }

    // ================= GAME 1: PARALLAX REEF RUNNER =================
    QtObject {
        id: runner
        property bool running: false
        property bool dead: false
        property real fishY: 178
        property real fishVy: 0
        property int jumpsLeft: 2
        property real speed: 4.8
        property real scroll: 0
        property real shake: 0
        property int score: 0
        property int best: 0
        property int pearlsGot: 0
        property var obs: []            // [{ x, h, kind, phase }]
        property var pearls: []         // [{ x, y, alive }]
        property var parts: []          // [{ x, y, vx, vy, r, a, col }]

        function emitParts(x, y, col, n) {
            var arr = parts.slice();
            for (var i = 0; i < n; i++) {
                var ang = Math.random() * Math.PI * 2;
                var sp = 1.2 + Math.random() * 2.8;
                arr.push({ x: x, y: y, vx: Math.cos(ang) * sp, vy: Math.sin(ang) * sp - 1.0, r: 2.2 + Math.random() * 3, a: 1.0, col: col });
            }
            parts = arr.slice(-36);
        }
        function start() {
            fishY = 178; fishVy = 0; jumpsLeft = 2; speed = 4.8; scroll = 0; shake = 0;
            score = 0; pearlsGot = 0; dead = false; parts = [];
            obs = [{ x: 460, h: 40, kind: 0, phase: 0 }, { x: 700, h: 52, kind: 1, phase: 1.5 }];
            pearls = [{ x: 580, y: 120, alive: true }];
            running = true;
            runnerTick.start();
            arc.sfxPlay("open");
        }
        function jump() {
            if (!running) { start(); return }
            if (jumpsLeft > 0) {
                var isDouble = jumpsLeft === 1;
                fishVy = isDouble ? -9.8 : -11.4;
                jumpsLeft--;
                emitParts(68, fishY + 8, isDouble ? "#63e6ff" : "#ffffff", isDouble ? 10 : 5);
                arc.sfxPlay(isDouble ? "open" : "click");
            }
        }
    }
    Timer {
        id: runnerTick; interval: 20; repeat: true
        onTriggered: {
            if (!arc.shown || arc.gameTab !== 1) { stop(); return }
            if (runner.shake > 0.2) runner.shake *= 0.82; else runner.shake = 0;

            if (runner.running) {
                runner.scroll += runner.speed;
                runner.fishVy += 0.60;
                runner.fishY = Math.min(178, runner.fishY + runner.fishVy);
                if (runner.fishY >= 178) { runner.fishVy = 0; runner.jumpsLeft = 2 }
                runner.score += 1;
                if (runner.score > runner.best) runner.best = runner.score;
                runner.speed = Math.min(9.0, 4.8 + runner.score * 0.0022);

                // Ambient trail bubble
                if (runner.score % 6 === 0) {
                    var tr = runner.parts.slice();
                    tr.push({ x: 48, y: runner.fishY + 2, vx: -runner.speed * 0.45, vy: -0.6, r: 2.3, a: 0.65, col: "#bceeff" });
                    runner.parts = tr.slice(-36);
                }

                // Obstacles
                var nextO = [], maxX = 0;
                for (var i = 0; i < runner.obs.length; i++) {
                    var o = runner.obs[i];
                    o.x -= runner.speed;
                    o.phase += 0.1;
                    if (o.x > maxX) maxX = o.x;
                    var oy = o.kind === 1 ? (168 - o.h - Math.sin(o.phase) * 14) : (206 - o.h);
                    if (o.x < 84 && o.x + 24 > 54 && (runner.fishY + 12) > oy && (runner.fishY - 10) < (oy + o.h)) {
                        runner.running = false;
                        runner.dead = true;
                        runner.shake = 10;
                        runner.emitParts(72, runner.fishY, "#ff6b7a", 16);
                        arc.sfxPlay("close");
                    }
                    if (o.x > -40) nextO.push(o);
                }
                if (maxX < 350) {
                    var k = Math.random() > 0.52 ? 1 : 0;
                    nextO.push({ x: 520 + Math.random() * 140, h: 34 + Math.random() * 34, kind: k, phase: Math.random() * 6 });
                }
                runner.obs = nextO;

                // Pearls (+15 bonus)
                var nextP = [], maxPx = 0;
                for (var pi = 0; pi < runner.pearls.length; pi++) {
                    var pr = runner.pearls[pi];
                    pr.x -= runner.speed;
                    if (pr.x > maxPx) maxPx = pr.x;
                    if (pr.alive && Math.hypot(pr.x - 72, pr.y - runner.fishY) < 24) {
                        pr.alive = false;
                        runner.score += 75;
                        runner.pearlsGot++;
                        if (runner.score > runner.best) runner.best = runner.score;
                        runner.emitParts(pr.x, pr.y, "#ffd166", 12);
                        arc.sfxPlay("complete");
                    }
                    if (pr.x > -24 && pr.alive) nextP.push(pr);
                }
                if (maxPx < 220 && Math.random() < 0.04) {
                    nextP.push({ x: 540, y: 78 + Math.random() * 72, alive: true });
                }
                runner.pearls = nextP;
            }

            // Update particles
            if (runner.parts.length) {
                var np = [];
                for (var j = 0; j < runner.parts.length; j++) {
                    var pt = runner.parts[j];
                    pt.x += pt.vx; pt.y += pt.vy; pt.a -= 0.032;
                    if (pt.a > 0.04) np.push(pt);
                }
                runner.parts = np;
            } else if (!runner.running && runner.shake === 0) {
                stop();
            }
            if (reefCanvas) reefCanvas.requestPaint();
        }
    }

    // ================= GAME 2: REFLEX REACTOR =================
    QtObject {
        id: reflex
        property string state: "idle"   // idle | wait | go | result | early
        property double goTs: 0
        property int lastMs: 0
        property int bestMs: 0
        property bool newRecord: false
        property var history: []
        property real pulseR: 0
        readonly property int avgMs: {
            if (!history.length) return 0;
            var s = 0; for (var i = 0; i < history.length; i++) s += history[i];
            return Math.round(s / history.length);
        }
        function tierLabel(ms) {
            if (ms <= 0) return "";
            if (ms < 180) return "⚡ Sonic Reflex";
            if (ms < 220) return "🔥 Pro Tier";
            if (ms < 270) return "🌊 Sharp Tide";
            return "🐚 Chill Pace";
        }
        function press() {
            if (state === "idle" || state === "result" || state === "early") {
                state = "wait"; newRecord = false; pulseR = 0;
                reflexPulse.start();
                reflexWait.interval = 1300 + Math.round(Math.random() * 2400);
                reflexWait.restart();
                arc.sfxPlay("workspace");
            } else if (state === "wait") {
                reflexWait.stop(); reflexPulse.stop();
                state = "early";
                arc.sfxPlay("close");
            } else if (state === "go") {
                var ms = Math.max(1, Math.round(Date.now() - goTs));
                lastMs = ms;
                if (bestMs === 0 || ms < bestMs) { bestMs = ms; newRecord = true }
                history = history.concat([ms]).slice(-5);
                state = "result";
                reflexPulse.stop();
                arc.sfxPlay("complete");
            }
        }
    }
    Timer {
        id: reflexWait; repeat: false
        onTriggered: {
            if (reflex.state === "wait") {
                reflex.goTs = Date.now();
                reflex.state = "go";
                reflex.pulseR = 0;
                arc.sfxPlay("click");
            }
        }
    }
    Timer {
        id: reflexPulse; interval: 28; repeat: true
        onTriggered: {
            reflex.pulseR = (reflex.pulseR + 0.035) % 1.0;
            if (reflexCanvas) reflexCanvas.requestPaint();
        }
    }

    SurfaceMotion { id: motion; opened: arc.shown; reduced: Tok.reducedMotion }

    PanelWindow {
        id: aWin
        readonly property real ui: Tok.uiFor(aWin.screen)
        readonly property bool live: arc.shown || motion.presenting
        visible: live
        anchors { top: true; left: true; bottom: true; right: true }
        implicitWidth: 1; implicitHeight: 1
        mask: live ? allIn : noIn
        Region { id: noIn }
        Region { id: allIn; item: aWin.contentItem }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:arcade"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: arc.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        Binding { target: aWin.contentItem; property: "scale"; value: aWin.ui }

        Rectangle {
            anchors.centerIn: parent
            width: aWin.width / aWin.ui; height: aWin.height / aWin.ui
            color: Qt.rgba(0, 0, 0, Tok.light ? 0.28 : 0.50)
            opacity: motion.progress
            MouseArea { anchors.fill: parent; onClicked: arc.close() }

            Item {
                focus: arc.shown
                Keys.onPressed: (e) => {
                    if (e.key === Qt.Key_Escape) { arc.close(); e.accepted = true; return }
                    if (arc.gameTab === 0) {
                        if (e.key === Qt.Key_Left  || e.key === Qt.Key_A) { g2048.move("left");  e.accepted = true }
                        if (e.key === Qt.Key_Right || e.key === Qt.Key_D) { g2048.move("right"); e.accepted = true }
                        if (e.key === Qt.Key_Up    || e.key === Qt.Key_W) { g2048.move("up");    e.accepted = true }
                        if (e.key === Qt.Key_Down  || e.key === Qt.Key_S) { g2048.move("down");  e.accepted = true }
                        if (e.key === Qt.Key_Z && (e.modifiers & Qt.ControlModifier)) { g2048.undo(); e.accepted = true }
                    } else if (arc.gameTab === 1) {
                        if (e.key === Qt.Key_Space || e.key === Qt.Key_Up || e.key === Qt.Key_W) { runner.jump(); e.accepted = true }
                    } else if (arc.gameTab === 2) {
                        if (e.key === Qt.Key_Space || e.key === Qt.Key_Return) { reflex.press(); e.accepted = true }
                    }
                }
            }

            Glass {
                sheet: true
                anchors.centerIn: parent
                width: 560; height: 560
                radius: 26
                scale: 0.94 + 0.06 * motion.progress
                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    anchors { fill: parent; margins: 20 }
                    spacing: 14

                    // Header + Sliding Game Tabs
                    RowLayout {
                        Layout.fillWidth: true; spacing: 10
                        Rectangle {
                            implicitWidth: 34; implicitHeight: 34; radius: 11
                            color: Tok.alpha(Tok.accent, Tok.light ? 0.14 : 0.22)
                            Sym { anchors.centerIn: parent; text: "sports_esports"; sz: 19; color: Tok.accent }
                        }
                        IndText { text: "Sea Arcade"; sz: Tok.tPanel; font.weight: Font.Bold; color: Tok.ink }
                        Item { Layout.fillWidth: true }

                        Rectangle {
                            implicitHeight: 34; implicitWidth: tabRow.implicitWidth + 6; radius: 17; color: Tok.wellFill; clip: true
                            Row {
                                id: tabRow; anchors.centerIn: parent; spacing: 2
                                Repeater {
                                    model: [
                                        { id: 0, l: "2048 Tide",   i: "grid_4x4" },
                                        { id: 1, l: "Reef Runner", i: "waves" },
                                        { id: 2, l: "Reflex",      i: "bolt" }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        readonly property bool on: arc.gameTab === modelData.id
                                        height: 28; width: tInner.implicitWidth + 20; radius: 14
                                        color: on ? Tok.primaryContainer : "transparent"
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                        Row {
                                            id: tInner; anchors.centerIn: parent; spacing: 4
                                            Sym { anchors.verticalCenter: parent.verticalCenter; text: modelData.i; sz: 14; color: on ? Tok.containerInk : Tok.ink3 }
                                            IndText { anchors.verticalCenter: parent.verticalCenter; text: modelData.l; sz: Tok.tData; font.weight: on ? Font.DemiBold : Font.Medium; color: on ? Tok.containerInk : Tok.ink2 }
                                        }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { arc.gameTab = modelData.id; arc.sfxPlay("click") } }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            implicitWidth: 30; implicitHeight: 30; radius: 15
                            color: aClMa.containsMouse ? Tok.wellFill : "transparent"
                            Sym { anchors.centerIn: parent; text: "close"; sz: 16; color: Tok.ink3 }
                            MouseArea { id: aClMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: arc.close() }
                        }
                    }

                    // ================= VIEW 0: 2048 TIDE =================
                    ColumnLayout {
                        visible: arc.gameTab === 0
                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12

                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Item {
                                implicitHeight: 34; implicitWidth: sc1.implicitWidth + 24
                                Rectangle {
                                    anchors.fill: parent; radius: 12; color: Tok.wellFill
                                    IndText { id: sc1; anchors.centerIn: parent; text: "Score " + g2048.score; sz: Tok.tData; mono: true; font.weight: Font.Bold; color: Tok.accent }
                                }
                                // Floating +score pop animation
                                IndText {
                                    id: gainLbl
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 4; opacity: 0
                                    text: g2048.gainText; sz: Tok.tData; mono: true; font.weight: Font.Bold; color: Tok.ok
                                    ParallelAnimation {
                                        id: gainPopAnim
                                        NumberAnimation { target: gainLbl; property: "y"; from: 6; to: -18; duration: 480; easing.type: Easing.OutCubic }
                                        SequentialAnimation {
                                            NumberAnimation { target: gainLbl; property: "opacity"; from: 0; to: 1; duration: 80 }
                                            NumberAnimation { target: gainLbl; property: "opacity"; from: 1; to: 0; duration: 400 }
                                        }
                                    }
                                }
                            }
                            Rectangle {
                                implicitHeight: 34; implicitWidth: sc2.implicitWidth + 24; radius: 12; color: Tok.wellFill
                                IndText { id: sc2; anchors.centerIn: parent; text: "Best " + g2048.best; sz: Tok.tData; mono: true; color: Tok.ink2 }
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitHeight: 34; implicitWidth: 68; radius: 17
                                color: Tok.wellFill; opacity: g2048.prevBoard ? 1.0 : 0.4
                                Row {
                                    anchors.centerIn: parent; spacing: 4
                                    Sym { anchors.verticalCenter: parent.verticalCenter; text: "undo"; sz: 14; color: Tok.ink2 }
                                    IndText { anchors.verticalCenter: parent.verticalCenter; text: "Undo"; sz: Tok.tData; color: Tok.ink2 }
                                }
                                MouseArea { anchors.fill: parent; enabled: g2048.prevBoard !== null; cursorShape: Qt.PointingHandCursor; onClicked: g2048.undo() }
                            }
                            Rectangle {
                                implicitHeight: 34; implicitWidth: ngT.implicitWidth + 24; radius: 17; color: Tok.primaryContainer
                                IndText { id: ngT; anchors.centerIn: parent; text: "New Game"; sz: Tok.tData; font.weight: Font.DemiBold; color: Tok.containerInk }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: g2048.reset() }
                            }
                        }

                        // Board with tactile directional recoil bump
                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: 384; implicitHeight: 384
                            Rectangle {
                                id: boardRect
                                x: g2048.bumpX; y: g2048.bumpY
                                width: 384; height: 384; radius: 22
                                color: Tok.sunken; border.width: 1; border.color: Tok.rule
                                Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                Behavior on y { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }

                                Grid {
                                    anchors.centerIn: parent
                                    columns: 4; spacing: 10
                                    Repeater {
                                        model: 16
                                        Rectangle {
                                            id: tileCell
                                            required property int index
                                            readonly property int val: g2048.board[index] || 0
                                            readonly property int popRev: g2048.popFlags[index] || 0
                                            width: 84; height: 84; radius: 15
                                            color: g2048.tileBg(val)
                                            Behavior on color { ColorAnimation { duration: 140 } }

                                            onPopRevChanged: if (popRev > 0 && val > 0) tilePopAnim.restart()
                                            SequentialAnimation {
                                                id: tilePopAnim
                                                NumberAnimation { target: tileCell; property: "scale"; from: 0.72; to: 1.09; duration: 110; easing.type: Easing.OutCubic }
                                                NumberAnimation { target: tileCell; property: "scale"; to: 1.0; duration: 110; easing.type: Easing.OutBack }
                                            }
                                            Text {
                                                anchors.centerIn: parent
                                                visible: parent.val > 0
                                                text: "" + parent.val
                                                font.family: Tok.mono
                                                font.pixelSize: parent.val >= 1024 ? 22 : (parent.val >= 128 ? 26 : 30)
                                                font.weight: Font.Bold
                                                color: g2048.tileInk(parent.val)
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: g2048.over
                                    anchors.fill: parent; radius: 22
                                    color: Tok.alpha(Tok.surface, 0.90)
                                    Column {
                                        anchors.centerIn: parent; spacing: 10
                                        IndText { anchors.horizontalCenter: parent.horizontalCenter; text: "No moves left"; sz: Tok.tPanel; font.weight: Font.Bold; color: Tok.ink }
                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            height: 36; width: 124; radius: 18; color: Tok.accent
                                            IndText { anchors.centerIn: parent; text: "Play Again"; sz: Tok.tData; font.weight: Font.DemiBold; color: Tok.accentInk }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: g2048.reset() }
                                        }
                                    }
                                }
                            }
                        }
                        IndText { Layout.alignment: Qt.AlignHCenter; text: "Arrow Keys or WASD to slide · Ctrl+Z to Undo"; sz: Tok.tLabel; color: Tok.ink3 }
                    }

                    // ================= VIEW 1: PARALLAX REEF RUNNER =================
                    ColumnLayout {
                        visible: arc.gameTab === 1
                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12

                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Rectangle {
                                implicitHeight: 34; implicitWidth: rs1.implicitWidth + 24; radius: 12; color: Tok.wellFill
                                IndText { id: rs1; anchors.centerIn: parent; text: "Score " + Math.floor(runner.score / 5); sz: Tok.tData; mono: true; font.weight: Font.Bold; color: Tok.accent }
                            }
                            Rectangle {
                                implicitHeight: 34; implicitWidth: rs2.implicitWidth + 24; radius: 12; color: Tok.wellFill
                                IndText { id: rs2; anchors.centerIn: parent; text: "Best " + Math.floor(runner.best / 5); sz: Tok.tData; mono: true; color: Tok.ink2 }
                            }
                            Rectangle {
                                implicitHeight: 34; implicitWidth: prlT.implicitWidth + 22; radius: 12; color: Tok.alpha("#ffd166", 0.22)
                                IndText { id: prlT; anchors.centerIn: parent; text: "● " + runner.pearlsGot + " pearls"; sz: Tok.tData; mono: true; font.weight: Font.Bold; color: "#d99b00" }
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitHeight: 34; implicitWidth: 96; radius: 17; color: Tok.accent
                                IndText { anchors.centerIn: parent; text: runner.running ? "Jump" : "Swim!"; sz: Tok.tData; font.weight: Font.DemiBold; color: Tok.accentInk }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: runner.jump() }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; radius: 22
                            color: "#0c1b2a"; border.width: 1; border.color: Tok.rule; clip: true

                            Canvas {
                                id: reefCanvas
                                anchors.fill: parent
                                Component.onCompleted: requestPaint()
                                onPaint: {
                                    var ctx = getContext("2d");
                                    ctx.clearRect(0, 0, width, height);
                                    ctx.save();
                                    if (runner.shake > 0.5) {
                                        ctx.translate((Math.random() - 0.5) * runner.shake, (Math.random() - 0.5) * runner.shake);
                                    }

                                    // Sunlit deep-ocean backdrop gradient
                                    var bg = ctx.createLinearGradient(0, 0, 0, height);
                                    bg.addColorStop(0.0, "#12324d");
                                    bg.addColorStop(0.65, "#0d2238");
                                    bg.addColorStop(1.0, "#081524");
                                    ctx.fillStyle = bg; ctx.fillRect(0, 0, width, height);

                                    // Drifting sunlight shafts
                                    for (var r = 0; r < 4; r++) {
                                        var rx = ((r * 165 - runner.scroll * 0.15) % (width + 180) + (width + 180)) % (width + 180) - 90;
                                        ctx.fillStyle = "rgba(140, 225, 255, 0.05)";
                                        ctx.beginPath();
                                        ctx.moveTo(rx, 0); ctx.lineTo(rx + 54, 0);
                                        ctx.lineTo(rx + 12, height); ctx.lineTo(rx - 40, height);
                                        ctx.closePath(); ctx.fill();
                                    }

                                    // Distant parallax reef silhouettes
                                    ctx.fillStyle = "rgba(25, 66, 98, 0.55)";
                                    ctx.beginPath(); ctx.moveTo(0, 208);
                                    for (var hx = 0; hx <= width + 60; hx += 40) {
                                        var hy = 166 + Math.sin((hx + runner.scroll * 0.28) * 0.025) * 18;
                                        ctx.lineTo(hx, hy);
                                    }
                                    ctx.lineTo(width, 208); ctx.closePath(); ctx.fill();

                                    // Swaying mid-ground kelp
                                    ctx.strokeStyle = "rgba(64, 185, 168, 0.35)"; ctx.lineWidth = 4; ctx.lineCap = "round";
                                    for (var kp = 0; kp < 6; kp++) {
                                        var kx = ((kp * 108 - runner.scroll * 0.55) % (width + 100) + (width + 100)) % (width + 100) - 30;
                                        var kw = Math.sin(runner.scroll * 0.04 + kp) * 9;
                                        ctx.beginPath(); ctx.moveTo(kx, 206); ctx.quadraticCurveTo(kx + kw, 172, kx - kw * 0.6, 144); ctx.stroke();
                                    }

                                    // Sandy glowing seabed
                                    ctx.fillStyle = "#173752"; ctx.fillRect(0, 206, width, height - 206);
                                    ctx.fillStyle = Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, 0.6); ctx.fillRect(0, 205, width, 2);

                                    // Golden collectibles (Pearls)
                                    for (var pi = 0; pi < runner.pearls.length; pi++) {
                                        var pr = runner.pearls[pi];
                                        if (!pr.alive) continue;
                                        var py = pr.y + Math.sin(runner.scroll * 0.08 + pi) * 5;
                                        ctx.beginPath(); ctx.arc(pr.x, py, 13, 0, Math.PI * 2);
                                        ctx.fillStyle = "rgba(255, 209, 102, 0.22)"; ctx.fill();
                                        ctx.beginPath(); ctx.arc(pr.x, py, 7, 0, Math.PI * 2);
                                        ctx.fillStyle = "#ffd166"; ctx.fill();
                                        ctx.beginPath(); ctx.arc(pr.x - 2, py - 2, 2.2, 0, Math.PI * 2);
                                        ctx.fillStyle = "#ffffff"; ctx.fill();
                                    }

                                    // Obstacles (Coral Spires & Bobbing Glowing Jellyfish)
                                    for (var oi = 0; oi < runner.obs.length; oi++) {
                                        var o = runner.obs[oi];
                                        if (o.kind === 1) {
                                            var jy = 168 - o.h - Math.sin(o.phase) * 14;
                                            ctx.fillStyle = "#ff6b8b";
                                            ctx.beginPath(); ctx.arc(o.x + 12, jy + 12, 12, Math.PI, 0); ctx.closePath(); ctx.fill();
                                            ctx.strokeStyle = "rgba(255, 130, 165, 0.75)"; ctx.lineWidth = 2;
                                            for (var tq = -1; tq <= 1; tq++) {
                                                ctx.beginPath(); ctx.moveTo(o.x + 12 + tq * 5, jy + 12);
                                                ctx.lineTo(o.x + 12 + tq * 5 + Math.sin(o.phase + tq) * 3, jy + 26); ctx.stroke();
                                            }
                                        } else {
                                            var cg = ctx.createLinearGradient(0, 206 - o.h, 0, 206);
                                            cg.addColorStop(0.0, "#ff7b6b"); cg.addColorStop(1.0, "#a8364e");
                                            ctx.fillStyle = cg;
                                            ctx.beginPath();
                                            ctx.moveTo(o.x, 206);
                                            ctx.quadraticCurveTo(o.x + 5, 206 - o.h * 0.7, o.x + 12, 206 - o.h);
                                            ctx.quadraticCurveTo(o.x + 19, 206 - o.h * 0.7, o.x + 24, 206);
                                            ctx.closePath(); ctx.fill();
                                        }
                                    }

                                    // Particles
                                    for (var k = 0; k < runner.parts.length; k++) {
                                        var pt = runner.parts[k];
                                        ctx.save(); ctx.globalAlpha = Math.max(0, pt.a);
                                        ctx.fillStyle = pt.col;
                                        ctx.beginPath(); ctx.arc(pt.x, pt.y, pt.r, 0, Math.PI * 2); ctx.fill();
                                        ctx.restore();
                                    }

                                    // Illustrated Spirit Koi Hero
                                    var fy = runner.fishY;
                                    var wag = Math.sin(runner.scroll * 0.16) * 6;
                                    ctx.save();
                                    ctx.translate(72, fy);
                                    ctx.rotate(Math.max(-0.45, Math.min(0.45, runner.fishVy * 0.045)));
                                    // Ribbon tail
                                    ctx.fillStyle = "#63e6ff";
                                    ctx.beginPath(); ctx.moveTo(-12, 0); ctx.lineTo(-27, -10 + wag); ctx.lineTo(-27, 10 + wag); ctx.closePath(); ctx.fill();
                                    // Body
                                    ctx.fillStyle = "#ffffff";
                                    ctx.save(); ctx.scale(18, 11); ctx.beginPath(); ctx.arc(0, 0, 1, 0, Math.PI * 2); ctx.fill(); ctx.restore();
                                    // Coral calico spot + eye
                                    ctx.fillStyle = "#ff785a";
                                    ctx.save(); ctx.translate(3, -3); ctx.scale(7, 4.5); ctx.beginPath(); ctx.arc(0, 0, 1, 0, Math.PI * 2); ctx.fill(); ctx.restore();
                                    ctx.fillStyle = "#121824"; ctx.beginPath(); ctx.arc(11, -2, 2.6, 0, Math.PI * 2); ctx.fill();
                                    ctx.fillStyle = "#ffffff"; ctx.beginPath(); ctx.arc(12, -3, 1.0, 0, Math.PI * 2); ctx.fill();
                                    ctx.restore();

                                    ctx.restore();
                                }
                            }

                            Rectangle {
                                visible: !runner.running
                                anchors.centerIn: parent; width: 254; height: 92; radius: 20
                                color: Tok.alpha(Tok.surface, 0.94); border.width: 1; border.color: Tok.rule
                                Column {
                                    anchors.centerIn: parent; spacing: 5
                                    IndText { anchors.horizontalCenter: parent.horizontalCenter; text: runner.dead ? "Bonked a coral!" : "Reef Runner"; sz: Tok.tPanel; font.weight: Font.Bold; color: runner.dead ? Tok.crit : Tok.ink }
                                    IndText { anchors.horizontalCenter: parent.horizontalCenter; text: "Space / Click to jump · Tap twice to Double-Jump!"; sz: 11; color: Tok.ink3 }
                                }
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: runner.jump() }
                        }
                        IndText { Layout.alignment: Qt.AlignHCenter; text: "Collect golden pearls (+15) · Double-jump over jellyfish & corals"; sz: Tok.tLabel; color: Tok.ink3 }
                    }

                    // ================= VIEW 2: REFLEX REACTOR =================
                    ColumnLayout {
                        visible: arc.gameTab === 2
                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12

                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Rectangle {
                                implicitHeight: 34; implicitWidth: rx1.implicitWidth + 24; radius: 12; color: Tok.wellFill
                                IndText { id: rx1; anchors.centerIn: parent; text: reflex.bestMs > 0 ? ("Best " + reflex.bestMs + " ms") : "Best --"; sz: Tok.tData; mono: true; font.weight: Font.Bold; color: Tok.ok }
                            }
                            Rectangle {
                                implicitHeight: 34; implicitWidth: rx2.implicitWidth + 24; radius: 12; color: Tok.wellFill
                                IndText { id: rx2; anchors.centerIn: parent; text: reflex.avgMs > 0 ? ("Avg(5) " + reflex.avgMs + " ms") : "Avg --"; sz: Tok.tData; mono: true; color: Tok.ink2 }
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                visible: reflex.lastMs > 0
                                implicitHeight: 28; implicitWidth: rkT.implicitWidth + 20; radius: 14
                                color: Tok.primaryContainer
                                IndText { id: rkT; anchors.centerIn: parent; text: reflex.tierLabel(reflex.lastMs); sz: 11; font.weight: Font.DemiBold; color: Tok.containerInk }
                            }
                        }

                        // Reactor Arena with expanding radar pulse rings
                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; radius: 24
                            color: reflex.state === "go"    ? Tok.ok
                                 : reflex.state === "wait"  ? Tok.alpha(Tok.warn, Tok.light ? 0.20 : 0.24)
                                 : reflex.state === "early" ? Tok.alpha(Tok.crit, Tok.light ? 0.18 : 0.26)
                                 : Tok.wellFill
                            border.width: 2
                            border.color: reflex.state === "go" ? Tok.ok : (reflex.state === "wait" ? Tok.warn : Tok.rule)
                            clip: true
                            Behavior on color { ColorAnimation { duration: 85 } }

                            Canvas {
                                id: reflexCanvas
                                anchors.fill: parent
                                visible: reflex.state === "wait" || reflex.state === "go"
                                onPaint: {
                                    var ctx = getContext("2d");
                                    ctx.clearRect(0, 0, width, height);
                                    var cx = width / 2, cy = height / 2, maxR = Math.min(width, height) * 0.48;
                                    for (var i = 0; i < 2; i++) {
                                        var p = (reflex.pulseR + i * 0.5) % 1.0;
                                        ctx.beginPath(); ctx.arc(cx, cy, 24 + p * maxR, 0, Math.PI * 2);
                                        ctx.lineWidth = 2.5;
                                        ctx.strokeStyle = reflex.state === "go"
                                            ? Qt.rgba(1, 1, 1, (1 - p) * 0.7)
                                            : Qt.rgba(Tok.warn.r, Tok.warn.g, Tok.warn.b, (1 - p) * 0.55);
                                        ctx.stroke();
                                    }
                                }
                            }

                            Column {
                                anchors.centerIn: parent; spacing: 8
                                Sym {
                                    anchors.horizontalCenter: parent.horizontalCenter; sz: 46
                                    text: reflex.state === "go" ? "bolt" : reflex.state === "early" ? "error" : reflex.newRecord ? "emoji_events" : "timer"
                                    color: reflex.state === "go" ? "#0b1a10" : (reflex.state === "early" ? Tok.crit : Tok.accent)
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: reflex.state === "idle"   ? "Click or press Space to arm"
                                        : reflex.state === "wait"   ? "Hold steady… wait for green"
                                        : reflex.state === "go"     ? "CLICK NOW!"
                                        : reflex.state === "early"  ? "Too early! Click to retry"
                                        : (reflex.lastMs + " ms")
                                    font.family: reflex.state === "result" ? Tok.mono : Tok.sans
                                    font.pixelSize: reflex.state === "result" ? 52 : 21
                                    font.weight: Font.Bold
                                    color: reflex.state === "go" ? "#0b1a10" : Tok.ink
                                }
                                IndText {
                                    visible: reflex.state === "result"
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: reflex.newRecord ? "★ New Personal Best! Click to go again" : "Click or press Space for next round"
                                    sz: Tok.tData; font.weight: reflex.newRecord ? Font.DemiBold : Font.Normal
                                    color: reflex.newRecord ? Tok.ok : Tok.ink2
                                }
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onPressed: reflex.press() }
                        }

                        // Live 5-round latency comparison bars
                        Rectangle {
                            visible: reflex.history.length > 0
                            Layout.fillWidth: true; implicitHeight: 62; radius: 16; color: Tok.wellFill
                            RowLayout {
                                anchors { fill: parent; leftMargin: 16; rightMargin: 16; topMargin: 8; bottomMargin: 8 }
                                spacing: 10
                                IndText { text: "Last 5"; sz: 11; color: Tok.ink3 }
                                Repeater {
                                    model: reflex.history
                                    ColumnLayout {
                                        required property int modelData
                                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 3
                                        Item {
                                            Layout.fillWidth: true; Layout.fillHeight: true
                                            Rectangle {
                                                anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                                                width: Math.min(34, parent.width); radius: 5
                                                height: Math.max(8, parent.height * Math.min(1, modelData / 420))
                                                color: modelData === reflex.bestMs ? Tok.ok : Tok.accent
                                                Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                            }
                                        }
                                        IndText { Layout.alignment: Qt.AlignHCenter; text: modelData + "ms"; sz: 10; mono: true; color: Tok.ink2 }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
