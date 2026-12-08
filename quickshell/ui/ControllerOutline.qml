// Schematic line-art interactive controller outline for Settings -> Controllers.
// Uses parametric concentric shoulder arcs (zero bumper/trigger clipping) and distinct
// hardware-accurate silhouettes for Switch 2 Pro, Switch Pro, DualSense, Xbox Series,
// and Generic controllers, styled strictly with sea-shell Tok tokens.
import QtQuick

Item {
    id: outline
    implicitWidth: 520
    implicitHeight: 320

    property string family: "xbox_series"   // switch2_pro | switch_pro | dualsense | xbox_series | generic
    property var axes: ({ lx: 0, ly: 0, rx: 0, ry: 0, lt: 0, rt: 0, hx: 0, hy: 0 })
    property var buttons: ({})              // { south: true, east: true, ... }
    property color lightbarColor: Tok.accent
    property bool live: false
    property bool darkSurface: false

    onFamilyChanged: canvas.requestPaint()
    onAxesChanged: canvas.requestPaint()
    onButtonsChanged: canvas.requestPaint()
    onLightbarColorChanged: canvas.requestPaint()
    onLiveChanged: canvas.requestPaint()
    onDarkSurfaceChanged: canvas.requestPaint()

    Connections {
        target: Tok
        function onChanged() { canvas.requestPaint(); }
    }

    function isDown(name) {
        return !!(outline.buttons && outline.buttons[name]);
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        antialiasing: true
        renderStrategy: Canvas.Cooperative

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            if (width <= 2 || height <= 2) return;

            var vw = 520, vh = 326;
            var sc = Math.min((width - 20) / vw, (height - 14) / vh);
            var ox = (width - vw * sc) * 0.5;
            var oy = (height - vh * sc) * 0.5;

            ctx.save();
            ctx.translate(ox, oy);
            ctx.scale(sc, sc);

            var fam = outline.family || "generic";
            var ax = outline.axes || ({ lx: 0, ly: 0, rx: 0, ry: 0, lt: 0, rt: 0, hx: 0, hy: 0 });

            var isDark = outline.darkSurface || !Tok.light;
            var baseInk   = isDark ? Qt.rgba(0.95, 0.96, 0.98, 1) : Tok.ink;
            var cLine     = "" + baseInk;
            var cLineMid  = "" + Tok.alpha(baseInk, isDark ? 0.82 : 0.72);
            var cLineSoft = "" + Tok.alpha(baseInk, isDark ? 0.32 : 0.28);
            var accCol    = (outline.darkSurface && Tok.light)
                            ? Qt.hsla(Math.max(0, Tok.accent.hslHue), 0.72, 0.68, 1)
                            : Tok.accent;
            var cAcc      = "" + accCol;
            var cAccInk   = isDark ? "#0d1117" : ("" + Tok.accentInk);
            var cAccFill  = "" + Tok.alpha(accCol, 0.24);

            function down(k) { return outline.isDown(k); }

            function roundRect(x, y, w, h, r) {
                var rr = Math.min(r, w * 0.5, h * 0.5);
                ctx.beginPath();
                ctx.moveTo(x + rr, y);
                ctx.lineTo(x + w - rr, y);
                ctx.quadraticCurveTo(x + w, y, x + w, y + rr);
                ctx.lineTo(x + w, y + h - rr);
                ctx.quadraticCurveTo(x + w, y + h, x + w - rr, y + h);
                ctx.lineTo(x + rr, y + h);
                ctx.quadraticCurveTo(x, y + h, x, y + h - rr);
                ctx.lineTo(x, y + rr);
                ctx.quadraticCurveTo(x, y, x + rr, y);
                ctx.closePath();
            }

            // Evaluate cubic Bezier point & outward-upward unit normal at t in [0, 1].
            function cubicPt(p0, p1, p2, p3, t) {
                var u = 1 - t;
                var x = u*u*u*p0[0] + 3*u*u*t*p1[0] + 3*u*t*t*p2[0] + t*t*t*p3[0];
                var y = u*u*u*p0[1] + 3*u*u*t*p1[1] + 3*u*t*t*p2[1] + t*t*t*p3[1];
                var dx = 3*u*u*(p1[0]-p0[0]) + 6*u*t*(p2[0]-p1[0]) + 3*t*t*(p3[0]-p2[0]);
                var dy = 3*u*u*(p1[1]-p0[1]) + 6*u*t*(p2[1]-p1[1]) + 3*t*t*(p3[1]-p2[1]);
                var len = Math.sqrt(dx*dx + dy*dy) || 1;
                // Pick normal pointing upward/outward (negative y)
                var nx = dy / len, ny = -dx / len;
                if (ny > 0) { nx = -nx; ny = -ny; }
                return [x, y, nx, ny];
            }

            // Draws a closed parallel band strictly between normal offsets [dIn, dOut]
            // along the shoulder Bezier curve, making bumper/trigger/body overlap impossible.
            function drawOffsetBand(p0, p1, p2, p3, t0, t1, dIn, dOut, fillStyle, fillAlpha, strokeStyle, lineW) {
                var steps = 18;
                ctx.save();
                ctx.beginPath();
                for (var i = 0; i <= steps; i++) {
                    var t = t0 + (t1 - t0) * (i / steps);
                    var q = cubicPt(p0, p1, p2, p3, t);
                    var x = q[0] + q[2] * dOut, y = q[1] + q[3] * dOut;
                    if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
                }
                for (var j = steps; j >= 0; j--) {
                    var tj = t0 + (t1 - t0) * (j / steps);
                    var qj = cubicPt(p0, p1, p2, p3, tj);
                    ctx.lineTo(qj[0] + qj[2] * dIn, qj[1] + qj[3] * dIn);
                }
                ctx.closePath();
                if (fillStyle) {
                    ctx.save();
                    ctx.globalAlpha = fillAlpha;
                    ctx.fillStyle = fillStyle;
                    ctx.fill();
                    ctx.restore();
                }
                ctx.strokeStyle = strokeStyle;
                ctx.lineWidth = lineW;
                ctx.lineJoin = "round";
                ctx.stroke();
                ctx.restore();
            }

            // Concentric non-clipping bumper (inner band) + trigger (outer band) for both sides
            function drawShoulders(leftCurve, rightCurve, ltVal, ltDown, lbDown, rtVal, rtDown, rbDown) {
                var lPct = Math.max(0, Math.min(1, Number(ltVal) || 0));
                if (ltDown && lPct < 0.05) lPct = 1.0;
                var lTrLit = ltDown || lPct > 0.05;

                var rPct = Math.max(0, Math.min(1, Number(rtVal) || 0));
                if (rtDown && rPct < 0.05) rPct = 1.0;
                var rTrLit = rtDown || rPct > 0.05;

                // Left bumper: d=[4, 12], t=[0.08, 0.90]
                drawOffsetBand(leftCurve[0], leftCurve[1], leftCurve[2], leftCurve[3],
                    0.08, 0.90, 4, 12,
                    lbDown ? cAcc : "", 1.0,
                    lbDown ? cAcc : cLine, lbDown ? 2.1 : 1.75);
                // Left trigger: d=[16, 25], t=[0.22, 0.84] — strictly outside bumper, zero overlap
                drawOffsetBand(leftCurve[0], leftCurve[1], leftCurve[2], leftCurve[3],
                    0.22, 0.84, 16, 25,
                    lTrLit ? cAcc : "", 0.25 + 0.75 * lPct,
                    lTrLit ? cAcc : cLineMid, lTrLit ? 2.1 : 1.55);

                // Right bumper: d=[4, 12], t=[0.10, 0.92]
                drawOffsetBand(rightCurve[0], rightCurve[1], rightCurve[2], rightCurve[3],
                    0.10, 0.92, 4, 12,
                    rbDown ? cAcc : "", 1.0,
                    rbDown ? cAcc : cLine, rbDown ? 2.1 : 1.75);
                // Right trigger: d=[16, 25], t=[0.16, 0.78] — strictly outside bumper, zero overlap
                drawOffsetBand(rightCurve[0], rightCurve[1], rightCurve[2], rightCurve[3],
                    0.16, 0.78, 16, 25,
                    rTrLit ? cAcc : "", 0.25 + 0.75 * rPct,
                    rTrLit ? cAcc : cLineMid, rTrLit ? 2.1 : 1.55);
            }

            // Concentric triple-ring thumbstick
            function drawStick(cx, cy, sx, sy, clicked) {
                var wellR = 29;
                var rimR  = 20;
                var capR  = 14;
                var travel = 10.5;
                var dx = Math.max(-1, Math.min(1, Number(sx) || 0));
                var dy = Math.max(-1, Math.min(1, Number(sy) || 0));
                var mag = Math.sqrt(dx * dx + dy * dy);
                if (mag > 1) { dx /= mag; dy /= mag; }
                var moved = mag > 0.08;

                ctx.beginPath();
                ctx.arc(cx, cy, wellR, 0, Math.PI * 2);
                if (clicked) { ctx.fillStyle = cAccFill; ctx.fill(); }
                ctx.strokeStyle = (clicked || moved) ? cAcc : cLineSoft;
                ctx.lineWidth = (clicked || moved) ? 1.8 : 1.3;
                ctx.stroke();

                var px = cx + dx * travel;
                var py = cy + dy * travel;

                if (moved) {
                    ctx.beginPath();
                    ctx.moveTo(cx, cy);
                    ctx.lineTo(px, py);
                    ctx.strokeStyle = cAcc;
                    ctx.lineWidth = 1.6;
                    ctx.stroke();
                }

                ctx.beginPath();
                ctx.arc(px, py, rimR, 0, Math.PI * 2);
                if (clicked) { ctx.fillStyle = cAcc; ctx.fill(); }
                ctx.strokeStyle = (clicked || moved) ? cAcc : cLine;
                ctx.lineWidth = (clicked || moved) ? 2.1 : 1.75;
                ctx.stroke();

                ctx.beginPath();
                ctx.arc(px, py, capR, 0, Math.PI * 2);
                ctx.strokeStyle = clicked ? cAccInk : (moved ? cAcc : cLineMid);
                ctx.lineWidth = 1.3;
                ctx.stroke();
            }

            function drawHollowCircle(cx, cy, r, label, active, fontSz) {
                ctx.beginPath();
                ctx.arc(cx, cy, r, 0, Math.PI * 2);
                if (active) { ctx.fillStyle = cAcc; ctx.fill(); }
                ctx.strokeStyle = active ? cAcc : cLine;
                ctx.lineWidth = active ? 2.0 : 1.6;
                ctx.stroke();

                if (label) {
                    ctx.fillStyle = active ? cAccInk : cLine;
                    ctx.font = "500 " + (fontSz || 14) + "px \"" + Tok.sans + "\"";
                    ctx.textAlign = "center";
                    ctx.textBaseline = "middle";
                    ctx.fillText(label, cx, cy + 0.5);
                }
            }

            function drawHollowPill(cx, cy, w, h, label, active, fontSz, dashed, angle) {
                ctx.save();
                ctx.translate(cx, cy);
                if (angle) ctx.rotate(angle);
                roundRect(-w * 0.5, -h * 0.5, w, h, Math.min(h * 0.48, 6));
                if (active) { ctx.fillStyle = cAcc; ctx.fill(); }
                if (dashed && !active) ctx.setLineDash([4, 3]);
                ctx.strokeStyle = active ? cAcc : (dashed ? cLineSoft : cLine);
                ctx.lineWidth = active ? 2.0 : 1.5;
                ctx.stroke();
                ctx.setLineDash([]);
                if (label) {
                    ctx.fillStyle = active ? cAccInk : (dashed ? cLineMid : cLine);
                    ctx.font = "600 " + (fontSz || 10) + "px \"" + Tok.mono + "\"";
                    ctx.textAlign = "center";
                    ctx.textBaseline = "middle";
                    ctx.fillText(label, 0, 0.5);
                }
                ctx.restore();
            }

            function drawCrossDpad(cx, cy, style) {
                var u = down("up"), d = down("down"), l = down("left"), r = down("right");

                if (style === "dish") {
                    ctx.beginPath();
                    ctx.arc(cx, cy, 27, 0, Math.PI * 2);
                    ctx.strokeStyle = (u || d || l || r) ? cAcc : cLineSoft;
                    ctx.lineWidth = 1.5;
                    ctx.stroke();
                }

                if (style === "segmented") {
                    var segs = [
                        { on: u, pts: [[cx - 8, cy - 26], [cx + 8, cy - 26], [cx + 8, cy - 12], [cx, cy - 5], [cx - 8, cy - 12]] },
                        { on: d, pts: [[cx - 8, cy + 26], [cx + 8, cy + 26], [cx + 8, cy + 12], [cx, cy + 5], [cx - 8, cy + 12]] },
                        { on: l, pts: [[cx - 26, cy - 8], [cx - 26, cy + 8], [cx - 12, cy + 8], [cx - 5, cy], [cx - 12, cy - 8]] },
                        { on: r, pts: [[cx + 26, cy - 8], [cx + 26, cy + 8], [cx + 12, cy + 8], [cx + 5, cy], [cx + 12, cy - 8]] }
                    ];
                    for (var i = 0; i < segs.length; i++) {
                        var sg = segs[i];
                        ctx.beginPath();
                        ctx.moveTo(sg.pts[0][0], sg.pts[0][1]);
                        for (var j = 1; j < sg.pts.length; j++) ctx.lineTo(sg.pts[j][0], sg.pts[j][1]);
                        ctx.closePath();
                        if (sg.on) { ctx.fillStyle = cAcc; ctx.fill(); }
                        ctx.strokeStyle = sg.on ? cAcc : cLine;
                        ctx.lineWidth = sg.on ? 2.0 : 1.6;
                        ctx.lineJoin = "round";
                        ctx.stroke();
                    }
                    return;
                }

                var a = 24, w = 8.5;
                var fills = [
                    { on: u, x: cx - w, y: cy - a, w: w * 2, h: a - w },
                    { on: d, x: cx - w, y: cy + w, w: w * 2, h: a - w },
                    { on: l, x: cx - a, y: cy - w, w: a - w, h: w * 2 },
                    { on: r, x: cx + w, y: cy - w, w: a - w, h: w * 2 }
                ];
                for (var k = 0; k < fills.length; k++) {
                    if (fills[k].on) {
                        roundRect(fills[k].x, fills[k].y, fills[k].w, fills[k].h, 3);
                        ctx.fillStyle = cAcc;
                        ctx.fill();
                    }
                }
                ctx.beginPath();
                ctx.moveTo(cx - w, cy - a);
                ctx.lineTo(cx + w, cy - a);
                ctx.lineTo(cx + w, cy - w);
                ctx.lineTo(cx + a, cy - w);
                ctx.lineTo(cx + a, cy + w);
                ctx.lineTo(cx + w, cy + w);
                ctx.lineTo(cx + w, cy + a);
                ctx.lineTo(cx - w, cy + a);
                ctx.lineTo(cx - w, cy + w);
                ctx.lineTo(cx - a, cy + w);
                ctx.lineTo(cx - a, cy - w);
                ctx.lineTo(cx - w, cy - w);
                ctx.closePath();
                ctx.strokeStyle = cLine;
                ctx.lineWidth = 1.75;
                ctx.lineJoin = "round";
                ctx.stroke();

                function miniTri(tx, ty, rot, on) {
                    ctx.save();
                    ctx.translate(tx, ty);
                    ctx.rotate(rot);
                    ctx.beginPath();
                    ctx.moveTo(0, -3);
                    ctx.lineTo(3, 2.5);
                    ctx.lineTo(-3, 2.5);
                    ctx.closePath();
                    ctx.fillStyle = on ? cAccInk : cLineSoft;
                    ctx.fill();
                    ctx.restore();
                }
                miniTri(cx, cy - 17, 0, u);
                miniTri(cx, cy + 17, Math.PI, d);
                miniTri(cx - 17, cy, -Math.PI * 0.5, l);
                miniTri(cx + 17, cy, Math.PI * 0.5, r);
            }

            function drawFaceDiamond(cx, cy, labels, btnR, spread) {
                var sp = spread || 28, r = btnR || 14;
                drawHollowCircle(cx, cy - sp, r, labels.north, down("north"), 13);
                drawHollowCircle(cx, cy + sp, r, labels.south, down("south"), 13);
                drawHollowCircle(cx - sp, cy, r, labels.west,  down("west"),  13);
                drawHollowCircle(cx + sp, cy, r, labels.east,  down("east"),  13);
            }

            function drawDualSenseSymbols(cx, cy) {
                var sp = 28, r = 14;
                var items = [
                    { k: "north", x: cx, y: cy - sp, sym: "tri" },
                    { k: "south", x: cx, y: cy + sp, sym: "cross" },
                    { k: "west",  x: cx - sp, y: cy, sym: "sq" },
                    { k: "east",  x: cx + sp, y: cy, sym: "circ" }
                ];
                for (var i = 0; i < items.length; i++) {
                    var it = items[i], on = down(it.k);
                    drawHollowCircle(it.x, it.y, r, "", on, 12);
                    var sr = 5.4;
                    ctx.strokeStyle = on ? cAccInk : cLine;
                    ctx.lineWidth = 1.6;
                    ctx.lineJoin = "round";
                    ctx.lineCap = "round";
                    if (it.sym === "tri") {
                        ctx.beginPath();
                        ctx.moveTo(it.x, it.y - sr);
                        ctx.lineTo(it.x + sr, it.y + sr * 0.8);
                        ctx.lineTo(it.x - sr, it.y + sr * 0.8);
                        ctx.closePath();
                        ctx.stroke();
                    } else if (it.sym === "cross") {
                        ctx.beginPath();
                        ctx.moveTo(it.x - sr * 0.82, it.y - sr * 0.82);
                        ctx.lineTo(it.x + sr * 0.82, it.y + sr * 0.82);
                        ctx.moveTo(it.x + sr * 0.82, it.y - sr * 0.82);
                        ctx.lineTo(it.x - sr * 0.82, it.y + sr * 0.82);
                        ctx.stroke();
                    } else if (it.sym === "sq") {
                        ctx.strokeRect(it.x - sr * 0.78, it.y - sr * 0.78, sr * 1.56, sr * 1.56);
                    } else if (it.sym === "circ") {
                        ctx.beginPath();
                        ctx.arc(it.x, it.y, sr * 0.88, 0, Math.PI * 2);
                        ctx.stroke();
                    }
                }
            }

            function drawCaptureBtn(cx, cy, active) {
                roundRect(cx - 8.5, cy - 8.5, 17, 17, 3.5);
                if (active) { ctx.fillStyle = cAcc; ctx.fill(); }
                ctx.strokeStyle = active ? cAcc : cLine;
                ctx.lineWidth = 1.55;
                ctx.stroke();
                ctx.beginPath();
                ctx.arc(cx, cy, 4.3, 0, Math.PI * 2);
                ctx.strokeStyle = active ? cAccInk : cLineMid;
                ctx.lineWidth = 1.3;
                ctx.stroke();
            }

            function drawHomeBtn(cx, cy, r, active) {
                ctx.beginPath();
                ctx.arc(cx, cy, r, 0, Math.PI * 2);
                if (active) { ctx.fillStyle = cAcc; ctx.fill(); }
                ctx.strokeStyle = active ? cAcc : cLine;
                ctx.lineWidth = 1.55;
                ctx.stroke();
                ctx.beginPath();
                ctx.moveTo(cx, cy - 4.2);
                ctx.lineTo(cx + 4.5, cy);
                ctx.lineTo(cx + 3.2, cy);
                ctx.lineTo(cx + 3.2, cy + 4);
                ctx.lineTo(cx - 3.2, cy + 4);
                ctx.lineTo(cx - 3.2, cy);
                ctx.lineTo(cx - 4.5, cy);
                ctx.closePath();
                ctx.strokeStyle = active ? cAccInk : cLineMid;
                ctx.lineWidth = 1.25;
                ctx.lineJoin = "round";
                ctx.stroke();
            }

            // ===================== 1. SWITCH 2 PRO CONTROLLER =====================
            if (fam === "switch2_pro") {
                // Traced directly from the real Nintendo Switch 2 Pro Controller front profile:
                // smoothly arched top with two-tone L/R shoulder caps, sweeping faceplate contour,
                // − / + top center, Capture / Home mid center, C button at bottom center between
                // D-pad and right stick, GL / GR rear grip paddles, and bottom 3.5mm jack.
                var sw2L = [[102, 86], [122, 56], [164, 48], [210, 48]];
                var sw2R = [[310, 48], [356, 48], [398, 56], [418, 86]];
                drawShoulders(sw2L, sw2R, ax.lt, down("zl"), down("l"), ax.rt, down("zr"), down("r"));

                // Outer body silhouette matching the real Switch 2 Pro handles & gently arched top
                ctx.beginPath();
                ctx.moveTo(210, 48);
                ctx.quadraticCurveTo(260, 45, 310, 48);
                ctx.bezierCurveTo(356, 48, 398, 56, 418, 86);
                ctx.bezierCurveTo(436, 128, 450, 206, 450, 258);
                ctx.bezierCurveTo(450, 290, 434, 306, 412, 304);
                ctx.bezierCurveTo(392, 302, 376, 282, 362, 256);
                ctx.bezierCurveTo(350, 234, 340, 222, 326, 220);
                ctx.lineTo(194, 220);
                ctx.bezierCurveTo(180, 222, 170, 234, 158, 256);
                ctx.bezierCurveTo(144, 282, 128, 302, 108, 304);
                ctx.bezierCurveTo(86, 306, 70, 290, 70, 258);
                ctx.bezierCurveTo(70, 206, 84, 128, 102, 86);
                ctx.bezierCurveTo(122, 56, 164, 48, 210, 48);
                ctx.closePath();
                ctx.strokeStyle = cLine;
                ctx.lineWidth = 2.6;
                ctx.lineJoin = "round";
                ctx.stroke();

                // Real Switch 2 Pro curved inner faceplate contour sweeping into bottom flat edge
                ctx.beginPath();
                ctx.moveTo(96, 108);
                ctx.bezierCurveTo(96, 152, 122, 198, 156, 214);
                ctx.quadraticCurveTo(170, 220, 194, 220);
                ctx.moveTo(424, 108);
                ctx.bezierCurveTo(424, 152, 398, 198, 364, 214);
                ctx.quadraticCurveTo(350, 220, 326, 220);
                ctx.strokeStyle = cLineSoft;
                ctx.lineWidth = 1.25;
                ctx.stroke();

                // Top-edge subtle player LED dots (Switch 2 Pro top edge)
                for (var p2 = 0; p2 < 4; p2++) {
                    ctx.beginPath();
                    ctx.arc(242 + p2 * 12, 55, 1.9, 0, Math.PI * 2);
                    ctx.fillStyle = p2 === 0 ? cAcc : cLineSoft;
                    ctx.fill();
                }

                // Bottom-center 3.5mm audio jack notch
                ctx.beginPath();
                ctx.arc(260, 220, 4.0, Math.PI, 0, false);
                ctx.strokeStyle = cLineSoft;
                ctx.lineWidth = 1.3;
                ctx.stroke();

                // Exact center buttons from real Switch 2 Pro photo:
                // − and + near top, Capture and Home in middle, C at very bottom center
                drawHollowCircle(212, 90, 9.5, "−", down("view"), 15);
                drawHollowCircle(308, 90, 9.5, "+", down("menu"), 15);
                drawCaptureBtn(234, 122, down("share"));
                drawHomeBtn(286, 122, 9.5, down("home"));
                drawHollowPill(260, 200, 19, 19, "C", down("c"), 11, false, 0);

                // Rear grip paddles (GL / GR) tucked cleanly along the lower handles
                drawHollowPill(112, 260, 34, 19, "GL", down("gl"), 10, true,  0.34);
                drawHollowPill(408, 260, 34, 19, "GR", down("gr"), 10, true, -0.34);

                // Sticks, crisp cross D-pad, and slightly larger closely-grouped ABXY
                drawStick(150, 120, ax.lx, ax.ly, down("l3"));
                drawCrossDpad(198, 178, "cross");
                drawStick(316, 178, ax.rx, ax.ry, down("r3"));
                drawFaceDiamond(372, 120, { north: "X", south: "B", west: "Y", east: "A" }, 15, 29);

            // ===================== 2. SWITCH 1 PRO CONTROLLER =====================
            } else if (fam === "switch_pro") {
                // Classic Switch Pro: slightly wider grips, sweeping diagonal grip seams,
                // bottom-bridge 4 player LEDs, no C button, no GL/GR, no 3.5mm jack.
                var sw1L = [[98, 90], [116, 62], [158, 52], [206, 52]];
                var sw1R = [[314, 52], [362, 52], [404, 62], [422, 90]];
                drawShoulders(sw1L, sw1R, ax.lt, down("zl"), down("l"), ax.rt, down("zr"), down("r"));

                ctx.beginPath();
                ctx.moveTo(206, 52);
                ctx.lineTo(314, 52);
                ctx.bezierCurveTo(362, 52, 404, 62, 422, 90);
                ctx.bezierCurveTo(440, 136, 456, 212, 454, 264);
                ctx.bezierCurveTo(452, 296, 434, 310, 412, 308);
                ctx.bezierCurveTo(392, 306, 380, 286, 368, 262);
                ctx.bezierCurveTo(356, 238, 344, 216, 328, 212);
                ctx.lineTo(192, 212);
                ctx.bezierCurveTo(176, 216, 164, 238, 152, 262);
                ctx.bezierCurveTo(140, 286, 128, 306, 108, 308);
                ctx.bezierCurveTo(86, 310, 68, 296, 66, 264);
                ctx.bezierCurveTo(64, 212, 80, 136, 98, 90);
                ctx.bezierCurveTo(116, 62, 158, 52, 206, 52);
                ctx.closePath();
                ctx.strokeStyle = cLine;
                ctx.lineWidth = 2.6;
                ctx.lineJoin = "round";
                ctx.stroke();

                // Signature Switch 1 Pro diagonal grip seam lines
                ctx.beginPath();
                ctx.moveTo(86, 130);
                ctx.quadraticCurveTo(132, 174, 174, 220);
                ctx.moveTo(434, 130);
                ctx.quadraticCurveTo(388, 174, 346, 220);
                ctx.strokeStyle = cLineSoft;
                ctx.lineWidth = 1.35;
                ctx.stroke();

                // 4 Player LEDs on the BOTTOM bridge (Switch 1 Pro hardware detail)
                for (var p1 = 0; p1 < 4; p1++) {
                    ctx.beginPath();
                    ctx.arc(242 + p1 * 12, 200, 2.2, 0, Math.PI * 2);
                    ctx.fillStyle = p1 === 0 ? cAcc : cLineSoft;
                    ctx.fill();
                }

                drawHollowCircle(214, 92, 9.5, "−", down("view"), 15);
                drawHollowCircle(306, 92, 9.5, "+", down("menu"), 15);
                drawCaptureBtn(234, 126, down("share"));
                drawHomeBtn(286, 126, 9.5, down("home"));

                drawStick(150, 122, ax.lx, ax.ly, down("l3"));
                drawCrossDpad(198, 176, "cross");
                drawStick(316, 176, ax.rx, ax.ry, down("r3"));
                drawFaceDiamond(370, 122, { north: "X", south: "B", west: "Y", east: "A" }, 13.5, 28);

            // ===================== 3. SONY DUALSENSE (PS5) =====================
            } else if (fam === "dualsense") {
                var dsL = [[94, 102], [112, 66], [148, 54], [192, 54]];
                var dsR = [[328, 54], [372, 54], [408, 66], [426, 102]];
                drawShoulders(dsL, dsR, ax.lt, down("zl"), down("l"), ax.rt, down("zr"), down("r"));

                ctx.beginPath();
                ctx.moveTo(192, 54);
                ctx.lineTo(328, 54);
                ctx.bezierCurveTo(372, 54, 408, 66, 426, 102);
                ctx.bezierCurveTo(446, 152, 460, 224, 446, 274);
                ctx.bezierCurveTo(438, 300, 416, 310, 398, 300);
                ctx.bezierCurveTo(382, 290, 370, 260, 354, 230);
                ctx.bezierCurveTo(346, 214, 336, 206, 318, 206);
                ctx.lineTo(202, 206);
                ctx.bezierCurveTo(184, 206, 174, 214, 166, 230);
                ctx.bezierCurveTo(150, 260, 138, 290, 122, 300);
                ctx.bezierCurveTo(104, 310, 82, 300, 74, 274);
                ctx.bezierCurveTo(60, 224, 74, 152, 94, 102);
                ctx.bezierCurveTo(112, 66, 148, 54, 192, 54);
                ctx.closePath();
                ctx.strokeStyle = cLine;
                ctx.lineWidth = 2.6;
                ctx.lineJoin = "round";
                ctx.stroke();

                // Signature DualSense curved two-tone core contour
                ctx.beginPath();
                ctx.moveTo(164, 224);
                ctx.bezierCurveTo(172, 158, 192, 142, 222, 142);
                ctx.lineTo(298, 142);
                ctx.bezierCurveTo(328, 142, 348, 158, 356, 224);
                ctx.strokeStyle = cLineSoft;
                ctx.lineWidth = 1.35;
                ctx.stroke();

                // Trapezoidal Touchpad
                var tpOn = down("touchpad");
                ctx.beginPath();
                ctx.moveTo(192, 60);
                ctx.lineTo(328, 60);
                ctx.lineTo(318, 124);
                ctx.quadraticCurveTo(316, 131, 308, 131);
                ctx.lineTo(212, 131);
                ctx.quadraticCurveTo(204, 131, 202, 124);
                ctx.closePath();
                if (tpOn) { ctx.fillStyle = cAccFill; ctx.fill(); }
                ctx.strokeStyle = tpOn ? cAcc : cLineMid;
                ctx.lineWidth = tpOn ? 2.0 : 1.5;
                ctx.stroke();

                // Flanking RGB Lightbar strips
                ctx.strokeStyle = "" + outline.lightbarColor;
                ctx.lineWidth = 3.2;
                ctx.lineCap = "round";
                ctx.beginPath();
                ctx.moveTo(187, 66);
                ctx.lineTo(197, 124);
                ctx.moveTo(333, 66);
                ctx.lineTo(323, 124);
                ctx.stroke();

                drawHollowPill(172, 86, 10, 22, "", down("view"), 8, false, -0.15);
                drawHollowPill(348, 86, 10, 22, "", down("menu"), 8, false,  0.15);
                drawHollowCircle(260, 168, 11, "PS", down("home"), 9);
                drawHollowPill(260, 192, 22, 7, "", down("mute"), 7, false, 0);

                drawCrossDpad(132, 126, "segmented");
                drawDualSenseSymbols(388, 126);
                drawStick(198, 174, ax.lx, ax.ly, down("l3"));
                drawStick(322, 174, ax.rx, ax.ry, down("r3"));

            // ===================== 4. XBOX SERIES X|S =====================
            } else if (fam === "xbox_series") {
                var xbL = [[94, 106], [112, 70], [154, 54], [206, 54]];
                var xbR = [[314, 54], [366, 54], [408, 70], [426, 106]];
                drawShoulders(xbL, xbR, ax.lt, down("zl"), down("l"), ax.rt, down("zr"), down("r"));

                ctx.beginPath();
                ctx.moveTo(206, 54);
                ctx.quadraticCurveTo(260, 46, 314, 54);
                ctx.bezierCurveTo(366, 54, 408, 70, 426, 106);
                ctx.bezierCurveTo(446, 156, 458, 228, 440, 276);
                ctx.bezierCurveTo(428, 304, 402, 308, 382, 290);
                ctx.bezierCurveTo(364, 272, 352, 236, 332, 216);
                ctx.quadraticCurveTo(324, 210, 312, 210);
                ctx.lineTo(208, 210);
                ctx.quadraticCurveTo(196, 210, 188, 216);
                ctx.bezierCurveTo(168, 236, 156, 272, 138, 290);
                ctx.bezierCurveTo(118, 308, 92, 304, 80, 276);
                ctx.bezierCurveTo(62, 228, 74, 156, 94, 106);
                ctx.bezierCurveTo(112, 70, 154, 54, 206, 54);
                ctx.closePath();
                ctx.strokeStyle = cLine;
                ctx.lineWidth = 2.6;
                ctx.lineJoin = "round";
                ctx.stroke();

                drawHollowCircle(260, 86, 16, "X", down("home"), 15);
                drawHollowCircle(218, 126, 9.5, "⧉", down("view"), 11);
                drawHollowPill(260, 140, 22, 13, "↑", down("share"), 10, false, 0);
                drawHollowCircle(302, 126, 9.5, "≡", down("menu"), 12);

                drawStick(150, 122, ax.lx, ax.ly, down("l3"));
                drawCrossDpad(198, 178, "dish");
                drawStick(318, 178, ax.rx, ax.ry, down("r3"));
                drawFaceDiamond(370, 122, { north: "Y", south: "A", west: "X", east: "B" }, 14, 28);

                if (down("gl") || down("gr") || down("gl2") || down("gr2")) {
                    drawHollowPill(116, 258, 34, 19, "P1", down("gl"), 10, true,  0.30);
                    drawHollowPill(404, 258, 34, 19, "P2", down("gr"), 10, true, -0.30);
                }

            // ===================== 5. GENERIC / ANY OTHER =====================
            } else {
                var gnL = [[96, 104], [114, 68], [156, 54], [206, 54]];
                var gnR = [[314, 54], [364, 54], [406, 68], [424, 104]];
                drawShoulders(gnL, gnR, ax.lt, down("zl"), down("l"), ax.rt, down("zr"), down("r"));

                ctx.beginPath();
                ctx.moveTo(206, 54);
                ctx.lineTo(314, 54);
                ctx.bezierCurveTo(364, 54, 406, 68, 424, 104);
                ctx.bezierCurveTo(444, 154, 454, 226, 438, 274);
                ctx.bezierCurveTo(426, 302, 400, 306, 380, 288);
                ctx.bezierCurveTo(362, 270, 350, 236, 330, 216);
                ctx.lineTo(190, 216);
                ctx.bezierCurveTo(170, 236, 158, 270, 140, 288);
                ctx.bezierCurveTo(120, 306, 94, 302, 82, 274);
                ctx.bezierCurveTo(66, 226, 76, 154, 96, 104);
                ctx.bezierCurveTo(114, 68, 156, 54, 206, 54);
                ctx.closePath();
                ctx.strokeStyle = cLine;
                ctx.lineWidth = 2.6;
                ctx.lineJoin = "round";
                ctx.stroke();

                drawHomeBtn(260, 92, 12, down("home"));
                drawHollowPill(222, 126, 22, 12, "−", down("view"), 11, false, 0);
                drawHollowPill(298, 126, 22, 12, "+", down("menu"), 11, false, 0);

                drawStick(150, 122, ax.lx, ax.ly, down("l3"));
                drawCrossDpad(198, 178, "cross");
                drawStick(318, 178, ax.rx, ax.ry, down("r3"));
                drawFaceDiamond(370, 122, { north: "Y", south: "A", west: "X", east: "B" }, 14, 28);

                if (down("gl") || down("gr")) {
                    drawHollowPill(116, 258, 34, 19, "L4", down("gl"), 10, true,  0.30);
                    drawHollowPill(404, 258, 34, 19, "R4", down("gr"), 10, true, -0.30);
                }
            }

            ctx.restore();
        }
    }
}
