// Settings → Desktop. Built the first time it is opened; see PageLoader in settings.qml.
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    property int tabIdx: 21
    visible: root.tab === 21; Layout.fillWidth: true; spacing: 14

    MacHeaderCard {
        icon: "wallpaper"
        badgeColor: "#30B0C7"
        title: "Wallpaper & Desktop"
        description: "Pick wallpapers, configure desktop widgets, and assign actions to Hot Corners."
    }

    Section { title: "Wallpaper"; icon: "wallpaper" }
    MacList {
        MacNavRow {
            icon: "photo_library"; badgeColor: "#30B0C7"
            title: "Open Visual Wallpaper Picker"
            subtitle: "Browse your wallpaper library, collections, and video wallpapers"
            onActivated: { root.run("qs -p " + root.repo + "/wallpaper.qml & disown"); root.closePanel() }
        }
        MacDivider { insetLeft: 58 }
        MacNavRow {
            icon: "tune"; badgeColor: "#AF52DE"
            title: "Wallpaper Folder, Transitions & Auto-Rotate"
            subtitle: "Set wallpaper directory, switch effects, day/night pairs, and moving wallpaper options"
            onActivated: { root.apSubTab = 1; root.showTab(4) }
        }
    }

    Section { title: "Arranging"; icon: "drag_pan" }
    Text {
        text: "Drag widgets to arrange them; hold Shift to pin them over busy wallpaper areas."
        color: theme.faint; font.pixelSize: 11; font.family: Tok.sans
        wrapMode: Text.WordWrap
        Layout.leftMargin: 14; Layout.rightMargin: 14; Layout.fillWidth: true
    }
    ToggleCard {
        icon: "visibility"
        title: "Object awareness"
        desc: "Keeps widgets off busy parts of the wallpaper while arranging, and softens grounds over subjects."
        on: root.dtAware
        onToggled: root.dtRun(["--aware", root.dtAware ? "off" : "on"])
    }
    RowLayout {
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; spacing: 10
        Chip {
            label: root.dtEditing ? "Arranging" : "Arrange"
            icon: "drag_pan"
            on: root.dtEditing
            onPicked: {
                root.dtEditing = !root.dtEditing;
                root.dtIpc(root.dtEditing ? "start" : "done");
            }
        }
        Chip {
            label: "Follow wallpaper: " + root.dtAuto
            icon: "auto_awesome_motion"
            on: root.dtAuto !== "off"
            onPicked: {
                var o = ["rescue", "arrange", "off"];
                var i = o.indexOf(root.dtAuto);
                root.dtRun(["--auto", o[(i + 1) % o.length]]);
            }
        }
        Item { Layout.fillWidth: true }
    }

    Section { title: "Hot corners"; icon: "picture_in_picture_alt" }
    Text {
        text: "Rest the pointer in a corner of the screen to open something. Corners are off in games and fullscreen apps, and where two monitors meet."
        color: theme.faint; font.pixelSize: 11; font.family: Tok.sans
        wrapMode: Text.WordWrap
        Layout.leftMargin: 14; Layout.rightMargin: 14; Layout.fillWidth: true
    }
    Repeater {
        model: [{ k: "tl", l: "Top left" }, { k: "tr", l: "Top right" },
                { k: "bl", l: "Bottom left" }, { k: "br", l: "Bottom right" }]
        delegate: RowLayout {
            id: cornerRow
            required property var modelData
            readonly property string current: (root.apHotCorners || {})[modelData.k] || ""
            Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; spacing: 10
            Text {
                Layout.preferredWidth: 84
                text: cornerRow.modelData.l
                color: theme.text; font.pixelSize: 12; font.family: Tok.sans
            }
            Flow {
                Layout.fillWidth: true; spacing: 6
                Repeater {
                    model: [{ k: "", l: "Off", i: "block" }, { k: "overview", l: "Overview", i: "grid_view" },
                            { k: "launcher", l: "Launcher", i: "apps" }, { k: "dashboard", l: "Dashboard", i: "space_dashboard" },
                            { k: "notif", l: "Notifications", i: "notifications" }, { k: "widgets", l: "Widgets", i: "widgets" }]
                    delegate: Chip {
                        required property var modelData
                        label: modelData.l; icon: modelData.i
                        on: cornerRow.current === modelData.k
                        onPicked: root.hotCornerSet(cornerRow.modelData.k, modelData.k)
                    }
                }
            }
        }
    }

    Section { title: "On the desktop"; icon: "widgets" }
    Text {
        visible: root.dtItems.length === 0
        text: "Nothing yet"
        color: theme.faint; font.pixelSize: 11; font.family: Tok.sans
        Layout.leftMargin: 14
    }
    Repeater {
        model: root.dtItems
        delegate: ColumnLayout {
            id: dtRow
            required property var modelData
            required property int index
            readonly property string lookVal: modelData.look || "card"
            readonly property bool hasClassic: ["clock", "weather", "media", "system"].indexOf(modelData.kind) >= 0
            readonly property bool isClassic: lookVal === "classic" && hasClassic
            Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14
            spacing: 8
            Rectangle {
                visible: dtRow.index > 0
                Layout.fillWidth: true; Layout.bottomMargin: 2
                implicitHeight: 1; color: theme.a(theme.line, 0.7)
            }
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Text {
                    text: ({ "clock": "schedule", "weather": "partly_cloudy_day",
                             "media": "graphic_eq", "system": "monitor_heart",
                             "calendar": "calendar_month", "battery": "battery_full",
                             "network": "wifi", "notifications": "notifications",
                             "photo": "photo_library", "quote": "format_quote",
                             "ai": "auto_awesome", "github": "commit",
                             "pomodoro": "timer", "clipboard": "content_paste",
                             "tide": "waves", "launch": "apps" })[dtRow.modelData.kind] || "widgets"
                    renderType: Text.NativeRendering; font.family: "Material Symbols Rounded"; font.pixelSize: 17
                    color: theme.sub
                }
                Text {
                    text: dtRow.modelData.kind === "launch"
                          ? (dtRow.modelData.label || "Shortcut")
                          : (({ "clock": "Clock", "weather": "Weather", "media": "Music",
                                "system": "System", "calendar": "Calendar", "battery": "Batteries",
                                "network": "Network", "notifications": "Notifications",
                                "photo": "Photos", "quote": "Quote", "ai": "AI usage",
                                "github": "GitHub", "pomodoro": "Focus", "clipboard": "Clipboard",
                                "tide": "Tide pool" })[dtRow.modelData.kind] || Tok.cap(dtRow.modelData.kind))
                    color: theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; font.family: root.apFont
                }
                Text {
                    text: dtRow.modelData.id || ""
                    color: theme.faint; font.pixelSize: 11; font.family: Tok.sans
                }
                Item { Layout.fillWidth: true }
                Chip {
                    label: dtRow.modelData.pinned ? "Pinned" : "Free"
                    icon: dtRow.modelData.pinned ? "push_pin" : "open_in_full"
                    on: !!dtRow.modelData.pinned
                    onPicked: root.dtRun([dtRow.modelData.pinned ? "--unpin" : "--pin",
                                          "" + dtRow.modelData.id])
                }
                Chip {
                    label: "Remove"; icon: "close"
                    onPicked: root.dtRun(["--remove", "" + dtRow.modelData.id])
                }
            }
            Flow {
                visible: dtRow.modelData.kind !== "launch"
                Layout.fillWidth: true; Layout.leftMargin: 25
                spacing: 6
                Chip {
                    visible: dtRow.modelData.kind !== "photo"
                    label: Tok.cap(dtRow.lookVal)
                    icon: dtRow.lookVal === "card" ? "crop_square" : "texture"
                    onPicked: {
                        var o = dtRow.hasClassic ? ["card", "glass", "clear", "classic"] : ["card", "glass", "clear"];
                        var i = o.indexOf(dtRow.lookVal);
                        root.dtRun(["--set", "" + dtRow.modelData.id, "--look", o[(i + 1) % o.length]]);
                    }
                }
                Chip {
                    visible: dtRow.modelData.kind === "photo"
                    label: Tok.cap(dtRow.modelData.src || "wallpapers")
                    icon: "folder"
                    onPicked: {
                        var o = ["wallpapers", "pictures", "screenshots"];
                        var i = o.indexOf(dtRow.modelData.src || "wallpapers");
                        root.dtRun(["--set", "" + dtRow.modelData.id, "--src", o[(i + 1) % o.length]]);
                    }
                }
                Chip {
                    visible: dtRow.modelData.kind === "clock" && !dtRow.isClassic
                    label: Tok.cap(dtRow.modelData.face || "dial")
                    icon: "schedule"
                    onPicked: {
                        var o = ["dial", "cookie", "digital", "stacked"];
                        var i = o.indexOf(dtRow.modelData.face || "dial");
                        root.dtRun(["--set", "" + dtRow.modelData.id, "--face", o[(i + 1) % o.length]]);
                    }
                }
                Chip {
                    label: Tok.cap(dtRow.modelData.size || (dtRow.modelData.kind === "clock" ? "small" : "medium"))
                    icon: "photo_size_select_small"
                    onPicked: {
                        var o = ["small", "medium", "large"];
                        var cur = dtRow.modelData.size || (dtRow.modelData.kind === "clock" ? "small" : "medium");
                        var i = o.indexOf(cur);
                        root.dtRun(["--set", "" + dtRow.modelData.id, "--size", o[(i + 1) % o.length]]);
                    }
                }
                Chip {
                    visible: dtRow.isClassic
                    label: Tok.cap(dtRow.modelData.ground || "rule")
                    icon: "layers"
                    onPicked: {
                        var o = ["rule", "panel", "bare"];
                        var i = o.indexOf(dtRow.modelData.ground || "rule");
                        root.dtRun(["--set", "" + dtRow.modelData.id, "--ground", o[(i + 1) % o.length]]);
                    }
                }
                Chip {
                    visible: dtRow.isClassic
                    label: Tok.cap(dtRow.modelData.tone || "accent")
                    icon: "palette"
                    onPicked: {
                        var o = ["accent", "frost", "green", "amber", "red", "plain"];
                        var i = o.indexOf(dtRow.modelData.tone || "accent");
                        root.dtRun(["--set", "" + dtRow.modelData.id, "--tone", o[(i + 1) % o.length]]);
                    }
                }
                Chip {
                    visible: dtRow.isClassic
                    label: Tok.cap(dtRow.modelData.align || "left")
                    icon: "format_align_left"
                    onPicked: {
                        var o = ["left", "centre", "right"];
                        var i = o.indexOf(dtRow.modelData.align || "left");
                        root.dtRun(["--set", "" + dtRow.modelData.id, "--align", o[(i + 1) % o.length]]);
                    }
                }
            }
        }
    }

    Section { title: "Add"; icon: "add_circle" }
    Flow {
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; spacing: 6
        Repeater {
            model: [{ k: "clock",         l: "Clock",         i: "schedule" },
                    { k: "weather",       l: "Weather",       i: "partly_cloudy_day" },
                    { k: "system",        l: "System",        i: "monitor_heart" },
                    { k: "media",         l: "Music",         i: "graphic_eq" },
                    { k: "calendar",      l: "Calendar",      i: "calendar_month" },
                    { k: "battery",       l: "Batteries",     i: "battery_full" },
                    { k: "network",       l: "Network",       i: "wifi" },
                    { k: "notifications", l: "Notifications", i: "notifications" },
                    { k: "photo",         l: "Photos",        i: "photo_library" },
                    { k: "quote",         l: "Quote",         i: "format_quote" },
                    { k: "ai",            l: "AI usage",      i: "auto_awesome" },
                    { k: "github",        l: "GitHub",        i: "commit" },
                    { k: "pomodoro",      l: "Focus",         i: "timer" },
                    { k: "clipboard",     l: "Clipboard",     i: "content_paste" },
                    { k: "tide",          l: "Tide pool",     i: "waves" }]
            delegate: Chip {
                required property var modelData
                label: modelData.l; icon: modelData.i
                onPicked: root.dtRun(["--add-" + modelData.k])
            }
        }
    }
    Rectangle {
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14
        height: 30; radius: Tok.r
        color: theme.a(theme.line, 0.45)
        border.width: 1; border.color: theme.a(theme.line, 0.9)
        TextInput {
            id: dtIn
            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            color: theme.text; font.pixelSize: 12; font.family: root.apFont
            selectByMouse: true
            onTextChanged: root.dtQuery = text
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left; anchors.leftMargin: 10
            visible: dtIn.text.length === 0
            text: "Search installed applications"
            color: theme.faint; font.pixelSize: 11; font.family: Tok.sans
        }
    }
    Repeater {
        model: root.dtApps
        delegate: RowLayout {
            required property var modelData
            Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14
            spacing: 10
            IconImage {
                implicitSize: 18
                source: Quickshell.iconPath(modelData.icon, true)
            }
            Text {
                text: modelData.name || ""
                color: theme.text; font.pixelSize: 12; font.family: root.apFont
            }
            Item { Layout.fillWidth: true }
            Chip {
                label: "Add"; icon: "add"
                onPicked: root.dtRun(["--add-entry", "" + modelData.id,
                                      "--label", "" + modelData.name,
                                      "--icon", "" + (modelData.icon || modelData.id)])
            }
        }
    }

    // ---- Playful & Ambient Toys (opt-in, 0 MB idle when off) ----
    Section { title: "Playful & Ambient"; icon: "auto_awesome" }
    property bool   funCompOn: false
    property string funSpecies: "bunny"
    property bool   funWxOn: false
    property string funWxMode: "auto"
    FileView {
        path: Quickshell.env("HOME") + "/.config/sea-shell/fun.json"
        watchChanges: true; printErrors: false
        function apply() {
            try {
                var j = JSON.parse(text() || "{}");
                funCompOn = !!j.companionOn;
                if (j.companionSpecies) funSpecies = "" + j.companionSpecies;
                funWxOn = !!j.weatherLayerOn;
                if (j.weatherLayerMode) funWxMode = "" + j.weatherLayerMode;
            } catch (e) {}
        }
        Component.onCompleted: apply()
        onLoaded: apply()
        onFileChanged: reload()
    }
    RowLayout {
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; spacing: 10
        ColumnLayout {
            Layout.fillWidth: true; spacing: 1
            Text { text: "Desktop Sea Companion"; color: theme.text; font.pixelSize: 12; font.weight: 500; font.family: Tok.sans }
            Text { text: "Interactive Sea Bunny, Spirit Koi, Moon Jelly, or Axolotl that reacts to music & temps (Super+Alt+K)"; color: theme.faint; font.pixelSize: 11; font.family: Tok.sans; wrapMode: Text.WordWrap; Layout.fillWidth: true }
        }
        Toggle { on: funCompOn; onToggled: Quickshell.execDetached(["qs", "-c", "sea-shell", "ipc", "call", "companion", "toggle"]) }
    }
    Flow {
        visible: funCompOn
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; spacing: 6
        Repeater {
            model: [
                { id: "bunny",     l: "Sea Bunny" },
                { id: "koi",       l: "Spirit Koi" },
                { id: "jellyfish", l: "Moon Jelly" },
                { id: "axolotl",   l: "Axolotl" }
            ]
            delegate: Chip {
                required property var modelData
                label: modelData.l; on: funSpecies === modelData.id
                onPicked: Quickshell.execDetached(["qs", "-c", "sea-shell", "ipc", "call", "companion", "species", modelData.id])
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; spacing: 10
        ColumnLayout {
            Layout.fillWidth: true; spacing: 1
            Text { text: "Live Weather Layer & Workspace Ripples"; color: theme.text; font.pixelSize: 12; font.weight: 500; font.family: Tok.sans }
            Text { text: "Ambient rain, snow, or sea foam behind windows + subtle workspace switch ripples (Super+Alt+E)"; color: theme.faint; font.pixelSize: 11; font.family: Tok.sans; wrapMode: Text.WordWrap; Layout.fillWidth: true }
        }
        Toggle { on: funWxOn; onToggled: Quickshell.execDetached(["qs", "-c", "sea-shell", "ipc", "call", "weatherlayer", "toggle"]) }
    }
    Flow {
        visible: funWxOn
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; spacing: 6
        Repeater {
            model: [{ id: "auto", l: "Auto (Live Weather)" }, { id: "rain", l: "Rain" }, { id: "snow", l: "Snow" }, { id: "foam", l: "Sea Foam" }]
            delegate: Chip {
                required property var modelData
                label: modelData.l; on: funWxMode === modelData.id
                onPicked: Quickshell.execDetached(["qs", "-c", "sea-shell", "ipc", "call", "weatherlayer", "mode", modelData.id])
            }
        }
    }
    Flow {
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; spacing: 8
        Chip { label: "Vinyl Deck (Super+Alt+Y)"; icon: "album"; onPicked: Quickshell.execDetached(["qs", "-c", "sea-shell", "ipc", "call", "vinyl", "toggle"]) }
        Chip { label: "StandBy Clock (Super+Alt+B)"; icon: "bedtime"; onPicked: Quickshell.execDetached(["qs", "-c", "sea-shell", "ipc", "call", "standby", "toggle"]) }
        Chip { label: "Sea Arcade (Super+Alt+A)"; icon: "sports_esports"; onPicked: Quickshell.execDetached(["qs", "-c", "sea-shell", "ipc", "call", "arcade", "toggle"]) }
    }
}
