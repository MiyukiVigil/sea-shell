#!/usr/bin/env bash
# sea-shell — fast system overview for Settings → General & About.
# Prints `key=value` lines. Slow static probes (lspci, pacman, systemd-analyze,
# bootctl, du, nvidia-smi) run in parallel and are cached for 5 minutes so
# opening Settings → General renders almost instantaneously (<60ms warm).

CACHE="/tmp/sea-sysinfo-static-${UID}.cache"
CACHE_TTL=300

# ---- Static probes (cached 5 min; built in parallel on miss) ----
cache_fresh=0
if [ -r "$CACHE" ]; then
    now="$(date +%s)"
    mtime="$(stat -c %Y "$CACHE" 2>/dev/null || echo 0)"
    [ $((now - mtime)) -lt "$CACHE_TTL" ] && cache_fresh=1
fi

if [ "$cache_fresh" = "0" ]; then
    tmpd="$(mktemp -d /tmp/sea-sysinfo.XXXXXX)"
    trap 'rm -rf "$tmpd"' EXIT

    # 1. OS, host, kernel, installed kernels, DMI, EFI/SecureBoot, TPM, CPU static
    (
        . /etc/os-release 2>/dev/null
        printf 'os=%s\n'     "${PRETTY_NAME:-Linux}"
        printf 'id=%s\n'     "${ID:-linux}"
        printf 'idlike=%s\n' "${ID_LIKE:-}"
        printf 'host=%s@%s\n' "$USER" "$(cat /etc/hostname 2>/dev/null || hostname 2>/dev/null)"
        running_k="$(uname -r)"
        printf 'kernel=%s\n' "$running_k"
        printf 'arch=%s\n'   "$(uname -m)"

        k_count=0; k_eac_active=0; k_eac_avail=0
        if [ -d /usr/lib/modules ]; then
            for kdir in /usr/lib/modules/*; do
                [ -d "$kdir" ] || continue
                kver="$(basename "$kdir")"
                [ -n "$kver" ] || continue
                [ -e "$kdir/pkgbase" ] || [ -d "$kdir/kernel" ] || [ -e "$kdir/modules.dep" ] || continue
                pkgbase=""
                [ -r "$kdir/pkgbase" ] && pkgbase="$(tr -d '\r\n' < "$kdir/pkgbase" 2>/dev/null)"
                is_act=0; [ "$kver" = "$running_k" ] && is_act=1
                is_eac=0
                if printf '%s %s\n' "$kver" "$pkgbase" | grep -qiE '(^|[-_ ])eac($|[-_ ])'; then
                    is_eac=1; k_eac_avail=1
                    [ "$is_act" = "1" ] && k_eac_active=1
                fi
                printf 'kernel_item=%s|%s|%s|%s\n' "$kver" "$pkgbase" "$is_act" "$is_eac"
                k_count=$((k_count + 1))
            done
        fi
        printf 'kernel_count=%d\nkernel_eac_active=%d\nkernel_eac_avail=%d\n' "$k_count" "$k_eac_active" "$k_eac_avail"
        if [ "$k_eac_avail" = "1" ] && command -v eac-setup >/dev/null 2>&1; then printf 'eac_boot_cmd=1\n'; else printf 'eac_boot_cmd=0\n'; fi

        dmi_read() {
            local v=""
            [ -r "/sys/class/dmi/id/$1" ] && v="$(tr -d '\0' < "/sys/class/dmi/id/$1" 2>/dev/null | sed 's/^[ \t]*//;s/[ \t]*$//')"
            case "$v" in ""|"To be filled by O.E.M."|"Default string"|"System Product Name"|"System manufacturer"|"Not Specified"|"None"|"Base Board Product Name") v="" ;; esac
            printf '%s' "$v"
        }
        vendor="$(dmi_read sys_vendor)"; prod="$(dmi_read product_name)"
        if [ -n "$prod" ]; then
            if [ -n "$vendor" ] && [[ "${prod,,}" != "${vendor,,}"* ]]; then printf 'model=%s %s\n' "$vendor" "$prod"; else printf 'model=%s\n' "$prod"; fi
        elif [ -n "$vendor" ]; then printf 'model=%s\n' "$vendor"; fi
        board_v="$(dmi_read board_vendor)"; board_n="$(dmi_read board_name)"
        if [ -n "$board_n" ]; then
            if [ -n "$board_v" ] && [[ "${board_n,,}" != "${board_v,,}"* ]]; then printf 'board=%s %s\n' "$board_v" "$board_n"; else printf 'board=%s\n' "$board_n"; fi
        elif [ -n "$board_v" ]; then printf 'board=%s\n' "$board_v"; fi
        case "$(dmi_read chassis_type)" in
            3|4|5|6|7|15|16|35|36) printf 'chassis=Desktop\n' ;;
            8|9|10|11|14|31|32)    printf 'chassis=Notebook\n' ;;
            13)                    printf 'chassis=All-in-One\n' ;;
            30)                    printf 'chassis=Tablet\n' ;;
            17|23)                 printf 'chassis=Server\n' ;;
        esac
        bios_v="$(dmi_read bios_vendor)"; bios_ver="$(dmi_read bios_version)"; bios_dt="$(dmi_read bios_date)"
        if [ -n "$bios_v" ] || [ -n "$bios_ver" ]; then
            bios_str="$(printf '%s %s' "$bios_v" "$bios_ver" | sed 's/^ *//;s/ *$//')"
            [ -n "$bios_dt" ] && bios_str="$bios_str ($bios_dt)"
            printf 'bios=%s\n' "$bios_str"
        fi

        if [ -d /sys/firmware/efi ]; then
            fw_bits=""
            [ -r /sys/firmware/efi/fw_platform_size ] && fw_bits="$(cat /sys/firmware/efi/fw_platform_size 2>/dev/null)"
            [ -n "$fw_bits" ] && printf 'boot_mode=UEFI (%s-bit)\n' "$fw_bits" || printf 'boot_mode=UEFI\n'
            sb_val=""; setup_val=""
            for f in /sys/firmware/efi/efivars/SecureBoot-*; do [ -r "$f" ] && sb_val="$(od -An -t u1 -j 4 -N 1 "$f" 2>/dev/null | tr -d ' \n')" && break; done
            for f in /sys/firmware/efi/efivars/SetupMode-*; do [ -r "$f" ] && setup_val="$(od -An -t u1 -j 4 -N 1 "$f" 2>/dev/null | tr -d ' \n')" && break; done
            if [ "$sb_val" = "1" ]; then printf 'sb_state=enabled\nsb_label=Enabled\nsb_detail=UEFI verified boot is active and enforcing\n'
            elif [ "$setup_val" = "1" ]; then printf 'sb_state=setup\nsb_label=Setup Mode\nsb_detail=UEFI is in Setup Mode (custom keys not enrolled)\n'
            elif [ "$sb_val" = "0" ]; then printf 'sb_state=disabled\nsb_label=Disabled\nsb_detail=Bootloader signatures are not enforced\n'
            else printf 'sb_state=unknown\nsb_label=Unknown\nsb_detail=Could not read EFI SecureBoot variable\n'; fi
        else
            printf 'boot_mode=Legacy BIOS\nsb_state=legacy\nsb_label=Not Supported\nsb_detail=System booted in Legacy BIOS mode (requires UEFI)\n'
        fi

        if [ -r /sys/class/tpm/tpm0/tpm_version_major ]; then
            tpm_maj="$(cat /sys/class/tpm/tpm0/tpm_version_major 2>/dev/null)"
            printf 'tpm=TPM %s\n' "$([ "$tpm_maj" = "2" ] && echo "2.0" || ([ "$tpm_maj" = "1" ] && echo "1.2" || echo "$tpm_maj"))"
        elif [ -e /dev/tpmrm0 ]; then printf 'tpm=TPM 2.0\n'
        elif [ -e /dev/tpm0 ]; then printf 'tpm=Present\n'
        else printf 'tpm=Not detected\n'; fi

        if lsblk -no FSTYPE 2>/dev/null | grep -qi 'crypto_LUKS'; then printf 'luks=Encrypted (LUKS)\n'; else printf 'luks=Not encrypted\n'; fi
        virt_parts=()
        [ -e /dev/kvm ] && virt_parts+=("KVM")
        if grep -qE '\bvmx\b' /proc/cpuinfo 2>/dev/null; then virt_parts+=("Intel VT-x")
        elif grep -qE '\bsvm\b' /proc/cpuinfo 2>/dev/null; then virt_parts+=("AMD-V"); fi
        [ -d /sys/kernel/iommu_groups ] && [ -n "$(ls -A /sys/kernel/iommu_groups 2>/dev/null)" ] && virt_parts+=("IOMMU")
        if [ "${#virt_parts[@]}" -gt 0 ]; then
            virt_str="${virt_parts[0]}"
            for ((vi=1; vi<${#virt_parts[@]}; vi++)); do virt_str="$virt_str · ${virt_parts[$vi]}"; done
            printf 'virt=%s\n' "$virt_str"
        else printf 'virt=Not detected\n'; fi

        awk -F: '/model name/{gsub(/^[ \t]+/,"",$2); print "cpu="$2; exit}' /proc/cpuinfo
        printf 'cores=%s\n' "$(nproc 2>/dev/null)"
        phys="$(lscpu 2>/dev/null | awk -F: '/Core\(s\) per socket/{c=$2} /Socket\(s\)/{s=$2} END{if(c+0>0 && s+0>0) print int(c)*int(s)}')"
        [ -n "$phys" ] && printf 'phys_cores=%s\n' "$phys"
        if [ -r /proc/driver/nvidia/version ]; then
            nv_ver="$(awk '/NVRM version:/{for(i=1;i<=NF;i++) if($i~/^[0-9]+\.[0-9]+/){print $i; exit}}' /proc/driver/nvidia/version 2>/dev/null)"
            [ -n "$nv_ver" ] && printf 'nvidia_ver=%s\n' "$nv_ver"
        fi
        fstype="$(findmnt -n -o FSTYPE / 2>/dev/null)"
        [ -n "$fstype" ] && printf 'fstype=%s\n' "$fstype"
        printf 'de=%s\nsession=%s\n' "${XDG_CURRENT_DESKTOP:-Hyprland}" "${XDG_SESSION_TYPE:-wayland}"
        printf 'wm=%s\n' "$(hyprctl version 2>/dev/null | grep -oE 'v?[0-9]+\.[0-9]+\.[0-9]+' | head -1 | tr -d v)"
        printf 'shell=quickshell %s\n' "$(qs --version 2>/dev/null | awk '{print $2}')"
        [ -n "${SHELL:-}" ] && printf 'user_shell=%s\n' "$(basename "$SHELL")"
        audio="$(pactl info 2>/dev/null | awk -F': ' '/Server Name/{print $2; exit}')"
        if [ -n "$audio" ]; then printf 'audio=%s\n' "$audio"
        elif pgrep -x pipewire >/dev/null 2>&1; then printf 'audio=PipeWire\n'; fi
    ) > "$tmpd/01" &

    # 2. Bootloader + GPUs (lspci)
    (
        bootloader=""
        if command -v bootctl >/dev/null 2>&1; then
            bc_prod="$(bootctl status 2>/dev/null | awk -F': ' '/Product:/{print $2; exit}')"
            [ -n "$bc_prod" ] && bootloader="$bc_prod"
        fi
        if [ -z "$bootloader" ]; then
            if [ -d /boot/loader ] || [ -d /efi/loader ]; then bootloader="systemd-boot"
            elif [ -d /boot/grub ] || [ -d /boot/grub2 ]; then bootloader="GRUB"
            elif [ -f /boot/limine.conf ] || [ -f /boot/limine/limine.conf ]; then bootloader="Limine"
            elif [ -d /boot/EFI/refind ]; then bootloader="rEFInd"; fi
        fi
        [ -n "$bootloader" ] && printf 'bootloader=%s\n' "$bootloader"
        lspci 2>/dev/null | awk -F': ' '/VGA compatible controller|3D controller/{
            s=$2;
            if (match(s, /\[[^]]+\]/)) s=substr(s, RSTART+1, RLENGTH-2);
            gsub(/ \(rev [^)]*\)/, "", s);
            print "gpu="s }' | head -2
    ) > "$tmpd/02" &

    # 3. Packages (single pacman -Q pass + -Qm + flatpak + log dates + cache)
    (
        if command -v pacman >/dev/null 2>&1; then
            pq="$(pacman -Q 2>/dev/null)"
            p_tot="$(printf '%s\n' "$pq" | awk 'NF{c++} END{print c+0}')"
            p_aur="$(pacman -Qm 2>/dev/null | awk 'NF{c++} END{print c+0}')"
            p_nat=$((p_tot - p_aur))
            printf 'pkgs=%s\npkgs_native=%s\npkgs_aur=%s\n' "$p_tot" "$p_nat" "$p_aur"
            mesa_v="$(printf '%s\n' "$pq" | awk '$1=="mesa"{sub(/^[0-9]+:/,"",$2); print $2; exit}')"
            [ -n "$mesa_v" ] && printf 'mesa_ver=%s\n' "$mesa_v"
            vk_v="$(printf '%s\n' "$pq" | awk '$1=="vulkan-icd-loader"{sub(/-[0-9.]+$/,"",$2); print $2; exit}')"
            [ -n "$vk_v" ] && printf 'vulkan_ver=%s\n' "$vk_v"
        fi
        if command -v flatpak >/dev/null 2>&1; then
            printf 'pkgs_flatpak=%s\n' "$(flatpak list --app 2>/dev/null | wc -l)"
        fi
        if [ -d /var/cache/pacman/pkg ]; then
            pcache="$(du -sh /var/cache/pacman/pkg 2>/dev/null | awk '{print $1}')"
            [ -n "$pcache" ] && printf 'pkg_cache=%s\n' "$pcache"
        fi
        if [ -r /var/log/pacman.log ]; then
            inst_dt="$(head -1 /var/log/pacman.log 2>/dev/null | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}')"
            [ -n "$inst_dt" ] && printf 'install_date=%s\n' "$inst_dt"
            upd_dt="$(grep 'starting full system upgrade' /var/log/pacman.log 2>/dev/null | tail -1 | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}')"
            [ -n "$upd_dt" ] && printf 'last_update=%s\n' "$upd_dt"
        fi
    ) > "$tmpd/03" &

    # 4. Boot time breakdown + top 5 slowest units
    (
        if command -v systemd-analyze >/dev/null 2>&1; then
            bt_line="$(systemd-analyze time 2>/dev/null | head -1)"
            if [ -n "$bt_line" ]; then
                bt_tot="$(printf '%s' "$bt_line" | sed -nE 's/.*= ([0-9.]+(min )?[0-9.]*m?s).*/\1/p')"
                bt_brk="$(printf '%s' "$bt_line" | sed -E 's/^Startup finished in //; s/ = .*//; s/\+/·/g')"
                [ -n "$bt_tot" ] && printf 'boot_total=%s\n' "$bt_tot"
                [ -n "$bt_brk" ] && printf 'boot_breakdown=%s\n' "$bt_brk"
            fi
            systemd-analyze blame 2>/dev/null | head -5 | while read -r t u _; do
                [ -n "$u" ] && printf 'boot_blame=%s|%s\n' "$u" "$t"
            done
        fi
    ) > "$tmpd/04" &

    # 5. Optional VRAM probe (ONLY if dGPU is already awake, never wakes D3cold)
    (
        for card_dev in /sys/class/drm/card[0-9]/device; do
            [ -r "$card_dev/vendor" ] || continue
            [ "$(cat "$card_dev/vendor" 2>/dev/null)" = "0x10de" ] || continue
            pstate="$(cat "$card_dev/power_state" 2>/dev/null)"
            rstat="$(cat "$card_dev/power/runtime_status" 2>/dev/null)"
            if [ "$rstat" != "suspended" ] && [ "$pstate" != "D3cold" ] && command -v nvidia-smi >/dev/null 2>&1; then
                vram_mb="$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | head -1 | tr -d ' ')"
                if [ -n "$vram_mb" ] && [ "$vram_mb" -gt 0 ] 2>/dev/null; then
                    awk -v m="$vram_mb" 'BEGIN{printf "gpu_vram=%.0f GiB\n", m/1024}'
                fi
            fi
            break
        done
    ) > "$tmpd/05" &

    wait
    cat "$tmpd/01" "$tmpd/02" "$tmpd/03" "$tmpd/04" "$tmpd/05" > "${CACHE}.tmp" && mv "${CACHE}.tmp" "$CACHE"
fi

cat "$CACHE" 2>/dev/null

# ---- Live dynamic telemetry (<30ms, pure /proc & /sys) ----
awk '{s=int($1); d=int(s/86400); h=int((s%86400)/3600); m=int((s%3600)/60);
      if (d>0) printf "up=%dd %dh %dm\n", d, h, m; else printf "up=%dh %dm\n", h, m}' /proc/uptime

[ -r /sys/devices/system/cpu/cpu0/cpufreq/scaling_driver ] && printf 'cpu_driver=%s\n' "$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_driver 2>/dev/null)"
[ -r /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor ] && printf 'governor=%s\n' "$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null)"
[ -r /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference ] && printf 'cpu_epp=%s\n' "$(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference 2>/dev/null)"

if [ -r /sys/kernel/sched_ext/state ]; then
    scx_st="$(cat /sys/kernel/sched_ext/state 2>/dev/null)"
    printf 'scx_state=%s\n' "$scx_st"
    if [ "$scx_st" = "enabled" ] && [ -r /sys/kernel/sched_ext/root/ops ]; then
        raw_ops="$(cat /sys/kernel/sched_ext/root/ops 2>/dev/null)"
        scx_clean="$(printf '%s' "$raw_ops" | sed -E 's/_(x86_64|aarch64|unknown|linux|gnu).*$//; s/_/ /')"
        [[ "$scx_clean" != scx_* ]] && scx_clean="scx_${scx_clean}"
        printf 'scx_ops=%s\n' "$scx_clean"
    else printf 'scx_ops=EEVDF (default)\n'; fi
else
    printf 'scx_state=unsupported\nscx_ops=EEVDF (default)\n'
fi

for card_dev in /sys/class/drm/card[0-9]/device; do
    [ -r "$card_dev/vendor" ] || continue
    if [ "$(cat "$card_dev/vendor" 2>/dev/null)" = "0x10de" ]; then
        pstate="$(cat "$card_dev/power_state" 2>/dev/null)"
        rstat="$(cat "$card_dev/power/runtime_status" 2>/dev/null)"
        if [ "$rstat" = "suspended" ] || [ "$pstate" = "D3cold" ]; then
            printf 'dgpu_state=D3cold (Asleep)\ndgpu_awake=0\n'
        else
            printf 'dgpu_state=%s (Active)\ndgpu_awake=1\n' "${pstate:-D0}"
        fi
        break
    fi
done

for bat in /sys/class/power_supply/BAT*; do
    [ -d "$bat" ] || continue
    printf 'bat_present=1\n'
    bmfg="$(cat "$bat/manufacturer" 2>/dev/null | tr -d '\r\n')"
    bmod="$(cat "$bat/model_name" 2>/dev/null | tr -d '\r\n')"
    btech="$(cat "$bat/technology" 2>/dev/null | tr -d '\r\n')"
    bstat="$(cat "$bat/status" 2>/dev/null | tr -d '\r\n')"
    bcyc="$(cat "$bat/cycle_count" 2>/dev/null | tr -d '\r\n')"
    [ -n "$bmod" ] && printf 'bat_model=%s\n' "$(printf '%s%s' "${bmfg:+$bmfg }" "$bmod" | tr -s ' ' | sed 's/^ //;s/ $//')"
    [ -n "$btech" ] && printf 'bat_tech=%s\n' "$btech"
    [ -n "$bstat" ] && printf 'bat_status=%s\n' "$bstat"
    [ -n "$bcyc" ] && [ "$bcyc" -gt 0 ] 2>/dev/null && printf 'bat_cycles=%s\n' "$bcyc"
    if [ -r "$bat/energy_full" ] && [ -r "$bat/energy_full_design" ]; then
        ef="$(cat "$bat/energy_full" 2>/dev/null)"; ed="$(cat "$bat/energy_full_design" 2>/dev/null)"
        awk -v f="$ef" -v d="$ed" 'BEGIN{if(d>0){pct=int((f*100)/d+0.5); if(pct>100) pct=100; printf "bat_health_pct=%d\nbat_wh=%.1f / %.1f Wh\n", pct, f/1e6, d/1e6}}'
    elif [ -r "$bat/charge_full" ] && [ -r "$bat/charge_full_design" ]; then
        cf="$(cat "$bat/charge_full" 2>/dev/null)"; cd="$(cat "$bat/charge_full_design" 2>/dev/null)"
        vn="$(cat "$bat/voltage_min_design" 2>/dev/null || cat "$bat/voltage_now" 2>/dev/null || echo 0)"
        awk -v f="$cf" -v d="$cd" -v v="$vn" 'BEGIN{if(d>0){pct=int((f*100)/d+0.5); if(pct>100) pct=100; printf "bat_health_pct=%d\n", pct; if(v>0) printf "bat_wh=%.1f / %.1f Wh\n", (f*v)/1e12, (d*v)/1e12; else printf "bat_wh=%.2f / %.2f Ah\n", f/1e6, d/1e6}}'
    fi
    if [ -r "$bat/power_now" ]; then
        awk -v p="$(cat "$bat/power_now" 2>/dev/null)" 'BEGIN{if(p+0>0) printf "bat_power_w=%.1f W\n", p/1e6}'
    elif [ -r "$bat/current_now" ] && [ -r "$bat/voltage_now" ]; then
        awk -v c="$(cat "$bat/current_now" 2>/dev/null)" -v v="$(cat "$bat/voltage_now" 2>/dev/null)" 'BEGIN{p=(c*v)/1e12; if(p>0.05) printf "bat_power_w=%.1f W\n", p}'
    fi
    break
done

awk '/MemTotal/{mt=$2}/MemAvailable/{ma=$2}/SwapTotal/{st=$2}/SwapFree/{sf=$2}
    END{if(mt>0) printf "ram=%.1f / %.1f GiB\nrampct=%d\n",(mt-ma)/1048576,mt/1048576,((mt-ma)*100)/mt;
        if(st>0) printf "swap=%.1f / %.1f GiB\nswappct=%d\n",(st-sf)/1048576,st/1048576,((st-sf)*100)/st}' /proc/meminfo

if [ -r /sys/block/zram0/mm_stat ] && [ -r /sys/block/zram0/disksize ]; then
    zdisk="$(cat /sys/block/zram0/disksize 2>/dev/null)"
    zalgo="$(grep -oE '\[[^]]+\]' /sys/block/zram0/comp_algorithm 2>/dev/null | tr -d '[]')"
    awk -v d="$zdisk" -v a="${zalgo:-zstd}" '{orig=$1; comp=$2; dgib=d/1073741824;
        if(orig>1048576 && comp>0) printf "zram_info=%.1f GiB (%s) · %.0f MiB → %.0f MiB (%.1fx)\n", dgib, a, orig/1048576, comp/1048576, orig/comp;
        else printf "zram_info=%.1f GiB (%s · idle)\n", dgib, a}' /sys/block/zram0/mm_stat
fi

df -h / 2>/dev/null | awk 'NR==2{gsub(/%/,"",$5); printf "disk=%s of %s\ndiskpct=%d\n", $3, $2, $5}'

for nv in /sys/class/nvme/nvme*; do
    [ -d "$nv" ] || continue
    nname="$(basename "$nv")"
    nmod="$(tr -d '\r\n' < "$nv/model" 2>/dev/null | sed 's/[ \t]*$//')"
    nfw="$(tr -d '\r\n' < "$nv/firmware_rev" 2>/dev/null | sed 's/[ \t]*$//')"
    ntemp=""
    for hm in "$nv"/hwmon*/temp1_input; do [ -r "$hm" ] && t="$(cat "$hm" 2>/dev/null)" && [ -n "$t" ] && ntemp="$((t / 1000))" && break; done
    [ -n "$nmod" ] && printf 'nvme_item=%s|%s|%s|%s\n' "$nname" "$nmod" "$nfw" "$ntemp"
done

res_hz="$(hyprctl monitors 2>/dev/null | awk '/[0-9]{3,}x[0-9]{3,}@[0-9]+/{if(match($0,/[0-9]{3,}x[0-9]{3,}@[0-9]+(\.[0-9]+)?/)){s=substr($0,RSTART,RLENGTH); split(s,a,"@"); printf "%s @ %dHz", a[1], int(a[2]+0.5); exit}}')"
[ -n "$res_hz" ] && printf 'res=%s\n' "$res_hz"

fw=""
if [ -r /etc/ufw/ufw.conf ] && grep -q '^ENABLED=yes' /etc/ufw/ufw.conf 2>/dev/null; then fw="UFW (Active)"
elif systemctl is-active --quiet firewalld 2>/dev/null; then fw="firewalld (Active)"
elif systemctl is-active --quiet nftables 2>/dev/null; then fw="nftables (Active)"
elif [ -r /etc/ufw/ufw.conf ]; then fw="UFW (Inactive)"; fi
[ -n "$fw" ] && printf 'firewall=%s\n' "$fw"

fail_sys="$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}')"
fail_usr="$(systemctl --user --failed --no-legend --plain 2>/dev/null | awk '{print $1}')"
fail_all="$(printf '%s\n%s\n' "$fail_sys" "$fail_usr" | awk 'NF' | paste -sd ', ' -)"
printf 'failed_units=%s\n' "$fail_all"

awk '{printf "load=%s  %s  %s\n", $1, $2, $3}' /proc/loadavg
