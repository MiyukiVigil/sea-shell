import QtQuick

QtObject {
    property string path: ""
    property bool blockLoading: false
    property bool watchChanges: false
    signal loaded()
    signal fileChanged()
    signal loadFailed()
    function text() { return ""; }
    function reload() {}
}
