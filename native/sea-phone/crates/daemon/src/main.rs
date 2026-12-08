use base64::Engine;
use rand::Rng;
use sea_phone_proto::frame::{
    Channel, Frame, VIDEO_FLAG_CONFIG, decode_file_chunk, decode_video_payload, encode_file_chunk,
    read_frame, write_frame,
};
use sea_phone_proto::msg::{
    ActiveCall, ControlMsg, DaemonSnapshot, DeckTile, DeviceState, DiscoveryBeacon, HubEntryWire,
    HubItemState, LocalCmd, LocalResp, PhoneNotif, SmsItem, TransferProgress,
};
use sea_phone_proto::tls::{
    IdentityMeta, TrustStore, TrustedPeer, build_server_config, cert_fingerprint,
    load_or_create_identity, short_code,
};
use sea_phone_proto::{
    DEFAULT_PORT, PROTOCOL_VERSION, config_dir, control_socket_path, downloads_dir,
    icons_cache_dir, media_socket_path,
};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::fs;
use std::net::{IpAddr, Ipv4Addr, SocketAddr, UdpSocket as StdUdpSocket};
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::Arc;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tokio::io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader};
use tokio::net::{TcpListener, UdpSocket, UnixListener, UnixStream};
use tokio::process::Command;
use tokio::sync::{Mutex, RwLock, broadcast, mpsc, oneshot};
use tokio_rustls::TlsAcceptor;

struct PairingWindow {
    token: String,
    code: String,
    qr_uri: String,
    expires_at: Instant,
}

struct ConnectedPeer {
    tx: mpsc::Sender<Frame>,
    state: DeviceState,
}

struct IncomingFile {
    transfer_id: String,
    name: String,
    bytes: u64,
    tmp_path: PathBuf,
    final_path: PathBuf,
    file: fs::File,
    hasher: Sha256,
}

struct MediaPacket {
    device_id: String,
    frame: Frame,
}

struct AppState {
    cfg_dir: PathBuf,
    port: u16,
    meta: IdentityMeta,
    trust: RwLock<TrustStore>,
    pairing: RwLock<Option<PairingWindow>>,
    peers: RwLock<HashMap<String, ConnectedPeer>>,
    notifications: RwLock<Vec<PhoneNotif>>,
    active_call: RwLock<Option<ActiveCall>>,
    recent_sms: RwLock<Vec<SmsItem>>,
    transfers: RwLock<Vec<TransferProgress>>,
    hub_items: RwLock<Vec<HubItemState>>,
    /// Pending on-demand PullMedia transfers waiting for FileDone.
    pending_pulls: Mutex<HashMap<String, oneshot::Sender<PathBuf>>>,
    /// Track SHA-256 of last clipboard pushed from phone so wl-paste doesn't echo it back.
    last_remote_clip_hash: Mutex<String>,
    last_remote_img_hash: Mutex<String>,
    /// Active viewer count per device_id.
    viewer_counts: Mutex<HashMap<String, usize>>,
    /// Notify `--watch` subscribers whenever state changes.
    snap_tx: broadcast::Sender<String>,
    /// Broadcast media frames (Video / Audio / MirrorStatus) to `sea-phone-view` clients.
    media_tx: broadcast::Sender<Arc<MediaPacket>>,
    /// Latest H.264 SPS/PPS (VIDEO_FLAG_CONFIG) per device for viewer reconnects.
    last_video_config: Mutex<HashMap<String, Frame>>,
}

impl AppState {
    async fn snapshot(&self) -> DaemonSnapshot {
        let trust = self.trust.read().await.clone();
        let peers = self.peers.read().await;

        let mut devices: Vec<DeviceState> = Vec::new();
        for (id, peer) in peers.iter() {
            let mut s = peer.state.clone();
            s.is_paired = trust.peers.contains_key(id);
            s.is_reachable = true;
            devices.push(s);
        }
        for (id, tp) in trust.peers.iter() {
            if !peers.contains_key(id) {
                devices.push(DeviceState {
                    id: tp.device_id.clone(),
                    name: tp.device_name.clone(),
                    device_type: tp.device_type.clone(),
                    is_paired: true,
                    is_reachable: false,
                    address: tp.last_address.clone(),
                    charge: -1,
                    is_charging: false,
                    signal: -1,
                    network: String::new(),
                    screen_w: 0,
                    screen_h: 0,
                    mirroring: false,
                    fingerprint: tp.fingerprint.clone(),
                    capabilities: Vec::new(),
                });
            }
        }
        devices.sort_by(|a, b| {
            b.is_reachable
                .cmp(&a.is_reachable)
                .then_with(|| a.name.cmp(&b.name))
        });

        let (pairing_active, pairing_qr, pairing_code) = {
            let p = self.pairing.read().await;
            match p.as_ref() {
                Some(pw) if pw.expires_at > Instant::now() => {
                    (true, Some(pw.qr_uri.clone()), Some(pw.code.clone()))
                }
                _ => (false, None, None),
            }
        };

        DaemonSnapshot {
            daemon: "sea-phoned".to_string(),
            host_name: self.meta.device_name.clone(),
            device_id: self.meta.device_id.clone(),
            port: self.port,
            fingerprint: self.meta.fingerprint.clone(),
            pairing_active,
            pairing_qr,
            pairing_code,
            devices,
            notifications: self.notifications.read().await.clone(),
            active_call: self.active_call.read().await.clone(),
            recent_sms: self.recent_sms.read().await.clone(),
            transfers: self.transfers.read().await.clone(),
            hub_items: self.hub_items.read().await.clone(),
        }
    }

    async fn broadcast_snapshot(&self) {
        let snap = self.snapshot().await;
        if let Ok(line) = serde_json::to_string(&snap) {
            let _ = self.snap_tx.send(line);
        }
    }

    async fn send_control(&self, device_id: &str, msg: &ControlMsg) -> Result<(), String> {
        let payload = serde_json::to_vec(msg).map_err(|e| e.to_string())?;
        let tx = {
            let peers = self.peers.read().await;
            if device_id.is_empty() {
                peers.values().next().map(|p| p.tx.clone())
            } else {
                peers.get(device_id).map(|p| p.tx.clone())
            }
        }
        .ok_or_else(|| "device not connected".to_string())?;
        tx.send(Frame {
            channel: Channel::Control,
            payload,
        })
        .await
        .map_err(|_| "failed to queue message to device".to_string())
    }

    async fn send_frame(&self, device_id: &str, frame: Frame) -> Result<(), String> {
        let tx = {
            let peers = self.peers.read().await;
            if device_id.is_empty() {
                peers.values().next().map(|p| p.tx.clone())
            } else {
                peers.get(device_id).map(|p| p.tx.clone())
            }
        }
        .ok_or_else(|| "device not connected".to_string())?;
        tx.send(frame)
            .await
            .map_err(|_| "failed to queue frame to device".to_string())
    }

    async fn resolve_device_id(&self, requested: &str) -> Option<String> {
        let peers = self.peers.read().await;
        if requested.is_empty() {
            peers.keys().next().cloned()
        } else if peers.contains_key(requested) {
            Some(requested.to_string())
        } else {
            None
        }
    }
}

fn hostname() -> String {
    fs::read_to_string("/etc/hostname")
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "sea-shell".to_string())
}

fn primary_lan_ip() -> String {
    if let Ok(sock) = StdUdpSocket::bind("0.0.0.0:0") {
        if sock.connect("1.1.1.1:80").is_ok() {
            if let Ok(addr) = sock.local_addr() {
                if let IpAddr::V4(ip) = addr.ip() {
                    if !ip.is_loopback() {
                        return ip.to_string();
                    }
                }
            }
        }
    }
    "127.0.0.1".to_string()
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

fn sha256_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    hex::encode(h.finalize())
}

fn mime_from_path(path: &Path) -> String {
    match path
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .to_ascii_lowercase()
        .as_str()
    {
        "png" => "image/png",
        "jpg" | "jpeg" | "jpe" => "image/jpeg",
        "gif" => "image/gif",
        "webp" => "image/webp",
        "bmp" => "image/bmp",
        "heic" | "heif" => "image/heif",
        "mp4" | "m4v" => "video/mp4",
        "webm" => "video/webm",
        "mkv" => "video/x-matroska",
        "mov" => "video/quicktime",
        "mp3" => "audio/mpeg",
        "wav" => "audio/wav",
        "ogg" | "oga" => "audio/ogg",
        "pdf" => "application/pdf",
        "txt" | "md" | "log" => "text/plain",
        "json" => "application/json",
        "zip" => "application/zip",
        "apk" => "application/vnd.android.package-archive",
        _ => "application/octet-stream",
    }
    .into()
}

fn sanitize_filename(name: &str) -> String {
    let base = Path::new(name)
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("file.bin");
    let clean: String = base
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_' | ' ') {
                c
            } else {
                '_'
            }
        })
        .collect();
    let trimmed = clean.trim().trim_start_matches('.');
    if trimmed.is_empty() {
        "received-file".to_string()
    } else {
        trimmed.to_string()
    }
}

fn notify_desktop(summary: &str, body: &str, icon: &str, urgency: &str) {
    notify_desktop_as("sea-phone", summary, body, icon, urgency);
}

fn notify_desktop_as(app: &str, summary: &str, body: &str, icon: &str, urgency: &str) {
    let mut cmd = std::process::Command::new("notify-send");
    cmd.args(["-a", app, "-u", urgency]);
    if !icon.is_empty() {
        cmd.args(["-i", icon]);
    }
    cmd.arg(summary).arg(body);
    let _ = cmd
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

fn phone_deck_path() -> PathBuf {
    let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(home).join(".config/sea-shell/phone-deck.json")
}

fn appearance_path() -> PathBuf {
    let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(home).join(".config/sea-shell/appearance.json")
}

fn ensure_phone_deck_template() {
    let path = phone_deck_path();
    if path.exists() {
        return;
    }
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let starter = r#"{
  "tiles": [
    {
      "id": "mute_mic",
      "label": "Mute Mic",
      "icon": "mic_off",
      "command": "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"
    },
    {
      "id": "color_pick",
      "label": "Color Pick",
      "icon": "palette",
      "command": "sh ~/.config/quickshell/sea-shell/sea-colorpick.sh"
    }
  ]
}
"#;
    let _ = fs::write(&path, starter);
}

fn load_deck_tiles() -> Vec<DeckTile> {
    ensure_phone_deck_template();
    let Ok(raw) = fs::read_to_string(phone_deck_path()) else {
        return Vec::new();
    };
    let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) else {
        return Vec::new();
    };
    v.get("tiles")
        .cloned()
        .and_then(|t| serde_json::from_value::<Vec<DeckTile>>(t).ok())
        .unwrap_or_default()
}

fn load_theme_sync_msg() -> Option<ControlMsg> {
    let raw = fs::read_to_string(appearance_path()).ok()?;
    let j: serde_json::Value = serde_json::from_str(&raw).ok()?;
    let accent = j
        .get("accent")
        .and_then(|v| v.as_str())
        .unwrap_or("#535a92")
        .to_string();
    let mode = j
        .get("mode")
        .and_then(|v| v.as_str())
        .unwrap_or("dark")
        .to_string();
    let radius = j.get("radius").and_then(|v| v.as_u64()).unwrap_or(16) as u32;
    let font = j
        .get("font")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    Some(ControlMsg::ThemeSync {
        accent,
        mode,
        radius,
        font,
    })
}

async fn set_wayland_clipboard(text: &str) {
    if let Ok(mut child) = Command::new("wl-copy")
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
    {
        if let Some(mut stdin) = child.stdin.take() {
            let _ = stdin.write_all(text.as_bytes()).await;
            let _ = stdin.shutdown().await;
        }
        let _ = child.wait().await;
    }
}

async fn get_wayland_clipboard() -> Option<String> {
    let out = Command::new("wl-paste")
        .args(["--no-newline", "--type", "text/plain"])
        .output()
        .await
        .ok()?;
    if out.status.success() {
        Some(String::from_utf8_lossy(&out.stdout).to_string())
    } else {
        None
    }
}

fn cache_icon(package: &str, icon_b64: &Option<String>) -> String {
    let Some(b64) = icon_b64 else {
        return String::new();
    };
    if b64.is_empty() || b64.len() > 200_000 {
        return String::new();
    }
    let dir = icons_cache_dir();
    if fs::create_dir_all(&dir).is_err() {
        return String::new();
    }
    let safe_pkg = sanitize_filename(package);
    let path = dir.join(format!("{safe_pkg}.png"));
    if let Ok(bytes) = base64::engine::general_purpose::STANDARD.decode(b64) {
        if fs::write(&path, bytes).is_ok() {
            return path.to_string_lossy().to_string();
        }
    }
    String::new()
}

async fn run_pc_action(state: Arc<AppState>, device_id: String, action: &str) {
    let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
    let scripts = format!("{home}/.config/quickshell/sea-shell");
    if let Some(id) = action.strip_prefix("custom:") {
        let tiles = load_deck_tiles();
        if let Some(tile) = tiles.into_iter().find(|t| t.id == id) {
            if !tile.command.trim().is_empty() {
                let _ = Command::new("sh")
                    .args(["-c", &tile.command])
                    .spawn();
            }
        }
        return;
    }
    match action {
        "lock" => {
            let _ = Command::new("sh")
                .arg(format!("{scripts}/sea-lock.sh"))
                .spawn();
        }
        "sleep" => {
            let _ = Command::new("systemctl").arg("suspend").spawn();
        }
        "gamemode" => {
            let _ = Command::new("sh")
                .args([&format!("{scripts}/sea-gamemode.sh"), "toggle"])
                .spawn();
        }
        "darkmode" => {
            let _ = Command::new("sh")
                .args([&format!("{scripts}/sea-apply-mode.sh"), "toggle"])
                .spawn();
        }
        "next_wallpaper" => {
            let _ = Command::new("sh")
                .args([&format!("{scripts}/sea-wallpaper-rotate.sh"), "next"])
                .spawn();
        }
        "find_pc" => {
            notify_desktop(
                "Find My PC",
                "Your phone is ringing this computer!",
                "computer",
                "critical",
            );
            let _ = Command::new("sh")
                .args(["-c", "paplay /usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga 2>/dev/null || canberra-gtk-play -i bell 2>/dev/null || true"])
                .spawn();
        }
        "screenshot_to_phone" => {
            let tmp = PathBuf::from(format!("/tmp/sea-pc-shot-{}.png", now_ms()));
            if let Ok(st) = Command::new("grim").arg(&tmp).status().await {
                if st.success() {
                    let _ = send_file_to_peer(state, device_id, tmp.clone()).await;
                    let _ = fs::remove_file(&tmp);
                }
            }
        }
        "slide_prev" => {
            let _ = Command::new("wtype").args(["-k", "Left"]).spawn();
        }
        "slide_next" => {
            let _ = Command::new("wtype").args(["-k", "Right"]).spawn();
        }
        "dashboard" => {
            let _ = Command::new("sh")
                .args(["-c", &format!("{scripts}/sea-panel.sh dashboard 2>/dev/null || qs -c sea-shell ipc call dashboard toggle 2>/dev/null || true")])
                .spawn();
        }
        "bar_toggle" => {
            let _ = Command::new("sh")
                .args(["-c", &format!("{scripts}/sea-toggle.sh bar 2>/dev/null || true")])
                .spawn();
        }
        "window_next" => {
            let _ = Command::new("hyprctl")
                .args(["dispatch", "cyclenext"])
                .spawn();
        }
        "window_close" => {
            let _ = Command::new("hyprctl")
                .args(["dispatch", "killactive"])
                .spawn();
        }
        "window_fullscreen" => {
            let _ = Command::new("hyprctl")
                .args(["dispatch", "fullscreen", "1"])
                .spawn();
        }
        "window_move_left" => {
            let _ = Command::new("hyprctl")
                .args(["dispatch", "movewindow", "mon:-1"])
                .spawn();
        }
        "window_move_right" => {
            let _ = Command::new("hyprctl")
                .args(["dispatch", "movewindow", "mon:+1"])
                .spawn();
        }
        "ocr" => {
            let _ = Command::new("sh")
                .arg(format!("{scripts}/sea-ocr.sh"))
                .spawn();
        }
        "record_toggle" => {
            let _ = Command::new("sh")
                .args([&format!("{scripts}/sea-record.sh"), "toggle"])
                .spawn();
        }
        "color_pick" => {
            let _ = Command::new("sh")
                .arg(format!("{scripts}/sea-colorpick.sh"))
                .spawn();
        }
        "mute" => {
            let _ = Command::new("wpctl")
                .args(["set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
                .spawn();
        }
        _ => {}
    }
}

async fn run_media_action(action: &str) {
    let arg = match action {
        "play_pause" => "play-pause",
        "next" => "next",
        "prev" => "previous",
        "vol_up" => {
            let _ = Command::new("wpctl")
                .args(["set-volume", "@DEFAULT_AUDIO_SINK@", "5%+"])
                .status()
                .await;
            return;
        }
        "vol_down" => {
            let _ = Command::new("wpctl")
                .args(["set-volume", "@DEFAULT_AUDIO_SINK@", "5%-"])
                .status()
                .await;
            return;
        }
        _ => return,
    };
    let _ = Command::new("playerctl").arg(arg).status().await;
}

async fn handle_peer_connection(
    state: Arc<AppState>,
    acceptor: TlsAcceptor,
    stream: tokio::net::TcpStream,
    peer_addr: SocketAddr,
) {
    let _ = stream.set_nodelay(true);
    let tls_stream = match acceptor.accept(stream).await {
        Ok(s) => s,
        Err(e) => {
            eprintln!("sea-phoned: TLS handshake failed from {peer_addr}: {e}");
            return;
        }
    };

    let client_fp = {
        let (_, conn) = tls_stream.get_ref();
        match conn.peer_certificates().and_then(|c| c.first()) {
            Some(cert) => cert_fingerprint(cert),
            None => {
                eprintln!("sea-phoned: peer {peer_addr} provided no client cert");
                return;
            }
        }
    };

    let (mut reader, mut writer) = tokio::io::split(tls_stream);

    // Wait for Hello within 10s.
    let hello_frame = match tokio::time::timeout(Duration::from_secs(10), read_frame(&mut reader)).await {
        Ok(Ok(f)) if f.channel == Channel::Control => f,
        _ => return,
    };
    let hello: ControlMsg = match serde_json::from_slice(&hello_frame.payload) {
        Ok(m) => m,
        Err(_) => return,
    };

    let (device_id, device_name, device_type, pair_token, capabilities) = match hello {
        ControlMsg::Hello {
            device_id,
            device_name,
            device_type,
            pair_token,
            capabilities,
            ..
        } => (device_id, device_name, device_type, pair_token, capabilities),
        _ => return,
    };

    // Verify either already trusted cert OR matching active pairing token.
    let already_trusted = state.trust.read().await.is_trusted_fp(&client_fp);
    let mut paired_now = false;
    if !already_trusted {
        let token_ok = {
            let p = state.pairing.read().await;
            match (p.as_ref(), pair_token.as_deref()) {
                (Some(pw), Some(tok)) if pw.expires_at > Instant::now() && pw.token == tok => true,
                _ => false,
            }
        };
        if !token_ok {
            let ack = ControlMsg::PairAck {
                accepted: false,
                reason: Some("untrusted device — scan QR code in sea-shell Settings → Phone Link".into()),
                device_id: state.meta.device_id.clone(),
                device_name: state.meta.device_name.clone(),
            };
            if let Ok(buf) = serde_json::to_vec(&ack) {
                let _ = write_frame(&mut writer, Channel::Control, &buf).await;
            }
            return;
        }
        // Pin new trusted peer
        {
            let mut trust = state.trust.write().await;
            trust.peers.insert(
                device_id.clone(),
                TrustedPeer {
                    device_id: device_id.clone(),
                    device_name: device_name.clone(),
                    device_type: device_type.clone(),
                    fingerprint: client_fp.clone(),
                    last_address: peer_addr.ip().to_string(),
                },
            );
            let _ = trust.save(&state.cfg_dir);
        }
        *state.pairing.write().await = None;
        paired_now = true;
    } else {
        // Refresh last known name & IP
        let mut trust = state.trust.write().await;
        if let Some(tp) = trust.peers.get_mut(&device_id) {
            tp.device_name = device_name.clone();
            tp.last_address = peer_addr.ip().to_string();
            let _ = trust.save(&state.cfg_dir);
        }
    }

    // Send Hello + PairAck back to phone.
    let srv_hello = ControlMsg::Hello {
        device_id: state.meta.device_id.clone(),
        device_name: state.meta.device_name.clone(),
        device_type: "desktop".into(),
        protocol: PROTOCOL_VERSION,
        pair_token: None,
        capabilities: vec![
            "notifications".into(),
            "reply".into(),
            "clipboard".into(),
            "files".into(),
            "mirror".into(),
            "input".into(),
            "sms".into(),
            "calls".into(),
            "media".into(),
            "ring".into(),
        ],
    };
    let ack = ControlMsg::PairAck {
        accepted: true,
        reason: None,
        device_id: state.meta.device_id.clone(),
        device_name: state.meta.device_name.clone(),
    };
    if let Ok(buf) = serde_json::to_vec(&srv_hello) {
        if write_frame(&mut writer, Channel::Control, &buf).await.is_err() {
            return;
        }
    }
    if let Ok(buf) = serde_json::to_vec(&ack) {
        if write_frame(&mut writer, Channel::Control, &buf).await.is_err() {
            return;
        }
    }
    // Push live Tok theme + custom Sea Deck tiles immediately on connect.
    if let Some(theme) = load_theme_sync_msg() {
        if let Ok(buf) = serde_json::to_vec(&theme) {
            let _ = write_frame(&mut writer, Channel::Control, &buf).await;
        }
    }
    {
        let deck = ControlMsg::DeckSync {
            tiles: load_deck_tiles(),
        };
        if let Ok(buf) = serde_json::to_vec(&deck) {
            let _ = write_frame(&mut writer, Channel::Control, &buf).await;
        }
    }
    // Push Sea Guard policy + shared-pool usage immediately on connect.
    if let Some((policy_msg, usage_msg)) = fetch_guard_sync_msgs().await {
        if let Some(pm) = policy_msg {
            if let Ok(buf) = serde_json::to_vec(&pm) {
                let _ = write_frame(&mut writer, Channel::Control, &buf).await;
            }
        }
        if let Some(um) = usage_msg {
            if let Ok(buf) = serde_json::to_vec(&um) {
                let _ = write_frame(&mut writer, Channel::Control, &buf).await;
            }
        }
    }

    if paired_now {
        notify_desktop(
            "Phone paired",
            &format!("{device_name} is now connected to sea-shell."),
            "smartphone",
            "normal",
        );
    }

    let (tx, mut rx) = mpsc::channel::<Frame>(256);
    {
        let mut peers = state.peers.write().await;
        peers.insert(
            device_id.clone(),
            ConnectedPeer {
                tx: tx.clone(),
                state: DeviceState {
                    id: device_id.clone(),
                    name: device_name.clone(),
                    device_type: device_type.clone(),
                    is_paired: true,
                    is_reachable: true,
                    address: peer_addr.ip().to_string(),
                    charge: -1,
                    is_charging: false,
                    signal: -1,
                    network: String::new(),
                    screen_w: 0,
                    screen_h: 0,
                    mirroring: false,
                    fingerprint: client_fp.clone(),
                    capabilities,
                },
            },
        );
    }
    state.broadcast_snapshot().await;

    // Writer task
    let writer_handle = tokio::spawn(async move {
        while let Some(frame) = rx.recv().await {
            if write_frame(&mut writer, frame.channel, &frame.payload).await.is_err() {
                break;
            }
        }
    });

    let mut incoming_files: HashMap<[u8; 16], IncomingFile> = HashMap::new();

    // Reader loop
    loop {
        let frame = match read_frame(&mut reader).await {
            Ok(f) => f,
            Err(_) => break,
        };

        match frame.channel {
            Channel::Video | Channel::Audio => {
                if frame.channel == Channel::Video {
                    if let Some((_pts, flags, _)) = decode_video_payload(&frame.payload) {
                        if (flags & VIDEO_FLAG_CONFIG) != 0 {
                            state
                                .last_video_config
                                .lock()
                                .await
                                .insert(device_id.clone(), frame.clone());
                        }
                    }
                }
                let _ = state.media_tx.send(Arc::new(MediaPacket {
                    device_id: device_id.clone(),
                    frame,
                }));
            }
            Channel::File => {
                if let Some((tid, chunk)) = decode_file_chunk(&frame.payload) {
                    if let Some(inc) = incoming_files.get_mut(&tid) {
                        use std::io::Write;
                        if inc.file.write_all(chunk).is_ok() {
                            inc.hasher.update(chunk);
                            inc.bytes += chunk.len() as u64;
                            let mut tr = state.transfers.write().await;
                            if let Some(t) = tr.iter_mut().find(|x| x.transfer_id == inc.transfer_id) {
                                t.bytes = inc.bytes;
                            }
                        }
                    }
                }
            }
            Channel::Control => {
                let msg: ControlMsg = match serde_json::from_slice(&frame.payload) {
                    Ok(m) => m,
                    Err(_) => continue,
                };
                match msg {
                    ControlMsg::Ping { ts } => {
                        if let Ok(p) = serde_json::to_vec(&ControlMsg::Pong { ts }) {
                            let _ = tx.try_send(Frame {
                                channel: Channel::Control,
                                payload: p,
                            });
                        }
                    }
                    ControlMsg::Pong { .. } => {}
                    ControlMsg::Telemetry {
                        battery,
                        charging,
                        signal,
                        network,
                        screen_w,
                        screen_h,
                        mirroring,
                        ..
                    } => {
                        if let Some(p) = state.peers.write().await.get_mut(&device_id) {
                            p.state.charge = battery;
                            p.state.is_charging = charging;
                            p.state.signal = signal;
                            p.state.network = network;
                            if screen_w > 0 && screen_h > 0 {
                                p.state.screen_w = screen_w;
                                p.state.screen_h = screen_h;
                            }
                            p.state.mirroring = mirroring;
                        }
                        state.broadcast_snapshot().await;
                    }
                    ControlMsg::NotifPost {
                        id,
                        app,
                        package,
                        title,
                        body,
                        time_ms,
                        can_reply,
                        silent,
                        icon_b64,
                    } => {
                        let icon_path = cache_icon(&package, &icon_b64);
                        let item = PhoneNotif {
                            device_id: device_id.clone(),
                            id: id.clone(),
                            app: app.clone(),
                            package,
                            title: title.clone(),
                            body: body.clone(),
                            time_ms: if time_ms > 0 { time_ms } else { now_ms() },
                            can_reply,
                            icon_path: icon_path.clone(),
                        };
                        {
                            let mut list = state.notifications.write().await;
                            list.retain(|n| !(n.device_id == device_id && n.id == id));
                            list.insert(0, item);
                            list.truncate(40);
                        }
                        if !silent {
                            let phone_name = state
                                .peers
                                .read()
                                .await
                                .get(&device_id)
                                .map(|p| p.state.name.clone())
                                .filter(|n| !n.is_empty())
                                .unwrap_or_else(|| "Phone".into());
                            let app_label = format!("{phone_name} · {app}");
                            let summary = if title.is_empty() {
                                app.clone()
                            } else {
                                title.clone()
                            };
                            notify_desktop_as(
                                &app_label,
                                &summary,
                                &body,
                                if icon_path.is_empty() {
                                    "smartphone"
                                } else {
                                    &icon_path
                                },
                                "normal",
                            );
                        }
                        state.broadcast_snapshot().await;
                    }
                    ControlMsg::NotifDismiss { id } => {
                        state
                            .notifications
                            .write()
                            .await
                            .retain(|n| !(n.device_id == device_id && n.id == id));
                        state.broadcast_snapshot().await;
                    }
                    ControlMsg::NotifReplyResult { id, ok, error } => {
                        if ok {
                            state
                                .notifications
                                .write()
                                .await
                                .retain(|n| !(n.device_id == device_id && n.id == id));
                            state.broadcast_snapshot().await;
                        } else {
                            notify_desktop(
                                "Reply failed",
                                error.as_deref().unwrap_or("Phone could not send reply"),
                                "smartphone",
                                "normal",
                            );
                        }
                    }
                    ControlMsg::Clipboard { text, .. } => {
                        if !text.is_empty() {
                            let hash = sha256_hex(text.as_bytes());
                            *state.last_remote_clip_hash.lock().await = hash;
                            set_wayland_clipboard(&text).await;
                        }
                    }
                    ControlMsg::ClipboardImage { mime, data_b64, .. } => {
                        if !data_b64.is_empty() && data_b64.len() <= 12 * 1024 * 1024 {
                            if let Ok(bytes) = base64::engine::general_purpose::STANDARD.decode(&data_b64) {
                                let hash = sha256_hex(&bytes);
                                *state.last_remote_img_hash.lock().await = hash;
                                set_wayland_clipboard_image(&mime, &bytes).await;
                                notify_desktop(
                                    "Phone image copied",
                                    "Press Ctrl+V to paste into any app",
                                    "image-x-generic",
                                    "low",
                                );
                            }
                        }
                    }
                    ControlMsg::HubSync { items } => {
                        let mut converted: Vec<HubItemState> = Vec::with_capacity(items.len());
                        for w in items {
                            converted.push(wire_to_hub_state(&device_id, w));
                        }
                        {
                            let mut list = state.hub_items.write().await;
                            list.retain(|x| x.device_id != device_id);
                            list.extend(converted);
                            list.sort_by(|a, b| b.time_ms.cmp(&a.time_ms));
                            list.truncate(40);
                        }
                        state.broadcast_snapshot().await;
                    }
                    ControlMsg::HubItem { item } => {
                        let st_item = wire_to_hub_state(&device_id, item);
                        {
                            let mut list = state.hub_items.write().await;
                            list.retain(|x| !(x.device_id == device_id && x.id == st_item.id));
                            list.insert(0, st_item);
                            list.truncate(40);
                        }
                        state.broadcast_snapshot().await;
                    }
                    ControlMsg::SmsReceived {
                        id,
                        sender,
                        address,
                        body,
                        time_ms,
                    } => {
                        let sms = SmsItem {
                            device_id: device_id.clone(),
                            id,
                            sender: sender.clone(),
                            address: address.clone(),
                            body: body.clone(),
                            time_ms: if time_ms > 0 { time_ms } else { now_ms() },
                        };
                        {
                            let mut list = state.recent_sms.write().await;
                            list.insert(0, sms);
                            list.truncate(20);
                        }
                        let who = if sender.is_empty() { address } else { sender };
                        notify_desktop(&format!("SMS from {who}"), &body, "smartphone", "normal");
                        state.broadcast_snapshot().await;
                    }
                    ControlMsg::CallState {
                        state: call_state,
                        caller,
                        number,
                    } => {
                        if call_state == "ended" || call_state == "missed" {
                            *state.active_call.write().await = None;
                            if call_state == "missed" {
                                let who = if caller.is_empty() { number } else { caller };
                                notify_desktop("Missed call", &who, "call-missed", "normal");
                            }
                        } else {
                            let who = if caller.is_empty() {
                                number.clone()
                            } else {
                                caller.clone()
                            };
                            *state.active_call.write().await = Some(ActiveCall {
                                device_id: device_id.clone(),
                                state: call_state.clone(),
                                caller,
                                number,
                            });
                            if call_state == "ringing" {
                                notify_desktop("Incoming call", &who, "call-start", "critical");
                            }
                        }
                        state.broadcast_snapshot().await;
                    }
                    ControlMsg::MediaControl { action } => {
                        run_media_action(&action).await;
                    }
                    ControlMsg::PcAction { action } => {
                        let st = state.clone();
                        let did = device_id.clone();
                        tokio::spawn(async move {
                            run_pc_action(st, did, &action).await;
                        });
                    }
                    ControlMsg::OpenUrl { url } => {
                        if url.starts_with("http://") || url.starts_with("https://") {
                            let _ = std::process::Command::new("xdg-open")
                                .arg(&url)
                                .stdin(Stdio::null())
                                .stdout(Stdio::null())
                                .stderr(Stdio::null())
                                .spawn();
                            notify_desktop("Opened link from phone", &url, "web-browser", "low");
                        }
                    }
                    ControlMsg::FileOffer {
                        transfer_id,
                        name,
                        size,
                        ..
                    } => {
                        if let Ok(raw_id) = hex::decode(&transfer_id) {
                            if raw_id.len() == 16 {
                                let tid: [u8; 16] = raw_id.try_into().unwrap();
                                let is_pull = state.pending_pulls.lock().await.contains_key(&transfer_id);
                                let dir = if is_pull {
                                    hub_cache_dir().join("files")
                                } else {
                                    downloads_dir()
                                };
                                let _ = fs::create_dir_all(&dir);
                                let safe = sanitize_filename(&name);
                                let mut final_path = dir.join(&safe);
                                if !is_pull && final_path.exists() {
                                    let stem = final_path
                                        .file_stem()
                                        .and_then(|s| s.to_str())
                                        .unwrap_or("file");
                                    let ext = final_path
                                        .extension()
                                        .and_then(|s| s.to_str())
                                        .map(|e| format!(".{e}"))
                                        .unwrap_or_default();
                                    final_path = dir.join(format!("{stem}-{}{ext}", now_ms() % 100000));
                                }
                                let tmp_path = final_path.with_extension("part");
                                if let Ok(file) = fs::File::create(&tmp_path) {
                                    incoming_files.insert(
                                        tid,
                                        IncomingFile {
                                            transfer_id: transfer_id.clone(),
                                            name: safe.clone(),
                                            bytes: 0,
                                            tmp_path,
                                            final_path: final_path.clone(),
                                            file,
                                            hasher: Sha256::new(),
                                        },
                                    );
                                    let mut tr = state.transfers.write().await;
                                    tr.insert(
                                        0,
                                        TransferProgress {
                                            transfer_id,
                                            device_id: device_id.clone(),
                                            name: safe,
                                            direction: "in".into(),
                                            bytes: 0,
                                            total: size,
                                            done: false,
                                            path: final_path.to_string_lossy().to_string(),
                                        },
                                    );
                                    tr.truncate(12);
                                    state.broadcast_snapshot().await;
                                }
                            }
                        }
                    }
                    ControlMsg::FileDone { transfer_id, sha256 } => {
                        if let Ok(raw_id) = hex::decode(&transfer_id) {
                            if raw_id.len() == 16 {
                                let tid: [u8; 16] = raw_id.try_into().unwrap();
                                if let Some(inc) = incoming_files.remove(&tid) {
                                    drop(inc.file);
                                    let actual = hex::encode(inc.hasher.finalize());
                                    let ok = sha256.is_empty() || actual.eq_ignore_ascii_case(&sha256);
                                    let waiter = state.pending_pulls.lock().await.remove(&inc.transfer_id);
                                    if ok {
                                        let _ = fs::rename(&inc.tmp_path, &inc.final_path);
                                        if let Some(tx) = waiter {
                                            let _ = tx.send(inc.final_path.clone());
                                            // Also update matching hub item's local_path
                                            let mut list = state.hub_items.write().await;
                                            if let Some(h) = list.iter_mut().find(|x| x.name == inc.name) {
                                                h.local_path = inc.final_path.to_string_lossy().to_string();
                                            }
                                        } else {
                                            notify_desktop(
                                                "File received from phone",
                                                &format!("Saved {} to ~/Downloads/sea-phone", inc.name),
                                                "folder-download",
                                                "normal",
                                            );
                                        }
                                    } else {
                                        let _ = fs::remove_file(&inc.tmp_path);
                                        if waiter.is_none() {
                                            notify_desktop(
                                                "File transfer corrupted",
                                                &format!("Checksum mismatch for {}", inc.name),
                                                "dialog-error",
                                                "normal",
                                            );
                                        }
                                    }
                                    let mut tr = state.transfers.write().await;
                                    if let Some(t) = tr.iter_mut().find(|x| x.transfer_id == inc.transfer_id) {
                                        t.done = true;
                                        t.bytes = inc.bytes;
                                    }
                                    state.broadcast_snapshot().await;
                                }
                            }
                        }
                    }
                    ControlMsg::MirrorStatus {
                        active,
                        width,
                        height,
                        ..
                    } => {
                        if let Some(p) = state.peers.write().await.get_mut(&device_id) {
                            p.state.mirroring = active;
                            if width > 0 && height > 0 {
                                p.state.screen_w = width;
                                p.state.screen_h = height;
                            }
                        }
                        let _ = state.media_tx.send(Arc::new(MediaPacket {
                            device_id: device_id.clone(),
                            frame,
                        }));
                        state.broadcast_snapshot().await;
                    }
                    ControlMsg::GuardUsageSync { day, devices } => {
                        if let Some(merged) = sync_guard_usage_with_daemon(&day, &devices).await {
                            let peer_ids: Vec<String> =
                                state.peers.read().await.keys().cloned().collect();
                            for pid in peer_ids {
                                let _ = state.send_control(&pid, &merged).await;
                            }
                        }
                    }
                    _ => {}
                }
            }
        }
    }

    writer_handle.abort();
    state.peers.write().await.remove(&device_id);
    state.notifications.write().await.retain(|n| n.device_id != device_id);
    {
        let mut call = state.active_call.write().await;
        if call.as_ref().is_some_and(|c| c.device_id == device_id) {
            *call = None;
        }
    }
    state.broadcast_snapshot().await;
}

async fn send_file_to_peer(state: Arc<AppState>, device_id: String, path: PathBuf) -> Result<(), String> {
    let meta = tokio::fs::metadata(&path)
        .await
        .map_err(|e| format!("cannot read file: {e}"))?;
    if !meta.is_file() {
        return Err("not a regular file".into());
    }
    let name = path
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("file")
        .to_string();
    let size = meta.len();
    let uuid = uuid::Uuid::new_v4();
    let tid_bytes = *uuid.as_bytes();
    let tid_hex = hex::encode(tid_bytes);

    let mime = mime_from_path(&path);
    state
        .send_control(
            &device_id,
            &ControlMsg::FileOffer {
                transfer_id: tid_hex.clone(),
                name: name.clone(),
                size,
                mime,
            },
        )
        .await?;

    {
        let mut tr = state.transfers.write().await;
        tr.insert(
            0,
            TransferProgress {
                transfer_id: tid_hex.clone(),
                device_id: device_id.clone(),
                name: name.clone(),
                direction: "out".into(),
                bytes: 0,
                total: size,
                done: false,
                path: path.to_string_lossy().to_string(),
            },
        );
        tr.truncate(12);
    }
    state.broadcast_snapshot().await;

    let mut f = tokio::fs::File::open(&path)
        .await
        .map_err(|e| e.to_string())?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; 64 * 1024];
    let mut sent: u64 = 0;

    loop {
        let n = f.read(&mut buf).await.map_err(|e| e.to_string())?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        let payload = encode_file_chunk(tid_bytes, &buf[..n]);
        state
            .send_frame(
                &device_id,
                Frame {
                    channel: Channel::File,
                    payload,
                },
            )
            .await?;
        sent += n as u64;
        let mut tr = state.transfers.write().await;
        if let Some(t) = tr.iter_mut().find(|x| x.transfer_id == tid_hex) {
            t.bytes = sent;
        }
    }

    let digest = hex::encode(hasher.finalize());
    state
        .send_control(
            &device_id,
            &ControlMsg::FileDone {
                transfer_id: tid_hex.clone(),
                sha256: digest,
            },
        )
        .await?;

    {
        let mut tr = state.transfers.write().await;
        if let Some(t) = tr.iter_mut().find(|x| x.transfer_id == tid_hex) {
            t.done = true;
            t.bytes = sent;
        }
    }
    state.broadcast_snapshot().await;
    Ok(())
}

async fn handle_local_client(state: Arc<AppState>, stream: UnixStream) {
    let (r, mut w) = stream.into_split();
    let mut lines = BufReader::new(r).lines();

    while let Ok(Some(line)) = lines.next_line().await {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let cmd: LocalCmd = match serde_json::from_str(trimmed) {
            Ok(c) => c,
            Err(e) => {
                let resp = LocalResp {
                    ok: false,
                    error: Some(format!("invalid command: {e}")),
                    data: None,
                };
                let _ = w
                    .write_all(format!("{}\n", serde_json::to_string(&resp).unwrap()).as_bytes())
                    .await;
                continue;
            }
        };

        match cmd {
            LocalCmd::Watch => {
                let mut rx = state.snap_tx.subscribe();
                let first = serde_json::to_string(&state.snapshot().await).unwrap_or_default();
                if w.write_all(format!("{first}\n").as_bytes()).await.is_err() {
                    return;
                }
                while let Ok(snap_line) = rx.recv().await {
                    if w.write_all(format!("{snap_line}\n").as_bytes()).await.is_err() {
                        return;
                    }
                }
                return;
            }
            LocalCmd::Status => {
                let snap = state.snapshot().await;
                let resp = LocalResp {
                    ok: true,
                    error: None,
                    data: serde_json::to_value(snap).ok(),
                };
                let _ = w
                    .write_all(format!("{}\n", serde_json::to_string(&resp).unwrap()).as_bytes())
                    .await;
            }
            LocalCmd::PairQr => {
                let tok_bytes: [u8; 16] = rand::thread_rng().r#gen();
                let token = hex::encode(tok_bytes);
                let ip = primary_lan_ip();
                let code = short_code(&state.meta.fingerprint);
                let qr_uri = format!(
                    "seaphone://pair?host={ip}&port={}&fp={}&token={token}&name={}",
                    state.port,
                    state.meta.fingerprint,
                    url_encode(&state.meta.device_name)
                );
                let pw = PairingWindow {
                    token: token.clone(),
                    code: code.clone(),
                    qr_uri: qr_uri.clone(),
                    expires_at: Instant::now() + Duration::from_secs(180),
                };
                *state.pairing.write().await = Some(pw);
                state.broadcast_snapshot().await;
                let resp = LocalResp {
                    ok: true,
                    error: None,
                    data: Some(serde_json::json!({
                        "qr": qr_uri,
                        "code": code,
                        "host": ip,
                        "port": state.port,
                        "fingerprint": state.meta.fingerprint,
                        "expires_in": 180,
                    })),
                };
                let _ = w
                    .write_all(format!("{}\n", serde_json::to_string(&resp).unwrap()).as_bytes())
                    .await;
            }
            LocalCmd::CancelPair => {
                *state.pairing.write().await = None;
                state.broadcast_snapshot().await;
                let resp = LocalResp {
                    ok: true,
                    error: None,
                    data: None,
                };
                let _ = w
                    .write_all(format!("{}\n", serde_json::to_string(&resp).unwrap()).as_bytes())
                    .await;
            }
            LocalCmd::Unpair { device_id } => {
                {
                    let mut trust = state.trust.write().await;
                    trust.peers.remove(&device_id);
                    let _ = trust.save(&state.cfg_dir);
                }
                state.peers.write().await.remove(&device_id);
                state.broadcast_snapshot().await;
                let resp = LocalResp {
                    ok: true,
                    error: None,
                    data: None,
                };
                let _ = w
                    .write_all(format!("{}\n", serde_json::to_string(&resp).unwrap()).as_bytes())
                    .await;
            }
            LocalCmd::Ring { device_id, start } => {
                let res = state.send_control(&device_id, &ControlMsg::Ring { start }).await;
                write_local_result(&mut w, res).await;
            }
            LocalCmd::Ping { device_id } => {
                let res = state
                    .send_control(&device_id, &ControlMsg::Ping { ts: now_ms() })
                    .await;
                write_local_result(&mut w, res).await;
            }
            LocalCmd::Reply {
                device_id,
                notif_id,
                text,
            } => {
                let res = state
                    .send_control(
                        &device_id,
                        &ControlMsg::NotifReply {
                            id: notif_id,
                            text,
                        },
                    )
                    .await;
                write_local_result(&mut w, res).await;
            }
            LocalCmd::Dismiss {
                device_id,
                notif_id,
            } => {
                let res = state
                    .send_control(
                        &device_id,
                        &ControlMsg::NotifDismiss {
                            id: notif_id.clone(),
                        },
                    )
                    .await;
                state
                    .notifications
                    .write()
                    .await
                    .retain(|n| n.id != notif_id);
                state.broadcast_snapshot().await;
                write_local_result(&mut w, res).await;
            }
            LocalCmd::SendClipboard { device_id, text } => {
                let clip = match text {
                    Some(t) => Some(t),
                    None => get_wayland_clipboard().await,
                };
                let res = match clip {
                    Some(t) if !t.is_empty() => {
                        state
                            .send_control(
                                &device_id,
                                &ControlMsg::Clipboard {
                                    text: t,
                                    ts: now_ms(),
                                },
                            )
                            .await
                    }
                    _ => Err("clipboard is empty".into()),
                };
                write_local_result(&mut w, res).await;
            }
            LocalCmd::SendClipboardImage { device_id } => {
                let res = match get_wayland_clipboard_image().await {
                    Some((mime, bytes)) if !bytes.is_empty() && bytes.len() <= 8 * 1024 * 1024 => {
                        let hash = sha256_hex(&bytes);
                        *state.last_remote_img_hash.lock().await = hash;
                        let b64 = base64::engine::general_purpose::STANDARD.encode(&bytes);
                        state
                            .send_control(
                                &device_id,
                                &ControlMsg::ClipboardImage {
                                    mime,
                                    data_b64: b64,
                                    ts: now_ms(),
                                },
                            )
                            .await
                    }
                    _ => Err("no image in Wayland clipboard".into()),
                };
                write_local_result(&mut w, res).await;
            }
            LocalCmd::HubList { device_id } => {
                let list = state.hub_items.read().await;
                let items: Vec<HubItemState> = if device_id.is_empty() {
                    list.clone()
                } else {
                    list.iter().filter(|x| x.device_id == device_id).cloned().collect()
                };
                let resp = LocalResp {
                    ok: true,
                    error: None,
                    data: serde_json::to_value(items).ok(),
                };
                let _ = w
                    .write_all(format!("{}\n", serde_json::to_string(&resp).unwrap()).as_bytes())
                    .await;
            }
            LocalCmd::HubRefresh { device_id } => {
                let res = state.send_control(&device_id, &ControlMsg::HubRequest).await;
                write_local_result(&mut w, res).await;
            }
            LocalCmd::PullMedia { device_id, uri, name } => {
                let safe = sanitize_filename(&name);
                let cached = hub_cache_dir().join("files").join(&safe);
                if cached.exists() && fs::metadata(&cached).map(|m| m.len() > 0).unwrap_or(false) {
                    let resp = LocalResp {
                        ok: true,
                        error: None,
                        data: Some(serde_json::json!({ "path": cached.to_string_lossy() })),
                    };
                    let _ = w
                        .write_all(format!("{}\n", serde_json::to_string(&resp).unwrap()).as_bytes())
                        .await;
                } else {
                    let req_id = hex::encode(uuid::Uuid::new_v4().as_bytes());
                    let (tx, rx) = oneshot::channel::<PathBuf>();
                    state.pending_pulls.lock().await.insert(req_id.clone(), tx);
                    let send_res = state
                        .send_control(
                            &device_id,
                            &ControlMsg::PullMedia {
                                request_id: req_id.clone(),
                                uri,
                                name: safe,
                            },
                        )
                        .await;
                    let resp = match send_res {
                        Err(e) => {
                            state.pending_pulls.lock().await.remove(&req_id);
                            LocalResp { ok: false, error: Some(e), data: None }
                        }
                        Ok(()) => match tokio::time::timeout(Duration::from_secs(20), rx).await {
                            Ok(Ok(path)) => LocalResp {
                                ok: true,
                                error: None,
                                data: Some(serde_json::json!({ "path": path.to_string_lossy() })),
                            },
                            _ => {
                                state.pending_pulls.lock().await.remove(&req_id);
                                LocalResp {
                                    ok: false,
                                    error: Some("timed out pulling file from phone".into()),
                                    data: None,
                                }
                            }
                        },
                    };
                    let _ = w
                        .write_all(format!("{}\n", serde_json::to_string(&resp).unwrap()).as_bytes())
                        .await;
                }
            }
            LocalCmd::SendFile { device_id, path } => {
                let st = state.clone();
                let res = send_file_to_peer(st, device_id, PathBuf::from(path)).await;
                write_local_result(&mut w, res).await;
            }
            LocalCmd::SendSms {
                device_id,
                address,
                body,
            } => {
                let res = state
                    .send_control(&device_id, &ControlMsg::SmsSend { address, body })
                    .await;
                write_local_result(&mut w, res).await;
            }
            LocalCmd::CallAction { device_id, action } => {
                let res = state
                    .send_control(&device_id, &ControlMsg::CallAction { action })
                    .await;
                write_local_result(&mut w, res).await;
            }
            LocalCmd::Media { device_id, action } => {
                let res = state
                    .send_control(&device_id, &ControlMsg::MediaControl { action })
                    .await;
                write_local_result(&mut w, res).await;
            }
            LocalCmd::OpenUrl { device_id, url } => {
                let res = state
                    .send_control(&device_id, &ControlMsg::OpenUrl { url })
                    .await;
                write_local_result(&mut w, res).await;
            }
            LocalCmd::MirrorStart {
                device_id,
                max_dim,
                fps,
                bitrate_kbps,
                audio,
            } => {
                let res = state
                    .send_control(
                        &device_id,
                        &ControlMsg::MirrorStart {
                            max_dim,
                            fps,
                            bitrate_kbps,
                            audio,
                        },
                    )
                    .await;
                write_local_result(&mut w, res).await;
            }
            LocalCmd::MirrorStop { device_id } => {
                let res = state.send_control(&device_id, &ControlMsg::MirrorStop).await;
                write_local_result(&mut w, res).await;
            }
            LocalCmd::Input { device_id, event } => {
                let res = state
                    .send_control(&device_id, &ControlMsg::Input { event })
                    .await;
                write_local_result(&mut w, res).await;
            }
        }
    }
}

async fn write_local_result<W: AsyncWriteExt + Unpin>(w: &mut W, res: Result<(), String>) {
    let resp = match res {
        Ok(()) => LocalResp {
            ok: true,
            error: None,
            data: None,
        },
        Err(e) => LocalResp {
            ok: false,
            error: Some(e),
            data: None,
        },
    };
    let _ = w
        .write_all(format!("{}\n", serde_json::to_string(&resp).unwrap()).as_bytes())
        .await;
}

fn url_encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

#[derive(serde::Deserialize)]
struct MediaSubscribeReq {
    #[serde(default)]
    device_id: String,
    #[serde(default = "default_dim")]
    max_dim: u32,
    #[serde(default = "default_fps")]
    fps: u32,
    #[serde(default = "default_kbps")]
    bitrate_kbps: u32,
    #[serde(default)]
    audio: bool,
}
fn default_dim() -> u32 { 1280 }
fn default_fps() -> u32 { 60 }
fn default_kbps() -> u32 { 6000 }

async fn handle_media_viewer(state: Arc<AppState>, stream: UnixStream) {
    let (mut r, mut w) = stream.into_split();

    // First frame from viewer is Control JSON `MediaSubscribeReq`.
    let sub_frame = match read_frame(&mut r).await {
        Ok(f) if f.channel == Channel::Control => f,
        _ => return,
    };
    let req: MediaSubscribeReq = match serde_json::from_slice(&sub_frame.payload) {
        Ok(v) => v,
        Err(_) => return,
    };

    let Some(device_id) = state.resolve_device_id(&req.device_id).await else {
        let err = ControlMsg::MirrorStatus {
            active: false,
            width: 0,
            height: 0,
            codec: "h264".into(),
            audio: false,
            error: Some("No phone connected. Pair & connect your phone first.".into()),
        };
        if let Ok(p) = serde_json::to_vec(&err) {
            let _ = write_frame(&mut w, Channel::Control, &p).await;
        }
        return;
    };

    // Increment active viewer count & request stream start / keyframe.
    let first_viewer = {
        let mut vc = state.viewer_counts.lock().await;
        let entry = vc.entry(device_id.clone()).or_insert(0);
        *entry += 1;
        *entry == 1
    };

    let mut media_rx = state.media_tx.subscribe();
    // Replay cached SPS/PPS so late joiners can decode before the next IDR.
    if let Some(cfg) = state.last_video_config.lock().await.get(&device_id).cloned() {
        let _ = write_frame(&mut w, cfg.channel, &cfg.payload).await;
    }
    if first_viewer {
        let _ = state
            .send_control(
                &device_id,
                &ControlMsg::MirrorStart {
                    max_dim: req.max_dim,
                    fps: req.fps,
                    bitrate_kbps: req.bitrate_kbps,
                    audio: req.audio,
                },
            )
            .await;
    } else {
        let _ = state
            .send_control(&device_id, &ControlMsg::MirrorKeyframe)
            .await;
    }

    // Forward media frames (daemon -> viewer); recover from Lagged instead of dying.
    let dev_for_out = device_id.clone();
    let state_out = state.clone();
    let out_task = tokio::spawn(async move {
        loop {
            match media_rx.recv().await {
                Ok(pkt) => {
                    if pkt.device_id != dev_for_out {
                        continue;
                    }
                    if write_frame(&mut w, pkt.frame.channel, &pkt.frame.payload)
                        .await
                        .is_err()
                    {
                        break;
                    }
                }
                Err(broadcast::error::RecvError::Lagged(_)) => {
                    if let Some(cfg) = state_out
                        .last_video_config
                        .lock()
                        .await
                        .get(&dev_for_out)
                        .cloned()
                    {
                        let _ = write_frame(&mut w, cfg.channel, &cfg.payload).await;
                    }
                    let _ = state_out
                        .send_control(&dev_for_out, &ControlMsg::MirrorKeyframe)
                        .await;
                    continue;
                }
                Err(broadcast::error::RecvError::Closed) => break,
            }
        }
    });

    // Forward input/control frames (viewer -> phone)
    while let Ok(frame) = read_frame(&mut r).await {
        if frame.channel == Channel::Control {
            let _ = state.send_frame(&device_id, frame).await;
        }
    }

    out_task.abort();

    // Decrement viewer count; stop mirroring if no viewers remain.
    let stop_now = {
        let mut vc = state.viewer_counts.lock().await;
        if let Some(c) = vc.get_mut(&device_id) {
            *c = c.saturating_sub(1);
            *c == 0
        } else {
            false
        }
    };
    if stop_now {
        let _ = state.send_control(&device_id, &ControlMsg::MirrorStop).await;
    }
}

async fn run_udp_discovery(state: Arc<AppState>) {
    let bind_addr = format!("0.0.0.0:{}", state.port);
    let sock = match UdpSocket::bind(&bind_addr).await {
        Ok(s) => s,
        Err(e) => {
            eprintln!("sea-phoned: UDP discovery bind failed on {bind_addr}: {e}");
            return;
        }
    };
    let _ = sock.set_broadcast(true);
    let beacon = DiscoveryBeacon {
        magic: "sea-phone-v1".into(),
        device_id: state.meta.device_id.clone(),
        device_name: state.meta.device_name.clone(),
        device_type: "desktop".into(),
        port: state.port,
        fingerprint: state.meta.fingerprint.clone(),
    };
    let beacon_bytes = serde_json::to_vec(&beacon).unwrap_or_default();
    let bcast = SocketAddr::new(IpAddr::V4(Ipv4Addr::BROADCAST), state.port);

    let mut tick = tokio::time::interval(Duration::from_secs(6));
    let mut buf = [0u8; 2048];
    loop {
        tokio::select! {
            _ = tick.tick() => {
                let _ = sock.send_to(&beacon_bytes, bcast).await;
            }
            Ok((n, src)) = sock.recv_from(&mut buf) => {
                if let Ok(other) = serde_json::from_slice::<DiscoveryBeacon>(&buf[..n]) {
                    if other.magic == "sea-phone-v1" && other.device_id != state.meta.device_id {
                        let _ = sock.send_to(&beacon_bytes, src).await;
                    }
                }
            }
        }
    }
}

async fn run_adb_reverse_watcher(port: u16) {
    let mut tick = tokio::time::interval(Duration::from_secs(5));
    let mut last_online = false;
    loop {
        tick.tick().await;
        let out = Command::new("adb")
            .args(["get-state"])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .output()
            .await;
        let online = out
            .ok()
            .is_some_and(|o| o.status.success() && String::from_utf8_lossy(&o.stdout).trim() == "device");
        if online && !last_online {
            let spec = format!("tcp:{port}");
            let _ = Command::new("adb")
                .args(["reverse", &spec, &spec])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .await;
        }
        last_online = online;
    }
}

fn hub_cache_dir() -> PathBuf {
    let base = std::env::var("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from("/tmp"));
    base.join("sea-phone-hub")
}

fn wire_to_hub_state(device_id: &str, w: HubEntryWire) -> HubItemState {
    let mut thumb_path = String::new();
    if let Some(b64) = w.thumb_b64.as_deref() {
        if !b64.is_empty() && b64.len() <= 512 * 1024 {
            if let Ok(bytes) = base64::engine::general_purpose::STANDARD.decode(b64) {
                let dir = hub_cache_dir().join("thumbs");
                let _ = fs::create_dir_all(&dir);
                let safe_id = sanitize_filename(&w.id);
                let p = dir.join(format!("{safe_id}.jpg"));
                if fs::write(&p, &bytes).is_ok() {
                    thumb_path = p.to_string_lossy().to_string();
                }
            }
        }
    }
    let safe_name = sanitize_filename(&w.name);
    let cached_file = hub_cache_dir().join("files").join(&safe_name);
    let local_path = if cached_file.exists() {
        cached_file.to_string_lossy().to_string()
    } else {
        String::new()
    };
    HubItemState {
        device_id: device_id.to_string(),
        id: w.id,
        name: w.name,
        kind: if w.kind.is_empty() { "file".into() } else { w.kind },
        mime: w.mime,
        size: w.size,
        uri: w.uri,
        thumb_path,
        local_path,
        text: w.text.unwrap_or_default(),
        time_ms: if w.time_ms > 0 { w.time_ms } else { now_ms() },
    }
}

async fn set_wayland_clipboard_image(mime: &str, bytes: &[u8]) {
    let mime_arg = if mime.starts_with("image/") { mime } else { "image/png" };
    if let Ok(mut child) = Command::new("wl-copy")
        .args(["--type", mime_arg])
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
    {
        if let Some(mut stdin) = child.stdin.take() {
            let _ = stdin.write_all(bytes).await;
            let _ = stdin.shutdown().await;
        }
        let _ = tokio::time::timeout(Duration::from_secs(2), child.wait()).await;
    }
}

async fn get_wayland_clipboard_image() -> Option<(String, Vec<u8>)> {
    for mime in ["image/png", "image/jpeg"] {
        if let Ok(out) = Command::new("wl-paste")
            .args(["--type", mime])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .output()
            .await
        {
            if out.status.success() && !out.stdout.is_empty() && out.stdout.len() <= 8 * 1024 * 1024 {
                return Some((mime.to_string(), out.stdout));
            }
        }
    }
    None
}

async fn run_image_clipboard_watcher(state: Arc<AppState>) {
    loop {
        let mut child = match Command::new("wl-paste")
            .args(["--type", "image/png", "--watch", "sh", "-c", "echo img"])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
        {
            Ok(c) => c,
            Err(_) => {
                tokio::time::sleep(Duration::from_secs(10)).await;
                continue;
            }
        };
        if let Some(stdout) = child.stdout.take() {
            let mut lines = BufReader::new(stdout).lines();
            while let Ok(Some(_)) = lines.next_line().await {
                if let Some((mime, bytes)) = get_wayland_clipboard_image().await {
                    let hash = sha256_hex(&bytes);
                    let skip = *state.last_remote_img_hash.lock().await == hash;
                    if !skip {
                        *state.last_remote_img_hash.lock().await = hash;
                        let ids: Vec<String> = state.peers.read().await.keys().cloned().collect();
                        if !ids.is_empty() {
                            let b64 = base64::engine::general_purpose::STANDARD.encode(&bytes);
                            let msg = ControlMsg::ClipboardImage {
                                mime,
                                data_b64: b64,
                                ts: now_ms(),
                            };
                            for id in ids {
                                let _ = state.send_control(&id, &msg).await;
                            }
                        }
                    }
                }
            }
        }
        let _ = child.wait().await;
        tokio::time::sleep(Duration::from_secs(2)).await;
    }
}

async fn run_appearance_deck_watcher(state: Arc<AppState>) {
    let mut last_appearance = String::new();
    let mut last_deck = String::new();
    loop {
        if let Ok(raw) = fs::read_to_string(appearance_path()) {
            if raw != last_appearance {
                last_appearance = raw;
                if let Some(msg) = load_theme_sync_msg() {
                    let ids: Vec<String> = state.peers.read().await.keys().cloned().collect();
                    for id in ids {
                        let _ = state.send_control(&id, &msg).await;
                    }
                }
            }
        }
        if let Ok(raw) = fs::read_to_string(phone_deck_path()) {
            if raw != last_deck {
                last_deck = raw;
                let msg = ControlMsg::DeckSync {
                    tiles: load_deck_tiles(),
                };
                let ids: Vec<String> = state.peers.read().await.keys().cloned().collect();
                for id in ids {
                    let _ = state.send_control(&id, &msg).await;
                }
            }
        }
        tokio::time::sleep(Duration::from_secs(2)).await;
    }
}

async fn run_clipboard_watcher(state: Arc<AppState>) {
    loop {
        let mut child = match Command::new("wl-paste")
            .args(["--type", "text/plain", "--watch", "sh", "-c", "wl-paste --no-newline --type text/plain 2>/dev/null; printf '\\0'"])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
        {
            Ok(c) => c,
            Err(_) => {
                tokio::time::sleep(Duration::from_secs(10)).await;
                continue;
            }
        };

        if let Some(mut stdout) = child.stdout.take() {
            let mut acc = Vec::new();
            let mut tmp = [0u8; 4096];
            while let Ok(n) = stdout.read(&mut tmp).await {
                if n == 0 {
                    break;
                }
                for &b in &tmp[..n] {
                    if b == 0 {
                        if !acc.is_empty() && acc.len() <= 256 * 1024 {
                            if let Ok(text) = String::from_utf8(acc.clone()) {
                                let hash = sha256_hex(text.as_bytes());
                                let skip = *state.last_remote_clip_hash.lock().await == hash;
                                if !skip {
                                    *state.last_remote_clip_hash.lock().await = hash;
                                    let ids: Vec<String> =
                                        state.peers.read().await.keys().cloned().collect();
                                    let msg = ControlMsg::Clipboard {
                                        text,
                                        ts: now_ms(),
                                    };
                                    for id in ids {
                                        let _ = state.send_control(&id, &msg).await;
                                    }
                                }
                            }
                        }
                        acc.clear();
                    } else if acc.len() <= 256 * 1024 {
                        acc.push(b);
                    }
                }
            }
        }
        let _ = child.wait().await;
        tokio::time::sleep(Duration::from_secs(2)).await;
    }
}

#[tokio::main]
async fn main() {
    let port: u16 = std::env::var("SEA_PHONE_PORT")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(DEFAULT_PORT);

    let cfg_dir = config_dir();
    let (meta, certs, key) = match load_or_create_identity(&cfg_dir, &hostname()) {
        Ok(v) => v,
        Err(e) => {
            eprintln!("sea-phoned: failed to initialize TLS identity: {e}");
            std::process::exit(1);
        }
    };
    let tls_cfg = match build_server_config(certs, key) {
        Ok(c) => c,
        Err(e) => {
            eprintln!("sea-phoned: failed to build TLS server config: {e}");
            std::process::exit(1);
        }
    };
    let acceptor = TlsAcceptor::from(tls_cfg);

    let (snap_tx, _) = broadcast::channel::<String>(64);
    let (media_tx, _) = broadcast::channel::<Arc<MediaPacket>>(512);

    let state = Arc::new(AppState {
        cfg_dir: cfg_dir.clone(),
        port,
        meta,
        trust: RwLock::new(TrustStore::load(&cfg_dir)),
        pairing: RwLock::new(None),
        peers: RwLock::new(HashMap::new()),
        notifications: RwLock::new(Vec::new()),
        active_call: RwLock::new(None),
        recent_sms: RwLock::new(Vec::new()),
        transfers: RwLock::new(Vec::new()),
        hub_items: RwLock::new(Vec::new()),
        pending_pulls: Mutex::new(HashMap::new()),
        last_remote_clip_hash: Mutex::new(String::new()),
        last_remote_img_hash: Mutex::new(String::new()),
        viewer_counts: Mutex::new(HashMap::new()),
        snap_tx,
        media_tx,
        last_video_config: Mutex::new(HashMap::new()),
    });

    // Bind local UNIX sockets (removing stale sockets first).
    let ctrl_sock = control_socket_path();
    let media_sock = media_socket_path();
    let _ = fs::remove_file(&ctrl_sock);
    let _ = fs::remove_file(&media_sock);
    let ctrl_listener = match UnixListener::bind(&ctrl_sock) {
        Ok(l) => l,
        Err(e) => {
            eprintln!("sea-phoned: failed to bind {}: {e}", ctrl_sock.display());
            std::process::exit(1);
        }
    };
    let media_listener = match UnixListener::bind(&media_sock) {
        Ok(l) => l,
        Err(e) => {
            eprintln!("sea-phoned: failed to bind {}: {e}", media_sock.display());
            std::process::exit(1);
        }
    };

    // Bind TLS TCP server for phones.
    let tcp_addr = format!("0.0.0.0:{port}");
    let tcp_listener = match TcpListener::bind(&tcp_addr).await {
        Ok(l) => l,
        Err(e) => {
            eprintln!("sea-phoned: failed to bind {tcp_addr}: {e}");
            std::process::exit(1);
        }
    };

    eprintln!(
        "sea-phoned listening on {tcp_addr} (id={} fp={}...)",
        state.meta.device_id,
        &state.meta.fingerprint[..12]
    );

    tokio::spawn(run_udp_discovery(state.clone()));
    tokio::spawn(run_adb_reverse_watcher(port));
    tokio::spawn(run_clipboard_watcher(state.clone()));
    tokio::spawn(run_image_clipboard_watcher(state.clone()));
    tokio::spawn(run_appearance_deck_watcher(state.clone()));
    tokio::spawn(run_guard_sync_watcher(state.clone()));
    ensure_phone_deck_template();

    let st_ctrl = state.clone();
    tokio::spawn(async move {
        while let Ok((stream, _)) = ctrl_listener.accept().await {
            tokio::spawn(handle_local_client(st_ctrl.clone(), stream));
        }
    });

    let st_media = state.clone();
    tokio::spawn(async move {
        while let Ok((stream, _)) = media_listener.accept().await {
            tokio::spawn(handle_media_viewer(st_media.clone(), stream));
        }
    });

    loop {
        if let Ok((stream, addr)) = tcp_listener.accept().await {
            tokio::spawn(handle_peer_connection(
                state.clone(),
                acceptor.clone(),
                stream,
                addr,
            ));
        }
    }
}

fn guard_socket_path() -> PathBuf {
    if let Ok(custom) = std::env::var("SEA_GUARD_SOCKET") {
        return PathBuf::from(custom);
    }
    let sys = PathBuf::from("/run/sea-guard/guard.sock");
    if sys.exists() {
        return sys;
    }
    if let Ok(rt) = std::env::var("XDG_RUNTIME_DIR") {
        PathBuf::from(rt).join("sea-guard").join("guard.sock")
    } else {
        PathBuf::from("/tmp/sea-guard/guard.sock")
    }
}

async fn query_guard_daemon(req: &serde_json::Value) -> Option<serde_json::Value> {
    let sock = guard_socket_path();
    let stream = UnixStream::connect(&sock).await.ok()?;
    let (read_half, mut write_half) = stream.into_split();
    let mut line = serde_json::to_string(req).ok()?;
    line.push('\n');
    write_half.write_all(line.as_bytes()).await.ok()?;
    let mut reader = BufReader::new(read_half);
    let mut resp = String::new();
    reader.read_line(&mut resp).await.ok()?;
    serde_json::from_str::<serde_json::Value>(resp.trim()).ok()
}

async fn fetch_guard_sync_msgs() -> Option<(Option<ControlMsg>, Option<ControlMsg>)> {
    let resp = query_guard_daemon(&serde_json::json!({ "cmd": "status" })).await?;
    if !resp.get("ok").and_then(|v| v.as_bool()).unwrap_or(false) {
        return None;
    }
    let policy_msg = resp.get("policy").and_then(|p| {
        serde_json::to_string(p)
            .ok()
            .map(|policy_json| ControlMsg::GuardPolicySync { policy_json })
    });
    let usage_msg = resp.get("status").and_then(|st| {
        let day = st.get("day")?.as_str()?.to_string();
        let devices: std::collections::BTreeMap<String, u64> =
            serde_json::from_value(st.get("devices")?.clone()).ok()?;
        Some(ControlMsg::GuardUsageSync { day, devices })
    });
    Some((policy_msg, usage_msg))
}

async fn sync_guard_usage_with_daemon(
    day: &str,
    devices: &std::collections::BTreeMap<String, u64>,
) -> Option<ControlMsg> {
    let resp = query_guard_daemon(&serde_json::json!({
        "cmd": "sync_usage",
        "day": day,
        "devices": devices,
    }))
    .await?;
    let st = resp.get("status")?;
    let merged_day = st.get("day")?.as_str()?.to_string();
    let merged_devices: std::collections::BTreeMap<String, u64> =
        serde_json::from_value(st.get("devices")?.clone()).ok()?;
    Some(ControlMsg::GuardUsageSync {
        day: merged_day,
        devices: merged_devices,
    })
}

async fn run_guard_sync_watcher(state: Arc<AppState>) {
    let mut last_policy_json = String::new();
    let mut last_usage_json = String::new();
    loop {
        tokio::time::sleep(Duration::from_secs(15)).await;
        let peer_ids: Vec<String> = state.peers.read().await.keys().cloned().collect();
        if peer_ids.is_empty() {
            continue;
        }
        let Some((policy_msg, usage_msg)) = fetch_guard_sync_msgs().await else {
            continue;
        };
        if let Some(ControlMsg::GuardPolicySync { ref policy_json }) = policy_msg {
            if *policy_json != last_policy_json {
                last_policy_json = policy_json.clone();
                if let Some(ref pm) = policy_msg {
                    for pid in &peer_ids {
                        let _ = state.send_control(pid, pm).await;
                    }
                }
            }
        }
        if let Some(ref um) = usage_msg {
            if let Ok(ujson) = serde_json::to_string(um) {
                if ujson != last_usage_json {
                    last_usage_json = ujson;
                    for pid in &peer_ids {
                        let _ = state.send_control(pid, um).await;
                    }
                }
            }
        }
    }
}
