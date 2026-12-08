use base64::Engine;
use base64::engine::general_purpose::STANDARD as B64;
use rand::RngCore;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

pub const PBKDF2_ITERATIONS: u32 = 310_000;
const HOSTS_BEGIN: &str = "# BEGIN SEA-GUARD";
const HOSTS_END: &str = "# END SEA-GUARD";

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct GuardPolicy {
    #[serde(default = "default_version")]
    pub version: u64,
    #[serde(default = "default_true")]
    pub enabled: bool,
    /// Shared daily budget in seconds across all devices and blocked targets (default 3600 = 60m).
    #[serde(default = "default_daily_limit")]
    pub daily_limit_secs: u64,
    /// Night curfew start in minutes since midnight (default 19:00 = 1140).
    #[serde(default = "default_curfew_start")]
    pub curfew_start_min: u16,
    /// Night curfew end in minutes since midnight (default 07:00 = 420).
    #[serde(default = "default_curfew_end")]
    pub curfew_end_min: u16,
    /// Hour of day (0..23) when the daily usage counter resets (default 7 = 07:00).
    #[serde(default = "default_reset_hour")]
    pub reset_hour: u8,
    /// When true, Saturday & Sunday have no daily limit or curfew lock.
    #[serde(default = "default_true")]
    pub weekend_free: bool,
    /// Free 5-minute info peeks allowed per weekday (default 2) for quick lookups (e.g. Reddit/X troubleshooting).
    #[serde(default = "default_info_peeks")]
    pub info_peeks_per_day: u8,
    /// Desktop Hyprland window classes / titles / binary names (lowercase matched).
    #[serde(default)]
    pub desktop_apps: Vec<String>,
    /// Android package names to track & block.
    #[serde(default)]
    pub android_packages: Vec<String>,
    /// Website domains to track & block (e.g. "tiktok.com", "instagram.com").
    #[serde(default)]
    pub domains: Vec<String>,
    /// Specific URL path prefixes to track & block (e.g. "youtube.com/shorts").
    #[serde(default)]
    pub url_paths: Vec<String>,
    /// Salted PBKDF2-HMAC-SHA256 hash of the Master Key. Never plaintext.
    #[serde(default)]
    pub master_key_hash: String,
}

fn default_version() -> u64 {
    1
}
fn default_true() -> bool {
    true
}
fn default_daily_limit() -> u64 {
    3600
}
fn default_curfew_start() -> u16 {
    19 * 60
}
fn default_curfew_end() -> u16 {
    7 * 60
}
fn default_reset_hour() -> u8 {
    7
}
fn default_info_peeks() -> u8 {
    2
}

impl Default for GuardPolicy {
    fn default() -> Self {
        Self {
            version: 1,
            enabled: true,
            daily_limit_secs: 7200,
            curfew_start_min: 19 * 60,
            curfew_end_min: 7 * 60,
            reset_hour: 7,
            weekend_free: true,
            info_peeks_per_day: 2,
            desktop_apps: vec![],
            android_packages: vec![
                "com.zhiliaoapp.musically".into(),
                "com.ss.android.ugc.trill".into(),
                "com.instagram.android".into(),
                "com.reddit.frontpage".into(),
                "com.twitter.android".into(),
            ],
            domains: vec![
                "tiktok.com".into(),
                "instagram.com".into(),
                "reddit.com".into(),
                "x.com".into(),
                "twitter.com".into(),
            ],
            url_paths: vec![
                "youtube.com/shorts".into(),
                "instagram.com/reels".into(),
            ],
            master_key_hash: String::new(),
        }
    }
}

impl GuardPolicy {
    pub fn normalize(&mut self) {
        self.desktop_apps = norm_list(&self.desktop_apps);
        self.android_packages = norm_list(&self.android_packages);
        self.domains = self
            .domains
            .iter()
            .map(|d| normalize_domain(d))
            .filter(|d| !d.is_empty())
            .collect::<BTreeSet<_>>()
            .into_iter()
            .collect();
        self.url_paths = self
            .url_paths
            .iter()
            .map(|p| normalize_url_path(p))
            .filter(|p| !p.is_empty())
            .collect::<BTreeSet<_>>()
            .into_iter()
            .collect();
        self.curfew_start_min %= 1440;
        self.curfew_end_min %= 1440;
        self.reset_hour %= 24;
    }

    /// Returns true if `next` is strictly equal to or stricter than `self`
    /// (allowed without Master Key under the one-way ratchet rule).
    pub fn is_ratchet_allowed(&self, next: &GuardPolicy) -> bool {
        // Cannot disable once enabled.
        if self.enabled && !next.enabled {
            return false;
        }
        // Cannot enable weekend_free or increase info peeks without master key.
        if !self.weekend_free && next.weekend_free {
            return false;
        }
        if next.info_peeks_per_day > self.info_peeks_per_day {
            return false;
        }
        // Cannot increase daily budget.
        if next.daily_limit_secs > self.daily_limit_secs {
            return false;
        }
        // Cannot alter master_key_hash once set.
        if !self.master_key_hash.is_empty() && next.master_key_hash != self.master_key_hash {
            return false;
        }
        // Every minute locked under `self` curfew must remain locked under `next`.
        for m in 0..1440u16 {
            if is_in_curfew(m, self.curfew_start_min, self.curfew_end_min)
                && !is_in_curfew(m, next.curfew_start_min, next.curfew_end_min)
            {
                return false;
            }
        }
        // Cannot remove any blocked targets.
        if !is_superset(&next.desktop_apps, &self.desktop_apps)
            || !is_superset(&next.android_packages, &self.android_packages)
            || !is_superset(&next.domains, &self.domains)
            || !is_superset(&next.url_paths, &self.url_paths)
        {
            return false;
        }
        true
    }
}

fn norm_list(v: &[String]) -> Vec<String> {
    v.iter()
        .map(|s| s.trim().to_lowercase())
        .filter(|s| !s.is_empty())
        .collect::<BTreeSet<_>>()
        .into_iter()
        .collect()
}

fn is_superset(next: &[String], prev: &[String]) -> bool {
    let set: BTreeSet<String> = next.iter().map(|s| s.trim().to_lowercase()).collect();
    prev.iter()
        .map(|s| s.trim().to_lowercase())
        .all(|item| set.contains(&item))
}

pub fn normalize_domain(raw: &str) -> String {
    let s = raw.trim().to_lowercase();
    let s = s
        .strip_prefix("https://")
        .or_else(|| s.strip_prefix("http://"))
        .unwrap_or(&s);
    let host = s.split('/').next().unwrap_or("");
    let host = host.split(':').next().unwrap_or("");
    let host = host.strip_prefix("www.").unwrap_or(host);
    host.trim_matches('.').to_string()
}

pub fn normalize_url_path(raw: &str) -> String {
    let s = raw.trim().to_lowercase();
    let s = s
        .strip_prefix("https://")
        .or_else(|| s.strip_prefix("http://"))
        .unwrap_or(&s);
    let s = s.strip_prefix("www.").unwrap_or(s);
    let s = s.split('?').next().unwrap_or(s);
    s.trim_end_matches('/').to_string()
}

pub fn matches_domain(host: &str, blocked_domains: &[String]) -> bool {
    let h = normalize_domain(host);
    if h.is_empty() {
        return false;
    }
    blocked_domains.iter().any(|d| {
        let d = normalize_domain(d);
        !d.is_empty() && (h == d || h.ends_with(&format!(".{d}")))
    })
}

pub fn matches_url(url: &str, domains: &[String], url_paths: &[String]) -> bool {
    let norm = normalize_url_path(url);
    if norm.is_empty() {
        return false;
    }
    let host = norm.split('/').next().unwrap_or("");
    if matches_domain(host, domains) {
        return true;
    }
    url_paths.iter().any(|p| {
        let p = normalize_url_path(p);
        !p.is_empty() && (norm == p || norm.starts_with(&format!("{p}/")))
    })
}

pub fn matches_desktop_app(class_name: &str, title: &str, blocked_apps: &[String]) -> bool {
    let c = class_name.trim().to_lowercase();
    let t = title.trim().to_lowercase();
    blocked_apps.iter().any(|app| {
        let a = app.trim().to_lowercase();
        !a.is_empty() && (c == a || c.contains(&a) || (!t.is_empty() && t.contains(&a)))
    })
}

#[derive(Debug, Clone, Serialize, Deserialize, Default, PartialEq, Eq)]
pub struct GuardUsage {
    pub day: String,
    pub devices: BTreeMap<String, u64>,
    #[serde(default)]
    pub updated_at_ms: u64,
}

impl GuardUsage {
    pub fn for_day(day: String) -> Self {
        Self {
            day,
            devices: BTreeMap::new(),
            updated_at_ms: now_ms(),
        }
    }

    pub fn total_secs(&self) -> u64 {
        self.devices.values().copied().sum()
    }

    /// CRDT merge: for the same day, take max(local, remote) per device_id.
    pub fn merge_from(&mut self, incoming_day: &str, incoming_devices: &BTreeMap<String, u64>) {
        if incoming_day != self.day {
            return;
        }
        for (dev, &secs) in incoming_devices {
            let entry = self.devices.entry(dev.clone()).or_insert(0);
            if secs > *entry {
                *entry = secs;
            }
        }
        self.updated_at_ms = now_ms();
    }

    pub fn add_device_secs(&mut self, device_id: &str, delta: u64) {
        let entry = self.devices.entry(device_id.to_string()).or_insert(0);
        *entry = entry.saturating_add(delta);
        self.updated_at_ms = now_ms();
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CustomRewardItem {
    pub id: String,
    pub title: String,
    pub cost_pearls: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RewardHistoryEntry {
    pub day: String,
    pub label: String,
    pub pearls_delta: i64,
    pub used_secs: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DailyLogEntry {
    pub day: String,
    pub used_secs: u64,
    pub limit_secs: u64,
    pub saved_secs: u64,
    pub pearls_earned: u64,
    #[serde(default)]
    pub turn_aways: u32,
    #[serde(default)]
    pub focus_mins: u32,
    #[serde(default)]
    pub is_weekend: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RecoveryQuest {
    pub target_streak: u32,
    pub expires_day: String,
    pub focus_sessions_done: u8,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BadgeInfo {
    pub id: String,
    pub title: String,
    pub desc: String,
    pub bonus_pearls: u64,
    pub unlocked: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct GuardRewards {
    pub pearls: u64,
    pub lifetime_pearls: u64,
    pub streak_days: u32,
    pub best_streak: u32,
    pub streak_shields: u32,
    pub last_settled_day: String,
    #[serde(default)]
    pub bonus_day: String,
    #[serde(default)]
    pub bonus_secs_today: u64,
    #[serde(default)]
    pub peek_day: String,
    #[serde(default)]
    pub peeks_used_today: u8,
    #[serde(default)]
    pub peek_until_ms: u64,
    #[serde(default = "default_pinned_reward")]
    pub pinned_reward_id: String,
    #[serde(default)]
    pub turn_away_day: String,
    #[serde(default)]
    pub turn_aways_today: u8,
    #[serde(default)]
    pub lifetime_turn_aways: u64,
    #[serde(default)]
    pub micro_win_day: String,
    #[serde(default)]
    pub micro_wins_today: u8,
    #[serde(default)]
    pub lifetime_micro_wins: u64,
    #[serde(default)]
    pub focus_day: String,
    #[serde(default)]
    pub focus_mins_today: u32,
    #[serde(default)]
    pub lifetime_focus_sessions: u64,
    #[serde(default)]
    pub lifetime_reclaimed_secs: u64,
    #[serde(default)]
    pub badges: Vec<String>,
    #[serde(default)]
    pub daily_history: Vec<DailyLogEntry>,
    #[serde(default)]
    pub recovery_quest: Option<RecoveryQuest>,
    #[serde(default = "default_custom_rewards")]
    pub catalog: Vec<CustomRewardItem>,
    #[serde(default)]
    pub history: Vec<RewardHistoryEntry>,
}

fn default_pinned_reward() -> String {
    "boba".into()
}

fn default_custom_rewards() -> Vec<CustomRewardItem> {
    vec![
        CustomRewardItem {
            id: "pass15".into(),
            title: "+15m Daytime Pass (not during curfew)".into(),
            cost_pearls: 25,
        },
        CustomRewardItem {
            id: "shield".into(),
            title: "Streak Shield (saves streak once)".into(),
            cost_pearls: 40,
        },
        CustomRewardItem {
            id: "boba".into(),
            title: "Guilt-free Drink / Snack Treat".into(),
            cost_pearls: 35,
        },
        CustomRewardItem {
            id: "meal".into(),
            title: "Favorite Takeout / Dinner Treat".into(),
            cost_pearls: 75,
        },
        CustomRewardItem {
            id: "game".into(),
            title: "New Game / Hobby Splurge".into(),
            cost_pearls: 150,
        },
    ]
}

impl Default for GuardRewards {
    fn default() -> Self {
        Self {
            pearls: 0,
            lifetime_pearls: 0,
            streak_days: 0,
            best_streak: 0,
            streak_shields: 0,
            last_settled_day: String::new(),
            bonus_day: String::new(),
            bonus_secs_today: 0,
            peek_day: String::new(),
            peeks_used_today: 0,
            peek_until_ms: 0,
            pinned_reward_id: default_pinned_reward(),
            turn_away_day: String::new(),
            turn_aways_today: 0,
            lifetime_turn_aways: 0,
            micro_win_day: String::new(),
            micro_wins_today: 0,
            lifetime_micro_wins: 0,
            focus_day: String::new(),
            focus_mins_today: 0,
            lifetime_focus_sessions: 0,
            lifetime_reclaimed_secs: 0,
            badges: Vec::new(),
            daily_history: Vec::new(),
            recovery_quest: None,
            catalog: default_custom_rewards(),
            history: Vec::new(),
        }
    }
}

impl GuardRewards {
    pub fn rank_name(&self) -> &'static str {
        match self.lifetime_pearls {
            0..=49 => "Driftwood",
            50..=149 => "Tide Watcher",
            150..=349 => "Reef Keeper",
            350..=699 => "Deep Navigator",
            700..=1499 => "Abyssal Calm",
            _ => "Sovereign of the Tide",
        }
    }

    pub fn next_rank_pearls(&self) -> u64 {
        match self.lifetime_pearls {
            0..=49 => 50,
            50..=149 => 150,
            150..=349 => 350,
            350..=699 => 700,
            700..=1499 => 1500,
            _ => self.lifetime_pearls,
        }
    }

    /// Calculates how many pearls a day with `used_secs` out of `limit_secs` earns.
    /// Less usage always yields more Pearls (even on Weekend Free days!).
    pub fn projected_day_pearls_mode(
        &self,
        used_secs: u64,
        limit_secs: u64,
        is_weekend: bool,
    ) -> (u64, &'static str) {
        let base_ref = if limit_secs > 0 { limit_secs } else { 7200 };
        let unused_mins = base_ref.saturating_sub(used_secs) / 60;
        let saved_bonus = unused_mins / 12; // +1 Pearl per 12m saved (linear & rewarding!)
        let streak_bonus = (self.streak_days as u64).min(10);
        if is_weekend {
            if used_secs == 0 {
                (20 + saved_bonus + streak_bonus, "Pristine Weekend")
            } else if used_secs * 2 <= base_ref {
                (15 + saved_bonus + streak_bonus, "Golden Weekend")
            } else if used_secs < base_ref {
                (8 + saved_bonus + streak_bonus, "Balanced Weekend")
            } else {
                (3, "Weekend Relax")
            }
        } else {
            if limit_secs == 0 || used_secs >= limit_secs {
                return (0, "Budget hit");
            }
            if used_secs * 2 <= limit_secs {
                (15 + saved_bonus + streak_bonus, "Golden Tide")
            } else {
                (8 + saved_bonus + streak_bonus, "Clean Day")
            }
        }
    }

    pub fn projected_day_pearls(&self, used_secs: u64, limit_secs: u64) -> (u64, &'static str) {
        self.projected_day_pearls_mode(used_secs, limit_secs, false)
    }

    /// Settles a completed day at rollover (07:00). Idempotent per day.
    pub fn settle_day(&mut self, finished_day: &str, used_secs: u64, limit_secs: u64) {
        self.settle_day_full(finished_day, used_secs, limit_secs, false, "");
    }

    pub fn settle_day_full(
        &mut self,
        finished_day: &str,
        used_secs: u64,
        limit_secs: u64,
        was_weekend: bool,
        next_day: &str,
    ) {
        if finished_day.is_empty() || self.last_settled_day == finished_day {
            return;
        }
        self.last_settled_day = finished_day.to_string();
        let ref_lim = if limit_secs > 0 { limit_secs } else { 7200 };
        let saved = ref_lim.saturating_sub(used_secs);
        self.lifetime_reclaimed_secs = self.lifetime_reclaimed_secs.saturating_add(saved);

        let mut earned_today = 0u64;
        if was_weekend || (limit_secs > 0 && used_secs < limit_secs) {
            let (earned, tier) = self.projected_day_pearls_mode(used_secs, ref_lim, was_weekend);
            earned_today = earned;
            self.pearls = self.pearls.saturating_add(earned);
            self.lifetime_pearls = self.lifetime_pearls.saturating_add(earned);

            // Check if a Recovery Quest succeeded (stayed under 50% of budget!)
            if let Some(ref rq) = self.recovery_quest.clone() {
                if used_secs * 2 <= ref_lim {
                    self.streak_days = rq.target_streak.saturating_add(1);
                    self.recovery_quest = None;
                    self.history.insert(
                        0,
                        RewardHistoryEntry {
                            day: finished_day.to_string(),
                            label: format!("Recovery Quest complete! Streak restored to {}d", self.streak_days),
                            pearls_delta: 0,
                            used_secs,
                        },
                    );
                } else if !was_weekend {
                    self.recovery_quest = None;
                    self.streak_days = self.streak_days.saturating_add(1);
                }
            } else if !was_weekend || used_secs < ref_lim {
                self.streak_days = self.streak_days.saturating_add(1);
            }

            if self.streak_days > self.best_streak {
                self.best_streak = self.streak_days;
            }
            // Free milestone Streak Shield every 7 clean days!
            if self.streak_days > 0 && self.streak_days % 7 == 0 {
                self.streak_shields = self.streak_shields.saturating_add(1);
                self.history.insert(
                    0,
                    RewardHistoryEntry {
                        day: finished_day.to_string(),
                        label: format!("{}d Milestone · +1 Free Streak Shield!", self.streak_days),
                        pearls_delta: 0,
                        used_secs,
                    },
                );
            }
            if was_weekend && used_secs <= 1800 {
                self.unlock_badge("weekend_zen", finished_day, used_secs);
            }
            self.history.insert(
                0,
                RewardHistoryEntry {
                    day: finished_day.to_string(),
                    label: format!("{tier} · +{} Pearls", earned),
                    pearls_delta: earned as i64,
                    used_secs,
                },
            );
        } else if self.streak_shields > 0 {
            self.streak_shields -= 1;
            self.history.insert(
                0,
                RewardHistoryEntry {
                    day: finished_day.to_string(),
                    label: "Streak Shield saved your streak!".into(),
                    pearls_delta: 0,
                    used_secs,
                },
            );
        } else {
            let lost = self.streak_days;
            self.streak_days = 0;
            if lost >= 2 {
                self.recovery_quest = Some(RecoveryQuest {
                    target_streak: lost,
                    expires_day: next_day.to_string(),
                    focus_sessions_done: 0,
                });
            }
            self.history.insert(
                0,
                RewardHistoryEntry {
                    day: finished_day.to_string(),
                    label: if lost >= 2 {
                        format!("Limit hit · 1-day Recovery Quest active to restore {lost}d streak!")
                    } else {
                        "Limit reached · fresh start tomorrow".into()
                    },
                    pearls_delta: 0,
                    used_secs,
                },
            );
        }

        let ta = if self.turn_away_day == finished_day {
            self.turn_aways_today as u32
        } else {
            0
        };
        let fm = if self.focus_day == finished_day {
            self.focus_mins_today
        } else {
            0
        };
        self.daily_history.retain(|e| e.day != finished_day);
        self.daily_history.push(DailyLogEntry {
            day: finished_day.to_string(),
            used_secs,
            limit_secs: ref_lim,
            saved_secs: saved,
            pearls_earned: earned_today,
            turn_aways: ta,
            focus_mins: fm,
            is_weekend: was_weekend,
        });
        if self.daily_history.len() > 14 {
            let drain = self.daily_history.len() - 14;
            self.daily_history.drain(0..drain);
        }
        self.check_milestone_badges(finished_day, used_secs);
        self.history.truncate(30);
    }

    pub fn record_turn_away(&mut self, today: &str) -> Result<u64, String> {
        if self.turn_away_day != today {
            self.turn_away_day = today.to_string();
            self.turn_aways_today = 0;
        }
        if self.turn_aways_today >= 5 {
            return Err("Daily Turn-Away Pearl cap reached (5/5 today) — still proud of you!".into());
        }
        self.turn_aways_today += 1;
        self.lifetime_turn_aways += 1;
        let reward = 2u64;
        self.pearls += reward;
        self.lifetime_pearls += reward;
        self.history.insert(
            0,
            RewardHistoryEntry {
                day: today.to_string(),
                label: "Skipped an impulse scroll · +2 Pearls".into(),
                pearls_delta: reward as i64,
                used_secs: 0,
            },
        );
        self.unlock_badge("first_turn_away", today, 0);
        self.history.truncate(30);
        Ok(reward)
    }

    pub fn record_micro_timer_win(&mut self, today: &str) -> Result<u64, String> {
        if self.micro_win_day != today {
            self.micro_win_day = today.to_string();
            self.micro_wins_today = 0;
        }
        if self.micro_wins_today >= 5 {
            return Err("Daily Micro-Timer Pearl cap reached (5/5 today)".into());
        }
        self.micro_wins_today += 1;
        self.lifetime_micro_wins += 1;
        let reward = 3u64;
        self.pearls += reward;
        self.lifetime_pearls += reward;
        self.history.insert(
            0,
            RewardHistoryEntry {
                day: today.to_string(),
                label: "Stopped on your own timer · +3 Pearls".into(),
                pearls_delta: reward as i64,
                used_secs: 0,
            },
        );
        self.history.truncate(30);
        Ok(reward)
    }

    pub fn record_focus_complete(&mut self, today: &str, mins: u32) -> (u64, bool) {
        let clamped = mins.clamp(5, 180);
        if self.focus_day != today {
            self.focus_day = today.to_string();
            self.focus_mins_today = 0;
        }
        self.focus_mins_today = self.focus_mins_today.saturating_add(clamped);
        self.lifetime_focus_sessions = self.lifetime_focus_sessions.saturating_add(1);
        let reward = ((clamped as u64 + 24) / 25).max(1) * 5;
        self.pearls += reward;
        self.lifetime_pearls += reward;

        let mut restored_streak = false;
        if let Some(ref mut rq) = self.recovery_quest {
            rq.focus_sessions_done = rq.focus_sessions_done.saturating_add(1);
            if rq.focus_sessions_done >= 2 {
                self.streak_days = rq.target_streak;
                restored_streak = true;
            }
        }
        if restored_streak {
            self.recovery_quest = None;
            self.history.insert(
                0,
                RewardHistoryEntry {
                    day: today.to_string(),
                    label: format!("Focus Recovery Quest complete! {}d streak restored!", self.streak_days),
                    pearls_delta: 0,
                    used_secs: 0,
                },
            );
        }
        self.history.insert(
            0,
            RewardHistoryEntry {
                day: today.to_string(),
                label: format!("Focus session ({clamped}m) · +{reward} Pearls"),
                pearls_delta: reward as i64,
                used_secs: 0,
            },
        );
        self.check_milestone_badges(today, 0);
        self.history.truncate(30);
        (reward, restored_streak)
    }

    fn unlock_badge(&mut self, id: &str, day: &str, used_secs: u64) {
        if self.badges.iter().any(|b| b == id) {
            return;
        }
        let (title, bonus) = match id {
            "first_turn_away" => ("First Turn-Away", 5u64),
            "night_owl_tamed" => ("Night Owl Tamed", 15u64),
            "weekend_zen" => ("Weekend Zen", 15u64),
            "seven_day_tide" => ("7-Day Tide", 25u64),
            "ten_hours_reclaimed" => ("10 Hours Reclaimed", 30u64),
            "deep_focus" => ("Deep Focus", 20u64),
            _ => return,
        };
        self.badges.push(id.to_string());
        self.pearls += bonus;
        self.lifetime_pearls += bonus;
        self.history.insert(
            0,
            RewardHistoryEntry {
                day: day.to_string(),
                label: format!("Badge unlocked: {title} (+{bonus} Pearls)"),
                pearls_delta: bonus as i64,
                used_secs,
            },
        );
    }

    fn check_milestone_badges(&mut self, day: &str, used_secs: u64) {
        if self.streak_days >= 5 {
            self.unlock_badge("night_owl_tamed", day, used_secs);
        }
        if self.streak_days >= 7 {
            self.unlock_badge("seven_day_tide", day, used_secs);
        }
        if self.lifetime_reclaimed_secs >= 36_000 {
            self.unlock_badge("ten_hours_reclaimed", day, used_secs);
        }
        if self.lifetime_focus_sessions >= 10 {
            self.unlock_badge("deep_focus", day, used_secs);
        }
    }

    pub fn badge_catalog(&self) -> Vec<BadgeInfo> {
        let defs = [
            ("first_turn_away", "First Turn-Away", "Skip your first autopilot scroll", 5),
            ("night_owl_tamed", "Night Owl Tamed", "5-day streak respecting 19:00 curfew", 15),
            ("weekend_zen", "Weekend Zen", "Under 30m on a Weekend Free day", 15),
            ("seven_day_tide", "7-Day Tide", "7-day clean streak + free Shield", 25),
            ("ten_hours_reclaimed", "10h Reclaimed", "Save 10 cumulative hours", 30),
            ("deep_focus", "Deep Focus", "Complete 10 Focus sessions", 20),
        ];
        defs.iter()
            .map(|(id, title, desc, bonus)| BadgeInfo {
                id: (*id).into(),
                title: (*title).into(),
                desc: (*desc).into(),
                bonus_pearls: *bonus,
                unlocked: self.badges.iter().any(|b| b == id),
            })
            .collect()
    }

    pub fn week_reclaimed_secs(&self, today_used: u64, today_limit: u64) -> u64 {
        let hist_sum: u64 = self
            .daily_history
            .iter()
            .rev()
            .take(6)
            .map(|e| e.saved_secs)
            .sum();
        let today_saved = today_limit.saturating_sub(today_used);
        hist_sum.saturating_add(today_saved)
    }

    pub fn pinned_reward(&self) -> Option<&CustomRewardItem> {
        self.catalog
            .iter()
            .find(|c| c.id == self.pinned_reward_id)
            .or_else(|| self.catalog.first())
    }

    pub fn effective_bonus_secs(&self, today: &str) -> u64 {
        if self.bonus_day == today {
            self.bonus_secs_today
        } else {
            0
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct GuardStatus {
    pub enabled: bool,
    pub locked: bool,
    pub reason: String,
    pub curfew_active: bool,
    pub budget_exhausted: bool,
    pub total_used_secs: u64,
    pub daily_limit_secs: u64,
    pub remaining_secs: u64,
    pub curfew_start: String,
    pub curfew_end: String,
    pub day: String,
    pub devices: BTreeMap<String, u64>,
    pub policy_version: u64,
    pub has_master_key: bool,
    #[serde(default)]
    pub pearls: u64,
    #[serde(default)]
    pub lifetime_pearls: u64,
    #[serde(default)]
    pub streak_days: u32,
    #[serde(default)]
    pub best_streak: u32,
    #[serde(default)]
    pub streak_shields: u32,
    #[serde(default)]
    pub rank: String,
    #[serde(default)]
    pub next_rank_pearls: u64,
    #[serde(default)]
    pub projected_pearls_today: u64,
    #[serde(default)]
    pub projected_tier_today: String,
    #[serde(default)]
    pub bonus_secs_today: u64,
    #[serde(default)]
    pub weekend_free_active: bool,
    #[serde(default)]
    pub peek_active: bool,
    #[serde(default)]
    pub peek_remaining_secs: u64,
    #[serde(default)]
    pub peeks_left_today: u8,
    #[serde(default)]
    pub turn_aways_today: u8,
    #[serde(default)]
    pub lifetime_turn_aways: u64,
    #[serde(default)]
    pub focus_mins_today: u32,
    #[serde(default)]
    pub week_reclaimed_secs: u64,
    #[serde(default)]
    pub reclaimed_equiv: String,
    #[serde(default)]
    pub pinned_title: String,
    #[serde(default)]
    pub pinned_cost: u64,
    #[serde(default)]
    pub badges_unlocked: usize,
    #[serde(default)]
    pub badges_total: usize,
    #[serde(default)]
    pub recovery_quest: Option<RecoveryQuest>,
}

pub fn reclaimed_equivalence(secs: u64) -> String {
    let mins = secs / 60;
    if mins < 30 {
        return format!("{mins}m of calm focus saved");
    }
    let pages = (mins as f64 * 0.5).round() as u64;
    let workouts = mins / 45;
    if workouts >= 2 {
        format!("~{pages} pages read or {workouts} workouts")
    } else {
        format!("~{pages} pages read or a movie")
    }
}

pub fn format_hm(mins: u16) -> String {
    let m = mins % 1440;
    format!("{:02}:{:02}", m / 60, m % 60)
}

pub fn parse_hm(s: &str) -> Option<u16> {
    let parts: Vec<&str> = s.trim().split(':').collect();
    if parts.len() != 2 {
        return None;
    }
    let h: u16 = parts[0].parse().ok()?;
    let m: u16 = parts[1].parse().ok()?;
    if h < 24 && m < 60 {
        Some(h * 60 + m)
    } else {
        None
    }
}

/// Checks whether `now_min` (0..1439) falls inside `[start_min, end_min)`.
/// Supports overnight windows like 19:00 (1140) -> 07:00 (420).
pub fn is_in_curfew(now_min: u16, start_min: u16, end_min: u16) -> bool {
    let now = now_min % 1440;
    let s = start_min % 1440;
    let e = end_min % 1440;
    if s == e {
        return false;
    }
    if s < e {
        now >= s && now < e
    } else {
        now >= s || now < e
    }
}

pub fn evaluate_status(policy: &GuardPolicy, usage: &GuardUsage, now_min: u16) -> GuardStatus {
    evaluate_status_full(policy, usage, &GuardRewards::default(), now_min, false, now_ms())
}

pub fn evaluate_status_with_rewards(
    policy: &GuardPolicy,
    usage: &GuardUsage,
    rewards: &GuardRewards,
    now_min: u16,
) -> GuardStatus {
    evaluate_status_full(policy, usage, rewards, now_min, false, now_ms())
}

pub fn evaluate_status_full(
    policy: &GuardPolicy,
    usage: &GuardUsage,
    rewards: &GuardRewards,
    now_min: u16,
    is_weekend: bool,
    current_ms: u64,
) -> GuardStatus {
    let total = usage.total_secs();
    let bonus = rewards.effective_bonus_secs(&usage.day);
    let eff_limit = policy.daily_limit_secs.saturating_add(bonus);
    let remaining = eff_limit.saturating_sub(total);

    let weekend_free_active = policy.enabled && policy.weekend_free && is_weekend;
    let peek_active = rewards.peek_until_ms > current_ms;
    let peek_remaining_secs = rewards.peek_until_ms.saturating_sub(current_ms) / 1000;
    let peeks_used = if rewards.peek_day == usage.day {
        rewards.peeks_used_today
    } else {
        0
    };
    let peeks_left_today = policy.info_peeks_per_day.saturating_sub(peeks_used);

    let curfew_active = policy.enabled
        && !weekend_free_active
        && !peek_active
        && is_in_curfew(now_min, policy.curfew_start_min, policy.curfew_end_min);
    let budget_exhausted =
        policy.enabled && !weekend_free_active && !peek_active && total >= eff_limit;
    let locked = policy.enabled && !weekend_free_active && !peek_active && (curfew_active || budget_exhausted);
    let reason = if !policy.enabled {
        "disabled".to_string()
    } else if weekend_free_active {
        "Weekend free — no limit".to_string()
    } else if peek_active {
        format!("Info Peek ({}m {}s left)", peek_remaining_secs / 60, peek_remaining_secs % 60)
    } else if curfew_active {
        format!("Night curfew until {}", format_hm(policy.curfew_end_min))
    } else if budget_exhausted {
        format!("Daily {}m limit reached", eff_limit / 60)
    } else {
        "active".to_string()
    };
    let (proj_pearls, proj_tier) =
        rewards.projected_day_pearls_mode(total, policy.daily_limit_secs, weekend_free_active);

    GuardStatus {
        enabled: policy.enabled,
        locked,
        reason,
        curfew_active,
        budget_exhausted,
        total_used_secs: total,
        daily_limit_secs: eff_limit,
        remaining_secs: remaining,
        curfew_start: format_hm(policy.curfew_start_min),
        curfew_end: format_hm(policy.curfew_end_min),
        day: usage.day.clone(),
        devices: usage.devices.clone(),
        policy_version: policy.version,
        has_master_key: !policy.master_key_hash.is_empty(),
        pearls: rewards.pearls,
        lifetime_pearls: rewards.lifetime_pearls,
        streak_days: rewards.streak_days,
        best_streak: rewards.best_streak,
        streak_shields: rewards.streak_shields,
        rank: rewards.rank_name().to_string(),
        next_rank_pearls: rewards.next_rank_pearls(),
        projected_pearls_today: proj_pearls,
        projected_tier_today: proj_tier.to_string(),
        bonus_secs_today: bonus,
        weekend_free_active,
        peek_active,
        peek_remaining_secs,
        peeks_left_today,
        turn_aways_today: if rewards.turn_away_day == usage.day { rewards.turn_aways_today } else { 0 },
        lifetime_turn_aways: rewards.lifetime_turn_aways,
        focus_mins_today: if rewards.focus_day == usage.day { rewards.focus_mins_today } else { 0 },
        week_reclaimed_secs: rewards.week_reclaimed_secs(total, policy.daily_limit_secs),
        reclaimed_equiv: reclaimed_equivalence(rewards.week_reclaimed_secs(total, policy.daily_limit_secs)),
        pinned_title: rewards.pinned_reward().map(|r| r.title.clone()).unwrap_or_default(),
        pinned_cost: rewards.pinned_reward().map(|r| r.cost_pearls).unwrap_or(0),
        badges_unlocked: rewards.badges.len(),
        badges_total: 6,
        recovery_quest: rewards.recovery_quest.clone(),
    }
}

// ---------------------------------------------------------------------------
// Local time helpers via POSIX localtime_r (zero extra crates)
// ---------------------------------------------------------------------------

#[repr(C)]
struct Tm {
    tm_sec: i32,
    tm_min: i32,
    tm_hour: i32,
    tm_mday: i32,
    tm_mon: i32,
    tm_year: i32,
    tm_wday: i32,
    tm_yday: i32,
    tm_isdst: i32,
    tm_gmtoff: isize,
    tm_zone: *const i8,
}

unsafe extern "C" {
    fn localtime_r(timep: *const i64, result: *mut Tm) -> *mut Tm;
}

pub fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

pub fn local_is_weekend() -> bool {
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);
    let mut now_tm = zero_tm();
    unsafe {
        localtime_r(&secs, &mut now_tm);
    }
    // POSIX tm_wday: 0 = Sunday, 6 = Saturday
    now_tm.tm_wday == 0 || now_tm.tm_wday == 6
}

/// Returns `(minutes_since_midnight, guard_day_key)` in local time.
/// The guard day rolls over at `reset_hour` (e.g. 07:00), so 02:00 belongs to the previous day.
pub fn local_time_and_day(reset_hour: u8) -> (u16, String) {
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);
    time_and_day_for_epoch(secs, reset_hour)
}

pub fn time_and_day_for_epoch(epoch_secs: i64, reset_hour: u8) -> (u16, String) {
    let mut now_tm = zero_tm();
    unsafe {
        localtime_r(&epoch_secs, &mut now_tm);
    }
    let now_min = (now_tm.tm_hour.clamp(0, 23) as u16) * 60 + (now_tm.tm_min.clamp(0, 59) as u16);

    let shifted = epoch_secs - (reset_hour as i64) * 3600;
    let mut day_tm = zero_tm();
    unsafe {
        localtime_r(&shifted, &mut day_tm);
    }
    let day = format!(
        "{:04}-{:02}-{:02}",
        day_tm.tm_year + 1900,
        day_tm.tm_mon + 1,
        day_tm.tm_mday
    );
    (now_min, day)
}

fn zero_tm() -> Tm {
    Tm {
        tm_sec: 0,
        tm_min: 0,
        tm_hour: 0,
        tm_mday: 0,
        tm_mon: 0,
        tm_year: 0,
        tm_wday: 0,
        tm_yday: 0,
        tm_isdst: 0,
        tm_gmtoff: 0,
        tm_zone: std::ptr::null(),
    }
}

// ---------------------------------------------------------------------------
// PBKDF2-HMAC-SHA256 (bit-for-bit compatible with Android SecretKeyFactory)
// ---------------------------------------------------------------------------

fn hmac_sha256(key: &[u8], data: &[u8]) -> [u8; 32] {
    let mut k_block = [0u8; 64];
    if key.len() > 64 {
        let hashed = Sha256::digest(key);
        k_block[..32].copy_from_slice(&hashed);
    } else {
        k_block[..key.len()].copy_from_slice(key);
    }
    let mut o_pad = [0x5cu8; 64];
    let mut i_pad = [0x36u8; 64];
    for i in 0..64 {
        o_pad[i] ^= k_block[i];
        i_pad[i] ^= k_block[i];
    }
    let mut inner = Sha256::new();
    inner.update(i_pad);
    inner.update(data);
    let inner_hash = inner.finalize();

    let mut outer = Sha256::new();
    outer.update(o_pad);
    outer.update(inner_hash);
    let out = outer.finalize();
    let mut res = [0u8; 32];
    res.copy_from_slice(&out);
    res
}

pub fn pbkdf2_hmac_sha256(password: &[u8], salt: &[u8], iterations: u32) -> [u8; 32] {
    let mut salt_block = Vec::with_capacity(salt.len() + 4);
    salt_block.extend_from_slice(salt);
    salt_block.extend_from_slice(&1u32.to_be_bytes());

    let mut u = hmac_sha256(password, &salt_block);
    let mut t = u;
    for _ in 1..iterations {
        u = hmac_sha256(password, &u);
        for i in 0..32 {
            t[i] ^= u[i];
        }
    }
    t
}

pub fn hash_master_key(master_key: &str) -> String {
    let mut salt = [0u8; 16];
    rand::thread_rng().fill_bytes(&mut salt);
    let dk = pbkdf2_hmac_sha256(master_key.as_bytes(), &salt, PBKDF2_ITERATIONS);
    format!(
        "pbkdf2_sha256${}${}${}",
        PBKDF2_ITERATIONS,
        B64.encode(salt),
        B64.encode(dk)
    )
}

pub fn verify_master_key(master_key: &str, phc: &str) -> bool {
    let parts: Vec<&str> = phc.trim().split('$').collect();
    if parts.len() != 4 || parts[0] != "pbkdf2_sha256" {
        return false;
    }
    let Ok(iters) = parts[1].parse::<u32>() else {
        return false;
    };
    if iters < 10_000 || iters > 2_000_000 {
        return false;
    }
    let Ok(salt) = B64.decode(parts[2]) else {
        return false;
    };
    let Ok(expected) = B64.decode(parts[3]) else {
        return false;
    };
    if expected.len() != 32 {
        return false;
    }
    let actual = pbkdf2_hmac_sha256(master_key.as_bytes(), &salt, iters);
    let mut diff = 0u8;
    for i in 0..32 {
        diff |= actual[i] ^ expected[i];
    }
    diff == 0
}

// ---------------------------------------------------------------------------
// Managed /etc/hosts block updater
// ---------------------------------------------------------------------------

pub fn render_hosts_with_block(existing: &str, domains: &[String], active: bool) -> String {
    let mut out_lines: Vec<String> = Vec::new();
    let mut in_block = false;
    for line in existing.lines() {
        let trimmed = line.trim();
        if trimmed == HOSTS_BEGIN {
            in_block = true;
            continue;
        }
        if trimmed == HOSTS_END {
            in_block = false;
            continue;
        }
        if !in_block {
            out_lines.push(line.to_string());
        }
    }
    while out_lines.last().is_some_and(|l| l.is_empty()) {
        out_lines.pop();
    }
    if active && !domains.is_empty() {
        if !out_lines.is_empty() {
            out_lines.push(String::new());
        }
        out_lines.push(HOSTS_BEGIN.to_string());
        let mut seen = BTreeSet::new();
        for raw in domains {
            let d = normalize_domain(raw);
            if d.is_empty() || !seen.insert(d.clone()) {
                continue;
            }
            out_lines.push(format!("0.0.0.0 {d} www.{d} m.{d}"));
            out_lines.push(format!(":: {d} www.{d} m.{d}"));
        }
        out_lines.push(HOSTS_END.to_string());
    }
    let mut result = out_lines.join("\n");
    result.push('\n');
    result
}

pub fn apply_hosts_file(path: &Path, domains: &[String], active: bool) -> std::io::Result<bool> {
    let existing = fs::read_to_string(path).unwrap_or_default();
    let updated = render_hosts_with_block(&existing, domains, active);
    if updated == existing {
        return Ok(false);
    }
    let tmp = path.with_extension("sea-guard.tmp");
    fs::write(&tmp, &updated)?;
    fs::rename(&tmp, path)?;
    Ok(true)
}

// ---------------------------------------------------------------------------
// Socket & storage paths (root system mode vs user fallback mode)
// ---------------------------------------------------------------------------

pub fn system_socket_path() -> PathBuf {
    PathBuf::from("/run/sea-guard/guard.sock")
}

pub fn user_socket_path() -> PathBuf {
    if let Ok(rt) = std::env::var("XDG_RUNTIME_DIR") {
        PathBuf::from(rt).join("sea-guard").join("guard.sock")
    } else {
        PathBuf::from("/tmp/sea-guard/guard.sock")
    }
}

pub fn resolve_client_socket() -> PathBuf {
    if let Ok(custom) = std::env::var("SEA_GUARD_SOCKET") {
        return PathBuf::from(custom);
    }
    let sys = system_socket_path();
    if sys.exists() {
        sys
    } else {
        user_socket_path()
    }
}

// ---------------------------------------------------------------------------
// IPC Request / Response wire types
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "cmd", rename_all = "snake_case")]
pub enum GuardRequest {
    Status,
    GetPolicy,
    SyncUsage {
        day: String,
        devices: BTreeMap<String, u64>,
    },
    BrowserHeartbeat {
        domain: String,
        url: String,
        #[serde(default = "default_heartbeat_secs")]
        delta_secs: u64,
    },
    UpdatePolicy {
        policy: GuardPolicy,
        #[serde(default)]
        master_key: Option<String>,
    },
    ProvisionMasterKey {
        master_key_hash: String,
    },
    VerifyKey {
        master_key: String,
    },
    RedeemReward {
        reward_id: String,
    },
    AddCustomReward {
        title: String,
        cost_pearls: u64,
    },
    InfoPeek,
    TurnAway,
    MicroTimerWin,
    FocusComplete {
        mins: u32,
    },
    PinReward {
        reward_id: String,
    },
}

fn default_heartbeat_secs() -> u64 {
    2
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct GuardResponse {
    pub ok: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub status: Option<GuardStatus>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub policy: Option<GuardPolicy>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rewards: Option<GuardRewards>,
}

impl GuardResponse {
    pub fn err(msg: impl Into<String>) -> Self {
        Self {
            ok: false,
            error: Some(msg.into()),
            status: None,
            policy: None,
            rewards: None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn curfew_overnight_1900_to_0700() {
        let start = 19 * 60; // 1140
        let end = 7 * 60; // 420
        assert!(!is_in_curfew(18 * 60 + 59, start, end));
        assert!(is_in_curfew(19 * 60, start, end));
        assert!(is_in_curfew(23 * 60 + 59, start, end));
        assert!(is_in_curfew(0, start, end));
        assert!(is_in_curfew(6 * 60 + 59, start, end));
        assert!(!is_in_curfew(7 * 60, start, end));
        assert!(!is_in_curfew(12 * 60, start, end));
    }

    #[test]
    fn crdt_shared_pool_merges_offline_devices() {
        let mut pc = GuardUsage::for_day("2026-11-29".into());
        pc.add_device_secs("desktop", 1200);

        let mut phone1 = BTreeMap::new();
        phone1.insert("desktop".into(), 600); // stale desktop value on phone1
        phone1.insert("phone-1".into(), 1800);

        let mut phone2 = BTreeMap::new();
        phone2.insert("phone-2".into(), 700);

        pc.merge_from("2026-11-29", &phone1);
        pc.merge_from("2026-11-29", &phone2);

        assert_eq!(pc.devices["desktop"], 1200);
        assert_eq!(pc.devices["phone-1"], 1800);
        assert_eq!(pc.devices["phone-2"], 700);
        assert_eq!(pc.total_secs(), 3700);

        let mut policy = GuardPolicy::default();
        policy.daily_limit_secs = 3600;
        let st = evaluate_status(&policy, &pc, 14 * 60);
        assert!(st.locked);
        assert!(st.budget_exhausted);
        assert_eq!(st.remaining_secs, 0);

        // Weekend free mode unlocks even when budget is exhausted or during 21:00 curfew
        let wknd = evaluate_status_full(&policy, &pc, &GuardRewards::default(), 21 * 60, true, 1000);
        assert!(!wknd.locked);
        assert!(wknd.weekend_free_active);

        // 5m Info Peek temporarily unlocks during weekday curfew
        let mut rew = GuardRewards::default();
        rew.peek_until_ms = 5000;
        let peek = evaluate_status_full(&policy, &pc, &rew, 21 * 60, false, 1000);
        assert!(!peek.locked);
        assert!(peek.peek_active);
    }

    #[test]
    fn ratchet_allows_stricter_blocks_looser() {
        let mut base = GuardPolicy::default();
        base.master_key_hash = hash_master_key("secret-test-key");

        let mut stricter = base.clone();
        stricter.daily_limit_secs = 1800;
        stricter.domains.push("facebook.com".into());
        assert!(base.is_ratchet_allowed(&stricter));

        let mut looser_limit = base.clone();
        looser_limit.daily_limit_secs = 10800;
        assert!(!base.is_ratchet_allowed(&looser_limit));

        let mut disabled = base.clone();
        disabled.enabled = false;
        assert!(!base.is_ratchet_allowed(&disabled));

        let mut shorter_curfew = base.clone();
        shorter_curfew.curfew_start_min = 20 * 60;
        assert!(!base.is_ratchet_allowed(&shorter_curfew));

        let mut removed_domain = base.clone();
        removed_domain.domains.retain(|d| d != "tiktok.com");
        assert!(!base.is_ratchet_allowed(&removed_domain));
    }

    #[test]
    fn pbkdf2_hash_and_verify() {
        let h = hash_master_key("amber-otter-7419-reef");
        assert!(verify_master_key("amber-otter-7419-reef", &h));
        assert!(!verify_master_key("wrong-key", &h));
    }

    #[test]
    fn hosts_block_is_idempotent_and_reversible() {
        let base = "127.0.0.1 localhost\n::1 localhost\n";
        let domains = vec!["tiktok.com".into(), "reddit.com".into()];
        let locked = render_hosts_with_block(base, &domains, true);
        assert!(locked.contains("0.0.0.0 tiktok.com www.tiktok.com m.tiktok.com"));
        assert!(locked.contains(":: reddit.com www.reddit.com m.reddit.com"));
        assert_eq!(render_hosts_with_block(&locked, &domains, true), locked);

        let unlocked = render_hosts_with_block(&locked, &domains, false);
        assert_eq!(unlocked, base);
    }

    #[test]
    fn domain_and_path_matching() {
        let domains = vec!["tiktok.com".into(), "reddit.com".into()];
        let paths = vec!["youtube.com/shorts".into()];
        assert!(matches_url("https://www.tiktok.com/@foo", &domains, &paths));
        assert!(matches_url("https://old.reddit.com/r/linux", &domains, &paths));
        assert!(matches_url("https://www.youtube.com/shorts/abc123?t=1", &domains, &paths));
        assert!(!matches_url("https://www.youtube.com/watch?v=abc123", &domains, &paths));
        assert!(!matches_url("https://github.com/MiyukiVigil/sea-shell", &domains, &paths));
    }

    #[test]
    fn encouragement_turn_away_micro_win_focus_and_recovery_quest() {
        let mut rew = GuardRewards::default();
        // Turn-away awards +2 Pearls + First Turn-Away badge (+5 Pearls)
        assert_eq!(rew.record_turn_away("2026-11-29").unwrap(), 2);
        assert_eq!(rew.pearls, 7); // 2 + 5 badge bonus
        assert!(rew.badges.contains(&"first_turn_away".to_string()));
        // Cap at 5/day
        for _ in 0..4 {
            assert_eq!(rew.record_turn_away("2026-11-29").unwrap(), 2);
        }
        assert!(rew.record_turn_away("2026-11-29").is_err());

        // Micro-timer win awards +3 Pearls
        let before = rew.pearls;
        assert_eq!(rew.record_micro_timer_win("2026-11-29").unwrap(), 3);
        assert_eq!(rew.pearls, before + 3);

        // Simulate 6 clean days -> 7th clean day gives free Streak Shield + 7-Day Tide badge
        rew.streak_days = 6;
        rew.settle_day_full("2026-11-29", 1800, 7200, false, "2026-11-30");
        assert_eq!(rew.streak_days, 7);
        assert_eq!(rew.streak_shields, 1);
        assert!(rew.badges.contains(&"seven_day_tide".to_string()));
        assert_eq!(rew.daily_history.len(), 1);

        // Weekend Zen badge when under 30m on weekend
        rew.settle_day_full("2026-11-30", 900, 7200, true, "2026-12-01");
        assert!(rew.badges.contains(&"weekend_zen".to_string()));

        // Lose streak (no shields) -> triggers 1-day Recovery Quest; 2 Focus sessions restore it!
        rew.streak_shields = 0;
        let prev_streak = rew.streak_days;
        rew.settle_day_full("2026-12-01", 7200, 7200, false, "2026-12-02");
        assert_eq!(rew.streak_days, 0);
        assert!(rew.recovery_quest.is_some());

        let (p1, restored1) = rew.record_focus_complete("2026-12-02", 25);
        assert_eq!(p1, 5);
        assert!(!restored1);
        let (p2, restored2) = rew.record_focus_complete("2026-12-02", 25);
        assert_eq!(p2, 5);
        assert!(restored2);
        assert_eq!(rew.streak_days, prev_streak);
        assert!(rew.recovery_quest.is_none());
    }
}
