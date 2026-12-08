// sea-shell — Floating Desktop Karaoke Lyrics Pill (Super+Alt+I)
//
// Click-through translucent floating pill along the bottom center of the screen, driven by
// shell.qml's live LRCLIB synced lyrics + optional Romaji / EN translation.
// Auto-hides when paused, without synced lyrics, or during Game Mode.
import Quickshell
import Quickshell.Wayland
import QtQuick

Scope {
    id: fl
    property bool active: false
    property bool playing: false
    property bool gameOn: false
    property var lyrics: []             // [{t, l}]
    property var romaji: []
    property var trans: []
    property bool showRomaji: false
    property bool showTrans: false
    property int lyrIdx: -1
    property string fallbackTrack: ""

    readonly property string curLine: (fl.lyrIdx >= 0 && fl.lyrIdx < fl.lyrics.length) ? ("" + fl.lyrics[fl.lyrIdx].l) : ""
    readonly property string nextLine: (fl.lyrIdx + 1 >= 0 && fl.lyrIdx + 1 < fl.lyrics.length) ? ("" + fl.lyrics[fl.lyrIdx + 1].l) : ""
    readonly property string subLine: {
        if (fl.lyrIdx < 0) return "";
        if (fl.showTrans && fl.lyrIdx < fl.trans.length && fl.trans[fl.lyrIdx]) return "" + fl.trans[fl.lyrIdx];
        if (fl.showRomaji && fl.lyrIdx < fl.romaji.length && fl.romaji[fl.lyrIdx]) return "" + fl.romaji[fl.lyrIdx];
        return fl.nextLine;
    }
    readonly property bool visibleNow: fl.active && !fl.gameOn && (fl.curLine.length > 0 || (fl.playing && fl.fallbackTrack.length > 0))

    PanelWindow {
        id: lWin
        visible: fl.visibleNow
        anchors { left: true; right: true; bottom: true }
        implicitHeight: 96
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:lyrics-pill"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        // 100% click-through so it never blocks work underneath
        mask: Region {}

        Rectangle {
            id: pill
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 18 }
            width: Math.min(parent.width - 120, Math.max(260, col.implicitWidth + 44))
            height: col.implicitHeight + 22
            radius: Math.min(26, height / 2)
            color: Tok.alpha(Tok.surface, Tok.light ? 0.94 : 0.90)
            border.width: 1; border.color: Tok.alpha(Tok.accent, 0.35)
            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

            Column {
                id: col
                anchors.centerIn: parent
                spacing: 3
                width: Math.min(lWin.width - 164, Math.max(mainTxt.implicitWidth, subTxt.implicitWidth))

                IndText {
                    id: mainTxt
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, lWin.width - 170)
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: fl.curLine.length ? fl.curLine : ("♪  " + fl.fallbackTrack)
                    sz: 16; font.weight: Font.Bold
                    color: Tok.ink
                    transform: Translate { id: lineSlide; y: 0 }

                    onTextChanged: {
                        if (!Tok.reducedMotion) linePop.restart();
                    }
                    ParallelAnimation {
                        id: linePop
                        NumberAnimation { target: mainTxt; property: "opacity"; from: 0.25; to: 1.0; duration: 220; easing.type: Easing.OutCubic }
                        NumberAnimation { target: lineSlide; property: "y"; from: 6; to: 0; duration: 220; easing.type: Easing.OutCubic }
                    }
                }
                IndText {
                    id: subTxt
                    visible: fl.subLine.length > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, lWin.width - 190)
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: fl.subLine
                    sz: 12; font.weight: Font.Medium
                    color: fl.showTrans || fl.showRomaji ? Tok.accent : Tok.ink3
                }
            }
        }
    }
}
