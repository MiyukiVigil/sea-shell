use clap::Parser;
use rustls_pki_types::ServerName;
use sea_phone_proto::frame::{
    Channel, VIDEO_FLAG_KEYFRAME, encode_video_payload, read_frame, write_frame,
};
use sea_phone_proto::msg::{ControlMsg, InputEvent, LocalCmd, LocalResp};
use sea_phone_proto::tls::{build_client_config, load_or_create_identity};
use sea_phone_proto::{DEFAULT_PORT, PROTOCOL_VERSION, control_socket_path};
use std::path::PathBuf;
use std::process::Stdio;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::{TcpStream, UnixStream};
use tokio::process::Command;
use tokio_rustls::TlsConnector;

#[derive(Parser, Debug)]
#[command(name = "sea-phone-ctl", about = "CLI bridge for sea-phoned")]
struct Args {
    /// Stream newline-delimited JSON state snapshots for Quickshell
    #[arg(long)]
    watch: bool,

    /// Print current daemon snapshot JSON once
    #[arg(long)]
    status: bool,

    /// Start a 3-minute pairing session and print QR payload JSON (and optional PNG path)
    #[arg(long)]
    pair_qr: bool,

    /// Write pairing QR PNG to this path (requires --pair-qr)
    #[arg(long)]
    qr_out: Option<PathBuf>,

    /// Cancel active pairing session
    #[arg(long)]
    cancel_pair: bool,

    /// Unpair a device ID
    #[arg(long)]
    unpair: Option<String>,

    /// Target device ID (defaults to first connected phone)
    #[arg(long, default_value = "")]
    device: String,

    /// Ring phone (Find My Phone)
    #[arg(long)]
    ring: bool,

    /// Stop ringing phone
    #[arg(long)]
    stop_ring: bool,

    /// Send ping
    #[arg(long)]
    ping: bool,

    /// Reply to a phone notification: --reply-id <id> --reply-text <text>
    #[arg(long)]
    reply_id: Option<String>,
    #[arg(long)]
    reply_text: Option<String>,

    /// Dismiss a phone notification by ID
    #[arg(long)]
    dismiss: Option<String>,

    /// Send desktop clipboard (or explicit text) to phone
    #[arg(long)]
    send_clipboard: bool,
    #[arg(long)]
    text: Option<String>,

    /// Send current Wayland image clipboard to phone
    #[arg(long)]
    send_clipboard_image: bool,

    /// List Sea Hub items synced from phone
    #[arg(long)]
    hub_list: bool,

    /// Request fresh Sea Hub scan from phone
    #[arg(long)]
    hub_refresh: bool,

    /// Send file to phone
    #[arg(long)]
    send_file: Option<PathBuf>,

    /// Send SMS: --sms-to <number> --sms-body <text>
    #[arg(long)]
    sms_to: Option<String>,
    #[arg(long)]
    sms_body: Option<String>,

    /// Call action: silence | decline | answer
    #[arg(long)]
    call_action: Option<String>,

    /// Media control: play_pause | next | prev | vol_up | vol_down
    #[arg(long)]
    media: Option<String>,

    /// Open a URL directly in the phone's browser
    #[arg(long)]
    open_url: Option<String>,

    /// Launch sea-phone-view mirror window
    #[arg(long)]
    mirror: bool,

    /// Send navigation button to phone: back | home | recents | lock | rotate | vol_up | vol_down
    #[arg(long)]
    nav: Option<String>,

    /// Run a simulated Android phone against local sea-phoned (for end-to-end testing)
    #[arg(long)]
    mock_phone: bool,

    /// Pairing token for --mock-phone
    #[arg(long)]
    pair_token: Option<String>,
}

async fn ensure_daemon_running() -> Result<UnixStream, String> {
    let sock = control_socket_path();
    if let Ok(s) = UnixStream::connect(&sock).await {
        return Ok(s);
    }
    // Try spawning sea-phoned if installed beside us or in PATH
    let exe = std::env::current_exe().ok();
    let cand = exe
        .as_ref()
        .and_then(|p| p.parent())
        .map(|d| d.join("sea-phoned"))
        .filter(|p| p.exists())
        .unwrap_or_else(|| PathBuf::from("sea-phoned"));
    let _ = std::process::Command::new(cand)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
    for _ in 0..25 {
        tokio::time::sleep(Duration::from_millis(120)).await;
        if let Ok(s) = UnixStream::connect(&sock).await {
            return Ok(s);
        }
    }
    Err(format!("sea-phoned not reachable at {}", sock.display()))
}

async fn send_cmd(cmd: &LocalCmd) -> Result<LocalResp, String> {
    let mut s = ensure_daemon_running().await?;
    let line = serde_json::to_string(cmd).map_err(|e| e.to_string())?;
    s.write_all(format!("{line}\n").as_bytes())
        .await
        .map_err(|e| e.to_string())?;
    let mut reader = BufReader::new(s);
    let mut resp_line = String::new();
    reader
        .read_line(&mut resp_line)
        .await
        .map_err(|e| e.to_string())?;
    serde_json::from_str(&resp_line).map_err(|e| format!("bad daemon response: {e}"))
}

async fn run_watch() {
    loop {
        match ensure_daemon_running().await {
            Ok(mut s) => {
                let line = serde_json::to_string(&LocalCmd::Watch).unwrap();
                if s.write_all(format!("{line}\n").as_bytes()).await.is_ok() {
                    let mut lines = BufReader::new(s).lines();
                    while let Ok(Some(l)) = lines.next_line().await {
                        use std::io::Write;
                        println!("{l}");
                        let _ = std::io::stdout().flush();
                    }
                }
            }
            Err(_) => {
                // Emit offline empty snapshot so QML stays clean
                println!("{{\"daemon\":\"offline\",\"devices\":[],\"notifications\":[],\"recent_sms\":[],\"transfers\":[]}}");
            }
        }
        tokio::time::sleep(Duration::from_secs(2)).await;
    }
}

async fn run_mock_phone(pair_token: Option<String>) -> Result<(), String> {
    let tmp_dir = std::env::temp_dir().join("sea-phone-mock-client");
    let (meta, certs, key) = load_or_create_identity(&tmp_dir, "Pixel 9 Mock")
        .map_err(|e| format!("identity error: {e}"))?;
    let cfg = build_client_config(certs, key, None).map_err(|e| e.to_string())?;
    let connector = TlsConnector::from(cfg);

    let port: u16 = std::env::var("SEA_PHONE_PORT")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(DEFAULT_PORT);
    let tcp = TcpStream::connect(("127.0.0.1", port))
        .await
        .map_err(|e| format!("connect failed: {e}"))?;
    let domain = ServerName::try_from("localhost").unwrap().to_owned();
    let tls = connector
        .connect(domain, tcp)
        .await
        .map_err(|e| format!("TLS failed: {e}"))?;
    let (mut r, mut w) = tokio::io::split(tls);

    let hello = ControlMsg::Hello {
        device_id: meta.device_id,
        device_name: "Pixel 9 Mock".into(),
        device_type: "phone".into(),
        protocol: PROTOCOL_VERSION,
        pair_token,
        capabilities: vec![
            "notifications".into(),
            "reply".into(),
            "clipboard".into(),
            "mirror".into(),
            "input".into(),
            "files".into(),
            "sms".into(),
            "ring".into(),
        ],
    };
    write_frame(&mut w, Channel::Control, &serde_json::to_vec(&hello).unwrap())
        .await
        .map_err(|e| e.to_string())?;

    // Send initial telemetry & sample notification
    let telem = ControlMsg::Telemetry {
        battery: 84,
        charging: true,
        signal: 4,
        network: "5G".into(),
        screen_w: 540,
        screen_h: 960,
        rotation: 0,
        mirroring: false,
    };
    write_frame(&mut w, Channel::Control, &serde_json::to_vec(&telem).unwrap())
        .await
        .map_err(|e| e.to_string())?;

    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0);
    let notif = ControlMsg::NotifPost {
        id: "mock-1".into(),
        app: "Messages".into(),
        package: "com.google.android.apps.messaging".into(),
        title: "Alex".into(),
        body: "Hey! Testing sea-phone notifications & inline reply.".into(),
        time_ms: now,
        can_reply: true,
        silent: true,
        icon_b64: None,
    };
    write_frame(&mut w, Channel::Control, &serde_json::to_vec(&notif).unwrap())
        .await
        .map_err(|e| e.to_string())?;

    eprintln!("mock-phone connected! Waiting for commands (Ctrl+C to stop)...");

    let (vid_tx, mut vid_rx) = tokio::sync::mpsc::channel::<Vec<u8>>(32);
    let mut mirror_task: Option<tokio::task::JoinHandle<()>> = None;

    loop {
        tokio::select! {
            Some(vpayload) = vid_rx.recv() => {
                if write_frame(&mut w, Channel::Video, &vpayload).await.is_err() {
                    break;
                }
            }
            res = read_frame(&mut r) => {
                let frame = match res {
                    Ok(f) => f,
                    Err(_) => break,
                };
                if frame.channel == Channel::Control {
                    if let Ok(msg) = serde_json::from_slice::<ControlMsg>(&frame.payload) {
                        match msg {
                            ControlMsg::PairAck { accepted, reason, .. } => {
                                eprintln!("mock-phone: PairAck accepted={accepted} reason={reason:?}");
                                if !accepted { return Err("pairing rejected".into()); }
                            }
                            ControlMsg::NotifReply { id, text } => {
                                eprintln!("mock-phone: received inline reply for {id}: {text}");
                                let ack = ControlMsg::NotifReplyResult { id, ok: true, error: None };
                                let _ = write_frame(&mut w, Channel::Control, &serde_json::to_vec(&ack).unwrap()).await;
                            }
                            ControlMsg::Input { event } => {
                                eprintln!("mock-phone: input event: {event:?}");
                            }
                            ControlMsg::MirrorStart { max_dim, fps, .. } => {
                                eprintln!("mock-phone: MirrorStart {max_dim}p @{fps}fps (streaming ffmpeg testsrc H.264)");
                                let st = ControlMsg::MirrorStatus {
                                    active: true, width: 540, height: 960,
                                    codec: "h264".into(), audio: false, error: None,
                                };
                                let _ = write_frame(&mut w, Channel::Control, &serde_json::to_vec(&st).unwrap()).await;
                                if let Some(h) = mirror_task.take() { h.abort(); }
                                let tx = vid_tx.clone();
                                mirror_task = Some(tokio::spawn(async move {
                                    stream_synthetic_h264(tx).await;
                                }));
                            }
                            ControlMsg::MirrorStop => {
                                eprintln!("mock-phone: MirrorStop");
                                if let Some(h) = mirror_task.take() { h.abort(); }
                            }
                            other => eprintln!("mock-phone: recv {other:?}"),
                        }
                    }
                }
            }
        }
    }
    if let Some(h) = mirror_task {
        h.abort();
    }
    Ok(())
}

async fn stream_synthetic_h264(tx: tokio::sync::mpsc::Sender<Vec<u8>>) {
    use tokio::io::AsyncReadExt;
    // Generate real Annex-B H.264 live test pattern via ffmpeg (used only by --mock-phone)
    let mut child = match Command::new("ffmpeg")
        .args([
            "-hide_banner", "-loglevel", "error",
            "-re", "-f", "lavfi", "-i", "testsrc2=size=540x960:rate=30",
            "-c:v", "libx264", "-preset", "ultrafast", "-tune", "zerolatency",
            "-g", "30", "-pix_fmt", "yuv420p", "-f", "h264", "pipe:1",
        ])
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
    {
        Ok(c) => c,
        Err(_) => return,
    };
    if let Some(mut stdout) = child.stdout.take() {
        let mut buf = vec![0u8; 32 * 1024];
        let mut pts: u64 = 0;
        while let Ok(n) = stdout.read(&mut buf).await {
            if n == 0 {
                break;
            }
            let payload = encode_video_payload(pts, VIDEO_FLAG_KEYFRAME, &buf[..n]);
            pts += 33_333;
            if tx.send(payload).await.is_err() {
                break;
            }
        }
    }
    let _ = child.kill().await;
}

#[tokio::main]
async fn main() {
    let args = Args::parse();

    if args.mock_phone {
        if let Err(e) = run_mock_phone(args.pair_token).await {
            eprintln!("error: {e}");
            std::process::exit(1);
        }
        return;
    }

    if args.watch {
        run_watch().await;
        return;
    }

    if args.mirror {
        let exe = std::env::current_exe().ok();
        let viewer = exe
            .as_ref()
            .and_then(|p| p.parent())
            .map(|d| d.join("sea-phone-view"))
            .filter(|p| p.exists())
            .unwrap_or_else(|| PathBuf::from("sea-phone-view"));
        let mut cmd = std::process::Command::new(viewer);
        if !args.device.is_empty() {
            cmd.args(["--device", &args.device]);
        }
        let _ = cmd.stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).spawn();
        return;
    }

    let cmd = if args.status {
        LocalCmd::Status
    } else if args.pair_qr {
        LocalCmd::PairQr
    } else if args.cancel_pair {
        LocalCmd::CancelPair
    } else if let Some(id) = args.unpair {
        LocalCmd::Unpair { device_id: id }
    } else if args.ring {
        LocalCmd::Ring {
            device_id: args.device,
            start: true,
        }
    } else if args.stop_ring {
        LocalCmd::Ring {
            device_id: args.device,
            start: false,
        }
    } else if args.ping {
        LocalCmd::Ping {
            device_id: args.device,
        }
    } else if let (Some(id), Some(text)) = (args.reply_id, args.reply_text) {
        LocalCmd::Reply {
            device_id: args.device,
            notif_id: id,
            text,
        }
    } else if let Some(id) = args.dismiss {
        LocalCmd::Dismiss {
            device_id: args.device,
            notif_id: id,
        }
    } else if args.send_clipboard {
        LocalCmd::SendClipboard {
            device_id: args.device,
            text: args.text,
        }
    } else if args.send_clipboard_image {
        LocalCmd::SendClipboardImage {
            device_id: args.device,
        }
    } else if args.hub_list {
        LocalCmd::HubList {
            device_id: args.device,
        }
    } else if args.hub_refresh {
        LocalCmd::HubRefresh {
            device_id: args.device,
        }
    } else if let Some(path) = args.send_file {
        LocalCmd::SendFile {
            device_id: args.device,
            path: path.to_string_lossy().to_string(),
        }
    } else if let (Some(to), Some(body)) = (args.sms_to, args.sms_body) {
        LocalCmd::SendSms {
            device_id: args.device,
            address: to,
            body,
        }
    } else if let Some(action) = args.call_action {
        LocalCmd::CallAction {
            device_id: args.device,
            action,
        }
    } else if let Some(action) = args.media {
        LocalCmd::Media {
            device_id: args.device,
            action,
        }
    } else if let Some(url) = args.open_url {
        LocalCmd::OpenUrl {
            device_id: args.device,
            url,
        }
    } else if let Some(action) = args.nav {
        LocalCmd::Input {
            device_id: args.device,
            event: InputEvent::Nav { action },
        }
    } else {
        LocalCmd::Status
    };

    match send_cmd(&cmd).await {
        Ok(resp) => {
            if args.pair_qr {
                if let (Some(out), Some(data)) = (args.qr_out, resp.data.as_ref()) {
                    if let Some(uri) = data.get("qr").and_then(|v| v.as_str()) {
                        let _ = std::process::Command::new("qrencode")
                            .args(["-s", "8", "-m", "2", "-o"])
                            .arg(&out)
                            .arg(uri)
                            .status();
                    }
                }
            }
            println!("{}", serde_json::to_string(&resp).unwrap_or_default());
            if !resp.ok {
                std::process::exit(1);
            }
        }
        Err(e) => {
            eprintln!("error: {e}");
            std::process::exit(1);
        }
    }
}
