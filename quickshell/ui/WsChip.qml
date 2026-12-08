// Workspace chip — outlines taken from production Hyprland / Material bars, not freehand Canvas.
//
// References:
//   end-4 / Illogical Impulse — active capsule grows; radius = full (height/2)
//   Noctalia "regular"         — equal full-radius pills; active filled
//   Noctalia "focus_hint"      — idle = small dots; active = expanded lozenge
//   Material You / M3          — soft rounded square (shape.corner.medium-ish via Tok.r)
//   Caelestia                  — equal cells inside a strip (we approximate with soft + grow)
//
// Geometry is always a Qt Rectangle. No Path/Canvas organic outlines.
import QtQuick

Item {
    id: chip
    property bool foc: false
    property string label: ""
    property string style: "grow"   // grow | pill | circle | soft | hint
    property bool vertical: false
    property bool occupied: true
    property color fillOn: "#5A7A9E"
    property color fillOff: "#00000022"
    property color borderOn: "#FFFFFFAA"
    property color borderOff: "#5A7A9E33"
    property color inkOn: "#FFFFFF"
    property color inkOff: "#888888"
    property string fontFamily: "sans-serif"
    property real rTok: 8
    property bool reducedMotion: false

    signal activated()
    signal altActivated()

    // Normalize legacy sea style ids → proven outlines
    readonly property string kind: {
        var s = "" + chip.style;
        if (s === "pearl" || s === "shell") return "pill";
        if (s === "bubble" || s === "droplet") return "circle";
        if (s === "tide") return "hint";
        if (s === "grow" || s === "pill" || s === "circle" || s === "soft" || s === "hint") return s;
        return "grow";
    }

    readonly property real labelW: labelTxt.implicitWidth + 14
    readonly property bool hintIdle: chip.kind === "hint" && !chip.foc

    // —— sizes from the refs above ——
    // hint idle: Noctalia focus_hint dot (~10px)
    // hint active / circle active: lozenge ≥ 2.2× thickness (Noctalia active_pill_size)
    // pill: equal capsules (Noctalia regular)
    // grow: inactive square-ish, active stretches (end-4)
    // soft: Material rounded rect, slight grow when focused
    width: {
        if (chip.vertical) {
            if (chip.kind === "hint" && !chip.foc) return 12;
            if (chip.kind === "circle") return 26;
            return 24;
        }
        if (chip.hintIdle) return 10;
        if (chip.kind === "hint")
            return Math.max(Math.round(10 * 2.2), labelW);
        if (chip.kind === "circle")
            return chip.foc ? Math.max(38, labelW) : Math.max(24, labelW);
        if (chip.kind === "pill")
            return Math.max(30, labelW);
        if (chip.kind === "soft")
            return chip.foc ? Math.max(34, labelW) : Math.max(26, labelW);
        // grow
        return chip.foc ? Math.max(36, labelW) : Math.max(24, labelW);
    }
    height: {
        if (chip.vertical) {
            if (chip.hintIdle) return 10;
            if (chip.kind === "grow" || chip.kind === "hint")
                return chip.foc ? 36 : 24;
            if (chip.kind === "circle") return 26;
            return 24;
        }
        if (chip.hintIdle) return 10;
        return 24;
    }

    Behavior on width {
        enabled: !chip.reducedMotion
        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
    }
    Behavior on height {
        enabled: !chip.reducedMotion
        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
    }

    Rectangle {
        id: body
        anchors.centerIn: parent
        width: parent.width
        height: parent.height
        // Full-radius capsules for pill / circle / hint (Noctalia + end-4).
        // Soft uses Tok corner (Material). Grow uses Tok on idle, full when active.
        radius: {
            if (chip.kind === "soft") return chip.rTok;
            if (chip.kind === "grow" && !chip.foc) return chip.rTok;
            return height / 2; // capsule / circle / hint / grow-active
        }
        color: chip.foc ? chip.fillOn
             : (chip.hintIdle ? (chip.occupied ? chip.fillOff : Qt.rgba(chip.fillOff.r, chip.fillOff.g, chip.fillOff.b, 0.35))
             : chip.fillOff)
        border.width: chip.hintIdle ? 0 : 1
        border.color: chip.foc ? chip.borderOn : chip.borderOff
        Behavior on color { ColorAnimation { duration: 140 } }
        Behavior on radius {
            enabled: !chip.reducedMotion
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
        }
    }

    Text {
        id: labelTxt
        anchors.centerIn: parent
        visible: !chip.hintIdle
        text: chip.label
        color: chip.foc ? chip.inkOn : chip.inkOff
        font.pixelSize: 12
        font.family: chip.fontFamily
        font.bold: chip.foc
        font.features: ({ "tnum": 1 })
        Behavior on color { ColorAnimation { duration: 140 } }
    }

    MouseArea {
        anchors.fill: parent
        // Hint dots are small — enlarge the hit target a bit
        anchors.margins: chip.hintIdle ? -4 : 0
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: (e) => {
            if (e.button === Qt.RightButton) chip.altActivated();
            else chip.activated();
        }
    }
}
