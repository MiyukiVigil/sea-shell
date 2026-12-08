import QtQuick

// Tok v2 dropdown section label with optional trailing tonal note/count pill.
Column {
    id: s
    property string text: ""
    property string note: ""
    property bool rule: false
    width: parent ? parent.width : 280
    spacing: 0

    Item { width: 1; height: s.rule ? 6 : 2 }
    Rectangle { visible: s.rule; width: parent.width; height: 1; color: Tok.hairline }
    Item { width: 1; height: s.rule ? 6 : 0 }
    Item {
        width: parent.width; height: 22
        Text {
            anchors.left: parent.left; anchors.leftMargin: 2; anchors.verticalCenter: parent.verticalCenter
            text: s.text; color: Tok.ink3
            font.family: Tok.sans; font.pixelSize: 11; font.weight: Font.DemiBold
        }
        Text {
            anchors.right: parent.right; anchors.rightMargin: 2; anchors.verticalCenter: parent.verticalCenter
            visible: s.note !== ""; text: s.note; color: Tok.ink3
            font.family: Tok.sans; font.pixelSize: 10; font.features: { "tnum": 1 }
        }
    }
}
