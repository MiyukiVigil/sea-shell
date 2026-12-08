// A smooth coastal-wave filled trace of recent values, newest at the right, scaled to its own peak.
// Used by the network widget (MaterialWidget). Its own file: Quickshell's live reload does not pick
// up a NEW inline component (see DesktopOption.qml).
import QtQuick

Canvas {
    id: tr
    property var points: []
    property int span: 30
    property color tone: "#65538c"
    property color guide: Qt.rgba(0.5, 0.5, 0.5, 0.14)
    property real lineWidth: 2.2
    onPointsChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onToneChanged: requestPaint()
    onPaint: {
        var ctx = getContext("2d");
        ctx.reset();
        var w = width, h = height;
        if (w <= 2 || h <= 2) return;

        // Subtle mid-horizon reference rule
        ctx.save();
        ctx.strokeStyle = guide;
        ctx.lineWidth = 1;
        ctx.beginPath();
        ctx.moveTo(0, h * 0.5);
        ctx.lineTo(w, h * 0.5);
        ctx.stroke();
        ctx.restore();

        var n = points.length;
        if (n < 2) return;
        var mx = 1;
        for (var i = 0; i < n; i++) mx = Math.max(mx, points[i]);
        var padTop = lineWidth * 2.5 + 2;
        var padBot = 2;
        var step = (w - 6) / Math.max(1, span - 1);
        var x0 = (w - 4) - (n - 1) * step;
        function xAt(idx) { return x0 + idx * step }
        function yAt(v) { return h - padBot - (v / mx) * Math.max(1, h - padTop - padBot) }

        // Smooth quadratic spline fill
        ctx.beginPath();
        ctx.moveTo(xAt(0), h);
        ctx.lineTo(xAt(0), yAt(points[0]));
        for (var j = 1; j < n; j++) {
            var px = xAt(j - 1), py = yAt(points[j - 1]);
            var cx = xAt(j), cy = yAt(points[j]);
            var midX = (px + cx) * 0.5, midY = (py + cy) * 0.5;
            ctx.quadraticCurveTo(px, py, midX, midY);
        }
        ctx.lineTo(xAt(n - 1), yAt(points[n - 1]));
        ctx.lineTo(xAt(n - 1), h);
        ctx.closePath();

        var grad = ctx.createLinearGradient(0, padTop, 0, h);
        grad.addColorStop(0, Qt.rgba(tone.r, tone.g, tone.b, 0.30));
        grad.addColorStop(1, Qt.rgba(tone.r, tone.g, tone.b, 0.02));
        ctx.fillStyle = grad;
        ctx.fill();

        // Smooth quadratic spline stroke
        ctx.beginPath();
        ctx.moveTo(xAt(0), yAt(points[0]));
        for (var k = 1; k < n; k++) {
            var px2 = xAt(k - 1), py2 = yAt(points[k - 1]);
            var cx2 = xAt(k), cy2 = yAt(points[k]);
            var midX2 = (px2 + cx2) * 0.5, midY2 = (py2 + cy2) * 0.5;
            ctx.quadraticCurveTo(px2, py2, midX2, midY2);
        }
        ctx.lineTo(xAt(n - 1), yAt(points[n - 1]));
        ctx.strokeStyle = tone;
        ctx.lineWidth = lineWidth;
        ctx.lineCap = "round";
        ctx.lineJoin = "round";
        ctx.stroke();

        // Live endpoint bead with soft halo
        var lx = xAt(n - 1), ly = yAt(points[n - 1]);
        ctx.beginPath();
        ctx.arc(lx, ly, lineWidth * 2.4, 0, Math.PI * 2);
        ctx.fillStyle = Qt.rgba(tone.r, tone.g, tone.b, 0.24);
        ctx.fill();
        ctx.beginPath();
        ctx.arc(lx, ly, lineWidth * 1.25, 0, Math.PI * 2);
        ctx.fillStyle = tone;
        ctx.fill();
    }
}
