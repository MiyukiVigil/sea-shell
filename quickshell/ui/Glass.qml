// One piece of the shell's glass (see Tok's glass tokens): the bar, a dropdown card, a
// notification, an indicator. Hyprland blurs what is behind; this supplies the tonal tint and sheen.
import QtQuick

Rectangle {
    id: g
    property bool on: true
    // Set sheet: true on large modals / unblurred layers (Dashboard, Power, Launcher, etc.)
    // so they stay crisp & opaque over windows instead of bleeding sharp background text through.
    property bool sheet: false
    property color tint: g.sheet ? Tok.bg : Tok.glassTint
    color: g.on ? (g.sheet ? g.tint : Tok.alpha(g.tint, Tok.glassAlpha)) : "transparent"
    // Borderless in clear glass mode so floating pills/cards never look boxed in
    border.width: g.on && Tok.glassMode !== "clear" ? 1 : 0
    border.color: (!g.sheet && Tok.glassy) ? Tok.glassEdge : Tok.hairline
    Rectangle {
        anchors.fill: parent; anchors.margins: 1
        radius: Math.max(0, g.radius - 1)
        visible: !g.sheet && Tok.glassy && g.on && Tok.glassMode !== "clear"
        gradient: Gradient {
            GradientStop { position: 0.0; color: Tok.glassSheen }
            GradientStop { position: Math.min(0.45, 14 / Math.max(1, g.height)); color: Tok.alpha(Tok.glassSheen, Tok.glassSheen.a * 0.22) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }
}
