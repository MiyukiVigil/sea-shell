// Settings → Extensions (9.0). Manage declarative `~/.config/sea-shell/extensions/` (`sea-ext`).
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

ColumnLayout {
    id: pg
    property int tabIdx: 39
    visible: root.tab === 39
    Layout.fillWidth: true
    spacing: 14

    property var exts: []
    property string extRoot: "~/.config/sea-shell/extensions"
    property string runOutput: ""
    property string newId: ""
    readonly property string scriptPath: Qt.resolvedUrl("sea-ext.py").toString().replace("file://", "")

    function reload() {
        listProc.running = false;
        listProc.running = true;
    }

    function setEnabled(id, on) {
        Quickshell.execDetached(["python3", pg.scriptPath, on ? "enable" : "disable", id]);
        refreshDelay.restart();
    }

    function testRun(id) {
        pg.runOutput = "Running " + id + "…";
        runProc.command = ["python3", pg.scriptPath, "run", id];
        runProc.running = false;
        runProc.running = true;
    }

    function scaffoldNew() {
        var slug = pg.newId.trim().toLowerCase().replace(/[^a-z0-9_-]/g, "-");
        if (slug.length < 2) slug = "sample-pill";
        pg.newId = "";
        scaffProc.command = ["python3", pg.scriptPath, "scaffold", slug, "bar-pill"];
        scaffProc.running = false;
        scaffProc.running = true;
    }

    onVisibleChanged: if (visible) pg.reload()
    Component.onCompleted: if (visible) pg.reload()

    Timer { id: refreshDelay; interval: 220; onTriggered: pg.reload() }

    Process {
        id: listProc
        command: ["python3", pg.scriptPath, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j && j.ok) {
                        pg.exts = j.extensions || [];
                        pg.extRoot = j.root || pg.extRoot;
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: runProc
        stdout: StdioCollector {
            onStreamFinished: pg.runOutput = text.trim() || "(no output)"
        }
    }

    Process {
        id: scaffProc
        stdout: StdioCollector {
            onStreamFinished: {
                pg.runOutput = "Scaffolded extension: " + text.trim();
                pg.reload();
            }
        }
    }

    MacHeaderCard {
        icon: "extension"
        badgeColor: "#34C759"
        title: "Extensions (sea-ext)"
        description: "Drop lightweight manifest.json extensions into ~/.config/sea-shell/extensions/ for custom bar pills, launcher providers, and Sea Lens detectors."
    }

    Section { title: "Installed extensions"; icon: "widgets" }
    MacList {
        Item {
            visible: pg.exts.length === 0
            Layout.fillWidth: true; implicitHeight: 68
            ColumnLayout {
                anchors.centerIn: parent; spacing: 3
                Text { text: "No user extensions installed yet"; color: Tok.ink2; font.pixelSize: 13; font.family: Tok.sans; font.weight: 500; Layout.alignment: Qt.AlignHCenter }
                Text { text: "Click Scaffold below to generate a starter bar-pill extension"; color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans; Layout.alignment: Qt.AlignHCenter }
            }
        }

        Repeater {
            model: pg.exts
            delegate: Item {
                required property var modelData
                required property int index
                Layout.fillWidth: true; implicitHeight: 62
                ColumnLayout {
                    anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 10
                        Sym { text: modelData.icon || "extension"; sz: 20; color: modelData.valid ? Tok.accent : Tok.crit }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            Text {
                                text: (modelData.name || modelData.id) + "  ·  " + (modelData.kind || "unknown") + "  v" + (modelData.version || "0.1.0")
                                color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: 600
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                            Text {
                                text: modelData.valid ? (modelData.description || modelData.dir || "") : ("Invalid manifest: " + (modelData.error || ""))
                                color: modelData.valid ? Tok.ink3 : Tok.crit; font.pixelSize: 11; font.family: Tok.sans
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                        }
                        Chip { label: "Test"; icon: "play_arrow"; onPicked: pg.testRun(modelData.id) }
                        Toggle { on: !!modelData.enabled; onToggled: pg.setEnabled(modelData.id, !modelData.enabled) }
                    }
                    MacDivider { visible: index < pg.exts.length - 1 }
                }
            }
        }
    }

    Section { title: "Create & manage"; icon: "construction" }
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        Rectangle {
            Layout.fillWidth: true; implicitHeight: 36; radius: Tok.r
            color: Tok.wellFill; border.width: 1; border.color: idIn.activeFocus ? Tok.accent : Tok.hairline
            TextInput {
                id: idIn; anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                verticalAlignment: TextInput.AlignVCenter
                color: Tok.ink; font.pixelSize: 12; font.family: Tok.mono
                text: pg.newId
                onTextChanged: pg.newId = text
                onAccepted: pg.scaffoldNew()
                Text { anchors.verticalCenter: parent.verticalCenter; visible: !idIn.text; text: "my-bar-pill"; color: Tok.ink3; font.pixelSize: 12; font.family: Tok.mono }
            }
        }
        Chip { label: "Scaffold"; icon: "add"; onPicked: pg.scaffoldNew() }
        Chip {
            label: "Open Folder"
            icon: "folder_open"
            onPicked: Quickshell.execDetached(["sh", Qt.resolvedUrl("sea-files-launch.sh").toString().replace("file://", ""), pg.extRoot])
        }
    }

    Rectangle {
        visible: pg.runOutput !== ""
        Layout.fillWidth: true; implicitHeight: outTxt.implicitHeight + 16; radius: Tok.rRow
        color: Tok.wellFill
        Text {
            id: outTxt; anchors { fill: parent; margins: 8 }
            text: pg.runOutput; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.mono; wrapMode: Text.WrapAnywhere
        }
    }
}
