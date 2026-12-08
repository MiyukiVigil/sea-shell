//! sea-gamepad — controller reader for sea-shell. Protocol matches `sea-gamepad.py`.

use evdev::uinput::VirtualDevice;
use evdev::{
    AbsInfo, AbsoluteAxisCode, AttributeSet, BusType, Device, EventType, FFEffect, FFEffectCode,
    FFEffectData, FFEffectKind, FFReplay, FFTrigger, InputEvent, KeyCode, UinputAbsSetup,
};
use nix::poll::{PollFd, PollFlags, PollTimeout, poll};
use serde_json::json;
use std::collections::{BTreeSet, HashMap, HashSet};
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{self, BufRead, Write};
use std::os::fd::{AsRawFd, BorrowedFd, RawFd};
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

const STICK_ON: f64 = 0.65;
const STICK_OFF: f64 = 0.45;
const REPEAT_FIRST: f64 = 0.38;
const REPEAT_NEXT: f64 = 0.11;
const SCAN_EVERY: f64 = 2.0;
const BATTERY_EVERY: f64 = 30.0;
const INSPECT_MIN_MS: u64 = 16;

// Linux input-event-codes.h constants beyond older evdev KeyCode enums.
const CODE_KEY_RECORD: u16 = 167;
const CODE_KEY_MICMUTE: u16 = 248;
const CODE_BTN_LEFT: u16 = 272;
const CODE_BTN_SOUTH: u16 = 304;
const CODE_BTN_EAST: u16 = 305;
const CODE_BTN_C: u16 = 306;
const CODE_BTN_NORTH: u16 = 307;
const CODE_BTN_WEST: u16 = 308;
const CODE_BTN_Z: u16 = 309;
const CODE_BTN_TL: u16 = 310;
const CODE_BTN_TR: u16 = 311;
const CODE_BTN_TL2: u16 = 312;
const CODE_BTN_TR2: u16 = 313;
const CODE_BTN_SELECT: u16 = 314;
const CODE_BTN_START: u16 = 315;
const CODE_BTN_MODE: u16 = 316;
const CODE_BTN_THUMBL: u16 = 317;
const CODE_BTN_THUMBR: u16 = 318;
const CODE_BTN_TOUCH: u16 = 330;
const CODE_BTN_DPAD_UP: u16 = 544;
const CODE_BTN_DPAD_DOWN: u16 = 545;
const CODE_BTN_DPAD_LEFT: u16 = 546;
const CODE_BTN_DPAD_RIGHT: u16 = 547;
const CODE_BTN_GRIPL: u16 = 548;
const CODE_BTN_GRIPR: u16 = 549;
const CODE_BTN_GRIPL2: u16 = 550;
const CODE_BTN_GRIPR2: u16 = 551;
const CODE_BTN_TRIGGER_HAPPY1: u16 = 704;
const CODE_BTN_TRIGGER_HAPPY2: u16 = 705;
const CODE_BTN_TRIGGER_HAPPY3: u16 = 706;
const CODE_BTN_TRIGGER_HAPPY4: u16 = 707;

fn emit(v: serde_json::Value) {
    let mut out = io::stdout().lock();
    let _ = writeln!(out, "{v}");
    let _ = out.flush();
}

fn detect_family(vendor: u16, product: u16, name: &str) -> &'static str {
    let low = name.to_ascii_lowercase();
    if (vendor == 0x057e && product == 0x2069)
        || low.contains("switch 2")
        || low.contains("pro controller 2")
    {
        return "switch2_pro";
    }
    if vendor == 0x057e
        || low.contains("pro controller")
        || low.contains("nintendo")
        || low.contains("joy-con")
        || low.contains("switch")
    {
        return "switch_pro";
    }
    if vendor == 0x054c
        || low.contains("dualsense")
        || low.contains("dualshock")
        || low.contains("playstation")
        || low.contains("ps5")
        || low.contains("ps4")
        || low == "wireless controller"
    {
        return "dualsense";
    }
    if vendor == 0x045e || low.contains("xbox") || low.contains("x-box") {
        return "xbox_series";
    }
    if vendor == 0x28de || low.contains("steam deck") || low.contains("valve") {
        return "steamdeck";
    }
    "generic"
}

fn uses_positional_face(family: &str) -> bool {
    matches!(family, "dualsense" | "switch_pro" | "switch2_pro")
}

fn button_name(code: u16) -> Option<&'static str> {
    Some(match code {
        CODE_BTN_SOUTH => "a",
        CODE_BTN_EAST => "b",
        CODE_BTN_NORTH => "x",
        CODE_BTN_WEST => "y",
        CODE_BTN_TL => "l",
        CODE_BTN_TR => "r",
        CODE_BTN_START => "menu",
        CODE_BTN_SELECT => "view",
        CODE_BTN_MODE => "home",
        CODE_BTN_DPAD_UP => "up",
        CODE_BTN_DPAD_DOWN => "down",
        CODE_BTN_DPAD_LEFT => "left",
        CODE_BTN_DPAD_RIGHT => "right",
        _ => return None,
    })
}

fn inspect_button_name(code: u16, family: &str) -> Option<&'static str> {
    Some(match code {
        CODE_BTN_SOUTH => "south",
        CODE_BTN_EAST => "east",
        CODE_BTN_NORTH => {
            if uses_positional_face(family) {
                "north"
            } else {
                "west"
            }
        }
        CODE_BTN_WEST => {
            if uses_positional_face(family) {
                "west"
            } else {
                "north"
            }
        }
        CODE_BTN_C => "c",
        CODE_BTN_Z | CODE_KEY_RECORD => "share",
        CODE_BTN_TL => "l",
        CODE_BTN_TR => "r",
        CODE_BTN_TL2 => "zl",
        CODE_BTN_TR2 => "zr",
        CODE_BTN_SELECT => "view",
        CODE_BTN_START => "menu",
        CODE_BTN_MODE => "home",
        CODE_BTN_THUMBL => "l3",
        CODE_BTN_THUMBR => "r3",
        CODE_BTN_DPAD_UP => "up",
        CODE_BTN_DPAD_DOWN => "down",
        CODE_BTN_DPAD_LEFT => "left",
        CODE_BTN_DPAD_RIGHT => "right",
        CODE_BTN_GRIPL | CODE_BTN_TRIGGER_HAPPY1 => "gl",
        CODE_BTN_GRIPR | CODE_BTN_TRIGGER_HAPPY2 => "gr",
        CODE_BTN_GRIPL2 | CODE_BTN_TRIGGER_HAPPY3 => {
            if family == "switch2_pro" && code == CODE_BTN_TRIGGER_HAPPY3 {
                "c"
            } else {
                "gl2"
            }
        }
        CODE_BTN_GRIPR2 | CODE_BTN_TRIGGER_HAPPY4 => "gr2",
        CODE_KEY_MICMUTE => "mute",
        CODE_BTN_LEFT | CODE_BTN_TOUCH => "touchpad",
        _ => return None,
    })
}

struct Pad {
    stick_range: HashMap<u16, (i32, i32)>,
    hat: (i32, i32),
    stick: (f64, f64),
    stick_dir: Option<&'static str>,
    hat_dir: Option<&'static str>,
}

impl Pad {
    fn new(stick_range: HashMap<u16, (i32, i32)>) -> Self {
        Self {
            stick_range,
            hat: (0, 0),
            stick: (0.0, 0.0),
            stick_dir: None,
            hat_dir: None,
        }
    }

    fn norm(&self, code: u16, value: i32) -> f64 {
        let (low, high) = self.stick_range.get(&code).copied().unwrap_or((-32768, 32767));
        if high <= low {
            return 0.0;
        }
        ((f64::from(value - low) / f64::from(high - low)) * 2.0 - 1.0).clamp(-1.0, 1.0)
    }

    fn norm_trigger(&self, code: u16, value: i32) -> f64 {
        let (low, high) = self.stick_range.get(&code).copied().unwrap_or((0, 255));
        if high <= low {
            return 0.0;
        }
        (f64::from(value - low) / f64::from(high - low)).clamp(0.0, 1.0)
    }

    fn stick_direction(&self) -> Option<&'static str> {
        let (x, y) = self.stick;
        let size = x.abs().max(y.abs());
        let thr = if self.stick_dir.is_some() { STICK_OFF } else { STICK_ON };
        if size < thr {
            return None;
        }
        if x.abs() >= y.abs() {
            Some(if x > 0.0 { "right" } else { "left" })
        } else {
            Some(if y > 0.0 { "down" } else { "up" })
        }
    }

    fn hat_direction(&self) -> Option<&'static str> {
        let (x, y) = self.hat;
        if y != 0 {
            Some(if y > 0 { "down" } else { "up" })
        } else if x != 0 {
            Some(if x > 0 { "right" } else { "left" })
        } else {
            None
        }
    }

    fn update_dir(
        out: &mut Vec<(&'static str, bool)>,
        slot: &mut Option<&'static str>,
        now: Option<&'static str>,
    ) {
        if now != *slot {
            if let Some(old) = *slot {
                out.push((old, false));
            }
            if let Some(n) = now {
                out.push((n, true));
            }
            *slot = now;
        }
    }

    fn feed(&mut self, etype: EventType, code: u16, value: i32, family: &str) -> Vec<(&'static str, bool)> {
        let mut out = Vec::new();
        if etype == EventType::KEY {
            if let Some(mut name) = button_name(code) {
                if value == 0 || value == 1 {
                    if matches!(family, "switch_pro" | "switch2_pro") {
                        name = match name {
                            "a" => "b",
                            "b" => "a",
                            other => other,
                        };
                    }
                    out.push((name, value == 1));
                }
            }
        } else if etype == EventType::ABSOLUTE {
            if code == AbsoluteAxisCode::ABS_HAT0X.0 {
                self.hat.0 = value;
                let now = self.hat_direction();
                Self::update_dir(&mut out, &mut self.hat_dir, now);
            } else if code == AbsoluteAxisCode::ABS_HAT0Y.0 {
                self.hat.1 = value;
                let now = self.hat_direction();
                Self::update_dir(&mut out, &mut self.hat_dir, now);
            } else if code == AbsoluteAxisCode::ABS_X.0 || code == AbsoluteAxisCode::ABS_Y.0 {
                if code == AbsoluteAxisCode::ABS_X.0 {
                    self.stick.0 = self.norm(code, value);
                } else {
                    self.stick.1 = self.norm(code, value);
                }
                let now = self.stick_direction();
                Self::update_dir(&mut out, &mut self.stick_dir, now);
            }
        }
        out
    }
}

struct InspectState {
    family: &'static str,
    has_rx_ry: bool,
    lx: f64,
    ly: f64,
    rx: f64,
    ry: f64,
    lt: f64,
    rt: f64,
    hx: i32,
    hy: i32,
    lt_analog: bool,
    rt_analog: bool,
    buttons: BTreeSet<&'static str>,
    dpad_keys: BTreeSet<&'static str>,
    extra: BTreeSet<String>,
    dirty: bool,
    urgent: bool,
    last_emit: Instant,
}

impl InspectState {
    fn new(family: &'static str, has_rx_ry: bool) -> Self {
        Self {
            family,
            has_rx_ry,
            lx: 0.0,
            ly: 0.0,
            rx: 0.0,
            ry: 0.0,
            lt: 0.0,
            rt: 0.0,
            hx: 0,
            hy: 0,
            lt_analog: false,
            rt_analog: false,
            buttons: BTreeSet::new(),
            dpad_keys: BTreeSet::new(),
            extra: BTreeSet::new(),
            dirty: true,
            urgent: true,
            last_emit: Instant::now() - Duration::from_secs(1),
        }
    }

    fn feed(&mut self, pad: &Pad, etype: EventType, code: u16, value: i32) {
        if etype == EventType::KEY && (value == 0 || value == 1) {
            let pressed = value == 1;
            if let Some(name) = inspect_button_name(code, self.family) {
                if matches!(name, "up" | "down" | "left" | "right") {
                    if pressed {
                        self.dpad_keys.insert(name);
                    } else {
                        self.dpad_keys.remove(name);
                    }
                } else {
                    if pressed {
                        self.buttons.insert(name);
                    } else {
                        self.buttons.remove(name);
                    }
                    if name == "zl" && !self.lt_analog {
                        self.lt = if pressed { 1.0 } else { 0.0 };
                    }
                    if name == "zr" && !self.rt_analog {
                        self.rt = if pressed { 1.0 } else { 0.0 };
                    }
                }
            } else {
                let label = format!("BTN_{code}");
                if pressed {
                    self.extra.insert(label);
                } else {
                    self.extra.remove(&label);
                }
            }
            self.dirty = true;
            self.urgent = true;
        } else if etype == EventType::ABSOLUTE {
            match code {
                c if c == AbsoluteAxisCode::ABS_X.0 => {
                    self.lx = pad.norm(code, value);
                    self.dirty = true;
                }
                c if c == AbsoluteAxisCode::ABS_Y.0 => {
                    self.ly = pad.norm(code, value);
                    self.dirty = true;
                }
                c if c == AbsoluteAxisCode::ABS_RX.0 => {
                    self.rx = pad.norm(code, value);
                    self.dirty = true;
                }
                c if c == AbsoluteAxisCode::ABS_RY.0 => {
                    self.ry = pad.norm(code, value);
                    self.dirty = true;
                }
                c if c == AbsoluteAxisCode::ABS_Z.0 => {
                    if self.has_rx_ry {
                        self.lt_analog = true;
                        self.lt = pad.norm_trigger(code, value);
                    } else {
                        self.rx = pad.norm(code, value);
                    }
                    self.dirty = true;
                }
                c if c == AbsoluteAxisCode::ABS_RZ.0 => {
                    if self.has_rx_ry {
                        self.rt_analog = true;
                        self.rt = pad.norm_trigger(code, value);
                    } else {
                        self.ry = pad.norm(code, value);
                    }
                    self.dirty = true;
                }
                c if c == AbsoluteAxisCode::ABS_BRAKE.0 => {
                    self.lt_analog = true;
                    self.lt = pad.norm_trigger(code, value);
                    self.dirty = true;
                }
                c if c == AbsoluteAxisCode::ABS_GAS.0 => {
                    self.rt_analog = true;
                    self.rt = pad.norm_trigger(code, value);
                    self.dirty = true;
                }
                c if c == AbsoluteAxisCode::ABS_HAT0X.0 => {
                    self.hx = value.clamp(-1, 1);
                    self.dirty = true;
                    self.urgent = true;
                }
                c if c == AbsoluteAxisCode::ABS_HAT0Y.0 => {
                    self.hy = value.clamp(-1, 1);
                    self.dirty = true;
                    self.urgent = true;
                }
                _ => {}
            }
        }
    }

    fn snapshot(&self, id: &str) -> serde_json::Value {
        let mut btns: Vec<&str> = self.buttons.iter().copied().collect();
        let mut dpad: BTreeSet<&str> = self.dpad_keys.iter().copied().collect();
        if self.hy < 0 {
            dpad.insert("up");
        } else if self.hy > 0 {
            dpad.insert("down");
        }
        if self.hx < 0 {
            dpad.insert("left");
        } else if self.hx > 0 {
            dpad.insert("right");
        }
        btns.extend(dpad);
        let extra: Vec<&str> = self.extra.iter().map(String::as_str).collect();
        let round3 = |v: f64| (v * 1000.0).round() / 1000.0;
        json!({
            "t": "state",
            "id": id,
            "axes": {
                "lx": round3(self.lx),
                "ly": round3(self.ly),
                "rx": round3(self.rx),
                "ry": round3(self.ry),
                "lt": round3(self.lt),
                "rt": round3(self.rt),
                "hx": self.hx,
                "hy": self.hy,
            },
            "buttons": btns,
            "extra": extra,
        })
    }
}

#[derive(Clone)]
enum LedKind {
    RgbMulti(PathBuf),
    RgbSplit {
        red: PathBuf,
        green: PathBuf,
        blue: PathBuf,
    },
    Mono(PathBuf),
}

#[derive(Clone)]
struct LedInfo {
    name: String,
    kind: LedKind,
    writable: bool,
}

impl LedInfo {
    fn to_json(&self) -> serde_json::Value {
        match &self.kind {
            LedKind::RgbMulti(dir) => {
                let max = read_u32(&dir.join("max_brightness")).unwrap_or(255).max(1);
                let br = read_u32(&dir.join("brightness")).unwrap_or(0);
                let color: Vec<u32> = fs::read_to_string(dir.join("multi_intensity"))
                    .unwrap_or_default()
                    .split_whitespace()
                    .filter_map(|s| s.parse::<u32>().ok())
                    .take(3)
                    .collect();
                let rgb = if color.len() == 3 {
                    color
                } else {
                    vec![0, 0, 255]
                };
                json!({
                    "name": self.name,
                    "kind": "rgb",
                    "writable": self.writable,
                    "brightness": ((br * 100) / max).min(100),
                    "color": rgb,
                })
            }
            LedKind::RgbSplit { red, green, blue } => {
                let read_ch = |p: &Path| -> u32 {
                    let max = read_u32(&p.join("max_brightness")).unwrap_or(255).max(1);
                    let br = read_u32(&p.join("brightness")).unwrap_or(0);
                    ((br * 255) / max).min(255)
                };
                let (r, g, b) = (read_ch(red), read_ch(green), read_ch(blue));
                let br = ((r.max(g).max(b) * 100) / 255).min(100);
                json!({
                    "name": self.name,
                    "kind": "rgb",
                    "writable": self.writable,
                    "brightness": br,
                    "color": [r, g, b],
                })
            }
            LedKind::Mono(dir) => {
                let max = read_u32(&dir.join("max_brightness")).unwrap_or(255).max(1);
                let br = read_u32(&dir.join("brightness")).unwrap_or(0);
                json!({
                    "name": self.name,
                    "kind": "mono",
                    "writable": self.writable,
                    "brightness": ((br * 100) / max).min(100),
                })
            }
        }
    }

    fn set_rgb(&self, r: u8, g: u8, b: u8) -> bool {
        match &self.kind {
            LedKind::RgbMulti(dir) => {
                let max = read_u32(&dir.join("max_brightness")).unwrap_or(255).max(1);
                let ok1 = fs::write(dir.join("multi_intensity"), format!("{r} {g} {b}\n")).is_ok();
                let br = if r == 0 && g == 0 && b == 0 { 0 } else { max };
                let ok2 = fs::write(dir.join("brightness"), format!("{br}\n")).is_ok();
                ok1 || ok2
            }
            LedKind::RgbSplit { red, green, blue } => {
                let write_ch = |p: &Path, v: u8| -> bool {
                    let max = read_u32(&p.join("max_brightness")).unwrap_or(255).max(1);
                    let scaled = (u32::from(v) * max) / 255;
                    fs::write(p.join("brightness"), format!("{scaled}\n")).is_ok()
                };
                write_ch(red, r) | write_ch(green, g) | write_ch(blue, b)
            }
            LedKind::Mono(_) => false,
        }
    }

    fn set_brightness(&self, pct: u8) -> bool {
        let pct = u32::from(pct.min(100));
        match &self.kind {
            LedKind::RgbMulti(dir) | LedKind::Mono(dir) => {
                let max = read_u32(&dir.join("max_brightness")).unwrap_or(255).max(1);
                let val = (pct * max) / 100;
                fs::write(dir.join("brightness"), format!("{val}\n")).is_ok()
            }
            LedKind::RgbSplit { red, green, blue } => {
                let write_ch = |p: &Path| -> bool {
                    let max = read_u32(&p.join("max_brightness")).unwrap_or(255).max(1);
                    let val = (pct * max) / 100;
                    fs::write(p.join("brightness"), format!("{val}\n")).is_ok()
                };
                write_ch(red) | write_ch(green) | write_ch(blue)
            }
        }
    }
}

fn read_u32(path: &Path) -> Option<u32> {
    fs::read_to_string(path).ok()?.trim().parse::<u32>().ok()
}

fn read_trimmed(path: &Path) -> String {
    fs::read_to_string(path)
        .map(|s| s.trim().to_owned())
        .unwrap_or_default()
}

fn is_writable(path: &Path) -> bool {
    OpenOptions::new().write(true).open(path).is_ok()
}

fn event_sysfs(path: &Path) -> PathBuf {
    let base = path.file_name().and_then(|s| s.to_str()).unwrap_or("");
    fs::canonicalize(format!("/sys/class/input/{base}")).unwrap_or_default()
}

fn is_virtual_sysfs(sysfs: &Path) -> bool {
    sysfs.to_string_lossy().contains("/devices/virtual/")
}

fn is_pad_dev(dev: &Device, sysfs: &Path, allow_virtual: bool) -> bool {
    let Some(keys) = dev.supported_keys() else {
        return false;
    };
    if !keys.contains(KeyCode::BTN_SOUTH) {
        return false;
    }
    let Some(axes) = dev.supported_absolute_axes() else {
        return false;
    };
    if !axes.contains(AbsoluteAxisCode::ABS_X) && !axes.contains(AbsoluteAxisCode::ABS_HAT0X) {
        return false;
    }
    allow_virtual || !is_virtual_sysfs(sysfs)
}

fn sysfs_has_bit(cap_text: &str, bit: usize) -> bool {
    let bits_per_word = usize::BITS as usize;
    let words: Vec<&str> = cap_text.split_whitespace().collect();
    let idx = bit / bits_per_word;
    if idx >= words.len() {
        return false;
    }
    // Linux sysfs bitmaps are printed most-significant word first.
    let word_str = words[words.len() - 1 - idx];
    let Ok(word) = usize::from_str_radix(word_str, 16) else {
        return false;
    };
    ((word >> (bit % bits_per_word)) & 1) != 0
}

fn battery_dir(sysfs: &Path) -> Option<PathBuf> {
    let mut here = sysfs.to_path_buf();
    for _ in 0..6 {
        let ps = here.join("power_supply");
        if ps.is_dir() {
            if let Ok(rd) = fs::read_dir(&ps) {
                let mut names: Vec<_> = rd.filter_map(|e| e.ok()).map(|e| e.path()).collect();
                names.sort();
                return names.into_iter().next();
            }
        }
        here = here.parent()?.to_path_buf();
    }
    None
}

fn discover_leds(sysfs: &Path) -> Vec<LedInfo> {
    let mut here = sysfs.to_path_buf();
    let mut led_dirs: Vec<PathBuf> = Vec::new();
    for _ in 0..6 {
        let ld = here.join("leds");
        if ld.is_dir() {
            if let Ok(rd) = fs::read_dir(&ld) {
                let mut entries: Vec<_> = rd.filter_map(|e| e.ok()).map(|e| e.path()).collect();
                entries.sort();
                led_dirs.extend(entries);
            }
            break;
        }
        let Some(p) = here.parent() else { break };
        here = p.to_path_buf();
    }
    let mut out = Vec::new();
    let mut rgb_groups: HashMap<String, (Option<PathBuf>, Option<PathBuf>, Option<PathBuf>)> =
        HashMap::new();

    for dir in led_dirs {
        let Some(fname) = dir
            .file_name()
            .and_then(|s| s.to_str())
            .map(str::to_owned)
        else {
            continue;
        };
        if dir.join("multi_intensity").is_file() {
            let writable = is_writable(&dir.join("multi_intensity"))
                && is_writable(&dir.join("brightness"));
            out.push(LedInfo {
                name: "lightbar".into(),
                kind: LedKind::RgbMulti(dir),
                writable,
            });
            continue;
        }
        if let Some(prefix) = fname.strip_suffix(":red") {
            rgb_groups.entry(prefix.to_owned()).or_default().0 = Some(dir);
            continue;
        }
        if let Some(prefix) = fname.strip_suffix(":green") {
            rgb_groups.entry(prefix.to_owned()).or_default().1 = Some(dir);
            continue;
        }
        if let Some(prefix) = fname.strip_suffix(":blue") {
            rgb_groups.entry(prefix.to_owned()).or_default().2 = Some(dir);
            continue;
        }
        if dir.join("brightness").is_file() {
            let short = fname.rsplit(':').next().unwrap_or(&fname).to_owned();
            // Skip player1..player4 indicator spam unless it's a main/home/global/mute LED.
            if short.starts_with("player") && short != "player1" {
                continue;
            }
            let writable = is_writable(&dir.join("brightness"));
            out.push(LedInfo {
                name: short,
                kind: LedKind::Mono(dir),
                writable,
            });
        }
    }

    let mut prefixes: Vec<_> = rgb_groups.into_iter().collect();
    prefixes.sort_by(|a, b| a.0.cmp(&b.0));
    for (_prefix, (r, g, b)) in prefixes {
        if let (Some(red), Some(green), Some(blue)) = (r, g, b) {
            let writable = is_writable(&red.join("brightness"))
                && is_writable(&green.join("brightness"))
                && is_writable(&blue.join("brightness"));
            out.push(LedInfo {
                name: "lightbar".into(),
                kind: LedKind::RgbSplit { red, green, blue },
                writable,
            });
        }
    }
    out
}

fn read_battery(path: Option<&Path>) -> Option<serde_json::Value> {
    let path = path?;
    let pct = read_trimmed(&path.join("capacity"));
    let value = if !pct.is_empty() && pct.chars().all(|c| c.is_ascii_digit()) {
        pct.parse::<i64>().ok()
    } else {
        match read_trimmed(&path.join("capacity_level")).as_str() {
            "Full" => Some(100),
            "High" => Some(75),
            "Normal" => Some(50),
            "Low" => Some(20),
            "Critical" => Some(5),
            _ => None,
        }
    }?;
    let status = read_trimmed(&path.join("status"));
    Some(json!({
        "pct": value,
        "status": if status.is_empty() { "Unknown".into() } else { status },
    }))
}

fn is_known_usb_controller(vendor: u16, product: u16) -> bool {
    matches!(
        (vendor, product),
        (0x057e, 0x2069) // Switch 2 Pro Controller
            | (0x057e, 0x2066) // Joy-Con 2 R
            | (0x057e, 0x2067) // Joy-Con 2 L
            | (0x057e, 0x2073) // Switch 2 GameCube Controller
            | (0x057e, 0x2009) // Switch Pro Controller
            | (0x054c, 0x0ce6) // DualSense
            | (0x054c, 0x0df2) // DualSense Edge
            | (0x045e, 0x0b12) // Xbox Series USB
            | (0x045e, 0x0b20) // Xbox Elite 2 USB
    )
}

fn scan_usb_only_pads(existing_vid_pid: &HashSet<(u16, u16)>) -> Vec<serde_json::Value> {
    let Ok(rd) = fs::read_dir("/sys/bus/usb/devices") else {
        return Vec::new();
    };
    let mut entries: Vec<_> = rd
        .filter_map(|e| e.ok())
        .map(|e| e.path())
        .filter(|p| {
            p.file_name()
                .and_then(|s| s.to_str())
                .is_some_and(|n| !n.contains(':') && !n.starts_with("usb"))
        })
        .collect();
    entries.sort();

    let mut out = Vec::new();
    for dir in entries {
        let vendor = u16::from_str_radix(&read_trimmed(&dir.join("idVendor")), 16).unwrap_or(0);
        let product = u16::from_str_radix(&read_trimmed(&dir.join("idProduct")), 16).unwrap_or(0);
        if !is_known_usb_controller(vendor, product) || existing_vid_pid.contains(&(vendor, product))
        {
            continue;
        }
        let dev_id = dir
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("usb")
            .to_owned();
        let name = read_trimmed(&dir.join("product"));
        let serial = read_trimmed(&dir.join("serial"));
        let family = detect_family(vendor, product, &name);
        // Check if any HID/vendor USB interface is claimed exclusively by userspace (e.g. Steam usbfs).
        let mut busy = "";
        if let Ok(ird) = fs::read_dir(&dir) {
            for ent in ird.filter_map(|e| e.ok()) {
                let iname = ent.file_name().to_string_lossy().into_owned();
                if !iname.starts_with(&format!("{dev_id}:")) {
                    continue;
                }
                if let Ok(link) = fs::read_link(ent.path().join("driver")) {
                    if link.file_name().and_then(|s| s.to_str()) == Some("usbfs") {
                        busy = "usbfs";
                        break;
                    }
                }
            }
        }
        out.push(json!({
            "id": format!("usb-{dev_id}"),
            "name": if name.is_empty() { "USB Controller".to_owned() } else { name },
            "vendor": format!("{vendor:04x}"),
            "product": format!("{product:04x}"),
            "family": family,
            "bus": "usb",
            "uniq": serial,
            "battery": serde_json::Value::Null,
            "rumble": false,
            "leds": [],
            "busy": busy,
        }));
    }
    out
}

fn scan_sysfs_pads(allow_virtual: bool) -> Vec<serde_json::Value> {
    let Ok(rd) = fs::read_dir("/sys/class/input") else {
        return Vec::new();
    };
    let mut entries: Vec<_> = rd
        .filter_map(|e| e.ok())
        .map(|e| e.file_name().to_string_lossy().into_owned())
        .filter(|n| n.starts_with("event"))
        .collect();
    entries.sort();

    let mut pads = Vec::new();
    for id in entries {
        let Ok(sysfs) = fs::canonicalize(format!("/sys/class/input/{id}")) else {
            continue;
        };
        if !allow_virtual && is_virtual_sysfs(&sysfs) {
            continue;
        }
        let dev_dir = sysfs.join("device");
        let keys = read_trimmed(&dev_dir.join("capabilities/key"));
        if !sysfs_has_bit(&keys, CODE_BTN_SOUTH as usize) {
            continue;
        }
        let abs = read_trimmed(&dev_dir.join("capabilities/abs"));
        if !sysfs_has_bit(&abs, AbsoluteAxisCode::ABS_X.0 as usize)
            && !sysfs_has_bit(&abs, AbsoluteAxisCode::ABS_HAT0X.0 as usize)
        {
            continue;
        }
        let name = read_trimmed(&dev_dir.join("name"));
        let vendor = u16::from_str_radix(&read_trimmed(&dev_dir.join("id/vendor")), 16).unwrap_or(0);
        let product =
            u16::from_str_radix(&read_trimmed(&dev_dir.join("id/product")), 16).unwrap_or(0);
        let bustype =
            u16::from_str_radix(&read_trimmed(&dev_dir.join("id/bustype")), 16).unwrap_or(0);
        let uniq = read_trimmed(&dev_dir.join("uniq"));
        let bus = match bustype {
            0x0003 => "usb",
            0x0005 => "bluetooth",
            _ => "other",
        };
        let family = detect_family(vendor, product, &name);
        let bat = battery_dir(&sysfs);
        let leds = discover_leds(&sysfs);
        let ff_cap = read_trimmed(&dev_dir.join("capabilities/ff"));
        let rumble = sysfs_has_bit(&ff_cap, FFEffectCode::FF_RUMBLE.0 as usize);
        let leds_json: Vec<_> = leds.iter().map(LedInfo::to_json).collect();
        pads.push(json!({
            "id": id,
            "name": name,
            "vendor": format!("{vendor:04x}"),
            "product": format!("{product:04x}"),
            "family": family,
            "bus": bus,
            "uniq": uniq,
            "battery": read_battery(bat.as_deref()),
            "rumble": rumble,
            "leds": leds_json,
        }));
    }
    pads
}

fn make_virtual(dev: &Device) -> io::Result<VirtualDevice> {
    let name = dev.name().unwrap_or("sea-gamepad-relay");
    let mut builder = VirtualDevice::builder()?
        .name(name)
        .input_id(dev.input_id());
    if let Some(keys) = dev.supported_keys() {
        builder = builder.with_keys(keys)?;
    }
    if let Ok(abs) = dev.get_absinfo() {
        for (code, info) in abs {
            let setup = UinputAbsSetup::new(code, info);
            builder = builder.with_absolute_axis(&setup)?;
        }
    }
    builder.build()
}

struct Slot {
    id: String,
    name: String,
    vendor: u16,
    product: u16,
    family: &'static str,
    bus: &'static str,
    uniq: String,
    pad: Pad,
    battery: Option<PathBuf>,
    leds: Vec<LedInfo>,
    rumble: bool,
    path: PathBuf,
    inspect: InspectState,
    ff_active: Vec<(Instant, FFEffect)>,
}

struct Reader {
    allow_virtual: bool,
    inspect: bool,
    devices: HashMap<RawFd, (Device, Slot)>,
    seen: HashSet<PathBuf>,
    paused: bool,
    exclusive: bool,
    relay: bool,
    virtuals: HashMap<RawFd, VirtualDevice>,
    held: Option<(&'static str, Instant)>,
    last_pads: Option<String>,
}

impl Reader {
    fn new(allow_virtual: bool, inspect: bool) -> Self {
        Self {
            allow_virtual,
            inspect,
            devices: HashMap::new(),
            seen: HashSet::new(),
            paused: false,
            exclusive: false,
            relay: false,
            virtuals: HashMap::new(),
            held: None,
            last_pads: None,
        }
    }

    fn scan(&mut self) {
        if self.paused {
            self.report();
            return;
        }
        let Ok(rd) = fs::read_dir("/dev/input") else {
            return;
        };
        let paths: HashSet<PathBuf> = rd
            .filter_map(|e| e.ok())
            .map(|e| e.path())
            .filter(|p| {
                p.file_name()
                    .and_then(|n| n.to_str())
                    .is_some_and(|n| n.starts_with("event"))
            })
            .collect();
        self.seen.retain(|p| paths.contains(p));
        let mut newcomers: Vec<_> = paths.difference(&self.seen).cloned().collect();
        newcomers.sort();
        for path in newcomers {
            self.seen.insert(path.clone());
            let Ok(mut dev) = Device::open(&path) else {
                continue;
            };
            let sysfs = event_sysfs(&path);
            if !is_pad_dev(&dev, &sysfs, self.allow_virtual) {
                continue;
            }
            let mut ranges = HashMap::new();
            let mut has_rx_ry = false;
            if let Ok(abs) = dev.get_absinfo() {
                for (code, info) in abs {
                    if code == AbsoluteAxisCode::ABS_RX || code == AbsoluteAxisCode::ABS_RY {
                        has_rx_ry = true;
                    }
                    ranges.insert(code.0, (info.minimum(), info.maximum()));
                }
            }
            let id = path
                .file_name()
                .and_then(|s| s.to_str())
                .unwrap_or("")
                .to_owned();
            let name = dev.name().unwrap_or("").to_owned();
            let iid = dev.input_id();
            let vendor = iid.vendor();
            let product = iid.product();
            let family = detect_family(vendor, product, &name);
            let bus = match iid.bus_type() {
                BusType::BUS_USB => "usb",
                BusType::BUS_BLUETOOTH => "bluetooth",
                _ => "other",
            };
            let uniq = dev
                .unique_name()
                .map(str::to_owned)
                .unwrap_or_else(|| read_trimmed(&sysfs.join("device/uniq")));
            let bat = battery_dir(&sysfs);
            let leds = discover_leds(&sysfs);
            let rumble = dev
                .supported_ff()
                .is_some_and(|ff| ff.contains(FFEffectCode::FF_RUMBLE))
                && is_writable(&path);

            let pad = Pad::new(ranges);
            let mut inspect_state = InspectState::new(family, has_rx_ry);
            if self.inspect {
                // Seed initial axis/button state so drift or held keys show immediately.
                if let Ok(abs_state) = dev.get_abs_state() {
                    for (code_idx, info) in abs_state.iter().enumerate() {
                        inspect_state.feed(&pad, EventType::ABSOLUTE, code_idx as u16, info.value);
                    }
                }
                if let Ok(key_state) = dev.get_key_state() {
                    for k in key_state.iter() {
                        inspect_state.feed(&pad, EventType::KEY, k.0, 1);
                    }
                }
                inspect_state.dirty = true;
                inspect_state.urgent = true;
            }

            let _ = dev.set_nonblocking(true);
            if !self.inspect && (self.exclusive || self.relay) {
                let _ = dev.grab();
            }
            let fd = dev.as_raw_fd();
            if !self.inspect && self.relay {
                if let Ok(ui) = make_virtual(&dev) {
                    self.virtuals.insert(fd, ui);
                }
            }
            self.devices.insert(
                fd,
                (
                    dev,
                    Slot {
                        id,
                        name,
                        vendor,
                        product,
                        family,
                        bus,
                        uniq,
                        pad,
                        battery: bat,
                        leds,
                        rumble,
                        path,
                        inspect: inspect_state,
                        ff_active: Vec::new(),
                    },
                ),
            );
        }
        if !self.inspect && (self.exclusive || self.relay) {
            for (dev, _) in self.devices.values_mut() {
                let _ = dev.grab();
            }
        }
        self.report();
        if self.inspect {
            self.flush_inspect(true);
        }
    }

    fn report(&mut self) {
        let mut pads = if self.paused {
            scan_sysfs_pads(self.allow_virtual)
        } else {
            let mut items: Vec<(&String, serde_json::Value)> = Vec::new();
            for (_dev, slot) in self.devices.values() {
                let leds_json: Vec<_> = slot.leds.iter().map(LedInfo::to_json).collect();
                items.push((
                    &slot.id,
                    json!({
                        "id": slot.id,
                        "name": slot.name,
                        "vendor": format!("{:04x}", slot.vendor),
                        "product": format!("{:04x}", slot.product),
                        "family": slot.family,
                        "bus": slot.bus,
                        "uniq": slot.uniq,
                        "battery": read_battery(slot.battery.as_deref()),
                        "rumble": slot.rumble,
                        "leds": leds_json,
                        "busy": "",
                    }),
                ));
            }
            items.sort_by(|a, b| a.0.cmp(b.0));
            items.into_iter().map(|(_, v)| v).collect()
        };
        let mut seen_vp: HashSet<(u16, u16)> = HashSet::new();
        for p in &pads {
            if let (Some(vs), Some(ps)) = (p["vendor"].as_str(), p["product"].as_str()) {
                if let (Ok(v), Ok(pr)) = (u16::from_str_radix(vs, 16), u16::from_str_radix(ps, 16))
                {
                    seen_vp.insert((v, pr));
                }
            }
        }
        pads.extend(scan_usb_only_pads(&seen_vp));
        pads.sort_by(|a, b| a["id"].as_str().cmp(&b["id"].as_str()));
        let s = serde_json::to_string(&pads).unwrap_or_default();
        if self.last_pads.as_deref() != Some(s.as_str()) {
            self.last_pads = Some(s);
            emit(json!({"t": "pads", "pads": pads}));
        }
    }

    fn drop_fd(&mut self, fd: RawFd) {
        if let Some((_dev, slot)) = self.devices.remove(&fd) {
            self.seen.remove(&slot.path);
        }
        self.virtuals.remove(&fd);
        self.release_held();
        self.report();
    }

    fn release_held(&mut self) {
        if let Some((name, _)) = self.held.take() {
            emit(json!({"t": "release", "b": name}));
        }
    }

    fn set_exclusive(&mut self, on: bool) {
        if self.inspect || on == self.exclusive {
            return;
        }
        self.exclusive = on;
        for (dev, _) in self.devices.values_mut() {
            if on {
                let _ = dev.grab();
            } else {
                let _ = dev.ungrab();
            }
        }
    }

    fn open_virtual(&mut self, fd: RawFd) {
        if self.virtuals.contains_key(&fd) {
            return;
        }
        if let Some((dev, _)) = self.devices.get(&fd) {
            if let Ok(ui) = make_virtual(dev) {
                self.virtuals.insert(fd, ui);
            }
        }
    }

    fn close_virtual(&mut self) {
        self.virtuals.clear();
    }

    fn set_paused(&mut self, paused: bool) {
        if self.inspect || paused == self.paused {
            return;
        }
        self.paused = paused;
        if paused {
            self.release_held();
            self.devices.clear();
            self.seen.clear();
            self.close_virtual();
            // Keep pad presence & battery reporting alive via sysfs without holding event fds.
            self.report();
        } else {
            self.scan();
        }
    }

    fn rumble_pad(&mut self, target_id: &str, strong_pct: u8, weak_pct: u8, ms: u16) {
        let strong = ((u32::from(strong_pct.min(100)) * 0xffff) / 100) as u16;
        let weak = ((u32::from(weak_pct.min(100)) * 0xffff) / 100) as u16;
        let length = ms.clamp(40, 1500);
        let data = FFEffectData {
            direction: 0,
            trigger: FFTrigger {
                button: 0,
                interval: 0,
            },
            replay: FFReplay { length, delay: 0 },
            kind: FFEffectKind::Rumble {
                strong_magnitude: strong,
                weak_magnitude: weak,
            },
        };
        let expires = Instant::now() + Duration::from_millis(u64::from(length) + 120);
        for (dev, slot) in self.devices.values_mut() {
            if target_id != "*" && slot.id != target_id {
                continue;
            }
            if !slot.rumble {
                continue;
            }
            if let Ok(mut eff) = dev.upload_ff_effect(data) {
                if eff.play(1).is_ok() {
                    slot.ff_active.push((expires, eff));
                }
            }
        }
    }

    fn set_led_rgb(&mut self, target_id: &str, r: u8, g: u8, b: u8) {
        let mut changed = false;
        for (_dev, slot) in self.devices.values_mut() {
            if target_id != "*" && slot.id != target_id {
                continue;
            }
            for led in &slot.leds {
                if led.set_rgb(r, g, b) {
                    changed = true;
                }
            }
        }
        if changed {
            self.last_pads = None;
            self.report();
        }
    }

    fn set_led_brightness(&mut self, target_id: &str, pct: u8) {
        let mut changed = false;
        for (_dev, slot) in self.devices.values_mut() {
            if target_id != "*" && slot.id != target_id {
                continue;
            }
            for led in &slot.leds {
                if led.set_brightness(pct) {
                    changed = true;
                }
            }
        }
        if changed {
            self.last_pads = None;
            self.report();
        }
    }

    fn prune_ff(&mut self, now: Instant) {
        for (_dev, slot) in self.devices.values_mut() {
            slot.ff_active.retain(|(exp, _)| *exp > now);
        }
    }

    fn apply_word(&mut self, line: &str) {
        let parts: Vec<&str> = line.split_whitespace().collect();
        let Some(&cmd) = parts.first() else { return };
        match cmd {
            "pause" => {
                self.relay = false;
                self.close_virtual();
                self.exclusive = false;
                self.set_paused(true);
            }
            "resume" | "grab" | "ungrab" | "relay" => {
                self.set_paused(false);
                if cmd != "relay" {
                    self.relay = false;
                    self.close_virtual();
                }
                self.set_exclusive(matches!(cmd, "grab" | "relay"));
                if cmd == "relay" && !self.inspect {
                    self.relay = true;
                    let fds: Vec<_> = self.devices.keys().copied().collect();
                    for fd in fds {
                        if let Some((dev, _)) = self.devices.get_mut(&fd) {
                            let _ = dev.grab();
                        }
                        self.open_virtual(fd);
                    }
                }
            }
            "rumble" => {
                let id = parts.get(1).copied().unwrap_or("*");
                let strong = parts.get(2).and_then(|s| s.parse::<u8>().ok()).unwrap_or(65);
                let weak = parts.get(3).and_then(|s| s.parse::<u8>().ok()).unwrap_or(65);
                let ms = parts.get(4).and_then(|s| s.parse::<u16>().ok()).unwrap_or(240);
                self.rumble_pad(id, strong, weak, ms);
            }
            "led" => {
                if let (Some(&id), Some(r), Some(g), Some(b)) = (
                    parts.get(1),
                    parts.get(2).and_then(|s| s.parse::<u8>().ok()),
                    parts.get(3).and_then(|s| s.parse::<u8>().ok()),
                    parts.get(4).and_then(|s| s.parse::<u8>().ok()),
                ) {
                    self.set_led_rgb(id, r, g, b);
                }
            }
            "led_brightness" => {
                if let (Some(&id), Some(pct)) = (
                    parts.get(1),
                    parts.get(2).and_then(|s| s.parse::<u8>().ok()),
                ) {
                    self.set_led_brightness(id, pct);
                }
            }
            _ => {}
        }
    }

    fn handle(&mut self, name: &'static str, pressed: bool) {
        emit(json!({"t": if pressed { "press" } else { "release" }, "b": name}));
        if matches!(name, "up" | "down" | "left" | "right") {
            if pressed {
                self.held = Some((
                    name,
                    Instant::now() + Duration::from_secs_f64(REPEAT_FIRST),
                ));
            } else if self.held.map(|(n, _)| n) == Some(name) {
                self.held = None;
            }
        }
    }

    fn flush_inspect(&mut self, force: bool) {
        let now = Instant::now();
        let min_gap = Duration::from_millis(INSPECT_MIN_MS);
        for (_dev, slot) in self.devices.values_mut() {
            if !slot.inspect.dirty {
                continue;
            }
            if force || slot.inspect.urgent || now.duration_since(slot.inspect.last_emit) >= min_gap
            {
                emit(slot.inspect.snapshot(&slot.id));
                slot.inspect.dirty = false;
                slot.inspect.urgent = false;
                slot.inspect.last_emit = now;
            }
        }
    }

    fn read_fd(&mut self, fd: RawFd) {
        let relay = self.relay;
        let inspect = self.inspect;
        let fetched = {
            let Some((dev, _)) = self.devices.get_mut(&fd) else {
                return;
            };
            match dev.fetch_events() {
                Ok(iter) => Ok(iter.collect::<Vec<_>>()),
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => return,
                Err(_) => Err(()),
            }
        };
        let Ok(events) = fetched else {
            self.drop_fd(fd);
            return;
        };
        for ev in events {
            if inspect {
                if let Some((_, slot)) = self.devices.get_mut(&fd) {
                    slot.inspect.feed(&slot.pad, ev.event_type(), ev.code(), ev.value());
                }
                continue;
            }
            if relay {
                if ev.event_type() == EventType::KEY
                    && ev.code() == KeyCode::BTN_MODE.0
                    && (ev.value() == 0 || ev.value() == 1)
                {
                    self.handle("home", ev.value() == 1);
                    continue;
                }
                if let Some(ui) = self.virtuals.get_mut(&fd) {
                    let _ = ui.emit(&[ev]);
                }
                continue;
            }
            let Some((_, slot)) = self.devices.get_mut(&fd) else {
                return;
            };
            let changes = slot.pad.feed(ev.event_type(), ev.code(), ev.value(), slot.family);
            for (name, pressed) in changes {
                self.handle(name, pressed);
            }
        }
        if inspect {
            self.flush_inspect(false);
        }
    }

    fn run(&mut self) {
        self.scan();
        let mut next_scan = Instant::now() + Duration::from_secs_f64(SCAN_EVERY);
        let mut next_battery = Instant::now() + Duration::from_secs_f64(BATTERY_EVERY);
        let stdin = io::stdin();
        let mut stdin_lock = stdin.lock();
        let mut line = String::new();
        let stdin_fd = io::stdin().as_raw_fd();

        loop {
            let now = Instant::now();
            let mut wait_ms = ((next_scan.saturating_duration_since(now)).as_secs_f64() * 1000.0)
                .clamp(0.0, 2000.0) as u16;
            if let Some((_, when)) = self.held {
                let w = (when.saturating_duration_since(now).as_secs_f64() * 1000.0)
                    .clamp(0.0, 2000.0) as u16;
                wait_ms = wait_ms.min(w);
            }
            if self.inspect && self.devices.values().any(|(_, s)| s.inspect.dirty) {
                wait_ms = wait_ms.min(INSPECT_MIN_MS as u16);
            }
            if self.devices.values().any(|(_, s)| !s.ff_active.is_empty()) {
                wait_ms = wait_ms.min(100);
            }

            let device_fds: Vec<RawFd> = self.devices.keys().copied().collect();
            let mut poll_fds: Vec<PollFd> = Vec::with_capacity(device_fds.len() + 1);
            for &fd in &device_fds {
                let borrowed = unsafe { BorrowedFd::borrow_raw(fd) };
                poll_fds.push(PollFd::new(borrowed, PollFlags::POLLIN));
            }
            let stdin_borrowed = unsafe { BorrowedFd::borrow_raw(stdin_fd) };
            poll_fds.push(PollFd::new(stdin_borrowed, PollFlags::POLLIN));

            let _ = poll(&mut poll_fds, PollTimeout::from(wait_ms));

            if let Some(revents) = poll_fds.last().and_then(|p| p.revents()) {
                if revents.contains(PollFlags::POLLIN) {
                    line.clear();
                    match stdin_lock.read_line(&mut line) {
                        Ok(0) => return,
                        Ok(_) => self.apply_word(line.trim()),
                        Err(_) => return,
                    }
                }
            }

            for (i, &fd) in device_fds.iter().enumerate() {
                if let Some(revents) = poll_fds.get(i).and_then(|p| p.revents()) {
                    if revents.intersects(PollFlags::POLLIN | PollFlags::POLLERR | PollFlags::POLLHUP)
                    {
                        self.read_fd(fd);
                    }
                }
            }

            let now = Instant::now();
            self.prune_ff(now);
            if self.inspect {
                self.flush_inspect(false);
            }
            if !self.inspect {
                if let Some((name, when)) = self.held {
                    if now >= when {
                        emit(json!({"t": "press", "b": name}));
                        self.held = Some((name, now + Duration::from_secs_f64(REPEAT_NEXT)));
                    }
                }
            }
            if now >= next_scan {
                next_scan = now + Duration::from_secs_f64(SCAN_EVERY);
                self.scan();
            }
            if now >= next_battery {
                next_battery = now + Duration::from_secs_f64(BATTERY_EVERY);
                self.report();
            }
        }
    }
}

fn main() {
    let _ = AttributeSet::<KeyCode>::new();
    let _ = AbsInfo::new(0, -32768, 32767, 0, 0, 0);
    let _ = InputEvent::new(EventType::SYNCHRONIZATION.0, 0, 0);

    let allow_virtual = env::args().any(|a| a == "--allow-virtual");
    let inspect = env::args().any(|a| a == "--inspect");
    Reader::new(allow_virtual, inspect).run();
}
