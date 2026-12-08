use sea_guard::{
    GuardRequest, GuardResponse, hash_master_key, parse_hm, resolve_client_socket,
};
use std::collections::BTreeMap;
use std::env;
use std::process::ExitCode;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::UnixStream;

async fn send_req(req: &GuardRequest) -> Result<GuardResponse, String> {
    let sock = resolve_client_socket();
    let stream = UnixStream::connect(&sock)
        .await
        .map_err(|e| format!("cannot connect to {}: {e}", sock.display()))?;
    let (read_half, mut write_half) = stream.into_split();
    let mut payload = serde_json::to_string(req).map_err(|e| e.to_string())?;
    payload.push('\n');
    write_half
        .write_all(payload.as_bytes())
        .await
        .map_err(|e| e.to_string())?;

    let mut reader = BufReader::new(read_half);
    let mut line = String::new();
    reader
        .read_line(&mut line)
        .await
        .map_err(|e| e.to_string())?;
    serde_json::from_str::<GuardResponse>(line.trim()).map_err(|e| e.to_string())
}

fn usage() {
    eprintln!(
        "Usage: sea-guard-ctl <command> [args]\n\
         Commands:\n\
         \tstatus                                 Show status & policy JSON\n\
         \tadd-domain <domain>                    Add a blocked domain (ratchet-safe)\n\
         \tadd-app <hypr-class>                   Add a blocked desktop app\n\
         \tadd-android <pkg>                      Add a blocked Android package\n\
         \tset-limit <minutes> [--key <key>]      Set shared daily limit in minutes\n\
         \tset-curfew <HH:MM> <HH:MM> [--key <k>] Set night curfew window\n\
         \tsync-usage <day> <dev=secs>...         Merge usage counters\n\
         \tredeem <reward_id>                     Redeem a Tide Pearl reward\n\
         \tadd-reward <cost> <title...>           Add a custom real-life treat\n\
         \tpin-reward <reward_id>                 Pin a treat to the Treat Jar\n\
         \tpeek                                   Use a 5-minute Info Peek\n\
         \tturn-away                              Claim +2 Pearls for skipping an impulse scroll\n\
         \tmicro-win                              Claim +3 Pearls for closing on your own timer\n\
         \tfocus-complete [mins]                  Claim Focus session Pearls (default 25m)\n\
         \thash-key <master-key>                  Compute PBKDF2 hash locally\n\
         \tprovision-hash <pbkdf2-hash>           Set initial master key hash\n\
         \tverify-key <master-key>                Check master key against daemon"
    );
}

#[tokio::main]
async fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.is_empty() {
        usage();
        return ExitCode::from(2);
    }

    let key_flag = args
        .iter()
        .position(|a| a == "--key")
        .and_then(|i| args.get(i + 1))
        .cloned();

    let res: Result<GuardResponse, String> = match args[0].as_str() {
        "status" => send_req(&GuardRequest::Status).await,
        "hash-key" => {
            if args.len() < 2 {
                eprintln!("missing master key");
                return ExitCode::from(2);
            }
            println!("{}", hash_master_key(&args[1]));
            return ExitCode::SUCCESS;
        }
        "provision-hash" => {
            if args.len() < 2 {
                eprintln!("missing hash");
                return ExitCode::from(2);
            }
            send_req(&GuardRequest::ProvisionMasterKey {
                master_key_hash: args[1].clone(),
            })
            .await
        }
        "verify-key" => {
            if args.len() < 2 {
                eprintln!("missing master key");
                return ExitCode::from(2);
            }
            send_req(&GuardRequest::VerifyKey {
                master_key: args[1].clone(),
            })
            .await
        }
        "add-domain" | "add-app" | "add-android" => {
            if args.len() < 2 {
                eprintln!("missing target");
                return ExitCode::from(2);
            }
            match send_req(&GuardRequest::GetPolicy).await {
                Ok(r) if r.ok => {
                    let mut p = r.policy.unwrap();
                    match args[0].as_str() {
                        "add-domain" => p.domains.push(args[1].clone()),
                        "add-app" => p.desktop_apps.push(args[1].clone()),
                        "add-android" => p.android_packages.push(args[1].clone()),
                        _ => {}
                    }
                    send_req(&GuardRequest::UpdatePolicy {
                        policy: p,
                        master_key: key_flag,
                    })
                    .await
                }
                other => other,
            }
        }
        "set-limit" => {
            let mins: u64 = args
                .get(1)
                .and_then(|s| s.parse().ok())
                .unwrap_or(60);
            match send_req(&GuardRequest::GetPolicy).await {
                Ok(r) if r.ok => {
                    let mut p = r.policy.unwrap();
                    p.daily_limit_secs = mins * 60;
                    send_req(&GuardRequest::UpdatePolicy {
                        policy: p,
                        master_key: key_flag,
                    })
                    .await
                }
                other => other,
            }
        }
        "set-curfew" => {
            let Some(start) = args.get(1).and_then(|s| parse_hm(s)) else {
                eprintln!("invalid start HH:MM");
                return ExitCode::from(2);
            };
            let Some(end) = args.get(2).and_then(|s| parse_hm(s)) else {
                eprintln!("invalid end HH:MM");
                return ExitCode::from(2);
            };
            match send_req(&GuardRequest::GetPolicy).await {
                Ok(r) if r.ok => {
                    let mut p = r.policy.unwrap();
                    p.curfew_start_min = start;
                    p.curfew_end_min = end;
                    send_req(&GuardRequest::UpdatePolicy {
                        policy: p,
                        master_key: key_flag,
                    })
                    .await
                }
                other => other,
            }
        }
        "sync-usage" => {
            if args.len() < 3 {
                eprintln!("usage: sync-usage <YYYY-MM-DD> <dev=secs>...");
                return ExitCode::from(2);
            }
            let day = args[1].clone();
            let mut devices = BTreeMap::new();
            for kv in &args[2..] {
                if let Some((k, v)) = kv.split_once('=') {
                    if let Ok(secs) = v.parse::<u64>() {
                        devices.insert(k.to_string(), secs);
                    }
                }
            }
            send_req(&GuardRequest::SyncUsage { day, devices }).await
        }
        "redeem" => {
            if args.len() < 2 {
                eprintln!("usage: redeem <reward_id>");
                return ExitCode::from(2);
            }
            send_req(&GuardRequest::RedeemReward {
                reward_id: args[1].clone(),
            })
            .await
        }
        "add-reward" => {
            if args.len() < 3 {
                eprintln!("usage: add-reward <cost_pearls> <title...>");
                return ExitCode::from(2);
            }
            let cost = args[1].parse::<u64>().unwrap_or(0);
            let title = args[2..].join(" ");
            send_req(&GuardRequest::AddCustomReward {
                title,
                cost_pearls: cost,
            })
            .await
        }
        "peek" => send_req(&GuardRequest::InfoPeek).await,
        "turn-away" => send_req(&GuardRequest::TurnAway).await,
        "micro-win" => send_req(&GuardRequest::MicroTimerWin).await,
        "focus-complete" => {
            let mins: u32 = args.get(1).and_then(|s| s.parse().ok()).unwrap_or(25);
            send_req(&GuardRequest::FocusComplete { mins }).await
        }
        "pin-reward" => {
            if args.len() < 2 {
                eprintln!("usage: pin-reward <reward_id>");
                return ExitCode::from(2);
            }
            send_req(&GuardRequest::PinReward {
                reward_id: args[1].clone(),
            })
            .await
        }
        "set-policy-json" => {
            if args.len() < 2 {
                eprintln!("usage: set-policy-json <file> [--key <key>]");
                return ExitCode::from(2);
            }
            let raw = match std::fs::read_to_string(&args[1]) {
                Ok(s) => s,
                Err(e) => {
                    eprintln!("cannot read {}: {e}", args[1]);
                    return ExitCode::from(1);
                }
            };
            match serde_json::from_str::<sea_guard::GuardPolicy>(&raw) {
                Ok(p) => {
                    send_req(&GuardRequest::UpdatePolicy {
                        policy: p,
                        master_key: key_flag,
                    })
                    .await
                }
                Err(e) => Err(format!("invalid policy json: {e}")),
            }
        }
        _ => {
            usage();
            return ExitCode::from(2);
        }
    };

    match res {
        Ok(r) => {
            println!(
                "{}",
                serde_json::to_string_pretty(&r).unwrap_or_else(|_| "{}".into())
            );
            if r.ok {
                ExitCode::SUCCESS
            } else {
                ExitCode::from(1)
            }
        }
        Err(e) => {
            eprintln!("error: {e}");
            ExitCode::from(1)
        }
    }
}
