#!/usr/bin/env python3
"""sea-shell — fast live hardware/sensors/disk-IO/network/memory/boot snapshot for Dashboard.

Prints one compact JSON object to stdout in ~12-20ms.
Never wakes a sleeping D3cold discrete GPU (checks sysfs runtime_status first).
Caches slow boot-time data once per boot in /tmp/sea-boot-cache.json.
"""
import glob
import json
import os
import re
import subprocess
import time

CORE_STATE = "/tmp/sea-cpu-cores.json"
RAPL_STATE = "/tmp/sea-rapl-pkg.json"
IO_STATE = "/tmp/sea-io-state.json"
BOOT_CACHE = "/tmp/sea-boot-cache.json"


def read_text(path):
    try:
        with open(path, "r", errors="ignore") as f:
            return f.read().strip()
    except OSError:
        return ""


def run_cmd(argv, timeout=1.5):
    try:
        r = subprocess.run(argv, capture_output=True, text=True, timeout=timeout,
                           env={**os.environ, "LC_ALL": "C"})
        return r.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def per_core_usage():
    cur = {}
    for ln in read_text("/proc/stat").splitlines():
        if re.match(r"^cpu[0-9]+\s", ln):
            parts = ln.split()
            vals = [int(x) for x in parts[1:9]]
            idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
            total = sum(vals)
            cur[parts[0]] = [idle, total]
    prev = {}
    try:
        with open(CORE_STATE) as f:
            prev = json.load(f)
    except (OSError, ValueError):
        pass
    try:
        tmp = CORE_STATE + ".tmp"
        with open(tmp, "w") as f:
            json.dump(cur, f)
        os.replace(tmp, CORE_STATE)
    except OSError:
        pass

    ordered = sorted(cur.keys(), key=lambda k: int(k[3:]))
    cores = []
    freqs = []
    for idx, k in enumerate(ordered):
        ci, ct = cur[k]
        pi, pt = prev.get(k, [ci, ct])
        dt = ct - pt
        di = ci - pi
        pct = max(0, min(100, round(100 * (dt - di) / dt))) if dt > 0 else 0
        fkhz = read_text(f"/sys/devices/system/cpu/{k}/cpufreq/scaling_cur_freq")
        mhz = int(fkhz) // 1000 if fkhz.isdigit() else 0
        if mhz > 0:
            freqs.append(mhz)
        cores.append({"id": idx, "pct": pct, "mhz": mhz})
    avg_ghz = round(sum(freqs) / len(freqs) / 1000.0, 2) if freqs else 0.0
    return cores, avg_ghz


def cpu_package_watts():
    ep = "/sys/class/powercap/intel-rapl:0/energy_uj"
    raw = read_text(ep)
    if not raw.isdigit():
        return None
    uj = int(raw)
    now = time.monotonic()
    prev = {}
    try:
        with open(RAPL_STATE) as f:
            prev = json.load(f)
    except (OSError, ValueError):
        pass
    try:
        tmp = RAPL_STATE + ".tmp"
        with open(tmp, "w") as f:
            json.dump({"uj": uj, "t": now}, f)
        os.replace(tmp, RAPL_STATE)
    except OSError:
        pass
    if "uj" in prev and now > prev["t"]:
        dt = now - prev["t"]
        duj = uj - prev["uj"]
        if duj >= 0 and dt > 0.2:
            return round((duj / 1e6) / dt, 1)
    return None


def scheduler_info():
    gov = read_text("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor")
    epp = read_text("/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference")
    drv = read_text("/sys/devices/system/cpu/cpu0/cpufreq/scaling_driver")
    st = read_text("/sys/kernel/sched_ext/state")
    if st == "enabled":
        raw = read_text("/sys/kernel/sched_ext/root/ops")
        clean = re.sub(r"_(x86_64|aarch64|unknown|linux|gnu).*$", "", raw).replace("_", " ")
        ops = clean if clean.startswith("scx_") else ("scx_" + clean if clean else "sched_ext")
    else:
        ops = "EEVDF"
    return {"scx": ops, "scx_active": st == "enabled", "governor": gov, "epp": epp, "driver": drv}


def hwmon_sensors():
    temps = []
    fans = []
    seen_labels = set()
    for hm in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
        name = read_text(os.path.join(hm, "name"))
        if not name:
            continue
        for fpath in sorted(glob.glob(os.path.join(hm, "fan*_input"))):
            val = read_text(fpath)
            if not val.isdigit():
                continue
            rpm = int(val)
            lpath = fpath.replace("_input", "_label")
            lbl = read_text(lpath)
            if not lbl:
                m = re.search(r"fan(\d+)_input$", fpath)
                lbl = f"Fan {m.group(1)}" if m else "Fan"
            fans.append({"label": lbl, "rpm": rpm, "chip": name})

        tfiles = sorted(glob.glob(os.path.join(hm, "temp*_input")))
        if name == "coretemp":
            pkg_t = None
            max_t = -1
            for tf in tfiles:
                v = read_text(tf)
                if not v.lstrip("-").isdigit():
                    continue
                c = int(v) // 1000
                if c <= 0 or c > 125:
                    continue
                lbl = read_text(tf.replace("_input", "_label"))
                if "package" in lbl.lower():
                    pkg_t = c
                if c > max_t:
                    max_t = c
            chosen = pkg_t if pkg_t is not None else (max_t if max_t > 0 else None)
            if chosen is not None:
                temps.append({"label": "CPU Package", "temp": chosen, "kind": "cpu"})
        elif name in ("k10temp", "zenpower"):
            for tf in tfiles:
                v = read_text(tf)
                if v.lstrip("-").isdigit():
                    c = int(v) // 1000
                    if 0 < c <= 125:
                        temps.append({"label": "CPU Package", "temp": c, "kind": "cpu"})
                        break
        elif name == "nvme":
            for tf in tfiles:
                v = read_text(tf)
                if v.lstrip("-").isdigit():
                    c = int(v) // 1000
                    if 0 < c <= 115:
                        lbl = "NVMe SSD" if "NVMe SSD" not in seen_labels else f"NVMe {len(seen_labels)}"
                        seen_labels.add(lbl)
                        temps.append({"label": lbl, "temp": c, "kind": "disk"})
                        break
        elif name == "spd5118":
            for tf in tfiles:
                v = read_text(tf)
                if v.lstrip("-").isdigit():
                    c = int(v) // 1000
                    if 0 < c <= 105:
                        idx = sum(1 for t in temps if t["kind"] == "ram") + 1
                        temps.append({"label": f"DDR5 DIMM {idx}", "temp": c, "kind": "ram"})
                        break
        elif name.startswith("iwlwifi") or name.startswith("mt79") or name.startswith("rtw"):
            for tf in tfiles:
                v = read_text(tf)
                if v.lstrip("-").isdigit():
                    c = int(v) // 1000
                    if 0 < c <= 110:
                        temps.append({"label": "Wi-Fi Card", "temp": c, "kind": "net"})
                        break
        elif name == "amdgpu":
            for tf in tfiles:
                v = read_text(tf)
                if v.lstrip("-").isdigit():
                    c = int(v) // 1000
                    if 0 < c <= 115:
                        temps.append({"label": "AMD GPU", "temp": c, "kind": "gpu"})
                        break
    return temps, fans


def dgpu_info():
    for card_dev in sorted(glob.glob("/sys/class/drm/card[0-9]/device")):
        vend = read_text(os.path.join(card_dev, "vendor"))
        if vend == "0x10de":
            pstate = read_text(os.path.join(card_dev, "power_state")) or "D0"
            rstat = read_text(os.path.join(card_dev, "power/runtime_status")) or "active"
            awake = not (rstat == "suspended" or pstate == "D3cold")
            info = {"present": True, "vendor": "NVIDIA", "state": pstate, "awake": awake,
                    "label": f"{pstate} (Active)" if awake else "D3cold (Asleep)",
                    "temp": 0, "power": ""}
            if awake:
                out = run_cmd(["nvidia-smi", "--query-gpu=temperature.gpu,power.draw", "--format=csv,noheader,nounits"])
                if out:
                    parts = [x.strip() for x in out.splitlines()[0].split(",")]
                    if len(parts) >= 1:
                        try:
                            info["temp"] = round(float(parts[0]))
                        except ValueError:
                            pass
                    if len(parts) >= 2 and parts[1] not in ("", "[N/A]", "N/A"):
                        info["power"] = parts[1] + " W"
            return info
    return {"present": False, "awake": False, "label": "", "temp": 0, "power": ""}


def memory_info():
    vals = {}
    for ln in read_text("/proc/meminfo").splitlines():
        m = re.match(r"^(\w+):\s+(\d+)", ln)
        if m:
            vals[m.group(1)] = int(m.group(2))
    total = vals.get("MemTotal", 0)
    avail = vals.get("MemAvailable", 0)
    buf = vals.get("Buffers", 0)
    cached = vals.get("Cached", 0)
    srec = vals.get("SReclaimable", 0)
    shmem = vals.get("Shmem", 0)
    used = max(0, total - avail)
    cache_kb = max(0, min(avail, buf + cached + srec - shmem))
    free_kb = max(0, total - used - cache_kb)
    return {
        "total_gib": round(total / 1048576.0, 1) if total else 0.0,
        "used_gib": round(used / 1048576.0, 1),
        "cache_gib": round(cache_kb / 1048576.0, 1),
        "free_gib": round(free_kb / 1048576.0, 1),
        "used_pct": round(100 * used / total) if total else 0,
        "cache_pct": round(100 * cache_kb / total) if total else 0,
    }


def zram_info():
    mm = read_text("/sys/block/zram0/mm_stat")
    ds = read_text("/sys/block/zram0/disksize")
    if not mm or not ds.isdigit():
        return {"present": False}
    parts = mm.split()
    orig = int(parts[0]) if len(parts) > 0 else 0
    comp = int(parts[1]) if len(parts) > 1 else 0
    algo_raw = read_text("/sys/block/zram0/comp_algorithm")
    m = re.search(r"\[([^\]]+)\]", algo_raw)
    algo = m.group(1) if m else "zstd"
    ratio = round(orig / comp, 1) if (orig > 0 and comp > 0) else 0.0
    return {
        "present": True,
        "algo": algo,
        "disk_gib": round(int(ds) / (1024 ** 3), 1),
        "orig_mib": round(orig / (1024 ** 2), 1),
        "comp_mib": round(comp / (1024 ** 2), 1),
        "ratio": ratio,
    }


def battery_info():
    for bat in sorted(glob.glob("/sys/class/power_supply/BAT*")):
        cap = read_text(os.path.join(bat, "capacity"))
        status = read_text(os.path.join(bat, "status"))
        mfg = read_text(os.path.join(bat, "manufacturer"))
        mod = read_text(os.path.join(bat, "model_name"))
        cyc = read_text(os.path.join(bat, "cycle_count"))
        ef = read_text(os.path.join(bat, "energy_full"))
        ed = read_text(os.path.join(bat, "energy_full_design"))
        health_pct, wh_full, wh_design = 0, 0.0, 0.0
        if ef.isdigit() and ed.isdigit() and int(ed) > 0:
            health_pct = min(100, round(int(ef) * 100 / int(ed)))
            wh_full = round(int(ef) / 1e6, 1)
            wh_design = round(int(ed) / 1e6, 1)
        else:
            cf = read_text(os.path.join(bat, "charge_full"))
            cd = read_text(os.path.join(bat, "charge_full_design"))
            vn = read_text(os.path.join(bat, "voltage_min_design")) or read_text(os.path.join(bat, "voltage_now"))
            if cf.isdigit() and cd.isdigit() and int(cd) > 0:
                health_pct = min(100, round(int(cf) * 100 / int(cd)))
                if vn.isdigit() and int(vn) > 0:
                    wh_full = round((int(cf) * int(vn)) / 1e12, 1)
                    wh_design = round((int(cd) * int(vn)) / 1e12, 1)
        pw = 0.0
        pn = read_text(os.path.join(bat, "power_now"))
        if pn.isdigit() and int(pn) > 0:
            pw = round(int(pn) / 1e6, 1)
        else:
            cn = read_text(os.path.join(bat, "current_now"))
            vn = read_text(os.path.join(bat, "voltage_now"))
            if cn.isdigit() and vn.isdigit():
                pw = round((int(cn) * int(vn)) / 1e12, 1)
        return {
            "present": True,
            "pct": int(cap) if cap.isdigit() else 0,
            "status": status,
            "model": re.sub(r"\s+", " ", f"{mfg} {mod}".strip()),
            "cycles": int(cyc) if cyc.isdigit() else 0,
            "health_pct": health_pct,
            "wh_full": wh_full,
            "wh_design": wh_design,
            "power_w": pw,
        }
    return {"present": False}


def io_and_network():
    now = time.monotonic()
    prev = {}
    try:
        with open(IO_STATE) as f:
            prev = json.load(f)
    except (OSError, ValueError):
        pass
    dt = (now - prev.get("t", now)) if now > prev.get("t", now) else 0.0

    # ---- Disk I/O (/proc/diskstats) ----
    r_sec_tot, w_sec_tot, r_io_tot, w_io_tot = 0, 0, 0, 0
    dev_names = []
    for ln in read_text("/proc/diskstats").splitlines():
        p = ln.split()
        if len(p) < 14:
            continue
        dev = p[2]
        if re.match(r"^(nvme\d+n\d+|sd[a-z]+|vd[a-z]+|mmcblk\d+)$", dev):
            dev_names.append(dev)
            r_io_tot += int(p[3])
            r_sec_tot += int(p[5])
            w_io_tot += int(p[7])
            w_sec_tot += int(p[9])

    read_bps, write_bps, iops = 0, 0, 0
    if dt > 0.2 and "r_sec" in prev:
        dr = max(0, r_sec_tot - prev["r_sec"])
        dw = max(0, w_sec_tot - prev["w_sec"])
        dio = max(0, (r_io_tot + w_io_tot) - prev.get("io", r_io_tot + w_io_tot))
        read_bps = round((dr * 512) / dt)
        write_bps = round((dw * 512) / dt)
        iops = round(dio / dt)

    # NVMe model + real mounted filesystems
    nvme_model = ""
    for nv in sorted(glob.glob("/sys/class/nvme/nvme*/model")):
        m = read_text(nv)
        if m:
            nvme_model = m
            break
    mounts = []
    seen_devs = set()
    df_out = run_cmd(["df", "-B1", "--output=source,target,size,used,pcent"])
    for ln in df_out.splitlines()[1:]:
        parts = ln.split()
        if len(parts) < 5:
            continue
        src, tgt, sz_s, us_s, pc_s = parts[0], parts[1], parts[2], parts[3], parts[4]
        if not src.startswith("/dev/") or src in seen_devs:
            continue
        if tgt.startswith(("/snap", "/var/lib/docker")):
            continue
        if not sz_s.isdigit() or int(sz_s) < 256 * 1024 * 1024:
            continue
        seen_devs.add(src)
        pct = int(pc_s.rstrip("%")) if pc_s.rstrip("%").isdigit() else 0
        mounts.append({
            "mount": tgt,
            "used_gib": round(int(us_s) / (1024 ** 3), 1),
            "total_gib": round(int(sz_s) / (1024 ** 3), 1),
            "pct": pct,
        })
    mounts.sort(key=lambda m: (0 if m["mount"] == "/" else 1, m["mount"]))

    # ---- Network route + live RX/TX bytes (/proc/net/dev) ----
    route = run_cmd(["ip", "route", "show", "default"])
    gw, iface = "", ""
    if route:
        m_gw = re.search(r"via\s+(\S+)", route)
        m_dev = re.search(r"dev\s+(\S+)", route)
        if m_gw:
            gw = m_gw.group(1)
        if m_dev:
            iface = m_dev.group(1)

    rx_tot, tx_tot = 0, 0
    for ln in read_text("/proc/net/dev").splitlines()[2:]:
        if ":" not in ln:
            continue
        iname, rest = ln.split(":", 1)
        iname = iname.strip()
        if iface and iname != iface:
            continue
        if not iface and (iname == "lo" or iname.startswith(("docker", "br-", "veth", "virbr"))):
            continue
        cols = rest.split()
        if len(cols) >= 9:
            rx_tot += int(cols[0])
            tx_tot += int(cols[8])

    rx_bps, tx_bps = 0, 0
    if dt > 0.2 and "rx" in prev and prev.get("iface") == iface:
        rx_bps = round(max(0, rx_tot - prev["rx"]) / dt)
        tx_bps = round(max(0, tx_tot - prev["tx"]) / dt)

    try:
        tmp = IO_STATE + ".tmp"
        with open(tmp, "w") as f:
            json.dump({"t": now, "r_sec": r_sec_tot, "w_sec": w_sec_tot, "io": r_io_tot + w_io_tot,
                       "rx": rx_tot, "tx": tx_tot, "iface": iface}, f)
        os.replace(tmp, IO_STATE)
    except OSError:
        pass

    ip_addr = ""
    if iface:
        out = run_cmd(["ip", "-4", "-br", "addr", "show", "dev", iface])
        m_ip = re.search(r"(\d+\.\d+\.\d+\.\d+/\d+)", out)
        if m_ip:
            ip_addr = m_ip.group(1)
    dns_list = []
    for ln in read_text("/etc/resolv.conf").splitlines():
        ln = ln.strip()
        if ln.startswith("nameserver "):
            ns = ln.split()[1]
            if ns not in dns_list:
                dns_list.append(ns)
    vpn = ""
    for ln in run_cmd(["ip", "-br", "link", "show", "up"]).splitlines():
        name = ln.split()[0].split("@")[0] if ln.strip() else ""
        if re.match(r"^(wg|tun|tap|tailscale|proton|nordlynx|mullvad|cloudflare)", name):
            vpn = name
            break
    ssid, freq, rate, sig = "", "", "", ""
    if iface and os.path.isdir(f"/sys/class/net/{iface}/wireless"):
        link = run_cmd(["iw", "dev", iface, "link"])
        m = re.search(r"SSID:\s*(.+)", link)
        if m:
            ssid = m.group(1).strip()
        m = re.search(r"freq:\s*(\d+)", link)
        if m:
            f = int(m.group(1))
            freq = "6 GHz" if f >= 5900 else ("5 GHz" if f >= 4900 else "2.4 GHz")
        m = re.search(r"tx bitrate:\s*([0-9.]+)\s*MBit/s", link)
        if m:
            rate = f"{round(float(m.group(1)))} Mbps"
        m = re.search(r"signal:\s*(-?\d+)\s*dBm", link)
        if m:
            sig = f"{m.group(1)} dBm"

    disk = {
        "dev": dev_names[0] if dev_names else "",
        "model": nvme_model,
        "read_bps": read_bps,
        "write_bps": write_bps,
        "iops": iops,
        "read_total": r_sec_tot * 512,
        "write_total": w_sec_tot * 512,
        "mounts": mounts[:3],
    }
    net = {
        "iface": iface,
        "ip": ip_addr,
        "gw": gw,
        "dns": ", ".join(dns_list[:2]),
        "vpn": vpn,
        "wifi_ssid": ssid,
        "wifi_freq": freq,
        "wifi_rate": rate,
        "wifi_sig": sig,
        "rx_bps": rx_bps,
        "tx_bps": tx_bps,
        "rx_total": rx_tot,
        "tx_total": tx_tot,
    }
    return disk, net


def boot_info():
    boot_id = read_text("/proc/sys/kernel/random/boot_id")
    try:
        with open(BOOT_CACHE) as f:
            cached = json.load(f)
            if cached.get("boot_id") == boot_id and cached.get("total"):
                return cached
    except (OSError, ValueError):
        pass
    out = run_cmd(["systemd-analyze", "time"], timeout=2.0)
    total, breakdown = "", ""
    if out:
        line = out.splitlines()[0]
        m = re.search(r"=\s*([0-9.]+(?:min\s*)?[0-9.]*m?s)", line)
        if m:
            total = m.group(1).strip()
        breakdown = re.sub(r"^Startup finished in\s+", "", line)
        breakdown = re.sub(r"\s*=\s*.*$", "", breakdown).replace(" + ", " · ")
    blame = []
    bout = run_cmd(["systemd-analyze", "blame"], timeout=2.0)
    for ln in bout.splitlines()[:5]:
        parts = ln.strip().split()
        if len(parts) >= 2:
            blame.append({"time": parts[0], "unit": parts[1]})
    data = {"boot_id": boot_id, "total": total, "breakdown": breakdown, "blame": blame}
    if total:
        try:
            tmp = BOOT_CACHE + ".tmp"
            with open(tmp, "w") as f:
                json.dump(data, f)
            os.replace(tmp, BOOT_CACHE)
        except OSError:
            pass
    return data


def failed_units():
    out = []
    for scope, argv in (("system", ["systemctl", "--failed", "--no-legend", "--plain"]),
                        ("user", ["systemctl", "--user", "--failed", "--no-legend", "--plain"])):
        for ln in run_cmd(argv).splitlines():
            parts = ln.split()
            if parts:
                out.append({"unit": parts[0], "scope": scope})
    return out


def main():
    cores, avg_ghz = per_core_usage()
    temps, fans = hwmon_sensors()
    dgpu = dgpu_info()
    if dgpu.get("present") and dgpu.get("awake") and dgpu.get("temp", 0) > 0:
        temps.append({"label": "NVIDIA GPU", "temp": dgpu["temp"], "kind": "gpu"})
    kind_order = {"cpu": 0, "gpu": 1, "disk": 2, "ram": 3, "net": 4}
    temps.sort(key=lambda t: (kind_order.get(t.get("kind", ""), 9), t.get("label", "")))
    cpu_temp = next((t["temp"] for t in temps if t["kind"] == "cpu"), 0)
    gpu_temp = next((t["temp"] for t in temps if t["kind"] == "gpu"), 0)
    disk, net = io_and_network()
    payload = {
        "cores": cores,
        "cpu_ghz": avg_ghz,
        "cpu_pkg_w": cpu_package_watts(),
        "cpu_temp": cpu_temp,
        "gpu_temp": gpu_temp,
        "sched": scheduler_info(),
        "temps": temps,
        "fans": fans,
        "dgpu": dgpu,
        "disk": disk,
        "mem": memory_info(),
        "zram": zram_info(),
        "battery": battery_info(),
        "net": net,
        "boot": boot_info(),
        "failed": failed_units(),
    }
    print(json.dumps(payload, separators=(",", ":")))


if __name__ == "__main__":
    main()
