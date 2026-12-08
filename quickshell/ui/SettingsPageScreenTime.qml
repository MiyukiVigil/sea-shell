// Settings → ScreenTime. Built the first time it is opened; see PageLoader in settings.qml.
import QtQuick
import QtQuick.Layouts
import Quickshell.Io

ColumnLayout {
    id: stPage
    property int tabIdx: 18
    visible: root.tab === 18; Layout.fillWidth: true; spacing: 14

    // Live Sea Guard state polled from `sea-guard-ctl status`
    property var guardStatus: null
    property var guardPolicy: null
    property var guardRewards: null
    property string guardError: ""
    property bool guardShowTargets: false
    property real reefPhase: 0.0

    Timer {
        interval: 60
        running: stPage.visible && stPage.guardStatus !== null
        repeat: true
        onTriggered: {
            stPage.reefPhase = (stPage.reefPhase + 0.045) % (Math.PI * 2);
            if (reefCv) reefCv.requestPaint();
        }
    }

    Process {
        id: guardPollProc
        command: ["sea-guard-ctl", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(this.text);
                    if (j && j.ok) {
                        stPage.guardStatus = j.status;
                        stPage.guardPolicy = j.policy;
                        if (j.rewards) stPage.guardRewards = j.rewards;
                        stPage.guardError = "";
                    } else if (j && j.error) {
                        stPage.guardError = j.error;
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: guardActionProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(this.text);
                    if (j && !j.ok && j.error) {
                        stPage.guardError = j.error;
                    } else {
                        stPage.guardError = "";
                    }
                } catch (e) {}
                guardPollProc.running = true;
            }
        }
    }

    Timer {
        interval: 4000
        running: stPage.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!guardPollProc.running) guardPollProc.running = true;
        }
    }

    function guardRun(args) {
        if (guardActionProc.running) return;
        guardActionProc.command = ["sea-guard-ctl"].concat(args);
        guardActionProc.running = true;
    }

    MacHeaderCard {
        icon: "hourglass_top"
        badgeColor: "#5856D6"
        title: "Screen Time & Sea Guard"
        description: "Review active focus time, enforce a shared daily anti-doomscroll pool across PC and Android, and lock distractions overnight."
    }

    Section { title: "Sea Guard · Anti-Doomscroll"; icon: "shield" }

    // Pure Tok v2 card (matches MacHeaderCard / ToggleCard surface & radii)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: guardCol.implicitHeight + 32
        radius: Tok.rPod
        color: root.cardFill
        clip: true

        ColumnLayout {
            id: guardCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 14

            // Hero KPI + Status & Curfew pills
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                RowLayout {
                    spacing: 8
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    Text {
                        text: !stPage.guardStatus ? "--"
                              : (stPage.guardStatus.weekend_free_active ? "∞" : (Math.floor(stPage.guardStatus.remaining_secs / 60) + "m"))
                        color: (stPage.guardStatus && stPage.guardStatus.locked)
                               ? Tok.crit
                               : (stPage.guardStatus && stPage.guardStatus.weekend_free_active ? Tok.ok : Tok.ink)
                        font.pixelSize: Tok.tKpi
                        font.weight: 700
                        font.family: Tok.mono
                    }
                    ColumnLayout {
                        spacing: 1
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        Text {
                            text: !stPage.guardStatus ? "Offline"
                                  : (stPage.guardStatus.weekend_free_active ? "Unlimited today (Weekend)"
                                  : (stPage.guardStatus.locked ? stPage.guardStatus.reason : "left in shared pool"))
                            color: (stPage.guardStatus && stPage.guardStatus.locked) ? Tok.crit : Tok.ink2
                            font.pixelSize: Tok.tData
                            font.weight: 600
                            font.family: Tok.sans
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Text {
                            text: {
                                if (!stPage.guardStatus) return "sea-guardd not running";
                                var used = Math.floor(stPage.guardStatus.total_used_secs / 60);
                                var lim = Math.floor(stPage.guardStatus.daily_limit_secs / 60);
                                if (stPage.guardStatus.weekend_free_active) {
                                    return used + "m used today · less use earns more Pearls";
                                }
                                return used + "m / " + lim + "m used today";
                            }
                            color: Tok.ink3
                            font.pixelSize: Tok.tLabel
                            font.family: Tok.mono
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }

                // Semantic status pill
                Rectangle {
                    radius: Tok.rSmall
                    color: !stPage.guardStatus
                           ? Tok.wellFill
                           : (stPage.guardStatus.locked ? Tok.critWash : Tok.okWash)
                    implicitHeight: 24
                    implicitWidth: statusPillRow.implicitWidth + 16
                    RowLayout {
                        id: statusPillRow
                        anchors.centerIn: parent
                        spacing: 5
                        Rectangle {
                            width: 6; height: 6; radius: 3
                            color: !stPage.guardStatus
                                   ? Tok.ink3
                                   : (stPage.guardStatus.locked ? Tok.crit : Tok.ok)
                        }
                        Text {
                            text: !stPage.guardStatus
                                  ? "Offline"
                                  : (stPage.guardStatus.weekend_free_active ? "Weekend Free"
                                  : (stPage.guardStatus.peek_active ? "Info Peek"
                                  : (stPage.guardStatus.locked ? "Locked" : "Active")))
                            color: !stPage.guardStatus
                                   ? Tok.ink3
                                   : (stPage.guardStatus.locked ? Tok.crit : Tok.ok)
                            font.pixelSize: Tok.tLabel
                            font.weight: 600
                            font.family: Tok.sans
                        }
                    }
                }

                // Curfew pill
                Rectangle {
                    radius: Tok.rSmall
                    color: Tok.pillBg
                    implicitHeight: 24
                    implicitWidth: curfewLbl.implicitWidth + 16
                    Text {
                        id: curfewLbl
                        anchors.centerIn: parent
                        text: stPage.guardStatus
                              ? ("Curfew " + stPage.guardStatus.curfew_start + "–" + stPage.guardStatus.curfew_end)
                              : "Curfew 19:00–07:00"
                        color: Tok.accent
                        font.pixelSize: Tok.tLabel
                        font.weight: 600
                        font.family: Tok.mono
                    }
                }
            }

            // Sleek Tok progress track
            Rectangle {
                Layout.fillWidth: true
                height: 6
                radius: 3
                color: Tok.track
                Rectangle {
                    height: parent.height
                    radius: 3
                    width: {
                        if (!stPage.guardStatus || stPage.guardStatus.daily_limit_secs <= 0) return 0;
                        var frac = Math.min(1.0, stPage.guardStatus.total_used_secs / stPage.guardStatus.daily_limit_secs);
                        return Math.round(parent.width * frac);
                    }
                    color: (stPage.guardStatus && stPage.guardStatus.locked) ? Tok.crit : Tok.accent
                    Behavior on width { NumberAnimation { duration: Tok.mBase; easing.type: Tok.mEase } }
                }
            }

            // Wrapped per-device breakdown caption (never overflows!)
            Text {
                visible: stPage.guardStatus && stPage.guardStatus.devices && Object.keys(stPage.guardStatus.devices).length > 0
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: {
                    if (!stPage.guardStatus || !stPage.guardStatus.devices) return "";
                    var parts = [];
                    var devs = stPage.guardStatus.devices;
                    for (var k in devs) {
                        var label = k.indexOf("android-") === 0 ? ("Phone " + k.slice(8, 12)) : k;
                        parts.push(label + ": " + Math.floor(devs[k] / 60) + "m");
                    }
                    return "Per device: " + parts.join(" · ");
                }
                color: Tok.ink3
                font.pixelSize: Tok.tLabel
                font.family: Tok.mono
            }

            // Three compact tonal stat pods
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 52
                    radius: Tok.rRow
                    color: Tok.wellFill
                    ColumnLayout {
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                        spacing: 2
                        Text {
                            text: stPage.guardPolicy ? ((stPage.guardPolicy.android_packages || []).length + " apps") : "--"
                            color: Tok.ink; font.pixelSize: Tok.tDense; font.weight: 700; font.family: Tok.mono
                        }
                        Text {
                            text: "Android · WhatsApp allowed"
                            color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.sans; elide: Text.ElideRight; Layout.fillWidth: true
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 52
                    radius: Tok.rRow
                    color: Tok.wellFill
                    ColumnLayout {
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                        spacing: 2
                        Text {
                            text: stPage.guardPolicy ? ((stPage.guardPolicy.domains || []).length + " sites") : "--"
                            color: Tok.ink; font.pixelSize: Tok.tDense; font.weight: 700; font.family: Tok.mono
                        }
                        Text {
                            text: "Web · + /shorts & /reels"
                            color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.sans; elide: Text.ElideRight; Layout.fillWidth: true
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 52
                    radius: Tok.rRow
                    color: Tok.wellFill
                    ColumnLayout {
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                        spacing: 2
                        Text {
                            text: (stPage.guardStatus && stPage.guardStatus.has_master_key) ? "Armed" : "Unarmed"
                            color: (stPage.guardStatus && stPage.guardStatus.has_master_key) ? Tok.ok : Tok.warn
                            font.pixelSize: Tok.tDense; font.weight: 700; font.family: Tok.sans
                        }
                        Text {
                            text: "Master Key ratchet"
                            color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.sans; elide: Text.ElideRight; Layout.fillWidth: true
                        }
                    }
                }
            }

            // Hairline separator
            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Tok.hairline
            }

            // Daily pool ratchet chips + expandable blocked list toggle
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    text: "Daily pool"
                    color: Tok.ink2
                    font.pixelSize: Tok.tData
                    font.weight: 500
                    font.family: Tok.sans
                    Layout.rightMargin: 4
                }

                Repeater {
                    model: [30, 60, 90, 120]
                    delegate: Chip {
                        required property var modelData
                        label: modelData + "m"
                        on: stPage.guardPolicy && Math.round(stPage.guardPolicy.daily_limit_secs / 60) === modelData
                        onPicked: stPage.guardRun(["set-limit", String(modelData)])
                    }
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    visible: stPage.guardStatus && stPage.guardStatus.locked && (stPage.guardStatus.peeks_left_today || 0) > 0
                    radius: Tok.rSmall
                    color: Tok.pillBg
                    implicitHeight: 26
                    implicitWidth: peekLbl.implicitWidth + 16
                    Text {
                        id: peekLbl
                        anchors.centerIn: parent
                        text: "5m Info Peek (" + (stPage.guardStatus ? stPage.guardStatus.peeks_left_today : 0) + ")"
                        color: Tok.accent
                        font.pixelSize: Tok.tLabel
                        font.weight: 600
                        font.family: Tok.sans
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: stPage.guardRun(["peek"])
                    }
                }

                Rectangle {
                    radius: Tok.rSmall
                    color: targetsMa.containsMouse ? Tok.track : Tok.wellFill
                    implicitHeight: 26
                    implicitWidth: targetsLbl.implicitWidth + 16
                    Text {
                        id: targetsLbl
                        anchors.centerIn: parent
                        text: stPage.guardShowTargets ? "Hide list" : "Blocked list"
                        color: Tok.ink2
                        font.pixelSize: Tok.tLabel
                        font.weight: 500
                        font.family: Tok.sans
                    }
                    MouseArea {
                        id: targetsMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: stPage.guardShowTargets = !stPage.guardShowTargets
                    }
                }
            }

            // Expandable blocked targets well (cleanly tucked away by default)
            Rectangle {
                visible: stPage.guardShowTargets && stPage.guardPolicy !== null
                Layout.fillWidth: true
                implicitHeight: targetsWellCol.implicitHeight + 20
                radius: Tok.rRow
                color: Tok.wellFill

                ColumnLayout {
                    id: targetsWellCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                    spacing: 6

                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        text: stPage.guardPolicy
                              ? ("Websites (" + (stPage.guardPolicy.domains || []).length + "): " + (stPage.guardPolicy.domains || []).join(", "))
                              : ""
                        color: Tok.ink2; font.pixelSize: Tok.tLabel; font.family: Tok.mono; lineHeight: 1.35
                    }
                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        text: stPage.guardPolicy
                              ? ("Desktop apps (" + (stPage.guardPolicy.desktop_apps || []).length + "): " + (stPage.guardPolicy.desktop_apps || []).join(", "))
                              : ""
                        color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.mono; lineHeight: 1.35
                    }
                }
            }

            // Inline error banner (e.g. when trying to loosen without Master Key)
            Rectangle {
                visible: stPage.guardError.length > 0
                Layout.fillWidth: true
                implicitHeight: errText.implicitHeight + 14
                radius: Tok.rSmall
                color: Tok.critWash
                Text {
                    id: errText
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                    wrapMode: Text.WordWrap
                    text: stPage.guardError
                    color: Tok.crit; font.pixelSize: Tok.tLabel; font.weight: 500; font.family: Tok.sans
                }
            }
        }
    }

    // ---- Tide Pearls & Clean Streaks Reward Card (Pure Tok v2) ----
    Section { title: "Tide Pearls · Clean Rewards"; icon: "workspace_premium"; visible: stPage.guardStatus !== null }

    Rectangle {
        visible: stPage.guardStatus !== null
        Layout.fillWidth: true
        implicitHeight: rewCol.implicitHeight + 32
        radius: Tok.rPod
        color: root.cardFill

        ColumnLayout {
            id: rewCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                ColumnLayout {
                    spacing: 1
                    RowLayout {
                        spacing: 6
                        Text {
                            text: stPage.guardStatus ? String(stPage.guardStatus.pearls || 0) : "0"
                            color: Tok.accent; font.pixelSize: Tok.tKpi; font.weight: 700; font.family: Tok.mono
                        }
                        Text {
                            text: "Pearls"
                            color: Tok.ink2; font.pixelSize: Tok.tData; font.weight: 600; font.family: Tok.sans
                            Layout.alignment: Qt.AlignBottom; Layout.bottomMargin: 4
                        }
                    }
                    Text {
                        text: stPage.guardStatus
                              ? ((stPage.guardStatus.rank || "Driftwood") + " · " + (stPage.guardStatus.lifetime_pearls || 0) + " / " + (stPage.guardStatus.next_rank_pearls || 50) + " lifetime XP")
                              : ""
                        color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.mono
                    }
                }
                Item { Layout.fillWidth: true }

                // Projected tonight pill
                Rectangle {
                    radius: Tok.rSmall
                    color: Tok.okWash
                    implicitHeight: 26; implicitWidth: projTxt.implicitWidth + 16
                    Text {
                        id: projTxt; anchors.centerIn: parent
                        text: stPage.guardStatus
                              ? ("+" + (stPage.guardStatus.projected_pearls_today || 0) + " tonight · " + (stPage.guardStatus.projected_tier_today || "Golden Tide"))
                              : ""
                        color: Tok.ok; font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.mono
                    }
                }
            }

            // Zero-Shame Recovery Quest Banner (only visible when active)
            Rectangle {
                visible: !!(stPage.guardStatus && stPage.guardStatus.recovery_quest)
                Layout.fillWidth: true
                implicitHeight: rqCol.implicitHeight + 18
                radius: Tok.rRow
                color: Tok.warnWash
                ColumnLayout {
                    id: rqCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 9 }
                    spacing: 2
                    Text {
                        text: (stPage.guardStatus && stPage.guardStatus.recovery_quest)
                              ? ("Recovery Quest · Restore your " + stPage.guardStatus.recovery_quest.target_streak + "d streak!")
                              : ""
                        color: Tok.warn; font.pixelSize: Tok.tData; font.weight: 700; font.family: Tok.sans
                    }
                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        text: {
                            if (!stPage.guardStatus || !stPage.guardStatus.recovery_quest) return "";
                            var left = Math.max(1, 2 - (stPage.guardStatus.recovery_quest.focus_sessions_done || 0));
                            return "Stay under 50% today OR complete " + left + " Focus session(s) in Focus Reef — zero shame!";
                        }
                        color: Tok.ink2; font.pixelSize: Tok.tLabel; font.family: Tok.sans
                    }
                }
            }

            // Living Zero-Guilt Coastal Reef Canvas (Tok v2)
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 102
                radius: Tok.rRow
                color: Tok.wellFill
                clip: true

                Canvas {
                    id: reefCv
                    anchors.fill: parent
                    onPaint: {
                        var ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        var w = width, h = height;
                        var ph = stPage.reefPhase;
                        var lp = stPage.guardStatus ? (stPage.guardStatus.lifetime_pearls || 0) : 0;
                        var stage = lp >= 400 ? 5 : (lp >= 200 ? 4 : (lp >= 100 ? 3 : (lp >= 40 ? 2 : (lp >= 10 ? 1 : 0))));

                        // Calm ocean tint derived from Tok.accent
                        var grad = ctx.createLinearGradient(0, 0, 0, h);
                        grad.addColorStop(0, Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, Tok.light ? 0.16 : 0.24));
                        grad.addColorStop(1, Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, 0.03));
                        ctx.fillStyle = grad;
                        ctx.fillRect(0, 0, w, h);

                        // Soft seabed contour
                        ctx.beginPath();
                        ctx.moveTo(0, h * 0.80);
                        ctx.bezierCurveTo(w * 0.30, h * 0.72, w * 0.68, h * 0.88, w, h * 0.76);
                        ctx.lineTo(w, h); ctx.lineTo(0, h); ctx.closePath();
                        ctx.fillStyle = Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, 0.16);
                        ctx.fill();

                        // Swaying kelp fronds (always calm & alive)
                        var kelps = [0.09, 0.14, 0.84, 0.90];
                        ctx.strokeStyle = Qt.rgba(Tok.ok.r, Tok.ok.g, Tok.ok.b, 0.58);
                        ctx.lineWidth = 3;
                        ctx.lineCap = "round";
                        for (var k = 0; k < kelps.length; k++) {
                            var bx = w * kelps[k];
                            var sw = Math.sin(ph + k * 1.1) * 7;
                            ctx.beginPath();
                            ctx.moveTo(bx, h * 0.92);
                            ctx.quadraticCurveTo(bx + sw, h * 0.62, bx + sw * 1.35, h * (k % 2 === 0 ? 0.34 : 0.44));
                            ctx.stroke();
                        }

                        // Rising pearl bubbles
                        for (var b = 0; b < 4; b++) {
                            var bp = ((ph / (Math.PI * 2)) + b * 0.25) % 1.0;
                            var rx = w * (0.24 + b * 0.17) + Math.sin(ph + b) * 4;
                            var ry = h * (0.86 - bp * 0.74);
                            ctx.beginPath();
                            ctx.arc(rx, ry, 2.2 + (b % 2) * 1.3, 0, Math.PI * 2);
                            ctx.fillStyle = Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, (1 - bp) * 0.48);
                            ctx.fill();
                        }

                        // Stage >= 1: Coral blooms
                        if (stage >= 1) {
                            ctx.fillStyle = Qt.rgba(Tok.warn.r, Tok.warn.g, Tok.warn.b, 0.65);
                            ctx.beginPath(); ctx.arc(w * 0.32, h * 0.82, 8, 0, Math.PI * 2); ctx.fill();
                            ctx.beginPath(); ctx.arc(w * 0.36, h * 0.85, 5.5, 0, Math.PI * 2); ctx.fill();
                            ctx.fillStyle = Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, 0.55);
                            ctx.beginPath(); ctx.arc(w * 0.68, h * 0.84, 6.5, 0, Math.PI * 2); ctx.fill();
                        }

                        // Stage >= 2: Swimming reef fish
                        if (stage >= 2) {
                            var fx = w * (0.40 + 0.14 * Math.sin(ph));
                            var fy = h * (0.48 + 0.06 * Math.cos(ph * 1.4));
                            ctx.fillStyle = Tok.warn;
                            ctx.beginPath();
                            ctx.ellipse(fx - 9, fy - 4.5, 18, 9);
                            ctx.fill();
                        }

                        // Stage >= 3: Drifting jellyfish
                        if (stage >= 3) {
                            var jx = w * 0.66 + Math.cos(ph) * 8;
                            var jy = h * 0.34 + Math.sin(ph * 1.2) * 5;
                            ctx.fillStyle = Qt.rgba(Tok.accent.r, Tok.accent.g, Tok.accent.b, 0.72);
                            ctx.beginPath();
                            ctx.arc(jx, jy, 9, Math.PI, 0);
                            ctx.fill();
                        }

                        // Stage >= 4: Gliding sea turtle
                        if (stage >= 4) {
                            var tx = w * (0.50 + 0.18 * Math.cos(ph * 0.7));
                            var ty = h * 0.28 + Math.sin(ph) * 4;
                            ctx.fillStyle = Qt.rgba(Tok.ok.r, Tok.ok.g, Tok.ok.b, 0.78);
                            ctx.beginPath();
                            ctx.ellipse(tx - 11, ty - 6, 22, 12);
                            ctx.fill();
                        }
                    }
                }

                Rectangle {
                    anchors { left: parent.left; bottom: parent.bottom; margins: 8 }
                    radius: Tok.rSmall
                    color: Qt.rgba(root.cardFill.r, root.cardFill.g, root.cardFill.b, 0.84)
                    implicitHeight: 20; implicitWidth: reefCap.implicitWidth + 12
                    Text {
                        id: reefCap; anchors.centerIn: parent
                        text: {
                            var lp = stPage.guardStatus ? (stPage.guardStatus.lifetime_pearls || 0) : 0;
                            var nxt = stPage.guardStatus ? (stPage.guardStatus.next_rank_pearls || 50) : 50;
                            if (lp >= 400) return "Sanctuary thriving · Abyssal Guardian";
                            if (lp >= 200) return "Sea Turtle gliding · " + (nxt - lp) + " Pearls to next tier";
                            if (lp >= 100) return "Jellyfish drifting · " + (nxt - lp) + " Pearls to Sea Turtle";
                            if (lp >= 40)  return "Reef Fish swimming · " + (nxt - lp) + " Pearls to Jellyfish";
                            if (lp >= 10)  return "Coral Sprouts thriving · " + (nxt - lp) + " Pearls to Reef Fish";
                            return "Calm Shallows · " + Math.max(0, 10 - lp) + " Pearls to Coral Sprouts";
                        }
                        color: Tok.ink2; font.pixelSize: Tok.tLabel; font.family: Tok.mono
                    }
                }
            }

            // Streak, Shields, Turn-Aways & Focus pods
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 46; radius: Tok.rRow; color: Tok.wellFill
                    RowLayout {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                        Text { text: "Clean streak"; color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.sans; Layout.fillWidth: true }
                        Text {
                            text: stPage.guardStatus ? ((stPage.guardStatus.streak_days || 0) + "d (best " + (stPage.guardStatus.best_streak || 0) + "d)") : "0d"
                            color: Tok.ink; font.pixelSize: Tok.tData; font.weight: 700; font.family: Tok.mono
                        }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 46; radius: Tok.rRow; color: Tok.wellFill
                    RowLayout {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                        Text { text: "Shields · Skips · Focus"; color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.sans; Layout.fillWidth: true; elide: Text.ElideRight }
                        Text {
                            text: stPage.guardStatus
                                  ? ((stPage.guardStatus.streak_shields || 0) + " · " + (stPage.guardStatus.turn_aways_today || 0) + " · " + (stPage.guardStatus.focus_mins_today || 0) + "m")
                                  : "0 · 0 · 0m"
                            color: Tok.accent; font.pixelSize: Tok.tData; font.weight: 700; font.family: Tok.mono
                        }
                    }
                }
            }

            // Time Reclaimed & 7-Day Tide Sparkline
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: tideCol.implicitHeight + 20
                radius: Tok.rRow
                color: Tok.wellFill
                ColumnLayout {
                    id: tideCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "Time Reclaimed (7d)"
                            color: Tok.ink; font.pixelSize: Tok.tData; font.weight: 600; font.family: Tok.sans
                            Layout.fillWidth: true
                        }
                        Text {
                            text: {
                                var secs = stPage.guardStatus ? (stPage.guardStatus.week_reclaimed_secs || 0) : 0;
                                var h = Math.floor(secs / 3600), m = Math.floor((secs % 3600) / 60);
                                return h > 0 ? (h + "h " + m + "m") : (m + "m");
                            }
                            color: Tok.ok; font.pixelSize: Tok.tData; font.weight: 700; font.family: Tok.mono
                        }
                    }
                    Text {
                        Layout.fillWidth: true; elide: Text.ElideRight
                        text: stPage.guardStatus && stPage.guardStatus.reclaimed_equiv ? stPage.guardStatus.reclaimed_equiv : "Protecting your calm focus this week"
                        color: Tok.ink2; font.pixelSize: Tok.tLabel; font.family: Tok.sans
                    }

                    // 7-day bar chart
                    RowLayout {
                        Layout.fillWidth: true; spacing: 6; Layout.preferredHeight: 42
                        Repeater {
                            model: {
                                var arr = [];
                                var hist = (stPage.guardRewards && stPage.guardRewards.daily_history) ? stPage.guardRewards.daily_history : [];
                                var start = Math.max(0, hist.length - 6);
                                for (var i = start; i < hist.length; i++) {
                                    arr.push({
                                        day: (hist[i].day || "").slice(5),
                                        used: Math.floor((hist[i].used_secs || 0) / 60),
                                        lim: Math.max(1, Math.floor((hist[i].limit_secs || 7200) / 60)),
                                        wknd: !!hist[i].is_weekend
                                    });
                                }
                                if (stPage.guardStatus) {
                                    arr.push({
                                        day: "Today",
                                        used: Math.floor((stPage.guardStatus.total_used_secs || 0) / 60),
                                        lim: Math.max(1, Math.floor((stPage.guardStatus.daily_limit_secs || 7200) / 60)),
                                        wknd: !!stPage.guardStatus.weekend_free_active
                                    });
                                }
                                return arr;
                            }
                            delegate: ColumnLayout {
                                required property var modelData
                                Layout.fillWidth: true; spacing: 2
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 4; color: Tok.track
                                    Rectangle {
                                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                        radius: 4
                                        height: Math.max(3, Math.round(parent.height * Math.min(1.0, modelData.used / modelData.lim)))
                                        color: modelData.wknd ? Tok.accent : (modelData.used * 2 <= modelData.lim ? Tok.ok : (modelData.used < modelData.lim ? Tok.accent : Tok.warn))
                                    }
                                }
                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: modelData.day
                                    color: Tok.ink3; font.pixelSize: 9; font.family: Tok.mono
                                }
                            }
                        }
                    }
                }
            }

            // Coastal Milestone Badges Shelf (6 badges, 2 columns)
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 8
                rowSpacing: 6
                Repeater {
                    model: [
                        { id: "first_turn_away",     title: "First Turn-Away",  bonus: "+5" },
                        { id: "night_owl_tamed",     title: "Night Owl Tamed",  bonus: "+15" },
                        { id: "weekend_zen",         title: "Weekend Zen",      bonus: "+15" },
                        { id: "seven_day_tide",      title: "7-Day Tide",       bonus: "+25" },
                        { id: "ten_hours_reclaimed", title: "10h Reclaimed",    bonus: "+30" },
                        { id: "deep_focus",          title: "Deep Focus",       bonus: "+20" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool unlocked: !!(stPage.guardRewards && stPage.guardRewards.badges && stPage.guardRewards.badges.indexOf(modelData.id) >= 0)
                        Layout.fillWidth: true; implicitHeight: 34; radius: Tok.rRow
                        color: unlocked ? Tok.okWash : Tok.wellFill
                        RowLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            spacing: 6
                            Rectangle { width: 6; height: 6; radius: 3; color: unlocked ? Tok.ok : Tok.ink3 }
                            Text {
                                text: modelData.title
                                color: unlocked ? Tok.ok : Tok.ink2
                                font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.sans
                                Layout.fillWidth: true; elide: Text.ElideRight
                            }
                            Text {
                                text: unlocked ? "✓" : modelData.bonus
                                color: unlocked ? Tok.ok : Tok.ink3
                                font.pixelSize: Tok.tLabel; font.weight: 700; font.family: Tok.mono
                            }
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Tok.hairline }

            // Pinned Real-Life Treat Jar Progress
            Rectangle {
                visible: !!(stPage.guardStatus && stPage.guardStatus.pinned_title && stPage.guardStatus.pinned_cost > 0)
                Layout.fillWidth: true
                implicitHeight: pinCol.implicitHeight + 18
                radius: Tok.rRow
                color: Tok.wellFill
                ColumnLayout {
                    id: pinCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 9 }
                    spacing: 6
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: stPage.guardStatus ? ("Pinned Treat: " + stPage.guardStatus.pinned_title) : ""
                            color: Tok.ink; font.pixelSize: Tok.tData; font.weight: 600; font.family: Tok.sans
                            Layout.fillWidth: true; elide: Text.ElideRight
                        }
                        Text {
                            text: stPage.guardStatus ? ((stPage.guardStatus.pearls || 0) + " / " + stPage.guardStatus.pinned_cost + " Pearls") : ""
                            color: (stPage.guardStatus && (stPage.guardStatus.pearls || 0) >= stPage.guardStatus.pinned_cost) ? Tok.ok : Tok.accent
                            font.pixelSize: Tok.tLabel; font.weight: 700; font.family: Tok.mono
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true; height: 6; radius: 3; color: Tok.track
                        Rectangle {
                            height: parent.height; radius: 3
                            width: {
                                if (!stPage.guardStatus || !stPage.guardStatus.pinned_cost) return 0;
                                return Math.round(parent.width * Math.min(1.0, (stPage.guardStatus.pearls || 0) / stPage.guardStatus.pinned_cost));
                            }
                            color: (stPage.guardStatus && (stPage.guardStatus.pearls || 0) >= stPage.guardStatus.pinned_cost) ? Tok.ok : Tok.accent
                        }
                    }
                }
            }

            Text {
                text: "Spend earned Pearls or pin your next real-life treat (+2 per skipped scroll, +5 per 25m Focus, +15 Golden Tide)"
                color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.sans; wrapMode: Text.WordWrap; Layout.fillWidth: true
            }

            // Redeemable Reward Catalog (with Pin + Redeem buttons)
            ColumnLayout {
                Layout.fillWidth: true; spacing: 6
                visible: stPage.guardRewards && stPage.guardRewards.catalog
                Repeater {
                    model: (stPage.guardRewards && stPage.guardRewards.catalog) ? stPage.guardRewards.catalog : []
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool canAfford: stPage.guardStatus && (stPage.guardStatus.pearls || 0) >= modelData.cost_pearls
                        readonly property bool isPinned: stPage.guardRewards && stPage.guardRewards.pinned_reward_id === modelData.id
                        Layout.fillWidth: true; implicitHeight: 40; radius: Tok.rRow; color: Tok.wellFill
                        RowLayout {
                            anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
                            spacing: 6
                            Text {
                                text: modelData.title
                                color: Tok.ink; font.pixelSize: Tok.tData; font.family: Tok.sans
                                Layout.fillWidth: true; elide: Text.ElideRight
                            }
                            Rectangle {
                                radius: Tok.rSmall
                                color: isPinned ? Tok.pillBg : Tok.track
                                implicitHeight: 24; implicitWidth: pinBtnLbl.implicitWidth + 12
                                Text {
                                    id: pinBtnLbl; anchors.centerIn: parent
                                    text: isPinned ? "Pinned" : "Pin"
                                    color: isPinned ? Tok.accent : Tok.ink3
                                    font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.sans
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: stPage.guardRun(["pin-reward", modelData.id])
                                }
                            }
                            Rectangle {
                                radius: Tok.rSmall
                                color: canAfford ? Tok.accent : Tok.track
                                implicitHeight: 26; implicitWidth: redLbl.implicitWidth + 16
                                Text {
                                    id: redLbl; anchors.centerIn: parent
                                    text: modelData.cost_pearls + " Pearls"
                                    color: canAfford ? Tok.accentInk : Tok.ink3
                                    font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.mono
                                }
                                MouseArea {
                                    anchors.fill: parent; enabled: canAfford; cursorShape: Qt.PointingHandCursor
                                    onClicked: stPage.guardRun(["redeem", modelData.id])
                                }
                            }
                        }
                    }
                }
            }

            // Inline "+ Add Custom Treat" row
            RowLayout {
                Layout.fillWidth: true; spacing: 6
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 34; radius: Tok.rRow; color: Tok.wellFill
                    TextInput {
                        id: customTreatTitle
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        verticalAlignment: TextInput.AlignVCenter
                        color: Tok.ink; font.pixelSize: Tok.tData; font.family: Tok.sans
                        clip: true
                        Text {
                            anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                            visible: customTreatTitle.text.length === 0
                            text: "Add a custom treat (e.g. Matcha latte)…"
                            color: Tok.ink3; font.pixelSize: Tok.tLabel; font.family: Tok.sans
                            elide: Text.ElideRight
                        }
                    }
                }
                Rectangle {
                    implicitWidth: 66; implicitHeight: 34; radius: Tok.rRow; color: Tok.wellFill
                    TextInput {
                        id: customTreatCost
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        verticalAlignment: TextInput.AlignVCenter; horizontalAlignment: TextInput.AlignHCenter
                        text: "35"
                        color: Tok.ink; font.pixelSize: Tok.tData; font.family: Tok.mono
                        validator: IntValidator { bottom: 1; top: 9999 }
                    }
                }
                Rectangle {
                    radius: Tok.rRow; color: Tok.primaryContainer
                    implicitHeight: 34; implicitWidth: addTreatLbl.implicitWidth + 18
                    Text {
                        id: addTreatLbl; anchors.centerIn: parent
                        text: "+ Add"
                        color: Tok.containerInk; font.pixelSize: Tok.tLabel; font.weight: 600; font.family: Tok.sans
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            var t = customTreatTitle.text.trim();
                            var c = parseInt(customTreatCost.text, 10) || 35;
                            if (t.length > 0 && c > 0) {
                                stPage.guardRun(["add-reward", String(c), t]);
                                customTreatTitle.text = "";
                            }
                        }
                    }
                }
            }
        }
    }

    Section { title: "Today"; icon: "hourglass_top" }
    IndTable {
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14
        rowHeight: 30
        rows: root.usageLimitRows
        selectable: true
        selectedIndex: root.usageSel
        maxRows: 12
        emptyText: "Nothing recorded yet. The bar starts counting from its next restart."
        columns: [
            { label: "App",   key: "app",   flex: true },
            { label: "Today", key: "today", w: 84, num: true },
            { label: "Limit", key: "limit", w: 84, num: true },
            { label: "",      key: "state", w: 62, chip: true }
        ]
        onActivated: (i, row) => root.usageSel = i
    }
    Text {
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14
        wrapMode: Text.WordWrap
        text: "Time each app held focus, paused while the session is idle. Pick a row to set its daily limit."
        color: theme.faint; font.pixelSize: 11; font.family: Tok.sans
    }

    Section { title: "Daily limit"; icon: "timer"
        visible: root.usageSel >= 0 && root.usageSel < root.usageLimitRows.length }
    RowLayout {
        visible: root.usageSel >= 0 && root.usageSel < root.usageLimitRows.length
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; spacing: 8
        readonly property string app: (root.usageSel >= 0 && root.usageSel < root.usageLimitRows.length)
                                      ? root.usageLimitRows[root.usageSel].app : ""
        Text { text: parent.app; color: theme.text; font.pixelSize: 12; font.family: Tok.sans
            Layout.minimumWidth: 170; elide: Text.ElideRight }
        Repeater {
            model: [0, 30, 60, 120, 180, 240]
            delegate: Chip {
                required property var modelData
                label: modelData === 0 ? "Off" : (modelData + "m")
                on: (root.usageLimits[parent.parent.app] || 0) === modelData
                onPicked: root.ulimSet(parent.parent.app, modelData)
            }
        }
        Item { Layout.fillWidth: true }
    }
    Text {
        visible: root.usageSel >= 0
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14
        wrapMode: Text.WordWrap
        text: "You get one notification the first time an app passes its limit each day. It does not block anything."
        color: theme.faint; font.pixelSize: 11; font.family: Tok.sans
    }

    Section { title: "Daily summary"; icon: "summarize" }
    ToggleCard {
        icon: "notifications_active"; title: "Send a daily summary"
        desc: "One notification with your total and top three apps"
        on: root.usageSummary
        onToggled: { root.usageSummary = !root.usageSummary; root.ulimSave() }
    }
    RowLayout {
        visible: root.usageSummary
        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; spacing: 8
        Text { text: "at"; color: theme.sub; font.pixelSize: 11; font.family: Tok.sans; Layout.minimumWidth: 30 }
        Repeater {
            model: ["17:00","19:00","21:00","23:00"]
            delegate: Chip {
                required property var modelData
                label: modelData; on: root.usageSummaryTime === modelData
                onPicked: { root.usageSummaryTime = modelData; root.ulimSave() }
            }
        }
        Item { Layout.fillWidth: true }
    }
}
