use base64::Engine;
use base64::engine::general_purpose::STANDARD as B64;
use rand::Rng;
use ring::aead::{AES_256_GCM, Aad, LessSafeKey, Nonce, UnboundKey};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::fs;
use std::net::{IpAddr, UdpSocket};
use std::os::unix::fs::PermissionsExt;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

pub const DEFAULT_RELAY_HTTP: &str = "https://sea-relay.miyukivigil.workers.dev";
pub const DEFAULT_CAST_PORT: u16 = 17170;

pub fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

pub fn config_dir() -> PathBuf {
    let base = std::env::var("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| {
            PathBuf::from(std::env::var("HOME").unwrap_or_else(|_| "/tmp".into())).join(".config")
        });
    base.join("sea-shell").join("link")
}

pub fn config_path() -> PathBuf {
    config_dir().join("config.json")
}

pub fn socket_path() -> PathBuf {
    let rt = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(rt).join("sea-link").join("link.sock")
}

pub fn qr_png_path() -> PathBuf {
    let rt = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(rt).join("sea-link-pair.png")
}

pub fn guard_socket_path() -> PathBuf {
    if let Ok(custom) = std::env::var("SEA_GUARD_SOCKET") {
        return PathBuf::from(custom);
    }
    let sys = PathBuf::from("/run/sea-guard/guard.sock");
    if sys.exists() {
        return sys;
    }
    let rt = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(rt).join("sea-guard").join("guard.sock")
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LinkConfig {
    pub relay_url: String,
    pub room_id: String,
    pub room_token: String,
    /// 32-byte AES-256-GCM shared room key (base64), exchanged during QR/6-digit pairing.
    pub room_secret_b64: String,
    pub device_id: String,
    pub device_name: String,
    #[serde(default = "default_cast_port")]
    pub cast_port: u16,
    #[serde(default)]
    pub paired_peers: BTreeMap<String, PairedPeer>,
}

fn default_cast_port() -> u16 {
    DEFAULT_CAST_PORT
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PairedPeer {
    pub device_id: String,
    pub device_name: String,
    pub device_type: String,
    #[serde(default)]
    pub last_seen_ms: u64,
}

impl LinkConfig {
    pub fn load_or_create() -> Self {
        let path = config_path();
        if let Ok(raw) = fs::read_to_string(&path) {
            if let Ok(cfg) = serde_json::from_str::<LinkConfig>(&raw) {
                if !cfg.room_id.is_empty() && !cfg.room_secret_b64.is_empty() {
                    return cfg;
                }
            }
        }
        let mut rng = rand::thread_rng();
        let mut secret = [0u8; 32];
        rng.fill(&mut secret);
        let mut token_bytes = [0u8; 24];
        rng.fill(&mut token_bytes);

        let hostname = fs::read_to_string("/etc/hostname")
            .ok()
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| "sea-shell".to_string());

        let cfg = LinkConfig {
            relay_url: std::env::var("SEA_RELAY_URL")
                .ok()
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| DEFAULT_RELAY_HTTP.to_string()),
            room_id: uuid::Uuid::new_v4().simple().to_string(),
            room_token: B64.encode(token_bytes),
            room_secret_b64: B64.encode(secret),
            device_id: format!("desktop-{}", &uuid::Uuid::new_v4().simple().to_string()[..12]),
            device_name: hostname,
            cast_port: DEFAULT_CAST_PORT,
            paired_peers: BTreeMap::new(),
        };
        let _ = cfg.save();
        cfg
    }

    pub fn save(&self) -> std::io::Result<()> {
        let dir = config_dir();
        fs::create_dir_all(&dir)?;
        let path = config_path();
        let tmp = path.with_extension("tmp");
        let json = serde_json::to_string_pretty(self).unwrap_or_default();
        fs::write(&tmp, json)?;
        let _ = fs::set_permissions(&tmp, fs::Permissions::from_mode(0o600));
        fs::rename(&tmp, &path)?;
        Ok(())
    }

    pub fn ws_url(&self, lan_addrs: &[String]) -> String {
        let base = self.relay_url.trim_end_matches('/');
        let ws_base = if let Some(rest) = base.strip_prefix("https://") {
            format!("wss://{rest}")
        } else if let Some(rest) = base.strip_prefix("http://") {
            format!("ws://{rest}")
        } else {
            format!("wss://{base}")
        };
        let lan = url_encode(&lan_addrs.join(","));
        format!(
            "{}/v2/room/{}/ws?token={}&device_id={}&device_type=desktop&name={}&lan={}",
            ws_base,
            self.room_id,
            url_encode(&self.room_token),
            url_encode(&self.device_id),
            url_encode(&self.device_name),
            lan
        )
    }
}

pub fn url_encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char);
            }
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

pub fn generate_pair_code() -> String {
    // Unambiguous uppercase alphabet (no 0/O/1/I/L)
    const CHARS: &[u8] = b"23456789ABCDEFGHJKMNPQRSTUVWXYZ";
    let mut rng = rand::thread_rng();
    (0..6)
        .map(|_| CHARS[rng.gen_range(0..CHARS.len())] as char)
        .collect()
}

pub fn detect_lan_ips() -> Vec<String> {
    let mut out = Vec::new();
    if let Ok(sock) = UdpSocket::bind("0.0.0.0:0") {
        if sock.connect("1.1.1.1:80").is_ok() {
            if let Ok(local) = sock.local_addr() {
                if let IpAddr::V4(ip) = local.ip() {
                    if !ip.is_loopback() {
                        out.push(ip.to_string());
                    }
                }
            }
        }
    }
    out
}

// ---------------------------------------------------------------------------
// Hardware-accelerated AES-256-GCM E2EE (identical to Android Cipher AES/GCM)
// ---------------------------------------------------------------------------

pub fn encrypt_e2ee(secret_b64: &str, plaintext: &[u8]) -> Result<(String, String), String> {
    let key_bytes = B64.decode(secret_b64).map_err(|e| e.to_string())?;
    let unbound = UnboundKey::new(&AES_256_GCM, &key_bytes).map_err(|_| "bad AES-256 key")?;
    let key = LessSafeKey::new(unbound);
    let mut nonce_bytes = [0u8; 12];
    rand::thread_rng().fill(&mut nonce_bytes);
    let nonce = Nonce::assume_unique_for_key(nonce_bytes);
    let mut in_out = plaintext.to_vec();
    key.seal_in_place_append_tag(nonce, Aad::empty(), &mut in_out)
        .map_err(|_| "encrypt failed")?;
    Ok((B64.encode(nonce_bytes), B64.encode(in_out)))
}

pub fn decrypt_e2ee(
    secret_b64: &str,
    nonce_b64: &str,
    ciphertext_b64: &str,
) -> Result<Vec<u8>, String> {
    let key_bytes = B64.decode(secret_b64).map_err(|e| e.to_string())?;
    let nonce_vec = B64.decode(nonce_b64).map_err(|e| e.to_string())?;
    if nonce_vec.len() != 12 {
        return Err("invalid nonce length".into());
    }
    let mut nonce_arr = [0u8; 12];
    nonce_arr.copy_from_slice(&nonce_vec);
    let unbound = UnboundKey::new(&AES_256_GCM, &key_bytes).map_err(|_| "bad AES-256 key")?;
    let key = LessSafeKey::new(unbound);
    let mut buf = B64.decode(ciphertext_b64).map_err(|e| e.to_string())?;
    let plain = key
        .open_in_place(Nonce::assume_unique_for_key(nonce_arr), Aad::empty(), &mut buf)
        .map_err(|_| "decrypt/auth failed")?;
    Ok(plain.to_vec())
}

// ---------------------------------------------------------------------------
// Session Environment Discovery (guarantees PC controls work reliably)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Default)]
pub struct SessionEnv {
    pub xdg_runtime_dir: String,
    pub hyprland_sig: String,
    pub wayland_display: String,
    pub dbus_addr: String,
}

pub fn discover_session_env() -> SessionEnv {
    let mut env = SessionEnv {
        xdg_runtime_dir: std::env::var("XDG_RUNTIME_DIR").unwrap_or_default(),
        hyprland_sig: std::env::var("HYPRLAND_INSTANCE_SIGNATURE").unwrap_or_default(),
        wayland_display: std::env::var("WAYLAND_DISPLAY").unwrap_or_default(),
        dbus_addr: std::env::var("DBUS_SESSION_BUS_ADDRESS").unwrap_or_default(),
    };
    if env.xdg_runtime_dir.is_empty() {
        if let Ok(entries) = fs::read_dir("/run/user") {
            for e in entries.flatten() {
                let p = e.path();
                if p.join("hypr").exists() {
                    env.xdg_runtime_dir = p.to_string_lossy().to_string();
                    break;
                }
            }
        }
    }
    if env.hyprland_sig.is_empty() && !env.xdg_runtime_dir.is_empty() {
        let hypr_dir = PathBuf::from(&env.xdg_runtime_dir).join("hypr");
        if let Ok(entries) = fs::read_dir(hypr_dir) {
            for e in entries.flatten() {
                if e.path().join(".socket.sock").exists() {
                    env.hyprland_sig = e.file_name().to_string_lossy().to_string();
                    break;
                }
            }
        }
    }
    if env.wayland_display.is_empty() && !env.xdg_runtime_dir.is_empty() {
        for cand in ["wayland-1", "wayland-0"] {
            if PathBuf::from(&env.xdg_runtime_dir).join(cand).exists() {
                env.wayland_display = cand.to_string();
                break;
            }
        }
    }
    if env.dbus_addr.is_empty() && !env.xdg_runtime_dir.is_empty() {
        let bus = PathBuf::from(&env.xdg_runtime_dir).join("bus");
        if bus.exists() {
            env.dbus_addr = format!("unix:path={}", bus.display());
        }
    }
    env
}

// ---------------------------------------------------------------------------
// Local IPC Snapshot & Commands (lock-free watch stream for Quickshell UI)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct PeerStatus {
    pub device_id: String,
    pub device_name: String,
    pub device_type: String,
    pub online: bool,
    pub battery: i32,
    pub charging: bool,
    pub network: String,
    pub transport: String, // "Cloudflare Relay" | "LAN Direct" | "USB"
    pub lan_addrs: Vec<String>,
    pub casting: bool,
    pub last_seen_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct PairingInfo {
    pub active: bool,
    pub code: String,
    pub qr_uri: String,
    pub qr_png: String,
    pub expires_at_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct LinkSnapshot {
    pub daemon: String,
    pub relay_url: String,
    pub relay_connected: bool,
    pub relay_rtt_ms: u64,
    pub room_id: String,
    pub device_id: String,
    pub device_name: String,
    pub cast_port: u16,
    pub lan_addrs: Vec<String>,
    pub pairing: PairingInfo,
    pub devices: Vec<PeerStatus>,
    pub last_error: String,
    pub updated_at_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "cmd", rename_all = "snake_case")]
pub enum LocalRequest {
    Status,
    Watch,
    PairStart,
    PairCancel,
    Ring { device_id: String, start: bool },
    SendClipboard { device_id: String, text: String },
    OpenUrl { device_id: String, url: String },
    StartCast {
        device_id: String,
        #[serde(default = "def_max_dim")]
        max_dim: u32,
        #[serde(default = "def_fps")]
        fps: u32,
        #[serde(default = "def_bitrate")]
        bitrate_kbps: u32,
        #[serde(default)]
        hevc: bool,
        #[serde(default)]
        audio: bool,
    },
    StopCast { device_id: String },
    PcAction { action: String },
    Unpair { device_id: String },
    PushApkUsb,
    ServeApkOta {
        #[serde(default)]
        push_to_phones: bool,
    },
}

fn def_max_dim() -> u32 {
    1280
}
fn def_fps() -> u32 {
    60
}
fn def_bitrate() -> u32 {
    8000
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LocalResponse {
    pub ok: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub message: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub snapshot: Option<LinkSnapshot>,
}

impl LocalResponse {
    pub fn err(msg: impl Into<String>) -> Self {
        Self {
            ok: false,
            error: Some(msg.into()),
            message: None,
            snapshot: None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn aes_256_gcm_roundtrip_and_tamper_detection() {
        let mut key = [0u8; 32];
        rand::thread_rng().fill(&mut key);
        let key_b64 = B64.encode(key);
        let msg = br#"{"type":"pc_action","action":"vol_up"}"#;
        let (nonce, ct) = encrypt_e2ee(&key_b64, msg).unwrap();
        let dec = decrypt_e2ee(&key_b64, &nonce, &ct).unwrap();
        assert_eq!(dec, msg);

        // Tampered ciphertext must fail authentication
        let mut bad = B64.decode(&ct).unwrap();
        bad[0] ^= 0xFF;
        assert!(decrypt_e2ee(&key_b64, &nonce, &B64.encode(bad)).is_err());
    }

    #[test]
    fn pair_code_is_6_unambiguous_chars() {
        let c = generate_pair_code();
        assert_eq!(c.len(), 6);
        assert!(c.chars().all(|ch| ch.is_ascii_alphanumeric() && ch != '0' && ch != 'O' && ch != '1' && ch != 'I'));
    }

    #[test]
    fn aes_256_gcm_rejects_wrong_key_and_bad_nonce() {
        let mut k1 = [0u8; 32];
        let mut k2 = [0u8; 32];
        rand::thread_rng().fill(&mut k1);
        rand::thread_rng().fill(&mut k2);
        k2[0] ^= 0x01;
        let k1_b64 = B64.encode(k1);
        let k2_b64 = B64.encode(k2);
        let (nonce, ct) = encrypt_e2ee(&k1_b64, b"sea-shell-e2ee").unwrap();
        assert!(decrypt_e2ee(&k2_b64, &nonce, &ct).is_err());
        assert!(decrypt_e2ee(&k1_b64, &B64.encode([0u8; 8]), &ct).is_err());
    }

    #[test]
    fn aes_256_gcm_uses_unique_nonces() {
        let key_b64 = B64.encode([7u8; 32]);
        let (n1, c1) = encrypt_e2ee(&key_b64, b"same-payload").unwrap();
        let (n2, c2) = encrypt_e2ee(&key_b64, b"same-payload").unwrap();
        assert_ne!(n1, n2);
        assert_ne!(c1, c2);
    }

    #[test]
    fn ws_url_converts_scheme_and_encodes_params() {
        let cfg = LinkConfig {
            relay_url: "https://relay.example.com/".into(),
            room_id: "room12345678".into(),
            room_token: "tok+en/==".into(),
            room_secret_b64: B64.encode([1u8; 32]),
            device_id: "desktop-abc".into(),
            device_name: "my pc".into(),
            cast_port: DEFAULT_CAST_PORT,
            paired_peers: BTreeMap::new(),
        };
        let url = cfg.ws_url(&["192.168.1.5".into(), "10.0.0.2".into()]);
        assert!(url.starts_with("wss://relay.example.com/v2/room/room12345678/ws?"));
        assert!(url.contains("name=my%20pc"));
        assert!(url.contains("token=tok%2Ben%2F%3D%3D"));
        assert!(url.contains("lan=192.168.1.5%2C10.0.0.2"));
    }

    #[test]
    fn local_request_start_cast_defaults() {
        let req: LocalRequest = serde_json::from_str(r#"{"cmd":"start_cast","device_id":"phone-1"}"#).unwrap();
        match req {
            LocalRequest::StartCast { device_id, max_dim, fps, bitrate_kbps, hevc, audio } => {
                assert_eq!(device_id, "phone-1");
                assert_eq!(max_dim, 1280);
                assert_eq!(fps, 60);
                assert_eq!(bitrate_kbps, 8000);
                assert!(!hevc);
                assert!(!audio);
            }
            _ => panic!("unexpected variant"),
        }
    }
}
