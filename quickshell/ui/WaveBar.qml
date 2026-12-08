// sea-shell — Material 3 Expressive wavy progress & seek bar (Android 13-16 media squiggle
// meets sea-shell's ocean wave).
//
// ZERO-TESSELLATION DESIGN: the sine wave Shape is built ONCE when width changes (never inside
// a high-FPS timer). While playing, its phase advances purely via GPU x-translation synced to
// progress updates — zero JS allocations per frame, zero CurveRenderer re-tessellation, and
// zero idle Wayland desktop repaints.
import QtQuick
import QtQuick.Shapes

Item {
    id: bar
    property real value: 0              // 0..1
    property bool playing: false
    property bool active: true
    property bool interactive: true
    property bool reducedMotion: false
    property bool showThumb: true
    property color accent: "#63c7dd"
    property color track: Qt.rgba(0.5, 0.5, 0.5, 0.24)
    property real thickness: 3.2
    property real wavelength: 22
    property real amplitude: 2.8

    signal seeked(real fraction)

    readonly property real frac: Math.max(0, Math.min(1, isFinite(value) ? value : 0))
    readonly property bool wavy: playing && !reducedMotion && amplitude > 0.2
    readonly property real padX: showThumb ? Math.max(3, thickness) : thickness * 0.5
    readonly property real usableW: Math.max(0, width - padX * 2)
    readonly property real splitX: padX + usableW * frac
    readonly property real cy: height / 2
    readonly property real gap: showThumb ? Math.max(5, thickness * 1.8) : 0
    readonly property real playedEnd: Math.max(padX, splitX - (showThumb ? gap * 0.65 : 0))
    readonly property real unplayedStart: Math.min(width - padX, splitX + (showThumb ? gap * 0.65 : 0))

    // Unplayed calm track (plain GPU rectangle — zero Shape overhead)
    Rectangle {
        visible: bar.width - bar.padX > bar.unplayedStart + 1
        x: bar.unplayedStart
        y: bar.cy - bar.thickness / 2
        width: Math.max(0, bar.width - bar.padX - bar.unplayedStart)
        height: bar.thickness
        radius: height / 2
        color: bar.track
    }

    // Flat played track when paused or reduced-motion (plain GPU rectangle)
    Rectangle {
        visible: !bar.wavy && bar.playedEnd > bar.padX + 1
        x: bar.padX
        y: bar.cy - bar.thickness / 2
        width: Math.max(0, bar.playedEnd - bar.padX)
        height: bar.thickness
        radius: height / 2
        color: bar.accent
    }

    // Static pre-built sine wave clipped to played width; shifts x gently with progress (zero re-tessellation)
    Item {
        id: waveClip
        visible: bar.wavy && bar.playedEnd > bar.padX + 1 && bar.width > 4 && bar.height > 2
        x: bar.padX
        y: 0
        width: Math.max(0, bar.playedEnd - bar.padX)
        height: bar.height
        clip: true

        readonly property real wl: Math.max(10, bar.wavelength)
        readonly property real totalW: Math.max(wl * 2, bar.width + wl * 2)
        readonly property var staticPts: {
            if (!visible) return [];
            var w = totalW, a = bar.amplitude, cy0 = bar.cy;
            var stepPx = Math.max(3, wl / 7);
            var n = Math.max(8, Math.min(80, Math.ceil(w / stepPx)));
            var pts = [];
            for (var i = 0; i <= n; i++) {
                var px = (i / n) * w;
                pts.push(Qt.point(px, cy0 + Math.sin((px / wl) * Math.PI * 2) * a));
            }
            return pts;
        }

        Shape {
            width: waveClip.totalW
            height: waveClip.height
            // Advance gently by a fraction of wavelength as playback progresses (1Hz, zero timer!)
            x: -((bar.frac * 36) % 1) * waveClip.wl
            Behavior on x { enabled: !bar.reducedMotion; NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: bar.accent
                strokeWidth: bar.thickness
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathPolyline { path: waveClip.staticPts }
            }
        }
    }

    // Material 3 vertical capsule thumb
    Rectangle {
        visible: bar.showThumb && bar.width > 8
        width: Math.max(3.5, bar.thickness * 1.15)
        height: Math.min(bar.height - 1, Math.max(10, bar.thickness * 3.8))
        radius: width / 2
        x: bar.splitX - width / 2
        y: bar.cy - height / 2
        color: bar.accent
    }

    MouseArea {
        anchors.fill: parent
        enabled: bar.interactive
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        function emitAt(px) {
            if (bar.usableW <= 0) return;
            bar.seeked(Math.max(0, Math.min(1, (px - bar.padX) / bar.usableW)));
        }
        onPressed: e => emitAt(e.x)
        onPositionChanged: e => { if (pressed) emitAt(e.x) }
    }
}
