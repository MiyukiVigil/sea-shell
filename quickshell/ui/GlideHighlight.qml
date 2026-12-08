// sea-shell 9.0 — Zero-Jump Gliding Menu & Tab Highlight Pill (Tok v2).
// Works for BOTH vertical menus/lists AND horizontal segmented/tab bars.
// Deterministic imperative Behavior toggling:
//   - First hover (when hidden): disables Behaviors synchronously, stops any animation, and snaps
//     instantly onto the entered item (zero flying from a stale position).
//   - Moving between items while active: glides smoothly in X, Y, width, and height with Tok.mMove.
//   - Generous 110ms exit grace timer: crossing separators or gaps never breaks the glide.
import QtQuick

Rectangle {
    id: hl
    property color fill: Tok.primaryContainer
    property real rad: Tok.rRow
    property int leaveGraceMs: 110
    property int glideMs: Tok.mFast
    property var _target: null
    property bool _shown: false

    x: 0
    width: parent ? parent.width : 0
    y: 0
    height: 32
    radius: rad
    color: fill
    opacity: _shown ? 1 : 0
    visible: opacity > 0.005
    z: -1

    Behavior on x {
        id: xBeh
        enabled: false
        NumberAnimation {
            id: xAnim
            duration: hl.glideMs
            easing.type: Easing.Bezier
            easing.bezierCurve: Tok.mMove
        }
    }
    Behavior on y {
        id: yBeh
        enabled: false
        NumberAnimation {
            id: yAnim
            duration: hl.glideMs
            easing.type: Easing.Bezier
            easing.bezierCurve: Tok.mMove
        }
    }
    Behavior on width {
        id: wBeh
        enabled: false
        NumberAnimation {
            id: wAnim
            duration: hl.glideMs
            easing.type: Easing.Bezier
            easing.bezierCurve: Tok.mMove
        }
    }
    Behavior on height {
        id: hBeh
        enabled: false
        NumberAnimation {
            id: hAnim
            duration: hl.glideMs
            easing.type: Easing.Bezier
            easing.bezierCurve: Tok.mMove
        }
    }
    Behavior on opacity {
        NumberAnimation { duration: Tok.reducedMotion ? 0 : Tok.mFast }
    }

    Timer {
        id: leaveTimer
        interval: hl.leaveGraceMs
        onTriggered: {
            hl._shown = false;
            hl._target = null;
        }
    }

    function track(item) {
        if (!item || !hl.parent) return;
        leaveTimer.stop();
        var pt = item.mapToItem(hl.parent, 0, 0);
        var canGlide = hl._shown && hl._target !== null && hl._target !== item && !Tok.reducedMotion;
        hl._target = item;
        if (!canGlide) {
            xBeh.enabled = false;
            yBeh.enabled = false;
            wBeh.enabled = false;
            hBeh.enabled = false;
            xAnim.stop();
            yAnim.stop();
            wAnim.stop();
            hAnim.stop();
        } else {
            xBeh.enabled = true;
            yBeh.enabled = true;
            wBeh.enabled = true;
            hBeh.enabled = true;
        }
        hl.x = pt.x;
        hl.width = item.width;
        hl.y = pt.y;
        hl.height = item.height;
        hl._shown = true;
    }

    function leave(item) {
        if (item && hl._target !== item) return;
        leaveTimer.restart();
    }

    function reset() {
        leaveTimer.stop();
        xBeh.enabled = false;
        yBeh.enabled = false;
        wBeh.enabled = false;
        hBeh.enabled = false;
        xAnim.stop();
        yAnim.stop();
        wAnim.stop();
        hAnim.stop();
        hl._shown = false;
        hl._target = null;
    }
}
