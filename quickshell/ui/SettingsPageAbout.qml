// Settings → General → About. Built on demand via PageLoader in settings.qml.
import QtQuick
import QtQuick.Layouts
import Quickshell.Io

ColumnLayout {
    id: aboutPage
    property int tabIdx: 28
    visible: root.tab === 28
    Layout.fillWidth: true
    spacing: 14

    property bool editingHost: false
    property string copiedKind: ""

    readonly property string sbState: root.sysInfo.sb_state || "unknown"
    readonly property color sbTone: sbState === "enabled" ? Tok.ok
        : (sbState === "setup" || sbState === "disabled" ? Tok.warn : Tok.ink2)
    readonly property string sbIcon: sbState === "enabled" ? "verified_user"
        : (sbState === "setup" || sbState === "disabled" ? "gpp_maybe" : "shield")

    Process { id: copyProc }
    Timer { id: copyReset; interval: 2200; onTriggered: aboutPage.copiedKind = "" }

    function copyQuickSpecs() {
        var s = root.sysInfo || ({});
        var lines = [
            "Machine: " + (s.model || s.host || "Linux PC") + (s.chassis ? " (" + s.chassis + ")" : ""),
            "OS: " + (s.os || "Linux") + " · sea-shell v" + root.seaVersion,
            "Kernel: " + (s.kernel || "—") + " (" + (s.arch || "—") + ")" + (s.scx_ops ? " · " + s.scx_ops : ""),
            "CPU: " + (s.cpu || "—") + (s.phys_cores ? " (" + s.phys_cores + "C/" + s.cores + "T)" : (s.cores ? " (" + s.cores + "T)" : "")),
            "GPU: " + ((s.gpus && s.gpus.length > 0) ? s.gpus.join(" / ") : "—") + (s.nvidia_ver ? " · NVIDIA " + s.nvidia_ver : "") + (s.mesa_ver ? " · Mesa " + s.mesa_ver : ""),
            "Memory: " + (s.ram || "—") + (s.zram_info ? " · zram: " + s.zram_info : (s.swap ? " · Swap: " + s.swap : "")),
            "Disk: " + (s.disk || "—") + (s.fstype ? " (" + s.fstype + ")" : ""),
            "Display: " + (s.res || "—"),
            "Compositor: Hyprland " + (s.wm || "") + " (" + (s.session || "wayland") + ")"
        ];
        copyProc.command = ["wl-copy", lines.join("\n")];
        copyProc.running = true;
        aboutPage.copiedKind = "quick";
        copyReset.restart();
    }

    function copyFullReport() {
        var s = root.sysInfo || ({});
        var kList = (s.kernels && s.kernels.length > 0)
            ? s.kernels.map(function(k) { return "`" + k.release + "`" + (k.active ? " **(Active)**" : "") + (k.eac ? " `[EAC]`" : ""); }).join(", ")
            : ("`" + (s.kernel || "—") + "`");
        var nvList = (s.nvmes && s.nvmes.length > 0)
            ? s.nvmes.map(function(n) { return n.model + (n.fw ? " (FW " + n.fw + ")" : "") + (n.temp ? " " + n.temp + "°C" : ""); }).join(", ")
            : "—";
        var lines = [
            "## System Diagnostic Report",
            "",
            "### Machine & Firmware",
            "- **Device**: " + (s.model || s.host || "Linux PC") + (s.chassis ? " (" + s.chassis + ")" : ""),
            "- **Motherboard**: " + (s.board || "—"),
            "- **Firmware / BIOS**: " + (s.bios || "—"),
            "- **Boot**: " + (s.boot_mode || "—") + " · Secure Boot: **" + (s.sb_label || "Unknown") + "** · " + (s.tpm || "TPM N/A") + (s.bootloader ? " · " + s.bootloader : ""),
            "- **Security**: Firewall: " + (s.firewall || "—") + " · Disk Encryption: " + (s.luks || "—") + " · Virtualization: " + (s.virt || "—"),
            "",
            "### Hardware",
            "- **CPU**: " + (s.cpu || "—") + (s.phys_cores ? " (" + s.phys_cores + " cores / " + s.cores + " threads)" : ""),
            "- **Scheduler / Scaling**: `" + (s.scx_ops || "EEVDF") + "` · Driver: `" + (s.cpu_driver || "—") + "` · Governor: `" + (s.governor || "—") + "` · EPP: `" + (s.cpu_epp || "—") + "`",
            "- **GPUs**: " + ((s.gpus && s.gpus.length > 0) ? s.gpus.join(" / ") : "—"),
            "- **Graphics Stack**: " + [s.nvidia_ver ? ("NVIDIA " + s.nvidia_ver) : "", s.mesa_ver ? ("Mesa " + s.mesa_ver) : "", s.vulkan_ver ? ("Vulkan " + s.vulkan_ver) : "", s.dgpu_state ? ("dGPU: " + s.dgpu_state) : "", s.gpu_vram ? ("VRAM: " + s.gpu_vram) : ""].filter(Boolean).join(" · "),
            "- **Memory**: " + (s.ram || "—") + (s.zram_info ? " · zram: " + s.zram_info : ""),
            "- **Storage**: " + (s.disk || "—") + (s.fstype ? " (" + s.fstype + ")" : "") + (nvList !== "—" ? " · NVMe: " + nvList : "")
        ];
        if (s.bat_present === "1") {
            lines.push("- **Battery**: " + (s.bat_model || "Battery") + " · Health: " + (s.bat_health_pct || "—") + "% (" + (s.bat_wh || "—") + ")" + (s.bat_cycles ? " · " + s.bat_cycles + " cycles" : ""));
        }
        lines.push(
            "",
            "### OS, Kernels & Boot",
            "- **OS**: " + (s.os || "Linux") + " · sea-shell v" + root.seaVersion + " · " + (s.shell || "quickshell"),
            "- **Compositor / Display**: Hyprland " + (s.wm || "") + " (" + (s.session || "wayland") + ") · " + (s.res || "—"),
            "- **Installed Kernels**: " + kList,
            "- **Boot Time**: " + (s.boot_total || "—") + (s.boot_breakdown ? " (" + s.boot_breakdown + ")" : ""),
            "- **Packages**: " + (s.pkgs || "—") + " total" + (s.pkgs_native ? " (" + s.pkgs_native + " native, " + (s.pkgs_aur || "0") + " AUR" + (s.pkgs_flatpak ? ", " + s.pkgs_flatpak + " Flatpak" : "") + ")" : "") + (s.pkg_cache ? " · Cache: " + s.pkg_cache : ""),
            "- **System Age**: Installed " + (s.install_date || "—") + " · Last full update " + (s.last_update || "—"),
            "- **Failed Services**: " + (s.failed_units ? ("`" + s.failed_units + "`") : "None")
        );
        copyProc.command = ["wl-copy", lines.join("\n")];
        copyProc.running = true;
        aboutPage.copiedKind = "full";
        copyReset.restart();
    }

    // Centered macOS About This Mac masthead
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: mastCol.implicitHeight + 36
        radius: 11
        color: root.cardFill
        border.width: 1
        border.color: root.cardBorder

        ColumnLayout {
            id: mastCol
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 20; rightMargin: 20 }
            spacing: 6

            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 56; implicitHeight: 56; radius: 14
                color: Tok.accentWash
                border.width: 1; border.color: root.cardBorder
                SeaLogo { anchors.centerIn: parent; size: 34; card: Tok.surface; accent: Tok.accent; highlight: Tok.ink; rim: Tok.accent }
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: root.sysInfo.model || root.sysInfo.host || root.netExtra.hostname || "Linux PC"
                color: Tok.ink; font.pixelSize: 19; font.family: Tok.sans; font.weight: 700
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: (root.sysInfo.os || "Linux") + "  ·  sea-shell v" + root.seaVersion
                color: Tok.ink2; font.pixelSize: 12; font.family: Tok.sans
            }
            // Status pills: Secure Boot + Boot Mode + TPM + sched_ext
            Flow {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 4
                spacing: 6
                Rectangle {
                    implicitWidth: mastSb.implicitWidth + 16; implicitHeight: 24; radius: 12
                    color: Tok.alpha(aboutPage.sbTone, 0.14)
                    border.width: 1; border.color: Tok.alpha(aboutPage.sbTone, 0.35)
                    Row {
                        id: mastSb; anchors.centerIn: parent; spacing: 5
                        Sym { text: aboutPage.sbIcon; sz: 13; color: aboutPage.sbTone; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            text: "Secure Boot: " + (root.sysInfo.sb_label || "…")
                            color: aboutPage.sbTone; font.pixelSize: 11; font.family: Tok.sans; font.weight: 600
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
                Rectangle {
                    visible: !!(root.sysInfo.boot_mode)
                    implicitWidth: mastBm.implicitWidth + 14; implicitHeight: 24; radius: 12
                    color: Tok.sunken; border.width: 1; border.color: root.cardBorder
                    Text {
                        id: mastBm; anchors.centerIn: parent
                        text: root.sysInfo.boot_mode || ""
                        color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans; font.weight: 500
                    }
                }
                Rectangle {
                    visible: !!(root.sysInfo.tpm) && root.sysInfo.tpm !== "Not detected"
                    implicitWidth: mastTpm.implicitWidth + 14; implicitHeight: 24; radius: 12
                    color: Tok.sunken; border.width: 1; border.color: root.cardBorder
                    Text {
                        id: mastTpm; anchors.centerIn: parent
                        text: root.sysInfo.tpm || ""
                        color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans; font.weight: 500
                    }
                }
                Rectangle {
                    visible: root.sysInfo.scx_state === "enabled" && !!(root.sysInfo.scx_ops)
                    implicitWidth: mastScx.implicitWidth + 16; implicitHeight: 24; radius: 12
                    color: Tok.accentWash; border.width: 1; border.color: Tok.alpha(Tok.accent, 0.35)
                    Row {
                        id: mastScx; anchors.centerIn: parent; spacing: 4
                        Sym { text: "speed"; sz: 13; color: Tok.accent; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            text: root.sysInfo.scx_ops || ""
                            color: Tok.accent; font.pixelSize: 11; font.family: Tok.mono; font.weight: 600
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 2
                text: (root.sysInfo.up ? ("Up " + root.sysInfo.up) : "")
                    + (root.sysInfo.install_date ? ("  ·  Installed " + root.sysInfo.install_date) : "")
                visible: !!(root.sysInfo.up)
                color: Tok.ink3; font.pixelSize: 11; font.family: Tok.sans
            }
        }
    }

    Section { title: "Security & Firmware"; icon: "verified_user" }
    MacList {
        MacInfoRow {
            icon: aboutPage.sbIcon
            label: "Secure Boot"
            subtitle: root.sysInfo.sb_detail || ""
            value: root.sysInfo.sb_label || "Checking…"
            valueColor: aboutPage.sbTone
        }
        MacDivider {}
        MacInfoRow { icon: "memory"; label: "Boot Mode"; value: root.sysInfo.boot_mode || "…" }
        MacDivider {}
        MacInfoRow {
            icon: "security"; label: "TPM Module"; value: root.sysInfo.tpm || "…"
            valueColor: (root.sysInfo.tpm && root.sysInfo.tpm.indexOf("2.0") >= 0) ? Tok.ok : Tok.ink2
        }
        MacDivider { visible: !!(root.sysInfo.luks) }
        MacInfoRow {
            visible: !!(root.sysInfo.luks)
            icon: "lock"; label: "Disk Encryption"; value: root.sysInfo.luks || ""
            valueColor: (root.sysInfo.luks && root.sysInfo.luks.indexOf("LUKS") >= 0) ? Tok.ok : Tok.ink2
        }
        MacDivider { visible: !!(root.sysInfo.virt) }
        MacInfoRow {
            visible: !!(root.sysInfo.virt)
            icon: "dns"; label: "Virtualization"; value: root.sysInfo.virt || ""
            valueColor: (root.sysInfo.virt && root.sysInfo.virt.indexOf("KVM") >= 0) ? Tok.ok : Tok.ink2
        }
        MacDivider { visible: !!(root.sysInfo.bios) }
        MacInfoRow { visible: !!(root.sysInfo.bios); icon: "developer_board"; label: "Firmware / BIOS"; value: root.sysInfo.bios || ""; mono: true }
        MacDivider { visible: !!(root.sysInfo.bootloader) }
        MacInfoRow { visible: !!(root.sysInfo.bootloader); icon: "rocket_launch"; label: "Bootloader"; value: root.sysInfo.bootloader || "" }
        MacDivider { visible: !!(root.sysInfo.firewall) }
        MacInfoRow {
            visible: !!(root.sysInfo.firewall)
            icon: "shield"; label: "Firewall"; value: root.sysInfo.firewall || ""
            valueColor: (root.sysInfo.firewall && root.sysInfo.firewall.indexOf("Active") >= 0) ? Tok.ok : Tok.ink2
        }
    }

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
                                anchors.centerIn: parent; text: "terminal"; sz: 17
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
                            spacing: 6; Layout.alignment: Qt.AlignVCenter
                            Rectangle {
                                visible: !!modelData.active
                                implicitWidth: abActLbl.implicitWidth + 14; implicitHeight: 22; radius: 11
                                color: Tok.accentWash; border.width: 1; border.color: Tok.alpha(Tok.accent, 0.4)
                                Text { id: abActLbl; anchors.centerIn: parent; text: "Active"; color: Tok.accent; font.pixelSize: 10; font.family: Tok.sans; font.weight: 600 }
                            }
                            Rectangle {
                                visible: !!modelData.eac
                                implicitWidth: abEacRow.implicitWidth + 14; implicitHeight: 22; radius: 11
                                color: Tok.alpha(Tok.ok, 0.14); border.width: 1; border.color: Tok.alpha(Tok.ok, 0.38)
                                Row {
                                    id: abEacRow; anchors.centerIn: parent; spacing: 4
                                    Image { source: Qt.resolvedUrl("brand-eac.png"); width: 13; height: 13; fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true; anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: "EAC"; color: Tok.ok; font.pixelSize: 10; font.family: Tok.sans; font.weight: 700; anchors.verticalCenter: parent.verticalCenter }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Section { title: "Device"; icon: "computer" }
    MacList {
        Item {
            Layout.fillWidth: true; implicitHeight: 46
            RowLayout {
                anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                spacing: 10
                Text { text: "Name"; color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; Layout.fillWidth: !aboutPage.editingHost; Layout.alignment: Qt.AlignVCenter }
                Text {
                    visible: !aboutPage.editingHost
                    text: root.sysInfo.host || root.netExtra.hostname || "—"
                    color: Tok.ink2; font.pixelSize: 13; font.family: Tok.sans
                    Layout.alignment: Qt.AlignVCenter
                }
                Rectangle {
                    visible: aboutPage.editingHost
                    Layout.fillWidth: true; implicitHeight: 30; radius: 7; Layout.alignment: Qt.AlignVCenter
                    color: Tok.bg; border.width: 1; border.color: hostIn.activeFocus ? Tok.accent : root.cardBorder
                    TextInput {
                        id: hostIn
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        verticalAlignment: TextInput.AlignVCenter
                        color: Tok.ink; font.pixelSize: 13; font.family: Tok.sans; clip: true; selectByMouse: true
                        text: root.sysInfo.host || root.netExtra.hostname || ""
                        onAccepted: { root.setHostname(text.trim()); aboutPage.editingHost = false; }
                    }
                }
                Chip {
                    Layout.alignment: Qt.AlignVCenter
                    label: aboutPage.editingHost ? "Save" : "Rename"
                    on: aboutPage.editingHost
                    onPicked: {
                        if (aboutPage.editingHost) {
                            root.setHostname(hostIn.text.trim());
                            aboutPage.editingHost = false;
                        } else {
                            hostIn.text = root.sysInfo.host || root.netExtra.hostname || "";
                            aboutPage.editingHost = true;
                            hostIn.forceActiveFocus();
                        }
                    }
                }
            }
        }
        MacDivider { visible: !!(root.sysInfo.model) }
        MacInfoRow {
            visible: !!(root.sysInfo.model)
            label: "Model"
            value: (root.sysInfo.model || "") + (root.sysInfo.chassis ? (" · " + root.sysInfo.chassis) : "")
        }
        MacDivider { visible: !!(root.sysInfo.board) }
        MacInfoRow { visible: !!(root.sysInfo.board); label: "Motherboard"; value: root.sysInfo.board || ""; mono: true }
        Text {
            visible: root.sysMsg !== ""
            Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; Layout.bottomMargin: 8; wrapMode: Text.WordWrap
            text: root.sysMsg; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.sans
        }
    }

    Section { title: "Battery Health"; icon: "battery_full"; visible: root.sysInfo.bat_present === "1" }
    MacList {
        visible: root.sysInfo.bat_present === "1"
        MacInfoRow {
            icon: "battery_charging_full"
            label: root.sysInfo.bat_model || "Battery"
            subtitle: [root.sysInfo.bat_tech || "", root.sysInfo.bat_status || "", root.sysInfo.bat_cycles ? (root.sysInfo.bat_cycles + " cycles") : ""].filter(Boolean).join(" · ")
            value: (root.sysInfo.bat_wh || "—") + (root.sysInfo.bat_power_w ? (" · " + root.sysInfo.bat_power_w) : "")
            mono: true
        }
        MacDivider {}
        ColumnLayout {
            Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; Layout.topMargin: 10; Layout.bottomMargin: 12; spacing: 6
            Meter {
                label: "Health"
                pct: parseInt(root.sysInfo.bat_health_pct) || 0
                value: (root.sysInfo.bat_health_pct ? (root.sysInfo.bat_health_pct + "% of design") : "—")
                fill: (parseInt(root.sysInfo.bat_health_pct) || 100) < 70 ? Tok.warn : "#34C759"
            }
        }
    }

    Section { title: "Hardware"; icon: "memory" }
    MacList {
        MacInfoRow {
            icon: "developer_board"; label: "Processor"
            subtitle: {
                var parts = [];
                if (root.sysInfo.phys_cores && root.sysInfo.cores) parts.push(root.sysInfo.phys_cores + " cores · " + root.sysInfo.cores + " threads");
                else if (root.sysInfo.cores) parts.push(root.sysInfo.cores + " threads");
                if (root.sysInfo.cpu_driver) parts.push(root.sysInfo.cpu_driver);
                if (root.sysInfo.governor) parts.push(root.sysInfo.governor);
                if (root.sysInfo.cpu_epp) parts.push("EPP: " + root.sysInfo.cpu_epp);
                return parts.join(" · ");
            }
            value: root.sysInfo.cpu || "…"
        }
        Repeater {
            model: root.sysInfo.gpus || []
            delegate: ColumnLayout {
                required property var modelData
                Layout.fillWidth: true; spacing: 0
                MacDivider {}
                MacInfoRow { icon: "view_in_ar"; label: "Graphics"; value: modelData }
            }
        }
        MacDivider { visible: !!(root.sysInfo.nvidia_ver || root.sysInfo.mesa_ver || root.sysInfo.dgpu_state) }
        MacInfoRow {
            visible: !!(root.sysInfo.nvidia_ver || root.sysInfo.mesa_ver || root.sysInfo.dgpu_state)
            icon: "layers"
            label: "Graphics Stack"
            subtitle: [
                root.sysInfo.nvidia_ver ? ("NVIDIA " + root.sysInfo.nvidia_ver) : "",
                root.sysInfo.mesa_ver ? ("Mesa " + root.sysInfo.mesa_ver) : "",
                root.sysInfo.vulkan_ver ? ("Vulkan " + root.sysInfo.vulkan_ver) : "",
                root.sysInfo.gpu_vram ? ("VRAM " + root.sysInfo.gpu_vram) : ""
            ].filter(Boolean).join(" · ")
            value: root.sysInfo.dgpu_state || "Active"
            valueColor: root.sysInfo.dgpu_awake === "0" ? Tok.ok : Tok.accent
            mono: true
        }
        Repeater {
            model: root.sysInfo.nvmes || []
            delegate: ColumnLayout {
                required property var modelData
                Layout.fillWidth: true; spacing: 0
                MacDivider {}
                MacInfoRow {
                    icon: "hard_drive"
                    label: "NVMe (" + modelData.name + ")"
                    subtitle: modelData.fw ? ("Firmware " + modelData.fw) : ""
                    value: modelData.model + (modelData.temp ? (" · " + modelData.temp + "°C") : "")
                    mono: true
                }
            }
        }
        MacDivider {}
        ColumnLayout {
            Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; Layout.topMargin: 12; Layout.bottomMargin: 12; spacing: 10
            Meter { label: "Memory"; pct: parseInt(root.sysInfo.rampct) || 0; value: root.sysInfo.ram || "…"; fill: Tok.accent }
            Meter {
                visible: !!(root.sysInfo.swap)
                label: "Swap"
                pct: parseInt(root.sysInfo.swappct) || 0
                value: root.sysInfo.swap || ""
                fill: "#AF52DE"
            }
            Meter {
                label: "Startup Disk"
                pct: parseInt(root.sysInfo.diskpct) || 0
                value: root.sysInfo.disk || "…"
                fill: "#34C759"
            }
        }
        MacDivider { visible: !!(root.sysInfo.zram_info) }
        MacInfoRow {
            visible: !!(root.sysInfo.zram_info)
            icon: "compress"
            label: "zram Compression"
            value: root.sysInfo.zram_info || ""
            mono: true
        }
    }

    Section { title: "Performance & Boot"; icon: "speed" }
    MacList {
        MacInfoRow {
            icon: "tune"
            label: "CPU Scheduler"
            subtitle: root.sysInfo.scx_state === "enabled" ? "sched_ext BPF scheduler active" : "Linux kernel default scheduler"
            value: root.sysInfo.scx_ops || "EEVDF"
            valueColor: root.sysInfo.scx_state === "enabled" ? Tok.ok : Tok.ink2
            mono: true
        }
        MacDivider { visible: !!(root.sysInfo.boot_total) }
        MacInfoRow {
            visible: !!(root.sysInfo.boot_total)
            icon: "timer"
            label: "Boot Time"
            subtitle: root.sysInfo.boot_breakdown || ""
            value: root.sysInfo.boot_total || ""
            mono: true
        }
        Repeater {
            model: root.sysInfo.bootBlame || []
            delegate: ColumnLayout {
                required property var modelData
                required property int index
                Layout.fillWidth: true; spacing: 0
                MacDivider { insetLeft: 44 }
                Item {
                    Layout.fillWidth: true; implicitHeight: 32
                    RowLayout {
                        anchors { fill: parent; leftMargin: 44; rightMargin: 16 }
                        spacing: 8
                        Text { text: modelData.unit; color: Tok.ink2; font.pixelSize: 11; font.family: Tok.mono; elide: Text.ElideRight; Layout.fillWidth: true }
                        Text { text: modelData.time; color: Tok.ink3; font.pixelSize: 11; font.family: Tok.mono }
                    }
                }
            }
        }
        MacDivider {}
        MacInfoRow {
            icon: "health_and_safety"
            label: "Systemd Services"
            value: root.sysInfo.failed_units ? root.sysInfo.failed_units : "All healthy"
            valueColor: root.sysInfo.failed_units ? Tok.crit : Tok.ok
            mono: !!(root.sysInfo.failed_units)
        }
    }

    Section { title: "Software"; icon: "info" }
    MacList {
        MacInfoRow { label: "Operating System"; value: root.sysInfo.os || "…" }
        MacDivider {}
        MacInfoRow { label: "Kernel"; value: root.sysInfo.kernel || "…"; mono: true }
        MacDivider {}
        MacInfoRow { label: "Compositor"; value: root.sysInfo.wm ? ("Hyprland " + root.sysInfo.wm) : "Hyprland" }
        MacDivider {}
        MacInfoRow { label: "Session"; value: root.sysInfo.session ? Tok.cap(root.sysInfo.session) : "Wayland" }
        MacDivider {}
        MacInfoRow { label: "Display"; value: root.sysInfo.res || "…"; mono: true }
        MacDivider {}
        MacInfoRow { label: "Shell"; value: root.sysInfo.shell || "…"; mono: true }
        MacDivider { visible: !!(root.sysInfo.user_shell) }
        MacInfoRow { visible: !!(root.sysInfo.user_shell); label: "Login Shell"; value: root.sysInfo.user_shell || ""; mono: true }
        MacDivider { visible: !!(root.sysInfo.audio) }
        MacInfoRow { visible: !!(root.sysInfo.audio); label: "Audio Server"; value: root.sysInfo.audio || "" }
        MacDivider { visible: !!(root.sysInfo.fstype) }
        MacInfoRow { visible: !!(root.sysInfo.fstype); label: "Root Filesystem"; value: root.sysInfo.fstype || ""; mono: true }
        MacDivider {}
        MacInfoRow {
            label: "Packages"
            subtitle: [
                root.sysInfo.pkgs_native ? (root.sysInfo.pkgs_native + " native") : "",
                root.sysInfo.pkgs_aur ? (root.sysInfo.pkgs_aur + " AUR") : "",
                (root.sysInfo.pkgs_flatpak && root.sysInfo.pkgs_flatpak !== "0") ? (root.sysInfo.pkgs_flatpak + " Flatpak") : "",
                root.sysInfo.pkg_cache ? ("Cache " + root.sysInfo.pkg_cache) : ""
            ].filter(Boolean).join(" · ")
            value: root.sysInfo.pkgs ? (root.sysInfo.pkgs + " total") : "…"
            mono: true
        }
        MacDivider { visible: !!(root.sysInfo.install_date || root.sysInfo.last_update) }
        MacInfoRow {
            visible: !!(root.sysInfo.install_date || root.sysInfo.last_update)
            label: "System Age"
            subtitle: root.sysInfo.last_update ? ("Last full update: " + root.sysInfo.last_update) : ""
            value: root.sysInfo.install_date ? ("Installed " + root.sysInfo.install_date) : "—"
            mono: true
        }
        MacDivider {}
        MacInfoRow { label: "Architecture"; value: root.sysInfo.arch || "…"; mono: true }
        MacDivider {}
        MacInfoRow { label: "Load Average"; value: root.sysInfo.load || "…"; mono: true }
    }

    RowLayout {
        Layout.fillWidth: true; Layout.topMargin: 4
        spacing: 8
        Item { Layout.fillWidth: true }
        Chip {
            label: aboutPage.copiedKind === "quick" ? "Copied specs!" : "Copy quick specs"
            icon: aboutPage.copiedKind === "quick" ? "check" : "content_copy"
            on: aboutPage.copiedKind === "quick"
            onPicked: aboutPage.copyQuickSpecs()
        }
        Chip {
            label: aboutPage.copiedKind === "full" ? "Copied report!" : "Copy full report"
            icon: aboutPage.copiedKind === "full" ? "check" : "description"
            on: aboutPage.copiedKind === "full"
            onPicked: aboutPage.copyFullReport()
        }
        Chip { label: "Refresh info"; icon: "refresh"; onPicked: { root.refreshSystemInfo() } }
    }
}
