import QtQuick
import QtQuick.Layouts

// Material 3 / Tok v2 expressive pill switch — bind `on`, handle `toggled`.
Rectangle {
    id: tg
    property bool on: false
    property bool enabled: true
    signal toggled()
    implicitWidth: 44; implicitHeight: 24; radius: 12
    opacity: enabled ? 1.0 : 0.45
    color: on ? Tok.accent : Tok.track
    Behavior on color { ColorAnimation { duration: Tok.mFast } }

    Rectangle {
        id: knob
        readonly property real kw: tgMa.pressed ? 21 : (tg.on ? 18 : 16)
        readonly property real kh: tg.on ? 18 : 16
        width: kw; height: kh; radius: kh / 2
        anchors.verticalCenter: parent.verticalCenter
        x: tg.on ? tg.width - width - 3 : 4
        color: tg.on ? Tok.accentInk : (Tok.light ? "#ffffff" : Tok.ink2)
        Behavior on x { NumberAnimation { duration: Tok.mFast; easing.type: Easing.OutCubic } }
        Behavior on width { NumberAnimation { duration: Tok.mMicro; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: Tok.mMicro; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: Tok.mFast } }
    }
    MouseArea {
        id: tgMa
        anchors.fill: parent
        enabled: tg.enabled
        cursorShape: tg.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: tg.toggled()
    }
}
