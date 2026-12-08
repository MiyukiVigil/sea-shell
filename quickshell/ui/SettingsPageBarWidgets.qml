// Settings → BarWidgets. Built the first time it is opened; see PageLoader in settings.qml.
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: bwPage
    property int tabIdx: 12
    visible: root.tab === 12; Layout.fillWidth: true; spacing: 14

    readonly property var barVisibleIds: root.apWidgetOrder.filter(function (w) {
        var m = root.wgMeta[w];
        if (!m || w === "wgMpris") return false;
        if (root.isInStatusCluster(w)) return false;
        return root.barPlace(w) === "bar";
    })
    readonly property var shelfVisibleIds: root.apWidgetOrder.filter(function (w) {
        var m = root.wgMeta[w];
        if (!m || w === "wgMpris" || w === "wgTray" || !m.prop) return false;
        if (root.isInStatusCluster(w)) return false;
        return root.barPlace(w) === "shelf";
    })
    readonly property int barLoadScore: bwPage.barVisibleIds.length + (root.wgStatus ? 1 : 0) + (root.wgClock ? 1 : 0)
    readonly property string capacityLabel: bwPage.barLoadScore <= 9 ? "Comfortable" : (bwPage.barLoadScore <= 13 ? "Busy" : "Crowded")
    readonly property color capacityColor: bwPage.barLoadScore <= 9 ? Tok.ok : (bwPage.barLoadScore <= 13 ? Tok.warn : Tok.crit)

    MacHeaderCard {
        icon: "widgets"
        badgeColor: "#32ADE6"
        title: "Menu Bar Widgets & Bar Shelf"
        description: "Keep the bar uncluttered by grouping connectivity into the Status Cluster and tucking secondary tools into the Bar Shelf."
    }

    // ---- Quick Presets & Status Cluster ----
    Section { title: "Quick setup"; icon: "auto_awesome" }
    MacList {
        ToggleCard {
            icon: "tune"; title: "Unified Status Cluster"
            desc: "Combine Wi-Fi, Bluetooth, Volume, Mic & Control Center into one compact capsule (click opens Control Center)."
            on: root.wgStatus; onToggled: { root.wgStatus = !root.wgStatus; root.saveAppearance() }
        }
        MacDivider {}
        Item {
            Layout.fillWidth: true; implicitHeight: 62
            RowLayout {
                anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                spacing: 10
                Repeater {
                    model: [
                        { k: "tok",       i: "waves",      l: "Tok",       s: "Pills · peek · tide chips" },
                        { k: "minimal",   i: "crop_free",  l: "Minimal",   s: "Clean bar · 5 in Shelf" },
                        { k: "balanced",  i: "balance",    l: "Balanced",  s: "Recommended · Shelf ready" },
                        { k: "telemetry", i: "monitoring", l: "Telemetry", s: "Split pills · all live" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true; implicitHeight: 46; radius: Tok.rRow
                        color: preMa.containsMouse ? Tok.primaryContainer : Tok.wellFill
                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                        RowLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            spacing: 8
                            Sym { text: modelData.i; sz: 17; color: preMa.containsMouse ? Tok.containerInk : Tok.accent }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 0
                                Text { text: modelData.l; color: preMa.containsMouse ? Tok.containerInk : Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold; Layout.fillWidth: true; elide: Text.ElideRight }
                                Text { text: modelData.s; color: preMa.containsMouse ? Tok.alpha(Tok.containerInk, 0.78) : Tok.ink3; font.pixelSize: 10; font.family: Tok.sans; Layout.fillWidth: true; elide: Text.ElideRight }
                            }
                        }
                        MouseArea {
                            id: preMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.applyBarPreset(modelData.k)
                        }
                    }
                }
            }
        }
    }

    Section { title: "Bar & Shelf placement"; icon: "widgets" }
    // Live miniature bar preview + capacity meter
    Rectangle {
        Layout.fillWidth: true; Layout.bottomMargin: 4; implicitHeight: 64; radius: Tok.rPod
        color: Tok.wellFill
        ColumnLayout {
            anchors { fill: parent; margins: 10 }
            spacing: 6
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Text { text: "Workspaces"; color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans }
                Item { Layout.fillWidth: true }
                Sym { visible: root.wgMpris !== false; text: "play_circle"; sz: 16; color: Tok.ink2 }
                Item { Layout.fillWidth: true }
                Rectangle {
                    visible: bwPage.shelfVisibleIds.length > 0
                    implicitWidth: shPrevRow.implicitWidth + 10; implicitHeight: 20; radius: 10
                    color: Tok.primaryContainer
                    Row {
                        id: shPrevRow; anchors.centerIn: parent; spacing: 3
                        Sym { text: "expand_more"; sz: 13; color: Tok.containerInk; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: String(bwPage.shelfVisibleIds.length); color: Tok.containerInk; font.pixelSize: 10; font.family: Tok.mono; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                    }
                }
                Repeater {
                    model: bwPage.barVisibleIds
                    delegate: Sym { required property var modelData; text: root.wgMeta[modelData].i; sz: 16; color: modelData === "wgStatus" ? Tok.accent : Tok.ink2 }
                }
            }
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Rectangle {
                    Layout.fillWidth: true; height: 5; radius: 2.5; color: Tok.track
                    Rectangle {
                        width: parent.width * Math.min(1, bwPage.barLoadScore / 16)
                        height: parent.height; radius: 2.5; color: bwPage.capacityColor
                        Behavior on width { NumberAnimation { duration: Tok.mFast } }
                    }
                }
                Text {
                    text: bwPage.capacityLabel + " · " + bwPage.barVisibleIds.length + " on bar" + (bwPage.shelfVisibleIds.length > 0 ? (" · " + bwPage.shelfVisibleIds.length + " in Shelf") : "")
                    color: bwPage.capacityColor; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.DemiBold
                }
            }
        }
    }
    Text {
        text: "Place each widget on the Bar, tuck it into the Bar Shelf popover, or turn it Off. Drag the handle to reorder."
        color: theme.faint; font.pixelSize: 11; font.family: root.apFont; Layout.bottomMargin: 4
        Layout.fillWidth: true; wrapMode: Text.WordWrap
    }

    // drag-to-reorder list
    ListView {
        id: wgList
        Layout.fillWidth: true
        Layout.preferredHeight: contentHeight
        interactive: false
        spacing: 6
        cacheBuffer: 100000
        model: wgOrderModel
        displaced: Transition { NumberAnimation { properties: "y"; duration: 150; easing.type: Easing.OutCubic } }
        delegate: Item {
            id: wrap
            required property int index
            required property string wid
            readonly property var meta: root.wgMeta[wrap.wid] || ({})
            readonly property bool hasToggle: (wrap.meta.prop || "") !== ""
            readonly property bool canShelf: wrap.hasToggle && wrap.wid !== "wgMpris" && wrap.wid !== "wgTray" && wrap.wid !== "wgStatus"
            readonly property bool groupedInStatus: root.isInStatusCluster(wrap.wid)
            readonly property string place: root.barPlace(wrap.wid)
            property bool held: false
            readonly property bool styleOpen: root.wgOpenId === wrap.wid
            width: wgList.width; height: 52 + (wrap.styleOpen ? Math.ceil(styleBox.implicitHeight) + 14 : 0)
            Behavior on height { NumberAnimation { duration: Tok.mBase; easing.type: Tok.mEase } }
            z: held ? 2 : 1

            Rectangle {
                id: card
                width: wrap.width; height: wrap.height; radius: Tok.rRow
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                color: wrap.held ? Tok.raised : (wrap.styleOpen ? root.rowHover : (wrap.groupedInStatus ? Tok.alpha(Tok.ink, 0.025) : "transparent"))
                border.width: wrap.held ? 1 : 0; border.color: theme.iris
                opacity: wrap.groupedInStatus ? 0.62 : 1.0
                Drag.active: wrap.held
                Drag.source: wrap
                Drag.hotSpot.x: width / 2; Drag.hotSpot.y: height / 2
                states: State {
                    when: wrap.held
                    ParentChange { target: card; parent: wgList }
                    AnchorChanges { target: card; anchors.horizontalCenter: undefined; anchors.verticalCenter: undefined }
                }
                RowLayout {
                    id: hdr
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                    height: 52
                    anchors.leftMargin: 8; anchors.rightMargin: 10; spacing: 9
                    MouseArea {
                        id: handle
                        Layout.preferredWidth: 22; Layout.fillHeight: true
                        cursorShape: Qt.SizeVerCursor
                        drag.target: card; drag.axis: Drag.YAxis
                        onPressed: { root.wgOpenId = ""; root.wgDragging = true; wrap.held = true }
                        onReleased: { wrap.held = false; root.wgCommitOrder(); root.wgDragging = false }
                        Sym { anchors.centerIn: parent; text: "drag_indicator"; sz: 17; color: wrap.held ? theme.iris : theme.faint }
                    }
                    Sym { text: wrap.meta.i || "widgets"; sz: 18; color: wrap.place !== "off" && !wrap.groupedInStatus ? theme.frost : theme.faint }
                    ColumnLayout {
                        spacing: 1; Layout.fillWidth: true
                        Text { text: wrap.meta.l || wrap.wid; color: theme.text; font.pixelSize: 13; font.family: root.apFont
                            Layout.fillWidth: true; elide: Text.ElideRight }
                        Text { text: wrap.groupedInStatus ? "Grouped in Status Cluster" : (wrap.meta.d || ""); color: wrap.groupedInStatus ? Tok.accent : theme.faint; font.pixelSize: 11; font.family: root.apFont
                            Layout.fillWidth: true; elide: Text.ElideRight }
                    }
                    // Style customization toggle (hidden when grouped inside Status Cluster)
                    MouseArea {
                        visible: !wrap.groupedInStatus && wrap.wid !== "wgStatus"
                        Layout.preferredWidth: 26; Layout.fillHeight: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.wgOpenId = wrap.styleOpen ? "" : wrap.wid
                        Sym { anchors.centerIn: parent; text: "tune"; sz: 16
                              color: wrap.styleOpen ? theme.iris : theme.faint }
                        Rectangle {
                            visible: root.wgStyleTouched(wrap.wid) && !wrap.styleOpen
                            width: 5; height: 5; radius: 2.5; color: theme.iris
                            anchors.right: parent.right; anchors.top: parent.top; anchors.topMargin: 13
                        }
                    }
                    // Grouped pill badge when controlled by Status Cluster
                    Rectangle {
                        visible: wrap.groupedInStatus
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: grpLbl.implicitWidth + 16; implicitHeight: 24; radius: 12
                        color: Tok.primaryContainer
                        Text { id: grpLbl; anchors.centerIn: parent; text: "In Cluster"; color: Tok.containerInk; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.DemiBold }
                    }
                    // 3-state [Bar | Shelf | Off] or 2-state [Bar | Off] segmented capsule
                    Rectangle {
                        visible: wrap.hasToggle && !wrap.groupedInStatus
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: wrap.canShelf ? 132 : 84; implicitHeight: 26; radius: 13
                        color: Tok.wellFill
                        Row {
                            anchors.fill: parent; anchors.margins: 2; spacing: 2
                            Repeater {
                                model: wrap.canShelf
                                    ? [{ k: "bar", l: "Bar" }, { k: "shelf", l: "Shelf" }, { k: "off", l: "Off" }]
                                    : [{ k: "bar", l: "Bar" }, { k: "off", l: "Off" }]
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool sel: wrap.place === modelData.k
                                    width: (parent.width - (wrap.canShelf ? 4 : 2)) / (wrap.canShelf ? 3 : 2)
                                    height: parent.height; radius: height / 2
                                    color: sel ? (modelData.k === "off" ? Tok.podFill : (modelData.k === "shelf" ? Tok.primaryContainer : Tok.accent)) : "transparent"
                                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                    Text {
                                        anchors.centerIn: parent; text: modelData.l
                                        color: sel ? (modelData.k === "off" ? Tok.ink2 : (modelData.k === "shelf" ? Tok.containerInk : Tok.accentInk)) : Tok.ink3
                                        font.pixelSize: 10; font.family: Tok.sans; font.weight: sel ? Font.DemiBold : Font.Medium
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.setBarPlace(wrap.wid, modelData.k)
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- per-widget appearance (tucked away until opened) ----
                ColumnLayout {
                    id: styleBox
                    visible: wrap.styleOpen
                    anchors.top: hdr.bottom
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.leftMargin: 44; anchors.rightMargin: 14; anchors.topMargin: 1
                    spacing: 6

                    Rectangle { Layout.fillWidth: true; height: 1; color: theme.a(theme.iris, 0.14) }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Text { text: "Colour"; color: theme.faint; font.pixelSize: 11; font.family: Tok.sans; Layout.preferredWidth: 52 }
                        Repeater {
                            model: root.wgAccentChoices
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool sel: root.wgStyleGet(wrap.wid, "a") === modelData.k
                                implicitWidth: 22; implicitHeight: 22; radius: 11
                                color: modelData.k === "" ? "transparent" : root.wgTone(modelData.k)
                                border.width: sel ? 2 : 1
                                border.color: sel ? theme.text : theme.a(theme.iris, 0.35)
                                Sym { visible: modelData.k === ""; anchors.centerIn: parent; text: "block"; sz: 12; color: theme.faint }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.wgStyleSet(wrap.wid, "a", modelData.k) }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Text { text: "Shows"; color: theme.faint; font.pixelSize: 11; font.family: Tok.sans; Layout.preferredWidth: 52 }
                        Repeater {
                            model: root.wgContentChoices
                            delegate: Chip {
                                required property var modelData
                                label: modelData.l
                                on: root.wgStyleGet(wrap.wid, "c") === modelData.k
                                onPicked: root.wgStyleSet(wrap.wid, "c", modelData.k)
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Text { text: "Peek"; color: theme.faint; font.pixelSize: 11; font.family: Tok.sans; Layout.preferredWidth: 52 }
                        Repeater {
                            model: root.wgPeekChoices
                            delegate: Chip {
                                required property var modelData
                                label: modelData.l
                                on: {
                                    var raw = root.apWgStyle && root.apWgStyle[wrap.wid]
                                        ? root.apWgStyle[wrap.wid].p : undefined;
                                    if (modelData.k === "inherit") return raw === undefined;
                                    if (modelData.k === "on") return raw === true || raw === "true";
                                    return raw === false || raw === "false";
                                }
                                onPicked: {
                                    if (modelData.k === "inherit") {
                                        // Clear sparse peek override
                                        var m = {};
                                        for (var w in root.apWgStyle) {
                                            m[w] = {};
                                            for (var kk in root.apWgStyle[w]) m[w][kk] = root.apWgStyle[w][kk];
                                        }
                                        if (m[wrap.wid]) {
                                            delete m[wrap.wid].p;
                                            var n = 0; for (var q in m[wrap.wid]) n++;
                                            if (n === 0) delete m[wrap.wid];
                                        }
                                        root.apWgStyle = m;
                                        root.saveAppearance();
                                    } else {
                                        root.wgStyleSet(wrap.wid, "p", modelData.k === "on");
                                    }
                                }
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Text { text: "Ground"; color: theme.faint; font.pixelSize: 11; font.family: Tok.sans; Layout.preferredWidth: 52 }
                        Repeater {
                            model: root.wgGroundChoices
                            delegate: Chip {
                                required property var modelData
                                label: modelData.l
                                on: root.wgStyleGet(wrap.wid, "g") === modelData.k
                                onPicked: root.wgStyleSet(wrap.wid, "g", modelData.k)
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }
                }
            }
            DropArea {
                anchors.fill: parent
                onEntered: (drag) => {
                    var from = drag.source.index; var to = wrap.index;
                    if (from !== to && from >= 0) wgOrderModel.move(from, to, 1);
                }
            }
        }
    }

    Section { title: "AI plans"; icon: "auto_awesome"; Layout.topMargin: 8 }
    Text {
        text: "Which plans the bar and the desktop card show. On top is the one that leads; tap it again for whichever is closest to empty."
        color: theme.faint; font.pixelSize: 11; font.family: root.apFont; Layout.bottomMargin: 2
        Layout.fillWidth: true; wrapMode: Text.WordWrap
    }
    Flow {
        Layout.fillWidth: true; spacing: 6
        Repeater {
            model: [{k:"claude", l:"Claude"}, {k:"codex", l:"GPT"}, {k:"cursor", l:"Cursor · Grok"},
                    {k:"cursor-alt", l:"Cursor alt"}, {k:"gemini", l:"Antigravity"}]
            delegate: Rectangle {
                required property var modelData
                readonly property bool on: root.aiOnGet(modelData.k)
                visible: modelData.k !== "cursor-alt" || root.apHasCursorAlt
                height: 27; radius: Tok.r; width: visible ? aiShowTxt.implicitWidth + 20 : 0
                color: on ? theme.a(theme.iris, 0.25)
                     : (aiShowMa.containsMouse ? theme.a(theme.line, 0.7) : theme.a(theme.line, 0.4))
                border.width: 1; border.color: on ? theme.iris : theme.a(theme.iris, 0.2)
                Text { id: aiShowTxt; anchors.centerIn: parent; text: modelData.l
                    color: on ? theme.text : theme.sub
                    font.pixelSize: 11; font.family: root.apFont; font.bold: on }
                MouseArea { id: aiShowMa; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.aiOnToggle(modelData.k) }
            }
        }
    }
    Text { text: "On top"; color: theme.faint; font.pixelSize: 11; font.family: root.apFont }
    Flow {
        Layout.fillWidth: true; Layout.bottomMargin: 4; spacing: 6
        Repeater {
            model: [{k:"claude", l:"Claude"}, {k:"codex", l:"GPT"}, {k:"cursor", l:"Cursor"},
                    {k:"cursor-alt", l:"Cursor alt"}, {k:"gemini", l:"Antigravity"}]
            delegate: Rectangle {
                required property var modelData
                readonly property bool on: root.apAiDefault === modelData.k
                visible: root.aiOnGet(modelData.k) && (modelData.k !== "cursor-alt" || root.apHasCursorAlt)
                height: 27; radius: Tok.r; width: visible ? aiTopTxt.implicitWidth + 20 : 0
                color: on ? theme.a(theme.iris, 0.25)
                     : (aiTopMa.containsMouse ? theme.a(theme.line, 0.7) : theme.a(theme.line, 0.4))
                border.width: 1; border.color: on ? theme.iris : theme.a(theme.iris, 0.2)
                Text { id: aiTopTxt; anchors.centerIn: parent; text: modelData.l
                    color: on ? theme.text : theme.sub
                    font.pixelSize: 11; font.family: root.apFont; font.bold: on }
                MouseArea { id: aiTopMa; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.aiDefaultSet(modelData.k) }
            }
        }
    }
    Text { text: "Percent"; color: theme.faint; font.pixelSize: 11; font.family: root.apFont }
    Flow {
        Layout.fillWidth: true; Layout.bottomMargin: 4; spacing: 6
        Repeater {
            model: [{k:0, l:"0"}, {k:1, l:"0.x"}, {k:2, l:"0.xx"}]
            delegate: Rectangle {
                required property var modelData
                readonly property bool on: root.apAiDigits === modelData.k
                height: 27; radius: Tok.r; width: aiDigTxt.implicitWidth + 20
                color: on ? theme.a(theme.iris, 0.25)
                     : (aiDigMa.containsMouse ? theme.a(theme.line, 0.7) : theme.a(theme.line, 0.4))
                border.width: 1; border.color: on ? theme.iris : theme.a(theme.iris, 0.2)
                Text { id: aiDigTxt; anchors.centerIn: parent; text: modelData.l
                    color: on ? theme.text : theme.sub
                    font.pixelSize: 11; font.family: root.apFont; font.bold: on }
                MouseArea { id: aiDigMa; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.aiDigitsSet(modelData.k) }
            }
        }
    }

    // ---- System Monitor ----
    Section { title: "System monitor"; icon: "speed"; Layout.topMargin: 8 }
    Text {
        text: "Choose compact bar readings (the full CPU, RAM & GPU dials are always in the System dropdown)."
        color: theme.faint; font.pixelSize: 11; font.family: root.apFont; Layout.bottomMargin: 6
        Layout.fillWidth: true; wrapMode: Text.WordWrap
    }
    Flow {
        Layout.fillWidth: true; Layout.bottomMargin: 4; spacing: 6
        Repeater {
            model: [{k:"cpu",l:"CPU %"},{k:"cput",l:"CPU temp"},
                    {k:"ram",l:"RAM %"},{k:"ramg",l:"RAM GiB"},
                    {k:"gpu",l:"GPU %"},{k:"gput",l:"GPU temp"},
                    {k:"vram",l:"VRAM %"},{k:"vramg",l:"VRAM GiB"}]
            delegate: Rectangle {
                required property var modelData
                readonly property bool on: root.apSysShow.indexOf(modelData.k) >= 0
                height: 27; radius: Tok.r; width: smTxt.implicitWidth + 20
                color: on ? theme.a(theme.iris, 0.25)
                     : (smMa.containsMouse ? theme.a(theme.line, 0.7) : theme.a(theme.line, 0.4))
                border.width: 1; border.color: on ? theme.iris : theme.a(theme.iris, 0.2)
                Text { id: smTxt; anchors.centerIn: parent; text: modelData.l
                    color: on ? theme.text : theme.sub
                    font.pixelSize: 11; font.family: root.apFont; font.bold: on }
                MouseArea { id: smMa; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.sysShowToggle(modelData.k) }
            }
        }
    }

    // ---- left cluster order ----
    Section { title: "Left side"; icon: "align_horizontal_left"; Layout.topMargin: 8 }
    Text {
        text: "Drag to reorder the items on the left of the bar."
        color: theme.faint; font.pixelSize: 11; font.family: root.apFont; Layout.bottomMargin: 6
        Layout.fillWidth: true; wrapMode: Text.WordWrap
    }
    ListView {
        id: lgList
        Layout.fillWidth: true
        Layout.preferredHeight: contentHeight
        interactive: false
        spacing: 8
        cacheBuffer: 100000
        model: lgOrderModel
        displaced: Transition { NumberAnimation { properties: "y"; duration: 150; easing.type: Easing.OutCubic } }
        delegate: Item {
            id: lwrap
            required property int index
            required property string wid
            readonly property var meta: root.lgMeta[lwrap.wid] || ({})
            property bool held: false
            width: lgList.width; height: 46
            z: held ? 2 : 1
            Rectangle {
                id: lcard
                width: lwrap.width; height: lwrap.height; radius: Tok.r
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                color: lwrap.held ? Tok.raised : "transparent"
                border.width: lwrap.held ? 1 : 0; border.color: theme.iris
                Drag.active: lwrap.held
                Drag.source: lwrap
                Drag.hotSpot.x: width / 2; Drag.hotSpot.y: height / 2
                states: State {
                    when: lwrap.held
                    ParentChange { target: lcard; parent: lgList }
                    AnchorChanges { target: lcard; anchors.horizontalCenter: undefined; anchors.verticalCenter: undefined }
                }
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 14; spacing: 10
                    MouseArea {
                        id: lhandle
                        Layout.preferredWidth: 24; Layout.fillHeight: true
                        cursorShape: Qt.SizeVerCursor
                        drag.target: lcard; drag.axis: Drag.YAxis
                        onPressed: { root.wgDragging = true; lwrap.held = true }
                        onReleased: { lwrap.held = false; root.lgCommitOrder(); root.wgDragging = false }
                        Sym { anchors.centerIn: parent; text: "drag_indicator"; sz: 18; color: lwrap.held ? theme.iris : theme.faint }
                    }
                    Sym { text: lwrap.meta.i || "widgets"; sz: 19; color: theme.frost }
                    ColumnLayout {
                        spacing: 1; Layout.fillWidth: true
                        Text { text: lwrap.meta.l || lwrap.wid; color: theme.text; font.pixelSize: 13; font.family: root.apFont
                            Layout.fillWidth: true; elide: Text.ElideRight }
                        Text { text: lwrap.meta.d || ""; color: theme.faint; font.pixelSize: 11; font.family: root.apFont
                            Layout.fillWidth: true; elide: Text.ElideRight }
                    }
                }
            }
            DropArea {
                anchors.fill: parent
                onEntered: (drag) => {
                    var from = drag.source.index; var to = lwrap.index;
                    if (from !== to && from >= 0) lgOrderModel.move(from, to, 1);
                }
            }
        }
    }

    // ---- global menu (bar strip is advanced; HUD is the default path) ----
    Section { title: "App menu"; icon: "menu_open"; Layout.topMargin: 8 }
    Text {
        text: "Search the focused app’s commands with Super+/ (HUD). The bar strip below is optional — it swaps out workspaces/title and flickers on apps without a menu."
        color: theme.faint; font.pixelSize: 11; font.family: root.apFont; Layout.bottomMargin: 6
        Layout.fillWidth: true; wrapMode: Text.WordWrap
    }
    Text {
        text: "Super+/ · App Menu Command Search — works with the bar strip off"
        color: theme.faint; font.pixelSize: 11; font.family: root.apFont
        Layout.fillWidth: true; wrapMode: Text.WordWrap; Layout.bottomMargin: 4
    }
    ToggleCard {
        icon: "dock_to_left"; title: "Show global menu in the bar"
        desc: "Advanced. Replaces workspaces/title when the focused window exports a menu — expect gaps on Electron, games, terminals"
        on: root.gmEnabled
        onToggled: { root.gmEnabled = !root.gmEnabled; root.gmSave() }
    }
    ToggleCard {
        visible: root.gmEnabled
        icon: "keyboard"; title: "Show keyboard shortcuts"
        desc: "The accelerator beside each item, where the application reports one"
        on: root.gmAccel
        onToggled: { root.gmAccel = !root.gmAccel; root.gmSave() }
    }
    ToggleCard {
        visible: root.gmEnabled
        icon: "bolt"; title: "Read menus in the background"
        desc: "Off: read menus on demand. On: read backgrounded Firefox/Electron menus in advance."
        on: root.gmPrime
        onToggled: { root.gmPrime = !root.gmPrime; root.gmSave() }
    }
    Text {
        visible: root.gmEnabled
        text: "SUPER+M opens the strip · SUPER+SHIFT+M searches it · arrows walk, / filters, Esc backs out"
        color: theme.faint; font.pixelSize: 11; font.family: root.apFont
        Layout.fillWidth: true; wrapMode: Text.WordWrap; Layout.topMargin: 2
    }
    AccentBtn {
        visible: root.gmEnabled
        label: root.gmDoctorBusy ? "checking…" : "Why has a window no menu?"
        icon: "stethoscope"
        enabled: !root.gmDoctorBusy
        Layout.topMargin: 4
        onClicked: root.gmRunDoctor()
    }
    Rectangle {
        visible: root.gmEnabled && root.gmDoctor.length > 0
        Layout.fillWidth: true
        implicitHeight: docTxt.implicitHeight + 20
        radius: Tok.r
        color: theme.a(theme.line, 0.4)
        border.width: 1; border.color: theme.a(theme.iris, 0.14)
        Text {
            id: docTxt
            anchors.fill: parent; anchors.margins: 10
            text: root.gmDoctor
            color: theme.sub; font.pixelSize: 11; font.family: Tok.sans
            wrapMode: Text.WordWrap
        }
    }
    Text {
        visible: root.gmEnabled && root.gmApps.length > 0
        text: "Apps on this machine"
        color: theme.faint; font.pixelSize: 11; font.family: Tok.sans
        Layout.topMargin: 8
    }
    Repeater {
        model: root.gmEnabled ? root.gmApps : []
        delegate: Rectangle {
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: Math.max(40, appCol.implicitHeight + 14)
            radius: Tok.r
            color: theme.a(theme.line, 0.4)
            border.width: 1
            border.color: modelData.ok ? theme.a(theme.good, 0.35) : theme.a(theme.warn, 0.35)
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                Sym { text: modelData.ok ? "check_circle" : "error"; sz: 17; color: modelData.ok ? theme.good : theme.warn; Layout.alignment: Qt.AlignVCenter }
                ColumnLayout { id: appCol; spacing: 2; Layout.fillWidth: true
                    Text { text: modelData.label; color: theme.text; font.pixelSize: 13; font.family: Tok.sans; Layout.fillWidth: true; elide: Text.ElideRight }
                    Text { text: modelData.ok ? "Ready" : modelData.how; color: theme.faint; font.pixelSize: 11; font.family: Tok.sans; Layout.fillWidth: true; wrapMode: Text.WordWrap } }
            }
        }
    }
    AccentBtn {
        visible: root.gmEnabled && root.gmNeeds > 0
        enabled: !root.gmSetupBusy
        icon: "auto_fix_high"
        label: root.gmSetupBusy ? "setting up…" : "set up " + root.gmNeeds + " app" + (root.gmNeeds === 1 ? "" : "s")
        Layout.topMargin: 4
        onClicked: root.gmSetupAll()
    }

    // ---- saved bar layouts ----
    Section { title: "Saved layouts"; icon: "bookmarks"; Layout.topMargin: 8 }
    Text {
        text: "Save the current bar, Shelf, and widget order as a named preset."
        color: theme.faint; font.pixelSize: 11; font.family: root.apFont; Layout.bottomMargin: 4
        Layout.fillWidth: true; wrapMode: Text.WordWrap
    }
    RowLayout {
        Layout.fillWidth: true; spacing: 10
        Rectangle {
            Layout.fillWidth: true; implicitHeight: 36; radius: Tok.r
            color: theme.a(theme.line, 0.4); border.width: 1; border.color: blNameIn.activeFocus ? theme.iris : theme.a(theme.iris, 0.16)
            TextInput {
                id: blNameIn; anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                verticalAlignment: TextInput.AlignVCenter
                color: theme.text; font.pixelSize: 12; font.family: root.apFont; clip: true
                onAccepted: { root.saveBarLayout(text); text = "" }
                Text { anchors.verticalCenter: parent.verticalCenter; visible: !blNameIn.text; text: "Layout name…"; color: theme.faint; font.pixelSize: 12; font.family: root.apFont }
            }
        }
        Rectangle {
            implicitWidth: 84; implicitHeight: 36; radius: Tok.r
            color: blSaveMa.containsMouse ? theme.iris : theme.a(theme.iris, 0.22); border.width: 1; border.color: theme.iris
            enabled: blNameIn.text.trim() !== ""; opacity: enabled ? 1 : 0.5
            Row { anchors.centerIn: parent; spacing: 5
                Sym { anchors.verticalCenter: parent.verticalCenter; text: "save"; sz: 15; color: blSaveMa.containsMouse ? theme.bg : theme.frost }
                Text { anchors.verticalCenter: parent.verticalCenter; text: "Save"; color: blSaveMa.containsMouse ? theme.bg : theme.text; font.pixelSize: 12; font.family: root.apFont } }
            MouseArea { id: blSaveMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.saveBarLayout(blNameIn.text); blNameIn.text = "" } }
        }
    }
    Text { visible: root.barLayouts.length === 0; text: "No saved layouts yet."; color: theme.faint; font.pixelSize: 11; font.family: root.apFont; Layout.topMargin: 2 }
    Repeater { model: root.barLayouts
        delegate: Rectangle { required property var modelData; required property int index
            Layout.fillWidth: true; implicitHeight: 44; radius: Tok.r
            color: theme.a(theme.line, 0.4); border.width: 1; border.color: theme.a(theme.iris, 0.16)
            RowLayout { anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 8
                Sym { text: "bookmark"; sz: 17; color: theme.frost }
                Text { text: modelData.name; color: theme.text; font.pixelSize: 13; font.family: root.apFont; Layout.fillWidth: true; elide: Text.ElideRight }
                Rectangle { implicitWidth: 70; implicitHeight: 28; radius: Tok.r
                    color: blLoadMa.containsMouse ? theme.iris : theme.a(theme.iris, 0.18); border.width: 1; border.color: theme.a(theme.iris, 0.4)
                    Text { anchors.centerIn: parent; text: "Load"; color: blLoadMa.containsMouse ? theme.bg : theme.text; font.pixelSize: 11; font.family: root.apFont }
                    MouseArea { id: blLoadMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.loadBarLayout(modelData) } }
                Rectangle { implicitWidth: 30; implicitHeight: 28; radius: Tok.r
                    color: blDelMa.containsMouse ? theme.a(theme.bad, 0.25) : theme.a(theme.line, 0.5)
                    Sym { anchors.centerIn: parent; text: "delete"; sz: 15; color: blDelMa.containsMouse ? theme.bad : theme.faint }
                    MouseArea { id: blDelMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.deleteBarLayout(index) } } }
        }
    }
}
