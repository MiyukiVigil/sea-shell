//@ pragma UseQApplication
// sea-shell 9.0 — Porthole: Live Floating Window Peek (ScreencopyView).
// Pin any live Hyprland window (build terminal, CI chart, chat, video) always-on-top across
// workspaces. Drag to move, scroll to resize, Shift+scroll opacity, double-click to teleport.
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick

ShellRoot {
    id: root
    readonly property string targetAddr: (Quickshell.env("SEA_PORTHOLE_ADDR") || "").toLowerCase()
    property real scaleFactor: 1.0
    property real cardOpacity: 1.0
    property bool paused: false
    property int offX: 48
    property int offY: 64

    readonly property var targetTop: {
        var list = ToplevelManager.toplevels ? ToplevelManager.toplevels.values : [];
        if (!list.length) return null;
        if (root.targetAddr !== "") {
            for (var i = 0; i < list.length; i++) {
                var t = list[i];
                if (t && t.HyprlandToplevel && ("0x" + t.HyprlandToplevel.address).toLowerCase() === root.targetAddr) {
                    return t;
                }
            }
        }
        return ToplevelManager.activeToplevel || list[0];
    }

    PanelWindow {
        id: win
        anchors { top: true; left: true }
        margins { left: root.offX; top: root.offY }
        implicitWidth: Math.round(420 * root.scaleFactor)
        implicitHeight: Math.round(250 * root.scaleFactor)
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:porthole"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        exclusionMode: ExclusionMode.Ignore

        Rectangle {
            id: frame
            anchors.fill: parent
            radius: Tok.rPod
            color: Tok.sunken
            opacity: root.cardOpacity
            border.width: 2
            border.color: ma.containsMouse ? Tok.accent : Tok.hairline
            clip: true

            FocusScope {
                anchors.fill: parent; focus: true
                Keys.onEscapePressed: Qt.quit()
                Keys.onPressed: (e) => {
                    if (e.key === Qt.Key_Space) { root.paused = !root.paused; e.accepted = true; }
                    else if (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal) { root.scaleFactor = Math.min(2.2, root.scaleFactor + 0.15); e.accepted = true; }
                    else if (e.key === Qt.Key_Minus) { root.scaleFactor = Math.max(0.45, root.scaleFactor - 0.15); e.accepted = true; }
                    else if (e.key === Qt.Key_0) { root.scaleFactor = 1.0; root.cardOpacity = 1.0; e.accepted = true; }
                }
            }

            ScreencopyView {
                id: cap
                anchors.fill: parent
                anchors.margins: 3
                captureSource: root.targetTop
                live: !root.paused && root.targetTop !== null
                paintCursor: false
            }

            // Fallback when source window closes
            Column {
                visible: root.targetTop === null
                anchors.centerIn: parent; spacing: 6
                Sym { anchors.horizontalCenter: parent.horizontalCenter; text: "visibility_off"; sz: 24; color: Tok.ink3 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Source window closed"; color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans }
            }

            MouseArea {
                id: ma
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point startPt: Qt.point(0, 0)
                onPressed: (m) => {
                    if (m.button === Qt.RightButton) { Qt.quit(); return; }
                    startPt = Qt.point(m.x, m.y);
                }
                onPositionChanged: (m) => {
                    if (!(m.buttons & Qt.LeftButton)) return;
                    root.offX = Math.max(0, root.offX + Math.round(m.x - startPt.x));
                    root.offY = Math.max(0, root.offY + Math.round(m.y - startPt.y));
                }
                onDoubleClicked: {
                    if (root.targetAddr !== "") {
                        Quickshell.execDetached(["hyprctl", "dispatch", "focuswindow", "address:" + root.targetAddr]);
                    }
                }
                onWheel: (w) => {
                    var step = w.angleDelta.y > 0 ? 0.1 : -0.1;
                    if (w.modifiers & Qt.ShiftModifier) {
                        root.cardOpacity = Math.max(0.25, Math.min(1.0, root.cardOpacity + step));
                    } else {
                        root.scaleFactor = Math.max(0.45, Math.min(2.2, root.scaleFactor + step));
                    }
                }
            }

            // Hover header pill
            Rectangle {
                visible: ma.containsMouse || pauseMa.containsMouse || jumpMa.containsMouse || closeMa.containsMouse
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 8 }
                height: 30; radius: 15
                color: Tok.alpha(Tok.surface, 0.88)
                border.width: 1; border.color: Tok.hairline

                Text {
                    anchors { left: parent.left; leftMargin: 12; right: ctrlRow.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: root.targetTop ? (root.targetTop.title || root.targetTop.appId || "Porthole") : "Porthole"
                    color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold
                }

                Row {
                    id: ctrlRow
                    anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                    spacing: 4
                    Rectangle {
                        width: 24; height: 24; radius: 12
                        color: pauseMa.containsMouse ? Tok.primaryContainer : "transparent"
                        Sym { anchors.centerIn: parent; text: root.paused ? "play_arrow" : "pause"; sz: 14; color: Tok.ink }
                        MouseArea { id: pauseMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.paused = !root.paused }
                    }
                    Rectangle {
                        width: 24; height: 24; radius: 12
                        color: jumpMa.containsMouse ? Tok.primaryContainer : "transparent"
                        Sym { anchors.centerIn: parent; text: "open_in_new"; sz: 14; color: Tok.ink }
                        MouseArea {
                            id: jumpMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.targetAddr !== "") Quickshell.execDetached(["hyprctl", "dispatch", "focuswindow", "address:" + root.targetAddr])
                        }
                    }
                    Rectangle {
                        width: 24; height: 24; radius: 12
                        color: closeMa.containsMouse ? Tok.crit : "transparent"
                        Sym { anchors.centerIn: parent; text: "close"; sz: 14; color: closeMa.containsMouse ? "#ffffff" : Tok.ink }
                        MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Qt.quit() }
                    }
                }
            }
        }
    }
}
