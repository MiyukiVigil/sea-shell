pragma Singleton
import QtQuick

QtObject {
    function env(name) { return ""; }
    function iconPath(name, fallback) { return ""; }
    function execDetached(cmd) {}
}
