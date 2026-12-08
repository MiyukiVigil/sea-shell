// sea-shell — subtle two-layer ocean swell silhouette for Material You cards.
// Echoes SeaLogo.qml's coastal wave rhythm using QtQuick.Shapes (CurveRenderer, zero Canvas).
// Builds paths lazily only while visible and uses compact vertex counts to stay light on RAM/GPU.
import QtQuick
import QtQuick.Shapes

Item {
    id: wave
    property color color1: Qt.rgba(0.39, 0.78, 0.87, 0.14)
    property color color2: Qt.rgba(0.39, 0.78, 0.87, 0.08)
    property real level: 0.36       // swell height as a fraction of this item's height
    property real amp: 6            // wave amplitude in px
    property real phase: 0.4        // wave offset in radians
    property real cycles: 1.35      // waves across the width
    property real bottomRadius: 0   // matches parent card's corner radius

    function buildWave(baseY, a, ph, cyc) {
        var w = wave.width, h = wave.height;
        if (!wave.visible || w <= 1 || h <= 1) return [];
        var r = Math.max(0, Math.min(wave.bottomRadius, w * 0.5, h * 0.5));
        var steps = 18;
        var pts = [];
        for (var i = 0; i <= steps; i++) {
            var t = i / steps;
            var x = t * w;
            var y = baseY + Math.sin(t * Math.PI * 2 * cyc + ph) * a
                          + Math.cos(t * Math.PI * 4 * cyc - ph * 0.7) * (a * 0.22);
            pts.push(Qt.point(x, Math.min(h - r, y)));
        }
        if (r > 0.5) {
            var arcSteps = 5;
            for (var j = 0; j <= arcSteps; j++) {
                var ang = (j / arcSteps) * (Math.PI * 0.5);
                pts.push(Qt.point(w - r + Math.cos(ang) * r, h - r + Math.sin(ang) * r));
            }
            for (var k = 0; k <= arcSteps; k++) {
                var ang2 = Math.PI * 0.5 + (k / arcSteps) * (Math.PI * 0.5);
                pts.push(Qt.point(r + Math.cos(ang2) * r, h - r + Math.sin(ang2) * r));
            }
        } else {
            pts.push(Qt.point(w, h));
            pts.push(Qt.point(0, h));
        }
        pts.push(pts[0]);
        return pts;
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        visible: wave.visible && wave.width > 1 && wave.height > 1
        ShapePath {
            fillColor: wave.color2
            strokeWidth: -1
            PathPolyline {
                path: wave.visible ? wave.buildWave(wave.height * (1 - wave.level * 1.18), wave.amp * 1.05, wave.phase + 2.1, wave.cycles * 0.92) : []
            }
        }
        ShapePath {
            fillColor: wave.color1
            strokeWidth: -1
            PathPolyline {
                path: wave.visible ? wave.buildWave(wave.height * (1 - wave.level * 0.82), wave.amp * 0.85, wave.phase, wave.cycles) : []
            }
        }
    }
}
