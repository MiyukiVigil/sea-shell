import QtQuick
import QtQuick.Layouts

// Sea Guard shared-pool dropdown opened from the top bar pill.
ColumnLayout {
    id: sgDrop
    required property var shellRoot
    spacing: Tok.s3

    readonly property var st: shellRoot ? shellRoot.seaGuardStatus : null
    readonly property var pol: shellRoot ? shellRoot.seaGuardPolicy : null
    readonly property bool locked: !!(st && st.locked)
    readonly property int remMin: st ? Math.floor(st.remaining_secs / 60) : 0
    readonly property int usedMin: st ? Math.floor(st.total_used_secs / 60) : 0
    readonly property int limMin: st ? Math.floor(st.daily_limit_secs / 60) : 60

    // Header row
    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        Rectangle {
            visible: !!(sgDrop.shellRoot && sgDrop.shellRoot.popBack !== "")
            width: 28; height: 28; radius: 14
            color: sgBackMa.containsMouse ? Tok.pillBg : Tok.wellFill
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            Text {
                anchors.centerIn: parent; text: "arrow_back"
                font.family: "Material Symbols Rounded"
                font.variableAxes: ({ "FILL": 0, "wght": 500 })
                font.pixelSize: 17; color: sgBackMa.containsMouse ? Tok.accent : Tok.ink
            }
            MouseArea { id: sgBackMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: if (sgDrop.shellRoot) sgDrop.shellRoot.goBackPop() }
        }
        Sym { visible: !(sgDrop.shellRoot && sgDrop.shellRoot.popBack !== ""); text: sgDrop.locked ? "lock" : "shield"; sz: 18; color: sgDrop.locked ? Tok.crit : Tok.accent }
        Text {
            text: "Sea Guard"
            color: Tok.ink; font.pixelSize: Tok.tBody; font.weight: 700; font.family: Tok.sans
            Layout.fillWidth: true
        }
        Rectangle {
            radius: Tok.rSmall
            color: !sgDrop.st ? Tok.wellFill : (sgDrop.locked ? Tok.critWash : Tok.okWash)
            implicitHeight: 22; implicitWidth: stLbl.implicitWidth + 14
            Text {
                id: stLbl; anchors.centerIn: parent
                text: !sgDrop.st ? "Offline"
                    : (sgDrop.st.weekend_free_active ? "Weekend Free"
                    : (sgDrop.st.peek_active ? "Info Peek"
                    : (sgDrop.locked ? "Locked" : "Active")))
                color: !sgDrop.st ? Tok.ink3 : (sgDrop.locked ? Tok.crit : Tok.ok)
                font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.sans
            }
        }
    }

    // Hero KPI pod
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: heroCol.implicitHeight + 24
        radius: Tok.rRow
        color: Tok.wellFill

        ColumnLayout {
            id: heroCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: !sgDrop.st ? "--"
                        : (sgDrop.st.weekend_free_active ? "∞" : (sgDrop.remMin + "m"))
                    color: sgDrop.locked ? Tok.crit : (sgDrop.st && sgDrop.st.weekend_free_active ? Tok.ok : Tok.ink)
                    font.pixelSize: Tok.tKpi; font.weight: 700; font.family: Tok.mono
                }
                ColumnLayout {
                    spacing: 1; Layout.fillWidth: true
                    Text {
                        text: !sgDrop.st ? "Offline"
                            : (sgDrop.st.weekend_free_active ? "Unlimited today"
                            : (sgDrop.locked ? sgDrop.st.reason : "left in shared pool"))
                        color: sgDrop.locked ? Tok.crit : Tok.ink2
                        font.pixelSize: Tok.tData; font.weight: 600; font.family: Tok.sans
                        elide: Text.ElideRight; Layout.fillWidth: true
                    }
                    Text {
                        text: !sgDrop.st ? "sea-guardd offline"
                            : (sgDrop.st.weekend_free_active
                               ? (sgDrop.usedMin + "m used · less use = more Pearls")
                               : (sgDrop.usedMin + "m / " + sgDrop.limMin + "m used today"))
                        color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.mono
                        elide: Text.ElideRight; Layout.fillWidth: true
                    }
                }
            }

            // Progress bar
            Rectangle {
                Layout.fillWidth: true; height: 6; radius: 3; color: Tok.track
                Rectangle {
                    height: parent.height; radius: 3
                    width: {
                        if (!sgDrop.st || sgDrop.st.daily_limit_secs <= 0) return 0;
                        var frac = Math.min(1.0, sgDrop.st.total_used_secs / sgDrop.st.daily_limit_secs);
                        return Math.round(parent.width * frac);
                    }
                    color: sgDrop.locked ? Tok.crit : Tok.accent
                    Behavior on width { NumberAnimation { duration: Tok.mBase; easing.type: Tok.mEase } }
                }
            }
        }
    }

    // Per-device usage breakdown
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        visible: sgDrop.st !== null

        Repeater {
            model: {
                if (!sgDrop.st || !sgDrop.st.devices) return [];
                var out = [];
                var devs = sgDrop.st.devices;
                for (var k in devs) {
                    out.push({ name: k, secs: devs[k] });
                }
                out.sort(function(a, b) { return b.secs - a.secs; });
                return out;
            }
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true; spacing: 8
                Sym {
                    text: modelData.name.indexOf("android") === 0 ? "smartphone" : "computer"
                    sz: 14; color: Tok.ink3
                }
                Text {
                    text: modelData.name; color: Tok.ink2; font.pixelSize: Tok.tData; font.family: Tok.sans
                    Layout.fillWidth: true; elide: Text.ElideRight
                }
                Text {
                    text: Math.floor(modelData.secs / 60) + "m"
                    color: Tok.ink; font.pixelSize: Tok.tData; font.weight: 600; font.family: Tok.mono
                }
            }
        }

        Text {
            visible: !sgDrop.st || !sgDrop.st.devices || Object.keys(sgDrop.st.devices).length === 0
            text: "0m doomscroll usage across PC & Android today."
            color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.sans
        }
    }

    // Tide Pearls, Pinned Treat Jar & Reclaimed Time strip
    Rectangle {
        visible: sgDrop.st !== null
        Layout.fillWidth: true
        implicitHeight: pearlsCol.implicitHeight + 16
        radius: Tok.rRow
        color: Tok.wellFill
        ColumnLayout {
            id: pearlsCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Sym { text: "workspace_premium"; sz: 15; color: Tok.accent }
                Text {
                    text: sgDrop.st ? ((sgDrop.st.pearls || 0) + " Pearls · " + (sgDrop.st.streak_days || 0) + "d streak") : ""
                    color: Tok.ink; font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.mono
                    Layout.fillWidth: true; elide: Text.ElideRight
                }
                Text {
                    text: sgDrop.st ? ("+" + (sgDrop.st.projected_pearls_today || 0) + " tonight") : ""
                    color: Tok.ok; font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.mono
                }
            }

            // Pinned Treat Jar mini progress
            ColumnLayout {
                visible: !!(sgDrop.st && sgDrop.st.pinned_title && sgDrop.st.pinned_cost > 0)
                Layout.fillWidth: true
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: sgDrop.st ? ("Treat: " + sgDrop.st.pinned_title) : ""
                        color: Tok.ink2; font.pixelSize: Tok.tLabel; font.family: Tok.sans
                        Layout.fillWidth: true; elide: Text.ElideRight
                    }
                    Text {
                        text: sgDrop.st ? ((sgDrop.st.pearls || 0) + "/" + sgDrop.st.pinned_cost) : ""
                        color: (sgDrop.st && (sgDrop.st.pearls || 0) >= sgDrop.st.pinned_cost) ? Tok.ok : Tok.accent
                        font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.mono
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; height: 4; radius: 2; color: Tok.track
                    Rectangle {
                        height: parent.height; radius: 2
                        width: {
                            if (!sgDrop.st || !sgDrop.st.pinned_cost) return 0;
                            return Math.round(parent.width * Math.min(1.0, (sgDrop.st.pearls || 0) / sgDrop.st.pinned_cost));
                        }
                        color: (sgDrop.st && (sgDrop.st.pearls || 0) >= sgDrop.st.pinned_cost) ? Tok.ok : Tok.accent
                    }
                }
            }

            Text {
                visible: !!(sgDrop.st && sgDrop.st.reclaimed_equiv)
                Layout.fillWidth: true; elide: Text.ElideRight
                text: sgDrop.st ? ("Reclaimed: " + sgDrop.st.reclaimed_equiv) : ""
                color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.sans
            }
        }
    }

    Rectangle { Layout.fillWidth: true; height: 1; color: Tok.hairline }

    // Footer: Curfew + Master Key badge
    RowLayout {
        Layout.fillWidth: true; spacing: 6
        Rectangle {
            radius: Tok.rSmall; color: Tok.pillBg
            implicitHeight: 22; implicitWidth: cfTxt.implicitWidth + 12
            Text {
                id: cfTxt; anchors.centerIn: parent
                text: sgDrop.st ? ("Curfew " + sgDrop.st.curfew_start + "–" + sgDrop.st.curfew_end) : "Curfew 19:00–07:00"
                color: Tok.accent; font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.mono
            }
        }
        Item { Layout.fillWidth: true }
        Text {
            text: (sgDrop.st && sgDrop.st.has_master_key) ? "Master Key armed" : "Unarmed"
            color: (sgDrop.st && sgDrop.st.has_master_key) ? Tok.ok : Tok.ink3
            font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.sans
        }
    }
}
