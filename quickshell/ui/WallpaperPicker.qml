// sea-shell — Wallpaper Studio (SUPER+SHIFT+W)
//
// Full-bleed live preview + iconic living sea & rising-tide commit animation, dressed in Tok v2
// floating capsules with zero-jump sliding highlights, live colour palette swatches, favourites,
// gallery grid view, per-target apply (desktop / lock / day-night / per-monitor), auto-rotate,
// interactive pebble scrubber, video optimize, and depth cutout status.
//
// LIGHTWEIGHT BY CONSTRUCTION:
//  · Zero QtMultimedia import at startup — video preview lives in WallpaperVideoPreview.qml and
//    is lazy-loaded only when the user explicitly clicks Play (Ctrl+P).
//  · Releases the hidden crossfade Image slot immediately after transition so only one full-screen
//    decoded bitmap resides in RAM at a time.
//  · Reflection thumbnails decode at 84px height; rail cacheBuffer is trimmed to 420px; Gallery
//    Grid is lazy-loaded only while active; wake velocity uses a demand-driven decay timer instead
//    of a continuous per-frame FrameAnimation.
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

Item {
    id: root

    property bool showing: false
    property bool priming: false
    property bool wantMotion: false

    // View mode & overlays
    property string viewMode: "rail"       // "rail" | "grid"
    property bool searchFocused: false
    property bool showApplyMenu: false
    property bool showMoreMenu: false
    property bool showShortcuts: false
    property bool confirmTrash: false

    // Model & filter axes
    property var papers: []
    property var shown: []
    property int cur: 0
    property string filter: "all"          // all | favs | stills | motion | recent
    readonly property var filters: [
        { id: "all",    label: "All",     icon: "collections" },
        { id: "favs",   label: "Favs",    icon: "star" },
        { id: "stills", label: "Stills",  icon: "image" },
        { id: "motion", label: "Motion",  icon: "movie" },
        { id: "recent", label: "Recent",  icon: "history" }
    ]
    property string collection: ""
    property var collections: []
    property string query: ""
    property var recents: []
    property var favs: []
    property var monitors: []
    property string sort: "name"           // name | new
    readonly property var sorts: ["name", "new"]
    property bool committing: false

    // Settings & state (loaded in one fast JSON call from sea-wallpaper-ctl.py)
    property bool matchColors: true
    property real wpDur: 1.0
    property string wpDir: "~/Pictures/wallpapers"
    property bool rotateOn: false
    property int rotateMins: 30
    property string wpDay: ""
    property string wpNight: ""
    property bool wpLockOwn: false
    property string wpLock: ""
    property string active: ""
    property bool hasRembg: false

    // Scripts
    readonly property string setScript:      Qt.resolvedUrl("sea-wallpaper-set.sh").toString().replace("file://", "")
    readonly property string indexScript:    Qt.resolvedUrl("sea-wallpaper-index.py").toString().replace("file://", "")
    readonly property string ctlScript:      Qt.resolvedUrl("sea-wallpaper-ctl.py").toString().replace("file://", "")
    readonly property string importScript:   Qt.resolvedUrl("sea-wallpaper-import.sh").toString().replace("file://", "")
    readonly property string optimizeScript: Qt.resolvedUrl("sea-wallpaper-optimize.py").toString().replace("file://", "")
    readonly property string depthScript:    Qt.resolvedUrl("sea-wallpaper-depth.py").toString().replace("file://", "")

    // Status toast & async busy flags
    property bool importing: false
    property bool optimizing: false
    property bool depthBusy: false
    property string importWanted: ""
    property string toastText: ""
    property string toastTone: "accent"    // accent | ok | warn | crit
    Timer { id: toastHide; interval: 2800; repeat: false; onTriggered: root.toastText = "" }
    function toast(msg, tone) {
        root.toastText = msg || "";
        root.toastTone = tone || "accent";
        if (root.toastText.length) toastHide.restart();
    }

    function closeMenus() {
        root.showApplyMenu = false;
        root.showMoreMenu = false;
        root.showShortcuts = false;
        root.confirmTrash = false;
    }

    function togglePlay() {
        if (!root.item || !root.item.vid || root.committing) return;
        if (root.wantMotion) { root.wantMotion = false; preview.stopVideo(); return }
        root.wantMotion = true;
        preview.wantPath = root.item.path;
        if (preview.vid) preview.startWanted();
        else vidLoad.active = true;
    }

    function reset() {
        root.filter = "all";
        root.collection = "";
        root.query = "";
        root.sort = "name";
        root.viewMode = (Quickshell.env("SEA_WALLPAPER_VIEW") === "grid") ? "grid" : "rail";
        root.committing = false;
        root.importWanted = "";
        root.closeMenus();
        hold.stop(); insert.stop();
        win.phase = ""; win.entered = false;
        win.sink = 0; win.surge = 0; win.ebb = 0;
        preview.stopVideo();
        fadeOut.stop();
        win.contentItem.opacity = 1;
        root.applyFilter();
        root.startOnCurrent();
        preview.request();
        enter.restart();
    }
    onShowingChanged: root.showing ? root.reset() : root.park()

    function leave() {
        if (fadeOut.running) return;
        fadeOut.start();
    }
    NumberAnimation {
        id: fadeOut
        target: win.contentItem; property: "opacity"
        to: 0; duration: 160; easing.type: Tok.mEase
        onFinished: root.showing = false
    }

    function park() {
        hop.stop(); vidHop.stop(); hold.stop(); insert.stop(); enter.stop();
        releaseHidden.stop(); velDecay.stop();
        preview.stopVideo();
        imgA.source = ""; imgB.source = ""; imgA.want = ""; imgB.want = "";
        vidLoad.active = false;
        win.entered = false;
    }

    // ---------- single-call startup state ----------
    Process {
        id: stateProc
        running: root.showing
        command: ["python3", root.ctlScript, "state"]
        stdout: StdioCollector { id: stOut; onStreamFinished: {
            try {
                var j = JSON.parse(stOut.text);
                root.matchColors = !!j.matchColors;
                root.wpDur = Math.max(0.1, Number(j.wpDur) || 1.0);
                if (j.wpDir) root.wpDir = "" + j.wpDir;
                root.rotateOn = !!j.rotateOn;
                root.rotateMins = Number(j.rotateMins) || 30;
                root.wpDay = "" + (j.wpDay || "");
                root.wpNight = "" + (j.wpNight || "");
                root.wpLockOwn = !!j.wpLockOwn;
                root.wpLock = "" + (j.wpLock || "");
                root.active = "" + (j.active || "");
                root.recents = Array.isArray(j.recents) ? j.recents : [];
                root.favs = Array.isArray(j.favs) ? j.favs : [];
                root.monitors = Array.isArray(j.monitors) ? j.monitors : [];
                root.hasRembg = !!j.hasRembg;
                root.startOnCurrent();
            } catch (e) {}
        } }
    }

    // ---------- wallpaper index (with cached palette swatches & depth flag) ----------
    Process {
        id: index; running: root.showing || root.priming
        command: ["python3", root.indexScript]
        stdout: StdioCollector { id: ixOut; onStreamFinished: {
            var out = [];
            var lines = ixOut.text.split("\n");
            for (var i = 0; i < lines.length; i++) {
                var f = lines[i].split("\t");
                if (f.length < 8 || !f[0]) continue;
                var w = parseInt(f[2]) || 0, h = parseInt(f[3]) || 0;
                var swRaw = f.length > 9 ? (f[9] || "") : "";
                var sw = swRaw.length ? swRaw.split(",").filter(function(c) { return c.length >= 4 }) : [];
                out.push({
                    path:     f[0],
                    name:     f[0].slice(f[0].lastIndexOf("/") + 1),
                    bytes:    parseInt(f[1]) || 0,
                    w: w, h: h,
                    aspect:   (w > 0 && h > 0) ? (w / h) : (16 / 9),
                    poster:   f[4],
                    ms:       parseInt(f[5]) || 0,
                    coll:     f[6] || "",
                    mtime:    parseInt(f[7]) || 0,
                    full:     f.length > 8 ? (f[8] || "") : "",
                    swatches: sw,
                    depth:    f.length > 10 && f[10] === "1",
                    vid:      f[4].length > 0
                });
            }
            root.papers = out;
            root.priming = false;

            var seen = {}, colls = [];
            for (var k = 0; k < out.length; k++) {
                var c = out[k].coll;
                if (c && !seen[c]) { seen[c] = true; colls.push(c) }
            }
            root.collections = colls;
            root.applyFilter();

            if (root.importWanted.length) {
                var want = root.importWanted;
                root.importWanted = "";
                for (var m = 0; m < root.shown.length; m++) {
                    if (root.shown[m].path === want) {
                        root.cur = m;
                        rail.settle(false);
                        preview.request();
                        return;
                    }
                }
            }
            root.startOnCurrent();
        } }
    }

    function startOnCurrent() {
        if (!root.active || !root.shown.length) return;
        for (var i = 0; i < root.shown.length; i++)
            if (root.shown[i].path === root.active) { root.cur = i; break }
        if (!root.showing) return;
        rail.settle(true);
        preview.request();
    }

    function isFav(path) {
        return !!path && root.favs.indexOf(path) >= 0;
    }

    // ---------- filtering & sorting ----------
    function applyFilter() {
        var keep = [];
        var q = root.query.toLowerCase();
        for (var i = 0; i < root.papers.length; i++) {
            var p = root.papers[i];
            if (root.filter === "favs"   && !root.isFav(p.path)) continue;
            if (root.filter === "stills" && p.vid) continue;
            if (root.filter === "motion" && !p.vid) continue;
            if (root.filter === "recent" && root.recents.indexOf(p.path) < 0 && p.path !== root.active) continue;
            if (root.collection.length && p.coll !== root.collection) continue;
            if (q.length && p.name.toLowerCase().indexOf(q) < 0) continue;
            keep.push(p);
        }
        if (root.sort === "new") {
            keep.sort(function(a, b) { return b.mtime - a.mtime });
        }
        if (root.filter === "recent") {
            keep.sort(function(a, b) {
                function rank(x) {
                    if (x.path === root.active) return -1;
                    var r = root.recents.indexOf(x.path);
                    return r < 0 ? 1e6 : r;
                }
                return rank(a) - rank(b);
            });
        }
        root.shown = keep;
        root.cur = Math.max(0, Math.min(root.cur, keep.length - 1));
        rail.rebuild();
        preview.request();
    }

    function refilterKeepingPlace() {
        var here = root.shown.length ? root.shown[root.cur].path : "";
        root.applyFilter();
        for (var i = 0; i < root.shown.length; i++)
            if (root.shown[i].path === here) { root.cur = i; break }
        rail.settle(false);
    }

    function cycleFilter() {
        var ids = root.filters.map(function(x) { return x.id });
        root.filter = ids[(ids.indexOf(root.filter) + 1) % ids.length];
        root.refilterKeepingPlace();
    }
    function setFilter(fid) {
        if (root.filter === fid) return;
        root.filter = fid;
        root.refilterKeepingPlace();
    }
    function setCollection(c) {
        root.collection = (root.collection === c) ? "" : c;
        root.refilterKeepingPlace();
    }
    function typed(ch) {
        root.query += ch;
        root.refilterKeepingPlace();
    }
    function backspace() {
        if (!root.query.length) return;
        root.query = root.query.slice(0, -1);
        root.refilterKeepingPlace();
    }
    function clearQuery() {
        if (!root.query.length) return false;
        root.query = "";
        root.refilterKeepingPlace();
        return true;
    }
    function cycleSort() {
        root.sort = root.sorts[(root.sorts.indexOf(root.sort) + 1) % root.sorts.length];
        root.refilterKeepingPlace();
    }
    function shufflePick() {
        if (root.shown.length < 2) return;
        var next = root.cur;
        for (var tries = 0; tries < 8 && next === root.cur; tries++)
            next = Math.floor(Math.random() * root.shown.length);
        root.goto(next);
        root.toast("Shuffled to " + (root.item ? root.item.name : ""), "accent");
    }
    function step(d) {
        if (!root.shown.length) return;
        root.cur = Math.max(0, Math.min(root.shown.length - 1, root.cur + d));
    }
    function goto(i) {
        if (i >= 0 && i < root.shown.length) root.cur = i;
    }

    readonly property var item: root.shown.length ? root.shown[root.cur] : null
    function stillFor(p) { return !p ? "" : (p.vid ? p.poster : p.path) }
    function bigStillFor(p) {
        if (!p) return "";
        if (!p.vid) return p.path;
        return p.full && p.full.length ? p.full : p.poster;
    }
    function resTag(p) {
        if (!p || !p.w || !p.h) return "";
        var hi = Math.max(p.w, p.h);
        if (hi >= 3800) return "4K";
        if (hi >= 2500) return "2K";
        if (hi >= 1900) return "FHD";
        return "";
    }
    function human(b) {
        if (b >= 1073741824) return (b / 1073741824).toFixed(1) + " GB";
        if (b >= 1048576)    return (b / 1048576).toFixed(0) + " MB";
        if (b >= 1024)       return (b / 1024).toFixed(0) + " KB";
        return b + " B";
    }
    function clock(ms) {
        if (!ms) return "";
        var t = Math.round(ms / 1000);
        return Math.floor(t / 60) + ":" + (t % 60 < 10 ? "0" : "") + (t % 60);
    }

    // ---------- actions (favourites, rotate, import, optimize, depth, trash) ----------
    property string _ctlPendingPath: ""
    function toggleFav(path) {
        var p = path || (root.item ? root.item.path : "");
        if (!p || favProc.running) return;
        root._ctlPendingPath = p;
        favProc.command = ["python3", root.ctlScript, "fav-toggle", p];
        favProc.running = true;
    }
    Process {
        id: favProc
        stdout: StdioCollector { id: favOut; onStreamFinished: {
            try {
                var r = JSON.parse(favOut.text);
                if (r.ok && Array.isArray(r.favs)) {
                    root.favs = r.favs;
                    root.toast(r.starred ? "Added to Favourites" : "Removed from Favourites", r.starred ? "ok" : "accent");
                    if (root.filter === "favs") root.refilterKeepingPlace();
                }
            } catch (e) {}
        } }
    }

    function cycleRotate() {
        var seq = [0, 15, 30, 60];
        var curM = root.rotateOn ? root.rotateMins : 0;
        var next = 15;
        for (var i = 0; i < seq.length; i++) {
            if (curM < seq[i]) { next = seq[i]; break }
            if (i === seq.length - 1) next = 0;
        }
        rotProc.command = ["python3", root.ctlScript, "rotate", "" + next];
        rotProc.running = true;
    }
    Process {
        id: rotProc
        stdout: StdioCollector { id: rotOut; onStreamFinished: {
            try {
                var r = JSON.parse(rotOut.text);
                if (r.ok) {
                    root.rotateOn = !!r.rotateOn;
                    if (r.rotateMins) root.rotateMins = Number(r.rotateMins);
                    root.toast(root.rotateOn ? ("Auto-rotate every " + root.rotateMins + " min") : "Auto-rotate off", "accent");
                }
            } catch (e) {}
        } }
    }

    function importClipboard() {
        if (root.importing || root.committing) return;
        root.importing = true;
        importProc.running = true;
    }
    Process {
        id: importProc
        command: ["sh", root.importScript]
        stdout: StdioCollector { id: impOut; onStreamFinished: {
            var got = impOut.text.trim();
            root.importing = false;
            if (!got.length) {
                root.toast("Nothing on clipboard to import (copy an image, path, or URL)", "warn");
                return;
            }
            root.importWanted = got;
            root.toast("Imported " + got.slice(got.lastIndexOf("/") + 1), "ok");
            index.running = true;
        } }
    }

    function optimizeCurrent() {
        if (!root.item || !root.item.vid || root.optimizing) return;
        root.optimizing = true;
        var sz = Math.round(win.width) + "x" + Math.round(win.height);
        root.toast("Optimizing clip for " + sz + "…", "accent");
        optProc.command = ["python3", root.optimizeScript, root.item.path, "--size", sz, "--fps", "30", "--build"];
        optProc.running = true;
    }
    Process {
        id: optProc
        stdout: StdioCollector { id: optOut; onStreamFinished: {
            root.optimizing = false;
            var p = optOut.text.trim();
            root.toast(p.length ? "Clip optimized for smooth low-CPU playback" : "Optimize failed", p.length ? "ok" : "crit");
        } }
    }

    function generateDepth() {
        if (!root.item || root.depthBusy) return;
        var src = root.bigStillFor(root.item);
        if (!src) return;
        root.depthBusy = true;
        root.toast("Generating Depth Clock cutout…", "accent");
        depthProc.command = ["python3", root.depthScript, "generate", src];
        depthProc.running = true;
    }
    Process {
        id: depthProc
        stdout: StdioCollector { id: depOut; onStreamFinished: {
            root.depthBusy = false;
            try {
                var r = JSON.parse(depOut.text);
                if (r.ok) {
                    root.toast("Depth cutout ready for Lock Screen", "ok");
                    index.running = true;
                } else {
                    root.toast(r.error || "Depth cutout unavailable", "warn");
                }
            } catch (e) { root.toast("Depth cutout failed", "crit") }
        } }
    }

    function revealInFiles(folderOnly) {
        root.closeMenus();
        var target = folderOnly ? root.wpDir : (root.item ? root.item.path : root.wpDir);
        var dir = folderOnly ? target : target.slice(0, target.lastIndexOf("/"));
        Quickshell.execDetached(["sh", "-c",
            "d=\"$1\"; d=\"${d/#\\~/$HOME}\"; if command -v sea-files >/dev/null 2>&1; then sea-files \"$d\"; else xdg-open \"$d\"; fi",
            "--", dir]);
        root.toast("Opened in file manager", "accent");
    }

    function trashCurrent() {
        if (!root.item || trashProc.running) return;
        if (!root.confirmTrash) { root.confirmTrash = true; return }
        root.closeMenus();
        trashProc.command = ["python3", root.ctlScript, "trash", root.item.path];
        trashProc.running = true;
    }
    Process {
        id: trashProc
        stdout: StdioCollector { id: trOut; onStreamFinished: {
            try {
                var r = JSON.parse(trOut.text);
                if (r.ok) {
                    if (Array.isArray(r.favs)) root.favs = r.favs;
                    root.toast(r.note || "Moved to Trash", "ok");
                    index.running = true;
                } else {
                    root.toast(r.error || "Could not move to Trash", "crit");
                }
            } catch (e) { root.toast("Trash failed", "crit") }
        } }
    }

    // ---------- apply & target routing ----------
    function applyTarget(target) {
        if (root.committing || !root.item) return;
        root.closeMenus();
        var p = root.item.path;
        var matchArg = root.matchColors ? "--match" : "--no-match";
        if (target === "both" || target === "desktop") {
            root.applyWithTide(target);
            return;
        }
        targetProc.command = ["python3", root.ctlScript, "apply-target", target, p, matchArg];
        targetProc.running = true;
        if (target === "lock")  { root.wpLockOwn = true; root.wpLock = p }
        if (target === "day")   root.wpDay = p;
        if (target === "night") root.wpNight = p;
    }
    Process {
        id: targetProc
        stdout: StdioCollector { id: tgOut; onStreamFinished: {
            try {
                var r = JSON.parse(tgOut.text);
                root.toast(r.ok ? (r.note || "Applied") : (r.error || "Apply failed"), r.ok ? "ok" : "crit");
            } catch (e) {}
        } }
    }

    function apply() { root.applyWithTide("both") }
    function applyWithTide(target) {
        if (root.committing || !root.item) return;
        root.closeMenus();
        var p = root.item.path;
        var vid = root.item.vid;
        root.viewMode = "rail";
        win.sink = 0; win.surge = 0; win.ebb = 0;
        win.phase = "sink";
        preview.stopVideo();
        root.committing = true;
        insert.start();

        var matchArg = root.matchColors ? "--match" : "--no-match";
        if (target === "desktop") {
            Quickshell.execDetached(["python3", root.ctlScript, "apply-target", "desktop", p, matchArg]);
        } else {
            Quickshell.execDetached(["sh", root.setScript, p, "--quiet", matchArg]);
        }
        var daemon = vid ? 260 : Math.round(Math.min(root.wpDur, 1.2) * 1000) + 140;
        hold.interval = Math.max(win.insertMs + 90, daemon);
        hold.start();
    }
    Timer { id: hold; repeat: false; onTriggered: root.leave() }

    // Reusable Tok v2 icon button pill
    component ActionPill: Rectangle {
        id: ap
        property string icon: ""
        property string label: ""
        property bool active: false
        property color activeCol: Tok.accent
        property bool busy: false
        property bool compact: false
        signal clicked()

        implicitHeight: 32
        implicitWidth: label.length ? (apRow.implicitWidth + (compact ? 18 : 22)) : 32
        radius: 16
        color: active ? Tok.alpha(activeCol, Tok.light ? 0.16 : 0.24)
             : apMa.containsMouse ? Tok.alpha(Tok.ink, Tok.light ? 0.08 : 0.12)
             : "transparent"
        border.width: active ? 1 : 0
        border.color: Tok.alpha(activeCol, 0.45)
        Behavior on color { ColorAnimation { duration: Tok.mFast } }

        Row {
            id: apRow
            anchors.centerIn: parent
            spacing: 5
            Sym {
                visible: ap.icon.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: ap.icon
                sz: 16
                color: ap.active ? ap.activeCol : (apMa.containsMouse ? Tok.ink : Tok.ink2)
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                RotationAnimator on rotation {
                    from: 0; to: 360; duration: 900; loops: Animation.Infinite
                    running: ap.busy && !Tok.reducedMotion
                }
            }
            IndText {
                visible: ap.label.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: ap.label
                sz: Tok.tData
                font.weight: ap.active ? Font.DemiBold : Font.Medium
                color: ap.active ? (Tok.light ? ap.activeCol : Tok.ink) : (apMa.containsMouse ? Tok.ink : Tok.ink2)
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
            }
        }
        MouseArea {
            id: apMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: ap.clicked()
        }
    }

    PanelWindow {
        id: win
        visible: root.showing
        readonly property real ui: Tok.uiFor(win.screen)

        // ---- the sea, in logical px ----
        readonly property real seaH:   214
        readonly property real railH:  184
        readonly property real sinkIn: 20
        readonly property real reflH:  62
        readonly property real amp:    5.5
        readonly property real lambda: 280
        readonly property real lw: win.width / win.ui
        readonly property real lh: win.height / win.ui
        readonly property real restTop: win.lh - win.seaH

        property real sink: 0
        property real surge: 0
        property real ebb: 0
        readonly property real swell: win.amp * (1 + 2.2 * win.surge * (1 - win.ebb))
        readonly property real waterTop: win.ebb > 0
            ? -win.swell * 3 + win.ebb * (win.lh + win.swell * 6)
            : win.restTop - win.surge * (win.restTop + win.swell * 3)
        property string phase: ""
        readonly property int insertMs: 260 + 460 + 90 + 600

        readonly property color deep:    Qt.tint(Tok.bg, Tok.alpha(Tok.accent, Tok.light ? 0.16 : 0.22))
        readonly property color shallow: Qt.tint(Tok.bg, Tok.alpha(Tok.accent, Tok.light ? 0.34 : 0.42))
        readonly property color crest:   Qt.tint(Tok.bg, Tok.alpha(Tok.accent, Tok.light ? 0.48 : 0.55))
        function mix(a, b, t) {
            return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t,
                           a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t);
        }

        // Single animation clock — pauses in Gallery Grid mode and under reducedMotion
        property real tide: 0
        NumberAnimation on tide {
            from: 0; to: Math.PI * 2; duration: 6800
            loops: Animation.Infinite
            running: root.showing && (root.viewMode === "rail" || root.committing) && !Tok.reducedMotion
        }

        function wavePath(w, len, a, deepTo, close) {
            var d = "M 0 0", x = 0, up = true;
            while (x < w) {
                d += " Q " + (x + len / 4) + " " + (up ? -2 * a : 2 * a) + " " + (x + len / 2) + " 0";
                x += len / 2; up = !up;
            }
            if (close) d += " L " + x + " " + deepTo + " L 0 " + deepTo + " Z";
            return d;
        }

        property bool entered: false
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        exclusionMode: ExclusionMode.Ignore
        Timer { id: enter; interval: 30; repeat: false; onTriggered: win.entered = true }

        // ================= full-bleed preview =================
        Item {
            id: preview
            anchors.fill: parent
            property bool useA: true
            readonly property var vid:  vidLoad.item ? vidLoad.item.player : null
            readonly property var vout: vidLoad.item ? vidLoad.item.out    : null
            property string wantPath: ""

            function startWanted() {
                if (!preview.wantPath || !preview.vid) return;
                preview.vid.source = Tok.fileUrl(preview.wantPath);
                preview.vid.play();
            }
            function request() {
                root.wantMotion = false;
                vidHop.stop(); stopVideo();
                if (!root.showing) { imgA.source = ""; imgB.source = ""; imgA.want = ""; imgB.want = ""; hop.stop(); return }
                hop.restart();
            }
            property string wantUrl: ""
            function show(img) {
                preview.useA = (img === imgA);
                releaseHidden.restart();
            }
            // Free the hidden crossfade Image once transition settles (saves ~8-15 MB RAM!)
            Timer {
                id: releaseHidden; interval: Tok.mSlow + 60; repeat: false
                onTriggered: {
                    var hidden = preview.useA ? imgB : imgA;
                    if (hidden.opacity < 0.02) { hidden.source = ""; hidden.want = "" }
                }
            }
            Timer {
                id: hop; interval: 80; repeat: false
                onTriggered: {
                    var url = Tok.fileUrl(root.bigStillFor(root.item));
                    preview.wantUrl = url;
                    var front = preview.useA ? imgA : imgB, back = preview.useA ? imgB : imgA;
                    if (front.want === url && front.status !== Image.Error) {
                    } else if (back.want === url && back.status === Image.Ready) {
                        preview.show(back);
                    } else {
                        back.want = url;
                        back.source = url;
                    }
                    if (root.item && root.item.vid && !root.committing) vidHop.restart();
                }
            }
            Timer {
                id: vidHop; interval: 420; repeat: false
                onTriggered: {
                    if (!root.wantMotion || !root.item || !root.item.vid || root.committing) return;
                    preview.wantPath = root.item.path;
                    if (preview.vid) preview.startWanted();
                    else vidLoad.active = true;
                }
            }
            function stopVideo() {
                preview.wantPath = "";
                vidFade.stop();
                if (!preview.vid) return;
                preview.vout.opacity = 0;
                preview.vid.stop();
                preview.vid.source = "";
            }
            function decodeW(p) { return (!p || p.aspect > (win.width / win.height)) ? 0 : win.width }
            function decodeH(p) { return (!p || p.aspect > (win.width / win.height)) ? win.height : 0 }

            Rectangle { anchors.fill: parent; color: Tok.bg }

            Image {
                id: imgA
                anchors.fill: parent; fillMode: Image.PreserveAspectCrop
                asynchronous: true; cache: false
                sourceSize.width: preview.decodeW(root.item)
                sourceSize.height: preview.decodeH(root.item)
                property string want: ""
                opacity: preview.useA ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Tok.mSlow; easing.type: Tok.mEase } }
                onStatusChanged: if (status === Image.Ready && want === preview.wantUrl) preview.show(imgA)
            }
            Image {
                id: imgB
                anchors.fill: parent; fillMode: Image.PreserveAspectCrop
                asynchronous: true; cache: false
                sourceSize.width: preview.decodeW(root.item)
                sourceSize.height: preview.decodeH(root.item)
                property string want: ""
                opacity: preview.useA ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Tok.mSlow; easing.type: Tok.mEase } }
                onStatusChanged: if (status === Image.Ready && want === preview.wantUrl) preview.show(imgB)
            }

            // Lazy-loaded QtMultimedia video preview (0 MB until Ctrl+P / Play is pressed!)
            Loader {
                id: vidLoad
                anchors.fill: parent
                active: false
                asynchronous: true
                source: Qt.resolvedUrl("WallpaperVideoPreview.qml")
                onLoaded: {
                    item.playingStarted.connect(function() { firstFrame.restart() });
                    item.errorHit.connect(function() { preview.stopVideo() });
                    preview.startWanted();
                }
            }
            Timer {
                id: firstFrame; interval: 260; repeat: false
                onTriggered: if (preview.vid && preview.vid.hasVideo && !root.committing) vidFade.start()
            }
            NumberAnimation {
                id: vidFade; target: preview.vout; property: "opacity"
                to: 1; duration: Tok.mSlow; easing.type: Tok.mEase
            }
        }

        // Top subtle legibility scrim
        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: 112 * win.ui
            opacity: chrome.opacity
            gradient: Gradient {
                GradientStop { position: 0.0; color: Tok.alpha(Tok.bg, 0.72) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        // ================= the far swell =================
        Item {
            z: 1
            width: win.lw; height: win.lh
            transformOrigin: Item.TopLeft; scale: win.ui
            visible: root.viewMode === "rail" || root.committing
            opacity: win.entered || root.committing ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tok.mSlow; easing.type: Tok.mEase } }
            Rectangle {
                x: 0; width: parent.width; y: win.waterTop - 110; height: 120
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 1.0; color: Tok.alpha(win.deep, 0.50) }
                }
            }
            Shape {
                readonly property real len: win.lambda * 1.37
                x: -len * ((win.tide / (Math.PI * 2) * 2) % 1)
                y: win.waterTop - 12
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: 0; strokeColor: "transparent"
                    fillColor: Tok.alpha(win.shallow, 0.60)
                    PathSvg { path: win.wavePath(win.lw + win.lambda * 3, win.lambda * 1.37,
                                                 win.swell * 0.8, win.lh * 2.2, true) }
                }
            }
        }

        // ================= main chrome (header + sea rail + gallery grid) =================
        Item {
            id: chrome
            width: win.lw; height: win.lh
            transformOrigin: Item.TopLeft; scale: win.ui
            z: 2
            opacity: root.committing ? 0 : (win.entered ? 1 : 0)
            Behavior on opacity { NumberAnimation { duration: Tok.mBase; easing.type: Tok.mEase } }

            // ---- Floating Tok v2 Top Header Bar ----
            Item {
                id: head
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 20 }
                height: 44
                z: 20

                // Left floating capsule: Brand + Collections + Search
                Rectangle {
                    id: leftCap
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    height: 44
                    width: leftRow.implicitWidth + 16
                    radius: 22
                    color: Tok.alpha(Tok.surface, Tok.light ? 0.92 : 0.88)
                    border.width: 1; border.color: Tok.rule

                    Row {
                        id: leftRow
                        anchors.centerIn: parent
                        spacing: 8

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 7
                            leftPadding: 4
                            SeaLogo {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 22; card: Tok.ruleHard; accent: Tok.accent
                                highlight: Tok.ink; rim: Tok.accent
                            }
                            IndText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Wallpapers"
                                sz: Tok.tBody; font.weight: Font.DemiBold; color: Tok.ink
                            }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                height: 20; width: cntLbl.implicitWidth + 12; radius: 10
                                color: Tok.wellFill
                                IndText {
                                    id: cntLbl; anchors.centerIn: parent
                                    text: "" + root.shown.length
                                    sz: Tok.tLabel; mono: true; color: Tok.ink2
                                }
                            }
                        }

                        // Collections pill track with sliding active pill + GlideHighlight
                        Rectangle {
                            id: collWrap
                            visible: root.collections.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            height: 32; width: collRow.implicitWidth + 6
                            radius: 16; color: Tok.wellFill; clip: true

                            function activeCollItem() {
                                for (var i = 0; i < collRow.children.length; i++) {
                                    var c = collRow.children[i];
                                    if (c && c.collKey !== undefined && c.collKey === root.collection) return c;
                                }
                                return null;
                            }
                            GlideHighlight { id: collHover; fill: Tok.alpha(Tok.ink, Tok.light ? 0.06 : 0.10); rad: 13; z: 0 }
                            Rectangle {
                                id: collPill
                                readonly property var cur: { var _c = root.collection; var _w = collRow.implicitWidth; return collWrap.activeCollItem() }
                                property bool ready: false
                                visible: cur !== null && cur.width > 0
                                x: cur ? Math.max(3, Math.min(collWrap.width - width - 3, collRow.x + cur.x)) : 3
                                y: 3; height: 26; width: cur ? cur.width : 0; radius: 13
                                color: Tok.primaryContainer; z: 1
                                onVisibleChanged: if (visible && !ready) Qt.callLater(function() { collPill.ready = true })
                                Behavior on x { enabled: collPill.ready && !Tok.reducedMotion; NumberAnimation { duration: Tok.mFast; easing.type: Easing.Bezier; easing.bezierCurve: Tok.mMove } }
                                Behavior on width { enabled: collPill.ready && !Tok.reducedMotion; NumberAnimation { duration: Tok.mFast; easing.type: Easing.Bezier; easing.bezierCurve: Tok.mMove } }
                            }
                            Row {
                                id: collRow
                                x: 3; y: 3; spacing: 2; z: 2
                                Repeater {
                                    model: [""].concat(root.collections)
                                    delegate: Item {
                                        id: cBtn
                                        required property string modelData
                                        readonly property string collKey: modelData
                                        readonly property bool on: root.collection === modelData
                                        readonly property string lbl: modelData === "" ? "All" : Tok.cap(modelData)
                                        IndText { id: cM; visible: false; text: cBtn.lbl; sz: Tok.tData; font.weight: Font.DemiBold }
                                        height: 26; width: Math.ceil(cM.implicitWidth) + (modelData === "" ? 30 : 20)
                                        Row {
                                            anchors.centerIn: parent; spacing: 4
                                            Sym { visible: cBtn.modelData === ""; anchors.verticalCenter: parent.verticalCenter; text: "folder"; sz: 13; color: cBtn.on ? Tok.containerInk : Tok.ink3 }
                                            IndText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: cBtn.lbl; sz: Tok.tData
                                                font.weight: cBtn.on ? Font.DemiBold : Font.Medium
                                                color: cBtn.on ? Tok.containerInk : Tok.ink2
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onEntered: if (!cBtn.on) collHover.track(cBtn)
                                            onExited: collHover.leave(cBtn)
                                            onClicked: { collHover.reset(); root.collection = cBtn.modelData; root.refilterKeepingPlace() }
                                        }
                                    }
                                }
                            }
                        }

                        // Clickable Search pill (typing anywhere also feeds root.query!)
                        Rectangle {
                            id: searchPill
                            anchors.verticalCenter: parent.verticalCenter
                            height: 32
                            width: root.query.length ? Math.min(220, Math.max(132, sRow.implicitWidth + 20)) : 112
                            radius: 16
                            color: root.query.length ? Tok.alpha(Tok.accent, Tok.light ? 0.12 : 0.20) : Tok.wellFill
                            border.width: root.query.length ? 1 : 0
                            border.color: Tok.alpha(Tok.accent, 0.5)
                            Behavior on width { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }
                            Row {
                                id: sRow
                                anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                spacing: 5
                                Sym { anchors.verticalCenter: parent.verticalCenter; text: "search"; sz: 15; color: root.query.length ? Tok.accent : Tok.ink3 }
                                IndText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.query.length ? root.query : "Search…"
                                    sz: Tok.tData
                                    color: root.query.length ? Tok.ink : Tok.ink3
                                    elide: Text.ElideLeft
                                    width: Math.min(implicitWidth, 130)
                                }
                                Rectangle {
                                    visible: root.query.length > 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 1.5; height: 13; color: Tok.accent
                                    opacity: sBlink.on ? 1 : 0
                                    Timer { id: sBlink; interval: 520; running: root.query.length > 0; repeat: true; property bool on: true; onTriggered: on = !on }
                                }
                            }
                            MouseArea {
                                visible: root.query.length > 0
                                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                width: 20; height: 20; cursorShape: Qt.PointingHandCursor
                                Sym { anchors.centerIn: parent; text: "close"; sz: 13; color: Tok.ink3 }
                                onClicked: root.clearQuery()
                            }
                        }
                    }
                }

                // Right floating capsule: View Toggle + Filter Track + Auto-Rotate + Sort + Shuffle + Import + Match + Help
                Rectangle {
                    id: rightCap
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    height: 44
                    width: rightRow.implicitWidth + 16
                    radius: 22
                    color: Tok.alpha(Tok.surface, Tok.light ? 0.92 : 0.88)
                    border.width: 1; border.color: Tok.rule

                    Row {
                        id: rightRow
                        anchors.centerIn: parent
                        spacing: 6

                        // View Mode segmented track (Sea Rail ↔ Gallery Grid)
                        Rectangle {
                            id: vmWrap
                            anchors.verticalCenter: parent.verticalCenter
                            height: 32; width: 68; radius: 16; color: Tok.wellFill; clip: true
                            Rectangle {
                                x: root.viewMode === "rail" ? 3 : 35
                                y: 3; width: 30; height: 26; radius: 13
                                color: Tok.primaryContainer
                                Behavior on x { enabled: !Tok.reducedMotion; NumberAnimation { duration: Tok.mFast; easing.type: Easing.Bezier; easing.bezierCurve: Tok.mMove } }
                            }
                            Row {
                                x: 3; y: 3; spacing: 2
                                Item {
                                    width: 30; height: 26
                                    Sym { anchors.centerIn: parent; text: "waves"; sz: 16; color: root.viewMode === "rail" ? Tok.containerInk : Tok.ink3 }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.viewMode = "rail" }
                                }
                                Item {
                                    width: 30; height: 26
                                    Sym { anchors.centerIn: parent; text: "grid_view"; sz: 16; color: root.viewMode === "grid" ? Tok.containerInk : Tok.ink3 }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.viewMode = "grid" }
                                }
                            }
                        }

                        // Filter segmented track (All · ★ · Stills · Motion · Recent)
                        Rectangle {
                            id: fltWrap
                            anchors.verticalCenter: parent.verticalCenter
                            height: 32; width: fltRow.implicitWidth + 6; radius: 16; color: Tok.wellFill; clip: true

                            function activeFlt() {
                                for (var i = 0; i < fltRow.children.length; i++) {
                                    var c = fltRow.children[i];
                                    if (c && c.fltId !== undefined && c.fltId === root.filter) return c;
                                }
                                return null;
                            }
                            GlideHighlight { id: fltHover; fill: Tok.alpha(Tok.ink, Tok.light ? 0.06 : 0.10); rad: 13; z: 0 }
                            Rectangle {
                                id: fltPill
                                readonly property var cur: { var _f = root.filter; var _w = fltRow.implicitWidth; return fltWrap.activeFlt() }
                                property bool ready: false
                                visible: cur !== null && cur.width > 0
                                x: cur ? Math.max(3, Math.min(fltWrap.width - width - 3, fltRow.x + cur.x)) : 3
                                y: 3; height: 26; width: cur ? cur.width : 0; radius: 13
                                color: Tok.primaryContainer; z: 1
                                onVisibleChanged: if (visible && !ready) Qt.callLater(function() { fltPill.ready = true })
                                Behavior on x { enabled: fltPill.ready && !Tok.reducedMotion; NumberAnimation { duration: Tok.mFast; easing.type: Easing.Bezier; easing.bezierCurve: Tok.mMove } }
                                Behavior on width { enabled: fltPill.ready && !Tok.reducedMotion; NumberAnimation { duration: Tok.mFast; easing.type: Easing.Bezier; easing.bezierCurve: Tok.mMove } }
                            }
                            Row {
                                id: fltRow
                                x: 3; y: 3; spacing: 2; z: 2
                                Repeater {
                                    model: root.filters
                                    delegate: Item {
                                        id: fBtn
                                        required property var modelData
                                        readonly property string fltId: modelData.id
                                        readonly property bool on: root.filter === modelData.id
                                        IndText { id: fM; visible: false; text: modelData.label; sz: Tok.tData; font.weight: Font.DemiBold }
                                        height: 26
                                        width: modelData.id === "favs" ? 34 : (Math.ceil(fM.implicitWidth) + 18)
                                        Row {
                                            anchors.centerIn: parent; spacing: 3
                                            Sym {
                                                visible: modelData.id === "favs"
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "star"; sz: 15
                                                color: fBtn.on ? Tok.containerInk : (root.favs.length ? Tok.warn : Tok.ink3)
                                            }
                                            IndText {
                                                visible: modelData.id !== "favs"
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: modelData.label; sz: Tok.tData
                                                font.weight: fBtn.on ? Font.DemiBold : Font.Medium
                                                color: fBtn.on ? Tok.containerInk : Tok.ink2
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onEntered: if (!fBtn.on) fltHover.track(fBtn)
                                            onExited: fltHover.leave(fBtn)
                                            onClicked: { fltHover.reset(); root.setFilter(modelData.id) }
                                        }
                                    }
                                }
                            }
                        }

                        // Subtle divider
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 18; color: Tok.rule }

                        // Auto-Rotate cadence pill (Off · 15m · 30m · 1h)
                        ActionPill {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "schedule"
                            label: root.rotateOn ? (root.rotateMins + "m") : "Off"
                            active: root.rotateOn
                            activeCol: Tok.seaTone
                            compact: true
                            onClicked: root.cycleRotate()
                        }

                        // Sort toggle (A–Z ↔ Newest)
                        ActionPill {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: root.sort === "new" ? "new_releases" : "sort_by_alpha"
                            label: root.sort === "new" ? "New" : "A–Z"
                            active: root.sort === "new"
                            compact: true
                            onClicked: root.cycleSort()
                        }

                        // Shuffle
                        ActionPill {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "shuffle"
                            onClicked: root.shufflePick()
                        }

                        // Import from clipboard
                        ActionPill {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "add_photo_alternate"
                            busy: root.importing
                            onClicked: root.importClipboard()
                        }

                        // Match colours toggle
                        ActionPill {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "auto_awesome"
                            label: "Match"
                            active: root.matchColors
                            compact: true
                            onClicked: root.matchColors = !root.matchColors
                        }

                        // Shortcuts help popover button
                        ActionPill {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "help"
                            active: root.showShortcuts
                            onClicked: {
                                var next = !root.showShortcuts;
                                root.closeMenus();
                                root.showShortcuts = next;
                            }
                        }
                    }
                }
            }

            // ---- Floating Toast Banner (centered below header) ----
            Rectangle {
                id: toastPill
                anchors { top: head.bottom; topMargin: 10; horizontalCenter: parent.horizontalCenter }
                z: 25
                height: 32
                width: toastRow.implicitWidth + 24
                radius: 16
                color: Tok.alpha(Tok.surface, 0.95)
                border.width: 1
                border.color: root.toastTone === "ok"   ? Tok.alpha(Tok.ok, 0.55)
                            : root.toastTone === "warn" ? Tok.alpha(Tok.warn, 0.55)
                            : root.toastTone === "crit" ? Tok.alpha(Tok.crit, 0.55)
                            : Tok.alpha(Tok.accent, 0.55)
                opacity: root.toastText.length ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Tok.mFast } }
                Row {
                    id: toastRow; anchors.centerIn: parent; spacing: 6
                    Sym {
                        anchors.verticalCenter: parent.verticalCenter; sz: 15
                        text: root.toastTone === "ok" ? "check_circle" : root.toastTone === "crit" ? "error" : "info"
                        color: root.toastTone === "ok" ? Tok.ok : root.toastTone === "warn" ? Tok.warn : root.toastTone === "crit" ? Tok.crit : Tok.accent
                    }
                    IndText { anchors.verticalCenter: parent.verticalCenter; text: root.toastText; sz: Tok.tData; font.weight: Font.Medium; color: Tok.ink }
                }
            }

            // ---- Shortcuts Popover ----
            Rectangle {
                visible: root.showShortcuts
                anchors { top: head.bottom; topMargin: 10; right: parent.right; rightMargin: 20 }
                z: 30
                width: 280; height: scCol.implicitHeight + 24
                radius: 18
                color: Tok.alpha(Tok.surface, 0.97)
                border.width: 1; border.color: Tok.rule
                Column {
                    id: scCol
                    anchors { fill: parent; margins: 14 }
                    spacing: 7
                    Row {
                        spacing: 6
                        Sym { anchors.verticalCenter: parent.verticalCenter; text: "keyboard"; sz: 16; color: Tok.accent }
                        IndText { anchors.verticalCenter: parent.verticalCenter; text: "Keyboard shortcuts"; sz: Tok.tData; font.weight: Font.DemiBold; color: Tok.ink }
                    }
                    Rectangle { width: parent.width; height: 1; color: Tok.rule }
                    Repeater {
                        model: [
                            { k: "← → / Wheel", d: "Browse wallpapers" },
                            { k: "Enter / Space", d: "Apply wallpaper" },
                            { k: "Type anywhere", d: "Instant filter by name" },
                            { k: "Tab", d: "Cycle category filter" },
                            { k: "Ctrl+G", d: "Sea Rail ↔ Gallery Grid" },
                            { k: "Ctrl+F", d: "Toggle Favourite ★" },
                            { k: "Ctrl+P", d: "Play / Stop clip preview" },
                            { k: "Ctrl+R", d: "Shuffle random pick" },
                            { k: "Ctrl+V", d: "Import from clipboard" },
                            { k: "Ctrl+M / Ctrl+S", d: "Match colours / Sort" },
                            { k: "Esc", d: "Clear search or close" }
                        ]
                        delegate: Item {
                            required property var modelData
                            width: scCol.width; height: 20
                            IndText { anchors { left: parent.left; verticalCenter: parent.verticalCenter } text: modelData.d; sz: Tok.tLabel; color: Tok.ink2 }
                            Rectangle {
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                height: 18; width: keyT.implicitWidth + 10; radius: 5; color: Tok.wellFill
                                IndText { id: keyT; anchors.centerIn: parent; text: modelData.k; sz: Tok.tLabel; mono: true; color: Tok.ink }
                            }
                        }
                    }
                }
            }

            // ---- SEA RAIL (Hero floating frames) ----
            ListView {
                id: rail
                visible: root.viewMode === "rail" || root.committing
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                anchors.bottomMargin: win.seaH - win.sinkIn - win.reflH
                height: win.railH + win.reflH
                orientation: ListView.Horizontal
                spacing: Tok.s4
                model: root.shown
                cacheBuffer: 420
                interactive: !root.committing && root.viewMode === "rail"
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2800
                maximumFlickVelocity: 4200
                leftMargin:  Math.max(0, rail.width / 2 - rail.frameW(0) / 2)
                rightMargin: Math.max(0, rail.width / 2 - rail.frameW(root.shown.length - 1) / 2)

                transform: Translate {
                    y: win.entered ? 0 : 60
                    Behavior on y { NumberAnimation { duration: Tok.mSlow; easing.type: Easing.OutCubic } }
                }

                property var offs: []
                function frameW(i) {
                    var p = root.shown[i];
                    if (!p) return win.railH;
                    return Math.round(win.railH * Math.max(0.42, Math.min(2.4, p.aspect)));
                }
                function rebuild() {
                    var o = [], x = 0;
                    for (var i = 0; i < root.shown.length; i++) {
                        o.push(x);
                        x += rail.frameW(i) + rail.spacing;
                    }
                    rail.offs = o;
                }
                function centreFor(i) {
                    if (i < 0 || i >= rail.offs.length) return 0;
                    return rail.offs[i] + rail.frameW(i) / 2 - rail.width / 2;
                }
                function nearest() {
                    var c = rail.contentX + rail.width / 2, best = 0, bd = Infinity;
                    for (var i = 0; i < rail.offs.length; i++) {
                        var d = Math.abs(rail.offs[i] + rail.frameW(i) / 2 - c);
                        if (d < bd) { bd = d; best = i }
                    }
                    return best;
                }
                function settle(jump) {
                    if (!root.shown.length) return;
                    glide.stop();
                    if (jump) rail.contentX = rail.centreFor(root.cur);
                    else      rail.glideTo(root.cur);
                }
                function glideTo(i) {
                    glide.stop();
                    glide.from = rail.contentX;
                    glide.to = rail.centreFor(i);
                    glide.start();
                }
                NumberAnimation {
                    id: glide; target: rail; property: "contentX"
                    duration: Tok.mSlow; easing.type: Easing.OutCubic
                }

                // Demand-driven velocity tracker (0 idle CPU vs continuous FrameAnimation!)
                readonly property bool userMoving: rail.moving
                property real _prevX: 0
                property real _prevT: 0
                onContentXChanged: {
                    var now = Date.now();
                    var dt = Math.max(8, now - rail._prevT) / 1000;
                    var dx = rail.contentX - rail._prevX;
                    rail._prevX = rail.contentX; rail._prevT = now;
                    var v = dx / dt;
                    if (Math.abs(v) < 20000) life.vel = life.vel * 0.65 + v * 0.35;
                    if (Math.abs(life.vel) > 8 && !velDecay.running) velDecay.start();
                    if (rail.userMoving) root.cur = rail.nearest();
                }
                onMovementEnded: { root.cur = rail.nearest(); rail.glideTo(root.cur) }

                delegate: Item {
                    id: frame
                    required property int index
                    required property var modelData
                    width: rail.frameW(index)
                    height: rail.height

                    readonly property real n: Math.abs((x + width / 2) - (rail.contentX + rail.width / 2)) / win.railH
                    readonly property real k: Math.min(1, frame.n / 3)
                    readonly property bool focused: index === root.cur
                    readonly property bool starred: root.isFav(modelData.path)
                    readonly property bool isCurrent: modelData.path === root.active
                    readonly property real sc: 1 - 0.36 * Math.pow(frame.k, 0.60)
                    readonly property real op: 1 - 0.55 * Math.pow(frame.k, 0.55)
                    readonly property real bob: Math.sin(win.tide + frame.index * 1.3) * (frame.focused ? 2 : 4.2)
                    readonly property real under: frame.focused ? win.sink : 0
                    opacity: root.committing && !frame.focused ? 1 - win.sink : 1

                    Rectangle {
                        id: plate
                        width: parent.width; height: win.railH
                        y: frame.bob + frame.under * win.railH * 0.85
                        transformOrigin: Item.Bottom
                        scale: frame.sc * (1 - 0.06 * frame.under)
                        opacity: frame.op * (1 - 0.6 * frame.under)
                        radius: 14; clip: true
                        color: Tok.sunken
                        border.width: frame.focused ? 2 : 1
                        border.color: frame.focused ? Tok.accent : (fm.containsMouse ? Tok.ink3 : Tok.alpha(Tok.rule, 0.9))
                        Behavior on border.color { ColorAnimation { duration: Tok.mFast } }

                        ClippingRectangle {
                            anchors.fill: parent; anchors.margins: plate.border.width
                            radius: Math.max(0, plate.radius - plate.border.width)
                            color: "transparent"
                            Image {
                                id: still
                                anchors.fill: parent
                                source: root.stillFor(frame.modelData).length ? Tok.fileUrl(root.stillFor(frame.modelData)) : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true; cache: true
                                sourceSize.height: Math.round(win.railH)
                            }
                        }

                        // Motion indicator pill (top-left)
                        Rectangle {
                            visible: frame.modelData.vid
                            anchors { top: parent.top; left: parent.left; margins: 8 }
                            width: 22; height: 22; radius: 11
                            color: Tok.alpha(Tok.bg, 0.78)
                            Sym { anchors.centerIn: parent; text: "play_arrow"; sz: 14; color: Tok.ink }
                        }

                        // Active badge (bottom-left)
                        Rectangle {
                            visible: frame.isCurrent
                            anchors { bottom: parent.bottom; left: parent.left; margins: 8 }
                            height: 20; width: actRow.implicitWidth + 12; radius: 10
                            color: Tok.alpha(Tok.accent, 0.92)
                            Row {
                                id: actRow; anchors.centerIn: parent; spacing: 3
                                Sym { anchors.verticalCenter: parent.verticalCenter; text: "check_circle"; sz: 12; color: Tok.accentInk }
                                IndText { anchors.verticalCenter: parent.verticalCenter; text: "Active"; sz: 10; font.weight: Font.DemiBold; color: Tok.accentInk }
                            }
                        }

                        // Favourite star toggle pill (top-right, shown when starred or hovered/focused)
                        Rectangle {
                            visible: frame.starred || fm.containsMouse || frame.focused
                            anchors { top: parent.top; right: parent.right; margins: 8 }
                            width: 24; height: 24; radius: 12
                            color: frame.starred ? Tok.alpha(Tok.warn, 0.92) : Tok.alpha(Tok.bg, 0.72)
                            Sym { anchors.centerIn: parent; text: "star"; sz: 14; color: frame.starred ? "#1b1400" : Tok.ink2 }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: (m) => { m.accepted = true; root.toggleFav(frame.modelData.path) }
                            }
                        }

                        MouseArea {
                            id: fm
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; z: -1
                            onClicked: frame.focused ? root.apply() : root.goto(frame.index)
                        }
                    }

                    // Water reflection (lightweight 84px decode!)
                    Item {
                        id: refl
                        readonly property real w: plate.width * plate.scale
                        readonly property real h: win.railH * plate.scale
                        x: (parent.width - w) / 2
                        y: win.railH - frame.bob * 0.5
                        width: w; height: Math.min(win.reflH, h)
                        clip: true
                        opacity: 0.40 * frame.op * (1 - frame.under)
                        ClippingRectangle {
                            width: refl.w; height: refl.h
                            radius: plate.radius * plate.scale; color: "transparent"
                            Image {
                                anchors.fill: parent
                                source: still.source
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true; cache: true
                                sourceSize.height: 84
                                transform: Scale { origin.y: refl.h / 2; yScale: -1 }
                            }
                        }
                        Repeater {
                            model: 5
                            Rectangle {
                                required property int index
                                readonly property real step: win.reflH / 5
                                x: Math.sin(win.tide * 2 + index) * 5 - 5
                                width: refl.w + 10; height: 1.5 + index * 0.5
                                y: (index * step + (win.tide / (Math.PI * 2)) * step * 3) % win.reflH
                                color: Tok.alpha(win.deep, 0.75)
                            }
                        }
                    }
                }
            }

            // ---- GALLERY GRID OVERLAY (Lazy-loaded only when viewMode === "grid") ----
            Loader {
                id: gridLoader
                active: root.viewMode === "grid" && !root.committing
                anchors {
                    top: head.bottom; topMargin: 14
                    left: parent.left; leftMargin: Tok.s6
                    right: parent.right; rightMargin: Tok.s6
                    bottom: parent.bottom; bottomMargin: 100
                }
                z: 10
                sourceComponent: Rectangle {
                    radius: 22
                    color: Tok.alpha(Tok.bg, Tok.light ? 0.84 : 0.80)
                    border.width: 1; border.color: Tok.rule
                    clip: true

                    GridView {
                        id: gridView
                        anchors { fill: parent; margins: 16 }
                        clip: true
                        cacheBuffer: 400
                        readonly property int cols: Math.max(2, Math.min(5, Math.floor(width / 290)))
                        cellWidth: Math.floor(width / cols)
                        cellHeight: Math.round(cellWidth * 0.68) + 46
                        model: root.shown
                        currentIndex: root.cur
                        onCurrentIndexChanged: if (currentIndex >= 0 && currentIndex !== root.cur) root.cur = currentIndex

                        Connections {
                            target: root
                            function onCurChanged() {
                                if (gridView.currentIndex !== root.cur) {
                                    gridView.currentIndex = root.cur;
                                    gridView.positionViewAtIndex(root.cur, GridView.Contain);
                                }
                            }
                        }

                        delegate: Item {
                            id: gCell
                            required property int index
                            required property var modelData
                            width: gridView.cellWidth
                            height: gridView.cellHeight
                            readonly property bool focused: index === root.cur
                            readonly property bool starred: root.isFav(modelData.path)
                            readonly property bool isCurrent: modelData.path === root.active

                            Rectangle {
                                anchors { fill: parent; margins: 7 }
                                radius: 16
                                color: Tok.surface
                                border.width: gCell.focused ? 2 : 1
                                border.color: gCell.focused ? Tok.accent : (gMa.containsMouse ? Tok.ink3 : Tok.rule)
                                Behavior on border.color { ColorAnimation { duration: Tok.mFast } }

                                ColumnLayout {
                                    anchors { fill: parent; margins: 6 }
                                    spacing: 6

                                    ClippingRectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: 11; color: Tok.sunken
                                        Image {
                                            anchors.fill: parent
                                            source: root.stillFor(gCell.modelData).length ? Tok.fileUrl(root.stillFor(gCell.modelData)) : ""
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true; cache: true
                                            sourceSize.width: 360
                                        }
                                        // Motion badge
                                        Rectangle {
                                            visible: gCell.modelData.vid
                                            anchors { top: parent.top; left: parent.left; margins: 6 }
                                            height: 20; width: mvRow.implicitWidth + 10; radius: 10
                                            color: Tok.alpha(Tok.bg, 0.80)
                                            Row {
                                                id: mvRow; anchors.centerIn: parent; spacing: 2
                                                Sym { anchors.verticalCenter: parent.verticalCenter; text: "play_arrow"; sz: 12; color: Tok.ink }
                                                IndText { visible: gCell.modelData.ms > 0; anchors.verticalCenter: parent.verticalCenter; text: root.clock(gCell.modelData.ms); sz: 10; mono: true; color: Tok.ink }
                                            }
                                        }
                                        // Active badge
                                        Rectangle {
                                            visible: gCell.isCurrent
                                            anchors { bottom: parent.bottom; left: parent.left; margins: 6 }
                                            height: 18; width: 46; radius: 9; color: Tok.alpha(Tok.accent, 0.92)
                                            IndText { anchors.centerIn: parent; text: "Active"; sz: 10; font.weight: Font.DemiBold; color: Tok.accentInk }
                                        }
                                        // Star button
                                        Rectangle {
                                            visible: gCell.starred || gMa.containsMouse || gCell.focused
                                            anchors { top: parent.top; right: parent.right; margins: 6 }
                                            width: 24; height: 24; radius: 12
                                            color: gCell.starred ? Tok.alpha(Tok.warn, 0.92) : Tok.alpha(Tok.bg, 0.76)
                                            Sym { anchors.centerIn: parent; text: "star"; sz: 14; color: gCell.starred ? "#1b1400" : Tok.ink2 }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: (m) => { m.accepted = true; root.toggleFav(gCell.modelData.path) }
                                            }
                                        }
                                        // Mini swatch strip (bottom-right)
                                        Row {
                                            visible: gCell.modelData.swatches && gCell.modelData.swatches.length > 0
                                            anchors { bottom: parent.bottom; right: parent.right; margins: 6 }
                                            spacing: 3
                                            Repeater {
                                                model: (gCell.modelData.swatches || []).slice(0, 4)
                                                Rectangle {
                                                    required property string modelData
                                                    width: 10; height: 10; radius: 5
                                                    color: modelData
                                                    border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.55)
                                                }
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; Layout.leftMargin: 4; Layout.rightMargin: 4
                                        spacing: 6
                                        IndText {
                                            Layout.fillWidth: true
                                            text: gCell.modelData.name
                                            sz: Tok.tData; font.weight: gCell.focused ? Font.DemiBold : Font.Medium
                                            color: Tok.ink; elide: Text.ElideMiddle
                                        }
                                        IndText {
                                            visible: gCell.modelData.w > 0
                                            text: root.resTag(gCell.modelData) || (gCell.modelData.w + "×" + gCell.modelData.h)
                                            sz: Tok.tLabel; mono: true; color: Tok.ink3
                                        }
                                    }
                                }

                                MouseArea {
                                    id: gMa
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; z: -1
                                    onClicked: root.goto(gCell.index)
                                    onDoubleClicked: { root.goto(gCell.index); root.apply() }
                                }
                            }
                        }
                    }
                }
            }

            // ---- Empty state ----
            Rectangle {
                visible: !root.shown.length
                anchors.centerIn: parent
                width: Math.min(460, empCol.implicitWidth + 48)
                height: empCol.implicitHeight + 36
                radius: 20
                color: Tok.alpha(Tok.surface, 0.94)
                border.width: 1; border.color: Tok.rule
                Column {
                    id: empCol; anchors.centerIn: parent; spacing: 8
                    Sym { anchors.horizontalCenter: parent.horizontalCenter; text: root.filter === "favs" ? "star" : "wallpaper"; sz: 34; color: Tok.ink3 }
                    IndText {
                        anchors.horizontalCenter: parent.horizontalCenter; sz: Tok.tBody; font.weight: Font.DemiBold; color: Tok.ink
                        text: root.papers.length
                              ? (root.query.length ? "Nothing called “" + root.query + "”"
                                : root.filter === "favs" ? "No favourite wallpapers yet"
                                : "No wallpapers match this filter")
                              : "No wallpapers in " + root.wpDir
                    }
                    IndText {
                        anchors.horizontalCenter: parent.horizontalCenter; sz: Tok.tData; color: Tok.ink3
                        text: root.papers.length
                              ? (root.query.length ? "Press Esc to clear search" : "Click ★ on any wallpaper or press Tab to switch filter")
                              : "Press Ctrl+V to import from clipboard, or drop files in your wallpaper folder"
                    }
                }
            }
        }

        // ================= the near water =================
        Item {
            id: sea
            z: 3
            width: win.lw; height: win.lh
            transformOrigin: Item.TopLeft; scale: win.ui
            visible: root.viewMode === "rail" || root.committing
            opacity: win.entered || root.committing ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tok.mSlow; easing.type: Tok.mEase } }
            Shape {
                x: -win.lambda * ((win.tide / (Math.PI * 2) * 3) % 1)
                y: win.waterTop
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: 0; strokeColor: "transparent"
                    fillGradient: LinearGradient {
                        x1: 0; y1: -win.swell * 2; x2: 0; y2: win.seaH + win.surge * win.lh
                        GradientStop { position: 0.0;  color: win.mix(Tok.alpha(win.deep, 0.48), win.crest, win.surge) }
                        GradientStop { position: 0.45; color: win.mix(Tok.alpha(win.deep, 0.85), win.shallow, win.surge) }
                        GradientStop { position: 1.0;  color: win.mix(Tok.alpha(win.deep, 0.96), win.deep, win.surge) }
                    }
                    PathSvg { path: win.wavePath(win.lw + win.lambda * 3, win.lambda, win.swell, win.lh * 2.2, true) }
                }
                ShapePath {
                    strokeWidth: 1.5
                    strokeColor: Tok.alpha(Tok.ink, Tok.light ? 0.28 : 0.20)
                    fillColor: "transparent"; capStyle: ShapePath.RoundCap
                    PathSvg { path: win.wavePath(win.lw + win.lambda * 3, win.lambda, win.swell, 0, false) }
                }
            }
        }

        // ================= sea life & interactive scrubber =================
        Item {
            id: life
            z: 3.5
            width: win.lw; height: win.lh
            transformOrigin: Item.TopLeft; scale: win.ui
            visible: root.viewMode === "rail" || root.committing
            opacity: win.entered || root.committing ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tok.mSlow; easing.type: Tok.mEase } }

            readonly property bool alive: root.showing && root.viewMode === "rail" && !Tok.reducedMotion
            readonly property color foam: Qt.rgba(1, 1, 1, Tok.light ? 0.95 : 0.85)
            readonly property color spray: Tok.light ? Tok.alpha(Tok.accent, 0.7) : life.foam
            function waveY(x) {
                var off = -win.lambda * ((win.tide / (Math.PI * 2) * 3) % 1);
                return win.waterTop - win.swell * Math.sin(2 * Math.PI * (x - off) / win.lambda);
            }

            property real vel: 0
            Timer {
                id: velDecay; interval: 32; repeat: true
                onTriggered: {
                    life.vel *= 0.82;
                    if (Math.abs(life.vel) < 6) { life.vel = 0; stop() }
                }
            }

            property real sp: 1
            property real splashW: win.railH * 16 / 9
            property int dir: 1
            NumberAnimation { id: splashAnim; target: life; property: "sp"; from: 0; to: 1; duration: 680 }
            function moved(d) {
                life.dir = d;
                if (!life.alive) return;
                life.splashW = rail.frameW(root.cur);
                splashAnim.restart();
            }

            // Ambient light shafts, crest glints, rising bubbles (trimmed counts for crisp GPU budget)
            Item {
                anchors.fill: parent
                visible: life.alive
                opacity: root.committing ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Tok.mBase } }

                Item {
                    y: win.waterTop; width: parent.width; height: Math.max(0, win.lh - win.waterTop); clip: true
                    Repeater {
                        model: 5
                        Rectangle {
                            required property int index
                            readonly property real seed: (index * 0.618034 + 0.2) % 1
                            x: win.lw * (index + 0.5) / 5 + Math.sin(win.tide + index * 1.7) * 28 - width / 2
                            y: -12; width: 34 + seed * 52; height: win.seaH * 1.3; radius: width / 2
                            transformOrigin: Item.Top
                            rotation: 16 + Math.sin(win.tide * 0.5 + index) * 4
                            opacity: 0.25 + 0.75 * Math.pow(0.5 + 0.5 * Math.sin(win.tide * 1.5 + index * 2.3), 2)
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, Tok.light ? 0.14 : 0.06) }
                                GradientStop { position: 1.0; color: "transparent" }
                            }
                        }
                    }
                }

                Repeater {
                    model: 10
                    Item {
                        required property int index
                        readonly property real seed: (index * 0.754877 + 0.31) % 1
                        readonly property real px: win.lw * (index + seed) / 10
                        readonly property real tw: Math.pow(Math.max(0, Math.sin(win.tide * (2 + seed * 2) + index * 2.1)), 6)
                        x: px - 5; y: life.waveY(px) - 5; width: 10; height: 10
                        opacity: tw; scale: 0.4 + tw * 0.8
                        Rectangle { anchors.centerIn: parent; width: 10; height: 1.5; radius: 1; color: life.foam }
                        Rectangle { anchors.centerIn: parent; width: 1.5; height: 10; radius: 1; color: life.foam }
                    }
                }

                Repeater {
                    model: 8
                    Item {
                        id: bub
                        required property int index
                        readonly property real seed: (index * 0.381966 + 0.13) % 1
                        readonly property real r: 2.5 + seed * 4.5
                        property real t: 0
                        NumberAnimation on t { from: 0; to: 1; loops: Animation.Infinite; duration: 4500 + bub.seed * 4200; running: life.alive }
                        readonly property real p: (bub.t + bub.seed * 1.7) % 1
                        x: win.lw * ((bub.index * 0.618034 + 0.05) % 1) + Math.sin(bub.p * Math.PI * 4 + bub.index) * 8 - bub.r
                        y: win.lh + 10 - bub.p * (win.lh + 10 - (win.waterTop + 8)) - bub.r
                        width: bub.r * 2; height: bub.r * 2
                        opacity: 0.7 * Math.min(1, bub.p * 4) * (bub.p > 0.93 ? (1 - bub.p) / 0.07 : 1)
                        Rectangle {
                            anchors.fill: parent; radius: width / 2
                            color: Qt.rgba(1, 1, 1, 0.07)
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, Tok.light ? 0.7 : 0.4)
                        }
                    }
                }
            }

            // Wake streaks off moving frames
            Repeater {
                model: life.alive && Math.abs(life.vel) > 10 ? root.shown.length : 0
                Item {
                    id: wake
                    required property int index
                    readonly property real w: rail.frameW(wake.index)
                    readonly property real cx: (rail.offs[wake.index] || 0) + wake.w / 2 - rail.contentX
                    readonly property real n: Math.abs(wake.cx - rail.width / 2) / win.railH
                    readonly property real sc: 1 - 0.36 * Math.pow(Math.min(1, wake.n / 3), 0.60)
                    readonly property real speed: Math.min(1, Math.abs(life.vel) / 1600)
                    readonly property int side: life.vel > 0 ? 1 : -1
                    visible: wake.speed > 0.03 && wake.cx > -wake.w && wake.cx < win.lw + wake.w && !root.committing
                    x: wake.cx + wake.side * wake.w * wake.sc / 2
                    y: life.waveY(wake.x)
                    Repeater {
                        model: 2
                        Rectangle {
                            required property int index
                            width: (52 + index * 34) * wake.speed
                            height: 2 - index * 0.5; radius: 1
                            x: wake.side > 0 ? index * 4 : -width - index * 4
                            y: -1 + index * 5
                            opacity: 0.85 - index * 0.25
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: wake.side > 0 ? life.spray : "transparent" }
                                GradientStop { position: 1.0; color: wake.side > 0 ? "transparent" : life.spray }
                            }
                        }
                    }
                }
            }

            // Splash rings on step
            Item {
                anchors.fill: parent
                visible: life.sp < 1 && !root.committing
                Repeater {
                    model: 2
                    Shape {
                        id: ring; required property int index
                        readonly property real lin: Math.max(0, Math.min(1, (life.sp - index * 0.18) / (1 - index * 0.18)))
                        readonly property real q: 1 - Math.pow(1 - lin, 3)
                        readonly property real rx: life.splashW * (0.5 + q * (0.3 + index * 0.18))
                        readonly property real ry: 5 + q * 11
                        x: win.lw / 2; y: win.waterTop + 3
                        opacity: (1 - lin) * (index === 0 ? 0.85 : 0.55)
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeWidth: 2 - ring.index * 0.6; strokeColor: life.spray; fillColor: "transparent"
                            PathSvg { path: "M " + (-ring.rx) + " 0 A " + ring.rx + " " + ring.ry + " 0 1 0 " + ring.rx + " 0 A " + ring.rx + " " + ring.ry + " 0 1 0 " + (-ring.rx) + " 0" }
                        }
                    }
                }
            }

            // ---- Interactive Pebble Scrubber + Swimming Fish ----
            Item {
                id: lane
                readonly property real y0: win.lh - 114
                readonly property real x0: Tok.s8 + 20
                readonly property real x1: win.lw - Tok.s8 - 20
                readonly property int n: root.shown.length
                function at(i) { return lane.x0 + (lane.x1 - lane.x0) * i / Math.max(1, lane.n - 1) }
                function scrubTo(mx) {
                    if (lane.n < 2) return;
                    var frac = Math.max(0, Math.min(1, (mx - lane.x0) / Math.max(1, lane.x1 - lane.x0)));
                    var idx = Math.round(frac * (lane.n - 1));
                    if (idx !== root.cur) root.goto(idx);
                }
                width: parent.width; height: parent.height
                opacity: root.committing || lane.n < 2 ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Tok.mBase } }

                Rectangle { x: lane.x0; width: lane.x1 - lane.x0; y: lane.y0 + 13; height: 2; radius: 1; color: Tok.alpha(Tok.ink, 0.12) }
                Repeater {
                    model: lane.n <= 90 ? lane.n : 0
                    Rectangle {
                        required property int index
                        readonly property bool on: index === root.cur
                        width: on ? 9 : 5; height: width; radius: width / 2
                        x: lane.at(index) - width / 2; y: lane.y0 + 14 - height / 2
                        color: on ? Tok.accent : Tok.alpha(Tok.ink, 0.30)
                        Behavior on width { NumberAnimation { duration: Tok.mFast } }
                    }
                }
                // Click or drag anywhere along the scrubber track to swim directly to a wallpaper
                MouseArea {
                    x: lane.x0 - 16; y: lane.y0 - 8; width: (lane.x1 - lane.x0) + 32; height: 36
                    cursorShape: Qt.PointingHandCursor
                    onPressed: (m) => lane.scrubTo(x + m.x)
                    onPositionChanged: (m) => { if (pressed) lane.scrubTo(x + m.x) }
                }

                Item {
                    id: fish
                    readonly property real target: lane.at(root.cur)
                    readonly property bool swimming: Math.abs(fish.x - fish.target) > 1.5
                    x: fish.target
                    y: lane.y0 + Math.sin(win.tide * 2) * 2.2
                    Behavior on x { enabled: !Tok.reducedMotion; SpringAnimation { spring: 2.5; damping: 0.32; epsilon: 0.25 } }
                    property real flip: life.dir
                    Behavior on flip { NumberAnimation { duration: 180; easing.type: Easing.InOutQuad } }
                    transform: Scale { xScale: fish.flip * 1.35; yScale: 1.35 }
                    rotation: fish.swimming ? Math.max(-12, Math.min(12, (fish.target - fish.x) * 0.15 * fish.flip)) : 0
                    Behavior on rotation { NumberAnimation { duration: 140 } }

                    Shape {
                        preferredRendererType: Shape.CurveRenderer
                        transform: Rotation {
                            origin.x: -6; origin.y: 0
                            angle: Tok.reducedMotion ? 0 : Math.sin(win.tide * (fish.swimming ? 22 : 7)) * (fish.swimming ? 26 : 12)
                        }
                        ShapePath { strokeWidth: 0; strokeColor: "transparent"; fillColor: Qt.darker(Tok.accent, 1.15); PathSvg { path: "M -5 0 L -15 -7 Q -12 0 -15 7 Z" } }
                    }
                    Shape {
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath { strokeWidth: 1; strokeColor: Qt.lighter(Tok.accent, 1.35); fillColor: Tok.accent; PathSvg { path: "M 12 0 Q 7 -8 -6 -4 Q -9 0 -6 4 Q 7 8 12 0 Z" } }
                        ShapePath { strokeWidth: 0; strokeColor: "transparent"; fillColor: Qt.darker(Tok.accent, 1.15); PathSvg { path: "M 2 -5 Q -1 -10 -4 -4 Z" } }
                    }
                    Rectangle { x: 5; y: -2.6; width: 2.6; height: 2.6; radius: 1.3; color: Tok.bg }
                }
            }
        }

        // ================= Floating Tok v2 Bottom Inspector HUD =================
        Item {
            id: readout
            z: 5
            width: win.lw; height: win.lh
            transformOrigin: Item.TopLeft; scale: win.ui
            opacity: chrome.opacity

            // ---- Apply Target Popover (above Apply split button) ----
            Rectangle {
                visible: root.showApplyMenu && root.item !== null
                anchors { right: hudBar.right; bottom: hudBar.top; bottomMargin: 10 }
                z: 40
                width: 244; height: atCol.implicitHeight + 16
                radius: 16
                color: Tok.alpha(Tok.surface, 0.97)
                border.width: 1; border.color: Tok.rule
                Column {
                    id: atCol
                    anchors { fill: parent; margins: 8 }
                    spacing: 2
                    IndText { leftPadding: 8; topPadding: 2; bottomPadding: 4; text: "Apply wallpaper to…"; sz: Tok.tLabel; font.weight: Font.DemiBold; color: Tok.ink3 }
                    Repeater {
                        model: {
                            var base = [
                                { id: "both",    icon: "wallpaper",   label: "Desktop & Lock Screen", sub: "Default" },
                                { id: "desktop", icon: "desktop_windows", label: "Desktop only",      sub: "" },
                                { id: "lock",    icon: "lock",        label: "Lock Screen only",      sub: (root.item && root.wpLock === root.item.path && root.wpLockOwn) ? "Pinned" : "" },
                                { id: "day",     icon: "light_mode",  label: "Set as Day wallpaper",  sub: (root.item && root.wpDay === root.item.path) ? "Active" : "" },
                                { id: "night",   icon: "dark_mode",   label: "Set as Night wallpaper",sub: (root.item && root.wpNight === root.item.path) ? "Active" : "" }
                            ];
                            for (var i = 0; i < root.monitors.length; i++) {
                                var m = root.monitors[i];
                                base.push({ id: "monitor:" + m.name, icon: "monitor", label: "Monitor: " + m.name, sub: m.w + "×" + m.h });
                            }
                            return base;
                        }
                        delegate: Rectangle {
                            required property var modelData
                            width: atCol.width; height: 32; radius: 10
                            color: atMa.containsMouse ? Tok.alpha(Tok.accent, Tok.light ? 0.14 : 0.22) : "transparent"
                            RowLayout {
                                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                spacing: 8
                                Sym { text: modelData.icon; sz: 16; color: atMa.containsMouse ? Tok.accent : Tok.ink2 }
                                IndText { Layout.fillWidth: true; text: modelData.label; sz: Tok.tData; color: Tok.ink }
                                IndText { visible: modelData.sub.length > 0; text: modelData.sub; sz: Tok.tLabel; mono: true; color: Tok.accent }
                            }
                            MouseArea {
                                id: atMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.applyTarget(modelData.id)
                            }
                        }
                    }
                }
            }

            // ---- More Actions Popover (anchored directly above the ··· button) ----
            Rectangle {
                id: morePop
                visible: root.showMoreMenu && root.item !== null
                x: {
                    var _v = visible;
                    var _w = hudBar.width;
                    var pt = moreBtn.mapToItem(readout, moreBtn.width / 2, 0);
                    return Math.max(hudBar.x, Math.min(hudBar.x + hudBar.width - width, pt.x - width / 2));
                }
                anchors { bottom: hudBar.top; bottomMargin: 10 }
                z: 40
                width: 214; height: mrCol.implicitHeight + 16
                radius: 16
                color: Tok.alpha(Tok.surface, 0.97)
                border.width: 1; border.color: Tok.rule
                Column {
                    id: mrCol
                    anchors { fill: parent; margins: 8 }
                    spacing: 2
                    Rectangle {
                        width: mrCol.width; height: 32; radius: 10
                        color: rvMa.containsMouse ? Tok.alpha(Tok.ink, 0.08) : "transparent"
                        Row { anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter } spacing: 8
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: "folder_open"; sz: 16; color: Tok.ink2 }
                            IndText { anchors.verticalCenter: parent.verticalCenter; text: "Reveal in sea-files"; sz: Tok.tData; color: Tok.ink }
                        }
                        MouseArea { id: rvMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.revealInFiles(false) }
                    }
                    Rectangle {
                        width: mrCol.width; height: 32; radius: 10
                        color: fdMa.containsMouse ? Tok.alpha(Tok.ink, 0.08) : "transparent"
                        Row { anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter } spacing: 8
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: "drive_folder_upload"; sz: 16; color: Tok.ink2 }
                            IndText { anchors.verticalCenter: parent.verticalCenter; text: "Open wallpapers folder"; sz: Tok.tData; color: Tok.ink }
                        }
                        MouseArea { id: fdMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.revealInFiles(true) }
                    }
                    Rectangle { width: mrCol.width; height: 1; color: Tok.rule }
                    Rectangle {
                        width: mrCol.width; height: 32; radius: 10
                        color: root.confirmTrash ? Tok.alpha(Tok.crit, 0.22) : (trMa.containsMouse ? Tok.alpha(Tok.crit, 0.12) : "transparent")
                        Row { anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter } spacing: 8
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: "delete"; sz: 16; color: Tok.crit }
                            IndText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.confirmTrash ? "Click again to Trash" : "Move to Trash"
                                sz: Tok.tData; font.weight: root.confirmTrash ? Font.DemiBold : Font.Normal; color: Tok.crit
                            }
                        }
                        MouseArea { id: trMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.trashCurrent() }
                    }
                }
            }

            // ---- Main Floating Bottom HUD Capsule ----
            Rectangle {
                id: hudBar
                anchors {
                    left: parent.left; leftMargin: Tok.s6
                    right: parent.right; rightMargin: Tok.s6
                    bottom: parent.bottom; bottomMargin: 22
                }
                height: 62
                radius: 20
                color: Tok.alpha(Tok.surface, Tok.light ? 0.94 : 0.90)
                border.width: 1; border.color: Tok.rule

                RowLayout {
                    anchors { fill: parent; leftMargin: 14; rightMargin: 12 }
                    spacing: 12

                    // Index badge (true optical centering + clean baseline alignment)
                    Rectangle {
                        implicitHeight: 38
                        implicitWidth: idxBox.width + 22
                        radius: 13
                        color: Tok.wellFill
                        Item {
                            id: idxBox
                            anchors.centerIn: parent
                            width: idxCur.implicitWidth + 4 + idxTot.implicitWidth
                            height: idxCur.implicitHeight
                            IndText {
                                id: idxCur
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                mono: true; sz: Tok.tPanel; font.weight: Font.Bold; color: Tok.accent
                                text: root.shown.length ? (root.cur + 1 < 10 ? "0" : "") + (root.cur + 1) : "--"
                            }
                            IndText {
                                id: idxTot
                                anchors { left: idxCur.right; leftMargin: 4; baseline: idxCur.baseline }
                                mono: true; sz: Tok.tLabel; color: Tok.ink3
                                text: "/ " + (root.shown.length < 10 ? "0" : "") + root.shown.length
                            }
                        }
                    }

                    // Filename + metadata pills
                    Column {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 3
                        Row {
                            spacing: 6
                            IndText {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, Math.max(180, win.lw * 0.30))
                                sz: Tok.tBody; font.weight: Font.DemiBold; color: Tok.ink
                                text: root.item ? root.item.name : "No wallpaper"
                                elide: Text.ElideMiddle
                            }
                            // Active pill
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: root.item !== null && root.item.path === root.active
                                height: 18; width: 46; radius: 9
                                color: Tok.primaryContainer
                                IndText { anchors.centerIn: parent; text: "Active"; sz: 10; font.weight: Font.DemiBold; color: Tok.containerInk }
                            }
                            // Depth pill
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: root.item !== null && root.item.depth
                                height: 18; width: 48; radius: 9
                                color: Tok.alpha(Tok.ok, Tok.light ? 0.16 : 0.24)
                                IndText { anchors.centerIn: parent; text: "Depth"; sz: 10; font.weight: Font.DemiBold; color: Tok.ok }
                            }
                        }
                        Row {
                            spacing: 8
                            IndText {
                                visible: root.item !== null && root.item.w > 0
                                sz: Tok.tLabel; mono: true; color: Tok.ink3
                                text: root.item ? (root.item.w + "×" + root.item.h + (root.resTag(root.item) ? " · " + root.resTag(root.item) : "")) : ""
                            }
                            IndText {
                                visible: root.item !== null
                                sz: Tok.tLabel; mono: true; color: Tok.ink3
                                text: root.item ? root.human(root.item.bytes) : ""
                            }
                            IndText {
                                visible: root.item !== null && root.item.ms > 0
                                sz: Tok.tLabel; mono: true; color: Tok.accent
                                text: root.item ? ("● " + root.clock(root.item.ms)) : ""
                            }
                        }
                    }

                    // Explicit flex spacer so left info stays tight on left & controls stay tight on right
                    Item { Layout.fillWidth: true }

                    // Live Extracted Palette Swatches pill (click toggles Match colours!)
                    Rectangle {
                        visible: root.item !== null && root.item.swatches && root.item.swatches.length > 0
                        implicitHeight: 34; implicitWidth: swRow.implicitWidth + 18; radius: 17
                        color: root.matchColors ? Tok.wellFill : Tok.alpha(Tok.wellFill, 0.5)
                        border.width: root.matchColors ? 1 : 0
                        border.color: Tok.alpha(Tok.accent, 0.35)
                        Row {
                            id: swRow; anchors.centerIn: parent; spacing: 5
                            Sym { anchors.verticalCenter: parent.verticalCenter; text: "palette"; sz: 14; color: root.matchColors ? Tok.accent : Tok.ink3 }
                            Repeater {
                                model: root.item ? (root.item.swatches || []) : []
                                Rectangle {
                                    required property string modelData
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 14; height: 14; radius: 7
                                    color: modelData
                                    opacity: root.matchColors ? 1.0 : 0.45
                                    border.width: 1; border.color: Tok.alpha(Tok.ink, 0.18)
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.matchColors = !root.matchColors;
                                root.toast(root.matchColors ? "Shell will match these colours on apply" : "Keep current shell colours on apply", "accent");
                            }
                        }
                    }

                    // Quick Action Buttons for Focused Wallpaper
                    Row {
                        spacing: 4
                        visible: root.item !== null

                        // Star Favourite
                        ActionPill {
                            icon: "star"
                            active: root.item !== null && root.isFav(root.item.path)
                            activeCol: Tok.warn
                            onClicked: root.toggleFav()
                        }

                        // Video Play / Stop preview (fixed lowercase "pause" glyph!)
                        ActionPill {
                            visible: root.item !== null && root.item.vid
                            icon: root.wantMotion ? "pause" : "play_arrow"
                            label: root.wantMotion ? "Stop" : "Play"
                            active: root.wantMotion
                            compact: true
                            onClicked: root.togglePlay()
                        }

                        // Video Optimize (calls sea-wallpaper-optimize.py --build)
                        ActionPill {
                            visible: root.item !== null && root.item.vid
                            icon: "bolt"
                            label: root.optimizing ? "…" : "Optimize"
                            busy: root.optimizing
                            active: root.optimizing
                            compact: true
                            onClicked: root.optimizeCurrent()
                        }

                        // Depth Cutout button
                        ActionPill {
                            icon: "layers"
                            active: (root.item !== null && root.item.depth) || root.depthBusy
                            activeCol: (root.item !== null && root.item.depth) ? Tok.ok : Tok.accent
                            busy: root.depthBusy
                            onClicked: root.generateDepth()
                        }

                        // More menu (Reveal in sea-files / Folder / Trash)
                        ActionPill {
                            id: moreBtn
                            icon: "more_horiz"
                            active: root.showMoreMenu
                            onClicked: {
                                var next = !root.showMoreMenu;
                                root.closeMenus();
                                root.showMoreMenu = next;
                            }
                        }
                    }

                    // Split Primary Apply Button (Apply | ▾ Target picker)
                    Rectangle {
                        visible: root.item !== null
                        implicitHeight: 38
                        implicitWidth: applyMain.implicitWidth + 32
                        radius: 19
                        color: Tok.accent
                        clip: true

                        Row {
                            anchors.fill: parent
                            Item {
                                id: applyMain
                                implicitWidth: applyLblRow.implicitWidth + 24
                                height: parent.height
                                Rectangle {
                                    anchors.fill: parent
                                    color: apMainMa.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : "transparent"
                                }
                                Row {
                                    id: applyLblRow; anchors.centerIn: parent; spacing: 6
                                    Sym { anchors.verticalCenter: parent.verticalCenter; text: "check"; sz: 16; color: Tok.accentInk }
                                    IndText { anchors.verticalCenter: parent.verticalCenter; text: "Apply"; sz: Tok.tData; font.weight: Font.DemiBold; color: Tok.accentInk }
                                }
                                MouseArea {
                                    id: apMainMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.apply()
                                }
                            }
                            Rectangle { width: 1; height: 20; anchors.verticalCenter: parent.verticalCenter; color: Tok.alpha(Tok.accentInk, 0.28) }
                            Item {
                                width: 31; height: parent.height
                                Rectangle {
                                    anchors.fill: parent
                                    color: apDropMa.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : "transparent"
                                }
                                Sym { anchors.centerIn: parent; text: "expand_less"; sz: 18; color: Tok.accentInk }
                                MouseArea {
                                    id: apDropMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        var next = !root.showApplyMenu;
                                        root.closeMenus();
                                        root.showApplyMenu = next;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ================= Rising Tide Commit Animation =================
        SequentialAnimation {
            id: insert
            NumberAnimation { target: win; property: "sink";  to: 1; duration: 260; easing.type: Easing.InCubic }
            ScriptAction { script: win.phase = "surge" }
            NumberAnimation { target: win; property: "surge"; to: 1; duration: 460; easing.type: Easing.InOutCubic }
            PauseAnimation { duration: 90 }
            ScriptAction { script: win.phase = "ebb" }
            NumberAnimation { target: win; property: "ebb";   to: 1; duration: 600; easing.type: Easing.OutCubic }
        }

        // ================= Keyboard & Wheel Input =================
        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: (e) => {
                if (root.committing) return;
                var mods = e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier);

                if (e.modifiers & Qt.ControlModifier) {
                    switch (e.key) {
                    case Qt.Key_M: root.matchColors = !root.matchColors; e.accepted = true; return;
                    case Qt.Key_S: root.cycleSort();      e.accepted = true; return;
                    case Qt.Key_V: root.importClipboard(); e.accepted = true; return;
                    case Qt.Key_P: root.togglePlay();     e.accepted = true; return;
                    case Qt.Key_F: root.toggleFav();      e.accepted = true; return;
                    case Qt.Key_G: root.viewMode = (root.viewMode === "rail" ? "grid" : "rail"); e.accepted = true; return;
                    case Qt.Key_R: root.shufflePick();    e.accepted = true; return;
                    }
                }

                var gridStep = (root.viewMode === "grid") ? Math.max(2, Math.min(5, Math.floor((win.lw - 96) / 290))) : 1;
                switch (e.key) {
                case Qt.Key_Escape:
                    if (root.showApplyMenu || root.showMoreMenu || root.showShortcuts) { root.closeMenus(); e.accepted = true; return }
                    if (root.clearQuery()) { e.accepted = true; return }
                    if (root.viewMode === "grid") { root.viewMode = "rail"; e.accepted = true; return }
                    root.leave(); e.accepted = true; return;
                case Qt.Key_Backspace: root.backspace(); e.accepted = true; return;
                case Qt.Key_Left:      root.step(-1); e.accepted = true; return;
                case Qt.Key_Right:     root.step(1);  e.accepted = true; return;
                case Qt.Key_Up:        root.step(-gridStep); e.accepted = true; return;
                case Qt.Key_Down:      root.step(gridStep);  e.accepted = true; return;
                case Qt.Key_Home:      root.goto(0);  e.accepted = true; return;
                case Qt.Key_End:       root.goto(root.shown.length - 1); e.accepted = true; return;
                case Qt.Key_PageUp:    root.step(-5); e.accepted = true; return;
                case Qt.Key_PageDown:  root.step(5);  e.accepted = true; return;
                case Qt.Key_Return:
                case Qt.Key_Enter:     root.apply(); e.accepted = true; return;
                case Qt.Key_Tab:
                case Qt.Key_Backtab:   root.cycleFilter(); e.accepted = true; return;
                case Qt.Key_Space:
                    if (!root.query.length) { root.apply(); e.accepted = true; return }
                    break;
                }
                if (!mods && e.text.length === 1 && e.text.charCodeAt(0) >= 0x20) {
                    root.typed(e.text); e.accepted = true;
                }
            }

            // Wheel steps rail when in Sea Rail mode (Gallery Grid handles its own vertical wheel!)
            MouseArea {
                anchors.fill: parent
                enabled: root.viewMode === "rail"
                acceptedButtons: Qt.NoButton
                property real acc: 0
                onWheel: (e) => {
                    if (root.committing || root.viewMode !== "rail") return;
                    acc += (e.angleDelta.y !== 0 ? e.angleDelta.y : e.angleDelta.x);
                    while (acc >= 120)  { root.step(-1); acc -= 120 }
                    while (acc <= -120) { root.step(1);  acc += 120 }
                }
            }
        }

        // Clicking backdrop above the rail dismisses popovers first, or closes picker
        MouseArea {
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom }
            anchors.bottomMargin: (win.seaH + win.railH - win.sinkIn) * win.ui
            z: -1
            onClicked: {
                if (root.committing) return;
                if (root.showApplyMenu || root.showMoreMenu || root.showShortcuts) { root.closeMenus(); return }
                root.leave();
            }
        }
    }

    // Track `cur` changes to glide rail, splash water, and update preview
    property int _lastCur: 0
    onCurChanged: {
        var d = root.cur >= root._lastCur ? 1 : -1;
        root._lastCur = root.cur;
        root.confirmTrash = false;
        if (root.showing && root.viewMode === "rail" && !rail.userMoving) {
            rail.glideTo(root.cur);
            life.moved(d);
        }
        preview.request();
    }
}
