// Settings → IdleLock. Built the first time it is opened; see PageLoader in settings.qml.
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    property int tabIdx: 10
    visible: root.tab === 10; Layout.fillWidth: true; spacing: 14

    MacHeaderCard {
        icon: "lock"
        badgeColor: "#5E5CE6"
        title: "Lock Screen"
        description: "Customize your SDDM login screen, idle dim/lock/sleep timeouts, Caffeine mode, and lock screen blur."
    }

    Section { title: "Login screen"; icon: "login" }
    SddmSettings {
        id: loginThemeSettings
        onAuthenticatingChanged: root.authenticationPending = authenticating
        Layout.fillWidth: true; ink: theme.text
        // the live login preview exists only while it can be seen
        previewLive: root.shown && root.tab === 10 && !root.authenticationPending
        onAvatarBrowseRequested: root.pickFile("Choose user picture", "*.png *.jpg *.jpeg *.webp", function(path) {
            loginThemeSettings.setAvatar(path)
        })
        onBrowseRequested: root.pickFile("Choose login background", "*.png *.jpg *.jpeg *.webp *.gif *.mp4 *.webm", function(path) {
            loginThemeSettings.setBackground(path)
        })
    }

    // Segmented horizontal navigation bar for Idle & Lock sub-menus
    MacSegmented {
        value: root.idlSubTab
        model: [
            { i: "timer",    l: "Timeouts",    k: 0 },
            { i: "security", l: "Lock screen", k: 1 }
        ]
        onPicked: (k) => root.idlSubTab = k
    }

    // SUB-TAB 0: Timeouts
    ColumnLayout {
        visible: root.idlSubTab === 0; Layout.fillWidth: true; spacing: 14
        Section { title: "Idle daemon"; icon: "bedtime" }
        ToggleCard {
            icon: root.idleOn ? "bedtime" : "coffee"
            title: root.idleOn ? "Idle daemon running" : "Caffeine mode — idle daemon stopped"
            desc: {
                if (!root.idleOn) return "Screen stays on until you turn hypridle back on";
                var d = root.lockDim >= 60 ? (root.lockDim / 60).toFixed(0) + "m" : root.lockDim + "s";
                var l = (root.lockLock / 60).toFixed(0) + "m";
                var o = (root.lockDpms / 60).toFixed(0) + "m";
                var s = root.lockSuspendEnabled ? " · suspend " + (root.lockSuspend / 60).toFixed(0) + "m" : "";
                return "Dim " + d + " · Lock " + l + " · Screen off " + o + s;
            }
            on: root.idleOn
            onToggled: root.toggleIdle()
        }

        Section { title: "Timeouts"; icon: "timer" }

        // Dim Backlight
        RowLayout { Layout.fillWidth: true; spacing: 10
            Sym { text: "brightness_medium"; sz: 20 }
            Text { text: "Dim display"; color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; Layout.minimumWidth: 100 }
            Item { Layout.fillWidth: true }
            RowLayout { spacing: 6
                Repeater {
                    model: [{l:"15s",v:15},{l:"30s",v:30},{l:"1m",v:60},{l:"2m",v:120},{l:"5m",v:300}]
                    delegate: Chip { required property var modelData; label: modelData.l; on: root.lockDim === modelData.v; onPicked: root.lockDim = modelData.v } }
                Rectangle { implicitWidth: 64; implicitHeight: 30; radius: 15; color: Tok.wellFill
                    border.width: customDimIn.activeFocus ? 1 : 0; border.color: Tok.alpha(Tok.accent, 0.55)
                    TextInput { id: customDimIn; anchors.fill: parent; horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
                        color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; text: root.lockDim.toString(); selectByMouse: true
                        onEditingFinished: { var v = parseInt(text); if(!isNaN(v)) root.lockDim = Math.max(1, v) }
                        Text { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; visible: !customDimIn.activeFocus; text: "s"; color: Tok.ink3; font.pixelSize: 11 } } } }
        }

        // Lock Screen
        RowLayout { Layout.fillWidth: true; spacing: 10
            Sym { text: "lock"; sz: 20 }
            Text { text: "Lock screen"; color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; Layout.minimumWidth: 100 }
            Item { Layout.fillWidth: true }
            RowLayout { spacing: 6
                Repeater {
                    model: [{l:"1m",v:60},{l:"2m",v:120},{l:"5m",v:300},{l:"10m",v:600},{l:"30m",v:1800}]
                    delegate: Chip { required property var modelData; label: modelData.l; on: root.lockLock === modelData.v; onPicked: root.lockLock = modelData.v } }
                Rectangle { implicitWidth: 64; implicitHeight: 30; radius: 15; color: Tok.wellFill
                    border.width: customLckIn.activeFocus ? 1 : 0; border.color: Tok.alpha(Tok.accent, 0.55)
                    TextInput { id: customLckIn; anchors.fill: parent; horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
                        color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; text: Math.round(root.lockLock / 60).toString(); selectByMouse: true
                        onEditingFinished: { var v = parseInt(text); if(!isNaN(v)) root.lockLock = Math.max(1, v * 60) }
                        Text { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; visible: !customLckIn.activeFocus; text: "m"; color: Tok.ink3; font.pixelSize: 11 } } } }
        }

        // Screen Off (DPMS)
        RowLayout { Layout.fillWidth: true; spacing: 10
            Sym { text: "settings_brightness"; sz: 20 }
            Text { text: "Screen off"; color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; Layout.minimumWidth: 100 }
            Item { Layout.fillWidth: true }
            RowLayout { spacing: 6
                Repeater {
                    model: [{l:"1m",v:60},{l:"2m",v:120},{l:"5m",v:300},{l:"10m",v:600},{l:"30m",v:1800}]
                    delegate: Chip { required property var modelData; label: modelData.l; on: root.lockDpms === modelData.v; onPicked: root.lockDpms = modelData.v } }
                Rectangle { implicitWidth: 64; implicitHeight: 30; radius: 15; color: Tok.wellFill
                    border.width: customDpmsIn.activeFocus ? 1 : 0; border.color: Tok.alpha(Tok.accent, 0.55)
                    TextInput { id: customDpmsIn; anchors.fill: parent; horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
                        color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; text: Math.round(root.lockDpms / 60).toString(); selectByMouse: true
                        onEditingFinished: { var v = parseInt(text); if(!isNaN(v)) root.lockDpms = Math.max(1, v * 60) }
                        Text { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; visible: !customDpmsIn.activeFocus; text: "m"; color: Tok.ink3; font.pixelSize: 11 } } } }
        }

        // Suspend
        RowLayout { Layout.fillWidth: true; spacing: 10
            Sym { text: "power"; sz: 20; color: root.lockSuspendEnabled ? Tok.ink2 : Tok.ink3 }
            Text { text: "Suspend system"; color: root.lockSuspendEnabled ? Tok.ink2 : Tok.ink3; font.pixelSize: 12; font.family: Tok.sans; Layout.minimumWidth: 100 }
            Item { Layout.fillWidth: true }
            RowLayout { spacing: 6; visible: root.lockSuspendEnabled
                Repeater {
                    model: [{l:"10m",v:600},{l:"30m",v:1800},{l:"1h",v:3600},{l:"2h",v:7200}]
                    delegate: Chip { required property var modelData; label: modelData.l; on: root.lockSuspend === modelData.v; onPicked: root.lockSuspend = modelData.v } }
                Rectangle { implicitWidth: 64; implicitHeight: 30; radius: 15; color: Tok.wellFill
                    border.width: customSspIn.activeFocus ? 1 : 0; border.color: Tok.alpha(Tok.accent, 0.55)
                    TextInput { id: customSspIn; anchors.fill: parent; horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
                        color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; text: Math.round(root.lockSuspend / 60).toString(); selectByMouse: true
                        onEditingFinished: { var v = parseInt(text); if(!isNaN(v)) root.lockSuspend = Math.max(1, v * 60) }
                        Text { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; visible: !customSspIn.activeFocus; text: "m"; color: Tok.ink3; font.pixelSize: 11 } } } }
            Toggle { on: root.lockSuspendEnabled; onToggled: root.lockSuspendEnabled = !root.lockSuspendEnabled }
        }

        // Laptop Lid Close
        RowLayout { Layout.fillWidth: true; spacing: 10
            Sym { text: "laptop"; sz: 20; color: Tok.ink2 }
            Text { text: "Lid close action"; color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; Layout.minimumWidth: 100 }
            Item { Layout.fillWidth: true }
            Flow { Layout.fillWidth: true; spacing: 6
                Repeater {
                    model: [
                        {l:"Suspend",  v:"suspend",   i:"bedtime"},
                        {l:"Lock",     v:"lock",      i:"lock"},
                        {l:"Screen Off",v:"dpms",     i:"settings_brightness"},
                        {l:"Hibernate",v:"hibernate", i:"save_as"},
                        {l:"Shut down",v:"shutdown",  i:"power_settings_new"},
                        {l:"Ignore",   v:"ignore",    i:"block"}
                    ]
                    delegate: Chip {
                        required property var modelData
                        label: modelData.l; icon: modelData.i
                        on: root.lockLidAction === modelData.v
                        onPicked: {
                            root.lockLidAction = modelData.v;
                            root.saveLockSettings();
                            root.run("pkill -x hypridle; sleep 0.3; hyprctl dispatch \"hl.dsp.exec_cmd('hypridle')\"; hyprctl reload");
                        }
                    }
                }
            }
        }
    }

    // SUB-TAB 1: Style & Wallpaper
    ColumnLayout {
        visible: root.idlSubTab === 1; Layout.fillWidth: true; spacing: 14
        Section { title: "Lock screen"; icon: "lock" }
        ProfileSettings { id: lockProfileEditor; Layout.fillWidth: true; part: "lock"
            onSaved: { if (root.userEditor) root.userEditor.reload() }
            Component.onCompleted: root.lockEditor = lockProfileEditor }
        Section { title: "Lock screen options"; icon: "security" }

        // Grace period
        RowLayout { Layout.fillWidth: true; spacing: 10
            Sym { text: "av_timer"; sz: 20 }
            Text { text: "Grace period"; color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; Layout.minimumWidth: 110 }
            Item { Layout.fillWidth: true }
            RowLayout { spacing: 6
                Repeater {
                    model: [{l:"0s",v:0},{l:"2s",v:2},{l:"5s",v:5},{l:"10s",v:10}]
                    delegate: Chip { required property var modelData; label: modelData.l; on: root.lockGrace === modelData.v; onPicked: root.lockGrace = modelData.v } }
                Rectangle { implicitWidth: 64; implicitHeight: 30; radius: 15; color: Tok.wellFill
                    border.width: customGrcIn.activeFocus ? 1 : 0; border.color: Tok.alpha(Tok.accent, 0.55)
                    TextInput { id: customGrcIn; anchors.fill: parent; horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
                        color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; text: root.lockGrace.toString(); selectByMouse: true
                        onEditingFinished: { var v = parseInt(text); if(!isNaN(v)) root.lockGrace = Math.max(0, v) }
                        Text { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; visible: !customGrcIn.activeFocus; text: "s"; color: Tok.ink3; font.pixelSize: 11 } } } }
        }

        // Hide cursor Toggle
        ToggleCard {
            icon: "navigation"
            title: "Hide cursor on lock"
            on: root.lockHideCursor
            onToggled: root.lockHideCursor = !root.lockHideCursor
        }

        // Ignore empty input Toggle
        ToggleCard {
            icon: "space_bar"
            title: "Ignore empty input"
            on: root.lockIgnoreEmpty
            onToggled: root.lockIgnoreEmpty = !root.lockIgnoreEmpty
        }

        Section { title: "Blur & background"; icon: "wallpaper" }

        // Blur Passes
        RowLayout { Layout.fillWidth: true; spacing: 10
            Sym { text: "blur_on"; sz: 20 }
            Text { text: "Blur passes"; color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; Layout.minimumWidth: 110 }
            Item { Layout.fillWidth: true }
            RowLayout { spacing: 6
                Repeater {
                    model: [{l:"1",v:1},{l:"2",v:2},{l:"3",v:3},{l:"5",v:5},{l:"8",v:8}]
                    delegate: Chip { required property var modelData; label: modelData.l.toString(); on: root.lockBlurPasses === modelData.v; onPicked: root.lockBlurPasses = modelData.v } }
                Rectangle { implicitWidth: 64; implicitHeight: 30; radius: 15; color: Tok.wellFill
                    border.width: customPasIn.activeFocus ? 1 : 0; border.color: Tok.alpha(Tok.accent, 0.55)
                    TextInput { id: customPasIn; anchors.fill: parent; horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
                        color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; text: root.lockBlurPasses.toString(); selectByMouse: true
                        onEditingFinished: { var v = parseInt(text); if(!isNaN(v)) root.lockBlurPasses = Math.max(0, v) } } } }
        }

        // Blur Size
        RowLayout { Layout.fillWidth: true; spacing: 10
            Sym { text: "photo_size_select_large"; sz: 20 }
            Text { text: "Blur size"; color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; Layout.minimumWidth: 110 }
            Item { Layout.fillWidth: true }
            RowLayout { spacing: 6
                Repeater {
                    model: [{l:"2px",v:2},{l:"4px",v:4},{l:"8px",v:8},{l:"12px",v:12},{l:"16px",v:16}]
                    delegate: Chip { required property var modelData; label: modelData.l; on: root.lockBlurSize === modelData.v; onPicked: root.lockBlurSize = modelData.v } }
                Rectangle { implicitWidth: 64; implicitHeight: 30; radius: 15; color: Tok.wellFill
                    border.width: customSzIn.activeFocus ? 1 : 0; border.color: Tok.alpha(Tok.accent, 0.55)
                    TextInput { id: customSzIn; anchors.fill: parent; horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
                        color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; text: root.lockBlurSize.toString(); selectByMouse: true
                        onEditingFinished: { var v = parseInt(text); if(!isNaN(v)) root.lockBlurSize = Math.max(0, v) }
                        Text { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; visible: !customSzIn.activeFocus; text: "px"; color: Tok.ink3; font.pixelSize: 11 } } } }
        }

        // Vibrancy
        RowLayout { Layout.fillWidth: true; spacing: 10
            Sym { text: "vignette"; sz: 20 }
            Text { text: "Vibrancy"; color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans; Layout.minimumWidth: 110 }
            Item { Layout.fillWidth: true }
            RowLayout { spacing: 6
                Repeater {
                    model: [{l:"0%",v:0.0},{l:"25%",v:0.25},{l:"50%",v:0.5},{l:"75%",v:0.75},{l:"100%",v:1.0}]
                    delegate: Chip { required property var modelData; label: modelData.l; on: Math.abs(root.lockVibrancy - modelData.v) < 0.02; onPicked: root.lockVibrancy = modelData.v } }
                Rectangle { implicitWidth: 64; implicitHeight: 30; radius: 15; color: Tok.wellFill
                    border.width: customVibIn.activeFocus ? 1 : 0; border.color: Tok.alpha(Tok.accent, 0.55)
                    TextInput { id: customVibIn; anchors.fill: parent; horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
                        color: Tok.ink; font.pixelSize: 11; font.family: Tok.mono; text: Math.round(root.lockVibrancy * 100).toString(); selectByMouse: true
                        onEditingFinished: { var v = parseFloat(text); if(!isNaN(v)) root.lockVibrancy = Math.max(0, Math.min(100, v)) / 100 }
                        Text { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; visible: !customVibIn.activeFocus; text: "%"; color: Tok.ink3; font.pixelSize: 11 } } } }
        }

        // Wallpaper path text input
        Text { text: "Wallpaper image path"; color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans; Layout.topMargin: 4 }
        RowLayout {
            Layout.fillWidth: true; spacing: 10
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 36; radius: 18
                color: Tok.wellFill
                border.width: bgIn.activeFocus ? 1 : 0
                border.color: Tok.alpha(Tok.accent, 0.55)
                TextInput {
                    id: bgIn
                    anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14
                    verticalAlignment: TextInput.AlignVCenter
                    color: Tok.ink; font.pixelSize: 12; font.family: Tok.sans
                    clip: true; selectByMouse: true; selectionColor: Tok.alpha(Tok.accent, 0.35)
                    text: root.lockBg
                    onTextChanged: root.lockBg = text
                }
            }
            Rectangle {
                implicitWidth: 36; implicitHeight: 36; radius: 18
                color: bgBrowseMa.containsMouse ? Tok.primaryContainer : Tok.wellFill
                Behavior on color { ColorAnimation { duration: Tok.mFast } }
                Sym { anchors.centerIn: parent; text: "folder_open"; sz: 16; color: bgBrowseMa.containsMouse ? Tok.containerInk : Tok.ink2 }
                MouseArea {
                    id: bgBrowseMa
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.pickFile("Select Wallpaper Image", "Images (*.png *.jpg *.jpeg) | *.png;*.jpg;*.jpeg", function(path) {
                            bgIn.text = path;
                        }); } } }
        }
    }

    // Save & Actions Row (always visible at bottom of tab)
    RowLayout {
        Layout.fillWidth: true; spacing: 10; Layout.topMargin: 8
        Rectangle {
            Layout.fillWidth: true; implicitHeight: 38; radius: 19
            color: svLockM.containsMouse ? Tok.accent : Tok.primaryContainer
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            RowLayout {
                anchors.centerIn: parent; spacing: 6
                Sym { text: "save"; sz: 16; color: svLockM.containsMouse ? Tok.accentInk : Tok.containerInk }
                Text { text: "Apply & Restart Daemon"; color: svLockM.containsMouse ? Tok.accentInk : Tok.containerInk; font.pixelSize: 13; font.family: Tok.sans; font.weight: Font.DemiBold }
            }
            MouseArea {
                id: svLockM
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.saveLockSettings();
                    root.run("pkill -x hypridle; sleep 0.3; hyprctl dispatch \"hl.dsp.exec_cmd('hypridle')\"");
                    root.run("notify-send 'sea-shell' 'Lock & Idle settings applied live!'");
                }
            }
        }
        Rectangle {
            implicitWidth: 126; implicitHeight: 38; radius: 19
            color: lkNowM.containsMouse ? Tok.warn : Tok.warnWash
            Behavior on color { ColorAnimation { duration: Tok.mFast } }
            RowLayout {
                anchors.centerIn: parent; spacing: 6
                Sym { text: "lock"; sz: 16; color: lkNowM.containsMouse ? "#ffffff" : Tok.warn }
                Text { text: "Lock Now"; color: lkNowM.containsMouse ? "#ffffff" : Tok.warn; font.pixelSize: 13; font.family: Tok.sans; font.weight: Font.DemiBold }
            }
            MouseArea {
                id: lkNowM
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: { root.run("~/.config/quickshell/sea-shell/sea-lock.sh"); root.closePanel() }
            }
        }
    }
}
