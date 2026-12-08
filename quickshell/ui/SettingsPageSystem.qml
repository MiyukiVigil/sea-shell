// Settings → General (macOS System Settings hub with drill-down sub-panes).
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: genPage
    property int tabIdx: 8
    visible: root.tab === 8
    Layout.fillWidth: true
    spacing: 14
    Component.onCompleted: attention.refresh()
    onVisibleChanged: if (visible) attention.refresh()

    readonly property string sbState: root.sysInfo.sb_state || "unknown"
    readonly property color sbTone: sbState === "enabled" ? Tok.ok
        : (sbState === "setup" || sbState === "disabled" ? Tok.warn : Tok.ink2)
    readonly property string sbIcon: sbState === "enabled" ? "verified_user"
        : (sbState === "setup" || sbState === "disabled" ? "gpp_maybe" : "shield")

    MacHeaderCard {
        icon: "settings"
        badgeColor: "#8E8E93"
        title: "General"
        description: "Manage your overall setup and preferences for this machine, including system info, Secure Boot status, updates, storage, startup items, date and time, and backups."
    }

    // Only shown when there are actionable attention items
    Section { title: "Needs attention"; icon: "notifications_active"; visible: attention.rows.length > 0 }
    AttentionPanel {
        visible: attention.rows.length > 0
        list: attention
        onOpenTab: tab => root.openTab(tab)
    }

    // Live system & Secure Boot summary right on General
    Section { title: "System Overview"; icon: "computer" }
    MacList {
        // Secure Boot status row (clickable → About / Security & Firmware)
        Item {
            Layout.fillWidth: true
            implicitHeight: 58
            Rectangle {
                anchors.fill: parent
                color: sbRowMa.containsMouse ? Tok.alpha(Tok.ink, 0.04) : "transparent"
                Behavior on color { ColorAnimation { duration: 100 } }
            }
            RowLayout {
                anchors { fill: parent; leftMargin: 16; rightMargin: 14 }
                spacing: 12
                Rectangle {
                    implicitWidth: 32; implicitHeight: 32; radius: 8
                    color: Tok.alpha(genPage.sbTone, 0.14)
                    Layout.alignment: Qt.AlignVCenter
                    Sym { anchors.centerIn: parent; text: genPage.sbIcon; sz: 18; color: genPage.sbTone }
                }
                ColumnLayout {
                    spacing: 2; Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                    Text {
                        text: "Secure Boot"
                        color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; font.weight: 600
                    }
                    Text {
                        text: {
                            var parts = [];
                            if (root.sysInfo.boot_mode) parts.push(root.sysInfo.boot_mode);
                            if (root.sysInfo.tpm) parts.push(root.sysInfo.tpm);
                            if (root.sysInfo.bios) parts.push(root.sysInfo.bios);
                            return parts.length > 0 ? parts.join(" · ") : (root.sysInfo.sb_detail || "Checking firmware…");
                        }
                        color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
                        elide: Text.ElideRight; Layout.fillWidth: true
                    }
                }
                Rectangle {
                    implicitWidth: sbPillRow.implicitWidth + 16; implicitHeight: 24; radius: 12
                    color: Tok.alpha(genPage.sbTone, 0.14)
                    Layout.alignment: Qt.AlignVCenter
                    Row {
                        id: sbPillRow; anchors.centerIn: parent; spacing: 5
                        Rectangle {
                            width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter
                            color: genPage.sbTone
                        }
                        Text {
                            text: root.sysInfo.sb_label || "Checking…"
                            color: genPage.sbTone
                            font.pixelSize: 11; font.family: Tok.sans; font.weight: 600
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
                Sym { text: "chevron_right"; sz: 17; color: Tok.ink3; Layout.alignment: Qt.AlignVCenter }
            }
            MouseArea {
                id: sbRowMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: root.openTab(28)
            }
        }
        MacDivider { insetLeft: 58 }
        MacInfoRow {
            icon: "computer"
            label: "Machine"
            subtitle: (root.sysInfo.os || "Linux") + (root.sysInfo.kernel ? (" · " + root.sysInfo.kernel) : "")
            value: root.sysInfo.model || root.sysInfo.host || "…"
        }
        MacDivider { insetLeft: 58 }
        MacInfoRow {
            icon: "developer_board"
            label: "Processor & Graphics"
            subtitle: {
                var parts = [];
                if (root.sysInfo.gpus && root.sysInfo.gpus.length > 0) parts.push(root.sysInfo.gpus.join(" · "));
                if (root.sysInfo.dgpu_state) parts.push("dGPU: " + root.sysInfo.dgpu_state);
                if (root.sysInfo.scx_ops) parts.push("Scheduler: " + root.sysInfo.scx_ops);
                return parts.length > 0 ? parts.join(" · ") : "Detecting GPU…";
            }
            value: root.sysInfo.cpu || "…"
        }
        MacDivider { insetLeft: 58 }
        MacInfoRow {
            icon: "memory"
            label: "Memory & Uptime"
            subtitle: {
                var parts = [];
                if (root.sysInfo.zram_info) parts.push("zram " + root.sysInfo.zram_info);
                else if (root.sysInfo.swap) parts.push("Swap " + root.sysInfo.swap);
                if (root.sysInfo.fstype) parts.push("Root " + root.sysInfo.fstype);
                if (root.sysInfo.boot_total) parts.push("Boot " + root.sysInfo.boot_total);
                return parts.join(" · ");
            }
            value: (root.sysInfo.ram || "…") + (root.sysInfo.up ? (" · Up " + root.sysInfo.up) : "")
            mono: true
        }
        MacDivider { visible: root.sysInfo.bat_present === "1"; insetLeft: 58 }
        MacInfoRow {
            visible: root.sysInfo.bat_present === "1"
            icon: "battery_full"
            label: "Battery Health"
            subtitle: {
                var parts = [];
                if (root.sysInfo.bat_model) parts.push(root.sysInfo.bat_model);
                if (root.sysInfo.bat_wh) parts.push(root.sysInfo.bat_wh);
                if (root.sysInfo.bat_cycles) parts.push(root.sysInfo.bat_cycles + " cycles");
                return parts.join(" · ");
            }
            value: (root.sysInfo.bat_health_pct ? (root.sysInfo.bat_health_pct + "% health") : "—")
                + (root.sysInfo.bat_power_w ? (" · " + root.sysInfo.bat_power_w) : "")
            valueColor: (parseInt(root.sysInfo.bat_health_pct) || 100) < 70 ? Tok.warn : Tok.ok
            mono: true
        }
    }

    // Installed Kernels & Easy Anti-Cheat (EAC) support right on General
    Section { title: "Installed Kernels"; icon: "terminal"; visible: (root.sysInfo.kernels || []).length > 0 }
    MacList {
        visible: (root.sysInfo.kernels || []).length > 0
        Repeater {
            model: root.sysInfo.kernels || []
            delegate: ColumnLayout {
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: 0
                MacDivider { visible: index > 0; insetLeft: 58 }
                Item {
                    Layout.fillWidth: true
                    implicitHeight: modelData.eac ? 60 : 52
                    RowLayout {
                        anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                        spacing: 12
                        Rectangle {
                            readonly property bool isCachy: !modelData.eac && ((modelData.release || "") + " " + (modelData.pkgbase || "")).toLowerCase().indexOf("cachy") >= 0
                            implicitWidth: 32; implicitHeight: 32; radius: 8
                            color: modelData.eac ? Tok.alpha("#0095D9", 0.12)
                                : (isCachy ? Tok.alpha("#00AA84", 0.12)
                                : (modelData.active ? Tok.accentWash : Tok.sunken))
                            Layout.alignment: Qt.AlignVCenter
                            Image {
                                visible: !!modelData.eac || parent.isCachy
                                anchors.centerIn: parent
                                source: modelData.eac ? Qt.resolvedUrl("brand-eac.png") : Qt.resolvedUrl("brand-cachyos.svg")
                                width: 22; height: 22; fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true
                                sourceSize.width: 44; sourceSize.height: 44
                            }
                            Sym {
                                visible: !modelData.eac && !parent.isCachy
                                anchors.centerIn: parent
                                text: "terminal"
                                sz: 17
                                color: modelData.active ? Tok.accent : Tok.ink2
                            }
                        }
                        ColumnLayout {
                            spacing: 2; Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                            Text {
                                text: modelData.release
                                color: Tok.ink; font.pixelSize: 13; font.family: Tok.mono; font.weight: modelData.active ? 600 : 500
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                            Text {
                                text: modelData.eac
                                    ? "This kernel supports games with Easy Anti-Cheat" + (modelData.pkgbase ? (" · " + modelData.pkgbase) : "")
                                    : ((modelData.pkgbase || "Linux kernel") + (modelData.active ? " · Currently booted" : ""))
                                color: modelData.eac ? Tok.ok : Tok.ink3
                                font.pixelSize: 11; font.family: Tok.sans
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                        }
                        Row {
                            spacing: 6
                            Layout.alignment: Qt.AlignVCenter
                            Rectangle {
                                visible: !!modelData.active
                                implicitWidth: actLbl.implicitWidth + 14; implicitHeight: 22; radius: 11
                                color: Tok.primaryContainer
                                Text {
                                    id: actLbl; anchors.centerIn: parent
                                    text: "Active"
                                    color: Tok.containerInk; font.pixelSize: 10; font.family: Tok.sans; font.weight: 600
                                }
                            }
                            Rectangle {
                                visible: !!modelData.eac
                                implicitWidth: eacRow.implicitWidth + 14; implicitHeight: 22; radius: 11
                                color: Tok.okWash
                                Row {
                                    id: eacRow; anchors.centerIn: parent; spacing: 4
                                    Image {
                                        source: Qt.resolvedUrl("brand-eac.png")
                                        width: 13; height: 13; fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        text: "EAC"
                                        color: Tok.ok; font.pixelSize: 10; font.family: Tok.sans; font.weight: 700
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Primary macOS General drill-down list
    Section { title: "General"; icon: "settings" }
    MacList {
        MacNavRow {
            icon: "info"; badgeColor: "#8E8E93"
            title: "About"
            value: root.sysInfo.host || root.sysInfo.os || ""
            destination: 28
        }
        MacDivider { insetLeft: 58 }
        MacNavRow {
            icon: "system_update_alt"; badgeColor: "#8E8E93"
            title: "Software Update"
            value: "v" + root.seaVersion
            destination: 29
        }
        MacDivider { insetLeft: 58 }
        MacNavRow {
            icon: "hard_drive"; badgeColor: "#8E8E93"
            title: "Storage"
            value: root.diskRootPct >= 0 ? (root.diskRootPct + "% used") : ""
            destination: 19
        }
        MacDivider { insetLeft: 58 }
        MacNavRow {
            icon: "rocket_launch"; badgeColor: "#8E8E93"
            title: "Login Items & Startup"
            value: root.startupApps.length > 0 ? (root.startupApps.filter(function(a) { return a.enabled }).length + " enabled") : ""
            destination: 30
        }
        MacDivider { insetLeft: 58 }
        MacNavRow {
            icon: "schedule"; badgeColor: "#8E8E93"
            title: "Date & Time"
            value: root.dtInfo.timezone || ""
            destination: 31
        }
        MacDivider { insetLeft: 58 }
        MacNavRow {
            icon: "language"; badgeColor: "#8E8E93"
            title: "Language & Region"
            value: root.localeInfo.lang || ""
            destination: 32
        }
    }

    // Maintenance & Recovery group
    Section { title: "Maintenance & Recovery"; icon: "build" }
    MacList {
        MacNavRow {
            icon: "archive"; badgeColor: "#34C759"
            title: "Backup & Restore"
            subtitle: "Snapshots of your sea-shell settings, keybinds, and layouts"
            value: root.bkList.length > 0 ? (root.bkList.length + " saved") : ""
            destination: 33
        }
        MacDivider { insetLeft: 58 }
        MacNavRow {
            icon: "stethoscope"; badgeColor: "#30B0C7"
            title: "Health Check"
            subtitle: "Verify dependencies, Hyprland config, and bar stability"
            destination: 34
        }
        MacDivider { insetLeft: 58 }
        MacNavRow {
            icon: "bolt"; badgeColor: "#FF9500"
            title: "Quick Actions"
            subtitle: "Reload Hyprland, restart bar, welcome tour, export theme"
            destination: 5
        }
    }
}
