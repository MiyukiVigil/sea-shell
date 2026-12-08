use serde::{Deserialize, Serialize};

/// Control messages sent over `Channel::Control` as UTF-8 JSON.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ControlMsg {
    /// Initial handshake sent by both sides immediately after TLS connects.
    Hello {
        device_id: String,
        device_name: String,
        device_type: String, // "phone" | "tablet" | "desktop"
        protocol: u32,
        #[serde(default)]
        pair_token: Option<String>,
        #[serde(default)]
        capabilities: Vec<String>,
    },
    /// Pairing acknowledgement from desktop to phone.
    PairAck {
        accepted: bool,
        #[serde(default)]
        reason: Option<String>,
        device_id: String,
        device_name: String,
    },
    /// Periodic keepalive.
    Ping { ts: u64 },
    Pong { ts: u64 },

    /// Phone hardware & network telemetry.
    Telemetry {
        battery: i32,
        charging: bool,
        #[serde(default)]
        signal: i32, // 0..4, -1 unknown
        #[serde(default)]
        network: String, // e.g. "5G", "LTE", "Wi-Fi"
        #[serde(default)]
        screen_w: u32,
        #[serde(default)]
        screen_h: u32,
        #[serde(default)]
        rotation: u16, // 0, 90, 180, 270
        #[serde(default)]
        mirroring: bool,
    },

    /// Phone notification posted/updated.
    NotifPost {
        id: String,
        app: String,
        package: String,
        title: String,
        body: String,
        #[serde(default)]
        time_ms: u64,
        #[serde(default)]
        can_reply: bool,
        #[serde(default)]
        silent: bool,
        /// Optional base64-encoded PNG app icon (small 48x48).
        #[serde(default)]
        icon_b64: Option<String>,
    },
    /// Notification dismissed (phone -> desktop or desktop -> phone).
    NotifDismiss { id: String },
    /// Desktop -> phone inline reply to a notification.
    NotifReply { id: String, text: String },
    /// Phone -> desktop reply result feedback.
    NotifReplyResult {
        id: String,
        ok: bool,
        #[serde(default)]
        error: Option<String>,
    },

    /// Bidirectional clipboard text sync.
    Clipboard {
        text: String,
        #[serde(default)]
        ts: u64,
    },

    /// Bidirectional image clipboard sync (PNG/JPEG base64, capped to 8 MB).
    ClipboardImage {
        #[serde(default = "default_img_mime")]
        mime: String,
        data_b64: String,
        #[serde(default)]
        ts: u64,
    },

    /// Sea Hub (Huawei SuperHub style) recent media / shared items sync.
    HubSync {
        items: Vec<HubEntryWire>,
    },
    HubItem {
        item: HubEntryWire,
    },
    /// Desktop asks phone for a fresh Sea Hub list.
    HubRequest,
    /// Desktop requests an on-demand file pull by Android MediaStore/SAF URI.
    PullMedia {
        request_id: String, // 32-char lowercase hex UUID used as transfer_id
        uri: String,
        name: String,
    },

    /// SMS & Call alerts.
    SmsReceived {
        id: String,
        sender: String,
        address: String,
        body: String,
        #[serde(default)]
        time_ms: u64,
    },
    SmsSend {
        address: String,
        body: String,
    },
    CallState {
        state: String, // "ringing" | "talking" | "ended" | "missed"
        caller: String,
        number: String,
    },
    CallAction {
        action: String, // "silence" | "decline" | "answer"
    },

    /// Find My Phone ring / stop.
    Ring {
        #[serde(default = "default_true")]
        start: bool,
    },

    /// Media playback remote control (bidirectional).
    MediaControl {
        action: String, // "play_pause" | "next" | "prev" | "vol_up" | "vol_down"
    },

    /// Sea-shell PC Control Deck actions (phone -> PC: lock, sleep, gamemode, darkmode,
    /// next_wallpaper, find_pc, screenshot_to_phone, slide_prev, slide_next).
    PcAction {
        action: String,
    },

    /// Bidirectional URL handoff (opens in browser on receiver).
    OpenUrl {
        url: String,
    },

    /// File transfer control messages (payload chunks flow on `Channel::File`).
    FileOffer {
        transfer_id: String, // 32-char lowercase hex UUID
        name: String,
        size: u64,
        #[serde(default)]
        mime: String,
    },
    FileDone {
        transfer_id: String,
        sha256: String,
    },

    /// Screen mirror lifecycle.
    MirrorStart {
        #[serde(default = "default_max_dim")]
        max_dim: u32,
        #[serde(default = "default_fps")]
        fps: u32,
        #[serde(default = "default_bitrate")]
        bitrate_kbps: u32,
        #[serde(default)]
        audio: bool,
    },
    MirrorStop,
    MirrorStatus {
        active: bool,
        #[serde(default)]
        width: u32,
        #[serde(default)]
        height: u32,
        #[serde(default)]
        codec: String, // "h264"
        #[serde(default)]
        audio: bool,
        #[serde(default)]
        error: Option<String>,
    },
    /// Request an immediate H.264 IDR keyframe (e.g. when a new viewer attaches).
    MirrorKeyframe,

    /// Remote touch / key / nav input from desktop viewer -> phone AccessibilityService.
    Input {
        #[serde(flatten)]
        event: InputEvent,
    },

    /// Live Tok theme push (desktop → phone) from ~/.config/sea-shell/appearance.json.
    ThemeSync {
        accent: String,
        mode: String, // "light" | "dark"
        #[serde(default)]
        radius: u32,
        #[serde(default)]
        font: String,
    },

    /// Custom Sea Deck tiles (desktop → phone) from ~/.config/sea-shell/phone-deck.json.
    DeckSync {
        tiles: Vec<DeckTile>,
    },

    /// Sea Guard anti-doomscroll policy push (desktop → phone).
    GuardPolicySync {
        policy_json: String,
    },

    /// Sea Guard shared daily pool CRDT usage sync (bidirectional).
    GuardUsageSync {
        day: String,
        devices: std::collections::BTreeMap<String, u64>,
    },
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DeckTile {
    pub id: String,
    pub label: String,
    #[serde(default)]
    pub icon: String,
    #[serde(default)]
    pub color: String,
    #[serde(default)]
    pub page: String,
    /// Shell command run by sea-phoned when phone sends `pc_action` with `custom:<id>`.
    #[serde(default)]
    pub command: String,
}

fn default_true() -> bool {
    true
}
fn default_img_mime() -> String {
    "image/png".into()
}
fn default_max_dim() -> u32 {
    1280
}
fn default_fps() -> u32 {
    60
}
fn default_bitrate() -> u32 {
    6000
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum InputEvent {
    Tap {
        x: f32, // normalized 0.0..=1.0
        y: f32,
    },
    Swipe {
        x1: f32,
        y1: f32,
        x2: f32,
        y2: f32,
        #[serde(default = "default_swipe_ms")]
        duration_ms: u32,
    },
    Scroll {
        x: f32,
        y: f32,
        dx: f32,
        dy: f32,
    },
    Text {
        text: String,
    },
    Key {
        key: String, // "backspace" | "enter" | "escape" | "tab" | "up" | "down" | "left" | "right"
    },
    Nav {
        action: String, // "back" | "home" | "recents" | "notifications" | "lock" | "power" | "vol_up" | "vol_down" | "rotate"
    },
}

fn default_swipe_ms() -> u32 {
    180
}

/// UDP LAN discovery beacon packet (JSON).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DiscoveryBeacon {
    pub magic: String, // "sea-phone-v1"
    pub device_id: String,
    pub device_name: String,
    pub device_type: String,
    pub port: u16,
    pub fingerprint: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HubEntryWire {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub kind: String, // "photo" | "screenshot" | "file" | "text" | "url"
    #[serde(default)]
    pub mime: String,
    #[serde(default)]
    pub size: u64,
    #[serde(default)]
    pub uri: String,
    #[serde(default)]
    pub thumb_b64: Option<String>,
    #[serde(default)]
    pub text: Option<String>,
    #[serde(default)]
    pub time_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HubItemState {
    pub device_id: String,
    pub id: String,
    pub name: String,
    pub kind: String,
    pub mime: String,
    pub size: u64,
    pub uri: String,
    #[serde(default)]
    pub thumb_path: String,
    #[serde(default)]
    pub local_path: String,
    #[serde(default)]
    pub text: String,
    pub time_ms: u64,
}

/// Snapshot emitted by `sea-phoned` over UNIX socket (`status` / `watch`) for Quickshell UI.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct DaemonSnapshot {
    pub daemon: String,
    pub host_name: String,
    pub device_id: String,
    pub port: u16,
    pub fingerprint: String,
    #[serde(default)]
    pub pairing_active: bool,
    #[serde(default)]
    pub pairing_qr: Option<String>,
    #[serde(default)]
    pub pairing_code: Option<String>,
    #[serde(default)]
    pub devices: Vec<DeviceState>,
    #[serde(default)]
    pub notifications: Vec<PhoneNotif>,
    #[serde(default)]
    pub active_call: Option<ActiveCall>,
    #[serde(default)]
    pub recent_sms: Vec<SmsItem>,
    #[serde(default)]
    pub transfers: Vec<TransferProgress>,
    #[serde(default)]
    pub hub_items: Vec<HubItemState>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DeviceState {
    pub id: String,
    pub name: String,
    #[serde(rename = "type")]
    pub device_type: String,
    pub is_paired: bool,
    pub is_reachable: bool,
    pub address: String,
    pub charge: i32,
    pub is_charging: bool,
    pub signal: i32,
    pub network: String,
    pub screen_w: u32,
    pub screen_h: u32,
    pub mirroring: bool,
    pub fingerprint: String,
    pub capabilities: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PhoneNotif {
    pub device_id: String,
    pub id: String,
    pub app: String,
    pub package: String,
    pub title: String,
    pub body: String,
    pub time_ms: u64,
    pub can_reply: bool,
    #[serde(default)]
    pub icon_path: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ActiveCall {
    pub device_id: String,
    pub state: String,
    pub caller: String,
    pub number: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SmsItem {
    pub device_id: String,
    pub id: String,
    pub sender: String,
    pub address: String,
    pub body: String,
    pub time_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TransferProgress {
    pub transfer_id: String,
    pub device_id: String,
    pub name: String,
    pub direction: String, // "in" | "out"
    pub bytes: u64,
    pub total: u64,
    pub done: bool,
    #[serde(default)]
    pub path: String,
}

/// Commands accepted on the local UNIX control socket (`$XDG_RUNTIME_DIR/sea-phone.sock`), JSON-line.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "cmd", rename_all = "snake_case")]
pub enum LocalCmd {
    Status,
    Watch,
    PairQr,
    CancelPair,
    Unpair { device_id: String },
    Ring { device_id: String, #[serde(default = "default_true")] start: bool },
    Ping { device_id: String },
    Reply { device_id: String, notif_id: String, text: String },
    Dismiss { device_id: String, notif_id: String },
    SendClipboard { device_id: String, #[serde(default)] text: Option<String> },
    SendClipboardImage { device_id: String },
    SendFile { device_id: String, path: String },
    HubList { #[serde(default)] device_id: String },
    HubRefresh { device_id: String },
    PullMedia { device_id: String, uri: String, name: String },
    SendSms { device_id: String, address: String, body: String },
    CallAction { device_id: String, action: String },
    Media { device_id: String, action: String },
    OpenUrl { device_id: String, url: String },
    MirrorStart {
        device_id: String,
        #[serde(default = "default_max_dim")]
        max_dim: u32,
        #[serde(default = "default_fps")]
        fps: u32,
        #[serde(default = "default_bitrate")]
        bitrate_kbps: u32,
        #[serde(default)]
        audio: bool,
    },
    MirrorStop { device_id: String },
    Input {
        device_id: String,
        #[serde(flatten)]
        event: InputEvent,
    },
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LocalResp {
    pub ok: bool,
    #[serde(default)]
    pub error: Option<String>,
    #[serde(default)]
    pub data: Option<serde_json::Value>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn serialize_control_messages() {
        let msg = ControlMsg::NotifReply {
            id: "n-1".into(),
            text: "on my way!".into(),
        };
        let s = serde_json::to_string(&msg).unwrap();
        assert!(s.contains("\"notif_reply\""));
        let back: ControlMsg = serde_json::from_str(&s).unwrap();
        match back {
            ControlMsg::NotifReply { id, text } => {
                assert_eq!(id, "n-1");
                assert_eq!(text, "on my way!");
            }
            _ => panic!("wrong variant"),
        }
    }

    #[test]
    fn serialize_input_event() {
        let m = ControlMsg::Input {
            event: InputEvent::Tap { x: 0.5, y: 0.25 },
        };
        let s = serde_json::to_string(&m).unwrap();
        let back: ControlMsg = serde_json::from_str(&s).unwrap();
        assert!(matches!(back, ControlMsg::Input { event: InputEvent::Tap { .. } }));
    }
}
