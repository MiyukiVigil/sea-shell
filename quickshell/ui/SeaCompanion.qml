// sea-shell — Desktop Sea Companion (Illustrated Sea Bunny · Spirit Koi · Moon Jelly · Axolotl)
//
// Layered studio-style vector companions with gradients, glossy blinking eyes with catchlights,
// rosy blush cheeks, squash-and-stretch breathing, floating hearts/music notes/bubbles, and
// thermal bubble protection above 85°C. Click-through everywhere except the companion hitbox.
import Quickshell
import Quickshell.Wayland
import QtQuick

Scope {
    id: comp
    property bool active: false
    property string species: "bunny"     // bunny | koi | jellyfish | axolotl
    property bool musicPlaying: false
    property real cpuTemp: 0
    property bool gameOn: false
    signal speciesCycled(string next)
    signal sfxPlay(string ev)

    readonly property bool live: comp.active && !comp.gameOn
    readonly property bool hot: comp.cpuTemp >= 85
    readonly property var speciesList: ["bunny", "koi", "jellyfish", "axolotl"]

    function prettyName(s) {
        if (s === "bunny")     return "Sea Bunny";
        if (s === "koi")       return "Spirit Koi";
        if (s === "jellyfish") return "Moon Jelly";
        if (s === "axolotl")   return "Axolotl";
        return Tok.cap(s);
    }

    function cycleSpecies() {
        var idx = (comp.speciesList.indexOf(comp.species) + 1) % comp.speciesList.length;
        comp.species = comp.speciesList[idx];
        comp.speciesCycled(comp.species);
        comp.sfxPlay("click");
    }

    PanelWindow {
        id: cWin
        visible: comp.live
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:companion"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        mask: Region { item: petBox }

        property real t: 0
        property real px: 280
        property real py: Math.max(180, height - 165)
        property real tx: 540
        property real ty: Math.max(180, height - 165)
        property real dir: 1
        property real joy: 0
        property bool blinking: false
        property string moodText: ""
        property var particles: []       // [{ x, y, r, vx, vy, a, kind }] kind: bubble|heart|note|star

        Timer {
            interval: 3800; running: comp.live && !Tok.reducedMotion; repeat: true
            onTriggered: { cWin.blinking = true; blinkEnd.restart() }
        }
        Timer { id: blinkEnd; interval: 130; repeat: false; onTriggered: cWin.blinking = false }

        Timer { id: moodClear; interval: 2000; repeat: false; onTriggered: cWin.moodText = "" }
        function say(msg) { cWin.moodText = msg; moodClear.restart() }

        // Ambient music notes while music is playing
        Timer {
            interval: 1200; running: comp.live && comp.musicPlaying && !Tok.reducedMotion; repeat: true
            onTriggered: {
                var arr = cWin.particles.slice();
                arr.push({
                    x: 56 + (Math.random() - 0.5) * 34, y: 42,
                    r: 7, vx: (Math.random() - 0.5) * 0.6, vy: 1.0 + Math.random() * 0.6,
                    a: 0.95, kind: "note"
                });
                cWin.particles = arr.slice(-18);
            }
        }

        function pet() {
            cWin.joy = 1.0;
            comp.sfxPlay("click");
            var arr = cWin.particles.slice();
            for (var i = 0; i < 7; i++) {
                arr.push({
                    x: 58 + (Math.random() - 0.5) * 36,
                    y: 48 + (Math.random() - 0.5) * 18,
                    r: 3 + Math.random() * 4,
                    vx: (Math.random() - 0.5) * 1.4,
                    vy: 1.1 + Math.random() * 1.3,
                    a: 1.0,
                    kind: i < 2 ? "heart" : (i === 2 ? "star" : "bubble")
                });
            }
            cWin.particles = arr.slice(-18);
            var quips = comp.hot ? ["Too toasty!", "Cooling off…"]
                      : comp.musicPlaying ? ["♪ vibing!", "♫ love this", "♪ bounce"]
                      : ["♡ happy!", "★ squishy", "~ splash", "blub ♡"];
            cWin.say(quips[Math.floor(Math.random() * quips.length)]);
        }

        Timer {
            interval: 4600; running: comp.live && !Tok.reducedMotion; repeat: true
            onTriggered: {
                var w = Math.max(400, cWin.width - 150);
                var h = Math.max(300, cWin.height);
                cWin.tx = 60 + Math.random() * (w - 60);
                cWin.ty = comp.species === "bunny" ? (h - 138) : Math.max(100, h - 260 + Math.random() * 130);
            }
        }

        Timer {
            interval: 34; running: comp.live && !Tok.reducedMotion; repeat: true
            onTriggered: {
                cWin.t += 0.034;
                var dx = cWin.tx - cWin.px;
                var dy = cWin.ty - cWin.py;
                var dist = Math.hypot(dx, dy);
                var spd = comp.musicPlaying ? 2.2 : (comp.hot ? 0.5 : 1.45);
                if (dist > 4) {
                    cWin.px += (dx / dist) * Math.min(spd, dist * 0.055);
                    cWin.py += (dy / dist) * Math.min(spd, dist * 0.055);
                    if (Math.abs(dx) > 6) cWin.dir = dx >= 0 ? 1 : -1;
                }
                if (cWin.joy > 0) cWin.joy = Math.max(0, cWin.joy - 0.03);
                if (cWin.particles.length) {
                    var next = [];
                    for (var i = 0; i < cWin.particles.length; i++) {
                        var p = cWin.particles[i];
                        p.y -= p.vy;
                        p.x += p.vx + Math.sin(cWin.t * 4 + i) * 0.35;
                        p.a -= 0.022;
                        if (p.a > 0.04) next.push(p);
                    }
                    cWin.particles = next;
                }
                petCanvas.requestPaint();
            }
        }

        Item {
            id: petBox
            x: Math.max(12, Math.min(cWin.width - width - 12, Math.round(cWin.px)))
            y: Math.max(54, Math.min(cWin.height - height - 12, Math.round(cWin.py)))
            width: 118; height: 118

            // Speech / Temp pill
            Rectangle {
                visible: cWin.moodText.length > 0 || comp.hot
                anchors { bottom: parent.top; bottomMargin: 2; horizontalCenter: parent.horizontalCenter }
                height: 24; width: mTxt.implicitWidth + 18; radius: 12
                color: Tok.alpha(Tok.surface, 0.95)
                border.width: 1; border.color: comp.hot ? Tok.crit : Tok.alpha(Tok.accent, 0.5)
                IndText {
                    id: mTxt; anchors.centerIn: parent
                    text: cWin.moodText.length ? cWin.moodText : ("CPU " + Math.round(comp.cpuTemp) + "°C")
                    sz: 10; font.weight: Font.DemiBold
                    color: comp.hot ? Tok.crit : Tok.accent
                }
            }

            Canvas {
                id: petCanvas
                anchors.fill: parent
                onPaint: {
                    var ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    var t = cWin.t;
                    var beat = comp.musicPlaying ? Math.abs(Math.sin(t * 7.0)) : 0;
                    var hop = Math.sin(t * 3.4) * 3.5 - cWin.joy * 10 - beat * 4.5;
                    var sx = 1.0 + Math.sin(t * 3.4) * 0.035 - cWin.joy * 0.08 + beat * 0.05;
                    var sy = 1.0 - Math.sin(t * 3.4) * 0.035 + cWin.joy * 0.10 - beat * 0.04;
                    var cx = width / 2, cy = height / 2 + 8 + hop;

                    function drawEllipse(x, y, rx, ry, rot) {
                        ctx.save(); ctx.translate(x, y); if (rot) ctx.rotate(rot); ctx.scale(rx, ry);
                        ctx.beginPath(); ctx.arc(0, 0, 1, 0, Math.PI * 2); ctx.restore();
                    }
                    function drawEye(ex, ey, r) {
                        if (cWin.blinking) {
                            ctx.strokeStyle = "#1b1d26"; ctx.lineWidth = 2.0; ctx.lineCap = "round";
                            ctx.beginPath(); ctx.arc(ex, ey + 1, r * 0.9, Math.PI * 1.15, Math.PI * 1.85); ctx.stroke();
                            return;
                        }
                        ctx.fillStyle = "#191c26";
                        ctx.beginPath(); ctx.arc(ex, ey, r, 0, Math.PI * 2); ctx.fill();
                        // Dual anime catchlights
                        ctx.fillStyle = "#ffffff";
                        ctx.beginPath(); ctx.arc(ex + r * 0.32, ey - r * 0.34, r * 0.36, 0, Math.PI * 2); ctx.fill();
                        ctx.beginPath(); ctx.arc(ex - r * 0.25, ey + r * 0.32, r * 0.16, 0, Math.PI * 2); ctx.fill();
                    }

                    // Soft ambient drop shadow beneath companion
                    ctx.fillStyle = Qt.rgba(0, 0, 0, Tok.light ? 0.12 : 0.28);
                    drawEllipse(cx, height - 16, 26 * (1 - cWin.joy * 0.25), 6, 0); ctx.fill();

                    // Thermal bubble when CPU >= 85°C
                    if (comp.hot) {
                        ctx.save();
                        ctx.beginPath(); ctx.arc(cx, cy - 4, 44, 0, Math.PI * 2);
                        ctx.fillStyle = Qt.rgba(Tok.crit.r, Tok.crit.g, Tok.crit.b, 0.13); ctx.fill();
                        ctx.lineWidth = 1.8; ctx.strokeStyle = Qt.rgba(Tok.crit.r, Tok.crit.g, Tok.crit.b, 0.55); ctx.stroke();
                        ctx.restore();
                    }

                    ctx.save();
                    ctx.translate(cx, cy);
                    ctx.scale(cWin.dir * sx, sy);

                    var acc = Tok.accent;
                    var sea = Tok.seaTone;

                    if (comp.species === "bunny") {
                        // ---- JAPANESE SEA BUNNY (Jorunna parva) ----
                        var earWig = Math.sin(t * 5.2) * 0.14;
                        // Fluffy tail flower rosette (back)
                        ctx.fillStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.32);
                        for (var p = 0; p < 5; p++) {
                            var ang = (p / 5) * Math.PI * 2 + t * 0.8;
                            ctx.beginPath(); ctx.arc(-22 + Math.cos(ang) * 4.5, -2 + Math.sin(ang) * 4.5, 4.2, 0, Math.PI * 2); ctx.fill();
                        }
                        // Mochi snow-white body with soft pearlescent radial gradient
                        var bg = ctx.createRadialGradient(4, -10, 4, 0, 2, 32);
                        bg.addColorStop(0.0, "#ffffff");
                        bg.addColorStop(0.75, "#f3f6fc");
                        bg.addColorStop(1.0, Qt.rgba(acc.r, acc.g, acc.b, 0.28));
                        ctx.fillStyle = bg;
                        drawEllipse(0, 2, 27, 20, 0); ctx.fill();
                        ctx.lineWidth = 1.4; ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.32); ctx.stroke();

                        // Bunny rhinophore ears (dark charcoal/accent tipped)
                        ctx.save(); ctx.translate(6, -15); ctx.rotate(-0.22 + earWig);
                        ctx.fillStyle = "#2b2f3d"; drawEllipse(0, -8, 3.6, 9.5, 0); ctx.fill(); ctx.restore();
                        ctx.save(); ctx.translate(15, -14); ctx.rotate(0.18 - earWig);
                        ctx.fillStyle = "#2b2f3d"; drawEllipse(0, -8, 3.6, 9.5, 0); ctx.fill(); ctx.restore();

                        // Tiny cute speckles on back
                        ctx.fillStyle = "rgba(43, 47, 61, 0.55)";
                        var spots = [[-12, -5, 1.7], [-6, -9, 1.4], [-15, 2, 1.5], [-4, 1, 1.3], [-10, 7, 1.5]];
                        for (var si = 0; si < spots.length; si++) {
                            ctx.beginPath(); ctx.arc(spots[si][0], spots[si][1], spots[si][2], 0, Math.PI * 2); ctx.fill();
                        }
                        // Rosy blush cheeks
                        ctx.fillStyle = "rgba(255, 130, 165, 0.45)";
                        drawEllipse(12, 7, 4.6, 2.8, 0); ctx.fill();
                        // Glossy eyes & tiny smile
                        drawEye(18, 1, 3.3);
                        ctx.strokeStyle = "#2b2f3d"; ctx.lineWidth = 1.5; ctx.lineCap = "round";
                        ctx.beginPath(); ctx.arc(22, 4, 2.6, 0.2, Math.PI * 0.85); ctx.stroke();

                    } else if (comp.species === "koi") {
                        // ---- ILLUSTRATED SPIRIT CALICO KOI ----
                        var sway = Math.sin(t * (comp.musicPlaying ? 9.5 : 5.5));
                        // Flowing translucent veil-tail (layered ribbons)
                        var tg = ctx.createLinearGradient(-16, 0, -44, 0);
                        tg.addColorStop(0.0, Qt.rgba(acc.r, acc.g, acc.b, 0.92));
                        tg.addColorStop(1.0, Qt.rgba(sea.r, sea.g, sea.b, 0.28));
                        ctx.fillStyle = tg;
                        ctx.beginPath();
                        ctx.moveTo(-14, -2);
                        ctx.bezierCurveTo(-24, -18 + sway * 7, -38, -22 + sway * 10, -44, -10 + sway * 11);
                        ctx.quadraticCurveTo(-33, sway * 4, -44, 12 + sway * 10);
                        ctx.bezierCurveTo(-36, 20 + sway * 8, -24, 16 + sway * 5, -14, 2);
                        ctx.closePath(); ctx.fill();

                        // Flowing translucent pectoral fin
                        ctx.fillStyle = Qt.rgba(sea.r, sea.g, sea.b, 0.45);
                        ctx.beginPath();
                        ctx.moveTo(6, 8);
                        ctx.quadraticCurveTo(0, 24 + sway * 4, -12, 20 + sway * 3);
                        ctx.quadraticCurveTo(-4, 11, 6, 8);
                        ctx.fill();

                        // Graceful curved body with pearl-to-accent gradient
                        var kg = ctx.createLinearGradient(28, -14, -16, 14);
                        kg.addColorStop(0.0, "#fffdf9");
                        kg.addColorStop(0.55, "#f4f0f8");
                        kg.addColorStop(1.0, Qt.rgba(acc.r, acc.g, acc.b, 0.35));
                        ctx.fillStyle = kg;
                        ctx.beginPath();
                        ctx.moveTo(28, 0);
                        ctx.bezierCurveTo(22, -16, -2, -16, -18, -4 + sway * 2);
                        ctx.quadraticCurveTo(-22, sway * 2, -18, 5 + sway * 2);
                        ctx.bezierCurveTo(-2, 16, 22, 15, 28, 0);
                        ctx.closePath(); ctx.fill();
                        ctx.lineWidth = 1.2; ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.35); ctx.stroke();

                        // Calico coral/gold markings
                        ctx.fillStyle = "#f26b5b";
                        drawEllipse(12, -5, 8, 5.5, -0.2); ctx.fill();
                        ctx.fillStyle = acc;
                        drawEllipse(-4, -2, 7.5, 5, 0.25); ctx.fill();
                        ctx.fillStyle = "#f5b84c";
                        drawEllipse(4, 4, 5, 3.2, -0.1); ctx.fill();

                        // Whisker barbels + rosy cheek + glossy eye
                        ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.65); ctx.lineWidth = 1.3; ctx.lineCap = "round";
                        ctx.beginPath(); ctx.moveTo(25, 4); ctx.quadraticCurveTo(32, 9 + sway * 2, 34, 12); ctx.stroke();
                        ctx.fillStyle = "rgba(255, 130, 165, 0.40)";
                        drawEllipse(17, 4, 3.8, 2.2, 0); ctx.fill();
                        drawEye(20, -2.5, 3.2);

                    } else if (comp.species === "jellyfish") {
                        // ---- LUMINOUS MOON JELLY ----
                        var pulse = 1 + 0.08 * Math.sin(t * 4.8);
                        ctx.scale(pulse, 2 - pulse);
                        // Bioluminescent outer aura
                        var aura = ctx.createRadialGradient(0, -4, 6, 0, 0, 38);
                        aura.addColorStop(0.0, Qt.rgba(acc.r, acc.g, acc.b, 0.30));
                        aura.addColorStop(1.0, "transparent");
                        ctx.fillStyle = aura;
                        ctx.beginPath(); ctx.arc(0, 0, 38, 0, Math.PI * 2); ctx.fill();

                        // 5 silky flowing ribbon tentacles
                        ctx.lineCap = "round";
                        for (var k = -2; k <= 2; k++) {
                            var tw = Math.sin(t * 4.5 + k * 1.1) * 6;
                            ctx.strokeStyle = Qt.rgba(sea.r, sea.g, sea.b, k === 0 ? 0.85 : 0.58);
                            ctx.lineWidth = k === 0 ? 3.0 : 2.1;
                            ctx.beginPath();
                            ctx.moveTo(k * 7, 6);
                            ctx.bezierCurveTo(k * 8 + tw, 16, k * 6 - tw, 24, k * 7 + tw * 0.7, 34);
                            ctx.stroke();
                        }
                        // Translucent gradient umbrella bell
                        var jg = ctx.createRadialGradient(-5, -14, 3, 0, -2, 26);
                        jg.addColorStop(0.0, "rgba(255, 255, 255, 0.92)");
                        jg.addColorStop(0.45, Qt.rgba(acc.r, acc.g, acc.b, 0.78));
                        jg.addColorStop(1.0, Qt.rgba(sea.r, sea.g, sea.b, 0.86));
                        ctx.fillStyle = jg;
                        ctx.beginPath();
                        ctx.arc(0, 5, 23, Math.PI, 0);
                        // Scalloped skirt
                        ctx.quadraticCurveTo(16, 11, 8, 7);
                        ctx.quadraticCurveTo(0, 12, -8, 7);
                        ctx.quadraticCurveTo(-16, 11, -23, 5);
                        ctx.closePath(); ctx.fill();

                        // Inner glowing specular highlight
                        ctx.fillStyle = "rgba(255, 255, 255, 0.45)";
                        drawEllipse(-7, -8, 6.5, 3.2, -0.45); ctx.fill();

                        // Cute face
                        ctx.fillStyle = "rgba(255, 130, 165, 0.45)";
                        drawEllipse(-10, 2, 3.6, 2.2, 0); ctx.fill();
                        drawEllipse(10, 2, 3.6, 2.2, 0); ctx.fill();
                        drawEye(-6, -2, 2.9);
                        drawEye(6, -2, 2.9);
                        ctx.strokeStyle = "#1d2030"; ctx.lineWidth = 1.4; ctx.lineCap = "round";
                        ctx.beginPath(); ctx.arc(0, 1, 2.5, 0.15, Math.PI - 0.15); ctx.stroke();

                    } else {
                        // ---- CHIBI AXOLOTL ----
                        var aw = Math.sin(t * 5.2) * 5;
                        // Crested translucent tail
                        ctx.fillStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.36);
                        ctx.beginPath();
                        ctx.moveTo(-10, -4);
                        ctx.quadraticCurveTo(-26, -12 + aw, -36, aw);
                        ctx.quadraticCurveTo(-26, 12 + aw, -10, 4);
                        ctx.closePath(); ctx.fill();

                        // 6 feathery coral-pink gill plumes (3 each side)
                        var gillCol = "#ff7fa3";
                        ctx.strokeStyle = gillCol; ctx.lineWidth = 3.2; ctx.lineCap = "round";
                        for (var g = -1; g <= 1; g++) {
                            var gw = Math.sin(t * 4 + g) * 2.5;
                            ctx.beginPath(); ctx.moveTo(4, -10 + g * 3); ctx.lineTo(-4 + gw, -20 + g * 5); ctx.stroke();
                            ctx.beginPath(); ctx.moveTo(4, 10 + g * 3);  ctx.lineTo(-4 - gw, 18 + g * 4); ctx.stroke();
                        }

                        // Plump pastel body + big chibi head
                        var axg = ctx.createRadialGradient(12, -6, 3, 4, 2, 28);
                        axg.addColorStop(0.0, "#fff0f6");
                        axg.addColorStop(0.65, "#ffd6e6");
                        axg.addColorStop(1.0, "#f5aec9");
                        ctx.fillStyle = axg;
                        drawEllipse(-4, 2, 16, 11, 0); ctx.fill();
                        drawEllipse(13, 0, 15, 13.5, 0); ctx.fill();

                        // Little paddling front paw
                        ctx.fillStyle = "#f5aec9";
                        drawEllipse(2, 12, 4.5, 3, 0.4 + Math.sin(t * 6) * 0.25); ctx.fill();

                        // Blush + glossy eyes + sweet :3 smile
                        ctx.fillStyle = "rgba(255, 105, 150, 0.45)";
                        drawEllipse(14, 6, 4.2, 2.5, 0); ctx.fill();
                        drawEye(19, -2.5, 3.4);
                        ctx.strokeStyle = "#3a2230"; ctx.lineWidth = 1.5; ctx.lineCap = "round";
                        ctx.beginPath(); ctx.arc(21, 3.5, 3.2, 0.15, Math.PI * 0.85); ctx.stroke();
                    }
                    ctx.restore();

                    // Floating hearts, notes, stars & bubbles
                    for (var bi = 0; bi < cWin.particles.length; bi++) {
                        var pt = cWin.particles[bi];
                        ctx.save();
                        ctx.globalAlpha = Math.max(0, Math.min(1, pt.a));
                        if (pt.kind === "heart") {
                            ctx.fillStyle = "#ff6b9a";
                            ctx.font = "bold 12px sans-serif";
                            ctx.fillText("♥", pt.x - 5, pt.y + 4);
                        } else if (pt.kind === "note") {
                            ctx.fillStyle = Tok.accent;
                            ctx.font = "bold 13px sans-serif";
                            ctx.fillText("♪", pt.x - 4, pt.y + 4);
                        } else if (pt.kind === "star") {
                            ctx.fillStyle = "#ffd166";
                            ctx.font = "bold 12px sans-serif";
                            ctx.fillText("✦", pt.x - 4, pt.y + 4);
                        } else {
                            ctx.beginPath(); ctx.arc(pt.x, pt.y, pt.r, 0, Math.PI * 2);
                            ctx.fillStyle = "rgba(255,255,255,0.28)"; ctx.fill();
                            ctx.lineWidth = 1.2; ctx.strokeStyle = Tok.accent; ctx.stroke();
                        }
                        ctx.restore();
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: (e) => {
                    if (e.button === Qt.RightButton) {
                        comp.cycleSpecies();
                        cWin.say(comp.prettyName(comp.species));
                    } else {
                        cWin.pet();
                    }
                }
            }
        }
    }
}
