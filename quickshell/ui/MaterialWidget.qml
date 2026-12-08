// sea-shell — Material You widgets with sea-shell's coastal instrument voice.
//
// Fifteen desktop & gallery widgets: clock, weather, system, media, calendar, batteries,
// network, notifications, quote, photo, AI usage, GitHub, pomodoro, clipboard, and tide pool.
//
// MATERIAL YOU STRUCTURE, SEA-SHELL VOICE:
// - Three size classes ("s", "m", "l"), each its own layout measured in `u` so enlarging
//   scales cleanly rather than reflowing.
// - Full dynamic tonal surface hierarchy derived from the active accent hue (surface,
//   surfLow, surfHigh, primaryContainer, plus a harmonic coastal seaTone companion),
//   adapting smoothly across light/dark themes and card/glass/clear/bare surfaces.
// - Expressive M3 geometry (generous concentric radii, scalloped & cookie clock faces,
//   squircle play/pause morphing, pill forecast pods, squiggly wave seekbar) paired with
//   sea-shell's coastal swell silhouettes and tabular instrument typography.
import Quickshell
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import Qt.labs.folderlistmodel

Rectangle {
    id: card
    property string kind: "clock"
    // "s" | "m" | "l". Left empty, read from the shape it was given.
    property string size: ""
    property string mediaPart: "all"
    // clock faces: "dial" (12-lobe scalloped), "cookie" (8-lobe deep clover with numerals),
    // "digital", or "stacked" (expressive hours over minutes)
    property string face: "dial"
    // photo: folder path or ready list [{ u, cap }]
    property string photoDir: ""
    property var photoList: []
    readonly property bool analog: face === "dial" || face === "cookie"
    property var readings: ({})
    property var player: null
    property var viz: []
    property bool active: true
    property color surface: "#f3f1f8"
    property color container: "#e5dff5"
    property color accent: "#65538c"
    property color ink: "#211c2a"
    property color secondary: "#5e5769"
    property color accentInk: "white"
    property color warn: "#8f6300"
    property color crit: "#ad2020"
    property color ok: "#1b7a4b"
    property string uiFont: "Adwaita Sans"
    property bool reducedMotion: false
    // No card chrome: stands directly on the wallpaper (e.g. small analog clock).
    property bool bare: false
    // Card fill opacity 0..1 (1 solid, ~0.55 glass, 0 clear).
    property real fill: 1

    // ---- Material You + Sea-Shell derived tonal palette ----
    readonly property bool isLight: surface.hslLightness > 0.5
    readonly property real _h: accent.hslHue >= 0 ? accent.hslHue : 0.54
    readonly property real _s: accent.hslSaturation
    readonly property bool _mono: _s < 0.06
    readonly property real _sm: _mono ? 0 : 1

    // Surface container hierarchy (Material 3 tonal elevation)
    readonly property color surfHigh: isLight
        ? Qt.hsla(_h, 0.14 * _sm, 0.992, 1)
        : Qt.hsla(_h, 0.14 * _sm, 0.156, 1)
    readonly property color surfLow: isLight
        ? Qt.hsla(_h, 0.16 * _sm, 0.916, 1)
        : Qt.hsla(_h, 0.17 * _sm, 0.078, 1)
    readonly property color primaryContainer: isLight
        ? Qt.hsla(_h, 0.42 * _sm, 0.895, 1)
        : Qt.hsla(_h, 0.36 * _sm, 0.195, 1)
    readonly property color containerInk: isLight
        ? Qt.hsla(_h, 0.48 * _sm, 0.16, 1)
        : Qt.hsla(_h, 0.35 * _sm, 0.93, 1)

    // Sea-shell coastal companion tone (tertiary harmony shifted along the hue wheel)
    readonly property real _seaH: (_h > 0.44 && _h < 0.62) ? ((_h + 0.09) % 1) : ((_h + 0.075) % 1)
    readonly property color seaTone: isLight
        ? Qt.hsla(_seaH, 0.48 * _sm, 0.38, 1)
        : Qt.hsla(_seaH, 0.52 * _sm, 0.66, 1)
    readonly property color seaWash: isLight
        ? Qt.hsla(_seaH, 0.40 * _sm, 0.875, 1)
        : Qt.hsla(_seaH, 0.34 * _sm, 0.215, 1)

    // Fill-aware nested pods, wells, and pill chips (fade gracefully in glass/clear modes)
    readonly property bool isSolid: !controlsOnly && !bare && kind !== "photo" && fill >= 0.95
    readonly property bool showSwell: !bare && fill > 0.05
    readonly property color tile: Qt.rgba(surfHigh.r, surfHigh.g, surfHigh.b, 0.18 + 0.82 * fill)
    readonly property color podFill: Qt.rgba(surfHigh.r, surfHigh.g, surfHigh.b, 0.18 + 0.80 * fill)
    readonly property color wellFill: Qt.rgba(surfLow.r, surfLow.g, surfLow.b, 0.14 + 0.80 * fill)
    readonly property color accentPodFill: Qt.rgba(primaryContainer.r, primaryContainer.g, primaryContainer.b, 0.18 + 0.82 * fill)
    readonly property color pillBg: Qt.rgba(accent.r, accent.g, accent.b, isLight ? (0.11 + 0.04 * fill) : (0.18 + 0.05 * fill))
    readonly property color hairline: Qt.rgba(ink.r, ink.g, ink.b, isLight ? 0.08 : 0.10)
    readonly property color trackColor: Qt.rgba(ink.r, ink.g, ink.b, isLight ? 0.11 : 0.15)
    readonly property color swell1: Qt.rgba(accent.r, accent.g, accent.b, (isLight ? 0.11 : 0.14) * fill)
    readonly property color swell2: Qt.rgba(seaTone.r, seaTone.g, seaTone.b, (isLight ? 0.08 : 0.10) * fill)

    readonly property string cls: {
        if (card.size === "s" || card.size === "m" || card.size === "l") return card.size;
        var aspect = card.width / Math.max(1, card.height);
        if (aspect >= 1.5) return "m";
        return card.width >= 300 ? "l" : "s";
    }
    readonly property real designW: cls === "s" ? 170 : 360
    readonly property real designH: cls === "l" ? 376 : 170
    readonly property real u: Math.max(0.55, Math.min(card.width / designW, card.height / designH))
    readonly property real pad: 15 * u

    property date now: new Date()
    property real playPosition: player ? player.position : 0
    readonly property bool playing: !!player && !!player.isPlaying
    readonly property bool controlsOnly: kind === "media" && mediaPart === "controls"

    // Material You generous concentric outer radius
    radius: controlsOnly ? 0 : Math.min(34, 26 * u)
    readonly property color base: (kind === "weather" || kind === "ai" || kind === "quote"
                                   || (kind === "clock" && cls === "s")) ? primaryContainer : surface
    color: controlsOnly || bare || kind === "photo" || fill <= 0.005 ? "transparent" : Qt.rgba(base.r, base.g, base.b, fill)
    border.width: isSolid ? 1 : 0
    border.color: isSolid ? Qt.rgba(ink.r, ink.g, ink.b, isLight ? 0.08 : 0.12) : "transparent"
    clip: card.fill > 0.05 || card.kind === "photo" || card.kind === "tide"

    // Subtle top sea-glass sheen rim on solid cards only (never on glass or clear)
    Rectangle {
        visible: card.isSolid
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, card.radius - 1)
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, card.isLight ? 0.45 : 0.07)
        z: 10
    }

    Timer {
        interval: 1000; repeat: true
        running: card.active && card.visible && (card.kind === "clock" || card.kind === "calendar" || (card.kind === "media" && card.playing))
        triggeredOnStart: true
        onTriggered: { card.now = new Date(); if (card.player) card.playPosition = card.player.position }
    }
    onPlayerChanged: playPosition = player ? player.position : 0

    function timeText(seconds) { var s = Math.max(0, Math.floor(seconds || 0)); return Math.floor(s / 60) + ":" + (s % 60 < 10 ? "0" : "") + (s % 60) }
    function transport(action) {
        if (!player) return;
        if (action === "play" && player.canTogglePlaying !== false) player.togglePlaying();
        if (action === "next" && player.canGoNext) player.next();
        if (action === "previous" && player.canGoPrevious) player.previous();
    }
    function seek(fraction) {
        if (!player || !player.canSeek || !(player.length > 0)) return;
        playPosition = Math.max(0, Math.min(1, fraction)) * player.length;
        player.position = playPosition;
    }
    function wxSymbol(c) {
        c = ("" + (c || "")).toLowerCase();
        if (c.indexOf("thunder") >= 0) return "thunderstorm";
        if (c.indexOf("snow") >= 0 || c.indexOf("sleet") >= 0 || c.indexOf("ice") >= 0) return "weather_snowy";
        if (c.indexOf("rain") >= 0 || c.indexOf("drizzle") >= 0 || c.indexOf("shower") >= 0) return "rainy";
        if (c.indexOf("fog") >= 0 || c.indexOf("mist") >= 0 || c.indexOf("haze") >= 0) return "foggy";
        if (c.indexOf("overcast") >= 0) return "cloud";
        if (c.indexOf("cloud") >= 0 || c.indexOf("partly") >= 0) return "partly_cloudy_day";
        if (c.indexOf("clear") >= 0 || c.indexOf("sunny") >= 0) return (card.now.getHours() >= 19 || card.now.getHours() < 6) ? "clear_night" : "sunny";
        return "cloud";
    }
    function pct(v) { var n = Number(v); return isNaN(n) ? 0 : Math.max(0, Math.min(100, n)) }

    component Label: Text {
        color: card.ink; font.family: card.uiFont; elide: Text.ElideRight
        renderType: Text.QtRendering
    }
    // Rounded outlines. FILL 1 of the variable font draws with holes under this Qt, so FILL stays 0.
    component Symbol: Text {
        color: card.accent
        font.family: "Material Symbols Rounded"
        font.variableAxes: ({ "FILL": 0, "wght": 500 })
        font.pixelSize: 24
    }
    // Material You tonal pill header: a compact capsule with icon and title.
    component Header: Rectangle {
        id: hdr
        property string icon: ""
        property string text: ""
        property color tint: card.accent
        property color pillColor: card.pillBg
        readonly property real padX: 7 * card.u
        readonly property real gap: 4.5 * card.u
        readonly property real iconW: hdr.icon.length > 0 ? (13 * card.u + gap) : 0
        implicitWidth: hdrLbl.implicitWidth + iconW + padX * 2 + 4 * card.u
        width: Math.min(implicitWidth, parent ? Math.max(40, parent.width) : implicitWidth)
        implicitHeight: 22 * card.u
        radius: height / 2
        color: pillColor
        Symbol {
            visible: hdr.icon.length > 0
            anchors.left: parent.left; anchors.leftMargin: hdr.padX
            anchors.verticalCenter: parent.verticalCenter
            text: hdr.icon; color: hdr.tint; font.pixelSize: 13 * card.u
        }
        Label {
            id: hdrLbl
            anchors.left: parent.left; anchors.leftMargin: hdr.padX + hdr.iconW
            anchors.right: parent.right; anchors.rightMargin: hdr.padX
            anchors.verticalCenter: parent.verticalCenter
            text: hdr.text; color: hdr.tint
            font.pixelSize: 10.5 * card.u; font.weight: Font.DemiBold
            font.letterSpacing: 0.3 * card.u
        }
    }

    // =====================================================================================
    // CLOCK — Android Material You Clock (scalloped dial, expressive cookie, digital, stacked)
    // =====================================================================================
    component Dial: Item {
        id: dial
        property bool numerals: false
        property bool seconds: true
        readonly property real r: width * .48
        readonly property real cx: width / 2
        readonly property real cy: height / 2
        readonly property bool cookie: card.face === "cookie"
        readonly property int sec: card.now.getSeconds()
        readonly property real minute: card.now.getMinutes() + sec / 60
        readonly property real hour: (card.now.getHours() % 12) + minute / 60
        readonly property bool showSeconds: seconds && !card.reducedMotion
        readonly property color bodyFill: cookie ? card.primaryContainer : card.accent
        readonly property color ringFill: cookie
            ? Qt.rgba(card.accent.r, card.accent.g, card.accent.b, card.isLight ? 0.13 : 0.20)
            : Qt.rgba(card.accentInk.r, card.accentInk.g, card.accentInk.b, 0.10)
        readonly property color hourCol: cookie ? card.containerInk : card.accentInk
        readonly property color minCol: cookie ? card.accent : card.accentInk
        readonly property color secCol: cookie ? card.seaTone : card.seaWash
        readonly property color tickInk: cookie
            ? Qt.rgba(card.containerInk.r, card.containerInk.g, card.containerInk.b, 0.42)
            : Qt.rgba(card.accentInk.r, card.accentInk.g, card.accentInk.b, 0.55)
        // Static scalloped face (91 pts, built ONCE — never re-tessellated on clock ticks)
        readonly property var outline: {
            if (!dial.visible || dial.width <= 2) return [];
            var out = [], lobes = cookie ? 8 : 12, depth = cookie ? .085 : .055;
            for (var i = 0; i <= 360; i += 4) {
                var a = i * Math.PI / 180, rr = r * (1 - depth + depth * Math.cos(a * lobes));
                out.push(Qt.point(cx + Math.cos(a) * rr, cy + Math.sin(a) * rr));
            }
            return out;
        }
        function at(deg, len) {
            var a = deg * Math.PI / 180;
            return Qt.point(cx + Math.sin(a) * r * len, cy - Math.cos(a) * r * len);
        }
        function ticks(major) {
            if (!dial.visible || dial.width <= 2) return [];
            var out = [];
            for (var k = 0; k < 12; k++) {
                if (cookie && k % 3 === 0) continue;
                if ((k % 3 === 0) === major) out.push([at(k * 30, .71), at(k * 30, major ? .82 : .77)]);
            }
            return out;
        }
        // Static face Shape: tessellated ONCE, zero per-second CurveRenderer work
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            visible: dial.visible && dial.width > 2
            ShapePath {
                fillColor: dial.bodyFill
                strokeColor: dial.cookie ? Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.24) : "transparent"
                strokeWidth: dial.cookie ? Math.max(1, dial.r * 0.02) : -1
                PathPolyline { path: dial.outline }
            }
            ShapePath {
                fillColor: dial.ringFill; strokeWidth: -1
                PathAngleArc {
                    centerX: dial.cx; centerY: dial.cy
                    radiusX: dial.r * (dial.cookie ? 0.49 : 0.62); radiusY: radiusX
                    startAngle: 0; sweepAngle: 360
                }
            }
            ShapePath {
                strokeColor: dial.tickInk; strokeWidth: Math.max(1.5, dial.r * .05); fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathMultiline { paths: dial.ticks(true) }
            }
            ShapePath {
                strokeColor: dial.tickInk; strokeWidth: Math.max(1, dial.r * .024); fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathMultiline { paths: dial.ticks(false) }
            }
        }
        // GPU-rotated hands (pure 2-triangle transforms — zero curve re-tessellation on ticks!)
        // Hour hand
        Item {
            x: dial.cx; y: dial.cy; rotation: dial.hour * 30
            Rectangle {
                readonly property real w: Math.max(3.5, dial.r * 0.115)
                readonly property real h: dial.r * 0.43 + w * 0.5
                x: -w / 2; y: -h + w / 2; width: w; height: h; radius: w / 2
                color: dial.hourCol; antialiasing: true
            }
        }
        // Minute hand
        Item {
            x: dial.cx; y: dial.cy; rotation: dial.minute * 6
            Rectangle {
                readonly property real w: Math.max(2.5, dial.r * 0.065)
                readonly property real h: dial.r * 0.66 + w * 0.5
                x: -w / 2; y: -h + w / 2; width: w; height: h; radius: w / 2
                color: dial.minCol; antialiasing: true
            }
        }
        // Second needle (dial) or orbiting sea-bead (cookie)
        Item {
            visible: dial.showSeconds
            x: dial.cx; y: dial.cy; rotation: dial.sec * 6
            Rectangle {
                visible: !dial.cookie
                readonly property real w: Math.max(1.2, dial.r * 0.024)
                readonly property real h: dial.r * 0.71
                x: -w / 2; y: -h; width: w; height: h; radius: w / 2
                color: dial.secCol; antialiasing: true
            }
            Rectangle {
                readonly property real d: dial.r * (dial.cookie ? 0.108 : 0.084)
                x: -d / 2; y: -dial.r * (dial.cookie ? 0.82 : 0.71) - d / 2
                width: d; height: d; radius: d / 2
                color: dial.secCol; antialiasing: true
            }
        }
        // Center jewel pin
        Rectangle {
            readonly property real d: dial.r * 0.17
            x: dial.cx - d / 2; y: dial.cy - d / 2; width: d; height: d; radius: d / 2
            color: dial.hourCol; antialiasing: true
            Rectangle {
                anchors.centerIn: parent; width: parent.width * 0.38; height: width; radius: width / 2
                color: dial.bodyFill; antialiasing: true
            }
        }
        // Expressive Pixel-style cardinal numerals on the cookie face
        Repeater {
            model: !dial.visible || !dial.cookie || dial.width < 68 ? 0 : [
                { t: "12", deg: 0 }, { t: "3", deg: 90 }, { t: "6", deg: 180 }, { t: "9", deg: 270 }
            ]
            delegate: Label {
                required property var modelData
                readonly property point pt: dial.at(modelData.deg, 0.65)
                x: pt.x - width / 2
                y: pt.y - height / 2
                text: modelData.t
                color: dial.hourCol
                font.pixelSize: Math.max(8, dial.r * 0.22)
                font.weight: Font.Bold
                font.features: { "tnum": 1 }
            }
        }
    }

    // Material 3 Expressive stacked clock: bold accent hours over ink minutes
    component StackedFace: Column {
        property real px: 60
        spacing: -px * .20
        Label {
            text: Qt.formatDateTime(card.now, "HH"); color: card.accent
            font.pixelSize: parent.px; font.weight: Font.Bold; font.features: { "tnum": 1 }
            font.letterSpacing: -px * 0.03
        }
        Label {
            text: Qt.formatDateTime(card.now, "mm"); color: card.ink
            font.pixelSize: parent.px; font.weight: Font.Bold; font.features: { "tnum": 1 }
            font.letterSpacing: -px * 0.03
        }
    }

    // small clock
    Loader {
        anchors.fill: parent
        active: card.kind === "clock" && card.cls === "s"
        sourceComponent: Component {
            Item {
                visible: card.kind === "clock" && card.cls === "s"
                anchors.fill: parent
                TideWave {
                    visible: !card.analog && card.showSwell
                    bottomRadius: card.radius
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: parent.height * 0.42
                    color1: card.swell1; color2: card.swell2; level: 0.42; amp: 4.5 * card.u; phase: 0.6
                }
                Item {
                    anchors.fill: parent; anchors.margins: card.analog ? card.pad * .55 : card.pad
                    Dial {
                        visible: card.analog; anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height); height: width
                    }
                    // Digital small: weekday pill, bold time, date + subtle minute wave
                    ColumnLayout {
                        visible: card.face === "digital"
                        anchors.fill: parent; spacing: 2 * card.u
                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: sDayL.implicitWidth + 14 * card.u; implicitHeight: 20 * card.u; radius: height / 2
                            color: card.accent
                            Label {
                                id: sDayL; anchors.centerIn: parent
                                text: Qt.formatDateTime(card.now, "ddd · d MMM").toUpperCase()
                                color: card.accentInk; font.pixelSize: 9.5 * card.u; font.weight: Font.Bold; font.letterSpacing: 0.6 * card.u
                            }
                        }
                        Item { Layout.fillHeight: true }
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: Qt.formatDateTime(card.now, "HH:mm")
                            font.pixelSize: 42 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 }
                            font.letterSpacing: -1.2 * card.u
                        }
                        Item { Layout.fillHeight: true }
                        WaveBar {
                            Layout.fillWidth: true; implicitHeight: 10 * card.u
                            value: (card.now.getSeconds() + 1) / 60
                            playing: !card.reducedMotion; active: card.active; interactive: false
                            showThumb: false; reducedMotion: card.reducedMotion
                            accent: card.accent; track: card.trackColor
                            thickness: 2.6 * card.u; wavelength: 16 * card.u; amplitude: 1.8 * card.u
                        }
                    }
                    // Stacked small: expressive stacked numerals + date pill
                    Item {
                        visible: card.face === "stacked"
                        anchors.fill: parent
                        StackedFace {
                            anchors.centerIn: parent; anchors.verticalCenterOffset: -6 * card.u
                            px: 58 * card.u
                        }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                            width: stDate.implicitWidth + 14 * card.u; height: 19 * card.u; radius: height / 2
                            color: card.podFill
                            Label {
                                id: stDate; anchors.centerIn: parent
                                text: Qt.formatDateTime(card.now, "ddd, d MMM")
                                color: card.secondary; font.pixelSize: 10 * card.u; font.weight: Font.DemiBold
                            }
                        }
                    }
                }
            }
        }
    }

    // medium clock
    Loader {
        anchors.fill: parent
        active: card.kind === "clock" && card.cls === "m"
        sourceComponent: Component {
            Item {
                visible: card.kind === "clock" && card.cls === "m"
                anchors.fill: parent
                TideWave {
                    visible: card.showSwell
                    bottomRadius: card.radius
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: parent.height * 0.44
                    color1: card.swell1; color2: card.swell2; level: 0.36; amp: 5 * card.u; phase: 1.1
                }
                Item {
                    anchors.fill: parent; anchors.margins: card.pad
                    // Stacked pill pod on the left when stacked face is active
                    Rectangle {
                        id: mStackPod
                        visible: card.face === "stacked"
                        anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                        width: 112 * card.u; radius: 20 * card.u
                        color: card.accentPodFill
                        StackedFace { anchors.centerIn: parent; px: 54 * card.u }
                    }
                    Column {
                        anchors.left: card.face === "stacked" ? mStackPod.right : parent.left
                        anchors.leftMargin: card.face === "stacked" ? 14 * card.u : 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - (card.analog ? clockFace.width + 14 * card.u : 0) - (card.face === "stacked" ? mStackPod.width + 14 * card.u : 0)
                        spacing: 4 * card.u
                        Rectangle {
                            width: mDayL.implicitWidth + 16 * card.u; height: 22 * card.u; radius: height / 2
                            color: card.pillBg
                            Label {
                                id: mDayL; anchors.centerIn: parent
                                text: Qt.formatDateTime(card.now, "dddd")
                                color: card.accent; font.pixelSize: 11 * card.u; font.weight: Font.DemiBold
                            }
                        }
                        Label {
                            visible: card.face !== "stacked"; width: parent.width
                            text: Qt.formatDateTime(card.now, "HH:mm")
                            font.pixelSize: (card.face === "digital" ? 58 : 48) * card.u
                            font.weight: Font.Bold; font.letterSpacing: -1.4 * card.u
                            font.features: { "tnum": 1 }
                        }
                        Label {
                            width: parent.width
                            text: Qt.formatDateTime(card.now, "d MMMM yyyy")
                            color: card.secondary; font.pixelSize: 12.5 * card.u; font.weight: Font.Medium
                        }
                        WaveBar {
                            visible: card.face === "digital" || card.face === "stacked"
                            width: Math.min(parent.width, 160 * card.u); height: 10 * card.u
                            value: (card.now.getSeconds() + 1) / 60
                            playing: !card.reducedMotion; active: card.active; interactive: false
                            showThumb: false; reducedMotion: card.reducedMotion
                            accent: card.accent; track: card.trackColor
                            thickness: 2.5 * card.u; wavelength: 18 * card.u; amplitude: 1.8 * card.u
                        }
                    }
                    Dial {
                        id: clockFace; visible: card.analog
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(parent.height, parent.width * .43); height: width
                    }
                }
            }
        }
    }

    // large clock: sculpted top time pod + crisp Material You month calendar
    Loader {
        anchors.fill: parent
        active: card.kind === "clock" && card.cls === "l"
        sourceComponent: Component {
            ColumnLayout {
                visible: card.kind === "clock" && card.cls === "l"
                anchors.fill: parent; anchors.margins: card.pad
                spacing: 10 * card.u
                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 118 * card.u
                    radius: 20 * card.u; color: card.accentPodFill; clip: true
                    TideWave {
                        visible: card.showSwell
                        bottomRadius: 20 * card.u
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        height: parent.height * 0.48; color1: card.swell1; color2: card.swell2
                        level: 0.45; amp: 4 * card.u; phase: 0.3
                    }
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 12 * card.u; spacing: 10 * card.u
                        Column {
                            Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 2 * card.u
                            Rectangle {
                                width: lDayL.implicitWidth + 14 * card.u; height: 20 * card.u; radius: height / 2
                                color: card.podFill
                                Label {
                                    id: lDayL; anchors.centerIn: parent
                                    text: Qt.formatDateTime(card.now, "dddd").toUpperCase()
                                    color: card.accent; font.pixelSize: 9.5 * card.u; font.weight: Font.Bold; font.letterSpacing: 0.8 * card.u
                                }
                            }
                            Label {
                                visible: card.face !== "stacked"
                                text: Qt.formatDateTime(card.now, "HH:mm")
                                font.pixelSize: 42 * card.u; font.weight: Font.Bold; font.letterSpacing: -1.2 * card.u
                                font.features: { "tnum": 1 }; color: card.containerInk
                            }
                            Label {
                                text: Qt.formatDateTime(card.now, "d MMMM yyyy")
                                color: card.secondary; font.pixelSize: 12 * card.u; font.weight: Font.Medium
                            }
                        }
                        Dial { visible: card.analog; Layout.preferredWidth: 92 * card.u; Layout.preferredHeight: 92 * card.u }
                        StackedFace { visible: card.face === "stacked"; px: 46 * card.u }
                    }
                }
                // Month grid nestled in a tonal container, Monday first
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    radius: 18 * card.u; color: card.podFill
                    GridLayout {
                        id: month
                        anchors.fill: parent; anchors.margins: 10 * card.u
                        columns: 7; rowSpacing: 2 * card.u; columnSpacing: 0
                        readonly property var cells: {
                            var d = card.now, first = new Date(d.getFullYear(), d.getMonth(), 1);
                            var lead = (first.getDay() + 6) % 7, days = new Date(d.getFullYear(), d.getMonth() + 1, 0).getDate();
                            var out = ["M", "T", "W", "T", "F", "S", "S"].map(function (l) { return { l: l, head: true } });
                            for (var i = 0; i < lead; i++) out.push({ l: "" });
                            for (var n = 1; n <= days; n++) out.push({ l: "" + n, today: n === d.getDate(), weekend: ((lead + n - 1) % 7) >= 5 });
                            return out;
                        }
                        Repeater {
                            model: !parent.visible ? 0 : month.cells
                            delegate: Item {
                                required property var modelData
                                Layout.fillWidth: true; Layout.fillHeight: true
                                Rectangle {
                                    anchors.centerIn: parent; width: 25 * card.u; height: width; radius: 10 * card.u
                                    visible: !!modelData.today; color: card.accent
                                }
                                Label {
                                    anchors.centerIn: parent; text: modelData.l
                                    color: modelData.today ? card.accentInk : modelData.head ? card.accent
                                         : modelData.weekend ? card.secondary : card.ink
                                    font.pixelSize: (modelData.head ? 10 : 12) * card.u
                                    font.weight: modelData.head || modelData.today ? Font.Bold : Font.Normal
                                    font.features: { "tnum": 1 }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // =====================================================================================
    // WEATHER — Pixel Material You Weather × Coastal Horizon
    // =====================================================================================
    readonly property var wx: card.readings || ({})
    readonly property var forecast: (card.wx.wxForecast || []).slice(0, card.cls === "s" ? 0 : 3)
    readonly property var today: (card.wx.wxForecast && card.wx.wxForecast.length) ? card.wx.wxForecast[0] : null
    Loader {
        anchors.fill: parent
        active: card.kind === "weather"
        sourceComponent: Component {
            Item {
                visible: card.kind === "weather"
                anchors.fill: parent
                // Quiet coastal horizon swell along the foot of the weather card
                TideWave {
                    visible: card.showSwell
                    bottomRadius: card.radius
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: parent.height * (card.cls === "l" ? 0.24 : 0.42)
                    color1: card.swell1; color2: card.swell2; level: 0.46; amp: 5 * card.u; phase: 0.9
                }
                // Oversized tonal weather glyph watermark on small card
                Symbol {
                    visible: card.cls === "s"
                    text: card.wxSymbol(card.wx.wxCond)
                    color: Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.16)
                    font.pixelSize: 108 * card.u
                    anchors.right: parent.right; anchors.rightMargin: -16 * card.u
                    anchors.top: parent.top; anchors.topMargin: -10 * card.u
                }
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: card.pad; spacing: 0
                    RowLayout {
                        Layout.fillWidth: true; Layout.fillHeight: card.cls !== "l"; spacing: 10 * card.u
                        Layout.preferredHeight: card.cls === "l" ? 190 * card.u : -1
                        // Current weather hero column
                        ColumnLayout {
                            Layout.fillHeight: true
                            Layout.preferredWidth: card.cls === "s" ? -1 : 126 * card.u
                            Layout.maximumWidth: card.cls === "s" ? -1 : 126 * card.u
                            Layout.fillWidth: card.cls === "s"
                            spacing: 2 * card.u
                            Header {
                                icon: "location_on"; text: card.wx.wxLoc || "Weather"
                                pillColor: card.podFill
                            }
                            Item { Layout.fillHeight: true }
                            Label {
                                text: card.wx.wxTemp || "—"
                                font.pixelSize: (card.cls === "s" ? 44 : 40) * card.u
                                font.weight: Font.Bold; font.letterSpacing: -1.4 * card.u
                                color: card.ink; font.features: { "tnum": 1 }
                            }
                            RowLayout {
                                spacing: 4 * card.u
                                Symbol { text: card.wxSymbol(card.wx.wxCond); font.pixelSize: 15 * card.u; color: card.accent }
                                Label { Layout.fillWidth: true; text: card.wx.wxCond || "Unavailable"; font.pixelSize: 11.5 * card.u; font.weight: Font.Medium; color: card.ink }
                            }
                            // H / L pill badge
                            Rectangle {
                                visible: !!card.today
                                Layout.topMargin: 2 * card.u
                                implicitWidth: hlRow.implicitWidth + 12 * card.u; implicitHeight: 19 * card.u; radius: height / 2
                                color: card.podFill
                                Row {
                                    id: hlRow; anchors.centerIn: parent; spacing: 6 * card.u
                                    Label { text: card.today ? ("↑ " + card.today.hi) : ""; color: card.accent; font.pixelSize: 10 * card.u; font.weight: Font.DemiBold; font.features: { "tnum": 1 } }
                                    Label { text: card.today ? ("↓ " + card.today.lo) : ""; color: card.secondary; font.pixelSize: 10 * card.u; font.weight: Font.Medium; font.features: { "tnum": 1 } }
                                }
                            }
                        }
                        // 3-day Pixel-style vertical stadium forecast pods
                        RowLayout {
                            visible: card.cls !== "s" && card.forecast.length > 0
                            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 7 * card.u
                            Repeater {
                                model: !parent.visible ? 0 : card.forecast
                                delegate: Rectangle {
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true; Layout.fillHeight: true
                                    Layout.minimumWidth: 0; Layout.preferredWidth: 1
                                    radius: 20 * card.u
                                    color: index === 0 ? card.accent : card.podFill
                                    Column {
                                        anchors.centerIn: parent; spacing: 5 * card.u
                                        Label {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: index === 0 ? "Today" : modelData.day
                                            color: index === 0 ? card.accentInk : card.secondary
                                            font.pixelSize: 10 * card.u; font.weight: Font.DemiBold
                                        }
                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: 34 * card.u; height: width; radius: width / 2
                                            color: index === 0
                                                ? Qt.rgba(card.accentInk.r, card.accentInk.g, card.accentInk.b, 0.16)
                                                : card.pillBg
                                            Symbol {
                                                anchors.centerIn: parent
                                                text: card.wxSymbol(modelData.cond)
                                                color: index === 0 ? card.accentInk : card.accent
                                                font.pixelSize: 20 * card.u
                                            }
                                        }
                                        Label {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: modelData.hi
                                            color: index === 0 ? card.accentInk : card.ink
                                            font.pixelSize: 13.5 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 }
                                        }
                                        // Mini tonal range pill bar
                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: 22 * card.u; height: 3 * card.u; radius: height / 2
                                            color: index === 0
                                                ? Qt.rgba(card.accentInk.r, card.accentInk.g, card.accentInk.b, 0.35)
                                                : Qt.rgba(card.seaTone.r, card.seaTone.g, card.seaTone.b, 0.45)
                                        }
                                        Label {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: modelData.lo
                                            color: index === 0 ? Qt.rgba(card.accentInk.r, card.accentInk.g, card.accentInk.b, 0.78) : card.secondary
                                            font.pixelSize: 11 * card.u; font.features: { "tnum": 1 }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    // Large: 3 sculpted Material You atmospheric metric pods with visual micro-bars
                    GridLayout {
                        visible: card.cls === "l"
                        Layout.fillWidth: true; Layout.fillHeight: true; Layout.topMargin: 12 * card.u
                        columns: 3; columnSpacing: 8 * card.u; rowSpacing: 8 * card.u
                        Repeater {
                            model: !parent.visible ? 0 : [
                                { i: "thermostat", l: "Feels like", v: card.wx.wxFeels,
                                  f: Math.max(0.12, Math.min(1, (parseFloat(card.wx.wxFeels) || 22) / 42)), c: card.accent },
                                { i: "humidity_percentage", l: "Humidity", v: card.wx.wxHumid,
                                  f: Math.max(0.08, Math.min(1, (parseFloat(card.wx.wxHumid) || 50) / 100)), c: card.seaTone },
                                { i: "air", l: "Wind", v: card.wx.wxWind,
                                  f: Math.max(0.10, Math.min(1, (parseFloat(card.wx.wxWind) || 8) / 45)), c: card.accent }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; Layout.fillHeight: true
                                Layout.minimumWidth: 0; Layout.preferredWidth: 1
                                radius: 18 * card.u; color: card.podFill
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 11 * card.u; spacing: 4 * card.u
                                    Rectangle {
                                        implicitWidth: 30 * card.u; implicitHeight: 30 * card.u; radius: 11 * card.u
                                        color: card.pillBg
                                        Symbol { anchors.centerIn: parent; text: modelData.i; font.pixelSize: 17 * card.u; color: modelData.c }
                                    }
                                    Item { Layout.fillHeight: true }
                                    Label { Layout.fillWidth: true; text: modelData.v || "—"; font.pixelSize: 18 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 } }
                                    Label { Layout.fillWidth: true; text: modelData.l; color: card.secondary; font.pixelSize: 10.5 * card.u; font.weight: Font.Medium }
                                    Rectangle {
                                        Layout.fillWidth: true; Layout.topMargin: 4 * card.u
                                        implicitHeight: 5 * card.u; radius: implicitHeight / 2; color: card.trackColor
                                        Rectangle {
                                            width: parent.width * modelData.f; height: parent.height; radius: parent.radius
                                            color: modelData.c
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

    // =====================================================================================
    // SYSTEM — Material You Expressive Telemetry Pods
    // =====================================================================================
    readonly property var gauges: {
        var r = card.readings || {}, out = [{ l: "CPU", v: card.pct(r.cpu), i: "memory" }, { l: "RAM", v: card.pct(r.memPct), i: "memory_alt" }];
        if (r.gpuName || r.gpu !== undefined) out.push({ l: "GPU", v: card.pct(r.gpu), i: "developer_board" });
        return out;
    }
    component Gauge: Item {
        id: g
        property real amount: 0
        property real thickness: 9
        property color well: Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.06)
        property real shown: amount
        Behavior on shown { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
        property color tone: amount >= 85 ? card.crit : amount >= 65 ? card.warn : card.accent
        readonly property real r: Math.max(0, width / 2 - thickness / 2 - 1)
        readonly property real endAngleRad: (135 + 270 * Math.max(0, Math.min(100, shown)) / 100) * Math.PI / 180
        Rectangle {
            visible: g.r > g.thickness && g.well.a > 0.001
            anchors.centerIn: parent
            width: Math.max(0, (g.r - g.thickness * 0.72) * 2); height: width; radius: width / 2
            color: g.well
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            visible: g.visible && g.r > 0
            ShapePath {
                strokeColor: card.trackColor; strokeWidth: g.thickness; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: g.width / 2; centerY: g.height / 2; radiusX: g.r; radiusY: g.r; startAngle: 135; sweepAngle: 270 }
            }
            ShapePath {
                strokeColor: g.shown > 0.5 ? g.tone : "transparent"; strokeWidth: g.thickness; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: g.width / 2; centerY: g.height / 2; radiusX: g.r; radiusY: g.r; startAngle: 135
                    sweepAngle: 270 * Math.max(0, Math.min(100, g.shown)) / 100
                }
            }
        }
        // Subtle end-cap highlight dot (plain Rectangle — saves a CurveRenderer path per gauge)
        Rectangle {
            visible: g.visible && g.r > 0 && g.shown > 2
            readonly property real d: Math.max(2.4, g.thickness * 0.44)
            width: d; height: d; radius: d / 2
            x: g.width / 2 + Math.cos(g.endAngleRad) * g.r - d / 2
            y: g.height / 2 + Math.sin(g.endAngleRad) * g.r - d / 2
            color: card.accentInk
        }
    }
    Loader {
        anchors.fill: parent
        active: card.kind === "system"
        sourceComponent: Component {
            Item {
                visible: card.kind === "system"
                anchors.fill: parent; anchors.margins: card.pad
                RowLayout {
                    id: sysHead
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                    Header { icon: "monitor_heart"; text: "System" }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        visible: card.cls !== "s" && !!(card.readings && card.readings.cpuTemp)
                        implicitWidth: tempLbl.implicitWidth + 12 * card.u; implicitHeight: 20 * card.u; radius: height / 2
                        color: card.wellFill
                        Label {
                            id: tempLbl; anchors.centerIn: parent
                            text: (card.readings && card.readings.cpuTemp) ? (Math.round(card.readings.cpuTemp) + "°C") : ""
                            color: card.secondary; font.pixelSize: 10 * card.u; font.weight: Font.DemiBold; font.features: { "tnum": 1 }
                        }
                    }
                }
                // small: hero CPU gauge + RAM pill footer with inline meter
                Item {
                    visible: card.cls === "s"
                    anchors.fill: parent; anchors.topMargin: sysHead.height + 4 * card.u
                    Gauge {
                        id: bigGauge; anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top; anchors.topMargin: 0
                        width: Math.min(parent.width * 0.78, parent.height - 26 * card.u); height: width
                        thickness: 10 * card.u; amount: card.gauges[0].v
                        Column {
                            anchors.centerIn: parent; spacing: -1 * card.u
                            Label { anchors.horizontalCenter: parent.horizontalCenter; text: Math.round(bigGauge.shown) + "%"; font.pixelSize: 23 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 } }
                            Label { anchors.horizontalCenter: parent.horizontalCenter; text: "CPU"; color: card.secondary; font.pixelSize: 9.5 * card.u; font.weight: Font.DemiBold }
                        }
                    }
                    Rectangle {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        height: 22 * card.u; radius: height / 2; color: card.wellFill
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 9 * card.u; anchors.rightMargin: 9 * card.u; spacing: 6 * card.u
                            Label { text: "RAM"; color: card.secondary; font.pixelSize: 9.5 * card.u; font.weight: Font.DemiBold }
                            Rectangle {
                                Layout.fillWidth: true; height: 4.5 * card.u; radius: height / 2; color: card.trackColor
                                Rectangle {
                                    width: parent.width * Math.max(0.04, card.gauges[1].v / 100); height: parent.height; radius: parent.radius
                                    color: card.gauges[1].v >= 85 ? card.crit : card.gauges[1].v >= 65 ? card.warn : card.seaTone
                                }
                            }
                            Label { text: Math.round(card.gauges[1].v) + "%"; font.pixelSize: 10 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 } }
                        }
                    }
                }
                // medium and large: tonal gauge pods + 2x2 Material You detail grid on large
                ColumnLayout {
                    visible: card.cls !== "s"
                    anchors.fill: parent; anchors.topMargin: sysHead.height + 10 * card.u
                    spacing: 10 * card.u
                    RowLayout {
                        Layout.fillWidth: true; Layout.preferredHeight: card.cls === "l" ? 132 * card.u : -1; Layout.fillHeight: card.cls !== "l"
                        spacing: 8 * card.u
                        Repeater {
                            model: !parent.visible ? 0 : card.gauges.length
                            delegate: Rectangle {
                                required property int index
                                readonly property var reading: card.gauges[index] || { v: 0, l: "", i: "" }
                                Layout.fillWidth: true; Layout.fillHeight: true
                                radius: 18 * card.u; color: card.wellFill
                                Gauge {
                                    id: gg; anchors.centerIn: parent
                                    width: Math.min(parent.width - 14 * card.u, parent.height - 12 * card.u); height: width
                                    thickness: 8.5 * card.u; amount: reading.v
                                    well: card.podFill
                                    Column {
                                        anchors.centerIn: parent; spacing: -1 * card.u
                                        Label {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: Math.round(gg.shown) + "%"
                                            font.pixelSize: 18 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 }
                                        }
                                        Label {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: reading.l; color: card.secondary
                                            font.pixelSize: 9.5 * card.u; font.weight: Font.DemiBold
                                        }
                                    }
                                }
                            }
                        }
                    }
                    // Large: 2x2 Material You metric bento cards with live meters
                    GridLayout {
                        visible: card.cls === "l" && card.details.length > 0
                        Layout.fillWidth: true; Layout.fillHeight: true
                        columns: 2; columnSpacing: 8 * card.u; rowSpacing: 8 * card.u
                        Repeater {
                            model: !parent.visible ? 0 : card.cls === "l" ? card.details : []
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; Layout.fillHeight: true
                                Layout.minimumWidth: 0; Layout.preferredWidth: 1
                                radius: 16 * card.u; color: card.wellFill
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 11 * card.u; spacing: 4 * card.u
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6 * card.u
                                        Rectangle {
                                            implicitWidth: 24 * card.u; implicitHeight: 24 * card.u; radius: 9 * card.u
                                            color: card.pillBg
                                            Symbol { anchors.centerIn: parent; text: modelData.i; font.pixelSize: 14 * card.u; color: modelData.c || card.accent }
                                        }
                                        Label { text: modelData.l; color: card.secondary; font.pixelSize: 10.5 * card.u; font.weight: Font.Medium; Layout.fillWidth: true }
                                    }
                                    Item { Layout.fillHeight: true }
                                    Label {
                                        Layout.fillWidth: true; text: modelData.v
                                        font.pixelSize: 17 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 }
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true; implicitHeight: 5 * card.u; radius: implicitHeight / 2
                                        color: card.trackColor
                                        Rectangle {
                                            width: parent.width * Math.max(0.06, Math.min(1, modelData.f || 0.2))
                                            height: parent.height; radius: parent.radius
                                            color: modelData.c || card.accent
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
    readonly property var details: {
        var r = card.readings || {}, out = [];
        if (r.memUsed) {
            var mf = r.memTotal ? (Number(r.memUsed) / Math.max(1, Number(r.memTotal))) : ((Number(r.memPct) || 0) / 100);
            out.push({ i: "memory_alt", l: "Memory", v: Number(r.memUsed).toFixed(1) + (r.memTotal ? " / " + Math.round(r.memTotal) : "") + " GB",
                       f: mf, c: mf >= 0.85 ? card.crit : mf >= 0.65 ? card.warn : card.accent });
        }
        if (r.cpuTemp) {
            var ct = Number(r.cpuTemp) || 0;
            out.push({ i: "device_thermostat", l: "Processor", v: Math.round(ct) + "°C",
                       f: ct / 100, c: ct >= 82 ? card.crit : ct >= 68 ? card.warn : card.accent });
        }
        if (r.gpuTemp) {
            var gt = Number(r.gpuTemp) || 0;
            out.push({ i: "thermostat", l: "Graphics", v: Math.round(gt) + "°C",
                       f: gt / 100, c: gt >= 82 ? card.crit : gt >= 68 ? card.warn : card.seaTone });
        }
        if (r.netRx !== undefined) {
            var nr = Number(r.netRx) || 0;
            var nf = nr <= 0 ? 0.06 : Math.min(1, Math.log(nr + 1024) / Math.log(50 * 1048576));
            out.push({ i: "download", l: "Network", v: card.rate(nr) + "/s", f: nf, c: card.seaTone });
        }
        return out;
    }
    function rate(bytes) {
        var b = bytes || 0;
        if (b >= 1048576) return (b / 1048576).toFixed(1) + " MB";
        if (b >= 1024) return Math.round(b / 1024) + " KB";
        return Math.round(b) + " B";
    }

    // =====================================================================================
    // MEDIA — Android Material You Media Player × Sea-Shell Squiggly Wave
    // =====================================================================================
    readonly property string artUrl: card.player ? (card.player.trackArtUrl || "") : ""
    readonly property string title: card.player ? (card.player.trackTitle || "Unknown track") : "Nothing playing"
    readonly property string artist: card.player ? (card.player.trackArtist || card.player.trackAlbum || "") : "Press play in any app"
    readonly property real playFrac: (card.player && card.player.length > 0) ? Math.max(0, Math.min(1, card.playPosition / card.player.length)) : 0

    component Art: ClippingRectangle {
        radius: 18 * card.u; color: card.primaryContainer
        Image {
            id: art; anchors.fill: parent
            source: parent.visible && card.active ? card.artUrl : ""
            fillMode: Image.PreserveAspectCrop; asynchronous: true
            sourceSize.width: 384; sourceSize.height: 384
            visible: status === Image.Ready
        }
        // Coastal fallback wave inside empty album cover
        TideWave {
            visible: art.status !== Image.Ready
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            bottomRadius: 18 * card.u
            height: parent.height * 0.45
            color1: Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.22)
            color2: Qt.rgba(card.seaTone.r, card.seaTone.g, card.seaTone.b, 0.16)
            level: 0.48; amp: 4 * card.u; phase: 0.7
        }
        Symbol {
            anchors.centerIn: parent; visible: art.status !== Image.Ready
            text: "music_note"; font.pixelSize: parent.width * .38
            color: card.accent
        }
    }
    component Bars: Row {
        id: bars
        property int count: 24
        property color barColor: card.accent
        property color barColor2: card.seaTone
        spacing: 2.5 * card.u
        Repeater {
            model: !parent.visible ? 0 : bars.count
            delegate: Rectangle {
                required property int index
                readonly property real v: card.active && card.playing && !card.reducedMotion && card.viz.length
                    ? Math.max(0, Math.min(1, Number(card.viz[Math.floor(index * card.viz.length / bars.count)]) / 100)) : 0
                width: Math.max(1.5, (bars.width - (bars.count - 1) * bars.spacing) / bars.count)
                height: Math.max(2.5 * card.u, v * bars.height)
                anchors.bottom: parent.bottom
                radius: width / 2
                color: index % 3 === 0 ? bars.barColor2 : bars.barColor
                opacity: 0.38 + 0.62 * v
                Behavior on height { NumberAnimation { duration: card.reducedMotion ? 0 : 90 } }
            }
        }
    }
    component Transport: RowLayout {
        property real k: 1
        spacing: 8 * k
        Repeater {
            model: !parent.visible ? 0 : [
                { s: "skip_previous", a: "previous" },
                { s: card.playing ? "pause" : "play_arrow", a: "play" },
                { s: "skip_next", a: "next" }
            ]
            delegate: Rectangle {
                id: tBtn
                required property var modelData
                readonly property bool primary: modelData.a === "play"
                readonly property bool allowed: !!card.player && (primary ? card.player.canTogglePlaying !== false
                    : modelData.a === "next" ? !!card.player.canGoNext : !!card.player.canGoPrevious)
                objectName: "media-" + modelData.a
                implicitWidth: (primary ? 54 : 36) * parent.k
                implicitHeight: (primary ? 42 : 36) * parent.k
                // Material 3 Expressive play button: circle at rest, squircle while playing
                radius: primary && card.playing ? 14 * parent.k : height / 2
                color: primary ? card.accent : card.primaryContainer
                opacity: allowed ? 1 : 0.38
                scale: tMa.pressed ? 0.93 : 1
                Behavior on radius { NumberAnimation { duration: card.reducedMotion ? 0 : 200; easing.type: Easing.OutBack } }
                Behavior on scale { NumberAnimation { duration: card.reducedMotion ? 0 : 100; easing.type: Easing.OutCubic } }
                Symbol {
                    anchors.centerIn: parent; text: modelData.s
                    color: primary ? card.accentInk : card.containerInk
                    font.pixelSize: (primary ? 26 : 20) * parent.parent.k
                }
                MouseArea {
                    id: tMa; anchors.fill: parent; enabled: parent.allowed
                    cursorShape: Qt.PointingHandCursor; onClicked: card.transport(modelData.a)
                }
            }
        }
    }
    component Seek: WaveBar {
        implicitHeight: 16 * card.u
        visible: !!card.player && card.player.length > 0
        value: card.playFrac
        playing: card.playing
        active: card.active
        interactive: !!card.player && !!card.player.canSeek
        reducedMotion: card.reducedMotion
        accent: card.accent
        track: card.trackColor
        thickness: 3.0 * card.u
        wavelength: 20 * card.u
        amplitude: 2.6 * card.u
        onSeeked: f => card.seek(f)
    }

    // Bar drop-down transport alone
    Transport { visible: card.controlsOnly; anchors.centerIn: parent; k: 1 }

    // small media: rounded art + morphing squircle play button + track + bottom progress
    Loader {
        anchors.fill: parent
        active: card.kind === "media" && !card.controlsOnly && card.cls === "s"
        sourceComponent: Component {
            Item {
                visible: card.kind === "media" && !card.controlsOnly && card.cls === "s"
                anchors.fill: parent
                TideWave {
                    visible: card.showSwell
                    bottomRadius: card.radius
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: parent.height * 0.34; color1: card.swell1; color2: card.swell2
                    level: 0.42; amp: 3.5 * card.u; phase: 1.5
                }
                Item {
                    anchors.fill: parent; anchors.margins: card.pad * 0.85
                    Art { id: sArt; width: parent.width * .56; height: width; radius: 16 * card.u }
                    Rectangle {
                        id: sPlayBtn
                        objectName: "media-play"
                        anchors.right: parent.right; anchors.top: parent.top
                        width: 44 * card.u; height: width
                        radius: card.playing ? 15 * card.u : width / 2
                        color: card.accent
                        scale: sPlayMa.pressed ? 0.92 : 1
                        Behavior on radius { NumberAnimation { duration: card.reducedMotion ? 0 : 200; easing.type: Easing.OutBack } }
                        Behavior on scale { NumberAnimation { duration: card.reducedMotion ? 0 : 100 } }
                        Symbol {
                            anchors.centerIn: parent; text: card.playing ? "pause" : "play_arrow"
                            color: card.accentInk; font.pixelSize: 24 * card.u
                        }
                        MouseArea { id: sPlayMa; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: card.transport("play") }
                    }
                    Column {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        spacing: 2 * card.u
                        Label { width: parent.width; text: card.title; font.pixelSize: 13 * card.u; font.weight: Font.Bold }
                        Label { width: parent.width; text: card.artist; color: card.secondary; font.pixelSize: 11 * card.u }
                        Rectangle {
                            visible: !!card.player && card.player.length > 0
                            width: parent.width; height: 3 * card.u; radius: height / 2; color: card.trackColor
                            Rectangle {
                                width: parent.width * card.playFrac; height: parent.height; radius: parent.radius
                                color: card.accent
                            }
                        }
                    }
                }
            }
        }
    }

    // medium media: expressive art + pill header + squiggly wave seek + transport
    Loader {
        anchors.fill: parent
        active: card.kind === "media" && !card.controlsOnly && card.cls === "m"
        sourceComponent: Component {
            Item {
                visible: card.kind === "media" && !card.controlsOnly && card.cls === "m"
                anchors.fill: parent
                TideWave {
                    visible: card.showSwell
                    bottomRadius: card.radius
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: parent.height * 0.36; color1: card.swell1; color2: card.swell2
                    level: 0.38; amp: 4 * card.u; phase: 0.4
                }
                RowLayout {
                    anchors.fill: parent; anchors.margins: card.pad; spacing: 13 * card.u
                    Art {
                        Layout.preferredHeight: parent.height; Layout.preferredWidth: parent.height
                        radius: 20 * card.u
                        // Subtle floating live eq badge on art when playing (zero 60fps desktop repaints)
                        Rectangle {
                            visible: card.playing
                            anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 7 * card.u
                            width: 24 * card.u; height: 20 * card.u; radius: height / 2
                            color: Qt.rgba(0, 0, 0, 0.56)
                            Symbol {
                                anchors.centerIn: parent; text: "graphic_eq"
                                color: "#ffffff"; font.pixelSize: 13 * card.u
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 2 * card.u
                        Header { icon: "graphic_eq"; text: card.player ? (card.player.identity || "Now playing") : "Music" }
                        Label {
                            Layout.fillWidth: true; Layout.topMargin: 3 * card.u
                            text: card.title; font.pixelSize: 15.5 * card.u; font.weight: Font.Bold
                        }
                        Label { Layout.fillWidth: true; text: card.artist; color: card.secondary; font.pixelSize: 12 * card.u }
                        Item { Layout.fillHeight: true }
                        Seek { Layout.fillWidth: true }
                        RowLayout {
                            Layout.fillWidth: true
                            Label { text: card.timeText(card.playPosition); color: card.secondary; font.pixelSize: 10 * card.u; font.features: { "tnum": 1 } }
                            Item { Layout.fillWidth: true }
                            Transport { k: card.u * .72 }
                            Item { Layout.fillWidth: true }
                            Label { text: card.timeText(card.player ? card.player.length : 0); color: card.secondary; font.pixelSize: 10 * card.u; font.features: { "tnum": 1 } }
                        }
                    }
                }
            }
        }
    }

    // large media: stage artwork + coastal visualizer + squiggly wave seek + transport
    Loader {
        anchors.fill: parent
        active: card.kind === "media" && !card.controlsOnly && card.cls === "l"
        sourceComponent: Component {
            Item {
                visible: card.kind === "media" && !card.controlsOnly && card.cls === "l"
                anchors.fill: parent
                TideWave {
                    visible: card.showSwell
                    bottomRadius: card.radius
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: parent.height * 0.30; color1: card.swell1; color2: card.swell2
                    level: 0.42; amp: 5 * card.u; phase: 2.1
                }
                ColumnLayout {
                    id: lMediaCol
                    anchors.fill: parent; anchors.margins: card.pad
                    spacing: 6 * card.u
                    Header { icon: "graphic_eq"; text: card.player ? (card.player.identity || "Now playing") : "Music" }
                    Art {
                        Layout.alignment: Qt.AlignHCenter
                        readonly property real avail: Math.max(44 * card.u, lMediaCol.height - 166 * card.u)
                        Layout.preferredHeight: Math.min(lMediaCol.width, (card.face === "stage" ? 196 : 158) * card.u, avail)
                        Layout.preferredWidth: Layout.preferredHeight
                        radius: 22 * card.u
                    }
                    Bars {
                        Layout.fillWidth: true
                        Layout.preferredHeight: (card.face === "stage" ? 20 : 16) * card.u
                        count: card.face === "stage" ? 36 : 28
                    }
                    Label {
                        Layout.fillWidth: true; text: card.title
                        font.pixelSize: (card.face === "stage" ? 19 : 16.5) * card.u
                        font.weight: Font.Bold; horizontalAlignment: Text.AlignHCenter
                    }
                    Label {
                        Layout.fillWidth: true; text: card.artist; color: card.secondary
                        font.pixelSize: (card.face === "stage" ? 12.5 : 11.5) * card.u
                        horizontalAlignment: Text.AlignHCenter
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 6 * card.u
                        visible: !!card.player && card.player.length > 0
                        Label { text: card.timeText(card.playPosition); color: card.secondary; font.pixelSize: 10 * card.u; font.features: { "tnum": 1 } }
                        Seek { Layout.fillWidth: true }
                        Label { text: card.timeText(card.player ? card.player.length : 0); color: card.secondary; font.pixelSize: 10 * card.u; font.features: { "tnum": 1 } }
                    }
                    Transport { Layout.alignment: Qt.AlignHCenter; k: card.u * 0.94 }
                }
            }
        }
    }

    // =====================================================================================
    // CALENDAR — Material You Pixel Calendar with Sculpted Date Pod & Event Pills
    // =====================================================================================
    readonly property var events: ((card.readings || {}).calEvents || [])
    function dayKey(d) { return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0") }
    function evWhen(e) {
        var p = ("" + e.date).split("-"), d = new Date(+p[0], (+p[1] || 1) - 1, +p[2] || 1);
        var t = new Date(card.now.getFullYear(), card.now.getMonth(), card.now.getDate());
        var days = Math.round((d - t) / 86400000);
        var when = days <= 0 ? "Today" : days === 1 ? "Tomorrow" : days < 7 ? Qt.formatDate(d, "dddd") : Qt.formatDate(d, "d MMM");
        return when + (e.time ? " · " + e.time : "");
    }
    readonly property var monthCells: {
        var y = card.now.getFullYear(), m = card.now.getMonth(), lead = new Date(y, m, 1).getDay();
        var n = new Date(y, m + 1, 0).getDate(), out = [], busy = {};
        for (var i = 0; i < card.events.length; i++) busy["" + card.events[i].date] = true;
        for (var j = 0; j < lead; j++) out.push({ d: 0 });
        for (var k = 1; k <= n; k++) out.push({ d: k, ev: !!busy[card.dayKey(new Date(y, m, k))] });
        return out;
    }
    Loader {
        anchors.fill: parent
        active: card.kind === "calendar"
        sourceComponent: Component {
            Item {
                visible: card.kind === "calendar"
                anchors.fill: parent; anchors.margins: card.pad
                // Sculpted date pod (full width top in small; tonal left pod in medium & large)
                Rectangle {
                    id: calPod
                    width: card.cls === "s" ? parent.width : 108 * card.u
                    height: card.cls === "s" ? 84 * card.u : (card.cls === "m" ? parent.height : 138 * card.u)
                    radius: 18 * card.u
                    color: card.cls === "s" ? "transparent" : card.accentPodFill
                    clip: card.fill > 0.05 || card.kind === "photo" || card.kind === "tide"
                    TideWave {
                        visible: card.cls !== "s" && card.showSwell
                        bottomRadius: 18 * card.u
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        height: parent.height * 0.36; color1: card.swell1; color2: card.swell2
                        level: 0.45; amp: 3.5 * card.u; phase: 0.2
                    }
                    Column {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.verticalCenter: card.cls === "s" ? undefined : parent.verticalCenter
                        anchors.leftMargin: card.cls === "s" ? 0 : 12 * card.u
                        anchors.rightMargin: card.cls === "s" ? 0 : 10 * card.u
                        spacing: 0
                        Rectangle {
                            width: calWk.implicitWidth + 12 * card.u; height: 19 * card.u; radius: height / 2
                            color: card.cls === "s" ? card.pillBg : card.podFill
                            Label {
                                id: calWk; anchors.centerIn: parent
                                text: Qt.formatDate(card.now, "ddd").toUpperCase()
                                color: card.accent; font.pixelSize: 9.5 * card.u; font.weight: Font.Bold; font.letterSpacing: 0.8 * card.u
                            }
                        }
                        Label {
                            text: card.now.getDate()
                            font.pixelSize: (card.cls === "l" ? 42 : 48) * card.u; font.weight: Font.Bold
                            color: card.cls === "s" ? card.ink : card.containerInk
                            font.features: { "tnum": 1 }; topPadding: -2 * card.u; bottomPadding: -4 * card.u
                        }
                        Label {
                            text: Qt.formatDate(card.now, "MMMM")
                            color: card.secondary; font.pixelSize: 11.5 * card.u; font.weight: Font.Medium
                        }
                    }
                }
                // small: next event inside a nested Material You pill card
                Rectangle {
                    visible: card.cls === "s"
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: 48 * card.u; radius: 15 * card.u; color: card.wellFill
                    Row {
                        anchors.fill: parent; anchors.margins: 8 * card.u; spacing: 7 * card.u
                        Rectangle {
                            width: 3.5 * card.u; height: parent.height; radius: width / 2
                            color: card.events.length ? card.accent : card.seaTone
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 11 * card.u; spacing: 1 * card.u
                            Label {
                                width: parent.width
                                text: card.events.length ? card.events[0].title : "Clear schedule"
                                font.pixelSize: 11.5 * card.u; font.weight: Font.DemiBold
                                color: card.events.length ? card.ink : card.secondary
                            }
                            Label {
                                width: parent.width
                                text: card.events.length ? card.evWhen(card.events[0]) : "Nothing upcoming"
                                color: card.secondary; font.pixelSize: 9.5 * card.u
                            }
                        }
                    }
                }
                // large: mini month grid inside a tonal well right of the date pod
                Rectangle {
                    id: calMonthBox
                    visible: card.cls === "l"
                    anchors.right: parent.right; anchors.top: parent.top
                    width: parent.width - calPod.width - 10 * card.u
                    height: Math.max(calPod.height, calMonth.implicitHeight + 12 * card.u)
                    radius: 18 * card.u; color: card.wellFill
                    Grid {
                        id: calMonth
                        anchors.centerIn: parent
                        width: parent.width - 12 * card.u
                        columns: 7; rowSpacing: 1 * card.u; columnSpacing: 0
                        Repeater {
                            model: !parent.visible ? 0 : card.cls === "l" ? ["S", "M", "T", "W", "T", "F", "S"].concat(card.monthCells) : []
                            delegate: Item {
                                required property var modelData
                                required property int index
                                readonly property bool head: index < 7
                                readonly property bool today: !head && modelData.d === card.now.getDate()
                                width: parent.width / 7; height: 20 * card.u
                                Rectangle {
                                    anchors.centerIn: parent; width: 18.5 * card.u; height: width; radius: 7.5 * card.u
                                    visible: today; color: card.accent
                                }
                                Label {
                                    anchors.centerIn: parent; text: head ? modelData : (modelData.d || "")
                                    color: head ? card.accent : today ? card.accentInk : card.ink
                                    font.pixelSize: (head ? 8.5 : 10) * card.u; font.weight: head || today ? Font.Bold : Font.Normal
                                    font.features: { "tnum": 1 }
                                }
                                Rectangle {
                                    visible: !head && !!modelData.ev && !today
                                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                                    width: 3 * card.u; height: width; radius: width / 2; color: card.seaTone
                                }
                            }
                        }
                    }
                }
                // medium & large: stacked tonal event pill cards
                Column {
                    visible: card.cls !== "s"
                    anchors.left: card.cls === "m" ? calPod.right : parent.left
                    anchors.leftMargin: card.cls === "m" ? 10 * card.u : 0
                    anchors.right: parent.right
                    y: card.cls === "m" ? 0 : Math.max(calPod.height, calMonthBox.height) + 12 * card.u
                    spacing: card.cls === "l" ? 6.5 * card.u : 5.5 * card.u
                    Label {
                        visible: card.cls === "l"
                        text: card.events.length ? ("Upcoming · " + card.events.length + (card.events.length === 1 ? " event" : " events")) : "Schedule"
                        color: card.secondary; font.pixelSize: 10.5 * card.u; font.weight: Font.DemiBold
                    }
                    Rectangle {
                        visible: card.events.length === 0
                        width: parent.width; height: (card.cls === "l" ? 56 : 41) * card.u; radius: 14 * card.u; color: card.wellFill
                        Row {
                            anchors.centerIn: parent; spacing: 6 * card.u
                            Symbol { text: "event_available"; font.pixelSize: 16 * card.u; color: card.secondary; anchors.verticalCenter: parent.verticalCenter }
                            Label { text: "Nothing coming up"; color: card.secondary; font.pixelSize: 11.5 * card.u; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                    Repeater {
                        model: !parent.visible ? 0 : Math.min(card.events.length, card.cls === "l" ? 4 : 3)
                        delegate: Rectangle {
                            required property int index
                            readonly property var modelData: card.events[index] || ({})
                            width: parent.width; height: (card.cls === "l" ? 44 : 41) * card.u; radius: 14 * card.u
                            color: index === 0 ? card.pillBg : card.wellFill
                            Row {
                                anchors.fill: parent; anchors.margins: 8 * card.u; spacing: 8 * card.u
                                Rectangle {
                                    width: 3.5 * card.u; height: parent.height; radius: width / 2
                                    color: index === 0 ? card.accent : card.seaTone
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 12 * card.u; spacing: 1 * card.u
                                    Label { width: parent.width; text: modelData.title || "Event"; font.pixelSize: 11.5 * card.u; font.weight: Font.DemiBold }
                                    Label { width: parent.width; text: card.evWhen(modelData); color: card.secondary; font.pixelSize: 9.5 * card.u }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // =====================================================================================
    // BATTERIES — Android Pixel Material You Battery Pods
    // =====================================================================================
    readonly property var batItems: ((card.readings || {}).batteries || [])
    readonly property color batTrack: card.trackColor
    function batTone(b) { return b.c ? card.ok : b.p <= 15 ? card.crit : b.p <= 30 ? card.warn : card.accent }
    function batEta() { return (card.readings || {}).batEta || "" }
    Loader {
        anchors.fill: parent
        active: card.kind === "battery"
        sourceComponent: Component {
            Item {
                visible: card.kind === "battery"
                anchors.fill: parent
                // Subtle tide level swell behind small battery card
                TideWave {
                    visible: card.cls === "s" && card.showSwell && card.batItems.length > 0
                    bottomRadius: card.radius
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: parent.height * 0.55
                    level: card.batItems.length ? Math.max(0.18, Math.min(0.85, card.batItems[0].p / 100)) : 0.4
                    color1: card.batItems.length ? Qt.rgba(card.batTone(card.batItems[0]).r, card.batTone(card.batItems[0]).g, card.batTone(card.batItems[0]).b, 0.11 * card.fill) : card.swell1
                    color2: card.swell2; amp: 4 * card.u; phase: 0.5
                }
                Item {
                    anchors.fill: parent; anchors.margins: card.pad
                    Label { visible: card.batItems.length === 0; anchors.centerIn: parent; text: "No batteries"; color: card.secondary; font.pixelSize: 12 * card.u }
                    // small: sculptural battery ring + percentage pill
                    Column {
                        visible: card.cls === "s" && card.batItems.length > 0
                        anchors.centerIn: parent; spacing: 10 * card.u
                        BatteryRing {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 88 * card.u; height: width; stroke: 8.5 * card.u
                            ink: card.ink; track: card.batTrack; well: card.podFill
                            value: card.batItems.length ? card.batItems[0].p : 0
                            icon: card.batItems.length ? card.batItems[0].i : ""
                            charging: card.batItems.length ? !!card.batItems[0].c : false
                            tint: card.batItems.length ? card.batTone(card.batItems[0]) : card.accent
                        }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: sBatL.implicitWidth + 18 * card.u; height: 24 * card.u; radius: height / 2
                            color: card.podFill
                            Label {
                                id: sBatL; anchors.centerIn: parent
                                text: card.batItems.length ? (Math.round(card.batItems[0].p) + "%") : ""
                                font.pixelSize: 13.5 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 }
                            }
                        }
                    }
                    // medium: Pixel-style vertical tonal device pods
                    RowLayout {
                        visible: card.cls === "m" && card.batItems.length > 0
                        anchors.fill: parent; spacing: 8 * card.u
                        Repeater {
                            model: !parent.visible ? 0 : card.cls === "m" ? Math.min(card.batItems.length, 4) : 0
                            delegate: Rectangle {
                                required property int index
                                readonly property var modelData: card.batItems[index] || { p: 0, i: "", n: "", c: false }
                                Layout.fillWidth: true; Layout.fillHeight: true
                                Layout.minimumWidth: 0; Layout.preferredWidth: 1
                                radius: 20 * card.u; color: card.wellFill
                                Column {
                                    anchors.centerIn: parent; width: parent.width - 10 * card.u; spacing: 6 * card.u
                                    BatteryRing {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: Math.min(58 * card.u, parent.width - 4 * card.u); height: width
                                        stroke: 5.5 * card.u; ink: card.ink; track: card.batTrack; well: card.podFill
                                        value: modelData.p; icon: modelData.i; charging: !!modelData.c
                                        tint: card.batTone(modelData)
                                    }
                                    Label {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: Math.round(modelData.p) + "%"
                                        font.pixelSize: 14 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 }
                                    }
                                    Label {
                                        width: parent.width; horizontalAlignment: Text.AlignHCenter
                                        text: modelData.n || ""; color: card.secondary; font.pixelSize: 9.5 * card.u
                                    }
                                }
                            }
                        }
                    }
                    // large: featured primary battery hero pod + remaining device cards (or power status summary)
                    ColumnLayout {
                        visible: card.cls === "l" && card.batItems.length > 0
                        anchors.fill: parent; spacing: 9 * card.u
                        RowLayout {
                            Layout.fillWidth: true
                            Header { icon: "battery_full"; text: "Batteries" }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                visible: card.batEta().length > 0
                                implicitWidth: etaL.implicitWidth + 14 * card.u; implicitHeight: 22 * card.u; radius: height / 2
                                color: card.wellFill
                                Label { id: etaL; anchors.centerIn: parent; text: card.batEta(); color: card.secondary; font.pixelSize: 10 * card.u; font.weight: Font.Medium }
                            }
                        }
                        // Primary device hero card
                        Rectangle {
                            readonly property var b0: card.batItems.length ? card.batItems[0] : ({ p: 0, i: "", n: "", c: false })
                            Layout.fillWidth: true; Layout.preferredHeight: 106 * card.u
                            radius: 20 * card.u; color: card.accentPodFill; clip: true
                            TideWave {
                                visible: card.showSwell
                                bottomRadius: 20 * card.u
                                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                height: parent.height * 0.42; color1: card.swell1; color2: card.swell2
                                level: 0.44; amp: 3.5 * card.u; phase: 0.8
                            }
                            RowLayout {
                                anchors.fill: parent; anchors.margins: 13 * card.u; spacing: 14 * card.u
                                BatteryRing {
                                    Layout.preferredWidth: 64 * card.u; Layout.preferredHeight: 64 * card.u
                                    Layout.alignment: Qt.AlignVCenter
                                    stroke: 6.5 * card.u; ink: card.ink; track: card.batTrack; well: card.podFill
                                    value: parent.parent.b0.p; icon: parent.parent.b0.i; charging: !!parent.parent.b0.c
                                    tint: card.batTone(parent.parent.b0)
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 4 * card.u
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6 * card.u
                                        Label {
                                            text: Math.round(parent.parent.parent.parent.b0.p) + "%"
                                            font.pixelSize: 28 * card.u; font.weight: Font.Bold; color: card.containerInk; font.features: { "tnum": 1 }
                                        }
                                        Rectangle {
                                            implicitWidth: b0St.implicitWidth + 12 * card.u; implicitHeight: 20 * card.u; radius: height / 2
                                            color: card.podFill
                                            Label {
                                                id: b0St; anchors.centerIn: parent
                                                text: parent.parent.parent.parent.parent.b0.c ? "Charging" : "On battery"
                                                color: card.batTone(parent.parent.parent.parent.parent.b0)
                                                font.pixelSize: 9.5 * card.u; font.weight: Font.Bold
                                            }
                                        }
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: parent.parent.parent.b0.n || "This computer"
                                        color: card.secondary; font.pixelSize: 11.5 * card.u; font.weight: Font.Medium
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true; implicitHeight: 8 * card.u; radius: implicitHeight / 2; color: card.batTrack
                                        Rectangle {
                                            width: parent.width * Math.max(0.04, parent.parent.parent.parent.b0.p / 100)
                                            height: parent.height; radius: parent.radius
                                            color: card.batTone(parent.parent.parent.parent.b0)
                                        }
                                    }
                                }
                            }
                        }
                        Label {
                            visible: card.batItems.length > 1
                            text: "Connected devices"
                            color: card.secondary; font.pixelSize: 10.5 * card.u; font.weight: Font.DemiBold
                        }
                        Repeater {
                            model: !parent.visible ? 0 : card.cls === "l" ? Math.max(0, Math.min(card.batItems.length - 1, 3)) : 0
                            delegate: Rectangle {
                                required property int index
                                readonly property var modelData: card.batItems[index + 1] || { p: 0, i: "", n: "", c: false }
                                Layout.fillWidth: true; Layout.fillHeight: true; Layout.maximumHeight: 62 * card.u
                                radius: 16 * card.u; color: card.wellFill
                                Row {
                                    anchors.fill: parent; anchors.margins: 10 * card.u; spacing: 11 * card.u
                                    BatteryRing {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 38 * card.u; height: width; stroke: 4.5 * card.u
                                        ink: card.ink; track: card.batTrack; well: card.podFill
                                        value: modelData.p; icon: modelData.i; charging: !!modelData.c
                                        tint: card.batTone(modelData)
                                    }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 49 * card.u; spacing: 6 * card.u
                                        Item {
                                            width: parent.width; height: 16 * card.u
                                            Label { anchors.left: parent.left; width: parent.width - 48 * card.u; text: modelData.n; font.pixelSize: 12.5 * card.u; font.weight: Font.DemiBold }
                                            Label {
                                                anchors.right: parent.right; text: Math.round(modelData.p) + "%"
                                                color: card.batTone(modelData); font.pixelSize: 12.5 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 }
                                            }
                                        }
                                        Rectangle {
                                            width: parent.width; height: 7 * card.u; radius: height / 2; color: card.batTrack
                                            Rectangle {
                                                width: parent.width * Math.max(0.04, modelData.p / 100); height: parent.height
                                                radius: parent.radius; color: card.batTone(modelData)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        // Helpful status summary when only this computer's battery is present
                        Rectangle {
                            visible: card.batItems.length === 1
                            Layout.fillWidth: true; Layout.fillHeight: true
                            radius: 18 * card.u; color: card.wellFill
                            Column {
                                anchors.centerIn: parent; spacing: 5 * card.u
                                Symbol { anchors.horizontalCenter: parent.horizontalCenter; text: "devices_other"; font.pixelSize: 24 * card.u; color: card.secondary }
                                Label { anchors.horizontalCenter: parent.horizontalCenter; text: "No Bluetooth accessories reporting battery"; color: card.secondary; font.pixelSize: 11 * card.u }
                            }
                        }
                        Item { visible: card.batItems.length > 1 && card.batItems.length < 4; Layout.fillHeight: true }
                    }
                }
            }
        }
    }

    // =====================================================================================
    // NETWORK — Material You Connectivity Card × Live Tide Trace
    // =====================================================================================
    readonly property var rd: card.readings || ({})
    property var netHist: []
    Timer {
        interval: 2000; repeat: true; triggeredOnStart: true
        running: card.active && card.visible && card.kind === "network"
        onTriggered: card.netHist = card.netHist.concat([(card.rd.netRx || 0) + (card.rd.netTx || 0)]).slice(-30)
    }
    function perSec(b) {
        b = Number(b) || 0;
        return b >= 1048576 ? (b / 1048576).toFixed(b >= 10485760 ? 0 : 1) + " MB/s"
             : b >= 1024 ? Math.round(b / 1024) + " KB/s" : Math.round(b) + " B/s";
    }
    readonly property bool netUp: !!card.rd.wifiOn || (card.rd.netIf || []).length > 0
    readonly property string netName: card.rd.wifiOn ? (card.rd.ssid || "Wi-Fi")
        : (card.rd.netIf || []).length ? "Wired" : "Offline"
    readonly property string netGlyph: !card.rd.wifiOn ? ((card.rd.netIf || []).length ? "lan" : "wifi_off")
        : (card.rd.wifiSig || 0) >= 67 ? "wifi" : (card.rd.wifiSig || 0) >= 34 ? "wifi_2_bar" : "wifi_1_bar"
    Loader {
        anchors.fill: parent
        active: card.kind === "network"
        sourceComponent: Component {
            Item {
                visible: card.kind === "network"
                anchors.fill: parent; anchors.margins: card.pad
                Column {
                    id: netId
                    anchors.verticalCenter: card.cls === "m" ? parent.verticalCenter : undefined
                    width: card.cls === "s" ? parent.width : 122 * card.u
                    spacing: 5 * card.u
                    Row {
                        spacing: 7 * card.u
                        Rectangle {
                            width: 36 * card.u; height: width; radius: 13 * card.u
                            color: card.netUp ? card.accent : card.wellFill
                            Symbol {
                                anchors.centerIn: parent; text: card.netGlyph; font.pixelSize: 20 * card.u
                                color: card.netUp ? card.accentInk : card.secondary
                            }
                        }
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: sigLbl.implicitWidth + 12 * card.u; height: 21 * card.u; radius: height / 2
                            color: card.netUp ? card.pillBg : card.wellFill
                            Label {
                                id: sigLbl; anchors.centerIn: parent
                                color: card.netUp ? card.accent : card.secondary
                                font.pixelSize: 10 * card.u; font.weight: Font.DemiBold; font.features: { "tnum": 1 }
                                text: card.rd.wifiOn ? ((card.rd.wifiSig || 0) + "%") : card.netUp ? "Live" : "Off"
                            }
                        }
                    }
                    Label { width: parent.width; text: card.netName; font.pixelSize: 15 * card.u; font.weight: Font.Bold }
                    Label {
                        visible: card.cls !== "s"; width: parent.width; color: card.secondary; font.pixelSize: 10.5 * card.u
                        text: card.rd.wifiOn ? "Wi-Fi active" : card.netUp ? "Ethernet active" : "Not connected"
                    }
                }
                // small: compact down/up speed pills at foot
                Column {
                    visible: card.cls === "s"
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    spacing: 4 * card.u
                    Repeater {
                        model: !parent.visible ? 0 : [
                            { g: "arrow_downward", v: card.rd.netRx || 0, c: card.accent },
                            { g: "arrow_upward", v: card.rd.netTx || 0, c: card.seaTone }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            width: parent.width; height: 24 * card.u; radius: height / 2; color: card.wellFill
                            Row {
                                anchors.fill: parent; anchors.leftMargin: 8 * card.u; anchors.rightMargin: 8 * card.u; spacing: 5 * card.u
                                Symbol { text: modelData.g; font.pixelSize: 13 * card.u; color: modelData.c; anchors.verticalCenter: parent.verticalCenter }
                                Label { text: card.perSec(modelData.v); font.pixelSize: 11 * card.u; font.weight: Font.DemiBold; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
                            }
                        }
                    }
                }
                // medium & large: recessed waveform well + speed pills
                Rectangle {
                    visible: card.cls !== "s"
                    anchors.left: netId.right; anchors.leftMargin: 10 * card.u; anchors.right: parent.right
                    height: card.cls === "m" ? parent.height : parent.height - 134 * card.u
                    radius: 18 * card.u; color: card.wellFill
                    WidgetTrace {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: 10 * card.u; anchors.bottomMargin: 0
                        height: parent.height - 38 * card.u
                        points: card.netHist; tone: card.accent; guide: card.hairline; lineWidth: 2.2 * card.u
                    }
                    Row {
                        anchors.bottom: parent.bottom; anchors.right: parent.right; anchors.margins: 8 * card.u
                        spacing: 6 * card.u
                        Repeater {
                            model: !parent.visible ? 0 : [
                                { g: "arrow_downward", v: card.rd.netRx || 0, c: card.accent },
                                { g: "arrow_upward", v: card.rd.netTx || 0, c: card.seaTone }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                width: spRow.implicitWidth + 12 * card.u; height: 21 * card.u; radius: height / 2; color: card.podFill
                                Row {
                                    id: spRow; anchors.centerIn: parent; spacing: 3 * card.u
                                    Symbol { text: modelData.g; font.pixelSize: 12 * card.u; color: modelData.c; anchors.verticalCenter: parent.verticalCenter }
                                    Label { text: card.perSec(modelData.v); font.pixelSize: 10.5 * card.u; font.weight: Font.DemiBold; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
                                }
                            }
                        }
                    }
                }
                // large: tonal interface pills
                Column {
                    visible: card.cls === "l"
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    spacing: 6 * card.u
                    Header { icon: "router"; text: "Interfaces" }
                    Repeater {
                        model: !parent.visible ? 0 : card.cls === "l" ? Math.min((card.rd.netIf || []).length, 3) : 0
                        delegate: Rectangle {
                            required property int index
                            readonly property var row: (card.rd.netIf || [])[index] || ({ name: "", rx: 0, tx: 0 })
                            width: parent.width; height: 28 * card.u; radius: 12 * card.u; color: card.wellFill
                            Label { anchors.left: parent.left; anchors.leftMargin: 10 * card.u; anchors.verticalCenter: parent.verticalCenter; text: row.name; font.pixelSize: 11.5 * card.u; font.weight: Font.DemiBold }
                            Label {
                                anchors.right: parent.right; anchors.rightMargin: 10 * card.u; anchors.verticalCenter: parent.verticalCenter
                                color: card.secondary; text: "↓ " + card.perSec(row.rx) + "  ↑ " + card.perSec(row.tx)
                                font.pixelSize: 10.5 * card.u; font.features: { "tnum": 1 }
                            }
                        }
                    }
                    Label { visible: (card.rd.netIf || []).length === 0; text: "No active interfaces"; color: card.secondary; font.pixelSize: 11.5 * card.u }
                }
            }
        }
    }

    // =====================================================================================
    // NOTIFICATIONS — Material You Inbox Digest
    // =====================================================================================
    readonly property var noteList: card.rd.notes || []
    function noteTint(app) {
        var h = 0; app = "" + (app || "");
        for (var i = 0; i < app.length; i++) h = (h * 31 + app.charCodeAt(i)) % 360;
        var a = card.accent;
        return Qt.hsla(((a.hslHue < 0 ? 0.6 : a.hslHue) + h / 360) % 1, Math.max(0.35, a.hslSaturation), 0.52, 1);
    }
    function ago(ts) {
        if (!ts) return "";
        var m = Math.round((card.now.getTime() - ts) / 60000);
        return m < 1 ? "now" : m < 60 ? m + "m" : m < 1440 ? Math.round(m / 60) + "h" : Math.round(m / 1440) + "d";
    }
    Timer { interval: 60000; repeat: true; running: card.active && card.visible && (card.kind === "notifications" || card.kind === "quote")
        onTriggered: card.now = new Date() }
    Loader {
        anchors.fill: parent
        active: card.kind === "notifications"
        sourceComponent: Component {
            Item {
                visible: card.kind === "notifications"
                anchors.fill: parent; anchors.margins: card.pad
                RowLayout {
                    id: noteHead
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                    Header {
                        icon: card.rd.dnd ? "do_not_disturb_on" : "notifications"
                        text: card.rd.dnd ? "Silent" : "Inbox"
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        visible: (card.rd.noteCount || 0) > 0 && card.cls !== "s"
                        implicitWidth: Math.max(22 * card.u, cntL.implicitWidth + 12 * card.u)
                        implicitHeight: 22 * card.u; radius: height / 2
                        color: card.accent
                        Label {
                            id: cntL; anchors.centerIn: parent
                            text: String(card.rd.noteCount || 0); color: card.accentInk
                            font.pixelSize: 10.5 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 }
                        }
                    }
                }
                // small: bold unread count + latest sender pill (or caught-up badge)
                Item {
                    visible: card.cls === "s"
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: noteHead.bottom; anchors.bottom: parent.bottom
                    anchors.topMargin: 6 * card.u
                    Column {
                        visible: (card.rd.noteCount || 0) > 0
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; spacing: 4 * card.u
                        Label {
                            text: card.rd.noteCount || 0; color: card.accent
                            font.pixelSize: 44 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 }
                            bottomPadding: -6 * card.u
                        }
                        Rectangle {
                            width: parent.width; height: 24 * card.u; radius: height / 2; color: card.wellFill
                            Label {
                                anchors.fill: parent; anchors.leftMargin: 9 * card.u; anchors.rightMargin: 9 * card.u
                                verticalAlignment: Text.AlignVCenter
                                text: card.noteList.length ? (card.noteList[0].appName || "New message") : ((card.rd.noteCount === 1 ? "1 unread" : card.rd.noteCount + " unread"))
                                color: card.secondary; font.pixelSize: 10.5 * card.u; font.weight: Font.Medium
                            }
                        }
                    }
                    Column {
                        visible: (card.rd.noteCount || 0) === 0
                        anchors.centerIn: parent; spacing: 6 * card.u
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 44 * card.u; height: width; radius: 16 * card.u; color: card.primaryContainer
                            Symbol { anchors.centerIn: parent; text: "done_all"; font.pixelSize: 22 * card.u; color: card.accent }
                        }
                        Label { anchors.horizontalCenter: parent.horizontalCenter; text: "All caught up"; font.pixelSize: 12 * card.u; font.weight: Font.DemiBold }
                    }
                }
                // medium & large: tonal notification pill cards
                Column {
                    visible: card.cls !== "s" && card.noteList.length > 0
                    anchors.top: noteHead.bottom; anchors.topMargin: 10 * card.u
                    anchors.left: parent.left; anchors.right: parent.right
                    spacing: 7 * card.u
                    Repeater {
                        model: !parent.visible ? 0 : card.cls === "s" ? 0 : Math.min(card.noteList.length, card.cls === "l" ? 5 : 2)
                        delegate: Rectangle {
                            id: nr
                            required property int index
                            readonly property var n: card.noteList[index] || ({})
                            width: parent.width; height: 48 * card.u; radius: 15 * card.u
                            color: card.wellFill
                            Row {
                                anchors.fill: parent; anchors.margins: 8 * card.u; spacing: 9 * card.u
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 32 * card.u; height: width; radius: 12 * card.u; color: card.noteTint(nr.n.appName)
                                    Label {
                                        anchors.centerIn: parent; text: ("" + (nr.n.appName || "?")).charAt(0).toUpperCase()
                                        color: "white"; font.pixelSize: 13 * card.u; font.weight: Font.Bold
                                    }
                                }
                                Column {
                                    width: parent.width - 41 * card.u; spacing: 1.5 * card.u
                                    anchors.verticalCenter: parent.verticalCenter
                                    Item {
                                        width: parent.width; height: 15 * card.u
                                        Label {
                                            anchors.left: parent.left; width: parent.width - 34 * card.u
                                            font.pixelSize: 12 * card.u; font.weight: Font.DemiBold
                                            text: nr.n.summary || nr.n.appName || ""
                                        }
                                        Label {
                                            anchors.right: parent.right; color: card.secondary
                                            font.pixelSize: 9.5 * card.u; text: card.ago(nr.n.ts); font.features: { "tnum": 1 }
                                        }
                                    }
                                    Label {
                                        width: parent.width; color: card.secondary; font.pixelSize: 10.5 * card.u
                                        visible: text !== ""
                                        text: ("" + (nr.n.body || "")).replace(/<[^>]*>/g, "").replace(/\s+/g, " ")
                                    }
                                }
                            }
                        }
                    }
                }
                Column {
                    visible: card.cls !== "s" && card.noteList.length === 0
                    anchors.centerIn: parent; anchors.verticalCenterOffset: 8 * card.u; spacing: 6 * card.u
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 44 * card.u; height: width; radius: 16 * card.u; color: card.primaryContainer
                        Symbol { anchors.centerIn: parent; text: "done_all"; font.pixelSize: 22 * card.u; color: card.accent }
                    }
                    Label { anchors.horizontalCenter: parent.horizontalCenter; text: "All caught up"; color: card.secondary; font.pixelSize: 12 * card.u; font.weight: Font.Medium }
                }
            }
        }
    }

    // =====================================================================================
    // QUOTE — Material You Editorial Reflection × Coastal Horizon
    // =====================================================================================
    readonly property var quotes: [
        ["The obstacle is the way.", "Marcus Aurelius"],
        ["Luck is what happens when preparation meets opportunity.", "Seneca"],
        ["It is not that we have a short time to live, but that we waste a lot of it.", "Seneca"],
        ["We suffer more often in imagination than in reality.", "Seneca"],
        ["Waste no more time arguing what a good man should be. Be one.", "Marcus Aurelius"],
        ["The happiness of your life depends upon the quality of your thoughts.", "Marcus Aurelius"],
        ["First say to yourself what you would be; and then do what you have to do.", "Epictetus"],
        ["No man is free who is not master of himself.", "Epictetus"],
        ["A journey of a thousand miles begins with a single step.", "Lao Tzu"],
        ["Nature does not hurry, yet everything is accomplished.", "Lao Tzu"],
        ["It does not matter how slowly you go as long as you do not stop.", "Confucius"],
        ["Simplify, simplify.", "Henry David Thoreau"],
        ["Go confidently in the direction of your dreams.", "Henry David Thoreau"],
        ["Do not go where the path may lead; go instead where there is no path and leave a trail.", "Ralph Waldo Emerson"],
        ["Adopt the pace of nature: her secret is patience.", "Ralph Waldo Emerson"],
        ["The secret of getting ahead is getting started.", "Mark Twain"],
        ["Well done is better than well said.", "Benjamin Franklin"],
        ["Lost time is never found again.", "Benjamin Franklin"],
        ["Energy and persistence conquer all things.", "Benjamin Franklin"],
        ["I am not afraid of storms, for I am learning how to sail my ship.", "Louisa May Alcott"],
        ["What we think, we become.", "The Buddha"],
        ["Knowing yourself is the beginning of all wisdom.", "Aristotle"],
        ["Quality is not an act, it is a habit.", "Aristotle"],
        ["The unexamined life is not worth living.", "Socrates"],
        ["Well begun is half done.", "Aristotle"],
        ["Patience is bitter, but its fruit is sweet.", "Jean-Jacques Rousseau"],
        ["Life is really simple, but we insist on making it complicated.", "Confucius"],
        ["The best way out is always through.", "Robert Frost"],
        ["In the middle of difficulty lies opportunity.", "Albert Einstein"],
        ["Little by little, one travels far.", "J. R. R. Tolkien"],
        ["Not all those who wander are lost.", "J. R. R. Tolkien"],
        ["Do what you can, with what you have, where you are.", "Theodore Roosevelt"]
    ]
    property int quoteShift: 0
    readonly property int quoteIx: {
        var d = card.now, start = new Date(d.getFullYear(), 0, 0);
        return (Math.floor((d - start) / 86400000) + card.quoteShift) % card.quotes.length;
    }
    Loader {
        anchors.fill: parent
        active: card.kind === "quote"
        sourceComponent: Component {
            Item {
                visible: card.kind === "quote"
                anchors.fill: parent
                TideWave {
                    visible: card.showSwell
                    bottomRadius: card.radius
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: parent.height * 0.36; color1: card.swell1; color2: card.swell2
                    level: 0.40; amp: 4.5 * card.u; phase: 2.3
                }
                Item {
                    anchors.fill: parent; anchors.margins: card.pad
                    // Expressive tonal quotation badge
                    Rectangle {
                        id: qBadge
                        width: (card.cls === "l" ? 36 : 28) * card.u; height: width; radius: 11 * card.u
                        color: card.accent
                        Symbol { anchors.centerIn: parent; text: "format_quote"; color: card.accentInk; font.pixelSize: (card.cls === "l" ? 20 : 16) * card.u }
                    }
                    Label {
                        anchors.top: qBadge.bottom; anchors.topMargin: (card.cls === "s" ? 8 : 10) * card.u
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.bottom: qFooter.top; anchors.bottomMargin: 8 * card.u
                        text: card.quotes[card.quoteIx][0]
                        color: card.containerInk
                        wrapMode: Text.WordWrap; elide: Text.ElideRight
                        verticalAlignment: Text.AlignVCenter
                        fontSizeMode: Text.Fit; minimumPixelSize: Math.round(10 * card.u)
                        font.pixelSize: (card.cls === "s" ? 14.5 : card.cls === "m" ? 18.5 : 25) * card.u
                        font.weight: Font.DemiBold; lineHeight: 1.18
                    }
                    RowLayout {
                        id: qFooter
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        Rectangle {
                            implicitWidth: Math.min(qAuthor.implicitWidth + 16 * card.u, parent.width - 28 * card.u)
                            implicitHeight: 22 * card.u; radius: height / 2
                            color: card.podFill
                            Label {
                                id: qAuthor; anchors.centerIn: parent; width: Math.min(implicitWidth, parent.width - 12 * card.u)
                                text: card.quotes[card.quoteIx][1]
                                color: card.ink; font.pixelSize: 10.5 * card.u; font.weight: Font.Medium
                            }
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            implicitWidth: 22 * card.u; implicitHeight: 22 * card.u; radius: height / 2
                            color: card.podFill
                            Symbol { anchors.centerIn: parent; text: "arrow_forward"; font.pixelSize: 13 * card.u; color: card.accent }
                        }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: card.quoteShift++ }
                }
            }
        }
    }

    // =====================================================================================
    // PHOTO — Material You Framed Gallery with Floating Frosted Caption Pill
    // =====================================================================================
    Instantiator {
        id: photoModel
        active: card.kind === "photo" && !card.photoFromList
        delegate: FolderListModel {
            folder: card.photoDir !== "" ? "file://" + card.photoDir : ""
            nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.JPG", "*.JPEG", "*.PNG", "*.WEBP"]
            showDirs: false
            sortField: FolderListModel.Name
        }
    }
    readonly property var photos: photoModel.object
    property int photoIx: 0
    Timer {
        interval: 15 * 60 * 1000; repeat: true
        running: card.active && card.visible && card.kind === "photo" && card.photoCount > 1
        onTriggered: card.photoIx = (card.photoIx + 1) % Math.max(1, card.photoCount)
    }
    onKindChanged: if (kind === "photo") photoIx = Math.floor(Math.random() * 997)
    readonly property bool photoFromList: card.photoList.length > 0
    readonly property int photoCount: card.photoFromList ? card.photoList.length : (card.photos ? card.photos.count : 0)
    readonly property int photoAt: card.photoCount > 0 ? card.photoIx % card.photoCount : -1
    Loader {
        anchors.fill: parent
        active: card.kind === "photo"
        sourceComponent: Component {
            Item {
                visible: card.kind === "photo"
                anchors.fill: parent
                Image {
                    id: photoImg
                    anchors.fill: parent; visible: false
                    source: card.photoAt < 0 ? "" : card.photoFromList ? card.photoList[card.photoAt].u : card.photos.get(card.photoAt, "fileUrl")
                    fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false
                    sourceSize.width: Math.max(360, card.width * 1.5)
                }
                Rectangle { id: photoMask; anchors.fill: parent; radius: card.radius; visible: false; layer.enabled: true }
                MultiEffect {
                    anchors.fill: parent; source: photoImg
                    visible: photoImg.status === Image.Ready
                    maskEnabled: true; maskSource: photoMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1
                }
                // Empty/loading state
                Rectangle {
                    anchors.fill: parent; radius: card.radius
                    visible: photoImg.status !== Image.Ready
                    color: Qt.rgba(card.surface.r, card.surface.g, card.surface.b, Math.max(0.6, card.fill))
                    Column {
                        anchors.centerIn: parent; spacing: 6 * card.u; width: parent.width - 2 * card.pad
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 44 * card.u; height: width; radius: 15 * card.u; color: card.primaryContainer
                            Symbol { anchors.centerIn: parent; text: "photo_library"; font.pixelSize: 22 * card.u; color: card.accent }
                        }
                        Label {
                            width: parent.width; horizontalAlignment: Text.AlignHCenter; color: card.secondary; font.pixelSize: 11 * card.u
                            text: !card.photoFromList && !!card.photos && card.photos.status === FolderListModel.Ready && card.photos.count === 0
                                ? "No pictures in " + card.photoDir.replace(/^.*\//, "") : "Photos"
                        }
                    }
                }
                // Floating Material You frosted pill caption
                Rectangle {
                    visible: photoImg.status === Image.Ready && photoCap.text.length > 0
                    anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 10 * card.u
                    width: Math.min(photoCap.implicitWidth + 34 * card.u, parent.width - 20 * card.u)
                    height: 26 * card.u; radius: height / 2
                    color: Qt.rgba(0.08, 0.09, 0.12, 0.62)
                    Symbol {
                        anchors.left: parent.left; anchors.leftMargin: 9 * card.u
                        anchors.verticalCenter: parent.verticalCenter
                        text: "photo_camera"; color: "white"; font.pixelSize: 12.5 * card.u
                    }
                    Label {
                        id: photoCap
                        anchors.left: parent.left; anchors.leftMargin: 26 * card.u
                        anchors.right: parent.right; anchors.rightMargin: 9 * card.u
                        anchors.verticalCenter: parent.verticalCenter
                        color: "white"; font.pixelSize: 10.5 * card.u; font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        text: card.photoAt < 0 ? "" : card.photoFromList ? card.photoList[card.photoAt].cap
                            : Qt.formatDate(card.photos.get(card.photoAt, "fileModified"), "d MMM yyyy")
                    }
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: card.photoIx = (card.photoIx + 1) % Math.max(1, card.photoCount)
                }
            }
        }
    }

    // =====================================================================================
    // AI USAGE — Material You Quota Ring & Tactile Plan Pills
    // =====================================================================================
    Loader {
        anchors.fill: parent
        active: card.kind === "ai"
        sourceComponent: Component {
            Item {
                id: ai
                visible: card.kind === "ai"
                anchors.fill: parent
                clip: card.fill > 0.05 || card.kind === "photo" || card.kind === "tide"
                property string focusId: ""
                readonly property var usage: (card.readings && card.readings.aiUsage) ? card.readings.aiUsage : ({})
                function rowLive(id) {
                    if (id === "grok") id = "cursor";
                    var m = (card.readings && card.readings.aiLive) ? card.readings.aiLive : ({});
                    return !!m[id];
                }
                function pct(n) {
                    var d = Number((card.readings || {}).aiDigits);
                    if (d !== 0 && d !== 1 && d !== 2) d = 2;
                    var v = Number(n);
                    if (!isFinite(v)) v = 0;
                    return v.toFixed(d) + "%";
                }
                readonly property var tools: usage.tools || []
                readonly property var shown: {
                    var list = ai.tools;
                    for (var i = 0; i < list.length; i++)
                        if (list[i].id === ai.focusId || (ai.focusId === "grok" && list[i].with === "grok")) return list[i];
                    if (usage.lead) {
                        for (var j = 0; j < list.length; j++)
                            if (list[j].name === usage.lead.name) return list[j];
                    }
                    return list.length ? list[0] : null;
                }
                readonly property real weekShare: {
                    if (!shown) return 0;
                    var week = Number(shown.week) || 0;
                    var today = Number(shown.today) || 0;
                    if (week <= 0) return today > 0 ? 100 : 0;
                    return Math.max(0, Math.min(100, today / week * 100));
                }
                readonly property real peak: {
                    var m = 1;
                    for (var i = 0; i < tools.length; i++) m = Math.max(m, Number(tools[i].today) || 0);
                    return m;
                }
                function pick(id) { ai.focusId = id }
                function quotaColor(row) {
                    if (!row || row.unit !== "left") return card.accent;
                    var v = Number(row.today) || 0;
                    return v <= 5 ? card.crit : v <= 20 ? card.warn : card.accent;
                }

                TideWave {
                    visible: card.showSwell
                    bottomRadius: card.radius
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: parent.height * 0.34; color1: card.swell1; color2: card.swell2
                    level: 0.38; amp: 4 * card.u; phase: 1.7
                }

                Item {
                    anchors.fill: parent; anchors.margins: card.pad

                    // small: sculptural ring + figure + tool pill (tap to cycle)
                    Column {
                        visible: card.cls === "s"
                        anchors.centerIn: parent; spacing: 5 * card.u; width: parent.width
                        Item {
                            id: smallDial
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 72 * card.u; height: width
                            Rectangle {
                                anchors.centerIn: parent; width: parent.width - 14 * card.u; height: width; radius: width / 2
                                color: card.podFill
                            }
                            Shape {
                                anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: card.trackColor; strokeWidth: 7 * card.u; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                    PathAngleArc {
                                        centerX: smallDial.width / 2; centerY: smallDial.height / 2
                                        radiusX: smallDial.width / 2 - 4 * card.u; radiusY: radiusX; startAngle: 0; sweepAngle: 360
                                    }
                                }
                                ShapePath {
                                    strokeColor: ai.quotaColor(ai.shown); strokeWidth: 7 * card.u; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                    PathAngleArc {
                                        centerX: smallDial.width / 2; centerY: smallDial.height / 2
                                        radiusX: smallDial.width / 2 - 4 * card.u; radiusY: radiusX
                                        startAngle: -90; sweepAngle: 3.6 * Math.max(ai.shown ? 2 : 0, ai.weekShare)
                                    }
                                }
                            }
                            AiMark {
                                anchors.centerIn: parent
                                width: (ai.shown && ai.shown.with ? 32 : 24) * card.u; height: 24 * card.u
                                tool: ai.shown ? ai.shown.id : "claude"
                                also: (ai.shown && ai.shown.with) ? ai.shown.with : ""
                                ink: card.ink
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!ai.tools.length) return;
                                    var at = 0;
                                    for (var i = 0; i < ai.tools.length; i++)
                                        if (ai.tools[i].id === (ai.shown ? ai.shown.id : "")) at = i;
                                    ai.pick(ai.tools[(at + 1) % ai.tools.length].id);
                                }
                            }
                        }
                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter; width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: ai.shown ? (ai.shown.unit === "left" ? ai.pct(ai.shown.today) : ai.shown.todayLabel) : "0"
                            font.pixelSize: 25 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 }
                        }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Math.min(sAiSub.implicitWidth + 14 * card.u, parent.width)
                            height: 20 * card.u; radius: height / 2; color: card.podFill
                            Label {
                                id: sAiSub; anchors.centerIn: parent; width: Math.min(implicitWidth, parent.width - 10 * card.u)
                                horizontalAlignment: Text.AlignHCenter; color: card.secondary; font.pixelSize: 10 * card.u; font.weight: Font.Medium
                                text: ai.shown
                                    ? (ai.shown.unit === "left"
                                        ? (ai.shown.name + (ai.shown.weekLabel ? (" · " + ai.shown.weekLabel) : " left"))
                                        : (ai.shown.name + " · " + ai.shown.unit))
                                    : "No usage yet"
                            }
                        }
                    }

                    // medium: hero dial + figure left, tactile plan pills right
                    Item {
                        visible: card.cls === "m"
                        anchors.fill: parent
                        Column {
                            id: medFigure
                            anchors.verticalCenter: parent.verticalCenter
                            width: 118 * card.u; spacing: 3 * card.u
                            Item {
                                id: medDial
                                width: 58 * card.u; height: width
                                Rectangle {
                                    anchors.centerIn: parent; width: parent.width - 12 * card.u; height: width; radius: width / 2
                                    color: card.podFill
                                }
                                Shape {
                                    anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
                                    ShapePath {
                                        strokeColor: card.trackColor; strokeWidth: 6 * card.u; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                        PathAngleArc {
                                            centerX: medDial.width / 2; centerY: medDial.height / 2
                                            radiusX: medDial.width / 2 - 3 * card.u; radiusY: radiusX; startAngle: 0; sweepAngle: 360
                                        }
                                    }
                                    ShapePath {
                                        strokeColor: ai.quotaColor(ai.shown); strokeWidth: 6 * card.u; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                        PathAngleArc {
                                            centerX: medDial.width / 2; centerY: medDial.height / 2
                                            radiusX: medDial.width / 2 - 3 * card.u; radiusY: radiusX
                                            startAngle: -90; sweepAngle: 3.6 * Math.max(ai.shown ? 2 : 0, ai.weekShare)
                                        }
                                    }
                                }
                                AiMark {
                                    anchors.centerIn: parent
                                    width: (ai.shown && ai.shown.with ? 28 : 20) * card.u; height: 20 * card.u
                                    tool: ai.shown ? ai.shown.id : "claude"
                                    also: (ai.shown && ai.shown.with) ? ai.shown.with : ""
                                    ink: card.ink
                                }
                            }
                            Label {
                                width: parent.width
                                text: ai.shown ? (ai.shown.unit === "left" ? ai.pct(ai.shown.today) : ai.shown.todayLabel) : "0"
                                font.pixelSize: 27 * card.u; font.weight: Font.Bold; font.letterSpacing: -0.6 * card.u
                                font.features: { "tnum": 1 }
                            }
                            Label {
                                width: parent.width; color: card.secondary; font.pixelSize: 10.5 * card.u; font.weight: Font.Medium
                                text: ai.shown
                                    ? (ai.shown.unit === "left" ? (ai.shown.weekLabel || (ai.shown.name + " left")) : (ai.shown.name + " today"))
                                    : "No usage yet"
                            }
                            Label {
                                visible: !!ai.shown && (ai.shown.pace || "").length > 0
                                width: parent.width; color: card.secondary; font.pixelSize: 9.5 * card.u
                                wrapMode: Text.WordWrap; maximumLineCount: 2
                                text: ai.shown ? (ai.shown.pace || "") : ""
                            }
                        }
                        Column {
                            id: medList
                            anchors.top: parent.top; anchors.bottom: parent.bottom
                            anchors.left: medFigure.right; anchors.leftMargin: 12 * card.u; anchors.right: parent.right
                            spacing: 0
                            Repeater {
                                model: !parent.visible ? 0 : Math.min(ai.tools.length, 4)
                                delegate: Item {
                                    required property int index
                                    readonly property var row: ai.tools[index] || ({})
                                    readonly property bool on: ai.shown && row.id === ai.shown.id
                                    width: medList.width
                                    height: medList.height / Math.max(1, Math.min(ai.tools.length, 4))
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width; height: Math.min(31 * card.u, parent.height - 3 * card.u)
                                        radius: height / 2
                                        color: on ? card.podFill : Qt.rgba(card.surfHigh.r, card.surfHigh.g, card.surfHigh.b, 0.14 * card.fill)
                                        border.width: on && card.isSolid ? 1 : 0; border.color: Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.35)
                                        Item {
                                            anchors.fill: parent; anchors.leftMargin: 5 * card.u; anchors.rightMargin: 9 * card.u
                                            Rectangle {
                                                id: medMark; anchors.verticalCenter: parent.verticalCenter
                                                width: (row.with ? 25 : 21) * card.u; height: 21 * card.u; radius: height / 2
                                                color: on ? card.accent : card.pillBg
                                                AiMark {
                                                    anchors.centerIn: parent
                                                    width: (row.with ? 16 : 12) * card.u; height: 12 * card.u
                                                    tool: row.id || "claude"; also: row.with || ""
                                                    ink: on ? card.accentInk : card.ink
                                                }
                                            }
                                            Label {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: medMark.right; anchors.leftMargin: 6 * card.u
                                                anchors.right: liveDot.left; anchors.rightMargin: 5 * card.u
                                                text: row.name || ""; font.pixelSize: 11.5 * card.u
                                                font.weight: on ? Font.DemiBold : Font.Normal
                                            }
                                            Rectangle {
                                                id: liveDot; anchors.verticalCenter: parent.verticalCenter
                                                anchors.right: medLeft.left; anchors.rightMargin: ai.rowLive(row.id) ? 5 * card.u : 0
                                                width: ai.rowLive(row.id) ? 6.5 * card.u : 0; height: width; radius: width / 2
                                                color: card.ok; visible: ai.rowLive(row.id)
                                            }
                                            Label {
                                                id: medLeft; anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right
                                                visible: row.unit === "left" && row.today !== undefined
                                                text: ai.pct(row.today)
                                                color: (Number(row.today) <= 5) ? card.crit : ((Number(row.today) <= 20) ? card.warn : (on ? card.accent : card.secondary))
                                                font.pixelSize: 11 * card.u; font.weight: on ? Font.Bold : Font.Medium; font.features: { "tnum": 1 }
                                            }
                                        }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ai.pick(row.id || "") }
                                    }
                                }
                            }
                        }
                    }

                    // large: 4 tool switcher pods + hero figure + thick M3 comparison bars
                    Column {
                        visible: card.cls === "l"
                        anchors.fill: parent; spacing: 11 * card.u
                        Row {
                            width: parent.width; spacing: 7 * card.u
                            Repeater {
                                model: !parent.visible ? 0 : Math.min(ai.tools.length, 4)
                                delegate: Rectangle {
                                    required property int index
                                    readonly property var row: ai.tools[index] || ({})
                                    readonly property bool on: ai.shown && row.id === ai.shown.id
                                    width: (parent.width - Math.max(0, Math.min(ai.tools.length, 4) - 1) * 7 * card.u) / Math.max(1, Math.min(ai.tools.length, 4))
                                    height: 62 * card.u; radius: 18 * card.u
                                    color: on ? card.podFill : Qt.rgba(card.surfHigh.r, card.surfHigh.g, card.surfHigh.b, 0.25 * card.fill)
                                    border.width: on && card.isSolid ? 1.5 : 0; border.color: card.accent
                                    Column {
                                        anchors.centerIn: parent; spacing: 5 * card.u
                                        AiMark {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: (row.with ? 28 : 20) * card.u; height: 20 * card.u
                                            tool: row.id || "claude"; also: row.with || ""; ink: card.ink
                                        }
                                        Label {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: parent.parent.width - 8 * card.u; horizontalAlignment: Text.AlignHCenter
                                            text: row.name || ""; font.pixelSize: 10 * card.u; font.weight: on ? Font.Bold : Font.Medium
                                        }
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ai.pick(row.id || "") }
                                }
                            }
                        }
                        Column {
                            width: parent.width; spacing: 3 * card.u
                            Label {
                                text: ai.shown ? (ai.shown.unit === "left" ? ai.pct(ai.shown.today) : ai.shown.todayLabel) : "0"
                                font.pixelSize: 42 * card.u; font.weight: Font.Bold; font.letterSpacing: -1.2 * card.u
                                font.features: { "tnum": 1 }; width: parent.width; color: card.containerInk
                            }
                            Label {
                                width: parent.width; color: card.secondary; font.pixelSize: 11.5 * card.u; font.weight: Font.Medium
                                text: ai.shown
                                    ? (ai.shown.unit === "left"
                                        ? (ai.shown.name + " · " + ai.pct(ai.shown.today) + " left"
                                            + (ai.shown.weekLabel ? (" · " + ai.shown.weekLabel) : "")
                                            + (ai.shown.detail ? (" · " + ai.shown.detail) : ""))
                                        : (ai.shown.name + " · " + ai.shown.todayLabel + " " + ai.shown.unit + " today"))
                                    : "No usage yet"
                            }
                            Label {
                                visible: !!ai.shown && (ai.shown.pace || "").length > 0
                                width: parent.width; color: card.secondary; font.pixelSize: 11 * card.u; wrapMode: Text.WordWrap
                                text: ai.shown ? (ai.shown.pace || "") : ""
                            }
                        }
                        Rectangle {
                            width: parent.width; height: Math.max(104 * card.u, barCol.implicitHeight + 18 * card.u)
                            radius: 18 * card.u; color: card.podFill
                            Column {
                                id: barCol; anchors.fill: parent; anchors.margins: 11 * card.u; spacing: 9 * card.u
                                Repeater {
                                    model: !parent.visible ? 0 : Math.min(ai.tools.length, 4)
                                    delegate: Item {
                                        required property int index
                                        readonly property var row: ai.tools[index] || ({})
                                        readonly property bool on: ai.shown && row.id === ai.shown.id
                                        width: parent.width; height: 22 * card.u
                                        AiMark {
                                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                            width: (row.with ? 22 : 14) * card.u; height: 14 * card.u
                                            tool: row.id || "claude"; also: row.with || ""; ink: card.ink
                                        }
                                        Label {
                                            anchors.left: parent.left; anchors.leftMargin: (row.with ? 27 : 20) * card.u
                                            anchors.verticalCenter: parent.verticalCenter; width: 84 * card.u
                                            text: row.name || ""; font.pixelSize: 11 * card.u; font.weight: on ? Font.Bold : Font.Normal
                                        }
                                        Item {
                                            anchors.left: parent.left; anchors.leftMargin: 112 * card.u
                                            anchors.right: parent.right; anchors.rightMargin: 52 * card.u
                                            anchors.verticalCenter: parent.verticalCenter; height: 7 * card.u
                                            Rectangle { anchors.fill: parent; radius: height / 2; color: card.trackColor }
                                            Rectangle {
                                                width: parent.width * Math.max(0.05, Math.min(1,
                                                    row.unit === "left" ? ((Number(row.today) || 0) / 100) : ((Number(row.today) || 0) / ai.peak)))
                                                height: parent.height; radius: height / 2
                                                color: on ? ai.quotaColor(row) : Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.42)
                                            }
                                        }
                                        Label {
                                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: 52 * card.u
                                            horizontalAlignment: Text.AlignRight
                                            text: row.unit === "left" ? ai.pct(row.today) : (row.todayLabel || "0")
                                            color: on ? card.ink : card.secondary; font.pixelSize: 10.5 * card.u
                                            font.weight: on ? Font.Bold : Font.Normal; font.features: { "tnum": 1 }
                                        }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ai.pick(row.id || "") }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // =====================================================================================
    // GITHUB — Material You Contribution Tray, Streak Pill & Stat Pods
    // =====================================================================================
    Loader {
        anchors.fill: parent
        active: card.kind === "github"
        sourceComponent: Component {
            Item {
                id: gh
                visible: card.kind === "github"
                anchors.fill: parent; anchors.margins: card.pad
                readonly property var ghData: (card.readings && card.readings.github) ? card.readings.github : ({})
                readonly property var weeks: ghData.weeks || []
                readonly property bool loading: !ghData.ok && !(ghData.error || "") && !(ghData.fetchedAt || "")
                function cell(level) {
                    var n = Number(level) || 0;
                    if (n <= 0) return card.trackColor;
                    if (n === 1) return Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.30);
                    if (n === 2) return Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.52);
                    if (n === 3) return Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.76);
                    return card.accent;
                }
                ColumnLayout {
                    anchors.fill: parent; spacing: 8 * card.u
                    RowLayout {
                        Layout.fillWidth: true
                        Header { icon: "commit"; text: ghData.ok ? ("@" + (ghData.login || "github")) : "GitHub" }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            implicitWidth: stRow.implicitWidth + 14 * card.u; implicitHeight: 22 * card.u; radius: height / 2
                            color: ghData.ok && (ghData.streak || 0) > 0 ? card.primaryContainer : card.wellFill
                            Row {
                                id: stRow; anchors.centerIn: parent; spacing: 4 * card.u
                                Symbol {
                                    visible: !!ghData.ok && (ghData.streak || 0) > 0
                                    text: "local_fire_department"; font.pixelSize: 13 * card.u
                                    color: card.accent; anchors.verticalCenter: parent.verticalCenter
                                }
                                Label {
                                    text: ghData.ok ? ((ghData.streak || 0) + "d") : (gh.loading ? "Syncing…" : "Offline")
                                    font.pixelSize: 10.5 * card.u; font.weight: Font.Bold
                                    color: ghData.ok ? card.containerInk : card.secondary
                                    font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }
                    }
                    // Heatmap recessed inside a tonal well
                    Rectangle {
                        visible: card.cls !== "s" && gh.weeks.length > 0
                        Layout.fillWidth: true
                        Layout.fillHeight: card.cls === "m"
                        Layout.preferredHeight: card.cls === "l" ? 132 * card.u : 68 * card.u
                        radius: 14 * card.u; color: card.wellFill; clip: true
                        Row {
                            anchors.centerIn: parent; spacing: (card.cls === "l" ? 3 : 2.5) * card.u
                            Repeater {
                                model: !parent.visible ? 0 : gh.weeks
                                delegate: Column {
                                    required property var modelData
                                    spacing: (card.cls === "l" ? 3 : 2.2) * card.u
                                    Repeater {
                                        model: !parent.visible ? 0 : modelData
                                        delegate: Rectangle {
                                            required property var modelData
                                            width: (card.cls === "l" ? 13 : 6.4) * card.u; height: width
                                            radius: Math.max(1.8 * card.u, width * 0.28)
                                            color: gh.cell(modelData.level)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Item { visible: card.cls === "s"; Layout.fillHeight: true }
                    // Stat pods
                    RowLayout {
                        Layout.fillWidth: true; spacing: 7 * card.u
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: (card.cls === "s" ? 68 : 42) * card.u
                            radius: 14 * card.u; color: card.cls === "s" ? card.primaryContainer : card.wellFill
                            Column {
                                anchors.left: parent.left; anchors.leftMargin: 10 * card.u; anchors.verticalCenter: parent.verticalCenter; spacing: -1 * card.u
                                Label {
                                    text: String(ghData.today || 0)
                                    font.pixelSize: (card.cls === "s" ? 32 : 17.5) * card.u; font.weight: Font.Bold
                                    color: card.cls === "s" ? card.containerInk : card.ink; font.features: { "tnum": 1 }
                                }
                                Label { text: "Today"; font.pixelSize: 9.5 * card.u; color: card.secondary }
                            }
                        }
                        Rectangle {
                            visible: card.cls !== "s"
                            Layout.fillWidth: true; Layout.preferredHeight: 42 * card.u
                            radius: 14 * card.u; color: card.wellFill
                            Column {
                                anchors.left: parent.left; anchors.leftMargin: 10 * card.u; anchors.verticalCenter: parent.verticalCenter; spacing: -1 * card.u
                                Label { text: String(ghData.year || 0); font.pixelSize: 17.5 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 } }
                                Label { text: "This year"; font.pixelSize: 9.5 * card.u; color: card.secondary }
                            }
                        }
                        Rectangle {
                            visible: card.cls === "l" && (ghData.repos || []).length > 0
                            Layout.fillWidth: true; Layout.preferredHeight: 42 * card.u
                            radius: 14 * card.u; color: card.wellFill
                            Column {
                                anchors.left: parent.left; anchors.leftMargin: 10 * card.u; anchors.verticalCenter: parent.verticalCenter; spacing: -1 * card.u
                                Label {
                                    text: {
                                        var repos = ghData.repos || [], bad = 0;
                                        for (var i = 0; i < repos.length; i++) if (repos[i].ci === "fail") bad++;
                                        return bad ? (bad + " fail") : (repos.length + " ok");
                                    }
                                    font.pixelSize: 16.5 * card.u; font.weight: Font.Bold
                                    color: {
                                        var repos = ghData.repos || [];
                                        for (var i = 0; i < repos.length; i++) if (repos[i].ci === "fail") return card.crit;
                                        return card.ok;
                                    }
                                }
                                Label { text: "CI status"; font.pixelSize: 9.5 * card.u; color: card.secondary }
                            }
                        }
                    }
                    // Large: watched repositories list or recent weekly activity spark bars
                    Rectangle {
                        visible: card.cls === "l" && !!ghData.ok && ((ghData.repos || []).length > 0 || gh.weeks.length > 0)
                        Layout.fillWidth: true; Layout.fillHeight: true
                        radius: 16 * card.u; color: card.wellFill
                        // Watched repos when configured
                        Column {
                            visible: (ghData.repos || []).length > 0
                            anchors.fill: parent; anchors.margins: 10 * card.u; spacing: 6 * card.u
                            Label { text: "Watched repositories"; color: card.secondary; font.pixelSize: 10 * card.u; font.weight: Font.DemiBold }
                            Repeater {
                                model: !parent.visible ? 0 : (ghData.repos || []).slice(0, 3)
                                delegate: Rectangle {
                                    required property var modelData
                                    width: parent.width; height: 26 * card.u; radius: 10 * card.u; color: card.podFill
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 9 * card.u; anchors.rightMargin: 9 * card.u; spacing: 7 * card.u
                                        Rectangle {
                                            implicitWidth: 7 * card.u; implicitHeight: 7 * card.u; radius: 4 * card.u
                                            color: modelData.ci === "ok" ? card.ok : (modelData.ci === "fail" ? card.crit : (modelData.ci === "running" ? card.warn : card.secondary))
                                        }
                                        Label {
                                            Layout.fillWidth: true; text: modelData.repo || "Repository"
                                            font.pixelSize: 11 * card.u; font.weight: Font.Medium; elide: Text.ElideMiddle
                                        }
                                        Label {
                                            visible: modelData.prs !== undefined
                                            text: (modelData.prs || 0) + " PR"
                                            color: card.secondary; font.pixelSize: 10 * card.u; font.features: { "tnum": 1 }
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent; enabled: !!(modelData.url)
                                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: if (modelData.url) Quickshell.execDetached(["xdg-open", modelData.url])
                                    }
                                }
                            }
                        }
                        // Fallback: recent 10-week momentum bars derived directly from contribution grid
                        ColumnLayout {
                            visible: (ghData.repos || []).length === 0 && gh.weeks.length > 0
                            anchors.fill: parent; anchors.margins: 10 * card.u; spacing: 6 * card.u
                            Label { text: "Weekly rhythm"; color: card.secondary; font.pixelSize: 10 * card.u; font.weight: Font.DemiBold }
                            RowLayout {
                                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 5 * card.u
                                readonly property var totals: {
                                    var w = gh.weeks.slice(-10), out = [];
                                    for (var i = 0; i < w.length; i++) {
                                        var s = 0;
                                        for (var j = 0; j < w[i].length; j++) s += (Number(w[i][j].level) || 0);
                                        out.push(s);
                                    }
                                    return out;
                                }
                                readonly property real peakW: {
                                    var m = 1;
                                    for (var i = 0; i < totals.length; i++) m = Math.max(m, totals[i]);
                                    return m;
                                }
                                Repeater {
                                    model: !parent.visible ? 0 : parent.totals.length
                                    delegate: Item {
                                        required property int index
                                        readonly property real frac: (parent.totals[index] || 0) / parent.peakW
                                        Layout.fillWidth: true; Layout.fillHeight: true
                                        Rectangle {
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                            height: Math.max(5 * card.u, parent.height * parent.frac)
                                            radius: 6 * card.u
                                            color: index === parent.parent.totals.length - 1 ? card.accent : Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.32 + 0.45 * parent.frac)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Label {
                        visible: !ghData.ok
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        text: ghData.error || (gh.loading ? "Syncing GitHub activity…" : "Sign in with gh auth login")
                        font.pixelSize: 10.5 * card.u; color: card.secondary
                    }
                }
            }
        }
    }

    // =====================================================================================
    // POMODORO — Material You Expressive Focus Ring & Cycle Dots
    // =====================================================================================
    Loader {
        anchors.fill: parent
        active: card.kind === "pomodoro"
        sourceComponent: Component {
            Item {
                id: pomoRoot
                visible: card.kind === "pomodoro"
                anchors.fill: parent; anchors.margins: card.pad
                readonly property var t: (card.readings && card.readings.timer) ? card.readings.timer : ({})
                readonly property bool on: !!t.running
                readonly property bool isBreak: t.phase === "break" || t.phase === "long"
                readonly property color ringTone: isBreak ? card.ok : card.accent
                readonly property real share: t.total > 0 ? Math.max(0, Math.min(1, t.remain / t.total)) : (on ? 0 : 1)
                readonly property int doneRounds: Number(t.done) || 0

                // Small & Large: centered vertical stack; Medium: expressive side-by-side layout
                RowLayout {
                    visible: card.cls === "m"
                    anchors.fill: parent; spacing: 14 * card.u
                    Item {
                        id: mRing
                        Layout.preferredWidth: 118 * card.u; Layout.preferredHeight: 118 * card.u
                        Layout.alignment: Qt.AlignVCenter
                        Rectangle {
                            anchors.centerIn: parent; width: parent.width - 20 * card.u; height: width; radius: width / 2
                            color: card.wellFill
                        }
                        Shape {
                            anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: card.trackColor; strokeWidth: 9 * card.u; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                PathAngleArc {
                                    centerX: mRing.width / 2; centerY: mRing.height / 2
                                    radiusX: mRing.width / 2 - 5 * card.u; radiusY: radiusX; startAngle: 0; sweepAngle: 360
                                }
                            }
                            ShapePath {
                                strokeColor: pomoRoot.ringTone; strokeWidth: 9 * card.u; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                PathAngleArc {
                                    centerX: mRing.width / 2; centerY: mRing.height / 2
                                    radiusX: mRing.width / 2 - 5 * card.u; radiusY: radiusX
                                    startAngle: -90; sweepAngle: 360 * pomoRoot.share
                                }
                            }
                        }
                        Label {
                            anchors.centerIn: parent
                            text: pomoRoot.on ? (pomoRoot.t.text || "") : "25:00"
                            font.pixelSize: 24 * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 }
                        }
                    }
                    Column {
                        Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 7 * card.u
                        Header {
                            icon: pomoRoot.isBreak ? "self_improvement" : "timer"
                            text: pomoRoot.on ? (pomoRoot.t.pomo ? (pomoRoot.t.phase === "focus" ? "Focus" : (pomoRoot.t.phase === "long" ? "Long break" : "Break")) : "Timer") : "Pomodoro"
                            tint: pomoRoot.ringTone
                        }
                        Label {
                            text: pomoRoot.on ? "Stay in the flow" : "Ready for a focus block"
                            font.pixelSize: 13 * card.u; font.weight: Font.DemiBold; width: parent.width
                        }
                        // 4-dot cycle progress strip
                        Row {
                            spacing: 6 * card.u
                            Repeater {
                                model: !parent.visible ? 0 : 4
                                delegate: Rectangle {
                                    required property int index
                                    readonly property bool filled: index < (pomoRoot.doneRounds % 4)
                                    readonly property bool current: pomoRoot.on && index === (pomoRoot.doneRounds % 4)
                                    width: current ? 20 * card.u : 9 * card.u; height: 9 * card.u; radius: height / 2
                                    color: (filled || current) ? pomoRoot.ringTone : card.trackColor
                                }
                            }
                        }
                        Label {
                            text: "Session " + (pomoRoot.doneRounds + 1)
                            color: card.secondary; font.pixelSize: 10.5 * card.u; font.features: { "tnum": 1 }
                        }
                    }
                }

                // Small & Large
                Column {
                    visible: card.cls !== "m"
                    anchors.centerIn: parent; spacing: (card.cls === "l" ? 14 : 8) * card.u; width: parent.width
                    Item {
                        id: pRing
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(parent.width, (card.cls === "l" ? 176 : 102) * card.u); height: width
                        Rectangle {
                            anchors.centerIn: parent; width: parent.width - (card.cls === "l" ? 26 : 18) * card.u
                            height: width; radius: width / 2; color: card.wellFill
                        }
                        Shape {
                            anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: card.trackColor; strokeWidth: (card.cls === "l" ? 12 : 9) * card.u
                                fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                PathAngleArc {
                                    centerX: pRing.width / 2; centerY: pRing.height / 2
                                    radiusX: pRing.width / 2 - 7 * card.u; radiusY: radiusX; startAngle: 0; sweepAngle: 360
                                }
                            }
                            ShapePath {
                                strokeColor: pomoRoot.ringTone; strokeWidth: (card.cls === "l" ? 12 : 9) * card.u
                                fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                PathAngleArc {
                                    centerX: pRing.width / 2; centerY: pRing.height / 2
                                    radiusX: pRing.width / 2 - 7 * card.u; radiusY: radiusX
                                    startAngle: -90; sweepAngle: 360 * pomoRoot.share
                                }
                            }
                        }
                        Column {
                            anchors.centerIn: parent; spacing: 0
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: pomoRoot.on ? (pomoRoot.t.text || "") : "25:00"
                                font.pixelSize: (card.cls === "l" ? 36 : 21) * card.u; font.weight: Font.Bold; font.features: { "tnum": 1 }
                            }
                            Label {
                                visible: card.cls === "l"
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "Session " + (pomoRoot.doneRounds + 1)
                                color: card.secondary; font.pixelSize: 11 * card.u
                            }
                        }
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: phL.implicitWidth + 18 * card.u; height: 22 * card.u; radius: height / 2
                        color: card.pillBg
                        Label {
                            id: phL; anchors.centerIn: parent
                            text: pomoRoot.on ? (pomoRoot.t.pomo ? (pomoRoot.t.phase === "focus" ? "Focus" : (pomoRoot.t.phase === "long" ? "Long break" : "Break")) : "Timer") : "Pomodoro"
                            font.pixelSize: 10.5 * card.u; font.weight: Font.DemiBold; color: pomoRoot.ringTone
                        }
                    }
                    Row {
                        visible: card.cls === "l"
                        anchors.horizontalCenter: parent.horizontalCenter; spacing: 7 * card.u
                        Repeater {
                            model: !parent.visible ? 0 : 4
                            delegate: Rectangle {
                                required property int index
                                readonly property bool filled: index < (pomoRoot.doneRounds % 4)
                                readonly property bool current: pomoRoot.on && index === (pomoRoot.doneRounds % 4)
                                width: current ? 24 * card.u : 10 * card.u; height: 10 * card.u; radius: height / 2
                                color: (filled || current) ? pomoRoot.ringTone : card.trackColor
                            }
                        }
                    }
                }
            }
        }
    }

    // =====================================================================================
    // CLIPBOARD — Material You Tonal Clip Cards
    // =====================================================================================
    Loader {
        anchors.fill: parent
        active: card.kind === "clipboard"
        sourceComponent: Component {
            Item {
                visible: card.kind === "clipboard"
                anchors.fill: parent; anchors.margins: card.pad
                readonly property var clips: (card.readings && card.readings.clips) ? card.readings.clips : []
                Column {
                    anchors.fill: parent; spacing: 7 * card.u
                    RowLayout {
                        width: parent.width
                        Header { icon: "content_paste"; text: "Clipboard" }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            implicitWidth: Math.max(22 * card.u, clCnt.implicitWidth + 12 * card.u)
                            implicitHeight: 22 * card.u; radius: height / 2; color: card.wellFill
                            Label {
                                id: clCnt; anchors.centerIn: parent; text: String(clips.length)
                                font.pixelSize: 10 * card.u; font.weight: Font.Bold; color: card.secondary; font.features: { "tnum": 1 }
                            }
                        }
                    }
                    Repeater {
                        model: !parent.visible ? 0 : clips.slice(0, card.cls === "l" ? 7 : (card.cls === "m" ? 3 : 2))
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            width: parent.width; height: (card.cls === "s" ? 44 : 34) * card.u
                            radius: 13 * card.u; color: index === 0 ? card.pillBg : card.wellFill
                            Row {
                                anchors.fill: parent; anchors.margins: 6 * card.u; spacing: 7 * card.u
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 22 * card.u; height: width; radius: 8 * card.u
                                    color: modelData.ocr ? card.seaWash : card.podFill
                                    Symbol {
                                        anchors.centerIn: parent
                                        text: modelData.ocr ? "document_scanner" : (modelData.img ? "image" : "notes")
                                        font.pixelSize: 13 * card.u
                                        color: modelData.ocr ? card.seaTone : (index === 0 ? card.accent : card.secondary)
                                    }
                                }
                                Label {
                                    width: parent.width - 30 * card.u
                                    text: modelData.text || ""
                                    font.pixelSize: 11 * card.u; font.weight: index === 0 ? Font.DemiBold : Font.Normal
                                    wrapMode: card.cls === "s" ? Text.WordWrap : Text.NoWrap
                                    maximumLineCount: card.cls === "s" ? 2 : 1
                                    elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }
                    }
                    Rectangle {
                        visible: clips.length === 0
                        width: parent.width; height: 48 * card.u; radius: 14 * card.u; color: card.wellFill
                        Label { anchors.centerIn: parent; text: "History is empty"; font.pixelSize: 11 * card.u; color: card.secondary }
                    }
                }
            }
        }
    }

    // =====================================================================================
    // TIDE POOL — Sea-Shell's Signature Living Rock Pool (Tok v2 Coastal Telemetry Basin)
    // Water level = Battery · Wave chop & sea state = CPU load · Fish speed = Network
    // Bubbles = Notifications/Bottles · Hermit crab = Privacy (tucks in when mic/cam live).
    // Click opens the dashboard.
    // =====================================================================================
    Loader {
        anchors.fill: parent
        active: card.kind === "tide"
        sourceComponent: Component {
            Item {
                id: pool
                visible: card.kind === "tide"
                anchors.fill: parent
                readonly property var r: card.readings || ({})
                readonly property real batPctNum: (r.batPct !== undefined && r.batPct !== null) ? Number(r.batPct) : 100
                readonly property real bat: Math.max(0.16, Math.min(1, pool.batPctNum / 100))
                readonly property real cpuPctNum: Math.max(0, Math.min(100, Number(r.cpu) || 0))
                readonly property real cpu: pool.cpuPctNum / 100
                readonly property real netBps: (Number(r.netRx) || 0) + (Number(r.netTx) || 0)
                readonly property real net: Math.max(0, Math.min(1, pool.netBps / 500000))
                readonly property int bubbles: Math.min(10, (Number(r.noteCount) || 0) + (Number(r.bottles) || 0))
                readonly property bool hide: !!r.privacy
                readonly property string seaState: pool.cpuPctNum >= 75 ? "High CPU" : (pool.cpuPctNum >= 40 ? "Active" : "Calm")
                readonly property color stateTone: pool.cpuPctNum >= 75 ? card.crit : (pool.cpuPctNum >= 40 ? card.warn : card.ok)
                function fmtNet(b) {
                    if (b < 1024) return "Idle";
                    if (b < 1048576) return Math.round(b / 1024) + "K/s";
                    return (b / 1048576).toFixed(1) + "M/s";
                }
                property real t: 0
                property var fish: []
                property var foam: []

                Component.onCompleted: {
                    var f = [], n = card.cls === "s" ? 2 : (card.cls === "l" ? 5 : 3);
                    for (var i = 0; i < n; i++)
                        f.push({ x: 0.16 + Math.random() * 0.68, y: 0.44 + Math.random() * 0.28,
                                 s: 0.78 + Math.random() * 0.44, dir: Math.random() > 0.5 ? 1 : -1, phase: Math.random() * 6.28 });
                    pool.fish = f;
                    var b = [];
                    for (var j = 0; j < 10; j++)
                        b.push({ x: 0.16 + Math.random() * 0.68, y: 0.95, life: Math.random() });
                    pool.foam = b;
                }

                Timer {
                    interval: card.reducedMotion ? 220 : 25
                    repeat: true
                    running: card.active && card.visible && card.kind === "tide"
                    onTriggered: {
                        pool.t += 0.036 + pool.cpu * 0.072;
                        var f = pool.fish, speed = 0.0020 + pool.net * 0.0095;
                        for (var i = 0; i < f.length; i++) {
                            f[i].x += f[i].dir * speed * f[i].s;
                            f[i].y = 0.44 + 0.065 * Math.sin(pool.t * 1.3 + f[i].phase) + pool.cpu * 0.03 * Math.sin(pool.t * 2.8 + i);
                            if (f[i].x > 0.89) { f[i].x = 0.89; f[i].dir = -1; }
                            if (f[i].x < 0.11) { f[i].x = 0.11; f[i].dir = 1; }
                        }
                        var b = pool.foam, n = pool.bubbles;
                        for (var j = 0; j < b.length; j++) {
                            if (j >= n) { b[j].y = 1.25; continue; }
                            b[j].y -= 0.0085 + pool.cpu * 0.008;
                            b[j].x += 0.0014 * Math.sin(pool.t * 2.1 + j);
                            if (b[j].y < (1 - pool.bat * 0.72) + 0.06) {
                                b[j].y = 0.88 + Math.random() * 0.08;
                                b[j].x = 0.16 + Math.random() * 0.68;
                            }
                        }
                        poolCanvas.requestPaint();
                    }
                }

                Canvas {
                    id: poolCanvas
                    anchors.fill: parent
                    onPaint: {
                        var ctx = getContext("2d");
                        var w = width, h = height;
                        ctx.clearRect(0, 0, w, h);
                        if (w <= 6 || h <= 6) return;

                        function roundRectPath(x, y, rw, rh, rad) {
                            var r = Math.min(rad, rw * 0.5, rh * 0.5);
                            ctx.beginPath();
                            ctx.moveTo(x + r, y);
                            ctx.lineTo(x + rw - r, y); ctx.quadraticCurveTo(x + rw, y, x + rw, y + r);
                            ctx.lineTo(x + rw, y + rh - r); ctx.quadraticCurveTo(x + rw, y + rh, x + rw - r, y + rh);
                            ctx.lineTo(x + r, y + rh); ctx.quadraticCurveTo(x, y + rh, x, y + rh - r);
                            ctx.lineTo(x, y + r); ctx.quadraticCurveTo(x, y, x + r, y);
                            ctx.closePath();
                        }

                        // Edge-to-edge concentric clipping (no chunky white rim!)
                        var rr = Math.max(12, card.radius);
                        roundRectPath(0, 0, w, h, rr);
                        ctx.save();
                        ctx.clip();

                        // Atmospheric sky / air wash above waterline (transparent on Clear mode)
                        if (card.fill > 0.05) {
                            var skyG = ctx.createLinearGradient(0, 0, 0, h * 0.65);
                            skyG.addColorStop(0, Qt.rgba(card.surfLow.r, card.surfLow.g, card.surfLow.b, 0.50 * card.fill));
                            skyG.addColorStop(1, Qt.rgba(card.primaryContainer.r, card.primaryContainer.g, card.primaryContainer.b, 0.35 * card.fill));
                            ctx.fillStyle = skyG;
                            ctx.fillRect(0, 0, w, h);
                        }

                        // Water level maps battery 15%..100% into a pleasing visual band (always leaves room for top header)
                        var topFloor = card.cls === "s" ? h * 0.24 : h * 0.28;
                        var botFloor = card.cls === "s" ? h * 0.78 : h * 0.68;
                        var waterTop = botFloor - (botFloor - topFloor) * pool.bat;
                        var amp = (2.6 + pool.cpu * 9.5) * card.u;
                        var isHot = pool.cpuPctNum >= 75;

                        // Back ocean swell (seaTone harmony)
                        ctx.beginPath();
                        ctx.moveTo(0, h);
                        ctx.lineTo(0, waterTop - 4 * card.u);
                        for (var x0 = 0; x0 <= w; x0 += 5) {
                            var wy0 = waterTop - 4 * card.u + Math.sin(pool.t * 1.6 + x0 * 0.032 + 2.0) * amp * 0.85;
                            ctx.lineTo(x0, wy0);
                        }
                        ctx.lineTo(w, h); ctx.closePath();
                        ctx.fillStyle = isHot
                            ? Qt.rgba(card.warn.r, card.warn.g, card.warn.b, 0.24)
                            : Qt.rgba(card.seaTone.r, card.seaTone.g, card.seaTone.b, 0.30);
                        ctx.fill();

                        // Front primary swell body
                        ctx.beginPath();
                        ctx.moveTo(0, h);
                        var firstY = waterTop + Math.sin(pool.t * 2.1) * amp;
                        ctx.lineTo(0, firstY);
                        for (var x = 0; x <= w; x += 5) {
                            var wy = waterTop + Math.sin(pool.t * 2.1 + x * 0.040) * amp
                                   + Math.sin(pool.t * 3.5 + x * 0.085) * amp * 0.28;
                            ctx.lineTo(x, wy);
                        }
                        ctx.lineTo(w, h); ctx.closePath();
                        var wg = ctx.createLinearGradient(0, waterTop, 0, h);
                        if (isHot) {
                            wg.addColorStop(0, Qt.rgba(card.warn.r, card.warn.g, card.warn.b, 0.46));
                            wg.addColorStop(0.55, Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.60));
                            wg.addColorStop(1, Qt.rgba(card.accent.r * 0.38, card.accent.g * 0.48, card.accent.b * 0.76, 0.88));
                        } else {
                            wg.addColorStop(0, Qt.rgba(card.seaTone.r, card.seaTone.g, card.seaTone.b, 0.46));
                            wg.addColorStop(0.55, Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.62));
                            wg.addColorStop(1, Qt.rgba(card.accent.r * 0.34, card.accent.g * 0.50, card.accent.b * 0.78, 0.88));
                        }
                        ctx.fillStyle = wg;
                        ctx.fill();

                        // Crisp seafoam crest highlight along the front wave
                        ctx.beginPath();
                        for (var xc = 0; xc <= w; xc += 5) {
                            var wyc = waterTop + Math.sin(pool.t * 2.1 + xc * 0.040) * amp
                                    + Math.sin(pool.t * 3.5 + xc * 0.085) * amp * 0.28;
                            if (xc === 0) ctx.moveTo(xc, wyc);
                            else ctx.lineTo(xc, wyc);
                        }
                        ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.44);
                        ctx.lineWidth = 1.6 * card.u;
                        ctx.stroke();

                        // Soft underwater caustic light rays
                        for (var rIdx = 0; rIdx < 3; rIdx++) {
                            var rx = w * (0.20 + rIdx * 0.28) + Math.sin(pool.t * 0.6 + rIdx * 1.7) * 8 * card.u;
                            var rayG = ctx.createLinearGradient(rx, waterTop, rx + 18 * card.u, h);
                            rayG.addColorStop(0, Qt.rgba(1, 1, 1, 0.11));
                            rayG.addColorStop(1, Qt.rgba(1, 1, 1, 0.0));
                            ctx.fillStyle = rayG;
                            ctx.beginPath();
                            ctx.moveTo(rx - 8 * card.u, waterTop);
                            ctx.lineTo(rx + 12 * card.u, waterTop);
                            ctx.lineTo(rx + 36 * card.u, h);
                            ctx.lineTo(rx + 4 * card.u, h);
                            ctx.closePath();
                            ctx.fill();
                        }

                        // Swaying seagrass fronds along seabed (sway intensity responds to CPU chop)
                        var kelpSpots = card.cls === "s" ? [0.16, 0.84] : [0.12, 0.22, 0.84, 0.91];
                        ctx.strokeStyle = Qt.rgba(card.seaTone.r, card.seaTone.g, card.seaTone.b, 0.42);
                        ctx.lineWidth = 2.4 * card.u;
                        ctx.lineCap = "round";
                        for (var k = 0; k < kelpSpots.length; k++) {
                            var kx = w * kelpSpots[k];
                            var kh = (18 + (k % 2) * 10) * card.u;
                            var sway = Math.sin(pool.t * (1.2 + pool.cpu * 2.0) + k * 1.5) * (5 + pool.cpu * 7) * card.u;
                            ctx.beginPath();
                            ctx.moveTo(kx, h);
                            ctx.quadraticCurveTo(kx + sway * 0.6, h - kh * 0.55, kx + sway, h - kh);
                            ctx.stroke();
                        }

                        // Layered sandy seabed
                        ctx.fillStyle = Qt.rgba(card.warn.r, card.warn.g, card.warn.b, 0.16);
                        ctx.beginPath();
                        ctx.ellipse(w * 0.5, h + 6 * card.u, w * 0.72, 18 * card.u, 0, 0, Math.PI * 2);
                        ctx.fill();

                        // Stylized coastal fish (speed & glow reflect Network throughput)
                        var fishAlpha = 0.78 + pool.net * 0.20;
                        for (var i = 0; i < pool.fish.length; i++) {
                            var f = pool.fish[i];
                            var fx = f.x * w;
                            var fy = waterTop + (h - waterTop) * (0.22 + (f.y - 0.36) * 0.95);
                            if (fy < waterTop + 10 * card.u || fy > h - 18 * card.u) continue;
                            var fs = (4.8 + 3.2 * f.s) * card.u;
                            var wag = Math.sin(pool.t * (3.2 + pool.net * 5.0) + f.phase) * fs * 0.28;
                            ctx.save();
                            ctx.translate(fx, fy);
                            if (f.dir < 0) ctx.scale(-1, 1);

                            // Smooth fish silhouette
                            ctx.fillStyle = Qt.rgba(1, 1, 1, fishAlpha);
                            ctx.beginPath();
                            ctx.moveTo(fs * 1.15, 0);
                            ctx.quadraticCurveTo(fs * 0.2, -fs * 0.62, -fs * 0.85, 0);
                            ctx.quadraticCurveTo(fs * 0.2, fs * 0.62, fs * 1.15, 0);
                            ctx.closePath();
                            ctx.fill();

                            // Forked tail with gentle wag
                            ctx.beginPath();
                            ctx.moveTo(-fs * 0.72, 0);
                            ctx.lineTo(-fs * 1.48, -fs * 0.54 + wag);
                            ctx.lineTo(-fs * 1.24, wag * 0.5);
                            ctx.lineTo(-fs * 1.48, fs * 0.54 + wag);
                            ctx.closePath();
                            ctx.fill();

                            // Tiny dark eye dot
                            ctx.fillStyle = Qt.rgba(0.08, 0.12, 0.20, 0.85);
                            ctx.beginPath();
                            ctx.arc(fs * 0.58, -fs * 0.10, Math.max(1.1, fs * 0.13), 0, Math.PI * 2);
                            ctx.fill();
                            ctx.restore();
                        }

                        // Glossy bubbles (unread notifications & bottles)
                        for (var j = 0; j < pool.foam.length && j < pool.bubbles; j++) {
                            var b = pool.foam[j];
                            var bx = b.x * w;
                            var by = b.y * h;
                            if (by < waterTop + 6 * card.u) continue;
                            var br = (2.4 + (j % 3) * 1.1) * card.u;
                            ctx.fillStyle = Qt.rgba(1, 1, 1, 0.22);
                            ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.72);
                            ctx.lineWidth = 1.1 * card.u;
                            ctx.beginPath(); ctx.arc(bx, by, br, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
                            // Tiny glint
                            ctx.fillStyle = Qt.rgba(1, 1, 1, 0.90);
                            ctx.beginPath(); ctx.arc(bx - br * 0.32, by - br * 0.32, br * 0.24, 0, Math.PI * 2); ctx.fill();
                        }

                        // Stylized hermit crab on seabed (tucks into shell with privacy glow when mic/cam active)
                        var cx = w * 0.79;
                        var cy = h - (card.cls === "s" ? 12 : (card.cls === "l" ? 56 : 44)) * card.u;
                        if (cy > waterTop + 14 * card.u) {
                            // Spiral shell
                            ctx.fillStyle = pool.hide
                                ? Qt.rgba(card.crit.r, card.crit.g, card.crit.b, 0.85)
                                : Qt.rgba(card.warn.r, card.warn.g, card.warn.b, 0.92);
                            ctx.beginPath();
                            ctx.ellipse(cx - 7 * card.u, cy - 5 * card.u, 14 * card.u, 10 * card.u);
                            ctx.fill();
                            // Shell ridge arc
                            ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.36);
                            ctx.lineWidth = 1.2 * card.u;
                            ctx.beginPath();
                            ctx.arc(cx - 1 * card.u, cy, 4 * card.u, 0.4, 2.7);
                            ctx.stroke();
                            if (!pool.hide) {
                                // Peeking eyes & tiny front claw
                                ctx.fillStyle = Qt.rgba(card.crit.r, card.crit.g, card.crit.b, 0.88);
                                ctx.beginPath();
                                ctx.arc(cx + 8 * card.u, cy + 1 * card.u, 2.8 * card.u, 0, Math.PI * 2);
                                ctx.fill();
                                ctx.fillStyle = "#ffffff";
                                ctx.beginPath();
                                ctx.arc(cx + 6.5 * card.u, cy - 3.5 * card.u, 1.5 * card.u, 0, Math.PI * 2);
                                ctx.arc(cx + 9.2 * card.u, cy - 3.0 * card.u, 1.5 * card.u, 0, Math.PI * 2);
                                ctx.fill();
                            }
                        }

                        ctx.restore();
                    }
                }

                // ---- Top Header Row: Title Pill + Live Sea State Pill (explains CPU load at a glance) ----
                Item {
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 * card.u }
                    height: 24 * card.u
                    Header {
                        visible: card.cls !== "s"
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        icon: "waves"; text: "Tide pool"
                        pillColor: Qt.rgba(card.surface.r, card.surface.g, card.surface.b, 0.80)
                    }
                    // Sea state badge (Calm / Active / High CPU)
                    Rectangle {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        width: stateRow.implicitWidth + 14 * card.u; height: 22 * card.u; radius: height / 2
                        color: pool.cpuPctNum >= 75
                            ? Qt.rgba(card.crit.r, card.crit.g, card.crit.b, 0.88)
                            : Qt.rgba(card.surface.r, card.surface.g, card.surface.b, 0.82)
                        Row {
                            id: stateRow; anchors.centerIn: parent; spacing: 5 * card.u
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 6 * card.u; height: 6 * card.u; radius: 3 * card.u
                                color: pool.cpuPctNum >= 75 ? "#ffffff" : pool.stateTone
                            }
                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                text: card.cls === "s" ? (Math.round(pool.cpuPctNum) + "%") : pool.seaState
                                font.pixelSize: 10 * card.u; font.weight: Font.DemiBold
                                color: pool.cpuPctNum >= 75 ? "#ffffff" : card.ink
                            }
                        }
                    }
                }

                // ---- Small size bottom badge (Bat % · Alerts/Privacy) ----
                Rectangle {
                    visible: card.cls === "s"
                    anchors { left: parent.left; bottom: parent.bottom; margins: 8 * card.u }
                    width: smStat.implicitWidth + 14 * card.u; height: 20 * card.u; radius: height / 2
                    color: Qt.rgba(card.surface.r, card.surface.g, card.surface.b, 0.84)
                    Label {
                        id: smStat; anchors.centerIn: parent
                        text: Math.round(pool.batPctNum) + "% bat" + (pool.hide ? " · Mic" : (pool.bubbles > 0 ? (" · " + pool.bubbles) : ""))
                        font.pixelSize: 9.5 * card.u; font.weight: Font.DemiBold; color: pool.hide ? card.crit : card.ink
                        font.features: ({ "tnum": 1 })
                    }
                }

                // ---- Medium & Large Glass Telemetry Dock (plain-English readings + visual metaphor) ----
                Rectangle {
                    visible: card.cls !== "s"
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 10 * card.u }
                    height: (card.cls === "l" ? 42 : 28) * card.u
                    radius: (card.cls === "l" ? 14 : 14) * card.u
                    color: Qt.rgba(card.surface.r, card.surface.g, card.surface.b, 0.84)

                    Row {
                        anchors { fill: parent; leftMargin: 8 * card.u; rightMargin: 8 * card.u }
                        readonly property var metrics: [
                            { ic: "water_drop",    sub: "Water · Bat",  val: Math.round(pool.batPctNum) + "%",  col: pool.batPctNum <= 20 ? card.crit : card.accent },
                            { ic: "waves",         sub: "Waves · CPU",  val: Math.round(pool.cpuPctNum) + "%",  col: pool.stateTone },
                            { ic: "swap_vert",     sub: "Fish · Net",   val: pool.fmtNet(pool.netBps),          col: card.accent },
                            { ic: pool.hide ? "mic" : "notifications",
                              sub: pool.hide ? "Crab · Live" : "Bubbles",
                              val: pool.hide ? "Mic/Cam" : (pool.bubbles > 0 ? (pool.bubbles + " new") : "Clear"),
                              col: pool.hide ? card.crit : (pool.bubbles > 0 ? card.warn : card.secondary) }
                        ]
                        Repeater {
                            model: !pool.visible ? 0 : (card.cls === "l" ? 4 : 3)
                            delegate: Item {
                                required property int index
                                readonly property var m: parent.metrics[index]
                                width: parent.width / (card.cls === "l" ? 4 : 3)
                                height: parent.height
                                Column {
                                    anchors.centerIn: parent; spacing: 1 * card.u
                                    Row {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        spacing: 4 * card.u
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: m.ic
                                            font.family: "Material Symbols Rounded"
                                            font.variableAxes: ({ "FILL": 0, "wght": 500 })
                                            font.pixelSize: 12 * card.u
                                            color: m.col
                                        }
                                        Label {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: card.cls === "l" ? m.val : (index === 0 ? (m.val + " Bat") : (index === 1 ? (m.val + " CPU") : m.val))
                                            font.pixelSize: 10.5 * card.u; font.weight: Font.Bold; color: card.ink
                                            font.features: ({ "tnum": 1 })
                                        }
                                    }
                                    Label {
                                        visible: card.cls === "l"
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: m.sub
                                        font.pixelSize: 9 * card.u; font.weight: Font.Medium; color: card.secondary
                                    }
                                }
                            }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: Quickshell.execDetached(["qs", "-c", "sea-shell", "ipc", "call", "dashboard", "toggle"])
                }
            }
        }
    }
}
