// sea-shell — Tok v2 Sound & Per-App PipeWire Mixer dropdown.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

Column {
    id: ad
    property var shellRoot: null
    property var audioSink: null
    property int volPct: 0
    property int expandedStreamId: -1
    property string soundscapeMode: ""
    property bool soundscapeOn: false
    property bool micChecking: false
    property string micCheckMsg: ""
    spacing: 8

    readonly property string scapeScript: Qt.resolvedUrl("sea-soundscape.py").toString().replace("file://", "")
    readonly property string scenesScript: Qt.resolvedUrl("sea-audio-scenes.py").toString().replace("file://", "")

    Process {
        id: scapeStatusProc
        running: true
        command: ["python3", ad.scapeScript, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    ad.soundscapeOn = !!j.running;
                    ad.soundscapeMode = j.mode || "";
                } catch (e) {}
            }
        }
    }
    Process {
        id: micCheckProc
        command: ["python3", ad.scenesScript, "mic-check", "3"]
        stdout: StdioCollector {
            onStreamFinished: {
                ad.micChecking = false;
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    ad.micCheckMsg = j.ok ? "Playing back 3s test…" : (j.error || "Check failed");
                } catch (e) { ad.micCheckMsg = "Done"; }
                micClearTimer.restart();
            }
        }
    }
    Timer { id: micClearTimer; interval: 3500; onTriggered: ad.micCheckMsg = "" }

    function toggleSoundscape(mode) {
        if (ad.soundscapeOn && ad.soundscapeMode === mode) {
            ad.soundscapeOn = false;
            Quickshell.execDetached(["python3", ad.scapeScript, "stop"]);
        } else {
            ad.soundscapeOn = true;
            ad.soundscapeMode = mode;
            Quickshell.execDetached(["python3", ad.scapeScript, "start", mode, "0.35"]);
        }
    }

    DropHeader {
        icon: (ad.audioSink && ad.audioSink.muted) ? "volume_off" : "volume_up"
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        title: "Sound"
        status: (ad.audioSink && ad.audioSink.muted)
            ? "Muted"
            : (Pipewire.defaultAudioSink && shellRoot ? "Playing on " + shellRoot.sinkLabel(Pipewire.defaultAudioSink) : "No output")
        tone: (ad.audioSink && ad.audioSink.muted) ? "warn" : "neutral"
        value: ad.volPct + "%"
    }

    // ---- Master Output + Mic sliders pod ----
    Rectangle {
        width: parent.width
        implicitHeight: sCol.implicitHeight + 16
        radius: Tok.rPod
        color: Tok.wellFill
        Column {
            id: sCol
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
            spacing: 8
            DropSlider {
                width: parent.width
                value: ad.audioSink ? ad.audioSink.volume : 0
                muted: !!(ad.audioSink && ad.audioSink.muted)
                iconClickable: true
                icon: muted ? "volume_off" : (value < 0.5 ? "volume_down" : "volume_up")
                readout: muted ? "Mute" : ad.volPct + "%"
                onIconClicked: if (ad.audioSink) ad.audioSink.muted = !ad.audioSink.muted
                onMoved: v => { if (ad.audioSink) { ad.audioSink.muted = false; ad.audioSink.volume = v } }
            }
            DropSlider {
                visible: !!(shellRoot && shellRoot.micSource && shellRoot.micSource.audio)
                width: parent.width
                value: shellRoot ? shellRoot.micVol : 0
                muted: !!(shellRoot && shellRoot.micMuted)
                iconClickable: true
                icon: muted ? "mic_off" : "mic"
                fill: muted ? Tok.crit : Tok.seaTone
                readout: muted ? "Mute" : Math.round(value * 100) + "%"
                onIconClicked: if (shellRoot) shellRoot.micToggle()
                onMoved: v => {
                    if (shellRoot && shellRoot.micSource && shellRoot.micSource.audio) {
                        shellRoot.micSource.audio.muted = false;
                        shellRoot.micSource.audio.volume = v;
                    }
                }
            }
        }
    }

    // ---- Output devices pod ----
    Column {
        width: parent.width; spacing: 4
        DropSection {
            text: "Output"
            note: shellRoot && shellRoot.sinks.length > 1 ? shellRoot.sinks.length + " devices" : ""
        }
        Rectangle {
            width: parent.width
            implicitHeight: sinkCol.implicitHeight + 8
            radius: Tok.rPod; color: Tok.wellFill
            Item {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 4; rightMargin: 4 }
                height: sinkCol.implicitHeight
                GlideHighlight { id: sinkGlide; fill: Tok.podFill; rad: Tok.rRow }
                Column {
                    id: sinkCol
                    width: parent.width
                    spacing: 3
                    Repeater {
                        model: shellRoot ? shellRoot.sinks : []
                        delegate: DropRow {
                            required property var modelData
                            readonly property string nm: (modelData.name || "").toLowerCase()
                            glide: sinkGlide
                            icon: nm.indexOf("bluez") >= 0 ? "headphones" : nm.indexOf("hdmi") >= 0 ? "tv" : nm.indexOf("usb") >= 0 ? "speaker" : "laptop_chromebook"
                            label: shellRoot ? shellRoot.sinkLabel(modelData) : ""
                            sub: shellRoot ? shellRoot.sinkCard(modelData) : ""
                            current: !!Pipewire.defaultAudioSink && Pipewire.defaultAudioSink.id === modelData.id
                            value: shellRoot ? shellRoot.audioFmtBadge(modelData.name) : ""
                            onClicked: Pipewire.preferredDefaultAudioSink = modelData
                        }
                    }
                }
            }
        }
    }

    // ---- Bluetooth codec pills ----
    Column {
        visible: !!(shellRoot && shellRoot.audioBtSink !== null)
        width: parent.width; spacing: 4
        DropSection { text: "Bluetooth codec" }
        Flow {
            width: parent.width; spacing: 6
            Repeater {
                model: (shellRoot && shellRoot.audioBtSink) ? shellRoot.audioBtSink.bt_codecs : []
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool on: modelData.active
                    implicitHeight: 26; implicitWidth: ccT.implicitWidth + 18; radius: 13
                    color: on ? Tok.accent : (ccMa.containsMouse ? Tok.podFill : Tok.wellFill)
                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                    Text { id: ccT; anchors.centerIn: parent; text: modelData.codec; color: on ? Tok.accentInk : Tok.ink2; font.pixelSize: 11; font.family: Tok.sans; font.weight: on ? Font.Bold : Font.Medium }
                    MouseArea { id: ccMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: if (shellRoot && shellRoot.audioBtSink) shellRoot.audioSetCodec(shellRoot.audioBtSink.name, modelData.profile) }
                }
            }
        }
    }

    // ---- Per-app mixer ----
    Column {
        visible: !!(shellRoot && shellRoot.streams.length > 0)
        width: parent.width; spacing: 6
        DropSection {
            text: "Apps"
            note: shellRoot && shellRoot.streams.length > 0 ? shellRoot.streams.length + " active" : ""
        }
        Repeater {
            model: shellRoot ? shellRoot.streams : []
            delegate: Rectangle {
                id: appCard
                required property var modelData
                readonly property bool isMuted: !!(modelData.audio && modelData.audio.muted)
                readonly property bool routingOpen: ad.expandedStreamId === modelData.id
                width: parent.width
                implicitHeight: appCol.implicitHeight + 14
                radius: Tok.rPod; color: Tok.wellFill
                Column {
                    id: appCol
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                    spacing: 6
                    Row {
                        width: parent.width; height: 22; spacing: 6
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - appChip.width - 8; elide: Text.ElideRight
                            text: shellRoot ? shellRoot.streamName(appCard.modelData) : ""
                            color: appCard.isMuted ? Tok.ink3 : Tok.ink
                            font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold
                        }
                        Rectangle {
                            id: appChip; anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: acRow.implicitWidth + 14; height: 22; radius: 11
                            color: appCard.routingOpen ? Tok.accent : (acMa.containsMouse ? Tok.pillBg : Tok.podFill)
                            Row {
                                id: acRow; anchors.centerIn: parent; spacing: 3
                                Sym { anchors.verticalCenter: parent.verticalCenter; text: appCard.routingOpen ? "expand_less" : "arrow_forward"; sz: 12; color: appCard.routingOpen ? Tok.accentInk : Tok.accent }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: shellRoot ? shellRoot.audioSinkLabelOf(appCard.modelData.id) : ""; color: appCard.routingOpen ? Tok.accentInk : Tok.ink2; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.Medium }
                            }
                            MouseArea {
                                id: acMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!shellRoot) return;
                                    if (shellRoot.sinks.length > 2) ad.expandedStreamId = appCard.routingOpen ? -1 : appCard.modelData.id;
                                    else shellRoot.audioCycleRouteById(appCard.modelData.id);
                                }
                            }
                        }
                    }
                    Flow {
                        visible: appCard.routingOpen && shellRoot && shellRoot.sinks.length > 1
                        width: parent.width; spacing: 5
                        Repeater {
                            model: shellRoot ? shellRoot.sinks : []
                            delegate: Rectangle {
                                required property var modelData
                                implicitHeight: 24; implicitWidth: skLbl.implicitWidth + 14; radius: 12
                                color: skMa.containsMouse ? Tok.accent : Tok.podFill
                                Text { id: skLbl; anchors.centerIn: parent; text: shellRoot ? shellRoot.sinkLabel(modelData) : ""; color: skMa.containsMouse ? Tok.accentInk : Tok.ink; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.Medium }
                                MouseArea {
                                    id: skMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (shellRoot) shellRoot.audioRoute(appCard.modelData.id, modelData.name);
                                        ad.expandedStreamId = -1;
                                    }
                                }
                            }
                        }
                    }
                    DropSlider {
                        width: parent.width; height: 28
                        value: appCard.modelData.audio ? appCard.modelData.audio.volume : 0
                        muted: appCard.isMuted
                        iconClickable: true
                        icon: appCard.isMuted ? "volume_off" : "graphic_eq"
                        readout: appCard.isMuted ? "Mute" : Math.round(value * 100) + "%"
                        onIconClicked: if (appCard.modelData.audio) appCard.modelData.audio.muted = !appCard.modelData.audio.muted
                        onMoved: v => { if (appCard.modelData.audio) { appCard.modelData.audio.muted = false; appCard.modelData.audio.volume = v } }
                    }
                }
            }
        }
    }

    // ---- 9.0 Coastal Focus Soundscapes + 3s Pre-Call Mic Check ----
    Column {
        width: parent.width; spacing: 6
        DropSection {
            text: "Focus soundscape & mic check"
            note: ad.micCheckMsg !== "" ? ad.micCheckMsg : (ad.soundscapeOn ? ("Playing " + ad.soundscapeMode) : "Procedural · offline")
        }
        Row {
            width: parent.width; spacing: 6
            Repeater {
                model: [
                    { k: "surf",  i: "waves",       l: "Surf" },
                    { k: "rain",  i: "rainy",       l: "Rain" },
                    { k: "brown", i: "graphic_eq",  l: "Brown" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool on: ad.soundscapeOn && ad.soundscapeMode === modelData.k
                    width: (parent.width - 102) / 3; height: 32; radius: 16
                    color: on ? Tok.primaryContainer : (scMa.containsMouse ? Tok.podFill : Tok.wellFill)
                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                    Row {
                        anchors.centerIn: parent; spacing: 4
                        Sym { anchors.verticalCenter: parent.verticalCenter; text: modelData.i; sz: 14; color: on ? Tok.containerInk : Tok.ink2 }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.l; color: on ? Tok.containerInk : Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: on ? Font.DemiBold : Font.Medium }
                    }
                    MouseArea {
                        id: scMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: ad.toggleSoundscape(modelData.k)
                    }
                }
            }
            Rectangle {
                width: 84; height: 32; radius: 16
                color: ad.micChecking ? Tok.alpha(Tok.warn, 0.24) : (mcMa.containsMouse ? Tok.pillBg : Tok.wellFill)
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                Row {
                    anchors.centerIn: parent; spacing: 4
                    Sym { anchors.verticalCenter: parent.verticalCenter; text: ad.micChecking ? "hearing" : "mic"; sz: 14; color: ad.micChecking ? Tok.warn : Tok.seaTone }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: ad.micChecking ? "3s…" : "Mic test"; color: ad.micChecking ? Tok.warn : Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.Medium }
                }
                MouseArea {
                    id: mcMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (ad.micChecking) return;
                        ad.micChecking = true;
                        ad.micCheckMsg = "Recording 3s…";
                        micCheckProc.running = false;
                        micCheckProc.running = true;
                    }
                }
            }
        }
    }
}
