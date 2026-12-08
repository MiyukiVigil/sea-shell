// sea-shell — Tok v2 Material You × sea-shell Weather dropdown.
import QtQuick

Column {
    id: wx
    property var shellRoot: null
    spacing: 8

    // Back to Bar Shelf / parent drop
    Rectangle {
        visible: !!(shellRoot && shellRoot.popBack !== "")
        width: 28; height: 28; radius: 14
        color: wxBackMa.containsMouse ? Tok.pillBg : Tok.wellFill
        Behavior on color { ColorAnimation { duration: Tok.mFast } }
        Text {
            anchors.centerIn: parent; text: "arrow_back"
            font.family: "Material Symbols Rounded"
            font.variableAxes: ({ "FILL": 0, "wght": 500 })
            font.pixelSize: 17; color: wxBackMa.containsMouse ? Tok.accent : Tok.ink
        }
        MouseArea { id: wxBackMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: if (shellRoot) shellRoot.goBackPop() }
    }

    // ---- Hero coastal weather card ----
    Rectangle {
        width: parent.width; height: 96
        radius: Tok.rPod; color: Tok.primaryContainer; clip: true
        TideWave {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 38; bottomRadius: Tok.rPod
            color1: Tok.alpha(Tok.accent, 0.14); color2: Tok.alpha(Tok.seaTone, 0.10)
            level: 0.46; amp: 3.5; phase: 0.9
        }
        Row {
            anchors { fill: parent; margins: 13 }
            spacing: 12
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 50; height: 50; radius: 18; color: Tok.podFill
                Sym { anchors.centerIn: parent; text: shellRoot ? shellRoot.wxIcon(shellRoot.wxCond) : "cloud"; sz: 28; color: Tok.accent }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 62; spacing: 2
                Text {
                    visible: !!(shellRoot && shellRoot.wxLoc)
                    text: shellRoot ? shellRoot.wxLoc : ""
                    color: Tok.accent; font.pixelSize: 10; font.family: Tok.sans; font.weight: Font.Bold
                }
                Text {
                    text: shellRoot ? (shellRoot.wxTemp || "—") : "—"
                    color: Tok.containerInk; font.pixelSize: 26; font.family: Tok.sans; font.weight: Font.Bold
                    font.features: { "tnum": 1 }
                }
                Text {
                    width: parent.width; text: shellRoot ? shellRoot.wxCond : ""
                    color: Tok.alpha(Tok.containerInk, 0.78); font.pixelSize: 12; font.family: Tok.sans
                    elide: Text.ElideRight
                }
            }
        }
    }

    // ---- 3-column atmospheric metric pods ----
    Row {
        width: parent.width; spacing: 6
        Repeater {
            model: shellRoot ? [
                { i: "thermostat",          l: "Feels",    v: shellRoot.wxFeels },
                { i: "humidity_percentage", l: "Humidity", v: shellRoot.wxHumid },
                { i: "air",                 l: "Wind",     v: shellRoot.wxWind }
            ] : []
            delegate: Rectangle {
                required property var modelData
                width: (parent.width - 12) / 3; height: 64; radius: Tok.rRow; color: Tok.wellFill
                Column {
                    anchors.centerIn: parent; width: parent.width - 10; spacing: 2
                    Sym { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.i; sz: 16; color: Tok.accent }
                    Text {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                        text: modelData.v || "—"; color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Bold
                        font.features: { "tnum": 1 }
                    }
                    Text {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter
                        text: modelData.l; color: Tok.ink3; font.pixelSize: 10; font.family: Tok.sans
                    }
                }
            }
        }
    }

    // ---- Forecast pod ----
    Column {
        visible: !!(shellRoot && shellRoot.wxForecast.length > 0)
        width: parent.width; spacing: 4
        DropSection { text: "Forecast" }
        Rectangle {
            width: parent.width; implicitHeight: fCol.implicitHeight + 10
            radius: Tok.rPod; color: Tok.wellFill
            Column {
                id: fCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                spacing: 4
                Repeater {
                    model: shellRoot ? shellRoot.wxForecast : []
                    delegate: Row {
                        required property var modelData
                        width: parent.width; height: 28; spacing: 8
                        Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.day; color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.DemiBold; width: 44 }
                        Sym { anchors.verticalCenter: parent.verticalCenter; text: shellRoot ? shellRoot.wxIcon(modelData.cond) : "cloud"; sz: 17; color: Tok.accent }
                        Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 144; elide: Text.ElideRight; text: modelData.cond; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.hi; color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Bold; font.features: { "tnum": 1 } }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.lo; color: Tok.ink3; font.pixelSize: 12; font.family: Tok.sans; font.features: { "tnum": 1 } }
                    }
                }
            }
        }
    }

    // ---- Settings footer pill ----
    Rectangle {
        width: parent.width; height: 32; radius: 16
        color: setMa.containsMouse ? Tok.pillBg : Tok.wellFill
        Row {
            anchors.centerIn: parent; spacing: 6
            Sym { anchors.verticalCenter: parent.verticalCenter; text: "location_on"; sz: 15; color: setMa.containsMouse ? Tok.accent : Tok.ink2 }
            Text { anchors.verticalCenter: parent.verticalCenter; text: "Location & units"; color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans; font.weight: Font.Medium }
        }
        MouseArea {
            id: setMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: if (shellRoot) { shellRoot.openPop = ""; shellRoot.openSettings(3) }
        }
    }
}
