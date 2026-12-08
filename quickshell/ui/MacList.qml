import QtQuick
import QtQuick.Layouts

// Zero-gap grouped container for stacked macOS/Material You rows & 1px inset dividers,
// with a shared zero-jump GlideHighlight pill behind interactive rows.
Item {
    id: ml
    default property alias content: inner.data
    property alias spacing: inner.spacing
    readonly property bool edgeToEdge: true
    readonly property bool compactCard: true
    readonly property var _glide: mlGlide

    Layout.fillWidth: true
    Layout.leftMargin: 0
    Layout.rightMargin: 0
    Layout.topMargin: -8
    implicitWidth: inner.implicitWidth
    implicitHeight: inner.implicitHeight
    onVisibleChanged: if (!visible) mlGlide.reset()

    GlideHighlight {
        id: mlGlide
        fill: root.rowHover
        rad: Tok.rRow
        z: 0
    }

    ColumnLayout {
        id: inner
        anchors { left: parent.left; right: parent.right; top: parent.top }
        spacing: 0
        z: 1
    }
}
