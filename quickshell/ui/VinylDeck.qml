// sea-shell — Hi-Fi Spinning Vinyl Deck (Super+Alt+Y)
//
// Rich turntable console wired to the active MPRIS player:
//  · Album sleeve peek tucked behind the platter + soft ambient art aura
//  · Grooved vinyl platter with radial live beat visualizer ticks & stroboscope dots
//  · 33⅓ / 45 RPM speed switch (changes real spin speed + glowing strobe LED)
//  · Articulated S-curve tonearm with counterweight & glowing stylus tip
//  · Animated squiggly Material You seek bar + scroll-on-record scrubbing (±5s)
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

Scope {
    id: deck
    property bool shown: false
    property var player: null
    property bool rpm45: false
    property string deckMode: "vinyl"    // "vinyl" | "cassette"
    property string currentLyric: ""
    signal sfxPlay(string ev)
    signal shareCardRequested()

    readonly property bool playing: !!(deck.player && deck.player.isPlaying)
    readonly property string title: (deck.player && deck.player.trackTitle) ? ("" + deck.player.trackTitle) : "Nothing playing"
    readonly property string artist: (deck.player && deck.player.trackArtist) ? ("" + deck.player.trackArtist) : "Start music to spin the deck"
    readonly property string album: (deck.player && deck.player.trackAlbum) ? ("" + deck.player.trackAlbum) : ""
    readonly property string artUrl: (deck.player && deck.player.trackArtUrl) ? ("" + deck.player.trackArtUrl) : ""
    readonly property real posSec: (deck.player && deck.player.position) ? Number(deck.player.position) : 0
    readonly property real lenSec: (deck.player && deck.player.length) ? Math.max(1, Number(deck.player.length)) : 1
    readonly property real frac: Math.max(0, Math.min(1, deck.posSec / deck.lenSec))

    property string scrubFlash: ""
    Timer { id: scrubClear; interval: 900; repeat: false; onTriggered: deck.scrubFlash = "" }

    function open()   { deck.shown = true; deck.sfxPlay("open") }
    function close()  { if (!deck.shown) return; deck.shown = false; deck.sfxPlay("close") }
    function toggle() { deck.shown ? deck.close() : deck.open() }

    function fmt(sec) {
        var s = Math.max(0, Math.floor(sec));
        var m = Math.floor(s / 60), r = s % 60;
        return m + ":" + (r < 10 ? "0" : "") + r;
    }
    function scrubBy(deltaSec) {
        if (!deck.player || !deck.player.canSeek) return;
        try {
            deck.player.position = Math.max(0, Math.min(deck.lenSec, deck.posSec + deltaSec));
            deck.scrubFlash = deltaSec > 0 ? ("+" + deltaSec + "s »") : ("« " + deltaSec + "s");
            scrubClear.restart();
        } catch (e) {}
    }

    property real animPhase: 0
    Timer {
        interval: 45; running: deck.shown && deck.playing && !Tok.reducedMotion; repeat: true
        onTriggered: {
            deck.animPhase += deck.rpm45 ? 0.34 : 0.24;
            vizCanvas.requestPaint();
            waveSeek.requestPaint();
        }
    }
    Timer {
        interval: 500; running: deck.shown && deck.playing; repeat: true
        onTriggered: { try { if (deck.player) deck.player.positionChanged(); } catch (e) {} }
    }

    SurfaceMotion { id: motion; opened: deck.shown; reduced: Tok.reducedMotion }

    PanelWindow {
        id: vWin
        readonly property real ui: Tok.uiFor(vWin.screen)
        readonly property bool live: deck.shown || motion.presenting
        visible: live
        anchors { top: true; left: true; bottom: true; right: true }
        implicitWidth: 1; implicitHeight: 1
        mask: live ? allIn : noIn
        Region { id: noIn }
        Region { id: allIn; item: vWin.contentItem }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:vinyl"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: deck.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        Binding { target: vWin.contentItem; property: "scale"; value: vWin.ui }

        Rectangle {
            anchors.centerIn: parent
            width: vWin.width / vWin.ui; height: vWin.height / vWin.ui
            color: Qt.rgba(0, 0, 0, Tok.light ? 0.28 : 0.50)
            opacity: motion.progress
            MouseArea { anchors.fill: parent; onClicked: deck.close() }

            Item {
                focus: deck.shown
                Keys.onEscapePressed: deck.close()
                Keys.onSpacePressed: if (deck.player) { deck.player.togglePlaying(); deck.sfxPlay("click") }
                Keys.onLeftPressed: deck.scrubBy(-5)
                Keys.onRightPressed: deck.scrubBy(5)
            }

            Glass {
                sheet: true
                anchors.centerIn: parent
                width: 650
                height: 336
                radius: 28
                scale: 0.94 + 0.06 * motion.progress
                MouseArea { anchors.fill: parent }

                // Soft ambient artwork aura inside the plinth
                ClippingRectangle {
                    anchors.fill: parent; radius: 28; color: "transparent"
                    Image {
                        anchors.fill: parent
                        visible: deck.artUrl.length > 0
                        source: deck.artUrl
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 32; sourceSize.height: 32
                        opacity: Tok.light ? 0.14 : 0.18
                    }
                    // Subtle warm metallic top specular
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; top: parent.top }
                        height: 1; color: Qt.rgba(1, 1, 1, Tok.light ? 0.6 : 0.14)
                    }
                }

                RowLayout {
                    anchors { fill: parent; margins: 22 }
                    spacing: 22

                    // ---- Hi-Fi Turntable Plinth + Sleeve Peek + Radial Viz + Platter + S-Tonearm ----
                    Item {
                        Layout.preferredWidth: 298
                        Layout.preferredHeight: 292

                        // Recessed turntable deck well
                        Rectangle {
                            anchors.fill: parent; radius: 22
                            color: Tok.light ? Qt.tint(Tok.sunken, Tok.alpha(Tok.accent, 0.06)) : "#10131a"
                            border.width: 1; border.color: Tok.rule
                        }

                        // Album Sleeve Peek (Vinyl mode only)
                        ClippingRectangle {
                            visible: deck.deckMode === "vinyl"
                            x: deck.playing ? 12 : 20
                            y: 44
                            width: 120; height: 204; radius: 12
                            color: Tok.primaryContainer
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.16)
                            Behavior on x { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                            Image {
                                anchors.fill: parent
                                visible: deck.artUrl.length > 0
                                source: deck.artUrl
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true; sourceSize.width: 240
                            }
                            Rectangle {
                                anchors.fill: parent
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: "transparent" }
                                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.45) }
                                }
                            }
                        }

                        // Radial Beat Visualizer Halo around the vinyl rim
                        Canvas {
                            id: vizCanvas
                            visible: deck.deckMode === "vinyl"
                            x: 18; y: 18; width: 256; height: 256
                            onPaint: {
                                var ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                var cx = width / 2, cy = height / 2, r0 = 113;
                                var bars = 40;
                                for (var i = 0; i < bars; i++) {
                                    var ang = (i / bars) * Math.PI * 2 - Math.PI / 2;
                                    var wave = deck.playing
                                        ? (0.28 + 0.72 * Math.abs(Math.sin(deck.animPhase * 1.3 + i * 0.65) * Math.cos(deck.animPhase * 0.7 - i * 0.3)))
                                        : 0.10;
                                    var len = 3 + wave * 12;
                                    ctx.strokeStyle = Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, deck.playing ? (0.35 + wave * 0.55) : 0.14);
                                    ctx.lineWidth = 2.4; ctx.lineCap = "round";
                                    ctx.beginPath();
                                    ctx.moveTo(cx + Math.cos(ang) * r0, cy + Math.sin(ang) * r0);
                                    ctx.lineTo(cx + Math.cos(ang) * (r0 + len), cy + Math.sin(ang) * (r0 + len));
                                    ctx.stroke();
                                }
                            }
                        }

                        // Spinning Vinyl Record Platter
                        Rectangle {
                            id: platter
                            visible: deck.deckMode === "vinyl"
                            x: 38; y: 38
                            width: 216; height: 216; radius: 108
                            color: "#14171e"
                            border.width: 3; border.color: "#2a2f3c"

                            RotationAnimator on rotation {
                                id: spinAnim
                                from: platter.rotation; to: platter.rotation + 360
                                duration: deck.rpm45 ? 2400 : 3600
                                loops: Animation.Infinite
                                running: deck.shown && deck.playing && !Tok.reducedMotion
                            }

                            // Stroboscope dots around rim
                            Repeater {
                                model: 24
                                Rectangle {
                                    required property int index
                                    readonly property real ang: (index / 24) * Math.PI * 2
                                    x: 108 + Math.cos(ang) * 101 - 1.5
                                    y: 108 + Math.sin(ang) * 101 - 1.5
                                    width: 3; height: 3; radius: 1.5
                                    color: Qt.rgba(1, 1, 1, index % 2 === 0 ? 0.36 : 0.14)
                                }
                            }

                            // Vinyl micro-grooves
                            Repeater {
                                model: [92, 84, 76, 68, 60, 52]
                                Rectangle {
                                    required property int modelData
                                    anchors.centerIn: parent
                                    width: modelData * 2; height: modelData * 2; radius: modelData
                                    color: "transparent"; border.width: 1
                                    border.color: Qt.rgba(1, 1, 1, 0.055)
                                }
                            }

                            // Dual sheen reflection wedges
                            Rectangle {
                                anchors.centerIn: parent
                                width: 198; height: 26; radius: 13; rotation: -38
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: "transparent" }
                                    GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.09) }
                                    GradientStop { position: 1.0; color: "transparent" }
                                }
                            }

                            // Center Album Art Label
                            ClippingRectangle {
                                anchors.centerIn: parent
                                width: 88; height: 88; radius: 44
                                color: Tok.primaryContainer
                                border.width: 2; border.color: Tok.alpha(Tok.accent, 0.55)
                                Image {
                                    anchors.fill: parent
                                    visible: deck.artUrl.length > 0
                                    source: deck.artUrl
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true; sourceSize.width: 180
                                }
                                Sym { anchors.centerIn: parent; visible: !deck.artUrl.length; text: "album"; sz: 34; color: Tok.containerInk }
                            }

                            // Chrome Center Spindle
                            Rectangle {
                                anchors.centerIn: parent
                                width: 14; height: 14; radius: 7
                                color: "#dde4f0"; border.width: 2; border.color: "#1b1f29"
                            }

                            // Click to Play/Pause · Wheel to scratch/scrub ±5s
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: if (deck.player) { deck.player.togglePlaying(); deck.sfxPlay("click") }
                                onWheel: (w) => {
                                    var step = w.angleDelta.y > 0 ? 5 : -5;
                                    deck.scrubBy(step);
                                    platter.rotation += step * 3.5;
                                }
                            }
                        }

                        // Scrubbing feedback pill
                        Rectangle {
                            visible: deck.scrubFlash.length > 0
                            anchors.centerIn: platter
                            height: 28; width: sfT.implicitWidth + 20; radius: 14
                            color: Tok.alpha(Tok.surface, 0.94); border.width: 1; border.color: Tok.accent
                            IndText { id: sfT; anchors.centerIn: parent; text: deck.scrubFlash; sz: Tok.tData; mono: true; font.weight: Font.Bold; color: Tok.accent }
                        }

                        // Strobe Power LED (bottom-left of plinth)
                        Row {
                            anchors { left: parent.left; bottom: parent.bottom; margins: 12 }
                            spacing: 6
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 8; height: 8; radius: 4
                                color: deck.playing ? Tok.ok : Tok.warn
                            }
                            IndText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: deck.deckMode === "cassette"
                                      ? (deck.playing ? "TYPE II · CrO₂" : "TAPE PAUSED")
                                      : (deck.playing ? (deck.rpm45 ? "45 RPM" : "33⅓ RPM") : "STANDBY")
                                sz: 10; mono: true; font.weight: Font.Bold; color: Tok.ink3
                            }
                        }

                        // ---- RETRO CASSETTE TAPE DECK (visible when deckMode === "cassette") ----
                        Rectangle {
                            id: cassetteShell
                            visible: deck.deckMode === "cassette"
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -6
                            width: 266; height: 172; radius: 16
                            color: Tok.light ? "#252936" : "#1c202b"
                            border.width: 2; border.color: "#3d4459"

                            // 4 tiny corner screws
                            Repeater {
                                model: [[10,10],[250,10],[10,156],[250,156]]
                                Rectangle {
                                    required property var modelData
                                    x: modelData[0]; y: modelData[1]; width: 6; height: 6; radius: 3
                                    color: "#5b647d"
                                }
                            }

                            // Top Album Sticker Label
                            ClippingRectangle {
                                x: 16; y: 16; width: 234; height: 52; radius: 8
                                color: Tok.primaryContainer
                                Image {
                                    anchors.fill: parent
                                    visible: deck.artUrl.length > 0
                                    source: deck.artUrl
                                    fillMode: Image.PreserveAspectCrop; opacity: 0.28; sourceSize.width: 240
                                }
                                Rectangle {
                                    anchors { left: parent.left; right: parent.right; top: parent.top }
                                    height: 6; color: Tok.accent
                                }
                                RowLayout {
                                    anchors { fill: parent; leftMargin: 10; rightMargin: 10; topMargin: 8; bottomMargin: 4 }
                                    spacing: 8
                                    Rectangle {
                                        implicitWidth: 26; implicitHeight: 26; radius: 6; color: Tok.accent
                                        IndText { anchors.centerIn: parent; text: "A"; sz: 13; mono: true; font.weight: Font.Bold; color: Tok.accentInk }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 1
                                        IndText { Layout.fillWidth: true; text: deck.title; sz: 11; font.weight: Font.Bold; color: Tok.containerInk; elide: Text.ElideRight }
                                        IndText { Layout.fillWidth: true; text: "SEA-SHELL C-90 · " + (deck.artist || "HI-FI"); sz: 9; mono: true; color: Tok.alpha(Tok.containerInk, 0.78); elide: Text.ElideRight }
                                    }
                                }
                            }

                            // Smoked acrylic tape window with dual reels that shrink left → grow right!
                            Rectangle {
                                x: 24; y: 76; width: 218; height: 64; radius: 12
                                color: "#10131a"; border.width: 1; border.color: "#363d52"; clip: true

                                // Left tape pack (shrinks from 34 -> 18 as track plays)
                                readonly property real leftR: 34 - 16 * deck.frac
                                // Right tape pack (grows from 18 -> 34 as track plays)
                                readonly property real rightR: 18 + 16 * deck.frac

                                // Left magnetic tape roll
                                Rectangle {
                                    x: 56 - parent.leftR; y: 32 - parent.leftR
                                    width: parent.leftR * 2; height: parent.leftR * 2; radius: parent.leftR
                                    color: "#4a3326"; border.width: 1; border.color: "#6b4c3b"
                                }
                                // Right magnetic tape roll
                                Rectangle {
                                    x: 162 - parent.rightR; y: 32 - parent.rightR
                                    width: parent.rightR * 2; height: parent.rightR * 2; radius: parent.rightR
                                    color: "#4a3326"; border.width: 1; border.color: "#6b4c3b"
                                }
                                // Magnetic ribbon running between reels
                                Rectangle { x: 56; y: 52; width: 106; height: 2; color: "#7a5844"; opacity: 0.8 }

                                // Left spinning toothed hub
                                Rectangle {
                                    id: reelL
                                    x: 56 - 14; y: 32 - 14; width: 28; height: 28; radius: 14
                                    color: "#e6ecf7"; border.width: 2; border.color: "#2a3040"
                                    RotationAnimator on rotation {
                                        from: reelL.rotation; to: reelL.rotation - 360
                                        duration: deck.rpm45 ? 1200 : 1800; loops: Animation.Infinite
                                        running: deck.shown && deck.deckMode === "cassette" && deck.playing && !Tok.reducedMotion
                                    }
                                    Repeater {
                                        model: 6
                                        Rectangle {
                                            required property int index
                                            x: 12.5; y: 2; width: 3; height: 6; radius: 1; color: "#2a3040"
                                            transformOrigin: Item.Bottom
                                            transform: Rotation { origin.x: 1.5; origin.y: 12; angle: index * 60 }
                                        }
                                    }
                                    Rectangle { anchors.centerIn: parent; width: 10; height: 10; radius: 5; color: "#10131a" }
                                }
                                // Right spinning toothed hub
                                Rectangle {
                                    id: reelR
                                    x: 162 - 14; y: 32 - 14; width: 28; height: 28; radius: 14
                                    color: "#e6ecf7"; border.width: 2; border.color: "#2a3040"
                                    RotationAnimator on rotation {
                                        from: reelR.rotation; to: reelR.rotation - 360
                                        duration: deck.rpm45 ? 1200 : 1800; loops: Animation.Infinite
                                        running: deck.shown && deck.deckMode === "cassette" && deck.playing && !Tok.reducedMotion
                                    }
                                    Repeater {
                                        model: 6
                                        Rectangle {
                                            required property int index
                                            x: 12.5; y: 2; width: 3; height: 6; radius: 1; color: "#2a3040"
                                            transformOrigin: Item.Bottom
                                            transform: Rotation { origin.x: 1.5; origin.y: 12; angle: index * 60 }
                                        }
                                    }
                                    Rectangle { anchors.centerIn: parent; width: 10; height: 10; radius: 5; color: "#10131a" }
                                }
                                // Center tape gauge ticks
                                Row {
                                    anchors.centerIn: parent; spacing: 5
                                    Repeater { model: 5; Rectangle { width: 2; height: 10; radius: 1; color: Qt.rgba(1,1,1,0.22) } }
                                }
                            }

                            // Bottom trapezoidal head bridge
                            Rectangle {
                                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                                width: 166; height: 24; radius: 6; color: "#2d3344"; border.width: 1; border.color: "#434b63"
                                Row {
                                    anchors.centerIn: parent; spacing: 26
                                    Rectangle { width: 8; height: 8; radius: 4; color: "#10131a" }
                                    Rectangle { width: 14; height: 6; radius: 3; color: Tok.accent; opacity: deck.playing ? 0.9 : 0.3 }
                                    Rectangle { width: 8; height: 8; radius: 4; color: "#10131a" }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: if (deck.player) { deck.player.togglePlaying(); deck.sfxPlay("click") }
                                onWheel: (w) => deck.scrubBy(w.angleDelta.y > 0 ? 5 : -5)
                            }
                        }

                        // Articulated Tonearm with Counterweight + Stylus LED (Vinyl mode)
                        Item {
                            visible: deck.deckMode === "vinyl"
                            x: 248; y: 24
                            width: 34; height: 34
                            // Brushed gimbal base
                            Rectangle {
                                anchors.centerIn: parent
                                width: 34; height: 34; radius: 17
                                color: Tok.surface; border.width: 2; border.color: Tok.ruleHard
                                Rectangle { anchors.centerIn: parent; width: 14; height: 14; radius: 7; color: Tok.accent }
                            }
                            Item {
                                x: 17; y: 17
                                transformOrigin: Item.Top
                                rotation: deck.playing ? (22 + deck.frac * 11) : -6
                                Behavior on rotation {
                                    enabled: !Tok.reducedMotion
                                    NumberAnimation { duration: 460; easing.type: Easing.OutCubic }
                                }
                                // Counterweight behind pivot
                                Rectangle { x: -6; y: -22; width: 12; height: 14; radius: 4; color: Tok.ink3 }
                                // Tonearm tube
                                Rectangle { x: -2.2; y: 0; width: 4.4; height: 132; radius: 2.2; color: Tok.ink2 }
                                // Headshell cartridge + stylus glow
                                Rectangle {
                                    x: -7; y: 124; width: 14; height: 26; radius: 5; rotation: 20
                                    color: Tok.accent; border.width: 1; border.color: Tok.accentInk
                                    Rectangle {
                                        visible: deck.playing
                                        anchors { bottom: parent.bottom; bottomMargin: 3; horizontalCenter: parent.horizontalCenter }
                                        width: 5; height: 5; radius: 2.5; color: Tok.ok
                                    }
                                }
                            }
                        }
                    }

                    // ---- Right Console: Track Info, Speed Toggle, Squiggly Seek, Full Transport ----
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 10

                        // Top header: Vinyl | Cassette switcher + Speed toggle + Share Card + Close
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Rectangle {
                                implicitHeight: 28; implicitWidth: dmRow.implicitWidth + 6; radius: 14; color: Tok.wellFill
                                Row {
                                    id: dmRow; anchors.centerIn: parent; spacing: 2
                                    Repeater {
                                        model: [{ id: "vinyl", l: "Vinyl" }, { id: "cassette", l: "Cassette" }]
                                        Rectangle {
                                            required property var modelData
                                            readonly property bool on: deck.deckMode === modelData.id
                                            height: 22; width: dmLbl.implicitWidth + 16; radius: 11
                                            color: on ? Tok.primaryContainer : "transparent"
                                            IndText { id: dmLbl; anchors.centerIn: parent; text: modelData.l; sz: 10; font.weight: Font.DemiBold; color: on ? Tok.containerInk : Tok.ink3 }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { deck.deckMode = modelData.id; deck.sfxPlay("click") } }
                                        }
                                    }
                                }
                            }
                            Rectangle {
                                visible: deck.deckMode === "vinyl"
                                implicitHeight: 28; implicitWidth: rpmRow.implicitWidth + 6; radius: 14; color: Tok.wellFill
                                Row {
                                    id: rpmRow; anchors.centerIn: parent; spacing: 2
                                    Repeater {
                                        model: [{ f: false, l: "33⅓" }, { f: true, l: "45" }]
                                        Rectangle {
                                            required property var modelData
                                            readonly property bool on: deck.rpm45 === modelData.f
                                            height: 22; width: 36; radius: 11
                                            color: on ? Tok.primaryContainer : "transparent"
                                            IndText { anchors.centerIn: parent; text: modelData.l; sz: 10; mono: true; font.weight: Font.Bold; color: on ? Tok.containerInk : Tok.ink3 }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { deck.rpm45 = modelData.f; deck.sfxPlay("click") } }
                                        }
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitHeight: 28; implicitWidth: 28; radius: 14
                                color: scMa.containsMouse ? Tok.primaryContainer : Tok.wellFill
                                Sym { anchors.centerIn: parent; text: "share"; sz: 14; color: scMa.containsMouse ? Tok.containerInk : Tok.ink2 }
                                MouseArea { id: scMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: deck.shareCardRequested() }
                            }
                            Rectangle {
                                implicitWidth: 28; implicitHeight: 28; radius: 14
                                color: clMa.containsMouse ? Tok.wellFill : "transparent"
                                Sym { anchors.centerIn: parent; text: "close"; sz: 16; color: Tok.ink3 }
                                MouseArea { id: clMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: deck.close() }
                            }
                        }

                        Item { Layout.fillHeight: true }

                        IndText {
                            Layout.fillWidth: true
                            text: deck.title
                            sz: 20; font.weight: Font.Bold; color: Tok.ink
                            elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.WordWrap
                        }
                        IndText {
                            Layout.fillWidth: true
                            text: deck.artist + (deck.album.length ? (" · " + deck.album) : "")
                            sz: Tok.tData; color: Tok.ink2; elide: Text.ElideRight
                        }

                        // Material You animated wavy seek bar
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4; Layout.topMargin: 8
                            Item {
                                Layout.fillWidth: true; implicitHeight: 16
                                Canvas {
                                    id: waveSeek
                                    anchors.fill: parent
                                    Component.onCompleted: requestPaint()
                                    onPaint: {
                                        var ctx = getContext("2d");
                                        ctx.clearRect(0, 0, width, height);
                                        var cy = height / 2;
                                        var split = Math.max(5, Math.min(width - 5, width * deck.frac));
                                        ctx.strokeStyle = Tok.alpha(Tok.ink, 0.14);
                                        ctx.lineWidth = 3.2; ctx.lineCap = "round";
                                        ctx.beginPath(); ctx.moveTo(split, cy); ctx.lineTo(width - 3, cy); ctx.stroke();
                                        ctx.strokeStyle = Tok.accent;
                                        ctx.lineWidth = 3.4; ctx.lineCap = "round";
                                        ctx.beginPath();
                                        var amp = (deck.playing && !Tok.reducedMotion) ? 3.5 : 0;
                                        for (var x = 3; x <= split; x += 2) {
                                            var y = cy + Math.sin(x * 0.22 - deck.animPhase) * amp;
                                            if (x === 3) ctx.moveTo(x, y); else ctx.lineTo(x, y);
                                        }
                                        ctx.stroke();
                                        ctx.fillStyle = Tok.accent;
                                        ctx.beginPath(); ctx.arc(split, cy, 5, 0, Math.PI * 2); ctx.fill();
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: (m) => {
                                        if (!deck.player || !deck.player.canSeek) return;
                                        var f = Math.max(0, Math.min(1, m.x / Math.max(1, width)));
                                        try { deck.player.position = f * deck.lenSec; waveSeek.requestPaint() } catch (e) {}
                                    }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                IndText { text: deck.fmt(deck.posSec); sz: 10; mono: true; color: Tok.ink3 }
                                Item { Layout.fillWidth: true }
                                IndText { text: deck.deckMode === "cassette" ? "Scroll tape to scrub ±5s" : "Scroll vinyl to scratch ±5s"; sz: 10; color: Tok.ink3 }
                                Item { Layout.fillWidth: true }
                                IndText { text: deck.fmt(deck.lenSec); sz: 10; mono: true; color: Tok.ink3 }
                            }
                        }

                        // Full Transport Row (Shuffle · Prev · Play/Pause · Next · Loop)
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.topMargin: 6
                            spacing: 10

                            Rectangle {
                                implicitWidth: 34; implicitHeight: 34; radius: 17
                                readonly property bool on: !!(deck.player && deck.player.shuffle)
                                color: on ? Tok.alpha(Tok.accent, 0.18) : (shMa.containsMouse ? Tok.wellFill : "transparent")
                                Sym { anchors.centerIn: parent; text: "shuffle"; sz: 18; color: parent.on ? Tok.accent : Tok.ink3 }
                                MouseArea { id: shMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: if (deck.player && deck.player.shuffleSupported) { deck.player.shuffle = !deck.player.shuffle; deck.sfxPlay("click") } }
                            }
                            Rectangle {
                                implicitWidth: 40; implicitHeight: 40; radius: 20
                                color: prMa.containsMouse ? Tok.wellFill : Tok.alpha(Tok.ink, 0.05)
                                Sym { anchors.centerIn: parent; text: "skip_previous"; sz: 22; color: Tok.ink }
                                MouseArea { id: prMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: if (deck.player) { deck.player.previous(); deck.sfxPlay("click") } }
                            }
                            Rectangle {
                                implicitWidth: 54; implicitHeight: 54; radius: deck.playing ? 18 : 27
                                color: Tok.accent
                                Behavior on radius { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                Sym { anchors.centerIn: parent; text: deck.playing ? "pause" : "play_arrow"; sz: 28; color: Tok.accentInk }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: if (deck.player) { deck.player.togglePlaying(); deck.sfxPlay("click") } }
                            }
                            Rectangle {
                                implicitWidth: 40; implicitHeight: 40; radius: 20
                                color: nxMa.containsMouse ? Tok.wellFill : Tok.alpha(Tok.ink, 0.05)
                                Sym { anchors.centerIn: parent; text: "skip_next"; sz: 22; color: Tok.ink }
                                MouseArea { id: nxMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: if (deck.player) { deck.player.next(); deck.sfxPlay("click") } }
                            }
                            Rectangle {
                                implicitWidth: 34; implicitHeight: 34; radius: 17
                                readonly property bool on: !!(deck.player && deck.player.loopState !== 0)
                                color: on ? Tok.alpha(Tok.accent, 0.18) : (lpMa.containsMouse ? Tok.wellFill : "transparent")
                                Sym { anchors.centerIn: parent; text: "repeat"; sz: 18; color: parent.on ? Tok.accent : Tok.ink3 }
                                MouseArea { id: lpMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: if (deck.player && deck.player.loopSupported) { deck.player.loopState = (deck.player.loopState + 1) % 3; deck.sfxPlay("click") } }
                            }
                        }
                    }
                }
            }
        }
    }
}
