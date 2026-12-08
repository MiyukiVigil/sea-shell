use futures_util::{SinkExt, StreamExt};
use sea_link::{
    LinkConfig, LinkSnapshot, LocalRequest, LocalResponse, PairedPeer, PairingInfo, PeerStatus,
    decrypt_e2ee, detect_lan_ips, discover_session_env, encrypt_e2ee, generate_pair_code,
    guard_socket_path, now_ms, qr_png_path, socket_path,
};
use serde_json::Value;
use std::collections::BTreeMap;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::{UnixListener, UnixStream};
use tokio::process::Command;
use tokio::sync::{Mutex, mpsc, watch};
use tokio_tungstenite::connect_async;
use tokio_tungstenite::tungstenite::Message;

struct NudgeTracker {
    last_day: String,
    winddown_sent_day: String,
    low_pool_sent_day: String,
}

#[derive(Default)]
struct SyncDedupe {
    last_theme: String,
    last_policy: String,
    last_usage: String,
    last_rewards: String,
}

struct SharedCore {
    cfg: Mutex<LinkConfig>,
    peers: Mutex<BTreeMap<String, PeerStatus>>,
    pairing: Mutex<PairingInfo>,
    relay_connected: Mutex<bool>,
    relay_rtt_ms: Mutex<u64>,
    last_error: Mutex<String>,
    snap_tx: watch::Sender<LinkSnapshot>,
    ws_out_tx: mpsc::UnboundedSender<String>,
    nudges: Mutex<NudgeTracker>,
    sync_dedupe: Mutex<SyncDedupe>,
}

impl SharedCore {
    async fn publish_snapshot(&self) {
        let cfg = self.cfg.lock().await.clone();
        let peers_map = self.peers.lock().await.clone();
        let mut pairing = self.pairing.lock().await.clone();
        if pairing.active && now_ms() > pairing.expires_at_ms {
            pairing.active = false;
            *self.pairing.lock().await = pairing.clone();
        }
        let relay_connected = *self.relay_connected.lock().await;
        let relay_rtt_ms = *self.relay_rtt_ms.lock().await;
        let last_error = self.last_error.lock().await.clone();

        let mut devices: Vec<PeerStatus> = Vec::new();
        for (id, p) in &peers_map {
            if id != &cfg.device_id {
                devices.push(p.clone());
            }
        }
        for (id, saved) in &cfg.paired_peers {
            if !peers_map.contains_key(id) && id != &cfg.device_id {
                devices.push(PeerStatus {
                    device_id: saved.device_id.clone(),
                    device_name: saved.device_name.clone(),
                    device_type: saved.device_type.clone(),
                    online: false,
                    battery: -1,
                    charging: false,
                    network: String::new(),
                    transport: "Offline".into(),
                    lan_addrs: Vec::new(),
                    casting: false,
                    last_seen_ms: saved.last_seen_ms,
                });
            }
        }
        devices.sort_by(|a, b| b.online.cmp(&a.online).then(a.device_name.cmp(&b.device_name)));

        let snap = LinkSnapshot {
            daemon: "running".into(),
            relay_url: cfg.relay_url,
            relay_connected,
            relay_rtt_ms,
            room_id: cfg.room_id,
            device_id: cfg.device_id,
            device_name: cfg.device_name,
            cast_port: cfg.cast_port,
            lan_addrs: detect_lan_ips(),
            pairing,
            devices,
            last_error,
            updated_at_ms: now_ms(),
        };
        self.snap_tx.send_replace(snap);
    }

    async fn send_e2ee(&self, to: &str, inner: &Value) -> Result<(), String> {
        let secret = self.cfg.lock().await.room_secret_b64.clone();
        let bytes = serde_json::to_vec(inner).map_err(|e| e.to_string())?;
        let (nonce_b64, ct_b64) = encrypt_e2ee(&secret, &bytes)?;
        let env = serde_json::json!({
            "type": "e2ee",
            "to": to,
            "nonce": nonce_b64,
            "ct": ct_b64,
        });
        self.ws_out_tx
            .send(env.to_string())
            .map_err(|_| "relay channel closed".to_string())
    }
}

fn build_session_cmd(program: &str) -> Command {
    let senv = discover_session_env();
    let mut cmd = Command::new(program);
    if !senv.xdg_runtime_dir.is_empty() {
        cmd.env("XDG_RUNTIME_DIR", &senv.xdg_runtime_dir);
    }
    if !senv.hyprland_sig.is_empty() {
        cmd.env("HYPRLAND_INSTANCE_SIGNATURE", &senv.hyprland_sig);
    }
    if !senv.wayland_display.is_empty() {
        cmd.env("WAYLAND_DISPLAY", &senv.wayland_display);
    }
    if !senv.dbus_addr.is_empty() {
        cmd.env("DBUS_SESSION_BUS_ADDRESS", &senv.dbus_addr);
    }
    cmd
}

async fn read_pc_media_and_volume() -> Value {
    let mut vol_pct: i32 = -1;
    let mut muted = false;
    if let Ok(out) = build_session_cmd("wpctl")
        .args(["get-volume", "@DEFAULT_AUDIO_SINK@"])
        .output()
        .await
    {
        if out.status.success() {
            let txt = String::from_utf8_lossy(&out.stdout);
            muted = txt.contains("[MUTED]");
            for tok in txt.split_whitespace() {
                if let Ok(f) = tok.parse::<f32>() {
                    vol_pct = (f * 100.0).round() as i32;
                    break;
                }
            }
        }
    }

    let mut media_title = String::new();
    let mut media_artist = String::new();
    let mut media_status = String::new();
    if let Ok(out) = build_session_cmd("playerctl")
        .args(["metadata", "--format", "{{status}}\t{{title}}\t{{artist}}"])
        .output()
        .await
    {
        if out.status.success() {
            let txt = String::from_utf8_lossy(&out.stdout);
            let parts: Vec<&str> = txt.trim().split('\t').collect();
            if parts.len() >= 2 {
                media_status = parts[0].to_string();
                media_title = parts[1].to_string();
                media_artist = parts.get(2).copied().unwrap_or("").to_string();
            }
        }
    }

    serde_json::json!({
        "type": "pc_state",
        "volume": vol_pct,
        "muted": muted,
        "media_status": media_status,
        "media_title": media_title,
        "media_artist": media_artist,
    })
}

async fn execute_pc_action(action: &str) -> (bool, String) {
    let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
    let scripts = format!("{home}/.config/quickshell/sea-shell");

    if let Some(val) = action.strip_prefix("vol_set:") {
        if let Ok(pct) = val.trim().parse::<u32>() {
            let clamped = pct.min(100);
            let res = build_session_cmd("wpctl")
                .args(["set-volume", "@DEFAULT_AUDIO_SINK@", &format!("{clamped}%")])
                .status()
                .await;
            return match res {
                Ok(s) if s.success() => (true, format!("Volume set to {clamped}%")),
                _ => (false, "wpctl failed".into()),
            };
        }
    }

    if let Some(url) = action.strip_prefix("open_url:") {
        let res = build_session_cmd("xdg-open").arg(url.trim()).spawn();
        return match res {
            Ok(_) => (true, "Opened URL on PC".into()),
            Err(e) => (false, format!("xdg-open failed: {e}")),
        };
    }

    match action {
        "vol_up" => {
            let ok = build_session_cmd("wpctl")
                .args(["set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", "5%+"])
                .status()
                .await
                .is_ok_and(|s| s.success());
            (ok, if ok { "Volume +5%".into() } else { "wpctl failed".into() })
        }
        "vol_down" => {
            let ok = build_session_cmd("wpctl")
                .args(["set-volume", "@DEFAULT_AUDIO_SINK@", "5%-"])
                .status()
                .await
                .is_ok_and(|s| s.success());
            (ok, if ok { "Volume -5%".into() } else { "wpctl failed".into() })
        }
        "vol_mute" => {
            let ok = build_session_cmd("wpctl")
                .args(["set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
                .status()
                .await
                .is_ok_and(|s| s.success());
            (ok, if ok { "Toggled mute".into() } else { "wpctl failed".into() })
        }
        "media_play_pause" | "play_pause" => {
            let ok = build_session_cmd("playerctl")
                .arg("play-pause")
                .status()
                .await
                .is_ok_and(|s| s.success());
            (ok, if ok { "Play / Pause".into() } else { "No active media player".into() })
        }
        "media_next" | "next" => {
            let ok = build_session_cmd("playerctl")
                .arg("next")
                .status()
                .await
                .is_ok_and(|s| s.success());
            (ok, if ok { "Next track".into() } else { "No active media player".into() })
        }
        "media_prev" | "prev" => {
            let ok = build_session_cmd("playerctl")
                .arg("previous")
                .status()
                .await
                .is_ok_and(|s| s.success());
            (ok, if ok { "Previous track".into() } else { "No active media player".into() })
        }
        "lock" => {
            let script = format!("{scripts}/sea-lock.sh");
            let spawned = if fs::metadata(&script).is_ok() {
                build_session_cmd("sh").arg(&script).spawn()
            } else {
                build_session_cmd("hyprlock").spawn()
            };
            match spawned {
                Ok(_) => (true, "Locked PC".into()),
                Err(e) => (false, format!("Lock failed: {e}")),
            }
        }
        "sleep" => match build_session_cmd("systemctl").arg("suspend").spawn() {
            Ok(_) => (true, "Suspending PC".into()),
            Err(e) => (false, format!("Sleep failed: {e}")),
        },
        "darkmode" => {
            let ok = build_session_cmd("sh")
                .args([&format!("{scripts}/sea-apply-mode.sh"), "toggle"])
                .status()
                .await
                .is_ok_and(|s| s.success());
            (ok, if ok { "Toggled dark mode".into() } else { "Dark mode script failed".into() })
        }
        "gamemode" => {
            let ok = build_session_cmd("sh")
                .args([&format!("{scripts}/sea-gamemode.sh"), "toggle"])
                .status()
                .await
                .is_ok_and(|s| s.success());
            (ok, if ok { "Toggled Game Mode".into() } else { "Game Mode script failed".into() })
        }
        "next_wallpaper" => {
            let ok = build_session_cmd("sh")
                .args([&format!("{scripts}/sea-wallpaper-rotate.sh"), "next"])
                .status()
                .await
                .is_ok_and(|s| s.success());
            (ok, if ok { "Switched wallpaper".into() } else { "Wallpaper script failed".into() })
        }
        "window_next" => {
            let ok = build_session_cmd("hyprctl")
                .args(["dispatch", "cyclenext"])
                .status()
                .await
                .is_ok_and(|s| s.success());
            (ok, if ok { "Next window".into() } else { "hyprctl failed".into() })
        }
        "window_close" => {
            let ok = build_session_cmd("hyprctl")
                .args(["dispatch", "killactive"])
                .status()
                .await
                .is_ok_and(|s| s.success());
            (ok, if ok { "Closed active window".into() } else { "hyprctl failed".into() })
        }
        "dashboard" => {
            let ok = build_session_cmd("sh")
                .args(["-c", "qs -c sea-shell ipc call dashboard toggle 2>/dev/null || true"])
                .status()
                .await
                .is_ok_and(|s| s.success());
            (ok, if ok { "Toggled Dashboard".into() } else { "Dashboard toggle failed".into() })
        }
        "find_pc" => {
            let _ = build_session_cmd("notify-send")
                .args(["-u", "critical", "Find My PC", "Your phone is ringing this computer!"])
                .spawn();
            let _ = build_session_cmd("sh")
                .args(["-c", "paplay /usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga 2>/dev/null || true"])
                .spawn();
            (true, "Ringing PC".into())
        }
        "screenshot" => {
            let dir = format!("{home}/Pictures/Screenshots");
            let _ = fs::create_dir_all(&dir);
            let out = format!("{dir}/sea-link-{}.png", now_ms());
            let ok = build_session_cmd("grim")
                .arg(&out)
                .status()
                .await
                .is_ok_and(|s| s.success());
            if ok {
                let _ = build_session_cmd("notify-send")
                    .args(["Sea Link Screenshot", &out])
                    .spawn();
            }
            (ok, if ok { format!("Saved screenshot") } else { "grim screenshot failed".into() })
        }
        other => (false, format!("Unknown PC action: {other}")),
    }
}

async fn query_guard_daemon(req: &Value) -> Option<Value> {
    let sock = guard_socket_path();
    let fut = async {
        let stream = UnixStream::connect(&sock).await.ok()?;
        let (r, mut w) = stream.into_split();
        let mut line = serde_json::to_string(req).ok()?;
        line.push('\n');
        w.write_all(line.as_bytes()).await.ok()?;
        let mut reader = BufReader::new(r);
        let mut resp = String::new();
        reader.read_line(&mut resp).await.ok()?;
        serde_json::from_str::<Value>(resp.trim()).ok()
    };
    tokio::time::timeout(Duration::from_millis(800), fut)
        .await
        .ok()
        .flatten()
}

fn load_appearance_theme_msg() -> Option<Value> {
    let home = std::env::var("HOME").ok()?;
    let raw = fs::read_to_string(format!("{home}/.config/sea-shell/appearance.json")).ok()?;
    let j: Value = serde_json::from_str(&raw).ok()?;
    Some(serde_json::json!({
        "type": "theme_sync",
        "accent": j.get("accent").and_then(|v| v.as_str()).unwrap_or("#63c7dd"),
        "mode": j.get("mode").and_then(|v| v.as_str()).unwrap_or("dark"),
        "radius": j.get("radius").and_then(|v| v.as_u64()).unwrap_or(14),
    }))
}

fn find_latest_apk() -> Option<std::path::PathBuf> {
    let home = std::env::var("HOME").ok()?;
    let cands = [
        format!("{home}/Documents/sea-shell/android/sea-phone-android/app/build/outputs/apk/release/app-release.apk"),
        format!("{home}/Documents/sea-shell/android/sea-phone-android/app/build/outputs/apk/debug/app-debug.apk"),
        format!("{home}/.local/share/sea-shell/sea-link.apk"),
    ];
    for c in cands {
        let p = std::path::PathBuf::from(&c);
        if p.exists() {
            return Some(p);
        }
    }
    None
}

async fn push_guard_to_relay(core: &Arc<SharedCore>, force: bool) {
    if let Some(theme) = load_appearance_theme_msg() {
        let s = theme.to_string();
        let send = {
            let mut d = core.sync_dedupe.lock().await;
            if force || d.last_theme != s {
                d.last_theme = s;
                true
            } else {
                false
            }
        };
        if send {
            let _ = core.send_e2ee("*", &theme).await;
        }
    }
    let Some(resp) = query_guard_daemon(&serde_json::json!({ "cmd": "status" })).await else {
        return;
    };
    if !resp.get("ok").and_then(|v| v.as_bool()).unwrap_or(false) {
        return;
    }
    if let Some(pol) = resp.get("policy") {
        if let Ok(policy_json) = serde_json::to_string(pol) {
            let send = {
                let mut d = core.sync_dedupe.lock().await;
                if force || d.last_policy != policy_json {
                    d.last_policy = policy_json.clone();
                    true
                } else {
                    false
                }
            };
            if send {
                let _ = core.ws_out_tx.send(
                    serde_json::json!({
                        "type": "guard_policy_sync",
                        "policy_json": policy_json,
                    })
                    .to_string(),
                );
            }
        }
    }
    if let Some(st) = resp.get("status") {
        if let (Some(day), Some(devices)) = (st.get("day"), st.get("devices")) {
            let usage_msg = serde_json::json!({
                "type": "guard_usage_sync",
                "day": day,
                "devices": devices,
            })
            .to_string();
            let send = {
                let mut d = core.sync_dedupe.lock().await;
                if force || d.last_usage != usage_msg {
                    d.last_usage = usage_msg.clone();
                    true
                } else {
                    false
                }
            };
            if send {
                let _ = core.ws_out_tx.send(usage_msg);
            }
        }
        // Push Tide Pearls, Reef, Treat Jar, Badges, 7-day History & Recovery Quest to Android (only on change or force!)
        let rew_obj = resp.get("rewards");
        let daily_hist: Vec<Value> = rew_obj
            .and_then(|r| r.get("daily_history"))
            .and_then(|v| v.as_array())
            .map(|arr| arr.iter().rev().take(7).rev().cloned().collect())
            .unwrap_or_default();
        let unlocked_badges: Vec<String> = rew_obj
            .and_then(|r| r.get("badges"))
            .and_then(|v| v.as_array())
            .map(|a| a.iter().filter_map(|x| x.as_str().map(String::from)).collect())
            .unwrap_or_default();
        let catalog = rew_obj
            .and_then(|r| r.get("catalog"))
            .cloned()
            .unwrap_or_else(|| serde_json::json!([]));
        let pinned_reward_id = rew_obj
            .and_then(|r| r.get("pinned_reward_id"))
            .and_then(|v| v.as_str())
            .unwrap_or("treat1");

        let rew_msg = serde_json::json!({
            "type": "guard_rewards_sync",
            "pearls": st.get("pearls").and_then(|v| v.as_u64()).unwrap_or(0),
            "lifetime_pearls": st.get("lifetime_pearls").and_then(|v| v.as_u64()).unwrap_or(0),
            "streak_days": st.get("streak_days").and_then(|v| v.as_u64()).unwrap_or(0),
            "best_streak": st.get("best_streak").and_then(|v| v.as_u64()).unwrap_or(0),
            "streak_shields": st.get("streak_shields").and_then(|v| v.as_u64()).unwrap_or(0),
            "rank": st.get("rank").and_then(|v| v.as_str()).unwrap_or("Driftwood"),
            "next_rank_pearls": st.get("next_rank_pearls").and_then(|v| v.as_u64()).unwrap_or(50),
            "projected_pearls_today": st.get("projected_pearls_today").and_then(|v| v.as_u64()).unwrap_or(0),
            "projected_tier_today": st.get("projected_tier_today").and_then(|v| v.as_str()).unwrap_or(""),
            "weekend_free_active": st.get("weekend_free_active").and_then(|v| v.as_bool()).unwrap_or(false),
            "turn_aways_today": st.get("turn_aways_today").and_then(|v| v.as_u64()).unwrap_or(0),
            "lifetime_turn_aways": st.get("lifetime_turn_aways").and_then(|v| v.as_u64()).unwrap_or(0),
            "focus_mins_today": st.get("focus_mins_today").and_then(|v| v.as_u64()).unwrap_or(0),
            "week_reclaimed_secs": st.get("week_reclaimed_secs").and_then(|v| v.as_u64()).unwrap_or(0),
            "reclaimed_equiv": st.get("reclaimed_equiv").and_then(|v| v.as_str()).unwrap_or(""),
            "pinned_title": st.get("pinned_title").and_then(|v| v.as_str()).unwrap_or(""),
            "pinned_cost": st.get("pinned_cost").and_then(|v| v.as_u64()).unwrap_or(0),
            "pinned_reward_id": pinned_reward_id,
            "badges_unlocked": st.get("badges_unlocked").and_then(|v| v.as_u64()).unwrap_or(0),
            "badges_total": st.get("badges_total").and_then(|v| v.as_u64()).unwrap_or(6),
            "unlocked_badges": unlocked_badges,
            "daily_history": daily_hist,
            "catalog": catalog,
            "recovery_quest": st.get("recovery_quest").cloned().unwrap_or(Value::Null),
            "peeks_left_today": st.get("peeks_left_today").and_then(|v| v.as_u64()).unwrap_or(2),
            "peek_active": st.get("peek_active").and_then(|v| v.as_bool()).unwrap_or(false),
        });
        let rew_s = rew_msg.to_string();
        let send_rew = {
            let mut d = core.sync_dedupe.lock().await;
            if force || d.last_rewards != rew_s {
                d.last_rewards = rew_s;
                true
            } else {
                false
            }
        };
        if send_rew {
            let _ = core.send_e2ee("*", &rew_msg).await;
        }

        // Gentle desktop encouragement nudges (one-shot per day, zero nagging!)
        let day = st.get("day").and_then(|v| v.as_str()).unwrap_or("").to_string();
        let weekend = st.get("weekend_free_active").and_then(|v| v.as_bool()).unwrap_or(false);
        let locked = st.get("locked").and_then(|v| v.as_bool()).unwrap_or(false);
        let rem_secs = st.get("remaining_secs").and_then(|v| v.as_u64()).unwrap_or(7200);
        let proj = st.get("projected_pearls_today").and_then(|v| v.as_u64()).unwrap_or(0);
        let curfew_start = st.get("curfew_start").and_then(|v| v.as_str()).unwrap_or("19:00");

        let mut nudges = core.nudges.lock().await;
        if !day.is_empty() {
            // 1) Morning 07:00 Victory Brief on day rollover
            if !nudges.last_day.is_empty() && nudges.last_day != day {
                if let Some(last) = daily_hist.last() {
                    let saved_m = last.get("saved_secs").and_then(|v| v.as_u64()).unwrap_or(0) / 60;
                    let earned = last.get("pearls_earned").and_then(|v| v.as_u64()).unwrap_or(0);
                    let streak = st.get("streak_days").and_then(|v| v.as_u64()).unwrap_or(0);
                    let body = format!(
                        "Yesterday you reclaimed {}m (+{} Pearls) · {}d streak going strong!",
                        saved_m, earned, streak
                    );
                    let _ = build_session_cmd("notify-send")
                        .args(["-a", "Sea Guard", "Good morning — Tide Victory", &body])
                        .spawn();
                }
            }
            nudges.last_day = day.clone();

            // 2) Gentle 15m-before-curfew wind-down nudge on weekdays
            if !weekend && !locked && nudges.winddown_sent_day != day {
                if let Ok(out) = Command::new("date").arg("+%H:%M").output().await {
                    let cur_s = String::from_utf8_lossy(&out.stdout);
                    if let (Some((ch, cm)), Some((sh, sm))) = (
                        cur_s.trim().split_once(':').and_then(|(a, b)| Some((a.parse::<i32>().ok()?, b.parse::<i32>().ok()?))),
                        curfew_start.split_once(':').and_then(|(a, b)| Some((a.parse::<i32>().ok()?, b.parse::<i32>().ok()?))),
                    ) {
                        let diff = (sh * 60 + sm) - (ch * 60 + cm);
                        if (1..=15).contains(&diff) {
                            nudges.winddown_sent_day = day.clone();
                            let body = format!(
                                "{diff}m until {curfew_start} wind-down — wrap up gently to lock in +{proj} Pearls tonight!"
                            );
                            let _ = build_session_cmd("notify-send")
                                .args(["-a", "Sea Guard", "Calm Tide · Evening Wind-Down", &body])
                                .spawn();
                        }
                    }
                }
            }

            // 3) Gentle 10m remaining nudge on weekdays
            if !weekend && !locked && rem_secs > 0 && rem_secs <= 600 && nudges.low_pool_sent_day != day {
                nudges.low_pool_sent_day = day.clone();
                let mins_left = (rem_secs + 59) / 60;
                let body = format!(
                    "{mins_left}m left in today's shared pool — wrap up to keep your +{proj} Pearl bonus!"
                );
                let _ = build_session_cmd("notify-send")
                    .args(["-a", "Sea Guard", "Sea Guard · Gentle Heads-Up", &body])
                    .spawn();
            }
        }
    }
}

async fn handle_relay_message(core: &Arc<SharedCore>, text: &str, last_ping_sent: &Mutex<Option<Instant>>) {
    // Handle zero-cost Cloudflare WebSocket Hibernation auto-response "pong"
    if text == "pong" {
        if let Some(sent) = last_ping_sent.lock().await.take() {
            *core.relay_rtt_ms.lock().await = sent.elapsed().as_millis() as u64;
            core.publish_snapshot().await;
        }
        return;
    }
    let Ok(msg) = serde_json::from_str::<Value>(text) else {
        return;
    };
    let msg_type = msg.get("type").and_then(|v| v.as_str()).unwrap_or("");
    match msg_type {
        "pong" => {
            if let Some(sent) = last_ping_sent.lock().await.take() {
                *core.relay_rtt_ms.lock().await = sent.elapsed().as_millis() as u64;
                core.publish_snapshot().await;
            }
        }
        "presence" => {
            if let Some(arr) = msg.get("peers").and_then(|v| v.as_array()) {
                let my_id = core.cfg.lock().await.device_id.clone();
                let mut peers = core.peers.lock().await;
                let mut online_ids = std::collections::HashSet::new();
                let mut cfg_changed = false;
                let mut cfg = core.cfg.lock().await;

                for item in arr {
                    let did = item.get("device_id").and_then(|v| v.as_str()).unwrap_or("").to_string();
                    if did.is_empty() || did == my_id {
                        continue;
                    }
                    online_ids.insert(did.clone());
                    let dname = item.get("device_name").and_then(|v| v.as_str()).unwrap_or(&did).to_string();
                    let dtype = item.get("device_type").and_then(|v| v.as_str()).unwrap_or("phone").to_string();
                    let lans: Vec<String> = item
                        .get("lan_addrs")
                        .and_then(|v| v.as_array())
                        .map(|a| a.iter().filter_map(|x| x.as_str().map(String::from)).collect())
                        .unwrap_or_default();

                    let entry = peers.entry(did.clone()).or_insert_with(|| PeerStatus {
                        device_id: did.clone(),
                        device_name: dname.clone(),
                        device_type: dtype.clone(),
                        online: true,
                        battery: -1,
                        charging: false,
                        network: String::new(),
                        transport: "Cloudflare Relay".into(),
                        lan_addrs: lans.clone(),
                        casting: false,
                        last_seen_ms: now_ms(),
                    });
                    entry.device_name = dname.clone();
                    entry.device_type = dtype.clone();
                    entry.online = true;
                    entry.lan_addrs = lans;
                    entry.last_seen_ms = now_ms();

                    if !cfg.paired_peers.contains_key(&did) {
                        cfg.paired_peers.insert(
                            did.clone(),
                            PairedPeer {
                                device_id: did.clone(),
                                device_name: dname,
                                device_type: dtype,
                                last_seen_ms: now_ms(),
                            },
                        );
                        cfg_changed = true;
                    }
                }
                for (id, p) in peers.iter_mut() {
                    if !online_ids.contains(id) {
                        p.online = false;
                        p.transport = "Offline".into();
                        p.casting = false;
                    }
                }
                if cfg_changed {
                    let _ = cfg.save();
                }
                drop(cfg);
                drop(peers);

                // If a new phone just appeared, close any open pairing ticket
                if !online_ids.is_empty() {
                    let mut pairing = core.pairing.lock().await;
                    if pairing.active {
                        pairing.active = false;
                    }
                }
                core.publish_snapshot().await;

                // Push fresh PC volume/media state + Sea Guard sync to newly connected peer(s)
                let pc_state = read_pc_media_and_volume().await;
                let _ = core.send_e2ee("*", &pc_state).await;
                push_guard_to_relay(core, true).await;
            }
        }
        "guard_usage_sync" => {
            if let (Some(day), Some(devices)) = (msg.get("day"), msg.get("devices")) {
                let _ = query_guard_daemon(&serde_json::json!({
                    "cmd": "sync_usage",
                    "day": day,
                    "devices": devices,
                }))
                .await;
            }
        }
        "e2ee" => {
            let from = msg.get("from").and_then(|v| v.as_str()).unwrap_or("").to_string();
            let nonce = msg.get("nonce").and_then(|v| v.as_str()).unwrap_or("");
            let ct = msg.get("ct").and_then(|v| v.as_str()).unwrap_or("");
            let secret = core.cfg.lock().await.room_secret_b64.clone();
            let Ok(plain) = decrypt_e2ee(&secret, nonce, ct) else {
                return;
            };
            let Ok(inner) = serde_json::from_slice::<Value>(&plain) else {
                return;
            };
            handle_e2ee_payload(core, &from, &inner).await;
        }
        _ => {}
    }
}

async fn handle_e2ee_payload(core: &Arc<SharedCore>, from: &str, inner: &Value) {
    let kind = inner.get("type").and_then(|v| v.as_str()).unwrap_or("");
    match kind {
        "telemetry" => {
            let mut peers = core.peers.lock().await;
            if let Some(p) = peers.get_mut(from) {
                p.battery = inner.get("battery").and_then(|v| v.as_i64()).unwrap_or(-1) as i32;
                p.charging = inner.get("charging").and_then(|v| v.as_bool()).unwrap_or(false);
                p.network = inner.get("network").and_then(|v| v.as_str()).unwrap_or("").to_string();
                p.casting = inner.get("casting").and_then(|v| v.as_bool()).unwrap_or(false);
                p.last_seen_ms = now_ms();
            }
            drop(peers);
            core.publish_snapshot().await;
        }
        "pc_action" => {
            let req_id = inner.get("req_id").and_then(|v| v.as_str()).unwrap_or("").to_string();
            let action = inner.get("action").and_then(|v| v.as_str()).unwrap_or("").to_string();
            let (ok, message) = execute_pc_action(&action).await;
            let ack = serde_json::json!({
                "type": "pc_action_result",
                "req_id": req_id,
                "action": action,
                "ok": ok,
                "message": message,
            });
            let _ = core.send_e2ee(from, &ack).await;
            let pc_state = read_pc_media_and_volume().await;
            let _ = core.send_e2ee(from, &pc_state).await;
        }
        "pc_state_request" => {
            let pc_state = read_pc_media_and_volume().await;
            let _ = core.send_e2ee(from, &pc_state).await;
        }
        "clipboard" => {
            if let Some(text) = inner.get("text").and_then(|v| v.as_str()) {
                if let Ok(mut child) = build_session_cmd("wl-copy")
                    .stdin(std::process::Stdio::piped())
                    .spawn()
                {
                    if let Some(mut stdin) = child.stdin.take() {
                        let _ = stdin.write_all(text.as_bytes()).await;
                    }
                    let _ = child.wait().await;
                }
            }
        }
        "open_url" => {
            if let Some(url) = inner.get("url").and_then(|v| v.as_str()) {
                let _ = build_session_cmd("xdg-open").arg(url).spawn();
            }
        }
        "notif_post" => {
            let app = inner.get("app").and_then(|v| v.as_str()).unwrap_or("Phone");
            let title = inner.get("title").and_then(|v| v.as_str()).unwrap_or("");
            let body = inner.get("body").and_then(|v| v.as_str()).unwrap_or("");
            let _ = build_session_cmd("notify-send")
                .args(["-a", app, title, body])
                .spawn();
        }
        "guard_turn_away" => {
            let _ = query_guard_daemon(&serde_json::json!({ "cmd": "turn_away" })).await;
            push_guard_to_relay(core, false).await;
        }
        "guard_micro_win" => {
            let _ = query_guard_daemon(&serde_json::json!({ "cmd": "micro_timer_win" })).await;
            push_guard_to_relay(core, false).await;
        }
        "guard_focus_complete" => {
            let mins = inner.get("mins").and_then(|v| v.as_u64()).unwrap_or(25);
            let _ = query_guard_daemon(&serde_json::json!({ "cmd": "focus_complete", "mins": mins })).await;
            push_guard_to_relay(core, false).await;
        }
        "guard_pin_reward" => {
            if let Some(id) = inner.get("reward_id").and_then(|v| v.as_str()) {
                let _ = query_guard_daemon(&serde_json::json!({ "cmd": "pin_reward", "reward_id": id })).await;
                push_guard_to_relay(core, false).await;
            }
        }
        "guard_add_reward" => {
            let title = inner.get("title").and_then(|v| v.as_str()).unwrap_or("");
            let cost = inner.get("cost_pearls").and_then(|v| v.as_u64()).unwrap_or(0);
            if !title.is_empty() && cost > 0 {
                let _ = query_guard_daemon(&serde_json::json!({
                    "cmd": "add_custom_reward",
                    "title": title,
                    "cost_pearls": cost,
                }))
                .await;
                push_guard_to_relay(core, false).await;
            }
        }
        "guard_redeem" => {
            if let Some(id) = inner.get("reward_id").and_then(|v| v.as_str()) {
                let _ = query_guard_daemon(&serde_json::json!({ "cmd": "redeem_reward", "reward_id": id })).await;
                push_guard_to_relay(core, false).await;
            }
        }
        "guard_info_peek" => {
            let _ = query_guard_daemon(&serde_json::json!({ "cmd": "info_peek" })).await;
            push_guard_to_relay(core, false).await;
        }
        "cast_open_viewer" => {
            let already = Command::new("pgrep")
                .args(["-x", "sea-cast-view"])
                .status()
                .await
                .is_ok_and(|s| s.success());
            if !already {
                let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
                let viewer = format!("{home}/.local/bin/sea-cast-view");
                let max_dim = inner.get("max_dim").and_then(|v| v.as_u64()).unwrap_or(1280);
                let fps = inner.get("fps").and_then(|v| v.as_u64()).unwrap_or(60);
                let bitrate = inner.get("bitrate_kbps").and_then(|v| v.as_u64()).unwrap_or(8000);
                let hevc = inner.get("hevc").and_then(|v| v.as_bool()).unwrap_or(false);
                let audio = inner.get("audio").and_then(|v| v.as_bool()).unwrap_or(false);
                let mut cmd = build_session_cmd(&viewer);
                cmd.args([
                    "--device", from,
                    "--max-dim", &max_dim.to_string(),
                    "--fps", &fps.to_string(),
                    "--bitrate", &bitrate.to_string(),
                ]);
                if hevc {
                    cmd.arg("--hevc");
                }
                if audio {
                    cmd.arg("--audio");
                }
                let _ = cmd.spawn();
            }
        }
        _ => {}
    }
}

async fn run_relay_loop(core: Arc<SharedCore>, mut ws_out_rx: mpsc::UnboundedReceiver<String>) {
    let mut backoff = Duration::from_secs(1);
    let last_ping_sent = Arc::new(Mutex::new(None::<Instant>));

    loop {
        let lan_addrs = detect_lan_ips();
        let url = core.cfg.lock().await.ws_url(&lan_addrs);
        match tokio::time::timeout(Duration::from_secs(10), connect_async(&url)).await {
            Ok(Ok((ws_stream, _))) => {
                backoff = Duration::from_secs(1);
                *core.relay_connected.lock().await = true;
                *core.last_error.lock().await = String::new();
                core.publish_snapshot().await;
                eprintln!("[sea-linkd] connected to Cloudflare relay");

                let (mut ws_sink, mut ws_rx) = ws_stream.split();
                push_guard_to_relay(&core, true).await;

                // Static "ping" is handled by Cloudflare WebSocket Hibernation auto-response (0 DO wakeups!)
                let mut ping_tick = tokio::time::interval(Duration::from_secs(45));
                let mut guard_tick = tokio::time::interval(Duration::from_secs(30));
                loop {
                    tokio::select! {
                        Some(out_msg) = ws_out_rx.recv() => {
                            if ws_sink.send(Message::Text(out_msg.into())).await.is_err() {
                                break;
                            }
                        }
                        incoming = ws_rx.next() => {
                            match incoming {
                                Some(Ok(Message::Text(txt))) => {
                                    handle_relay_message(&core, &txt, &last_ping_sent).await;
                                }
                                Some(Ok(Message::Ping(d))) => {
                                    let _ = ws_sink.send(Message::Pong(d)).await;
                                }
                                Some(Ok(Message::Close(_))) | None | Some(Err(_)) => break,
                                _ => {}
                            }
                        }
                        _ = ping_tick.tick() => {
                            *last_ping_sent.lock().await = Some(Instant::now());
                            if ws_sink.send(Message::Text("ping".into())).await.is_err() {
                                break;
                            }
                        }
                        _ = guard_tick.tick() => {
                            push_guard_to_relay(&core, false).await;
                        }
                    }
                }
            }
            Ok(Err(e)) => {
                *core.last_error.lock().await = format!("Relay connect error: {e}");
            }
            Err(_) => {
                *core.last_error.lock().await = "Relay connect timed out".into();
            }
        }

        *core.relay_connected.lock().await = false;
        core.publish_snapshot().await;
        tokio::time::sleep(backoff).await;
        backoff = (backoff * 2).min(Duration::from_secs(15));
    }
}

async fn run_adb_reverse_watcher(cast_port: u16) {
    loop {
        let _ = Command::new("adb")
            .args(["reverse", &format!("tcp:{cast_port}"), &format!("tcp:{cast_port}")])
            .output()
            .await;
        tokio::time::sleep(Duration::from_secs(4)).await;
    }
}

async fn handle_local_request(core: &Arc<SharedCore>, req: LocalRequest) -> LocalResponse {
    match req {
        LocalRequest::Status => LocalResponse {
            ok: true,
            error: None,
            message: None,
            snapshot: Some(core.snap_tx.borrow().clone()),
        },
        LocalRequest::Watch => LocalResponse {
            ok: true,
            error: None,
            message: None,
            snapshot: Some(core.snap_tx.borrow().clone()),
        },
        LocalRequest::PairStart => {
            let cfg = core.cfg.lock().await.clone();
            let code = generate_pair_code();
            let lan_addrs = detect_lan_ips();
            let client = reqwest::Client::builder()
                .timeout(Duration::from_secs(8))
                .build()
                .unwrap();
            let create_url = format!("{}/v2/pair/create", cfg.relay_url.trim_end_matches('/'));
            let payload = serde_json::json!({
                "code": code,
                "room_id": cfg.room_id,
                "room_token": cfg.room_token,
                "room_secret_b64": cfg.room_secret_b64,
                "desktop_id": cfg.device_id,
                "desktop_name": cfg.device_name,
                "lan_addrs": lan_addrs,
            });
            match client.post(&create_url).json(&payload).send().await {
                Ok(resp) if resp.status().is_success() => {
                    let qr_uri = format!(
                        "sealink://pair?relay={}&code={}",
                        sea_link::url_encode(&cfg.relay_url),
                        code
                    );
                    let png = qr_png_path();
                    let _ = Command::new("qrencode")
                        .args(["-o", &png.to_string_lossy(), "-s", "8", "-m", "2", &qr_uri])
                        .status()
                        .await;
                    let info = PairingInfo {
                        active: true,
                        code: code.clone(),
                        qr_uri,
                        qr_png: png.to_string_lossy().to_string(),
                        expires_at_ms: now_ms() + 120_000,
                    };
                    *core.pairing.lock().await = info;
                    core.publish_snapshot().await;
                    LocalResponse {
                        ok: true,
                        error: None,
                        message: Some(format!("Pairing code {code} ready")),
                        snapshot: Some(core.snap_tx.borrow().clone()),
                    }
                }
                Ok(resp) => LocalResponse::err(format!("Relay HTTP {}", resp.status())),
                Err(e) => LocalResponse::err(format!("Relay unreachable: {e}")),
            }
        }
        LocalRequest::PairCancel => {
            core.pairing.lock().await.active = false;
            core.publish_snapshot().await;
            LocalResponse {
                ok: true,
                error: None,
                message: Some("Pairing cancelled".into()),
                snapshot: Some(core.snap_tx.borrow().clone()),
            }
        }
        LocalRequest::Ring { device_id, start } => {
            let res = core
                .send_e2ee(&device_id, &serde_json::json!({ "type": "ring", "start": start }))
                .await;
            match res {
                Ok(()) => LocalResponse {
                    ok: true,
                    error: None,
                    message: Some("Ring sent".into()),
                    snapshot: None,
                },
                Err(e) => LocalResponse::err(e),
            }
        }
        LocalRequest::SendClipboard { device_id, text } => {
            let res = core
                .send_e2ee(&device_id, &serde_json::json!({ "type": "clipboard", "text": text }))
                .await;
            match res {
                Ok(()) => LocalResponse {
                    ok: true,
                    error: None,
                    message: Some("Clipboard sent".into()),
                    snapshot: None,
                },
                Err(e) => LocalResponse::err(e),
            }
        }
        LocalRequest::OpenUrl { device_id, url } => {
            let res = core
                .send_e2ee(&device_id, &serde_json::json!({ "type": "open_url", "url": url }))
                .await;
            match res {
                Ok(()) => LocalResponse {
                    ok: true,
                    error: None,
                    message: Some("URL sent".into()),
                    snapshot: None,
                },
                Err(e) => LocalResponse::err(e),
            }
        }
        LocalRequest::StartCast {
            device_id,
            max_dim,
            fps,
            bitrate_kbps,
            hevc,
            audio,
        } => {
            let cfg = core.cfg.lock().await.clone();
            let lan_addrs = detect_lan_ips();
            let res = core
                .send_e2ee(
                    &device_id,
                    &serde_json::json!({
                        "type": "cast_start",
                        "lan_addrs": lan_addrs,
                        "cast_port": cfg.cast_port,
                        "max_dim": max_dim,
                        "fps": fps,
                        "bitrate_kbps": bitrate_kbps,
                        "hevc": hevc,
                        "audio": audio,
                    }),
                )
                .await;
            match res {
                Ok(()) => LocalResponse {
                    ok: true,
                    error: None,
                    message: Some("Cast requested".into()),
                    snapshot: None,
                },
                Err(e) => LocalResponse::err(e),
            }
        }
        LocalRequest::StopCast { device_id } => {
            let _ = core
                .send_e2ee(&device_id, &serde_json::json!({ "type": "cast_stop" }))
                .await;
            LocalResponse {
                ok: true,
                error: None,
                message: Some("Cast stopped".into()),
                snapshot: None,
            }
        }
        LocalRequest::PcAction { action } => {
            let (ok, msg) = execute_pc_action(&action).await;
            LocalResponse {
                ok,
                error: if ok { None } else { Some(msg.clone()) },
                message: if ok { Some(msg) } else { None },
                snapshot: None,
            }
        }
        LocalRequest::Unpair { device_id } => {
            {
                let mut cfg = core.cfg.lock().await;
                cfg.paired_peers.remove(&device_id);
                let _ = cfg.save();
            }
            core.peers.lock().await.remove(&device_id);
            core.publish_snapshot().await;
            LocalResponse {
                ok: true,
                error: None,
                message: Some("Device removed".into()),
                snapshot: Some(core.snap_tx.borrow().clone()),
            }
        }
        LocalRequest::PushApkUsb => {
            let Some(apk) = find_latest_apk() else {
                return LocalResponse::err("No built APK found — build android/sea-phone-android first");
            };
            let out = Command::new("adb").arg("devices").output().await;
            let Ok(out) = out else {
                return LocalResponse::err("adb not installed");
            };
            let serials: Vec<String> = String::from_utf8_lossy(&out.stdout)
                .lines()
                .skip(1)
                .filter_map(|l| {
                    let mut sp = l.split_whitespace();
                    let s = sp.next()?;
                    let st = sp.next()?;
                    if st == "device" { Some(s.to_string()) } else { None }
                })
                .collect();
            if serials.is_empty() {
                return LocalResponse::err("No USB Android phone detected via adb");
            }
            let mut installed = 0usize;
            for ser in &serials {
                if Command::new("adb")
                    .args(["-s", ser, "install", "-r", &apk.to_string_lossy()])
                    .status()
                    .await
                    .is_ok_and(|s| s.success())
                {
                    let _ = Command::new("adb")
                        .args(["-s", ser, "shell", "am", "start", "-n", "tech.miyukivigil.seaphone/.MainActivity"])
                        .status()
                        .await;
                    installed += 1;
                }
            }
            LocalResponse {
                ok: installed > 0,
                error: if installed == 0 { Some("adb install failed".into()) } else { None },
                message: Some(format!("Installed Sea Link APK on {installed}/{} USB phone(s)", serials.len())),
                snapshot: None,
            }
        }
        LocalRequest::ServeApkOta { push_to_phones } => {
            let Some(apk) = find_latest_apk() else {
                return LocalResponse::err("No built APK found");
            };
            let ip = detect_lan_ips().into_iter().next().unwrap_or_else(|| "127.0.0.1".into());
            let ota_port: u16 = 17175;
            let url = format!("http://{ip}:{ota_port}/sea-link.apk");
            let rt = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
            let png = format!("{rt}/sea-link-apk.png");
            let _ = Command::new("qrencode")
                .args(["-o", &png, "-s", "7", "-m", "2", &url])
                .status()
                .await;

            // Spawn 3-minute one-shot HTTP server serving the APK over LAN Wi-Fi
            let apk_path = apk.clone();
            tokio::spawn(async move {
                let Ok(listener) = tokio::net::TcpListener::bind(("0.0.0.0", ota_port)).await else {
                    return;
                };
                let deadline = Instant::now() + Duration::from_secs(180);
                while Instant::now() < deadline {
                    let rem = deadline.saturating_duration_since(Instant::now());
                    let Ok(Ok((mut stream, _))) = tokio::time::timeout(rem, listener.accept()).await else {
                        break;
                    };
                    let p = apk_path.clone();
                    tokio::spawn(async move {
                        let mut req_buf = [0u8; 1024];
                        let _ = tokio::io::AsyncReadExt::read(&mut stream, &mut req_buf).await;
                        if let Ok(bytes) = tokio::fs::read(&p).await {
                            let hdr = format!(
                                "HTTP/1.1 200 OK\r\nContent-Type: application/vnd.android.package-archive\r\nContent-Disposition: attachment; filename=\"sea-link.apk\"\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                                bytes.len()
                            );
                            let _ = stream.write_all(hdr.as_bytes()).await;
                            let _ = stream.write_all(&bytes).await;
                        }
                    });
                }
            });

            if push_to_phones {
                let _ = core
                    .send_e2ee("*", &serde_json::json!({ "type": "open_url", "url": url }))
                    .await;
            }
            LocalResponse {
                ok: true,
                error: None,
                message: Some(url),
                snapshot: None,
            }
        }
    }
}

async fn handle_local_client(core: Arc<SharedCore>, stream: UnixStream) {
    let (r, mut w) = stream.into_split();
    let mut reader = BufReader::new(r);
    let mut line = String::new();

    if let Ok(n) = reader.read_line(&mut line).await {
        if n == 0 {
            return;
        }
        let req: LocalRequest = match serde_json::from_str(line.trim()) {
            Ok(r) => r,
            Err(e) => {
                let err = serde_json::to_string(&LocalResponse::err(e.to_string())).unwrap();
                let _ = w.write_all(format!("{err}\n").as_bytes()).await;
                return;
            }
        };

        if matches!(req, LocalRequest::Watch) {
            let mut rx = core.snap_tx.subscribe();
            loop {
                let snap = rx.borrow_and_update().clone();
                if let Ok(mut json) = serde_json::to_string(&snap) {
                    json.push('\n');
                    if w.write_all(json.as_bytes()).await.is_err() {
                        break;
                    }
                }
                if rx.changed().await.is_err() {
                    break;
                }
            }
            return;
        }

        let resp = handle_local_request(&core, req).await;
        if let Ok(mut json) = serde_json::to_string(&resp) {
            json.push('\n');
            let _ = w.write_all(json.as_bytes()).await;
        }
    }
}

#[tokio::main]
async fn main() {
    let cfg = LinkConfig::load_or_create();
    let cast_port = cfg.cast_port;
    let sock = socket_path();
    if let Some(parent) = sock.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if sock.exists() {
        let _ = fs::remove_file(&sock);
    }

    let listener = UnixListener::bind(&sock).expect("bind sea-linkd socket");
    let _ = fs::set_permissions(&sock, fs::Permissions::from_mode(0o600));

    let (snap_tx, _) = watch::channel(LinkSnapshot::default());
    let (ws_out_tx, ws_out_rx) = mpsc::unbounded_channel();

    let core = Arc::new(SharedCore {
        cfg: Mutex::new(cfg),
        peers: Mutex::new(BTreeMap::new()),
        pairing: Mutex::new(PairingInfo::default()),
        relay_connected: Mutex::new(false),
        relay_rtt_ms: Mutex::new(0),
        last_error: Mutex::new(String::new()),
        snap_tx,
        ws_out_tx,
        nudges: Mutex::new(NudgeTracker {
            last_day: String::new(),
            winddown_sent_day: String::new(),
            low_pool_sent_day: String::new(),
        }),
        sync_dedupe: Mutex::new(SyncDedupe::default()),
    });
    core.publish_snapshot().await;

    tokio::spawn(run_relay_loop(Arc::clone(&core), ws_out_rx));
    tokio::spawn(run_adb_reverse_watcher(cast_port));

    eprintln!("[sea-linkd] listening on {}", sock.display());

    loop {
        if let Ok((stream, _)) = listener.accept().await {
            let c = Arc::clone(&core);
            tokio::spawn(handle_local_client(c, stream));
        }
    }
}
