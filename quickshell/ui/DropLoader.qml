// sea-shell — Lazy dropdown loader that keeps Drop alive briefly after closing
// without creating an activeAsync <-> item.visible binding loop.
import QtQuick
import Quickshell

LazyLoader {
    id: dl
    property bool open: false
    property bool _keep: false
    readonly property Timer _cool: Timer {
        interval: 150
        onTriggered: dl._keep = false
    }
    onOpenChanged: {
        if (open) { _cool.stop(); _keep = true; }
        else _cool.restart();
    }
    activeAsync: dl.open || dl._keep
}
