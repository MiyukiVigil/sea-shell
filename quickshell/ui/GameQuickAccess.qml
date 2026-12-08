// sea-shell — Console Quick Access Side Panel (matches Big Picture Mode design 1:1).
// Full-height right-edge drawer summoned by holding Home (>= 450ms), pressing C on Switch 2 Pro,
// clicking Quick Access in BPM/GameModeDrop, or IPC (`qs -c sea-shell ipc call qam toggle`).
// 100% controller-, keyboard-, and mouse-navigable with BPM's white pill focus bar.
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import QtQuick

Scope {
    id: qam
    property var shellRoot: null
    property bool shown: false

    function open()   { qam.sel = 0; qam.shown = true; qam.refresh() }
    function close()  { qam.shown = false }
    function toggle() { if (qam.shown) qam.close(); else qam.open() }

    readonly property string gamingScript: Qt.resolvedUrl("sea-gaming.py").toString().replace("file://", "")
    property string fanMode: "auto"
    property string mhLook: "off"
    property string mhFps: "0"
    property string scxSched: "lavd"
    property int briPct: -1
    property var audioSinks: []
    property var appStreams: []
    property int sel: 0
    readonly property var btPaired: {
        var out = [];
        try {
            var devs = Bluetooth.devices ? Bluetooth.devices.values : [];
            for (var i = 0; i < devs.length; i++) {
                if (devs[i] && devs[i].paired) out.push(devs[i]);
            }
        } catch (e) {}
        return out.slice(0, 4);
    }

    // Live RTX telemetry + sparkline history (polled ONLY while Quick Access is open)
    property real gpuWatts: -1
    property int gpuClock: -1
    property bool gpuThrottling: false
    property var gpuHist: []
    property var tempHist: []

    function refresh() {
        fanReadProc.running = true;
        briReadProc.running = true;
        mhReadProc.running = true;
        sinkReadProc.running = true;
        streamReadProc.running = true;
        scxReadProc.running = true;
        nvPollProc.running = true;
    }

    function setFan(mode) {
        qam.fanMode = mode;
        Quickshell.execDetached(["sh", "-c",
            "mkdir -p \"$HOME/.config/sea-shell\" && printf '%s\\n' '" + mode + "' > \"$HOME/.config/sea-shell/gaming-fans\" && sh \"$HOME/.config/quickshell/sea-shell/sea-perf.sh\" " + mode]);
    }

    function setMangoHud(look) {
        qam.mhLook = look;
        var patch = look === "off"
            ? { mangohud: false, mh_silent: false }
            : look === "silent"
            ? { mangohud: false, mh_silent: true }
            : { mangohud: true, mh_silent: false, mh_look: look };
        Quickshell.execDetached(["python3", qam.gamingScript, "defaults-patch", JSON.stringify(patch)]);
    }

    function setFpsCap(cap) {
        qam.mhFps = cap;
        Quickshell.execDetached(["python3", qam.gamingScript, "defaults-patch", JSON.stringify({ mh_fps: cap })]);
    }

    function setScx(sched) {
        qam.scxSched = sched;
        if (qam.shellRoot) qam.shellRoot.patchGmCfg({ scx_sched: sched });
        if (sched !== "keep") {
            Quickshell.execDetached(["sh", "-c",
                "pkcheck --action-id org.scx.loader.manage-schedulers --process $$ >/dev/null 2>&1 && (scxctl switch --sched '" + sched + "' --mode gaming >/dev/null 2>&1 || scxctl start --sched '" + sched + "' --mode gaming >/dev/null 2>&1) || true"]);
        }
    }

    function setBrightness(pct) {
        var clamped = Math.max(5, Math.min(100, Math.round(pct)));
        qam.briPct = clamped;
        Quickshell.execDetached(["brightnessctl", "-q", "set", clamped + "%"]);
    }

    function selectSink(name) {
        Quickshell.execDetached(["pactl", "set-default-sink", name]);
        sinkRefreshTimer.restart();
    }

    readonly property bool gmOn: !!(qam.shellRoot && qam.shellRoot.gameOn)
    readonly property string gmTier: qam.gmOn ? ((qam.shellRoot && qam.shellRoot.gameTier) || "standard") : "off"
    readonly property var gmCfg: (qam.shellRoot && qam.shellRoot.gmCfg) ? qam.shellRoot.gmCfg : ({})
    readonly property var pads: (qam.shellRoot && qam.shellRoot.controllers) ? qam.shellRoot.controllers : []
    readonly property var au: Pipewire.defaultAudioSink ? Pipewire.defaultAudioSink.audio : null
    readonly property int volPct: au ? Math.round(au.volume * 100) : 0
    readonly property var batDev: UPower.displayDevice
    readonly property bool recOn: !!(qam.shellRoot && qam.shellRoot.recordingActive)

    readonly property int activeSinkIdx: {
        for (var i = 0; i < qam.audioSinks.length; i++)
            if (qam.audioSinks[i].active) return i;
        return 0;
    }

    readonly property var rows: {
        var list = [];
        var tierOpts = ["Off", "Standard", "Ultra"];
        var tierKeys = ["off", "standard", "ultra"];
        list.push({ id: "gm", k: "choice", i: "sports_esports", l: "Game Mode",
                    val: tierOpts[Math.max(0, tierKeys.indexOf(qam.gmTier))],
                    opts: tierKeys, at: Math.max(0, tierKeys.indexOf(qam.gmTier)) });

        var fanOpts = ["Auto", "Quiet", "Max"];
        var fanKeys = ["auto", "quiet", "max"];
        list.push({ id: "fan", k: "choice", i: "mode_fan", l: "Fans",
                    val: fanOpts[Math.max(0, fanKeys.indexOf(qam.fanMode))],
                    opts: fanKeys, at: Math.max(0, fanKeys.indexOf(qam.fanMode)) });

        var powOpts = ["Saver", "Balanced", "Performance"];
        var powKeys = ["power-saver", "balanced", "performance"];
        var curPow = (qam.shellRoot && qam.shellRoot.powerProfile) ? qam.shellRoot.powerProfile : "balanced";
        var powAt = Math.max(0, powKeys.indexOf(curPow));
        list.push({ id: "power", k: "choice", i: "bolt", l: "Power", val: powOpts[powAt], opts: powKeys, at: powAt });

        var hudOpts = ["Off", "Silent", "FPS", "Bar", "Full"];
        var hudKeys = ["off", "silent", "fps", "compact", "full"];
        var hudAt = Math.max(0, hudKeys.indexOf(qam.mhLook));
        list.push({ id: "hud", k: "choice", i: "monitoring", l: "MangoHud", val: hudOpts[hudAt], opts: hudKeys, at: hudAt });

        var capOpts = ["Uncapped", "40", "60", "90", "120", "144"];
        var capKeys = ["0", "40", "60", "90", "120", "144"];
        var capAt = Math.max(0, capKeys.indexOf(qam.mhFps));
        list.push({ id: "fpscap", k: "choice", i: "speed", l: "FPS Cap", val: capOpts[capAt], opts: capKeys, at: capAt });

        var scxOpts = ["Keep", "lavd", "bpfland", "flash", "rusty"];
        var scxKeys = ["keep", "lavd", "bpfland", "flash", "rusty"];
        var scxAt = Math.max(0, scxKeys.indexOf(qam.scxSched));
        list.push({ id: "scx", k: "choice", i: "memory", l: "sched-ext CPU", val: scxOpts[scxAt], opts: scxKeys, at: scxAt });

        var repOn = !!(qam.shellRoot && qam.shellRoot.replayActive);
        var repS = (qam.shellRoot && qam.shellRoot.replaySecs) ? qam.shellRoot.replaySecs : 30;
        var repOpts = ["Off", "30s", "60s"];
        var repVals = [0, 30, 60];
        var repAt = !repOn ? 0 : (repS >= 60 ? 2 : 1);
        list.push({ id: "replay", k: "choice", i: "replay", l: "Instant Replay", val: repOpts[repAt], opts: repVals, at: repAt });
        if (repOn) {
            list.push({ id: "save_replay", k: "action", i: "movie", l: "Save last " + repS + "s clip", val: "Save" });
        }

        list.push({ id: "vol", k: "slider", i: (!qam.au || qam.au.muted) ? "volume_off" : "volume_up",
                    l: "Volume", pct: (qam.au && qam.au.muted) ? 0 : qam.volPct,
                    val: (qam.au && qam.au.muted) ? "Muted" : (qam.volPct + "%") });

        if (qam.briPct >= 0) {
            list.push({ id: "bri", k: "slider", i: "brightness_medium",
                        l: "Brightness", pct: qam.briPct, val: qam.briPct + "%" });
        }

        var micM = !!(qam.shellRoot && qam.shellRoot.micMuted);
        list.push({ id: "mic", k: "toggle", i: micM ? "mic_off" : "mic", l: "Microphone", on: !micM, val: micM ? "Muted" : "Live" });

        var nightOn = !!(qam.shellRoot && qam.shellRoot.nightActive);
        list.push({ id: "night", k: "toggle", i: "nightlight", l: "Night Light", on: nightOn, val: nightOn ? "On" : "Off" });

        var vrrOn = qam.gmCfg.vrr !== false;
        list.push({ id: "vrr", k: "toggle", i: "sync", l: "Fullscreen VRR", on: vrrOn, val: vrrOn ? "On" : "Off" });

        if (qam.audioSinks.length > 0) {
            var curS = qam.audioSinks[Math.min(qam.activeSinkIdx, qam.audioSinks.length - 1)];
            var sName = curS ? curS.desc : "Default";
            if (sName.length > 18) sName = sName.slice(0, 17) + "…";
            list.push({ id: "sink", k: "choice", i: "headphones", l: "Audio output", val: sName,
                        opts: qam.audioSinks, at: qam.activeSinkIdx });
        }

        // Per-app live audio mixer (Discord / Spotify / Game)
        for (var ai = 0; ai < qam.appStreams.length; ai++) {
            var st = qam.appStreams[ai];
            list.push({ id: "app_vol", k: "slider", i: st.muted ? "volume_off" : "tune",
                        l: st.name, pct: st.muted ? 0 : st.pct,
                        val: st.muted ? "Muted" : (st.pct + "%"),
                        streamId: st.id, streamIdx: ai, muted: st.muted });
        }

        // Quick Bluetooth connect/disconnect for paired headphones & controllers
        for (var bi = 0; bi < qam.btPaired.length; bi++) {
            var dev = qam.btPaired[bi];
            var dname = dev.name || dev.deviceName || dev.address;
            if (dname.length > 20) dname = dname.slice(0, 19) + "…";
            var bval = dev.connected ? (dev.batteryAvailable ? (Math.round(dev.battery * 100) + "% · On") : "Connected") : "Connect";
            list.push({ id: "bt_dev", k: "toggle", i: dev.connected ? "bluetooth_connected" : "bluetooth",
                        l: dname, on: !!dev.connected, val: bval, btDev: dev });
        }

        if (qam.pads.length > 0) {
            var p0 = qam.pads[0];
            var pb = p0.battery ? (p0.battery.pct + "%") : (p0.rumble ? "Ping" : "Ready");
            list.push({ id: "ping", k: "action", i: "vibration", l: p0.name || "Controller", val: pb, padId: p0.id });
        }

        list.push({ id: "shot", k: "action", i: "photo_camera", l: "Screenshot", val: "Instant" });
        list.push({ id: "rec", k: "action", i: "fiber_manual_record",
                    l: qam.recOn ? "Stop recording" : "Record video",
                    val: qam.recOn ? (qam.shellRoot.recordingTime || "REC") : "Start", danger: qam.recOn });
        list.push({ id: "bpm", k: "action", i: "tv", l: "Big Picture", val: "Open" });
        return list;
    }

    function adjustRow(row, dir) {
        if (!row) return;
        if (row.k === "slider") {
            if (row.id === "vol" && qam.au) {
                qam.au.muted = false;
                qam.au.volume = Math.max(0, Math.min(1, qam.au.volume + dir * 0.05));
            } else if (row.id === "bri") {
                qam.setBrightness(qam.briPct + dir * 5);
            } else if (row.id === "app_vol") {
                var np = Math.max(0, Math.min(100, (row.pct || 0) + dir * 5));
                Quickshell.execDetached(["pactl", "set-sink-input-mute", "" + row.streamId, "0"]);
                Quickshell.execDetached(["pactl", "set-sink-input-volume", "" + row.streamId, np + "%"]);
                var copy = qam.appStreams.slice();
                if (copy[row.streamIdx]) {
                    copy[row.streamIdx] = Object.assign({}, copy[row.streamIdx], { pct: np, muted: false });
                    qam.appStreams = copy;
                }
            }
            return;
        }
        if (row.k === "choice" && row.opts && row.opts.length > 0) {
            var next = (row.at + dir + row.opts.length) % row.opts.length;
            if (row.id === "gm" && qam.shellRoot) qam.shellRoot.setGameModeTier(row.opts[next]);
            else if (row.id === "fan") qam.setFan(row.opts[next]);
            else if (row.id === "power" && qam.shellRoot) qam.shellRoot.setProfile(row.opts[next]);
            else if (row.id === "hud") qam.setMangoHud(row.opts[next]);
            else if (row.id === "fpscap") qam.setFpsCap(row.opts[next]);
            else if (row.id === "scx") qam.setScx(row.opts[next]);
            else if (row.id === "replay" && qam.shellRoot) qam.shellRoot.setReplay(row.opts[next]);
            else if (row.id === "sink") qam.selectSink(row.opts[next].name);
            return;
        }
        if (row.k === "toggle") activateRow(row);
    }

    function activateRow(row) {
        if (!row) return;
        if (row.k === "choice") { adjustRow(row, 1); return; }
        if (row.id === "vol" && qam.au) { qam.au.muted = !qam.au.muted; return; }
        if (row.id === "app_vol") {
            var nm = !row.muted;
            Quickshell.execDetached(["pactl", "set-sink-input-mute", "" + row.streamId, nm ? "1" : "0"]);
            var sc = qam.appStreams.slice();
            if (sc[row.streamIdx]) { sc[row.streamIdx] = Object.assign({}, sc[row.streamIdx], { muted: nm }); qam.appStreams = sc; }
            return;
        }
        if (row.id === "bt_dev" && row.btDev) {
            if (row.btDev.connected) row.btDev.disconnect();
            else row.btDev.connect();
            return;
        }
        if (row.id === "mic" && qam.shellRoot) { qam.shellRoot.micToggle(); return; }
        if (row.id === "night" && qam.shellRoot) { qam.shellRoot.ccToggle("night"); return; }
        if (row.id === "vrr" && qam.shellRoot) { qam.shellRoot.patchGmCfg({ vrr: !(qam.gmCfg.vrr !== false) }); return; }
        if (row.id === "ping" && qam.shellRoot) { qam.shellRoot.rumbleController(row.padId || "*", 70, 70, 240); return; }
        if (row.id === "save_replay" && qam.shellRoot) { qam.close(); qam.shellRoot.saveReplay(); return; }
        if (row.id === "shot" && qam.shellRoot) { qam.close(); qam.shellRoot.takeInstantScreenshot(); return; }
        if (row.id === "rec" && qam.shellRoot) { qam.close(); qam.shellRoot.toggleGameRecord(); return; }
        if (row.id === "bpm" && qam.shellRoot) { qam.close(); qam.shellRoot.openBigPicture(); return; }
    }

    function press(btn) {
        var n = qam.rows.length;
        if (btn === "b" || btn === "home" || btn === "menu") { qam.close(); return; }
        if (btn === "up") { qam.sel = (qam.sel - 1 + n) % n; ensureVisible(); return; }
        if (btn === "down") { qam.sel = (qam.sel + 1) % n; ensureVisible(); return; }
        if (btn === "left") { adjustRow(qam.rows[qam.sel], -1); return; }
        if (btn === "right") { adjustRow(qam.rows[qam.sel], 1); return; }
        if (btn === "a") { activateRow(qam.rows[qam.sel]); return; }
    }

    function ensureVisible() {
        var rh = 72 * win.ui;
        var top = qam.sel * rh;
        var bot = top + rh;
        if (top < listFlick.contentY) listFlick.contentY = top;
        else if (bot > listFlick.contentY + listFlick.height) listFlick.contentY = Math.max(0, bot - listFlick.height);
    }

    Timer { id: sinkRefreshTimer; interval: 220; onTriggered: sinkReadProc.running = true }

    Process {
        id: fanReadProc
        command: ["sh", "-c", "sh \"$HOME/.config/quickshell/sea-shell/sea-perf.sh\" status 2>/dev/null || echo auto"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = text.trim();
                if (v === "auto" || v === "quiet" || v === "max") qam.fanMode = v;
            }
        }
    }
    Process {
        id: briReadProc
        command: ["sh", "-c", "brightnessctl -m 2>/dev/null | head -1 | cut -d, -f4 | tr -d '%'"]
        stdout: StdioCollector {
            onStreamFinished: {
                var n = parseInt(text.trim(), 10);
                qam.briPct = isNaN(n) ? -1 : n;
            }
        }
    }
    Process {
        id: mhReadProc
        command: ["python3", qam.gamingScript, "defaults"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    qam.mhLook = j.mangohud ? (j.mh_look || "compact") : (j.mh_silent ? "silent" : "off");
                    qam.mhFps = "" + (j.mh_fps || "0");
                } catch (e) {}
            }
        }
    }
    Process {
        id: scxReadProc
        command: ["sh", "-c", "scxctl get 2>/dev/null || true"]
        stdout: StdioCollector {
            onStreamFinished: {
                var t = text.trim().toLowerCase();
                var m = t.match(/running\s+(\S+)/);
                if (m && m[1]) qam.scxSched = m[1];
                else if (qam.gmCfg && qam.gmCfg.scx_sched) qam.scxSched = qam.gmCfg.scx_sched;
            }
        }
    }
    Timer {
        interval: 1000
        repeat: true
        running: qam.shown
        onTriggered: {
            var gu = qam.shellRoot ? Math.max(0, Math.min(100, qam.shellRoot.gpuUsage || 0)) : 0;
            var gt = qam.shellRoot ? Math.max(0, Math.min(100, qam.shellRoot.gpuTemp || qam.shellRoot.cpuTemp || 0)) : 0;
            var gh = qam.gpuHist.slice(-29); gh.push(gu); qam.gpuHist = gh;
            var th = qam.tempHist.slice(-29); th.push(gt); qam.tempHist = th;
            sparkCanvas.requestPaint();
            if (!nvPollProc.running) nvPollProc.running = true;
        }
    }
    Process {
        id: nvPollProc
        command: ["sh", "-c", "nvidia-smi --query-gpu=power.draw,clocks.gr,clocks_throttle_reasons.hw_thermal_slowdown --format=csv,noheader,nounits 2>/dev/null || true"]
        stdout: StdioCollector {
            onStreamFinished: {
                var p = text.trim().split(",");
                if (p.length >= 2) {
                    var w = parseFloat(p[0]);
                    var c = parseInt(p[1], 10);
                    qam.gpuWatts = isNaN(w) ? -1 : w;
                    qam.gpuClock = isNaN(c) ? -1 : c;
                    qam.gpuThrottling = p.length >= 3 && p[2].trim().toLowerCase() === "active";
                }
            }
        }
    }
    Process {
        id: sinkReadProc
        command: ["python3", "-c",
            "import json, subprocess\n"
            + "try:\n"
            + "  def_s = subprocess.check_output(['pactl','get-default-sink'], text=True).strip()\n"
            + "  sinks = json.loads(subprocess.check_output(['pactl','-f','json','list','sinks'], text=True))\n"
            + "  out = [{'name': s.get('name',''), 'desc': s.get('description') or s.get('name',''), 'active': s.get('name') == def_s} for s in sinks]\n"
            + "  print(json.dumps(out[:6]))\n"
            + "except Exception:\n"
            + "  print('[]')"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { qam.audioSinks = JSON.parse(text.trim() || "[]"); } catch (e) { qam.audioSinks = []; }
            }
        }
    }
    Process {
        id: streamReadProc
        command: ["python3", "-c",
            "import json, subprocess\n"
            + "try:\n"
            + "  ins = json.loads(subprocess.check_output(['pactl','-f','json','list','sink-inputs'], text=True))\n"
            + "  out = []\n"
            + "  for s in ins:\n"
            + "    pr = s.get('properties') or {}\n"
            + "    nm = pr.get('application.name') or pr.get('media.name') or 'App'\n"
            + "    vol = s.get('volume') or {}\n"
            + "    pcts = [int(str(v.get('value_percent','100%')).rstrip('%') or 100) for v in vol.values() if isinstance(v, dict)]\n"
            + "    pct = min(100, max(0, round(sum(pcts)/len(pcts)))) if pcts else 100\n"
            + "    out.append({'id': s.get('index', 0), 'name': nm[:20], 'pct': pct, 'muted': bool(s.get('mute'))})\n"
            + "  print(json.dumps(out[:4]))\n"
            + "except Exception:\n"
            + "  print('[]')"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { qam.appStreams = JSON.parse(text.trim() || "[]"); } catch (e) { qam.appStreams = []; }
            }
        }
    }

    SurfaceMotion {
        id: motion
        opened: qam.shown
        reduced: Tok.reducedMotion
        enterDuration: Tok.mBase
        exitDuration: Tok.mFast
    }

    PanelWindow {
        id: win
        visible: qam.shown || motion.presenting
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "sea-qam"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: qam.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        // Exact Big Picture Mode scale & palette
        readonly property real ui: Math.max(0.75, Math.min(width / 1920, height / 1080))
        readonly property real hue: Math.max(0, Tok.accent.hslHue)
        readonly property color pBg:    Qt.hsla(hue, 0.20, 0.070, 1)
        readonly property color pPanel: Qt.hsla(hue, 0.18, 0.115, 1)
        readonly property color pFoot:  Qt.hsla(hue, 0.20, 0.050, 1)
        readonly property color ink:    "#f3f5f9"
        readonly property color ink2:   "#b9bfca"
        readonly property color ink3:   "#808692"
        readonly property color accent: Qt.hsla(hue, 0.70, 0.74, 1)
        readonly property color crit:   "#ff7d76"

        Item {
            anchors.fill: parent
            focus: qam.shown
            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Escape || e.key === Qt.Key_Backspace) { qam.press("b"); e.accepted = true; }
                else if (e.key === Qt.Key_Up)    { qam.press("up"); e.accepted = true; }
                else if (e.key === Qt.Key_Down)  { qam.press("down"); e.accepted = true; }
                else if (e.key === Qt.Key_Left)  { qam.press("left"); e.accepted = true; }
                else if (e.key === Qt.Key_Right) { qam.press("right"); e.accepted = true; }
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { qam.press("a"); e.accepted = true; }
            }
        }

        // BPM dark scrim
        Rectangle {
            anchors.fill: parent
            color: "black"
            opacity: 0.60 * motion.progress
            MouseArea { anchors.fill: parent; onClicked: qam.close() }
        }

        // Right-edge full-height console drawer — exact mirror of Big Picture's left Guide drawer
        Rectangle {
            id: drawer
            width: Math.min(540 * win.ui, parent.width - 32)
            height: parent.height
            x: parent.width - width * motion.progress
            color: win.pPanel

            // Subtle left separator
            Rectangle {
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                width: Math.max(1, win.ui)
                color: Qt.rgba(1, 1, 1, 0.10)
            }

            MouseArea { anchors.fill: parent }

            // ---- Header (matches BPM Guide header) ----
            Row {
                id: headRow
                x: 36 * win.ui
                y: 36 * win.ui
                spacing: 16 * win.ui
                SeaLogo {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 46 * win.ui
                    accent: Tok.accent
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2 * win.ui
                    Text {
                        text: "Quick Access"
                        color: "white"
                        font.family: Tok.sans
                        font.pixelSize: 32 * win.ui
                        font.weight: Font.Bold
                    }
                    Text {
                        text: (qam.shellRoot && qam.shellRoot.gameLive)
                              ? (qam.shellRoot.gameLive.title || "Game running")
                              : (qam.gmOn ? ("Game Mode · " + Tok.cap(qam.gmTier)) : "Hold Home anytime")
                        color: qam.gmOn ? win.accent : win.ink2
                        font.family: Tok.sans
                        font.pixelSize: 16 * win.ui
                    }
                }
            }

            // ---- Telemetry pill strip (CPU · GPU · TEMP · VRAM · BAT) ----
            Rectangle {
                id: teleBar
                x: 28 * win.ui
                y: 118 * win.ui
                width: parent.width - 56 * win.ui
                height: 64 * win.ui
                radius: 16 * win.ui
                color: Qt.rgba(1, 1, 1, 0.06)
                Row {
                    anchors.fill: parent
                    Repeater {
                        model: [
                            { l: "CPU",  v: qam.shellRoot ? (Math.round(qam.shellRoot.cpuUsage) + "%") : "—" },
                            { l: "GPU",  v: qam.shellRoot ? (Math.round(qam.shellRoot.gpuUsage) + "%") : "—" },
                            { l: "TEMP", v: qam.shellRoot && qam.shellRoot.gpuTemp > 0 ? (Math.round(qam.shellRoot.gpuTemp) + "°") : (qam.shellRoot && qam.shellRoot.cpuTemp > 0 ? (Math.round(qam.shellRoot.cpuTemp) + "°") : "—") },
                            { l: "VRAM", v: qam.shellRoot && qam.shellRoot.gpuMemTotal > 0 ? (qam.shellRoot.gpuMemUsed.toFixed(1) + "G") : "—" },
                            { l: "BAT",  v: (qam.batDev && qam.batDev.isLaptopBattery) ? (Math.round((qam.batDev.percentage || 0) * 100) + "%") : "AC" }
                        ]
                        delegate: Column {
                            required property var modelData
                            width: teleBar.width / 5
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2 * win.ui
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.l; color: win.ink3; font.family: Tok.mono; font.pixelSize: 11 * win.ui; font.weight: Font.DemiBold
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.v; color: win.ink; font.family: Tok.mono; font.pixelSize: 17 * win.ui; font.weight: Font.Bold
                            }
                        }
                    }
                }
            }

            // ---- Live RTX Power + GPU/Temp Sparkline ----
            Rectangle {
                id: sparkBar
                x: 28 * win.ui
                y: 190 * win.ui
                width: parent.width - 56 * win.ui
                height: 46 * win.ui
                radius: 14 * win.ui
                color: Qt.rgba(1, 1, 1, 0.05)
                Canvas {
                    id: sparkCanvas
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 8 * win.ui }
                    width: parent.width - 178 * win.ui
                    onPaint: {
                        var ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        function drawLine(arr, color) {
                            if (!arr || arr.length < 2) return;
                            ctx.strokeStyle = color;
                            ctx.lineWidth = Math.max(1.5, 2 * win.ui);
                            ctx.beginPath();
                            for (var i = 0; i < arr.length; i++) {
                                var x = (i / Math.max(1, arr.length - 1)) * width;
                                var y = height - (Math.max(0, Math.min(100, arr[i])) / 100) * (height - 4) - 2;
                                if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
                            }
                            ctx.stroke();
                        }
                        drawLine(qam.gpuHist, "" + win.accent);
                        drawLine(qam.tempHist, qam.gpuThrottling ? "#ff7d76" : "#f0b84e");
                    }
                }
                Column {
                    anchors { right: parent.right; rightMargin: 12 * win.ui; verticalCenter: parent.verticalCenter }
                    spacing: 1 * win.ui
                    Text {
                        anchors.right: parent.right
                        text: qam.gpuWatts >= 0 ? (Math.round(qam.gpuWatts) + "W · " + (qam.gpuClock > 0 ? (qam.gpuClock + " MHz") : "RTX")) : "GPU Live"
                        color: qam.gpuThrottling ? win.crit : win.ink
                        font.family: Tok.mono
                        font.pixelSize: 13 * win.ui
                        font.weight: Font.Bold
                    }
                    Text {
                        anchors.right: parent.right
                        text: qam.gpuThrottling ? "THERMAL THROTTLE" : "GPU % · TEMP °C"
                        color: qam.gpuThrottling ? win.crit : win.ink3
                        font.family: Tok.mono
                        font.pixelSize: 10 * win.ui
                    }
                }
            }

            // ---- Controller-Navigable BPM Row List ----
            Flickable {
                id: listFlick
                x: 24 * win.ui
                y: 246 * win.ui
                width: parent.width - 48 * win.ui
                height: parent.height - y - 76 * win.ui
                contentWidth: width
                contentHeight: qam.rows.length * 72 * win.ui + 12 * win.ui
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Behavior on contentY { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }

                // BPM signature sliding white pill highlight
                Rectangle {
                    y: qam.sel * 72 * win.ui + 4 * win.ui
                    width: listFlick.width
                    height: 64 * win.ui
                    radius: height / 2
                    color: "white"
                    Behavior on y { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }
                }

                Column {
                    width: listFlick.width
                    Repeater {
                        model: qam.rows
                        delegate: Item {
                            id: qRow
                            required property var modelData
                            required property int index
                            readonly property bool lit: qam.sel === index
                            width: listFlick.width
                            height: 72 * win.ui

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: qam.sel = qRow.index
                                onClicked: qam.activateRow(qRow.modelData)
                                onWheel: (w) => qam.adjustRow(qRow.modelData, w.angleDelta.y > 0 ? 1 : -1)
                            }

                            Text {
                                x: 24 * win.ui
                                anchors.verticalCenter: parent.verticalCenter
                                text: qRow.modelData.i
                                font.family: "Material Symbols Outlined"
                                font.pixelSize: 28 * win.ui
                                color: qRow.lit ? win.pBg : (qRow.modelData.danger ? win.crit : win.ink2)
                            }
                            Text {
                                x: 68 * win.ui
                                anchors.verticalCenter: parent.verticalCenter
                                width: qRow.modelData.k === "slider" ? (145 * win.ui) : (230 * win.ui)
                                elide: Text.ElideRight
                                text: qRow.modelData.l
                                color: qRow.lit ? win.pBg : win.ink
                                font.family: Tok.sans
                                font.pixelSize: 22 * win.ui
                                font.weight: qRow.lit ? Font.DemiBold : Font.Normal
                            }

                            // Slider track (for Volume / Brightness)
                            Rectangle {
                                visible: qRow.modelData.k === "slider"
                                anchors.right: valLbl.left
                                anchors.rightMargin: 14 * win.ui
                                anchors.verticalCenter: parent.verticalCenter
                                width: 120 * win.ui
                                height: 8 * win.ui
                                radius: height / 2
                                color: qRow.lit ? Qt.rgba(0, 0, 0, 0.22) : Qt.rgba(1, 1, 1, 0.16)
                                Rectangle {
                                    height: parent.height
                                    radius: parent.radius
                                    width: parent.width * Math.max(0, Math.min(1, (qRow.modelData.pct || 0) / 100.0))
                                    color: qRow.lit ? win.pBg : win.accent
                                }
                            }

                            // Right-aligned value / choice arrows
                            Text {
                                id: valLbl
                                anchors.right: parent.right
                                anchors.rightMargin: 24 * win.ui
                                anchors.verticalCenter: parent.verticalCenter
                                text: qRow.modelData.k === "choice"
                                      ? ("‹  " + qRow.modelData.val + "  ›")
                                      : (qRow.modelData.val || "")
                                color: qRow.lit ? win.pBg : (qRow.modelData.on === true ? win.accent : (qRow.modelData.danger ? win.crit : win.ink2))
                                font.family: Tok.sans
                                font.pixelSize: 20 * win.ui
                                font.weight: Font.Medium
                            }
                        }
                    }
                }
            }

            // ---- Console Footer Hints (matches BPM bottom bar) ----
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 64 * win.ui
                color: win.pFoot
                Row {
                    anchors.centerIn: parent
                    spacing: 24 * win.ui
                    Repeater {
                        model: [
                            { k: "↑↓", l: "Move" },
                            { k: "←→", l: "Adjust" },
                            { k: "A",  l: "Select" },
                            { k: "B",  l: "Close" }
                        ]
                        delegate: Row {
                            required property var modelData
                            spacing: 7 * win.ui
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                height: 28 * win.ui
                                width: Math.max(28 * win.ui, keyTxt.implicitWidth + 14 * win.ui)
                                radius: height / 2
                                color: Qt.rgba(1, 1, 1, 0.14)
                                Text {
                                    id: keyTxt
                                    anchors.centerIn: parent
                                    text: modelData.k
                                    color: "white"
                                    font.family: Tok.mono
                                    font.pixelSize: 13 * win.ui
                                    font.weight: Font.Bold
                                }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.l
                                color: win.ink2
                                font.family: Tok.sans
                                font.pixelSize: 16 * win.ui
                            }
                        }
                    }
                }
            }
        }
    }
}
