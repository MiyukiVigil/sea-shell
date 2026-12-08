// sea-shell — Navigator AI Sidebar (Ollama · Gemini · Claude)
// Slide-over panel wired directly to Sea Lens (Clipboard), DevHub (Git/Ports), and ScratchNotes.
// Lazy-loaded by ShellMain so it uses 0 MB RAM until opened (Super+Shift+I or Control Center).
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: nav
    property var shellRoot: null
    property bool open: false
    signal closeRequested()

    anchors { top: true; bottom: true; right: true }
    margins { top: 44; bottom: 14; right: 14 }
    implicitWidth: 424
    color: "transparent"
    visible: nav.open
    WlrLayershell.namespace: "sea-shell:navigator"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: nav.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    readonly property string navScript: Quickshell.env("HOME") + "/.config/quickshell/sea-shell/sea-navigator.py"
    property string provider: "ollama"
    property string model: "llama3.2"
    property string ollamaUrl: "http://127.0.0.1:11434"
    property bool hasKey: false
    property var ollamaModels: []
    property bool showConfig: false
    property bool busy: false
    property string errText: ""
    property var contexts: []   // [{ kind, label, text }]
    property var messages: []   // [{ role: "user"|"assistant", text, saved, actions }]
    property var ranActions: ({}) // key "msgIdx:actIdx" -> true

    Process {
        id: histProc
        running: true
        command: ["python3", nav.navScript, "history"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j.ok && Array.isArray(j.messages) && j.messages.length > 0 && nav.messages.length === 0) {
                        nav.messages = j.messages;
                        chatList.positionViewAtEnd();
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: cfgProc
        running: true
        command: ["python3", nav.navScript, "config"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j.provider) nav.provider = j.provider;
                    if (j.model) nav.model = j.model;
                    if (j.ollama_url) nav.ollamaUrl = j.ollama_url;
                    nav.hasKey = !!j.has_key;
                    nav.ollamaModels = j.ollama_models || [];
                } catch (e) {}
            }
        }
    }

    Process {
        id: ctxProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j.ok && j.text) {
                        var next = nav.contexts.filter(function(c) { return c.kind !== j.kind; });
                        next.push({ kind: j.kind, label: j.label || j.kind, text: j.text });
                        nav.contexts = next;
                        nav.errText = "";
                    } else if (j.error) {
                        nav.errText = j.error;
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: askProc
        stdout: StdioCollector {
            onStreamFinished: {
                nav.busy = false;
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j.ok && j.reply) {
                        nav.messages = nav.messages.concat([{ role: "assistant", text: j.reply, saved: false, actions: j.actions || [] }]);
                        nav.errText = "";
                    } else {
                        nav.errText = j.error || "Request failed";
                    }
                } catch (e) {
                    nav.errText = "Could not parse Navigator response";
                }
                chatList.positionViewAtEnd();
            }
        }
    }

    function attachContext(kind) {
        ctxProc.running = false;
        ctxProc.command = ["python3", nav.navScript, "context", kind];
        ctxProc.running = true;
    }

    function sendPrompt() {
        var q = inputBox.text.trim();
        if (!q || nav.busy) return;
        inputBox.text = "";
        nav.errText = "";
        var updated = nav.messages.concat([{ role: "user", text: q, saved: false }]);
        nav.messages = updated;
        nav.busy = true;
        var payload = JSON.stringify({ messages: updated.slice(-14), contexts: nav.contexts });
        askProc.running = false;
        askProc.command = ["sh", "-c", "printf '%s' \"$1\" | python3 \"$2\" ask", "--", payload, nav.navScript];
        askProc.running = true;
        chatList.positionViewAtEnd();
    }

    function saveReplyToNotes(idx) {
        if (idx < 0 || idx >= nav.messages.length) return;
        var txt = nav.messages[idx].text || "";
        if (!txt) return;
        Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | python3 \"$2\" save-note", "--", txt, nav.navScript]);
        var copy = nav.messages.slice();
        copy[idx] = { role: copy[idx].role, text: copy[idx].text, saved: true, actions: copy[idx].actions || [] };
        nav.messages = copy;
    }

    function runDesktopAction(msgIdx, actIdx, act) {
        if (!act) return;
        Quickshell.execDetached(["python3", nav.navScript, "run-action", JSON.stringify({ action: act.action, args: act.args || {} })]);
        var next = Object.assign({}, nav.ranActions);
        next[msgIdx + ":" + actIdx] = true;
        nav.ranActions = next;
    }

    function clearChat() {
        nav.messages = [];
        nav.contexts = [];
        nav.ranActions = ({});
        nav.errText = "";
        Quickshell.execDetached(["python3", nav.navScript, "clear-history"]);
    }

    function saveSettings(newProv, newModel, newUrl, newKey) {
        var patch = { provider: newProv, model: newModel, ollama_url: newUrl };
        if (newKey !== "") patch.api_key = newKey;
        nav.provider = newProv;
        nav.model = newModel;
        nav.ollamaUrl = newUrl;
        if (newKey !== "") nav.hasKey = true;
        Quickshell.execDetached(["python3", nav.navScript, "set-config", JSON.stringify(patch)]);
        nav.showConfig = false;
    }

    Glass {
        anchors.fill: parent
        sheet: true
        radius: Tok.rDrop
        border.width: 1
        border.color: Tok.hairline

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            // ---- Header ----
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Rectangle {
                    width: 34; height: 34; radius: 12
                    color: Tok.primaryContainer
                    Sym { anchors.centerIn: parent; text: "auto_awesome"; sz: 18; color: Tok.accent }
                }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 1
                    Text { text: "Navigator"; color: Tok.ink; font.pixelSize: 15; font.weight: Font.Bold; font.family: Tok.sans }
                    Text {
                        text: nav.provider + " · " + (nav.model || "default")
                        color: Tok.ink2; font.pixelSize: 11; font.family: Tok.mono; elide: Text.ElideRight; Layout.fillWidth: true
                    }
                }
                Repeater {
                    model: [
                        { k: "cfg",   i: nav.showConfig ? "tune" : "settings", t: "Configure" },
                        { k: "clear", i: "delete_sweep", t: "Clear chat" },
                        { k: "close", i: "close", t: "Close" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        width: 30; height: 30; radius: 15
                        color: (modelData.k === "cfg" && nav.showConfig) ? Tok.primaryContainer
                             : (hbMa.containsMouse ? Tok.podFill : Tok.wellFill)
                        Sym { anchors.centerIn: parent; text: modelData.i; sz: 16; color: (modelData.k === "cfg" && nav.showConfig) ? Tok.containerInk : Tok.ink2 }
                        MouseArea {
                            id: hbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.k === "cfg") nav.showConfig = !nav.showConfig;
                                else if (modelData.k === "clear") nav.clearChat();
                                else nav.closeRequested();
                            }
                        }
                    }
                }
            }

            // ---- Inline Provider / Model Settings Drawer ----
            Rectangle {
                visible: nav.showConfig
                Layout.fillWidth: true
                implicitHeight: cfgCol.implicitHeight + 20
                radius: Tok.rPod
                color: Tok.wellFill
                ColumnLayout {
                    id: cfgCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                    spacing: 8
                    Row {
                        spacing: 6
                        Repeater {
                            model: ["ollama", "gemini", "claude"]
                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool sel: provField.value === modelData
                                height: 26; radius: 13; width: pt.implicitWidth + 18
                                color: sel ? Tok.accent : Tok.podFill
                                Text { id: pt; anchors.centerIn: parent; text: modelData; color: sel ? Tok.accentInk : Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        provField.value = modelData;
                                        if (modelData === "ollama" && nav.ollamaModels.length > 0) mdlInput.text = nav.ollamaModels[0];
                                        else if (modelData === "gemini") mdlInput.text = "gemini-2.5-flash";
                                        else if (modelData === "claude") mdlInput.text = "claude-sonnet-4-20250514";
                                    }
                                }
                            }
                        }
                    }
                    Item { id: provField; property string value: nav.provider; visible: false }
                    Rectangle {
                        Layout.fillWidth: true; height: 32; radius: 10; color: Tok.podFill
                        TextInput {
                            id: mdlInput; anchors { fill: parent; margins: 8 }
                            text: nav.model; color: Tok.ink; font.pixelSize: 12; font.family: Tok.mono; verticalAlignment: TextInput.AlignVCenter
                        }
                    }
                    Rectangle {
                        visible: provField.value === "ollama"
                        Layout.fillWidth: true; height: 32; radius: 10; color: Tok.podFill
                        TextInput {
                            id: urlInput; anchors { fill: parent; margins: 8 }
                            text: nav.ollamaUrl; color: Tok.ink; font.pixelSize: 12; font.family: Tok.mono; verticalAlignment: TextInput.AlignVCenter
                        }
                    }
                    Rectangle {
                        visible: provField.value !== "ollama"
                        Layout.fillWidth: true; height: 32; radius: 10; color: Tok.podFill
                        TextInput {
                            id: keyInput; anchors { fill: parent; margins: 8 }
                            echoMode: TextInput.Password; color: Tok.ink; font.pixelSize: 12; font.family: Tok.mono; verticalAlignment: TextInput.AlignVCenter
                        }
                        Text {
                            visible: keyInput.text === ""; anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                            text: nav.hasKey ? "API key saved (leave blank to keep)" : "Paste API key (or set env var)"
                            color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true; height: 30; radius: 15; color: Tok.accent
                        Text { anchors.centerIn: parent; text: "Save provider"; color: Tok.accentInk; font.pixelSize: 12; font.weight: Font.DemiBold; font.family: Tok.sans }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: nav.saveSettings(provField.value, mdlInput.text.trim(), urlInput.text.trim(), keyInput.text.trim()) }
                    }
                }
            }

            // ---- Live sea-shell Context Chips ----
            Flow {
                Layout.fillWidth: true; spacing: 6
                Repeater {
                    model: [
                        { k: "screen",    i: "screenshot_monitor", l: "Window" },
                        { k: "clipboard", i: "content_paste",      l: "Clipboard" },
                        { k: "git",       i: "commit",             l: "Git Diff" },
                        { k: "ports",     i: "lan",                l: "Ports" },
                        { k: "notes",     i: "sticky_note_2",      l: "Notes" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool attached: nav.contexts.some(function(c) { return c.kind === modelData.k; })
                        height: 26; radius: 13; width: cr.implicitWidth + 16
                        color: attached ? Tok.primaryContainer : (cm.containsMouse ? Tok.podFill : Tok.wellFill)
                        Row {
                            id: cr; anchors.centerIn: parent; spacing: 4
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: modelData.i; sz: 13; color: attached ? Tok.accent : Tok.ink2 }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.l; color: attached ? Tok.containerInk : Tok.ink; font.pixelSize: 11; font.family: Tok.sans; font.weight: attached ? Font.DemiBold : Font.Medium }
                        }
                        MouseArea {
                            id: cm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (attached) nav.contexts = nav.contexts.filter(function(c) { return c.kind !== modelData.k; });
                                else nav.attachContext(modelData.k);
                            }
                        }
                    }
                }
            }

            // ---- Error Banner ----
            Rectangle {
                visible: nav.errText !== ""
                Layout.fillWidth: true; implicitHeight: errLbl.implicitHeight + 14; radius: 10; color: Tok.critWash
                Text { id: errLbl; anchors { fill: parent; margins: 7 } text: nav.errText; color: Tok.crit; font.pixelSize: 11; font.family: Tok.sans; wrapMode: Text.WordWrap }
            }

            // ---- Chat History ----
            ListView {
                id: chatList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                model: nav.messages
                boundsBehavior: Flickable.StopAtBounds

                Text {
                    anchors.centerIn: parent
                    width: parent.width - 32
                    visible: nav.messages.length === 0 && !nav.busy
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: "Attach Window, Clipboard, Git Diff, Ports, or Notes above — ask Navigator or tell it to tile windows, play a soundscape, or start Focus Reef."
                    color: Tok.ink3; font.pixelSize: 12; font.family: Tok.sans
                }

                delegate: Rectangle {
                    id: msgDelegate
                    required property var modelData
                    required property int index
                    readonly property bool isUser: modelData.role === "user"
                    width: chatList.width
                    implicitHeight: msgCol.implicitHeight + 18
                    radius: Tok.rPod
                    color: isUser ? Tok.primaryContainer : Tok.wellFill

                    Column {
                        id: msgCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 9 }
                        spacing: 6
                        Text {
                            width: parent.width
                            text: modelData.text
                            color: isUser ? Tok.containerInk : Tok.ink
                            font.pixelSize: 12; font.family: Tok.sans
                            wrapMode: Text.WordWrap
                            textFormat: Text.PlainText
                        }
                        Flow {
                            visible: !isUser && Array.isArray(modelData.actions) && modelData.actions.length > 0
                            width: parent.width
                            spacing: 6
                            Repeater {
                                model: Array.isArray(modelData.actions) ? modelData.actions : []
                                delegate: Rectangle {
                                    required property var modelData
                                    required property int index
                                    readonly property int actIdx: index
                                    readonly property bool done: !!nav.ranActions[msgDelegate.index + ":" + actIdx]
                                    height: 26; radius: 13; width: actRow.implicitWidth + 16
                                    color: done ? Tok.okWash : (actMa.containsMouse ? Tok.accent : Tok.primaryContainer)
                                    Row {
                                        id: actRow; anchors.centerIn: parent; spacing: 5
                                        Sym {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: done ? "check" : (modelData.icon || "bolt"); sz: 13
                                            color: done ? Tok.ok : (actMa.containsMouse ? Tok.accentInk : Tok.accent)
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: done ? ("Ran · " + modelData.label) : modelData.label
                                            color: done ? Tok.ok : (actMa.containsMouse ? Tok.accentInk : Tok.containerInk)
                                            font.pixelSize: 11; font.family: Tok.sans; font.weight: Font.DemiBold
                                        }
                                    }
                                    MouseArea {
                                        id: actMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: nav.runDesktopAction(msgDelegate.index, actIdx, modelData)
                                    }
                                }
                            }
                        }
                        Row {
                            visible: !isUser
                            spacing: 6
                            Rectangle {
                                height: 24; radius: 12; width: cpRow.implicitWidth + 14; color: Tok.podFill
                                Row {
                                    id: cpRow; anchors.centerIn: parent; spacing: 4
                                    Sym { anchors.verticalCenter: parent.verticalCenter; text: "content_copy"; sz: 12; color: Tok.ink2 }
                                    Text { anchors.verticalCenter: parent.verticalCenter; text: "Copy"; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Quickshell.execDetached(["wl-copy", "--", modelData.text]) }
                            }
                            Rectangle {
                                height: 24; radius: 12; width: snRow.implicitWidth + 14; color: modelData.saved ? Tok.okWash : Tok.podFill
                                Row {
                                    id: snRow; anchors.centerIn: parent; spacing: 4
                                    Sym { anchors.verticalCenter: parent.verticalCenter; text: modelData.saved ? "check" : "note_add"; sz: 12; color: modelData.saved ? Tok.ok : Tok.ink2 }
                                    Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.saved ? "Saved" : "To Notes"; color: modelData.saved ? Tok.ok : Tok.ink2; font.pixelSize: 11; font.family: Tok.sans }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: nav.saveReplyToNotes(index) }
                            }
                        }
                    }
                }
            }

            // ---- Thinking indicator ----
            Row {
                visible: nav.busy; spacing: 6
                Sym { anchors.verticalCenter: parent.verticalCenter; text: "progress_activity"; sz: 14; color: Tok.accent }
                Text { anchors.verticalCenter: parent.verticalCenter; text: "Navigator is thinking…"; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans }
            }

            // ---- Composer ----
            Rectangle {
                Layout.fillWidth: true
                height: 44
                radius: 22
                color: Tok.wellFill
                border.width: inputBox.activeFocus ? 1 : 0
                border.color: Tok.alpha(Tok.accent, 0.55)
                RowLayout {
                    anchors { fill: parent; leftMargin: 14; rightMargin: 6 }
                    spacing: 6
                    Item {
                        Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                        TextInput {
                            id: inputBox
                            anchors.fill: parent
                            verticalAlignment: TextInput.AlignVCenter
                            color: Tok.ink
                            selectionColor: Tok.primaryContainer
                            selectedTextColor: Tok.containerInk
                            font.pixelSize: 12; font.family: Tok.sans
                            focus: nav.open
                            Keys.onReturnPressed: nav.sendPrompt()
                            Keys.onEnterPressed: nav.sendPrompt()
                            Keys.onEscapePressed: nav.closeRequested()
                        }
                        Text {
                            visible: inputBox.text === ""
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Ask Navigator… (Enter to send)"
                            color: Tok.ink3; font.pixelSize: 12; font.family: Tok.sans
                        }
                    }
                    Rectangle {
                        width: 32; height: 32; radius: 16
                        color: (inputBox.text.trim() !== "" && !nav.busy) ? Tok.accent : Tok.podFill
                        Sym { anchors.centerIn: parent; text: "arrow_upward"; sz: 17; color: (inputBox.text.trim() !== "" && !nav.busy) ? Tok.accentInk : Tok.ink3 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: nav.sendPrompt() }
                    }
                }
            }
        }
    }
}
