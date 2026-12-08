// sea-shell 9.0 — Instant Replay Clip Trimmer & Share Card (Tok v2).
// Trim sea-replay.sh / wf-recorder clips losslessly, size for Discord (<10 MB / <25 MB),
// export animated WebP, copy file, send to sea-phone, or share via LAN QR.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

Scope {
    id: rt
    property bool active: false
    property var uiFor: function (scr) { return 1 }
    property var clips: []
    property var current: null
    property real startSec: 0
    property real endSec: 30
    property bool busy: false
    property string statusMsg: ""
    property string lastOut: ""
    signal closed()

    readonly property string scriptPath: Qt.resolvedUrl("sea-replay-trim.py").toString().replace("file://", "")

    function open(pathOpt) {
        rt.statusMsg = "";
        rt.lastOut = "";
        rt.active = true;
        listProc.running = false;
        listProc.running = true;
    }
    function close() {
        rt.active = false;
        rt.closed();
    }
    function toggle() { if (rt.active) rt.close(); else rt.open("") }

    function selectClip(c) {
        rt.current = c;
        rt.startSec = 0;
        rt.endSec = Math.max(1, c ? (c.duration || 30) : 30);
        rt.statusMsg = "";
        rt.lastOut = "";
    }

    function fmtSec(s) {
        var m = Math.floor(s / 60);
        var rem = (s - m * 60).toFixed(1);
        return (m < 10 ? "0" : "") + m + ":" + (parseFloat(rem) < 10 ? "0" : "") + rem;
    }

    function runExport(preset) {
        if (!rt.current || rt.busy) return;
        rt.busy = true;
        rt.statusMsg = "Exporting " + preset + "…";
        trimProc.command = ["python3", rt.scriptPath, "trim", rt.current.path, rt.startSec.toFixed(2), rt.endSec.toFixed(2), preset];
        trimProc.running = false;
        trimProc.running = true;
    }

    Process {
        id: listProc
        command: ["python3", rt.scriptPath, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    rt.clips = j.clips || [];
                    if (rt.clips.length > 0) rt.selectClip(rt.clips[0]);
                } catch (e) { rt.clips = []; }
            }
        }
    }

    Process {
        id: trimProc
        stdout: StdioCollector {
            onStreamFinished: {
                rt.busy = false;
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j.ok) {
                        rt.lastOut = j.output || "";
                        rt.statusMsg = "Saved " + (j.name || "clip") + " (" + j.size_mb + " MB)";
                    } else {
                        rt.statusMsg = "Error: " + (j.error || "export failed");
                    }
                } catch (e) { rt.statusMsg = "Export finished"; }
            }
        }
    }

    PanelWindow {
        id: win
        visible: rt.active
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:replaytrim"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: rt.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        MouseArea { anchors.fill: parent; onClicked: rt.close() }

        FocusScope {
            anchors.fill: parent; focus: rt.active
            Keys.onEscapePressed: rt.close()
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 700)
            height: bodyCol.implicitHeight + 36
            radius: Tok.rDrop
            color: Tok.surface
            border.width: 1; border.color: Tok.hairline

            MouseArea { anchors.fill: parent }

            Column {
                id: bodyCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 18; rightMargin: 18 }
                spacing: 14

                // Header
                Row {
                    width: parent.width; spacing: 10
                    Rectangle {
                        width: 36; height: 36; radius: 12; color: Tok.primaryContainer
                        Sym { anchors.centerIn: parent; text: "movie_edit"; sz: 20; color: Tok.containerInk }
                    }
                    Column {
                        width: parent.width - 82; spacing: 1; anchors.verticalCenter: parent.verticalCenter
                        Text { text: "Replay Clip Trimmer"; color: Tok.ink; font.pixelSize: 16; font.family: Tok.sans; font.weight: Font.DemiBold }
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: rt.current ? (rt.current.name + " · " + rt.current.width + "×" + rt.current.height + " · " + rt.current.size_mb + " MB") : "No clips found in ~/Videos/Recordings"
                            color: Tok.ink2; font.pixelSize: 11; font.family: Tok.mono
                        }
                    }
                    Rectangle {
                        width: 30; height: 30; radius: 15; color: Tok.wellFill
                        Sym { anchors.centerIn: parent; text: "close"; sz: 16; color: Tok.ink2 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: rt.close() }
                    }
                }

                // Recent clips horizontal strip
                Flickable {
                    visible: rt.clips.length > 0
                    width: parent.width; height: 74
                    contentWidth: stripRow.implicitWidth
                    clip: true
                    Row {
                        id: stripRow; spacing: 8
                        Repeater {
                            model: rt.clips
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool sel: !!(rt.current && rt.current.path === modelData.path)
                                width: 132; height: 70; radius: Tok.rRow
                                color: sel ? Tok.primaryContainer : Tok.wellFill
                                border.width: sel ? 2 : 1; border.color: sel ? Tok.accent : Tok.hairline
                                clip: true
                                Image {
                                    anchors.fill: parent; anchors.margins: 2
                                    source: modelData.thumb ? Tok.fileUrl(modelData.thumb) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    opacity: 0.55
                                }
                                Column {
                                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 6 }
                                    Text {
                                        width: parent.width; elide: Text.ElideMiddle
                                        text: modelData.name; color: Tok.ink; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.DemiBold
                                    }
                                    Text {
                                        text: rt.fmtSec(modelData.duration || 0) + " · " + modelData.size_mb + " MB"
                                        color: Tok.ink2; font.pixelSize: 9; font.family: Tok.mono
                                    }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: rt.selectClip(modelData) }
                            }
                        }
                    }
                }

                // Preview frame + range readout
                Rectangle {
                    visible: rt.current !== null
                    width: parent.width; height: 196; radius: Tok.rPod; color: Tok.sunken; clip: true
                    Image {
                        anchors.fill: parent
                        source: (rt.current && rt.current.thumb) ? Tok.fileUrl(rt.current.thumb) : ""
                        fillMode: Image.PreserveAspectFit
                    }
                    Rectangle {
                        anchors { bottom: parent.bottom; right: parent.right; margins: 10 }
                        width: spanTxt.implicitWidth + 18; height: 26; radius: 13
                        color: Tok.alpha(Tok.surface, 0.88)
                        Text {
                            id: spanTxt; anchors.centerIn: parent
                            text: rt.fmtSec(rt.startSec) + "  →  " + rt.fmtSec(rt.endSec) + "  (" + Math.max(0.5, rt.endSec - rt.startSec).toFixed(1) + "s)"
                            color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; font.weight: Font.DemiBold
                        }
                    }
                }

                // Start & End trim sliders
                Column {
                    visible: rt.current !== null
                    width: parent.width; spacing: 6
                    DropSlider {
                        width: parent.width
                        icon: "first_page"
                        readout: rt.fmtSec(rt.startSec)
                        value: rt.current && rt.current.duration > 0 ? rt.startSec / rt.current.duration : 0
                        onMoved: v => {
                            var dur = (rt.current && rt.current.duration > 0) ? rt.current.duration : 30;
                            rt.startSec = Math.min(rt.endSec - 0.5, Math.max(0, v * dur));
                        }
                    }
                    DropSlider {
                        width: parent.width
                        icon: "last_page"
                        fill: Tok.seaTone
                        readout: rt.fmtSec(rt.endSec)
                        value: rt.current && rt.current.duration > 0 ? rt.endSec / rt.current.duration : 1
                        onMoved: v => {
                            var dur = (rt.current && rt.current.duration > 0) ? rt.current.duration : 30;
                            rt.endSec = Math.max(rt.startSec + 0.5, Math.min(dur, v * dur));
                        }
                    }
                }

                // Export presets
                Row {
                    visible: rt.current !== null
                    width: parent.width; spacing: 8
                    Repeater {
                        model: [
                            { k: "lossless",  i: "bolt",         l: "Lossless Trim" },
                            { k: "discord10", i: "forum",        l: "Discord <10 MB" },
                            { k: "discord25", i: "hd",           l: "Discord <25 MB" },
                            { k: "webp",      i: "gif_box",      l: "Looping WebP" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            width: (parent.width - 24) / 4; height: 38; radius: 19
                            color: rt.busy ? Tok.wellFill : (exMa.containsMouse ? Tok.accent : Tok.primaryContainer)
                            opacity: rt.busy ? 0.55 : 1.0
                            Behavior on color { ColorAnimation { duration: Tok.mFast } }
                            Row {
                                anchors.centerIn: parent; spacing: 6
                                Sym { text: modelData.i; sz: 15; color: exMa.containsMouse ? Tok.accentInk : Tok.containerInk; anchors.verticalCenter: parent.verticalCenter }
                                Text { text: modelData.l; color: exMa.containsMouse ? Tok.accentInk : Tok.containerInk; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                            }
                            MouseArea {
                                id: exMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: rt.runExport(modelData.k)
                            }
                        }
                    }
                }

                // Status + instant share buttons
                Row {
                    visible: rt.statusMsg !== "" || rt.current !== null
                    width: parent.width; spacing: 8
                    Text {
                        width: parent.width - 230; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter
                        text: rt.statusMsg !== "" ? rt.statusMsg : "Exports save beside the original in ~/Videos/Recordings"
                        color: rt.lastOut !== "" ? Tok.ok : Tok.ink2
                        font.pixelSize: 11; font.family: Tok.mono
                    }
                    Rectangle {
                        width: 108; height: 30; radius: 15; color: Tok.wellFill
                        Row {
                            anchors.centerIn: parent; spacing: 5
                            Sym { text: "smartphone"; sz: 14; color: Tok.ink }
                            Text { text: "To Phone"; color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var p = rt.lastOut || (rt.current ? rt.current.path : "");
                                if (p) Quickshell.execDetached(["sh", Qt.resolvedUrl("sea-phone.sh").toString().replace("file://", ""), "send", p]);
                            }
                        }
                    }
                    Rectangle {
                        width: 106; height: 30; radius: 15; color: Tok.wellFill
                        Row {
                            anchors.centerIn: parent; spacing: 5
                            Sym { text: "qr_code_2"; sz: 14; color: Tok.ink }
                            Text { text: "LAN QR"; color: Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var p = rt.lastOut || (rt.current ? rt.current.path : "");
                                if (p) {
                                    Quickshell.execDetached(["python3", Qt.resolvedUrl("sea-dropzone.py").toString().replace("file://", ""), "add", p]);
                                    Quickshell.execDetached(["qs", "-c", "sea-shell", "ipc", "call", "dropzone", "open"]);
                                    rt.close();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
