use sea_guard::{
    CustomRewardItem, GuardPolicy, GuardRequest, GuardResponse, GuardRewards, GuardStatus,
    GuardUsage, RewardHistoryEntry, apply_hosts_file, evaluate_status_full, local_is_weekend,
    local_time_and_day, matches_desktop_app, matches_url, now_ms, system_socket_path,
    user_socket_path, verify_master_key,
};
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::{UnixListener, UnixStream};
use tokio::process::Command;
use tokio::sync::Mutex;

struct DaemonConfig {
    policy_path: PathBuf,
    usage_path: PathBuf,
    rewards_path: PathBuf,
    socket_path: PathBuf,
    hosts_path: Option<PathBuf>,
    overlay_trigger_path: PathBuf,
}

struct DaemonState {
    cfg: DaemonConfig,
    policy: GuardPolicy,
    usage: GuardUsage,
    rewards: GuardRewards,
    last_hosts_locked: Option<bool>,
    last_day_was_weekend: bool,
}

impl DaemonState {
    fn ensure_day(&mut self) -> (u16, String) {
        let (now_min, day) = local_time_and_day(self.policy.reset_hour);
        let today_weekend = local_is_weekend();
        if self.usage.day != day {
            // Settle yesterday's Clean Streak, Tide Pearls, Recovery Quest & 14-day history!
            if !self.usage.day.is_empty() {
                let prev_day = self.usage.day.clone();
                let prev_used = self.usage.total_secs();
                self.rewards.settle_day_full(
                    &prev_day,
                    prev_used,
                    self.policy.daily_limit_secs,
                    self.last_day_was_weekend,
                    &day,
                );
                self.save_rewards();
            }
            self.usage = GuardUsage::for_day(day.clone());
            self.save_usage();
        }
        self.last_day_was_weekend = today_weekend;
        (now_min, day)
    }

    fn status(&mut self) -> GuardStatus {
        let (now_min, _) = self.ensure_day();
        evaluate_status_full(
            &self.policy,
            &self.usage,
            &self.rewards,
            now_min,
            local_is_weekend(),
            now_ms(),
        )
    }

    fn save_rewards(&self) {
        if let Some(parent) = self.cfg.rewards_path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if let Ok(json) = serde_json::to_string_pretty(&self.rewards) {
            let tmp = self.cfg.rewards_path.with_extension("tmp");
            if fs::write(&tmp, &json).is_ok() {
                let _ = fs::set_permissions(&tmp, fs::Permissions::from_mode(0o600));
                let _ = fs::rename(&tmp, &self.cfg.rewards_path);
            }
        }
    }

    fn save_policy(&self) {
        if let Some(parent) = self.cfg.policy_path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if let Ok(json) = serde_json::to_string_pretty(&self.policy) {
            let tmp = self.cfg.policy_path.with_extension("tmp");
            if fs::write(&tmp, &json).is_ok() {
                let _ = fs::set_permissions(&tmp, fs::Permissions::from_mode(0o600));
                let _ = fs::rename(&tmp, &self.cfg.policy_path);
            }
        }
    }

    fn save_usage(&self) {
        if let Some(parent) = self.cfg.usage_path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if let Ok(json) = serde_json::to_string_pretty(&self.usage) {
            let tmp = self.cfg.usage_path.with_extension("tmp");
            if fs::write(&tmp, &json).is_ok() {
                let _ = fs::set_permissions(&tmp, fs::Permissions::from_mode(0o600));
                let _ = fs::rename(&tmp, &self.cfg.usage_path);
            }
        }
    }

    fn sync_hosts_if_needed(&mut self, locked: bool) {
        let Some(ref hosts_path) = self.cfg.hosts_path else {
            return;
        };
        let active = locked && self.policy.enabled;
        if self.last_hosts_locked == Some(active) {
            return;
        }
        match apply_hosts_file(hosts_path, &self.policy.domains, active) {
            Ok(changed) => {
                self.last_hosts_locked = Some(active);
                if changed {
                    eprintln!("[sea-guardd] updated {} (locked={})", hosts_path.display(), active);
                    let _ = std::process::Command::new("resolvectl")
                        .arg("flush-caches")
                        .status();
                }
            }
            Err(e) => {
                eprintln!("[sea-guardd] cannot update {}: {e}", hosts_path.display());
            }
        }
    }

    fn write_overlay_event(&self, target: &str, status: &GuardStatus) {
        if let Some(parent) = self.cfg.overlay_trigger_path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let payload = serde_json::json!({
            "ts": sea_guard::now_ms(),
            "target": target,
            "reason": status.reason,
            "curfew_end": status.curfew_end,
            "total_used_secs": status.total_used_secs,
            "daily_limit_secs": status.daily_limit_secs,
        });
        let _ = fs::write(&self.cfg.overlay_trigger_path, payload.to_string());
    }
}

fn is_root() -> bool {
    // Check effective UID via /proc/self/status (avoids unsafe libc calls)
    if let Ok(status) = fs::read_to_string("/proc/self/status") {
        for line in status.lines() {
            if let Some(rest) = line.strip_prefix("Uid:") {
                if let Some(euid) = rest.split_whitespace().nth(1) {
                    return euid == "0";
                }
            }
        }
    }
    false
}

fn build_config() -> DaemonConfig {
    let root = is_root();
    let policy_path = if let Ok(p) = std::env::var("SEA_GUARD_POLICY") {
        PathBuf::from(p)
    } else if root {
        PathBuf::from("/etc/sea-guard/policy.json")
    } else {
        let base = std::env::var("XDG_CONFIG_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|_| {
                PathBuf::from(std::env::var("HOME").unwrap_or_else(|_| "/tmp".into()))
                    .join(".config")
            });
        base.join("sea-guard").join("policy.json")
    };

    let usage_path = if let Ok(p) = std::env::var("SEA_GUARD_USAGE") {
        PathBuf::from(p)
    } else if root {
        PathBuf::from("/var/lib/sea-guard/usage.json")
    } else {
        let base = std::env::var("XDG_STATE_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|_| {
                PathBuf::from(std::env::var("HOME").unwrap_or_else(|_| "/tmp".into()))
                    .join(".local/state")
            });
        base.join("sea-guard").join("usage.json")
    };

    let socket_path = if let Ok(s) = std::env::var("SEA_GUARD_SOCKET") {
        PathBuf::from(s)
    } else if root {
        system_socket_path()
    } else {
        user_socket_path()
    };

    let hosts_path = if let Ok(h) = std::env::var("SEA_GUARD_HOSTS") {
        if h.is_empty() { None } else { Some(PathBuf::from(h)) }
    } else if root {
        Some(PathBuf::from("/etc/hosts"))
    } else {
        None
    };

    let overlay_trigger_path = PathBuf::from(
        std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into()),
    )
    .join("sea-guard")
    .join("last-block.json");

    let rewards_path = usage_path
        .parent()
        .unwrap_or_else(|| Path::new("/var/lib/sea-guard"))
        .join("rewards.json");

    DaemonConfig {
        policy_path,
        usage_path,
        rewards_path,
        socket_path,
        hosts_path,
        overlay_trigger_path,
    }
}

fn load_or_default_rewards(path: &Path) -> GuardRewards {
    if let Ok(raw) = fs::read_to_string(path) {
        if let Ok(r) = serde_json::from_str::<GuardRewards>(&raw) {
            return r;
        }
    }
    GuardRewards::default()
}

fn load_or_default_policy(path: &Path) -> GuardPolicy {
    if let Ok(raw) = fs::read_to_string(path) {
        if let Ok(mut p) = serde_json::from_str::<GuardPolicy>(&raw) {
            p.normalize();
            return p;
        }
    }
    let mut p = GuardPolicy::default();
    p.normalize();
    p
}

fn load_or_default_usage(path: &Path, reset_hour: u8) -> GuardUsage {
    let (_, today) = local_time_and_day(reset_hour);
    if let Ok(raw) = fs::read_to_string(path) {
        if let Ok(u) = serde_json::from_str::<GuardUsage>(&raw) {
            if u.day == today {
                return u;
            }
        }
    }
    GuardUsage::for_day(today)
}

async fn handle_client(stream: UnixStream, state: Arc<Mutex<DaemonState>>) {
    let (read_half, mut write_half) = stream.into_split();
    let mut reader = BufReader::new(read_half);
    let mut line = String::new();

    while let Ok(n) = reader.read_line(&mut line).await {
        if n == 0 {
            break;
        }
        let trimmed = line.trim();
        if trimmed.is_empty() {
            line.clear();
            continue;
        }
        let resp = match serde_json::from_str::<GuardRequest>(trimmed) {
            Ok(req) => process_request(req, &state).await,
            Err(e) => GuardResponse::err(format!("invalid request: {e}")),
        };
        if let Ok(mut out) = serde_json::to_string(&resp) {
            out.push('\n');
            if write_half.write_all(out.as_bytes()).await.is_err() {
                break;
            }
        }
        line.clear();
    }
}

async fn process_request(req: GuardRequest, state: &Arc<Mutex<DaemonState>>) -> GuardResponse {
    let mut st = state.lock().await;
    match req {
        GuardRequest::Status => {
            let status = st.status();
            st.sync_hosts_if_needed(status.locked);
            GuardResponse {
                ok: true,
                error: None,
                status: Some(status),
                policy: Some(st.policy.clone()),
                rewards: Some(st.rewards.clone()),
            }
        }
        GuardRequest::GetPolicy => {
            let status = st.status();
            GuardResponse {
                ok: true,
                error: None,
                status: Some(status),
                policy: Some(st.policy.clone()),
                rewards: Some(st.rewards.clone()),
            }
        }
        GuardRequest::SyncUsage { day, devices } => {
            st.ensure_day();
            st.usage.merge_from(&day, &devices);
            st.save_usage();
            let status = st.status();
            st.sync_hosts_if_needed(status.locked);
            GuardResponse {
                ok: true,
                error: None,
                status: Some(status),
                policy: None,
                rewards: None,
            }
        }
        GuardRequest::BrowserHeartbeat {
            domain,
            url,
            delta_secs,
        } => {
            st.ensure_day();
            let matched = matches_url(&url, &st.policy.domains, &st.policy.url_paths)
                || sea_guard::matches_domain(&domain, &st.policy.domains);
            if matched && st.policy.enabled {
                let status_before = st.status();
                if !status_before.locked {
                    let clamped = delta_secs.min(10);
                    st.usage.add_device_secs("desktop", clamped);
                    st.save_usage();
                } else {
                    st.write_overlay_event(&domain, &status_before);
                }
            }
            let status = st.status();
            st.sync_hosts_if_needed(status.locked);
            GuardResponse {
                ok: true,
                error: None,
                status: Some(status),
                policy: None,
                rewards: None,
            }
        }
        GuardRequest::UpdatePolicy {
            mut policy,
            master_key,
        } => {
            policy.normalize();
            let ratchet_ok = st.policy.is_ratchet_allowed(&policy);
            if !ratchet_ok {
                if st.policy.master_key_hash.is_empty() {
                    // Not yet locked with a master key (dry-run / initial setup).
                } else {
                    let valid = master_key
                        .as_deref()
                        .is_some_and(|k| verify_master_key(k, &st.policy.master_key_hash));
                    if !valid {
                        return GuardResponse::err(
                            "Master key required to loosen limits or disable Sea Guard",
                        );
                    }
                }
            }
            // Preserve master_key_hash if caller left it blank
            if policy.master_key_hash.is_empty() && !st.policy.master_key_hash.is_empty() {
                policy.master_key_hash = st.policy.master_key_hash.clone();
            }
            policy.version = st.policy.version.saturating_add(1);
            st.policy = policy;
            st.last_hosts_locked = None; // force hosts re-sync
            st.save_policy();
            let status = st.status();
            st.sync_hosts_if_needed(status.locked);
            GuardResponse {
                ok: true,
                error: None,
                status: Some(status),
                policy: Some(st.policy.clone()),
                rewards: Some(st.rewards.clone()),
            }
        }
        GuardRequest::ProvisionMasterKey { master_key_hash } => {
            if !st.policy.master_key_hash.is_empty() {
                return GuardResponse::err("Master key is already provisioned");
            }
            if !master_key_hash.starts_with("pbkdf2_sha256$") {
                return GuardResponse::err("Invalid master key hash format");
            }
            st.policy.master_key_hash = master_key_hash;
            st.policy.version = st.policy.version.saturating_add(1);
            st.save_policy();
            let status = st.status();
            GuardResponse {
                ok: true,
                error: None,
                status: Some(status),
                policy: Some(st.policy.clone()),
                rewards: None,
            }
        }
        GuardRequest::VerifyKey { master_key } => {
            let ok = !st.policy.master_key_hash.is_empty()
                && verify_master_key(&master_key, &st.policy.master_key_hash);
            GuardResponse {
                ok,
                error: if ok {
                    None
                } else {
                    Some("Invalid master key".into())
                },
                status: None,
                policy: None,
                rewards: None,
            }
        }
        GuardRequest::RedeemReward { reward_id } => {
            let status_now = st.status();
            let item = st.rewards.catalog.iter().find(|r| r.id == reward_id).cloned();
            let Some(item) = item else {
                return GuardResponse::err("Unknown reward");
            };
            if st.rewards.pearls < item.cost_pearls {
                return GuardResponse::err(format!(
                    "Need {} Pearls (you have {})",
                    item.cost_pearls, st.rewards.pearls
                ));
            }
            if item.id == "pass15" {
                if status_now.curfew_active {
                    return GuardResponse::err("Daytime Pass cannot be used during night curfew");
                }
                if st.rewards.effective_bonus_secs(&status_now.day) > 0 {
                    return GuardResponse::err("Already used +15m Daytime Pass today");
                }
                st.rewards.bonus_day = status_now.day.clone();
                st.rewards.bonus_secs_today = 900;
            } else if item.id == "shield" {
                st.rewards.streak_shields = st.rewards.streak_shields.saturating_add(1);
            }
            st.rewards.pearls -= item.cost_pearls;
            st.rewards.history.insert(
                0,
                RewardHistoryEntry {
                    day: status_now.day.clone(),
                    label: format!("Redeemed: {} (-{} Pearls)", item.title, item.cost_pearls),
                    pearls_delta: -(item.cost_pearls as i64),
                    used_secs: status_now.total_used_secs,
                },
            );
            st.rewards.history.truncate(30);
            st.save_rewards();
            let status = st.status();
            st.sync_hosts_if_needed(status.locked);
            GuardResponse {
                ok: true,
                error: None,
                status: Some(status),
                policy: None,
                rewards: Some(st.rewards.clone()),
            }
        }
        GuardRequest::AddCustomReward { title, cost_pearls } => {
            let clean = title.trim().to_string();
            if clean.is_empty() || cost_pearls == 0 {
                return GuardResponse::err("Provide a reward title and Pearl cost > 0");
            }
            let id = format!("custom_{}", sea_guard::now_ms());
            st.rewards.catalog.push(CustomRewardItem {
                id,
                title: clean,
                cost_pearls,
            });
            st.save_rewards();
            let status = st.status();
            GuardResponse {
                ok: true,
                error: None,
                status: Some(status),
                policy: None,
                rewards: Some(st.rewards.clone()),
            }
        }
        GuardRequest::InfoPeek => {
            let status_now = st.status();
            if status_now.peek_active {
                return GuardResponse {
                    ok: true,
                    error: None,
                    status: Some(status_now),
                    policy: None,
                    rewards: Some(st.rewards.clone()),
                };
            }
            if status_now.peeks_left_today == 0 {
                return GuardResponse::err("No 5-minute Info Peeks left today");
            }
            if st.rewards.peek_day != status_now.day {
                st.rewards.peek_day = status_now.day.clone();
                st.rewards.peeks_used_today = 0;
            }
            st.rewards.peeks_used_today = st.rewards.peeks_used_today.saturating_add(1);
            st.rewards.peek_until_ms = now_ms() + 5 * 60 * 1000;
            st.save_rewards();
            let status = st.status();
            st.last_hosts_locked = None;
            st.sync_hosts_if_needed(status.locked);
            GuardResponse {
                ok: true,
                error: None,
                status: Some(status),
                policy: None,
                rewards: Some(st.rewards.clone()),
            }
        }
        GuardRequest::TurnAway => {
            let (_, day) = st.ensure_day();
            match st.rewards.record_turn_away(&day) {
                Ok(_) => {
                    st.save_rewards();
                    let status = st.status();
                    GuardResponse {
                        ok: true,
                        error: None,
                        status: Some(status),
                        policy: None,
                        rewards: Some(st.rewards.clone()),
                    }
                }
                Err(msg) => {
                    let status = st.status();
                    GuardResponse {
                        ok: false,
                        error: Some(msg),
                        status: Some(status),
                        policy: None,
                        rewards: Some(st.rewards.clone()),
                    }
                }
            }
        }
        GuardRequest::MicroTimerWin => {
            let (_, day) = st.ensure_day();
            match st.rewards.record_micro_timer_win(&day) {
                Ok(_) => {
                    st.save_rewards();
                    let status = st.status();
                    GuardResponse {
                        ok: true,
                        error: None,
                        status: Some(status),
                        policy: None,
                        rewards: Some(st.rewards.clone()),
                    }
                }
                Err(msg) => {
                    let status = st.status();
                    GuardResponse {
                        ok: false,
                        error: Some(msg),
                        status: Some(status),
                        policy: None,
                        rewards: Some(st.rewards.clone()),
                    }
                }
            }
        }
        GuardRequest::FocusComplete { mins } => {
            let (_, day) = st.ensure_day();
            let _ = st.rewards.record_focus_complete(&day, mins);
            st.save_rewards();
            let status = st.status();
            GuardResponse {
                ok: true,
                error: None,
                status: Some(status),
                policy: None,
                rewards: Some(st.rewards.clone()),
            }
        }
        GuardRequest::PinReward { reward_id } => {
            let exists = st.rewards.catalog.iter().any(|r| r.id == reward_id);
            if !exists {
                return GuardResponse::err("Unknown reward id to pin");
            }
            st.rewards.pinned_reward_id = reward_id;
            st.save_rewards();
            let status = st.status();
            GuardResponse {
                ok: true,
                error: None,
                status: Some(status),
                policy: None,
                rewards: Some(st.rewards.clone()),
            }
        }
    }
}

fn discover_hyprland_env() -> Option<(String, String)> {
    if let (Ok(sig), Ok(rt)) = (
        std::env::var("HYPRLAND_INSTANCE_SIGNATURE"),
        std::env::var("XDG_RUNTIME_DIR"),
    ) {
        if !sig.is_empty() && !rt.is_empty() {
            return Some((rt, sig));
        }
    }
    let users = fs::read_dir("/run/user").ok()?;
    for u in users.flatten() {
        let rt = u.path();
        let hypr_dir = rt.join("hypr");
        let Ok(instances) = fs::read_dir(&hypr_dir) else {
            continue;
        };
        for inst in instances.flatten() {
            let p = inst.path();
            if p.join(".socket.sock").exists() {
                if let (Some(rt_s), Some(sig_s)) = (rt.to_str(), inst.file_name().to_str()) {
                    return Some((rt_s.to_string(), sig_s.to_string()));
                }
            }
        }
    }
    None
}

fn is_browser_class(class_name: &str) -> bool {
    let c = class_name.to_lowercase();
    c.contains("firefox")
        || c.contains("zen")
        || c.contains("chrom")
        || c.contains("brave")
        || c.contains("vivaldi")
        || c.contains("librewolf")
        || c.contains("floorp")
        || c.contains("opera")
        || c.contains("edge")
}

/// Fallback website detector using browser window titles so Firefox/Chrome
/// doomscrolling (e.g. "Home / X — Mozilla Firefox") is tracked even without
/// a browser extension installed. Explicitly ignores WhatsApp.
fn matches_browser_title(title: &str, domains: &[String]) -> Option<String> {
    let t = title.to_lowercase();
    if t.is_empty() || t.contains("whatsapp") {
        return None;
    }
    let rules: &[(&str, &[&str])] = &[
        ("x.com", &[" / x", "on x:", "on x —", "on x -", "twitter"]),
        ("twitter.com", &["twitter", " / x"]),
        ("tiktok.com", &["tiktok"]),
        ("instagram.com", &["instagram"]),
        ("threads.net", &["threads"]),
        ("facebook.com", &["facebook"]),
        ("reddit.com", &["reddit"]),
        ("youtube.com", &["youtube"]),
        ("twitch.tv", &["twitch"]),
        ("discord.com", &["discord"]),
        ("pinterest.com", &["pinterest"]),
        ("bsky.app", &["bluesky"]),
        ("tumblr.com", &["tumblr"]),
        ("9gag.com", &["9gag"]),
        ("xiaohongshu.com", &["xiaohongshu", "小红书", "rednote"]),
        ("bilibili.com", &["bilibili", "哔哩哔哩"]),
        ("douyin.com", &["douyin", "抖音"]),
        ("weibo.com", &["weibo", "微博"]),
        ("netflix.com", &["netflix"]),
        ("crunchyroll.com", &["crunchyroll"]),
        ("kick.com", &["kick.com", " - kick"]),
        ("imgur.com", &["imgur"]),
        ("quora.com", &["quora"]),
        ("web.telegram.org", &["telegram web"]),
    ];
    for (dom, needles) in rules {
        let dom_blocked = domains.iter().any(|d| d == dom);
        if !dom_blocked {
            continue;
        }
        if needles.iter().any(|n| t.contains(n)) {
            return Some((*dom).to_string());
        }
    }
    None
}

async fn hyprland_active_window() -> Option<(String, String, String)> {
    let mut cmd = Command::new("hyprctl");
    cmd.args(["activewindow", "-j"]);
    if let Some((rt, sig)) = discover_hyprland_env() {
        cmd.env("XDG_RUNTIME_DIR", rt);
        cmd.env("HYPRLAND_INSTANCE_SIGNATURE", sig);
    }
    let out = cmd.output().await.ok()?;
    if !out.status.success() {
        return None;
    }
    let val: serde_json::Value = serde_json::from_slice(&out.stdout).ok()?;
    let class = val.get("class")?.as_str()?.to_string();
    let title = val
        .get("title")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let addr = val
        .get("address")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    Some((class, title, addr))
}

async fn close_hyprland_window(addr: &str) {
    if addr.is_empty() {
        return;
    }
    let mut cmd = Command::new("hyprctl");
    cmd.args(["dispatch", "closewindow", &format!("address:{addr}")]);
    if let Some((rt, sig)) = discover_hyprland_env() {
        cmd.env("XDG_RUNTIME_DIR", rt);
        cmd.env("HYPRLAND_INSTANCE_SIGNATURE", sig);
    }
    let _ = cmd.output().await;
}

#[tokio::main]
async fn main() {
    let cfg = build_config();
    let policy = load_or_default_policy(&cfg.policy_path);
    let usage = load_or_default_usage(&cfg.usage_path, policy.reset_hour);
    let rewards = load_or_default_rewards(&cfg.rewards_path);

    if let Some(parent) = cfg.socket_path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if cfg.socket_path.exists() {
        let _ = fs::remove_file(&cfg.socket_path);
    }

    let listener = UnixListener::bind(&cfg.socket_path).expect("bind sea-guardd socket");
    let _ = fs::set_permissions(&cfg.socket_path, fs::Permissions::from_mode(0o666));

    eprintln!(
        "[sea-guardd] listening on {} (policy={})",
        cfg.socket_path.display(),
        cfg.policy_path.display()
    );

    let state = Arc::new(Mutex::new(DaemonState {
        cfg,
        policy,
        usage,
        rewards,
        last_hosts_locked: None,
        last_day_was_weekend: local_is_weekend(),
    }));

    // Persist initial defaults if missing
    {
        let mut st = state.lock().await;
        st.save_policy();
        st.save_usage();
        st.save_rewards();
        let status = st.status();
        st.sync_hosts_if_needed(status.locked);
    }

    // Background 1s ticker: Hyprland active-window tracker + curfew/hosts enforcer
    let bg_state = Arc::clone(&state);
    tokio::spawn(async move {
        let mut save_tick = 0u32;
        loop {
            tokio::time::sleep(Duration::from_secs(1)).await;
            save_tick = save_tick.wrapping_add(1);

            let active_win = hyprland_active_window().await;
            let mut to_close: Option<(String, String, GuardStatus)> = None;

            {
                let mut st = bg_state.lock().await;
                let status = st.status();
                st.sync_hosts_if_needed(status.locked);

                if st.policy.enabled {
                    if let Some((ref class, ref title, ref addr)) = active_win {
                        let app_hit = matches_desktop_app(class, title, &st.policy.desktop_apps);
                        let browser_hit = if !app_hit && is_browser_class(class) {
                            matches_browser_title(title, &st.policy.domains)
                        } else {
                            None
                        };
                        if app_hit || browser_hit.is_some() {
                            let target_label = browser_hit.as_deref().unwrap_or(class);
                            if status.locked {
                                if app_hit {
                                    to_close = Some((addr.clone(), target_label.to_string(), status.clone()));
                                }
                                st.write_overlay_event(target_label, &status);
                            } else {
                                st.usage.add_device_secs("desktop", 1);
                                if save_tick % 5 == 0 {
                                    st.save_usage();
                                }
                            }
                        }
                    }
                }
            }

            if let Some((addr, class, status)) = to_close {
                eprintln!("[sea-guardd] blocking desktop app {class} ({})", status.reason);
                close_hyprland_window(&addr).await;
            }
        }
    });

    loop {
        match listener.accept().await {
            Ok((stream, _)) => {
                let s = Arc::clone(&state);
                tokio::spawn(handle_client(stream, s));
            }
            Err(e) => {
                eprintln!("[sea-guardd] accept error: {e}");
                tokio::time::sleep(Duration::from_millis(200)).await;
            }
        }
    }
}
