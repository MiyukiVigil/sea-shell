import Quickshell
import Quickshell.Widgets
import QtQuick
import QtQuick.Effects

// Media player dropdown frame — Tok v2 Material You × sea-shell.
// Keeps all standalone properties and objectNames intact so tests continue to load cleanly.
Item {
    id: frame
    property var player: null
    property string uiFont: "sans-serif"
    property url mascotSource: ""
    property var viz: []
    property bool active: true
    property bool reducedMotion: false
    property int selectedTab: 0
    property color ink: "#211c2a"
    property color secondary: "#625a70"
    property color accent: "#65538c"
    property color wash: "#e5dff5"
    property color rule: "#d8d2df"
    readonly property real outerPadding: 20
    readonly property real mascotWidth: mascotSource.toString().length > 0 ? 172 : 0
    readonly property real leftWidth: Math.min(220, width * 0.35)
    readonly property bool isPlaying: !!(frame.player && frame.player.isPlaying)
    property alias controlsHost: controls
    property alias detailsHost: details
    property alias lyricsHost: lyrics
    signal selected(int tab)

    // Seamless full-card ambient artwork aura (smooth 24×24 bilinear wash, zero hard seam)
    ClippingRectangle {
        anchors.fill: parent
        radius: 24
        color: "transparent"
        Image {
            anchors.fill: parent
            visible: cover.status === Image.Ready
            source: cover.source
            fillMode: Image.PreserveAspectCrop
            smooth: true
            sourceSize.width: 24; sourceSize.height: 24
            opacity: 0.10
        }
    }

    // Source label pill with music icon
    Rectangle {
        x: frame.outerPadding; y: 14
        width: Math.min(srcRow.implicitWidth + 16, frame.leftWidth - frame.outerPadding * 2)
        height: 24; radius: 12
        color: Qt.rgba(frame.accent.r, frame.accent.g, frame.accent.b, 0.12)
        Row {
            id: srcRow
            anchors.centerIn: parent; spacing: 5
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: frame.isPlaying ? "graphic_eq" : "music_note"
                font.family: "Material Symbols Rounded"; font.pixelSize: 13
                color: frame.accent
            }
            Text {
                id: srcLbl
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, frame.leftWidth - frame.outerPadding * 2 - 34)
                text: frame.player ? (frame.player.identity || "Music") : "Music"
                color: frame.accent; font.family: frame.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
        }
    }

    // Concentric rounded artwork tile with subtle hover zoom + live spectrum
    Rectangle {
        id: artwork
        x: frame.outerPadding; y: 46
        width: frame.leftWidth - frame.outerPadding * 2
        height: Math.min(width, Math.max(82, frame.height - 134))
        radius: 18; color: frame.wash; clip: true
        border.width: 1; border.color: Qt.rgba(frame.ink.r, frame.ink.g, frame.ink.b, 0.08)

        Rectangle {
            id: artMask; anchors.fill: parent; radius: 18; color: "white"; visible: false; layer.enabled: true
        }
        Image {
            id: cover
            anchors.fill: parent
            source: frame.player ? (frame.player.trackArtUrl || "") : ""
            fillMode: Image.PreserveAspectCrop; asynchronous: true
            smooth: true; mipmap: true
            sourceSize.width: 384; sourceSize.height: 384
            scale: artMa.containsMouse ? 1.04 : 1.0
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            layer.enabled: status === Image.Ready
            layer.effect: MultiEffect { maskEnabled: true; maskSource: artMask }
        }
        // Bottom gradient scrim + live 22-bar spectrum
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 36
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: cover.status === Image.Ready ? Qt.rgba(0, 0, 0, 0.56) : frame.wash }
            }
            Row {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 6 }
                spacing: 2; height: 20
                Repeater {
                    model: 22
                    Rectangle {
                        required property int index
                        objectName: "cover-spectrum-" + index
                        readonly property real magnitude: frame.active && frame.isPlaying && !frame.reducedMotion && frame.viz.length
                            ? Math.max(0, Math.min(1, Number(frame.viz[Math.floor(index * frame.viz.length / 22)]) / 100)) : 0
                        width: Math.max(2, (artwork.width - 24 - 42) / 22)
                        height: 2 + 18 * magnitude
                        radius: 1.2
                        anchors.bottom: parent.bottom
                        color: cover.status === Image.Ready ? "#ffffff" : frame.accent
                        opacity: cover.status === Image.Ready ? 0.92 : 1.0
                        Behavior on height { NumberAnimation { duration: frame.reducedMotion ? 0 : 75; easing.type: Easing.OutCubic } }
                    }
                }
            }
        }
        Text {
            anchors.centerIn: parent; visible: cover.status !== Image.Ready; text: "music_note"
            color: frame.accent; font.family: "Material Symbols Rounded"; font.variableAxes: ({ "FILL": 0, "wght": 500 }); font.pixelSize: 46
        }
        MouseArea {
            id: artMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: if (frame.player) frame.player.togglePlaying()
        }
    }

    Text {
        id: title; objectName: "trackTitle"
        x: frame.outerPadding; y: artwork.y + artwork.height + 10
        width: frame.leftWidth - frame.outerPadding * 2
        text: frame.player ? (frame.player.trackTitle || "Unknown track") : "Nothing playing"
        color: frame.ink; font.family: frame.uiFont; font.pixelSize: 15; font.weight: Font.Bold
        wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
    }
    Text {
        x: frame.outerPadding; y: title.y + title.height + 3
        width: frame.leftWidth - frame.outerPadding * 2
        text: frame.player ? (frame.player.trackArtist || frame.player.trackAlbum || "") : "Open a music player"
        color: frame.secondary; font.family: frame.uiFont; font.pixelSize: 12; elide: Text.ElideRight
    }

    // Quiet hairline divider
    Rectangle { x: frame.leftWidth; y: 18; width: 1; height: parent.height - 36; color: frame.rule; opacity: 0.7 }

    // Material 3 sliding segmented capsule tab bar
    Rectangle {
        id: tabsBg
        x: frame.leftWidth + 18; y: 14
        width: frame.width - x - 18 - frame.mascotWidth
        height: 36; radius: 18
        color: Qt.rgba(frame.ink.r, frame.ink.g, frame.ink.b, 0.06)
        clip: true

        // Sliding active pill
        Rectangle {
            x: 3 + frame.selectedTab * ((tabs.width - 6) / 3 + 3)
            y: 3
            width: (tabs.width - 6) / 3
            height: 30
            radius: 15
            color: frame.wash
            Behavior on x { enabled: !frame.reducedMotion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }

        Row {
            id: tabs
            anchors.fill: parent; anchors.margins: 3; spacing: 3
            Repeater {
                model: [
                    { l: "Controls", i: "tune" },
                    { l: "Details",  i: "info" },
                    { l: "Lyrics",   i: "lyrics" }
                ]
                Item {
                    required property var modelData; required property int index
                    objectName: "player-tab-" + index
                    readonly property bool sel: frame.selectedTab === index
                    width: (tabs.width - 6) / 3; height: tabs.height
                    Rectangle {
                        anchors.fill: parent; radius: height / 2
                        color: !parent.sel && tabMa.containsMouse ? Qt.rgba(frame.ink.r, frame.ink.g, frame.ink.b, 0.06) : "transparent"
                    }
                    Row {
                        anchors.centerIn: parent; spacing: 5
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.i; font.family: "Material Symbols Rounded"; font.pixelSize: 14
                            color: sel ? frame.accent : frame.secondary
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.l
                            color: sel ? frame.accent : frame.secondary
                            font.family: frame.uiFont; font.pixelSize: 11
                            font.weight: sel ? Font.DemiBold : Font.Medium
                        }
                    }
                    MouseArea { id: tabMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: frame.selected(index) }
                }
            }
        }
    }

    // ---- Right side: Status Pill + Breathing Mascot Ring + Vinyl Deck Launcher ----
    Rectangle {
        visible: frame.mascotWidth > 0
        x: frame.width - frame.mascotWidth + (frame.mascotWidth - width) / 2
        y: 18
        height: 24; width: stRow.implicitWidth + 18; radius: 12
        color: frame.isPlaying ? Qt.rgba(frame.accent.r, frame.accent.g, frame.accent.b, 0.14) : Qt.rgba(frame.ink.r, frame.ink.g, frame.ink.b, 0.06)
        Row {
            id: stRow; anchors.centerIn: parent; spacing: 5
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 7; height: 7; radius: 3.5
                color: frame.isPlaying ? frame.accent : frame.secondary
                SequentialAnimation on opacity {
                    running: frame.active && frame.isPlaying && !frame.reducedMotion; loops: Animation.Infinite
                    NumberAnimation { from: 1.0; to: 0.3; duration: 700 }
                    NumberAnimation { from: 0.3; to: 1.0; duration: 700 }
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: frame.player ? (frame.isPlaying ? "Playing" : "Paused") : "Idle"
                color: frame.isPlaying ? frame.accent : frame.secondary
                font.family: frame.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold
            }
        }
    }

    // Subtle breathing aura ring behind mascot
    Rectangle {
        anchors.centerIn: mascot
        width: mascot.width + 16; height: width; radius: width / 2
        visible: mascot.visible
        color: "transparent"
        border.width: 2
        border.color: Qt.rgba(frame.accent.r, frame.accent.g, frame.accent.b, frame.isPlaying ? 0.32 : 0.10)
        scale: frame.isPlaying && !frame.reducedMotion ? 1.0 : 0.96
        SequentialAnimation on scale {
            running: frame.active && frame.isPlaying && !frame.reducedMotion; loops: Animation.Infinite
            NumberAnimation { to: 1.05; duration: 900; easing.type: Easing.InOutSine }
            NumberAnimation { to: 0.97; duration: 900; easing.type: Easing.InOutSine }
        }
    }
    Rectangle {
        x: mascot.x - 5; y: mascot.y - 5; width: mascot.width + 10; height: mascot.height + 10
        visible: mascot.visible; radius: width / 2; color: frame.wash
    }
    Rectangle {
        id: mascotMask; anchors.fill: mascot; radius: width / 2; color: "white"
        layer.enabled: true; visible: false
    }
    AnimatedImage {
        id: mascot; objectName: "mediaMascot"
        x: frame.width - frame.mascotWidth + (frame.mascotWidth - width) / 2
        y: (frame.height - height) / 2 - 12
        width: 108; height: 108
        visible: frame.mascotWidth > 0
        source: visible ? frame.mascotSource : ""; sourceSize: Qt.size(108, 108)
        fillMode: Image.PreserveAspectFit; cache: false
        layer.enabled: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: mascotMask }
        playing: frame.active && visible && !frame.reducedMotion
    }

    // Hover label for the Music Suite launcher dock
    property string hoveredSuiteLabel: ""
    Text {
        visible: frame.mascotWidth > 0
        x: frame.width - frame.mascotWidth + 8
        y: frame.height - 62
        width: frame.mascotWidth - 16
        horizontalAlignment: Text.AlignHCenter
        text: frame.hoveredSuiteLabel !== "" ? frame.hoveredSuiteLabel : "Music suite"
        color: frame.hoveredSuiteLabel !== "" ? frame.accent : frame.secondary
        opacity: frame.hoveredSuiteLabel !== "" ? 1.0 : 0.72
        font.family: frame.uiFont; font.pixelSize: 10
        font.weight: frame.hoveredSuiteLabel !== "" ? Font.DemiBold : Font.Medium
        Behavior on opacity { NumberAnimation { duration: 120 } }
    }

    // Tok v2 tonal capsule launcher dock under the mascot (Vinyl · Concert · Lyrics · Studio)
    Rectangle {
        visible: frame.mascotWidth > 0
        x: frame.width - frame.mascotWidth + (frame.mascotWidth - width) / 2
        y: frame.height - 44
        width: suiteRow.implicitWidth + 8
        height: 34; radius: 17
        color: Qt.rgba(frame.ink.r, frame.ink.g, frame.ink.b, 0.055)
        Row {
            id: suiteRow
            anchors.centerIn: parent
            spacing: 4
            Repeater {
                model: [
                    { icon: "album",     label: "Vinyl deck",      cmd: ["qs", "-c", "sea-shell", "ipc", "call", "vinyl", "open"] },
                    { icon: "waves",     label: "Concert mode",    cmd: ["qs", "-c", "sea-shell", "ipc", "call", "concert", "open"] },
                    { icon: "subtitles", label: "Floating lyrics", cmd: ["qs", "-c", "sea-shell", "ipc", "call", "lyricspill", "toggle"] },
                    { icon: "equalizer", label: "Music studio",    cmd: ["qs", "-c", "sea-shell", "ipc", "call", "musicstudio", "open"] }
                ]
                Rectangle {
                    required property var modelData
                    width: 30; height: 28; radius: 14
                    color: qMa.containsMouse ? frame.accent : Qt.rgba(frame.accent.r, frame.accent.g, frame.accent.b, 0.12)
                    scale: qMa.pressed ? 0.92 : 1.0
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                    Text {
                        anchors.centerIn: parent
                        text: modelData.icon; font.family: "Material Symbols Rounded"; font.pixelSize: 15
                        color: qMa.containsMouse ? "#ffffff" : frame.accent
                    }
                    MouseArea {
                        id: qMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: {
                            if (containsMouse) frame.hoveredSuiteLabel = modelData.label;
                            else if (frame.hoveredSuiteLabel === modelData.label) frame.hoveredSuiteLabel = "";
                        }
                        onClicked: Quickshell.execDetached(modelData.cmd)
                    }
                }
            }
        }
    }

    Item { id: controls; objectName: "controlsHost"; visible: frame.selectedTab === 0
        x: tabsBg.x; y: 58; width: tabsBg.width; height: frame.height - y - 16 }
    Item { id: details; objectName: "detailsHost"; visible: frame.selectedTab === 1
        x: tabsBg.x; y: 58; width: tabsBg.width; height: frame.height - y - 16 }
    Item { id: lyrics; objectName: "lyricsHost"; visible: frame.selectedTab === 2
        x: tabsBg.x; y: 58; width: tabsBg.width; height: frame.height - y - 16 }
}
