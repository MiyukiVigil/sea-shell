// sea-shell — Interactive Window Snap Zones Overlay (Super+Alt+Z).
// Translucent Tok v2 layout picker with live gliding preview of the target zone on screen.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Layouts

Scope {
    id: sz
    property bool shown: false
    property string presetGroup: "Halves"   // Halves | Thirds | Quadrants | Focus
    property string hoveredZone: ""

    readonly property string snapScript: Qt.resolvedUrl("sea-snap.py").toString().replace("file://", "")
    readonly property var presets: ({
        "Halves": [
            { id: "left",   l: "Left Half",   k: "1", x: 0.0, y: 0.0, w: 0.5, h: 1.0 },
            { id: "right",  l: "Right Half",  k: "2", x: 0.5, y: 0.0, w: 0.5, h: 1.0 },
            { id: "top",    l: "Top Half",    k: "3", x: 0.0, y: 0.0, w: 1.0, h: 0.5 },
            { id: "bottom", l: "Bottom Half", k: "4", x: 0.0, y: 0.5, w: 1.0, h: 0.5 }
        ],
        "Thirds": [
            { id: "left3",   l: "Left ⅓",   k: "1", x: 0.0,   y: 0.0, w: 0.333, h: 1.0 },
            { id: "center3", l: "Center ⅓", k: "2", x: 0.333, y: 0.0, w: 0.334, h: 1.0 },
            { id: "right3",  l: "Right ⅓",  k: "3", x: 0.667, y: 0.0, w: 0.333, h: 1.0 },
            { id: "left23",  l: "Left ⅔",   k: "4", x: 0.0,   y: 0.0, w: 0.667, h: 1.0 },
            { id: "right23", l: "Right ⅔",  k: "5", x: 0.333, y: 0.0, w: 0.667, h: 1.0 }
        ],
        "Quadrants": [
            { id: "tl", l: "Top-Left",     k: "1", x: 0.0, y: 0.0, w: 0.5, h: 0.5 },
            { id: "tr", l: "Top-Right",    k: "2", x: 0.5, y: 0.0, w: 0.5, h: 0.5 },
            { id: "bl", l: "Bottom-Left",  k: "3", x: 0.0, y: 0.5, w: 0.5, h: 0.5 },
            { id: "br", l: "Bottom-Right", k: "4", x: 0.5, y: 0.5, w: 0.5, h: 0.5 }
        ],
        "Focus": [
            { id: "focus",    l: "Center Focus", k: "1", x: 0.12, y: 0.07, w: 0.76, h: 0.86 },
            { id: "maximize", l: "Full Area",    k: "2", x: 0.0,  y: 0.0,  w: 1.0,  h: 1.0 }
        ]
    })

    function open() { sz.hoveredZone = ""; sz.shown = true; }
    function close() { sz.shown = false; sz.hoveredZone = ""; }
    function toggle() { sz.shown ? close() : open(); }
    function snap(zoneId) {
        sz.close();
        Quickshell.execDetached(["python3", sz.snapScript, "apply", zoneId]);
    }

    SurfaceMotion { id: motion; opened: sz.shown; reduced: Tok.reducedMotion }

    PanelWindow {
        id: win
        readonly property real ui: Tok.uiFor(win.screen)
        readonly property bool live: sz.shown || motion.presenting
        visible: live
        anchors { top: true; left: true; bottom: true; right: true }
        implicitWidth: 1; implicitHeight: 1
        mask: live ? allIn : noIn
        Region { id: noIn }
        Region { id: allIn; item: win.contentItem }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:snapzones"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: sz.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        Binding { target: win.contentItem; property: "scale"; value: win.ui }

        Rectangle {
            anchors.centerIn: parent
            width: win.width / win.ui; height: win.height / win.ui
            color: Qt.rgba(0, 0, 0, Tok.light ? 0.24 : 0.44)
            opacity: motion.progress
            MouseArea { anchors.fill: parent; onClicked: sz.close() }

            FocusScope {
                anchors.fill: parent
                focus: sz.shown
                Keys.onEscapePressed: sz.close()
                Keys.onPressed: (e) => {
                    var list = sz.presets[sz.presetGroup] || [];
                    var idx = e.key - Qt.Key_1;
                    if (idx >= 0 && idx < list.length) {
                        sz.snap(list[idx].id);
                        e.accepted = true;
                    } else if (e.key === Qt.Key_Tab) {
                        var gs = ["Halves", "Thirds", "Quadrants", "Focus"];
                        sz.presetGroup = gs[(gs.indexOf(sz.presetGroup) + 1) % gs.length];
                        e.accepted = true;
                    }
                }

                // Live full-screen translucent snap preview ghost
                Item {
                    id: stage
                    anchors { fill: parent; leftMargin: 16; rightMargin: 16; topMargin: 46; bottomMargin: 16 }
                    readonly property var activeObj: {
                        var list = sz.presets[sz.presetGroup] || [];
                        for (var i = 0; i < list.length; i++) if (list[i].id === sz.hoveredZone) return list[i];
                        return null;
                    }
                    Rectangle {
                        visible: stage.activeObj !== null
                        x: stage.activeObj ? stage.activeObj.x * stage.width + 6 : 0
                        y: stage.activeObj ? stage.activeObj.y * stage.height + 6 : 0
                        width: stage.activeObj ? Math.max(0, stage.activeObj.w * stage.width - 12) : 0
                        height: stage.activeObj ? Math.max(0, stage.activeObj.h * stage.height - 12) : 0
                        radius: Tok.rDrop
                        color: Tok.alpha(Tok.accent, Tok.light ? 0.16 : 0.24)
                        border.width: 2; border.color: Tok.accent
                        Behavior on x { NumberAnimation { duration: Tok.mFast; easing.type: Easing.Bezier; easing.bezierCurve: Tok.mMove } }
                        Behavior on y { NumberAnimation { duration: Tok.mFast; easing.type: Easing.Bezier; easing.bezierCurve: Tok.mMove } }
                        Behavior on width { NumberAnimation { duration: Tok.mFast; easing.type: Easing.Bezier; easing.bezierCurve: Tok.mMove } }
                        Behavior on height { NumberAnimation { duration: Tok.mFast; easing.type: Easing.Bezier; easing.bezierCurve: Tok.mMove } }
                    }
                }

                // Centered floating Tok v2 Snap Zones picker card
                Glass {
                    sheet: true
                    anchors.centerIn: parent
                    width: 540
                    height: cardCol.implicitHeight + 36
                    radius: Tok.rDrop
                    scale: 0.96 + 0.04 * motion.progress
                    MouseArea { anchors.fill: parent }

                    ColumnLayout {
                        id: cardCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
                        spacing: 14

                        RowLayout {
                            Layout.fillWidth: true
                            IndText { text: "Snap Zones"; sz: Tok.tPanel; font.weight: Font.Bold }
                            Item { Layout.fillWidth: true }
                            // Group switcher with gliding highlight
                            Rectangle {
                                implicitHeight: 32; implicitWidth: grpRow.implicitWidth + 6; radius: 16
                                color: Tok.wellFill
                                GlideHighlight { id: grpGlide; fill: Tok.podFill; rad: 13; z: 0 }
                                Row {
                                    id: grpRow; anchors.centerIn: parent; spacing: 2; z: 1
                                    Repeater {
                                        model: ["Halves", "Thirds", "Quadrants", "Focus"]
                                        delegate: Rectangle {
                                            id: gBtn
                                            required property string modelData
                                            readonly property bool on: sz.presetGroup === modelData
                                            implicitHeight: 26; implicitWidth: gLbl.implicitWidth + 18; radius: 13
                                            color: on ? Tok.primaryContainer : "transparent"
                                            Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                            IndText { id: gLbl; anchors.centerIn: parent; text: modelData; sz: Tok.tLabel
                                                font.weight: on ? Font.DemiBold : Font.Medium; color: on ? Tok.containerInk : Tok.ink2 }
                                            MouseArea {
                                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onEntered: if (!gBtn.on) grpGlide.track(gBtn)
                                                onExited: grpGlide.leave(gBtn)
                                                onClicked: { grpGlide.reset(); sz.presetGroup = modelData; sz.hoveredZone = "" }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Visual miniature zone cards
                        GridLayout {
                            Layout.fillWidth: true
                            columns: (sz.presets[sz.presetGroup] || []).length <= 2 ? 2 : ((sz.presets[sz.presetGroup] || []).length === 3 ? 3 : 2)
                            columnSpacing: 10; rowSpacing: 10
                            Repeater {
                                model: sz.presets[sz.presetGroup] || []
                                delegate: Rectangle {
                                    id: zCard
                                    required property var modelData
                                    readonly property bool lit: sz.hoveredZone === modelData.id
                                    Layout.fillWidth: true; implicitHeight: 92; radius: Tok.rPod
                                    color: lit ? Tok.primaryContainer : Tok.wellFill
                                    Behavior on color { ColorAnimation { duration: Tok.mFast } }

                                    RowLayout {
                                        anchors { fill: parent; margins: 12 }
                                        spacing: 12
                                        // Mini screen diagram
                                        Rectangle {
                                            implicitWidth: 74; implicitHeight: 48; radius: 8
                                            color: Tok.podFill; border.width: 1; border.color: Tok.hairline
                                            Rectangle {
                                                x: 4 + modelData.x * (parent.width - 8)
                                                y: 4 + modelData.y * (parent.height - 8)
                                                width: Math.max(8, modelData.w * (parent.width - 8))
                                                height: Math.max(8, modelData.h * (parent.height - 8))
                                                radius: 4
                                                color: zCard.lit ? Tok.accent : Tok.alpha(Tok.accent, 0.55)
                                            }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 2
                                            IndText { text: modelData.l; sz: Tok.tDense; font.weight: Font.DemiBold
                                                color: zCard.lit ? Tok.containerInk : Tok.ink }
                                            IndText { text: "Press " + modelData.k + " or click"; sz: Tok.tLabel
                                                color: zCard.lit ? Tok.alpha(Tok.containerInk, 0.78) : Tok.ink3 }
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onEntered: sz.hoveredZone = modelData.id
                                        onExited: if (sz.hoveredZone === modelData.id) sz.hoveredZone = ""
                                        onClicked: sz.snap(modelData.id)
                                    }
                                }
                            }
                        }

                        IndText {
                            Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter
                            text: "1–5 snap immediately · Tab switch layout · Esc cancel"
                            sz: Tok.tLabel; color: Tok.ink3
                        }
                    }
                }
            }
        }
    }
}
