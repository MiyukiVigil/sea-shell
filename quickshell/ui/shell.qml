// sea-shell — fast disk-cached bootstrapper.
//
// Quickshell loads the entry file via its virtual `qs:@/qs/` URL scheme, which Qt's QML
// disk cache refuses to cache ("File has to be a local file"), forcing a full ~2s recompile
// on every launch. Loading ShellMain.qml via a local `file://` URL enables Qt's `.qmlc`
// bytecode cache for ShellMain.qml and every lazy-loaded panel it resolves, cutting warm
// startup from ~2.4s to ~0.7s (and speeding up Settings/Dashboard/Launcher opens too).
import Quickshell
import QtQuick

ShellRoot {
    LazyLoader {
        active: true
        source: "file://" + Quickshell.shellDir + "/ShellMain.qml"
    }
}
