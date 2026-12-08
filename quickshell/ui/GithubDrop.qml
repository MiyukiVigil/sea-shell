// sea-shell — GitHub & Focus Scenes dropdown (Tok v2 Material You × sea-shell).
import QtQuick
import Quickshell

Column {
    id: ghd
    property var shellRoot: null
    spacing: 10

    readonly property var gh: (shellRoot && shellRoot.github) ? shellRoot.github : ({})
    readonly property bool ok: !!(gh && gh.ok)
    readonly property var weeks: (gh && gh.weeks) ? gh.weeks : []
    readonly property var repos: (gh && gh.repos) ? gh.repos : []

    DropHeader {
        backIcon: (shellRoot && shellRoot.popBack !== "") ? "arrow_back" : ""
        onBack: if (shellRoot) shellRoot.goBackPop()
        icon: shellRoot ? (shellRoot.githubPillIcon || "code") : "code"
        title: ghd.ok ? ("@" + ghd.gh.login) : "GitHub"
        status: ghd.ok ? (ghd.gh.streak + " day streak · " + ghd.gh.today + " today") : "Not connected"
        tone: ghd.ok ? ((ghd.gh.today > 0) ? "ok" : "accent") : "neutral"
        value: ghd.ok ? (ghd.gh.streak + "d") : ""
        actionIcon: "refresh"
        onAction: if (shellRoot) shellRoot.refreshGithub(true)
    }

    // ---- 3 tonal metric pods (Today · Streak · Year) ----
    Row {
        width: parent.width; spacing: 8
        Repeater {
            model: [
                { v: String(ghd.gh.today || 0),  l: "Today",  hi: (ghd.gh.today || 0) > 0 },
                { v: String(ghd.gh.streak || 0), l: "Streak", hi: false },
                { v: String(ghd.gh.year || 0),   l: "Year",   hi: false }
            ]
            delegate: Rectangle {
                required property var modelData
                width: (ghd.width - 16) / 3; height: 58; radius: Tok.rPod
                color: modelData.hi ? Tok.primaryContainer : Tok.wellFill
                Column {
                    anchors.centerIn: parent; spacing: 2
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.v
                        color: modelData.hi ? Tok.containerInk : Tok.ink
                        font.pixelSize: 20; font.family: Tok.mono; font.weight: Font.Bold; font.features: ({ "tnum": 1 })
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.l
                        color: modelData.hi ? Tok.alpha(Tok.containerInk, 0.78) : Tok.ink3
                        font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.Medium
                    }
                }
            }
        }
    }

    // ---- Contribution heatmap pod ----
    Rectangle {
        visible: ghd.ok && ghd.weeks.length > 0
        width: parent.width; height: ghGridHost.height + 20; radius: Tok.rPod; color: Tok.wellFill
        Item {
            id: ghGridHost
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
            readonly property int nWeeks: ghd.weeks.length
            readonly property int cell: nWeeks > 0 ? Math.max(5, Math.floor((width - 2 * Math.max(0, nWeeks - 1)) / nWeeks)) : 8
            height: nWeeks > 0 ? (cell * 7 + 12) : 0
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 2
                Repeater {
                    model: ghd.weeks
                    delegate: Column {
                        required property var modelData
                        spacing: 2
                        Repeater {
                            model: modelData
                            delegate: Rectangle {
                                required property var modelData
                                width: ghGridHost.cell; height: ghGridHost.cell
                                radius: Math.max(2, ghGridHost.cell * 0.28)
                                color: {
                                    var n = Number(modelData.level) || 0;
                                    if (n <= 0) return Tok.track;
                                    if (n === 1) return Tok.alpha(Tok.accent, 0.30);
                                    if (n === 2) return Tok.alpha(Tok.accent, 0.52);
                                    if (n === 3) return Tok.alpha(Tok.accent, 0.76);
                                    return Tok.accent;
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- Watched repos pod ----
    DropSection { visible: ghd.repos.length > 0; text: "Watched repositories"; note: String(ghd.repos.length) }
    Rectangle {
        visible: ghd.repos.length > 0
        width: parent.width; height: repoCol.implicitHeight + 12; radius: Tok.rPod; color: Tok.wellFill
        Column {
            id: repoCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
            spacing: 2
            Repeater {
                model: ghd.repos.slice(0, 4)
                delegate: DropRow {
                    required property var modelData
                    icon: modelData.ci === "ok" ? "check_circle" : (modelData.ci === "fail" ? "cancel" : (modelData.ci === "running" ? "pending" : "folder_code"))
                    label: modelData.repo || ""
                    value: (modelData.prs || 0) + " PR"
                    tone: modelData.ci === "ok" ? "ok" : (modelData.ci === "fail" ? "crit" : (modelData.ci === "running" ? "warn" : "neutral"))
                    onClicked: if (modelData.url) Quickshell.execDetached(["xdg-open", modelData.url])
                }
            }
        }
    }

    // ---- Empty / Sign in notice ----
    Rectangle {
        visible: !ghd.ok
        width: parent.width; height: errLbl.implicitHeight + 20; radius: Tok.rPod; color: Tok.wellFill
        Text {
            id: errLbl
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
            horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            text: (ghd.gh && ghd.gh.error) ? ghd.gh.error : "Sign in with gh auth login"
            color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans
        }
    }

    // ---- Focus scenes ----
    DropSection { text: "Focus scene" }
    Flow {
        width: parent.width; spacing: 6
        Repeater {
            model: {
                var p = (shellRoot && shellRoot.focusProfiles) ? shellRoot.focusProfiles : ({});
                var keys = Object.keys(p);
                if (keys.indexOf("clear") < 0) keys.push("clear");
                return keys;
            }
            delegate: Rectangle {
                required property var modelData
                readonly property var prof: (shellRoot && shellRoot.focusProfiles && shellRoot.focusProfiles[modelData])
                    ? shellRoot.focusProfiles[modelData]
                    : ({ label: modelData, icon: "circle" })
                readonly property bool on: shellRoot ? (shellRoot.focusId === modelData || (modelData === "clear" && !shellRoot.focusId)) : false
                width: focRow.implicitWidth + 18; height: 30; radius: 15
                color: on ? Tok.primaryContainer : (focMa.containsMouse ? Tok.podFill : Tok.wellFill)
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                Row {
                    id: focRow; anchors.centerIn: parent; spacing: 5
                    Text {
                        text: prof.icon || "circle"
                        font.family: "Material Symbols Rounded"; font.variableAxes: ({ "FILL": 0, "wght": 500 })
                        font.pixelSize: 14
                        color: on ? Tok.containerInk : Tok.ink2
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: prof.label || modelData
                        color: on ? Tok.containerInk : Tok.ink2
                        font.pixelSize: 11; font.family: Tok.sans; font.weight: on ? Font.DemiBold : Font.Medium
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                MouseArea { id: focMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (shellRoot) shellRoot.applyFocus(modelData) }
            }
        }
    }
}
