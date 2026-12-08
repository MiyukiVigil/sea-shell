// sea-shell — Bar Shelf & Overflow Popover (Tok v2 Material You × sea-shell).
// Holds secondary widgets placed on the Shelf plus any bar widgets that dynamically
// overflowed on narrow screens — so nothing ever crowds the bar or disappears silently.
import QtQuick
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower

Column {
    id: bs
    property var shellRoot: null
    property var barWin: null
    property var itemIds: []        // union of shelf widgets + dynamically overflowed widgets
    property int overflowCount: 0
    spacing: 10

    function openDrop(key) {
        if (!shellRoot) return;
        shellRoot.openBar = barWin || shellRoot.openBar;
        // Drill-in from the shelf: child drops show ← and return here via goBackPop().
        shellRoot.popBack = "shelf";
        shellRoot.openPop = key;
    }

    function metaFor(wid) {
        var r = shellRoot;
        if (!r) return null;
        if (wid === "wgWeather") {
            return {
                i: r.wxIcon(r.wxCond), l: "Weather",
                sub: r.wxCond || "Current conditions",
                val: r.wxTemp || "", tone: "accent",
                act: function() { bs.openDrop("wx"); }
            };
        }
        if (wid === "wgUpdates") {
            return {
                i: r.updTotal > 0 ? "system_update_alt" : "task_alt", l: "Updates",
                sub: r.updChecking ? "Checking…" : (r.updTotal > 0 ? (r.updRepo + " repo · " + r.updAur + " AUR") : "Up to date"),
                val: r.updTotal > 0 ? String(r.updTotal) : "OK",
                tone: r.updTotal > 0 ? "warn" : "ok",
                act: function() { bs.openDrop("upd"); }
            };
        }
        if (wid === "wgAi") {
            return {
                i: "auto_awesome", l: r.aiShown ? (r.aiShown.name || "AI usage") : "AI usage",
                sub: "Plan allowance remaining",
                val: r.aiBarValue || "",
                tone: r.aiHot >= 95 ? "crit" : (r.aiHot >= 80 ? "warn" : "accent"),
                act: function() { bs.openDrop("ai"); }
            };
        }
        if (wid === "wgGithub") {
            return {
                i: r.githubPillIcon || "commit", l: "GitHub",
                sub: (r.github && r.github.ok) ? ("@" + r.github.login + " · " + r.github.streak + "d streak") : "Not connected",
                val: r.githubBarValue || "",
                tone: (r.github && r.github.today > 0) ? "ok" : "neutral",
                act: function() { bs.openDrop("gh"); }
            };
        }
        if (wid === "wgTotem") {
            return {
                i: "passkey", l: "Totem 2FA",
                sub: r.totemNotice || "Authenticator codes",
                val: r.totemCode || "",
                tone: (r.totemStatus && r.totemStatus.paired) ? "ok" : "neutral",
                act: function() { bs.openDrop("totem"); }
            };
        }
        if (wid === "wgClipboard") {
            return {
                i: "content_paste", l: "Clipboard",
                sub: "Search clipboard history",
                val: "", tone: "neutral",
                act: function() { r.openPop = ""; r.openClipboardLauncher(); }
            };
        }
        if (wid === "wgCaffeine") {
            return {
                i: "coffee", l: "Caffeine",
                sub: r.idleOn ? "Idle sleep enabled" : "Keeping screen awake",
                val: r.idleOn ? "OFF" : "ON",
                cur: !r.idleOn,
                tone: r.idleOn ? "neutral" : "warn",
                act: function() { r.toggleIdle(); }
            };
        }
        if (wid === "wgNight") {
            return {
                i: "nightlight", l: "Night Light",
                sub: r.nightActive ? ("Warm tint · " + r.cfgNightTemp + "K") : "Off",
                val: r.nightActive ? "ON" : "OFF",
                cur: r.nightActive,
                tone: r.nightActive ? "warn" : "neutral",
                act: function() { r.ccToggle("night"); }
            };
        }
        if (wid === "wgNet") {
            return {
                i: "swap_vert", l: "Network Speed",
                sub: "Live down / up throughput",
                val: r.netFmt(r.netRx) + " / " + r.netFmt(r.netTx),
                tone: "neutral",
                act: function() { r.openPop = ""; r.openSettings(2); }
            };
        }
        if (wid === "wgSystem") {
            return {
                i: "monitoring", l: "System Monitor",
                sub: "CPU · RAM" + (r.hasGpu ? " · GPU" : ""),
                val: r.sysPillText || (Math.round(r.cpuUsage) + "%"),
                tone: r.cpuUsage >= 90 ? "crit" : (r.cpuUsage >= 70 ? "warn" : "accent"),
                act: function() { bs.openDrop("sys"); }
            };
        }
        if (wid === "wgSeaGuard") {
            var sg = r.seaGuardStatus;
            return {
                i: (sg && sg.locked) ? "lock" : "shield", l: "Sea Guard",
                sub: !sg ? "Screen-time guard"
                    : (sg.weekend_free_active ? "Weekend Free"
                    : (sg.peek_active ? "Info Peek active"
                    : (sg.locked ? "Locked for today" : "Daily allowance"))),
                val: !sg ? ""
                    : (sg.weekend_free_active ? "Free"
                    : (sg.peek_active ? "Peek"
                    : (sg.locked ? "Locked" : (Math.floor(sg.remaining_secs / 60) + "m")))),
                tone: !sg ? "neutral" : (sg.locked ? "crit" : (sg.remaining_secs <= 900 ? "warn" : "ok")),
                act: function() { bs.openDrop("seaguard"); }
            };
        }
        if (wid === "wgKdeconnect") {
            return {
                i: r.phoneLinkIcon || "phonelink_off", l: "Phone Link",
                sub: r.phoneLinkActive
                    ? (r.phoneLinkName + (r.linkActive && !r.phoneActive && r.linkDev && r.linkDev.network
                        ? (" · " + r.linkDev.network) : ""))
                    : (r.phoneLinkSub || "Offline"),
                val: r.phoneLinkBattery >= 0 ? (r.phoneLinkBattery + "%") : "",
                tone: r.phoneLinkActive ? "ok" : "neutral",
                act: function() { bs.openDrop("kde"); }
            };
        }
        if (wid === "wgGamepad") {
            return {
                i: "sports_esports", l: "Controllers",
                sub: r.controllers.length + " connected",
                val: r.primaryPadBat ? (r.primaryPadBat.pct + "%") : "",
                tone: "accent",
                act: function() { bs.openDrop("pad"); }
            };
        }
        if (wid === "wgNotif") {
            return {
                i: r.silenced ? "notifications_off" : "notifications", l: "Notifications",
                sub: r.silenced ? "Do Not Disturb active" : (r.notes.length > 0 ? (r.notes.length + " unread") : "All caught up"),
                val: r.notes.length > 0 ? String(r.notes.length) : "",
                tone: r.silenced ? "warn" : (r.notes.length > 0 ? "accent" : "neutral"),
                act: function() { bs.openDrop("notif"); }
            };
        }
        if (wid === "wgStatus" || wid === "wgQuick") {
            return {
                i: "tune", l: "Control Center",
                sub: "Quick toggles, Wi-Fi, Bluetooth & volume",
                val: "", tone: "accent",
                act: function() { bs.openDrop("cc"); }
            };
        }
        if (wid === "wgWifi") {
            return {
                i: r.wifiIcon, l: "Wi-Fi",
                sub: r.wifiSsid || "Not connected",
                val: "", tone: r.wifiConnected ? "ok" : "neutral",
                act: function() { bs.openDrop("wifi"); }
            };
        }
        if (wid === "wgBluetooth") {
            return {
                i: "bluetooth", l: "Bluetooth",
                sub: r.btActive ? r.btName(r.btActive) : ((r.btAdapter && r.btAdapter.enabled) ? "On" : "Off"),
                val: "", tone: r.btActive ? "accent" : "neutral",
                act: function() { bs.openDrop("bt"); }
            };
        }
        if (wid === "wgVolume") {
            var au = Pipewire.defaultAudioSink ? Pipewire.defaultAudioSink.audio : null;
            return {
                i: (!au || au.muted) ? "volume_off" : "volume_up", l: "Sound",
                sub: "Volume & per-app mixer",
                val: au ? (au.muted ? "Muted" : Math.round(au.volume * 100) + "%") : "—",
                tone: (au && au.muted) ? "warn" : "neutral",
                act: function() { bs.openDrop("vol"); }
            };
        }
        if (wid === "wgMic") {
            return {
                i: r.micMuted ? "mic_off" : "mic", l: "Microphone",
                sub: r.micMuted ? "Muted — click to unmute" : "Live input",
                val: r.micMuted ? "MUTED" : Math.round(r.micVol * 100) + "%",
                cur: !r.micMuted,
                tone: r.micMuted ? "crit" : "ok",
                act: function() { r.micToggle(); }
            };
        }
        if (wid === "wgBattery") {
            var dev = UPower.displayDevice;
            var pct = dev ? Math.round(dev.percentage * 100) : 0;
            return {
                i: !UPower.onBattery ? "battery_charging_full" : "battery_5_bar", l: "Battery",
                sub: !UPower.onBattery ? "Charging" : "On battery",
                val: pct + "%",
                tone: !UPower.onBattery ? "ok" : (pct <= 20 ? "crit" : "neutral"),
                act: function() { bs.openDrop("bat"); }
            };
        }
        if (wid === "wgClock") {
            return {
                i: "calendar_today", l: "Calendar & Timer",
                sub: "Upcoming events & Pomodoro",
                val: "", tone: "accent",
                act: function() { bs.openDrop("cal"); }
            };
        }
        if (wid === "wgPower") {
            return {
                i: "power_settings_new", l: "Power",
                sub: "Lock, suspend, restart or shut down",
                val: "", tone: "crit",
                act: function() { bs.openDrop("pwr"); }
            };
        }
        // Never silently drop a shelved id — show a generic row so the list can't collapse empty.
        return {
            i: "widgets", l: String(wid || "Widget"),
            sub: "Open from Bar Settings",
            val: "", tone: "neutral",
            act: function() { if (shellRoot) { shellRoot.openPop = ""; shellRoot.openSettings(12); } }
        };
    }

    DropHeader {
        icon: "shelf_position"
        title: "Bar Shelf"
        status: bs.overflowCount > 0
            ? (bs.overflowCount + " overflowed · " + bs.itemIds.length + " total")
            : (bs.itemIds.length + (bs.itemIds.length === 1 ? " tool tucked away" : " tools tucked away"))
        tone: bs.overflowCount > 0 ? "warn" : "accent"
        value: bs.itemIds.length > 0 ? String(bs.itemIds.length) : ""
        actionIcon: "tune"
        onAction: if (shellRoot) { shellRoot.openPop = ""; shellRoot.openSettings(12); }
    }

    Rectangle {
        visible: bs.itemIds.length > 0
        width: parent.width
        // Prefer content height; keep a sane minimum so an empty binding never draws a 12px stub.
        // Cap high enough for a full Compact shelf (~8×48 rows) so the last tool isn't clipped.
        height: Math.max(56, Math.min(520, shelfListCol.implicitHeight + 14))
        radius: Tok.rPod
        color: Tok.wellFill
        clip: true

        GlideHighlight { id: shelfGlide; fill: Tok.podFill; rad: Tok.rRow }

        Flickable {
            id: shelfFlick
            anchors { fill: parent; leftMargin: 6; rightMargin: 6; topMargin: 6; bottomMargin: 8 }
            contentWidth: width
            contentHeight: shelfListCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            interactive: contentHeight > height + 1

            Column {
                id: shelfListCol
                width: shelfFlick.width
                spacing: 2
                Repeater {
                    // JS arrays from QML bindings must use `var` — `string` required props
                    // fail to instantiate delegates, leaving an empty well under a live count.
                    model: bs.itemIds
                    delegate: DropRow {
                        required property var modelData
                        readonly property var info: bs.metaFor(String(modelData))
                        width: shelfListCol.width
                        glide: shelfGlide
                        icon: info.i
                        label: info.l
                        sub: info.sub
                        value: info.val
                        current: !!info.cur
                        tone: info.tone
                        onClicked: if (info.act) info.act()
                    }
                }
            }
        }
    }

    Rectangle {
        visible: bs.itemIds.length === 0
        width: parent.width; height: 54; radius: Tok.rPod; color: Tok.wellFill
        Text {
            anchors.centerIn: parent
            text: "Move secondary bar widgets here from Bar Settings"
            color: Tok.ink3; font.family: Tok.sans; font.pixelSize: 11
        }
    }
}
