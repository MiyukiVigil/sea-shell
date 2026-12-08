// Settings → Currents (9.0). Signal-driven When -> Then auto-shifting desktop modes.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

ColumnLayout {
    id: pg
    property int tabIdx: 38
    visible: root.tab === 38
    Layout.fillWidth: true
    spacing: 14

    property var rules: []
    property string statusMsg: ""
    readonly property string scriptPath: Qt.resolvedUrl("sea-currents.py").toString().replace("file://", "")

    function reload() {
        listProc.running = false;
        listProc.running = true;
    }

    function saveRules(next) {
        pg.rules = next;
        saveProc.command = ["python3", pg.scriptPath, "save", JSON.stringify(next)];
        saveProc.running = false;
        saveProc.running = true;
    }

    function toggleRule(idx) {
        var next = pg.rules.slice();
        if (idx < 0 || idx >= next.length) return;
        var copy = Object.assign({}, next[idx]);
        copy.enabled = !copy.enabled;
        next[idx] = copy;
        pg.saveRules(next);
    }

    function summaryWhen(w) {
        if (!w) return "Any condition";
        var parts = [];
        if (w.ssid_contains) parts.push("Wi-Fi contains '" + w.ssid_contains + "'");
        if (w.bt_contains) parts.push("Bluetooth '" + w.bt_contains + "'");
        if (w.ac === false) parts.push("On battery");
        if (w.ac === true) parts.push("Plugged in");
        if (w.hour_after !== undefined) parts.push("After " + w.hour_after + ":00");
        if (w.app_in && w.app_in.length) parts.push("App: " + w.app_in.join(", "));
        return parts.join(" · ") || "Custom trigger";
    }

    function summaryThen(t) {
        if (!t) return "";
        var parts = [];
        if (t.privacy_guard) parts.push("Privacy Guard");
        if (t.fan) parts.push("Fans: " + t.fan);
        if (t.focus) parts.push("Focus: " + t.focus);
        if (t.night_light) parts.push("Night Light");
        if (t.soundscape_stop) parts.push("Pause Soundscape");
        if (t.audio_scene) parts.push("Audio: " + t.audio_scene);
        return parts.join(" · ");
    }

    onVisibleChanged: if (visible) pg.reload()
    Component.onCompleted: if (visible) pg.reload()

    Process {
        id: listProc
        command: ["python3", pg.scriptPath, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j && j.ok) pg.rules = j.rules || [];
                } catch (e) {}
            }
        }
    }

    Process {
        id: saveProc
        stdout: StdioCollector {
            onStreamFinished: pg.statusMsg = "Saved Currents rules"
        }
    }

    MacHeaderCard {
        icon: "waves"
        badgeColor: "#0097A7"
        title: "Currents"
        description: "Automatically shift Focus, Privacy Guard, fans, audio scenes, and lighting when your Wi-Fi, battery, time, or active app changes."
    }

    Section { title: "Automation rules"; icon: "bolt" }
    MacList {
        Repeater {
            model: pg.rules
            delegate: Item {
                required property var modelData
                required property int index
                Layout.fillWidth: true
                implicitHeight: 68

                ColumnLayout {
                    anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 12
                        Sym {
                            text: modelData.enabled ? "waves" : "pause_circle"
                            sz: 20
                            color: modelData.enabled ? Tok.accent : Tok.ink3
                            Layout.alignment: Qt.AlignVCenter
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 2
                            Text {
                                text: modelData.name || modelData.id
                                color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: 600
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                            Text {
                                text: "When: " + pg.summaryWhen(modelData.when)
                                color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                            Text {
                                text: "Then: " + pg.summaryThen(modelData.then)
                                color: Tok.seaTone; font.pixelSize: 11; font.family: Tok.mono
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                        }
                        Toggle {
                            on: !!modelData.enabled
                            onToggled: pg.toggleRule(index)
                        }
                    }
                    MacDivider { visible: index < pg.rules.length - 1 }
                }
            }
        }
    }

    Section { title: "Quick preset"; icon: "add_circle" }
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        Chip {
            label: "Add Work Wi-Fi Cloak"
            icon: "wifi_lock"
            onPicked: {
                var next = pg.rules.slice();
                next.push({
                    id: "work-" + Date.now(),
                    name: "Office Wi-Fi Cloak",
                    enabled: true,
                    when: { ssid_contains: "office" },
                    then: { privacy_guard: true, fan: "quiet" }
                });
                pg.saveRules(next);
            }
        }
        Chip {
            label: "Reload"
            icon: "refresh"
            onPicked: pg.reload()
        }
        Item { Layout.fillWidth: true }
        Text {
            visible: pg.statusMsg !== ""
            text: pg.statusMsg
            color: Tok.ok; font.pixelSize: 11; font.family: Tok.sans
        }
    }
}
