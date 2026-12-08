use sea_link::{LocalRequest, LocalResponse, socket_path};
use std::env;
use std::process::ExitCode;
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::UnixStream;

async fn send_once(req: &LocalRequest) -> Result<LocalResponse, String> {
    let sock = socket_path();
    let stream = tokio::time::timeout(Duration::from_secs(2), UnixStream::connect(&sock))
        .await
        .map_err(|_| "sea-linkd connect timeout".to_string())?
        .map_err(|e| format!("sea-linkd not running ({e})"))?;
    let (r, mut w) = stream.into_split();
    let mut payload = serde_json::to_string(req).map_err(|e| e.to_string())?;
    payload.push('\n');
    w.write_all(payload.as_bytes())
        .await
        .map_err(|e| e.to_string())?;

    let mut reader = BufReader::new(r);
    let mut line = String::new();
    tokio::time::timeout(Duration::from_secs(10), reader.read_line(&mut line))
        .await
        .map_err(|_| "sea-linkd read timeout".to_string())?
        .map_err(|e| e.to_string())?;
    serde_json::from_str::<LocalResponse>(line.trim()).map_err(|e| e.to_string())
}

async fn watch_stream() -> Result<(), String> {
    let sock = socket_path();
    let stream = UnixStream::connect(&sock)
        .await
        .map_err(|e| format!("sea-linkd not running ({e})"))?;
    let (r, mut w) = stream.into_split();
    let mut payload = serde_json::to_string(&LocalRequest::Watch).unwrap();
    payload.push('\n');
    w.write_all(payload.as_bytes())
        .await
        .map_err(|e| e.to_string())?;

    let mut reader = BufReader::new(r);
    let mut line = String::new();
    while let Ok(n) = reader.read_line(&mut line).await {
        if n == 0 {
            break;
        }
        print!("{line}");
        line.clear();
    }
    Ok(())
}

#[tokio::main]
async fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.is_empty() {
        eprintln!(
            "Usage: sea-link-ctl <status|watch|pair-start|pair-cancel|cast|stop-cast|ring|clip|open-url|pc-action|unpair>"
        );
        return ExitCode::from(2);
    }

    if args[0] == "watch" {
        return match watch_stream().await {
            Ok(()) => ExitCode::SUCCESS,
            Err(e) => {
                eprintln!("{{\"daemon\":\"offline\",\"error\":{:?}}}", e);
                ExitCode::from(1)
            }
        };
    }

    let req = match args[0].as_str() {
        "status" => LocalRequest::Status,
        "pair-start" => LocalRequest::PairStart,
        "pair-cancel" => LocalRequest::PairCancel,
        "ring" => LocalRequest::Ring {
            device_id: args.get(1).cloned().unwrap_or_else(|| "*".into()),
            start: args.get(2).map(|s| s != "stop").unwrap_or(true),
        },
        "clip" => LocalRequest::SendClipboard {
            device_id: args.get(1).cloned().unwrap_or_else(|| "*".into()),
            text: args.get(2).cloned().unwrap_or_default(),
        },
        "open-url" => LocalRequest::OpenUrl {
            device_id: args.get(1).cloned().unwrap_or_else(|| "*".into()),
            url: args.get(2).cloned().unwrap_or_default(),
        },
        "cast" => LocalRequest::StartCast {
            device_id: args.get(1).cloned().unwrap_or_else(|| "*".into()),
            max_dim: args.get(2).and_then(|s| s.parse().ok()).unwrap_or(1280),
            fps: args.get(3).and_then(|s| s.parse().ok()).unwrap_or(60),
            bitrate_kbps: args.get(4).and_then(|s| s.parse().ok()).unwrap_or(8000),
            hevc: args.iter().any(|a| a == "--hevc"),
            audio: args.iter().any(|a| a == "--audio"),
        },
        "stop-cast" => LocalRequest::StopCast {
            device_id: args.get(1).cloned().unwrap_or_else(|| "*".into()),
        },
        "pc-action" => LocalRequest::PcAction {
            action: args.get(1).cloned().unwrap_or_default(),
        },
        "unpair" => LocalRequest::Unpair {
            device_id: args.get(1).cloned().unwrap_or_default(),
        },
        "push-apk-usb" => LocalRequest::PushApkUsb,
        "serve-apk-ota" => LocalRequest::ServeApkOta {
            push_to_phones: args.iter().any(|a| a == "--push"),
        },
        other => {
            eprintln!("unknown command: {other}");
            return ExitCode::from(2);
        }
    };

    match send_once(&req).await {
        Ok(resp) => {
            println!("{}", serde_json::to_string_pretty(&resp).unwrap_or_default());
            if resp.ok {
                ExitCode::SUCCESS
            } else {
                ExitCode::from(1)
            }
        }
        Err(e) => {
            println!(
                "{}",
                serde_json::to_string(&LocalResponse::err(e)).unwrap_or_default()
            );
            ExitCode::from(1)
        }
    }
}
