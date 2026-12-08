// sea-shell — App Menu Command Search HUD (Super+/).
// Fuzzy-searches EVERY menu item of the currently focused app via sea-appmenu (com.canonical.dbusmenu)
// and invokes the chosen action directly — macOS Help Menu Search for Linux.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

Scope {
    id: hud
    property bool shown: false
    property string query: ""
    property string appName: ""
    property string appClass: ""
    property int appPid: 0
    property var allItems: []      // [{ label, path, parts, shortcut }]
    property int sel: 0

    function cleanAppName(rawApp, rawClass) {
        var cands = [rawClass || "", rawApp || ""];
        for (var i = 0; i < cands.length; i++) {
            var c = ("" + cands[i]).trim();
            if (!c.length) continue;
            try {
                var e = DesktopEntries.heuristicLookup(c);
                if (e && e.name && ("" + e.name).length) return "" + e.name;
            } catch (err) {}
        }
        var raw = ("" + (rawClass || rawApp || "")).trim();
        if (!raw.length) return "";
        // Strip reverse-DNS prefixes and long base64/profile tokens (e.g. org.mozilla.firefox.L2hvbWU...)
        var parts = raw.split(".").filter(function(p) {
            if (!p.length) return false;
            // Drop trailing base64 / opaque profile hash segments
            if (p.length >= 18 && /^[A-Za-z0-9+/_=-]+$/.test(p)) return false;
            return true;
        });
        var name = parts.length ? parts[parts.length - 1] : raw;
        if (name.length > 24) name = name.slice(0, 24);
        return name.charAt(0).toUpperCase() + name.slice(1);
    }

    readonly property var filtered: {
        var q = (hud.query || "").trim().toLowerCase();
        var src = hud.allItems || [];
        if (!q) return src.slice(0, 18);
        var hits = [];
        for (var i = 0; i < src.length; i++) {
            var it = src[i];
            var hay = (it.label + " " + it.path).toLowerCase();
            var idx = hay.indexOf(q);
            if (idx >= 0) {
                hits.push({ item: it, score: idx === 0 ? 100 : (it.label.toLowerCase().indexOf(q) === 0 ? 90 : 60 - idx) });
            } else {
                // subsequence fuzzy match
                var qi = 0;
                for (var c = 0; c < hay.length && qi < q.length; c++) if (hay.charAt(c) === q.charAt(qi)) qi++;
                if (qi === q.length) hits.push({ item: it, score: 25 });
            }
        }
        hits.sort(function(a, b) { return b.score - a.score; });
        var out = [];
        for (var j = 0; j < Math.min(18, hits.length); j++) out.push(hits[j].item);
        return out;
    }

    readonly property string appmenuSh: Qt.resolvedUrl("sea-appmenu.sh").toString().replace("file://", "")

    function open() {
        hud.query = "";
        hud.sel = 0;
        hud.allItems = [];
        hud.appName = "";
        hud.appClass = "";
        hud.appPid = 0;
        hud.shown = true;
        // One-shot refresh so HUD works with the bar strip / resident daemon off.
        refreshProc.running = false;
        refreshProc.running = true;
    }
    function close() { hud.shown = false; }
    function toggle() { hud.shown ? close() : open(); }

    function runItem(it) {
        if (!it || !it.parts) return;
        hud.close();
        var bin = Qt.resolvedUrl("sea-appmenu").toString().replace("file://", "");
        var args = [bin, "--invoke", it.parts];
        if (hud.appPid > 0) { args.push("--pid"); args.push(String(hud.appPid)); }
        Quickshell.execDetached(args);
    }

    Process {
        id: refreshProc
        command: ["sh", hud.appmenuSh, "--once", "--write"]
        stdout: StdioCollector { /* discard JSON on stdout; --write updates the cache file */ }
        onExited: {
            fetchProc.running = false;
            fetchProc.running = true;
        }
    }

    Process {
        id: fetchProc
        command: ["python3", "-c",
            "import json,os,pathlib\n" +
            "def flatten(nodes, trail=None, out=None):\n" +
            "    if trail is None: trail=[]\n" +
            "    if out is None: out=[]\n" +
            "    for n in (nodes or []):\n" +
            "        if not isinstance(n, dict) or n.get('sep') or n.get('type')=='separator': continue\n" +
            "        lbl=(n.get('label') or '').replace('_','').strip()\n" +
            "        kids=n.get('items') or n.get('children') or []\n" +
            "        if kids:\n" +
            "            flatten(kids, trail + ([lbl] if lbl else []), out)\n" +
            "        elif lbl and n.get('enabled', True) is not False:\n" +
            "            sc=n.get('key') or n.get('shortcut') or ''\n" +
            "            if isinstance(sc, list): sc='+'.join(str(x) for x in sc)\n" +
            "            full = trail + [lbl]\n" +
            "            out.append({'label': lbl, 'path': ' › '.join(trail), 'parts': '/'.join(full), 'shortcut': str(sc)})\n" +
            "    return out\n" +
            "p = pathlib.Path(os.path.expanduser('~/.cache/sea-shell/appmenu.json'))\n" +
            "data = {}\n" +
            "if p.is_file():\n" +
            "    try: data = json.loads(p.read_text())\n" +
            "    except Exception: pass\n" +
            "app = data.get('app') or ''\n" +
            "cls = data.get('class') or ''\n" +
            "pid = int(data.get('pid') or 0)\n" +
            "items = flatten(data.get('menus') or data.get('items') or [])\n" +
            "print(json.dumps({'app': app, 'class': cls, 'pid': pid, 'items': items}))\n"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    hud.appClass = j["class"] || "";
                    hud.appName = hud.cleanAppName(j.app || "", j["class"] || "");
                    hud.appPid = j.pid || 0;
                    hud.allItems = j.items || [];
                    hud.sel = 0;
                } catch (e) {}
            }
        }
    }

    SurfaceMotion { id: motion; opened: hud.shown; reduced: Tok.reducedMotion }

    PanelWindow {
        id: win
        readonly property real ui: Tok.uiFor(win.screen)
        readonly property bool live: hud.shown || motion.presenting
        visible: live
        anchors { top: true; left: true; bottom: true; right: true }
        implicitWidth: 1; implicitHeight: 1
        mask: live ? allIn : noIn
        Region { id: noIn }
        Region { id: allIn; item: win.contentItem }
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:appmenuhud"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: hud.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        Binding { target: win.contentItem; property: "scale"; value: win.ui }

        Rectangle {
            anchors.centerIn: parent
            width: win.width / win.ui; height: win.height / win.ui
            color: Qt.rgba(0, 0, 0, Tok.light ? 0.22 : 0.42)
            opacity: motion.progress
            MouseArea { anchors.fill: parent; onClicked: hud.close() }

            Glass {
                sheet: true
                clip: true
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.round(parent.height * 0.16)
                width: 520
                height: Math.min(460, col.implicitHeight + 28)
                radius: Tok.rDrop
                scale: 0.96 + 0.04 * motion.progress
                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    id: col
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                    spacing: 10

                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 42; radius: 21
                        color: Tok.wellFill; border.width: 1; border.color: Tok.accent
                        clip: true
                        RowLayout {
                            anchors { fill: parent; leftMargin: 14; rightMargin: 10 }
                            spacing: 8
                            Text { text: "menu_open"; font.family: "Material Symbols Rounded"; font.pixelSize: 18; color: Tok.accent }
                            TextInput {
                                id: qIn
                                Layout.fillWidth: true
                                Layout.minimumWidth: 80
                                clip: true
                                text: hud.query
                                color: Tok.ink; font.family: Tok.sans; font.pixelSize: 14
                                focus: hud.shown
                                onTextChanged: { hud.query = text; hud.sel = 0; }
                                Keys.onEscapePressed: hud.close()
                                Keys.onUpPressed: hud.sel = Math.max(0, hud.sel - 1)
                                Keys.onDownPressed: hud.sel = Math.min(Math.max(0, hud.filtered.length - 1), hud.sel + 1)
                                Keys.onReturnPressed: if (hud.filtered.length > 0) hud.runItem(hud.filtered[hud.sel])
                                Keys.onEnterPressed: if (hud.filtered.length > 0) hud.runItem(hud.filtered[hud.sel])
                                Text {
                                    visible: qIn.text === ""
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                    text: hud.appName ? ("Search " + hud.appName + " commands…") : "Search focused app menu commands…"
                                    elide: Text.ElideRight
                                    color: Tok.ink3; font.family: Tok.sans; font.pixelSize: 13
                                }
                            }
                            Rectangle {
                                visible: hud.appName !== ""
                                implicitHeight: 22
                                implicitWidth: Math.min(136, appBadge.implicitWidth + 16)
                                Layout.maximumWidth: 136
                                radius: 11
                                color: Tok.primaryContainer
                                clip: true
                                IndText {
                                    id: appBadge
                                    anchors { left: parent.left; right: parent.right; leftMargin: 8; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: hud.appName; sz: Tok.tLabel; font.weight: Font.DemiBold; color: Tok.containerInk
                                }
                            }
                        }
                    }

                    Flickable {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(378, Math.max(46, listCol.implicitHeight))
                        clip: true
                        contentWidth: width
                        contentHeight: listCol.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        Item {
                            width: parent.width; height: listCol.implicitHeight
                            GlideHighlight { id: amGlide; fill: Tok.podFill; rad: Tok.rRow; z: 0 }
                            Column {
                                id: listCol
                                width: parent.width; spacing: 2; z: 1
                                Repeater {
                                    model: hud.filtered
                                    delegate: Rectangle {
                                        id: amRow
                                        required property var modelData
                                        required property int index
                                        readonly property bool active: hud.sel === index
                                        width: listCol.width; height: 38; radius: Tok.rRow
                                        color: active ? Tok.primaryContainer : "transparent"
                                        RowLayout {
                                            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                                            spacing: 8
                                            IndText {
                                                text: modelData.label; sz: Tok.tDense; font.weight: Font.Medium
                                                color: amRow.active ? Tok.containerInk : Tok.ink
                                                elide: Text.ElideRight; Layout.fillWidth: true
                                            }
                                            IndText {
                                                visible: (modelData.path || "") !== ""
                                                text: modelData.path; sz: Tok.tLabel
                                                color: amRow.active ? Tok.alpha(Tok.containerInk, 0.78) : Tok.ink3
                                            }
                                            Rectangle {
                                                visible: (modelData.shortcut || "") !== ""
                                                implicitHeight: 20; implicitWidth: scT.implicitWidth + 10; radius: 6
                                                color: amRow.active ? Tok.alpha(Tok.containerInk, 0.14) : Tok.wellFill
                                                IndText { id: scT; anchors.centerIn: parent; text: modelData.shortcut || ""; sz: 10; mono: true
                                                    color: amRow.active ? Tok.containerInk : Tok.ink3 }
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onEntered: { hud.sel = index; amGlide.track(amRow); }
                                            onExited: amGlide.leave(amRow)
                                            onClicked: hud.runItem(modelData)
                                        }
                                    }
                                }
                                IndText {
                                    visible: hud.filtered.length === 0
                                    width: listCol.width; height: 44
                                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                    text: hud.allItems.length === 0 ? "Focused app exposes no global menu items" : "No matching menu command"
                                    sz: Tok.tData; color: Tok.ink3
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
