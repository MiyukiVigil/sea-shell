// Dev tab for the dashboard — GitHub contributions, recent commits, watched repos, AI,
// and live listening localhost ports & Docker/Podman containers.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

Item {
    id: hub
    property bool active: false
    property var github: ({ ok: false, days: [], weeks: [], repos: [], commits: [], today: 0, streak: 0, year: 0, login: "", error: "" })
    property var aiTools: []
    property var aiShown: null
    property string aiBarValue: ""
    property var livePorts: []
    property var liveContainers: []
    property var failedServices: []
    property var coreServices: []
    property string logUnit: ""
    property string logText: ""
    property var localProjects: []
    property string lanIp: "127.0.0.1"
    property string diffRepo: ""
    property string diffText: ""
    readonly property string portsScript: Qt.resolvedUrl("sea-ports.py").toString().replace("file://", "")
    readonly property string svcScript: Qt.resolvedUrl("sea-services.py").toString().replace("file://", "")
    readonly property string projScript: Qt.resolvedUrl("sea-projects.py").toString().replace("file://", "")
    signal openGithub()
    signal refreshGithub()
    signal focusAi(string id)

    function refreshPorts() {
        if (!portsProc.running) portsProc.running = true;
        if (!svcProc.running) svcProc.running = true;
        if (!projProc.running) projProc.running = true;
    }
    onActiveChanged: if (active) refreshPorts()
    Component.onCompleted: if (active) refreshPorts()

    Process {
        id: projProc
        command: ["python3", hub.projScript, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j && j.ok) {
                        hub.localProjects = j.projects || [];
                        hub.lanIp = j.lan_ip || "127.0.0.1";
                    }
                } catch (e) {}
            }
        }
    }
    Process {
        id: projDiffProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j && j.ok) { hub.diffRepo = j.path || ""; hub.diffText = j.text || ""; }
                } catch (e) {}
            }
        }
    }
    function peekDiff(path) {
        if (hub.diffRepo === path) { hub.diffRepo = ""; hub.diffText = ""; return; }
        projDiffProc.command = ["python3", hub.projScript, "diff", path];
        projDiffProc.running = false;
        projDiffProc.running = true;
    }
    function openPortOnPhone(port) {
        var url = "http://" + hub.lanIp + ":" + port;
        var sc = Qt.resolvedUrl("sea-phone.sh").toString().replace("file://", "");
        Quickshell.execDetached(["sh", sc, "open-url", url]);
    }
    function tunnelPort(port) {
        Quickshell.execDetached(["python3", hub.portsScript, "tunnel", "" + port]);
    }
    Process {
        id: ctLogProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j && j.ok) { hub.logUnit = "container:" + j.id; hub.logText = j.lines || ""; }
                } catch (e) {}
            }
        }
    }
    function peekContainerLogs(cid) {
        if (hub.logUnit === "container:" + cid) { hub.logUnit = ""; hub.logText = ""; return; }
        ctLogProc.command = ["python3", hub.portsScript, "container-logs", cid];
        ctLogProc.running = false; ctLogProc.running = true;
    }

    Process {
        id: svcProc
        command: ["python3", hub.svcScript, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j && j.ok) {
                        hub.failedServices = j.failed || [];
                        hub.coreServices = j.core || [];
                    }
                } catch (e) {}
            }
        }
    }
    Process {
        id: svcLogProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j && j.ok) { hub.logUnit = j.unit || ""; hub.logText = j.lines || ""; }
                } catch (e) {}
            }
        }
    }
    function peekLogs(unit, scope) {
        if (hub.logUnit === unit) { hub.logUnit = ""; hub.logText = ""; return; }
        svcLogProc.command = ["python3", hub.svcScript, "logs", unit, scope];
        svcLogProc.running = false;
        svcLogProc.running = true;
    }
    function restartSvc(unit, scope) {
        Quickshell.execDetached(["python3", hub.svcScript, "restart", unit, scope]);
        portsAfterKill.restart();
    }

    Process {
        id: portsProc
        command: ["python3", hub.portsScript, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    if (j && j.ok) {
                        hub.livePorts = j.ports || [];
                        hub.liveContainers = j.containers || [];
                    }
                } catch (e) {}
            }
        }
    }
    Timer { id: portsAfterKill; interval: 450; onTriggered: hub.refreshPorts() }
    function killPort(pid) {
        if (!pid) return;
        Quickshell.execDetached(["python3", hub.portsScript, "kill", "" + pid]);
        portsAfterKill.restart();
    }
    function stopContainer(cid) {
        if (!cid) return;
        Quickshell.execDetached(["python3", hub.portsScript, "container-stop", "" + cid]);
        portsAfterKill.restart();
    }

    readonly property color groupFill: Tok.wellFill
    readonly property color groupRule: Tok.hairline
    readonly property color rowHover: Tok.podFill
    readonly property color track: Tok.track

    function levelColor(level) {
        var n = Number(level) || 0;
        if (n <= 0) return track;
        if (n === 1) return Tok.alpha(Tok.accent, 0.28);
        if (n === 2) return Tok.alpha(Tok.accent, 0.48);
        if (n === 3) return Tok.alpha(Tok.accent, 0.72);
        return Tok.accent;
    }
    function ciColor(ci) {
        if (ci === "ok") return Tok.ok;
        if (ci === "fail") return Tok.crit;
        if (ci === "running") return Tok.warn;
        return Tok.ink3;
    }
    function ciLabel(ci) {
        if (ci === "ok") return "Passing";
        if (ci === "fail") return "Failing";
        if (ci === "running") return "Running";
        if (ci === "none") return "No runs";
        return "Unknown";
    }
    function shortRepo(full) {
        var s = "" + (full || "");
        var i = s.lastIndexOf("/");
        return i >= 0 ? s.slice(i + 1) : s;
    }

    component Group: ColumnLayout {
        id: grp
        property string title: ""
        property string icon: ""
        property color iconTint: Tok.accent
        property string note: ""
        property bool fill: false
        default property alias content: body.data
        Layout.fillWidth: true
        Layout.fillHeight: grp.fill
        spacing: Tok.s2
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tok.s1
            Layout.rightMargin: Tok.s1
            spacing: Tok.s2
            Rectangle {
                visible: grp.icon !== ""
                implicitWidth: 22; implicitHeight: 22; radius: 7
                color: Tok.alpha(grp.iconTint, Tok.light ? 0.14 : 0.22)
                Text { anchors.centerIn: parent; text: grp.icon; font.family: "Material Symbols Rounded"; font.pixelSize: 14; color: grp.iconTint }
            }
            IndText { text: grp.title; sz: Tok.tDense; font.weight: Font.Bold }
            Item { Layout.fillWidth: true }
            IndText { visible: grp.note !== ""; text: grp.note; sz: Tok.tData; color: Tok.ink3 }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: grp.fill
            implicitHeight: body.implicitHeight + Tok.s4 * 2
            radius: Tok.rPod
            color: hub.groupFill
            clip: true
            ColumnLayout {
                id: body
                anchors {
                    top: parent.top; left: parent.left; right: parent.right
                    bottom: grp.fill ? parent.bottom : undefined
                    margins: Tok.s4
                }
                spacing: Tok.s3
            }
        }
    }

    component StatChip: Row {
        property string icon: ""
        property string text: ""
        spacing: 4
        Text {
            visible: icon !== ""
            text: icon; font.family: "Material Symbols Rounded"; font.pixelSize: 13
            color: Tok.ink3; anchors.verticalCenter: parent.verticalCenter
        }
        IndText { text: parent.text; sz: Tok.tData; color: Tok.ink2; anchors.verticalCenter: parent.verticalCenter }
    }

    RowLayout {
        anchors.fill: parent
        spacing: Tok.s6

        // -------- left: overview + recent commits --------
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            spacing: Tok.s4

            Group {
                title: "GitHub"
                icon: "commit"
                iconTint: Tok.accent
                note: github.ok ? ("@" + (github.login || "")) : ""
                fill: true

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tok.s2
                    Repeater {
                        model: [
                            { v: String(github.today || 0), l: "today" },
                            { v: String(github.streak || 0), l: "streak" },
                            { v: String(github.year || 0), l: "this year" }
                        ]
                        delegate: Item {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: col.implicitHeight
                            Column {
                                id: col
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 2
                                IndText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.v; sz: 26; mono: true; font.weight: Font.DemiBold
                                }
                                IndText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.l; sz: Tok.tData; color: Tok.ink3
                                }
                            }
                        }
                    }
                }

                Item {
                    id: gridHost
                    Layout.fillWidth: true
                    // Fixed height (not derived from cell) so Layout can assign width first;
                    // cells then grow to fill that box. A height↔cell binding left them tiny.
                    Layout.preferredHeight: 196
                    visible: github.ok && (github.weeks || []).length > 0
                    readonly property int weekCount: (github.weeks || []).length
                    readonly property int gap: 3
                    readonly property int cell: {
                        var n = gridHost.weekCount;
                        if (n <= 0) return 12;
                        var byW = Math.floor((gridHost.width - gridHost.gap * Math.max(0, n - 1)) / n);
                        var byH = Math.floor((gridHost.height - gridHost.gap * 6) / 7);
                        return Math.max(10, Math.min(byW, byH));
                    }
                    Row {
                        anchors.centerIn: parent
                        spacing: gridHost.gap
                        Repeater {
                            model: github.weeks || []
                            delegate: Column {
                                required property var modelData
                                spacing: gridHost.gap
                                Repeater {
                                    model: modelData
                                    delegate: Rectangle {
                                        required property var modelData
                                        width: gridHost.cell; height: gridHost.cell
                                        radius: Math.max(2, gridHost.cell * 0.22)
                                        color: hub.levelColor(modelData.level)
                                    }
                                }
                            }
                        }
                    }
                }

                // Recent commits fill the leftover height
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Tok.s2
                    IndText { text: "Recent commits"; sz: Tok.tData; color: Tok.ink3; font.weight: Font.DemiBold }

                    ListView {
                        id: commitList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: Tok.s1
                        boundsBehavior: Flickable.StopAtBounds
                        model: github.commits || []
                        delegate: Rectangle {
                            required property var modelData
                            width: commitList.width
                            height: cCol.implicitHeight + Tok.s3
                            radius: Tok.r
                            color: cMa.containsMouse ? hub.rowHover : "transparent"
                            Behavior on color { ColorAnimation { duration: Tok.mFast } }
                            ColumnLayout {
                                id: cCol
                                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tok.s2 }
                                spacing: 2
                                IndText {
                                    Layout.fillWidth: true
                                    text: modelData.msg || ""
                                    sz: Tok.tDense; font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Tok.s2
                                    IndText {
                                        text: hub.shortRepo(modelData.repo)
                                        sz: Tok.tData; color: Tok.accent; font.weight: Font.Medium
                                    }
                                    IndText {
                                        visible: (modelData.sha || "") !== ""
                                        text: modelData.sha || ""
                                        sz: Tok.tData; mono: true; color: Tok.ink3
                                    }
                                    Item { Layout.fillWidth: true }
                                    IndText {
                                        text: modelData.when || ""
                                        sz: Tok.tData; color: Tok.ink3
                                    }
                                }
                            }
                            MouseArea {
                                id: cMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: if (modelData.url) Quickshell.execDetached(["xdg-open", modelData.url])
                            }
                        }
                    }

                    IndText {
                        visible: !(github.commits || []).length
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: github.ok ? "No recent pushes in your event feed" : (github.error || "Sign in with gh auth login")
                        sz: Tok.tDense; color: Tok.ink3; wrapMode: Text.WordWrap
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tok.s2
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 36
                        radius: 18
                        color: openMa.containsMouse ? Tok.accent : Tok.primaryContainer
                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                        IndText {
                            anchors.centerIn: parent
                            text: github.ok ? ("Open github.com/" + github.login) : "Open GitHub"
                            sz: Tok.tData; color: openMa.containsMouse ? Tok.accentInk : Tok.containerInk; font.weight: Font.DemiBold
                        }
                        MouseArea { id: openMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hub.openGithub() }
                    }
                    Rectangle {
                        implicitWidth: refreshRow.implicitWidth + Tok.s4 + 4
                        implicitHeight: 36
                        radius: 18
                        color: refreshMa.containsMouse ? Tok.podFill : Tok.track
                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                        Row {
                            id: refreshRow; anchors.centerIn: parent; spacing: 6
                            Text { text: "refresh"; font.family: "Material Symbols Rounded"; font.pixelSize: 16; color: Tok.ink2; anchors.verticalCenter: parent.verticalCenter }
                            IndText { text: "Refresh"; sz: Tok.tData; color: Tok.ink2; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                        }
                        MouseArea { id: refreshMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hub.refreshGithub() }
                    }
                }
            }
        }

        // -------- right: scrollable repo cards, AI plans, ports, services & local projects --------
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 2

            Flickable {
                id: rightFlick
                anchors.fill: parent
                clip: true
                flickableDirection: Flickable.VerticalFlick
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: width
                contentHeight: rightCol.implicitHeight

                ColumnLayout {
                    id: rightCol
                    width: rightFlick.width
                    spacing: Tok.s4

            Group {
                title: "Watched repos"
                icon: "folder_special"
                iconTint: Tok.seaTone
                note: (github.repos || []).length ? (github.repos.length + " tracked") : ""

                Item {
                    Layout.fillWidth: true
                    implicitHeight: (github.repos || []).length > 0 ? Math.min(260, Math.max(84, repoCol.implicitHeight)) : 64

                    // Isolate wheel scrolling to Watched repos so scrolling repos never scrolls AI plans / Local ports
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.NoButton
                        z: 10
                        onWheel: (w) => {
                            if (repoFlick.contentHeight > repoFlick.height + 1) {
                                var maxY = Math.max(0, repoFlick.contentHeight - repoFlick.height);
                                repoFlick.contentY = Math.max(0, Math.min(maxY, repoFlick.contentY - w.angleDelta.y * 0.55));
                                w.accepted = true;
                            } else {
                                w.accepted = false;
                            }
                        }
                    }

                    Flickable {
                        id: repoFlick
                        anchors.fill: parent
                        visible: (github.repos || []).length > 0
                        clip: true
                        flickableDirection: Flickable.VerticalFlick
                        boundsBehavior: Flickable.StopAtBounds
                        contentWidth: width
                        contentHeight: repoCol.implicitHeight

                        Column {
                            id: repoCol
                            width: repoFlick.width
                            spacing: Tok.s2

                            Repeater {
                                model: github.repos || []
                                delegate: Rectangle {
                                    required property var modelData
                                    width: repoCol.width
                                    height: repoCardCol.implicitHeight + Tok.s3 * 2
                                    radius: Tok.rRow
                                    color: repoMa.containsMouse ? Tok.surfHigh : Tok.podFill
                                    Behavior on color { ColorAnimation { duration: Tok.mFast } }
                                    ColumnLayout {
                                        id: repoCardCol
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Tok.s3 }
                                        spacing: Tok.s1
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Tok.s2
                                            Rectangle {
                                                width: 9; height: 9; radius: 4.5
                                                color: hub.ciColor(modelData.ci)
                                            }
                                            IndText {
                                                text: modelData.repo || ""
                                                sz: Tok.tDense; font.weight: Font.DemiBold
                                                elide: Text.ElideMiddle; Layout.fillWidth: true
                                            }
                                            Text {
                                                text: "open_in_new"
                                                font.family: "Material Symbols Rounded"
                                                font.pixelSize: 15
                                                color: Tok.ink3
                                            }
                                        }
                                        IndText {
                                            visible: (modelData.desc || "") !== ""
                                            Layout.fillWidth: true
                                            text: modelData.desc || ""
                                            sz: Tok.tData; color: Tok.ink3
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: Tok.s3
                                            StatChip { icon: "star"; text: String(modelData.stars || 0) }
                                            StatChip { icon: "fork_right"; text: String(modelData.forks || 0) }
                                            StatChip { icon: "merge"; text: (modelData.prs || 0) + " PR" }
                                            StatChip { icon: "bug_report"; text: (modelData.issues || 0) + " iss" }
                                            StatChip {
                                                visible: (modelData.lang || "") !== ""
                                                icon: "code"
                                                text: modelData.lang || ""
                                            }
                                            StatChip {
                                                visible: (modelData.pushed || "") !== ""
                                                icon: "schedule"
                                                text: modelData.pushed || ""
                                            }
                                            StatChip {
                                                icon: "check_circle"
                                                text: hub.ciLabel(modelData.ci)
                                            }
                                        }
                                    }
                                    MouseArea {
                                        id: repoMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: if (modelData.url) Quickshell.execDetached(["xdg-open", modelData.url])
                                    }
                                }
                            }
                        }
                    }

                    IndText {
                        anchors.fill: parent
                        visible: !(github.repos || []).length
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: "Add repos to ~/.config/sea-shell/github-repos.json"
                        sz: Tok.tDense; color: Tok.ink3
                    }
                }
            }

            Group {
                title: "AI plans"
                icon: "auto_awesome"
                iconTint: Tok.accent
                note: aiBarValue

                Item {
                    visible: aiTools.length > 0
                    Layout.fillWidth: true
                    implicitHeight: aiPlanCol.implicitHeight
                    GlideHighlight { id: aiGlide; fill: hub.rowHover; rad: Tok.r; z: 0 }
                    ColumnLayout {
                        id: aiPlanCol
                        anchors { left: parent.left; right: parent.right; top: parent.top }
                        spacing: Tok.s1
                        z: 1
                        Repeater {
                            model: Math.min(4, aiTools.length)
                            delegate: Rectangle {
                                id: aiRow
                                required property int index
                                readonly property var plan: hub.aiTools[index]
                                readonly property bool chosen: !!(hub.aiShown && plan && plan.id === hub.aiShown.id)
                                Layout.fillWidth: true
                                implicitHeight: 38
                                radius: Tok.r
                                color: chosen ? Tok.accentWash : "transparent"
                                RowLayout {
                                    anchors.fill: parent; anchors.margins: Tok.s2; spacing: Tok.s3
                                    AiMark { width: plan && plan.with ? 28 : 18; height: 18; tool: plan ? plan.id : "claude"; also: (plan && plan.with) ? plan.with : "" }
                                    IndText { text: plan ? plan.name : ""; sz: Tok.tDense; Layout.fillWidth: true }
                                    IndText {
                                        text: plan ? (plan.unit === "left" ? (Number(plan.today).toFixed(0) + "%") : (plan.todayLabel || "")) : ""
                                        sz: Tok.tData; mono: true; color: Tok.ink2
                                    }
                                }
                                MouseArea {
                                    id: aiMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onEntered: if (!aiRow.chosen) aiGlide.track(aiRow)
                                    onExited: aiGlide.leave(aiRow)
                                    onClicked: if (plan) { aiGlide.reset(); hub.focusAi(plan.id) }
                                }
                            }
                        }
                    }
                }
                IndText {
                    visible: aiTools.length === 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: "No AI usage yet"
                    sz: Tok.tDense; color: Tok.ink3
                }
            }

            // ---- Live Localhost Ports & Containers ----
            Group {
                title: "Local ports & containers"
                icon: "hub"
                iconTint: Tok.seaTone
                note: (hub.livePorts.length + hub.liveContainers.length) > 0
                    ? (hub.livePorts.length + " ports" + (hub.liveContainers.length ? " · " + hub.liveContainers.length + " containers" : ""))
                    : "idle"

                Flow {
                    visible: hub.livePorts.length > 0
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: hub.livePorts.slice(0, 8)
                        delegate: Rectangle {
                            id: portChip
                            required property var modelData
                            implicitHeight: 28
                            implicitWidth: prRow.implicitWidth + 16
                            radius: 14
                            color: prMa.containsMouse ? Tok.surfHigh : Tok.podFill
                            Behavior on color { ColorAnimation { duration: Tok.mFast } }
                            MouseArea {
                                id: prMa; anchors.fill: parent; hoverEnabled: true
                                cursorShape: portChip.modelData.url ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: if (portChip.modelData.url) Quickshell.execDetached(["xdg-open", portChip.modelData.url])
                            }
                            Row {
                                id: prRow; anchors.centerIn: parent; spacing: 6
                                Rectangle { width: 6; height: 6; radius: 3; color: Tok.ok; anchors.verticalCenter: parent.verticalCenter }
                                IndText { text: ":" + portChip.modelData.port; sz: Tok.tData; mono: true; color: Tok.accent; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                                IndText { text: portChip.modelData.proc; sz: Tok.tData; color: Tok.ink2; anchors.verticalCenter: parent.verticalCenter }
                                Rectangle {
                                    visible: !!portChip.modelData.url
                                    width: 18; height: 18; radius: 9; anchors.verticalCenter: parent.verticalCenter
                                    color: ppMa.containsMouse ? Tok.primaryContainer : "transparent"
                                    Text { anchors.centerIn: parent; text: "smartphone"; font.family: "Material Symbols Rounded"; font.pixelSize: 12; color: ppMa.containsMouse ? Tok.containerInk : Tok.seaTone }
                                    MouseArea { id: ppMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hub.openPortOnPhone(portChip.modelData.port) }
                                }
                                Rectangle {
                                    visible: !!portChip.modelData.url
                                    width: 18; height: 18; radius: 9; anchors.verticalCenter: parent.verticalCenter
                                    color: ptMa.containsMouse ? Tok.primaryContainer : "transparent"
                                    Text { anchors.centerIn: parent; text: "public"; font.family: "Material Symbols Rounded"; font.pixelSize: 12; color: ptMa.containsMouse ? Tok.containerInk : Tok.accent }
                                    MouseArea { id: ptMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hub.tunnelPort(portChip.modelData.port) }
                                }
                                Rectangle {
                                    visible: portChip.modelData.own && portChip.modelData.pid > 0
                                    width: 18; height: 18; radius: 9; anchors.verticalCenter: parent.verticalCenter
                                    color: pkMa.containsMouse ? Tok.critWash : "transparent"
                                    Text { anchors.centerIn: parent; text: "close"; font.family: "Material Symbols Rounded"; font.pixelSize: 12; color: pkMa.containsMouse ? Tok.crit : Tok.ink3 }
                                    MouseArea { id: pkMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hub.killPort(portChip.modelData.pid) }
                                }
                            }
                        }
                    }
                }

                Repeater {
                    model: hub.liveContainers.slice(0, 4)
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true; implicitHeight: 30; radius: Tok.rRow
                        color: hub.logUnit === ("container:" + modelData.id) ? Tok.primaryContainer : (ctMa.containsMouse ? hub.rowHover : "transparent")
                        Behavior on color { ColorAnimation { duration: Tok.mFast } }
                        MouseArea { id: ctMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hub.peekContainerLogs(modelData.id) }
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 6; spacing: 8
                            Text { text: "deployed_code"; font.family: "Material Symbols Rounded"; font.pixelSize: 15; color: Tok.accent }
                            IndText { text: modelData.name; sz: Tok.tData; font.weight: Font.Medium; Layout.fillWidth: true; elide: Text.ElideRight }
                            IndText { visible: !!(modelData.cpu || modelData.mem); text: [modelData.cpu, modelData.mem].filter(function(x){return !!x}).join(" · "); sz: Tok.tLabel; mono: true; color: Tok.seaTone }
                            IndText { text: modelData.status; sz: Tok.tLabel; color: Tok.ink3; elide: Text.ElideRight }
                            Rectangle {
                                implicitWidth: 22; implicitHeight: 22; radius: 11
                                color: csMa.containsMouse ? Tok.critWash : "transparent"
                                Text { anchors.centerIn: parent; text: "stop_circle"; font.family: "Material Symbols Rounded"; font.pixelSize: 14; color: csMa.containsMouse ? Tok.crit : Tok.ink3 }
                                MouseArea { id: csMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hub.stopContainer(modelData.id) }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    IndText {
                        visible: hub.livePorts.length === 0 && hub.liveContainers.length === 0
                        text: "No local dev servers listening"
                        sz: Tok.tData; color: Tok.ink3
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        implicitHeight: 24; implicitWidth: rpT.implicitWidth + 16; radius: 12
                        color: rpMa.containsMouse ? Tok.primaryContainer : hub.track
                        IndText { id: rpT; anchors.centerIn: parent; text: "Rescan"; sz: Tok.tLabel; color: rpMa.containsMouse ? Tok.containerInk : Tok.ink2; font.weight: Font.Medium }
                        MouseArea { id: rpMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hub.refreshPorts() }
                    }
                }

                // ---- Systemd Service Health + Quick Log Peek ----
                Rectangle { visible: hub.coreServices.length > 0 || hub.failedServices.length > 0; Layout.fillWidth: true; implicitHeight: 1; color: hub.groupRule }
                RowLayout {
                    visible: hub.coreServices.length > 0 || hub.failedServices.length > 0
                    Layout.fillWidth: true
                    IndText { text: "Services"; sz: Tok.tLabel; color: Tok.ink3; font.weight: Font.DemiBold }
                    Item { Layout.fillWidth: true }
                    IndText {
                        visible: hub.failedServices.length > 0
                        text: hub.failedServices.length + " failed"
                        sz: Tok.tLabel; color: Tok.crit; font.weight: Font.DemiBold
                    }
                }
                Flow {
                    visible: hub.coreServices.length > 0 || hub.failedServices.length > 0
                    Layout.fillWidth: true; spacing: 5
                    Repeater {
                        model: hub.failedServices.concat(hub.coreServices)
                        delegate: Rectangle {
                            id: svcChip
                            required property var modelData
                            readonly property bool ok: modelData.state === "active"
                            readonly property bool bad: modelData.state === "failed"
                            implicitHeight: 24; implicitWidth: svRow.implicitWidth + 14; radius: 12
                            color: hub.logUnit === modelData.unit ? Tok.primaryContainer : (bad ? Tok.critWash : (svMa.containsMouse ? hub.rowHover : Tok.podFill))
                            MouseArea {
                                id: svMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: hub.peekLogs(svcChip.modelData.unit, svcChip.modelData.scope)
                            }
                            Row {
                                id: svRow; anchors.centerIn: parent; spacing: 5
                                Rectangle { width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter; color: svcChip.ok ? Tok.ok : (svcChip.bad ? Tok.crit : Tok.ink3) }
                                IndText { text: svcChip.modelData.label; sz: Tok.tLabel; color: hub.logUnit === modelData.unit ? Tok.containerInk : Tok.ink; anchors.verticalCenter: parent.verticalCenter }
                                Rectangle {
                                    visible: svcChip.modelData.scope === "user" && !svcChip.ok
                                    width: 16; height: 16; radius: 8; anchors.verticalCenter: parent.verticalCenter
                                    color: srMa.containsMouse ? Tok.primaryContainer : "transparent"
                                    Text { anchors.centerIn: parent; text: "refresh"; font.family: "Material Symbols Rounded"; font.pixelSize: 12; color: Tok.accent }
                                    MouseArea { id: srMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hub.restartSvc(svcChip.modelData.unit, svcChip.modelData.scope) }
                                }
                            }
                        }
                    }
                }
                Rectangle {
                    visible: hub.logUnit !== ""
                    Layout.fillWidth: true; implicitHeight: 88; radius: Tok.rRow
                    color: Tok.podFill; clip: true
                    Flickable {
                        anchors.fill: parent; anchors.margins: 8
                        contentWidth: width; contentHeight: logOut.implicitHeight; clip: true
                        Text { id: logOut; width: parent.width; text: hub.logText; color: Tok.ink2; font.family: Tok.mono; font.pixelSize: 10; wrapMode: Text.WrapAnywhere }
                    }
                }

                // ---- 9.0 Local Git Project Launchpad ----
                Rectangle { visible: hub.localProjects.length > 0; Layout.fillWidth: true; implicitHeight: 1; color: hub.groupRule }
                RowLayout {
                    visible: hub.localProjects.length > 0
                    Layout.fillWidth: true
                    IndText { text: "Local Projects"; sz: Tok.tLabel; color: Tok.ink3; font.weight: Font.DemiBold }
                    Item { Layout.fillWidth: true }
                    IndText { text: "LAN " + hub.lanIp; sz: Tok.tLabel; mono: true; color: Tok.ink3 }
                }
                Item {
                    visible: hub.localProjects.length > 0
                    Layout.fillWidth: true
                    implicitHeight: pjCol.implicitHeight
                    GlideHighlight { id: pjGlide; fill: hub.rowHover; rad: Tok.rRow; z: 0 }
                    ColumnLayout {
                        id: pjCol
                        anchors { left: parent.left; right: parent.right; top: parent.top }
                        spacing: Tok.s1
                        z: 1
                        Repeater {
                            model: hub.localProjects.slice(0, 5)
                            delegate: Rectangle {
                                id: pjRow
                                required property var modelData
                                readonly property bool chosen: hub.diffRepo === modelData.path
                                Layout.fillWidth: true; implicitHeight: 32; radius: Tok.rRow
                                color: chosen ? Tok.primaryContainer : "transparent"
                                MouseArea {
                                    id: pjMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onEntered: if (!pjRow.chosen) pjGlide.track(pjRow)
                                    onExited: pjGlide.leave(pjRow)
                                    onClicked: { pjGlide.reset(); hub.peekDiff(pjRow.modelData.path) }
                                }
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 6; spacing: 8
                                    Text { text: "folder_code"; font.family: "Material Symbols Rounded"; font.pixelSize: 15; color: Tok.accent }
                                    IndText { text: modelData.name; sz: Tok.tData; font.weight: Font.Medium; Layout.fillWidth: true; elide: Text.ElideRight }
                                    IndText { text: modelData.branch + (modelData.dirty > 0 ? (" · " + modelData.dirty + "*") : ""); sz: Tok.tLabel; mono: true; color: modelData.dirty > 0 ? Tok.warn : Tok.ink3 }
                                    Rectangle {
                                        implicitWidth: 22; implicitHeight: 22; radius: 11
                                        color: ktMa.containsMouse ? Tok.primaryContainer : "transparent"
                                        Text { anchors.centerIn: parent; text: "terminal"; font.family: "Material Symbols Rounded"; font.pixelSize: 13; color: Tok.ink2 }
                                        MouseArea { id: ktMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Quickshell.execDetached(["kitty", "--directory", pjRow.modelData.path]) }
                                    }
                                    Rectangle {
                                        implicitWidth: 22; implicitHeight: 22; radius: 11
                                        color: fmMa.containsMouse ? Tok.primaryContainer : "transparent"
                                        Text { anchors.centerIn: parent; text: "folder_open"; font.family: "Material Symbols Rounded"; font.pixelSize: 13; color: Tok.ink2 }
                                        MouseArea { id: fmMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Quickshell.execDetached(["sh", Qt.resolvedUrl("sea-files-launch.sh").toString().replace("file://", ""), pjRow.modelData.path]) }
                                    }
                                }
                            }
                        }
                    }
                }
                Rectangle {
                    visible: hub.diffRepo !== ""
                    Layout.fillWidth: true; implicitHeight: 82; radius: Tok.rRow
                    color: Tok.podFill; clip: true
                    Flickable {
                        anchors.fill: parent; anchors.margins: 8
                        contentWidth: width; contentHeight: diffOut.implicitHeight; clip: true
                        Text { id: diffOut; width: parent.width; text: hub.diffText; color: Tok.ink2; font.family: Tok.mono; font.pixelSize: 10; wrapMode: Text.WrapAnywhere }
                    }
                }
            }
                }
            }

            // Subtle scroll indicator when right column overflows
            Rectangle {
                visible: rightFlick.contentHeight > rightFlick.height + 2
                anchors { right: parent.right; rightMargin: -6 }
                width: 3; radius: 1.5
                y: rightFlick.contentHeight > 0 ? (rightFlick.contentY / rightFlick.contentHeight) * rightFlick.height : 0
                height: rightFlick.contentHeight > 0 ? Math.max(24, (rightFlick.height / rightFlick.contentHeight) * rightFlick.height) : 0
                color: Tok.alpha(Tok.ink, rightFlick.moving ? 0.34 : 0.14)
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
            }
        }
    }
}
