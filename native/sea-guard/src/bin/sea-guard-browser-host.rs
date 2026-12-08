use sea_guard::{GuardRequest, GuardResponse, resolve_client_socket};
use std::io::{self, Read, Write};
use std::os::unix::net::UnixStream;

fn read_native_msg() -> io::Result<Option<Vec<u8>>> {
    let mut len_buf = [0u8; 4];
    let mut stdin = io::stdin().lock();
    match stdin.read_exact(&mut len_buf) {
        Ok(()) => {}
        Err(e) if e.kind() == io::ErrorKind::UnexpectedEof => return Ok(None),
        Err(e) => return Err(e),
    }
    let len = u32::from_le_bytes(len_buf) as usize;
    if len > 1024 * 1024 {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "message too large"));
    }
    let mut buf = vec![0u8; len];
    stdin.read_exact(&mut buf)?;
    Ok(Some(buf))
}

fn write_native_msg(data: &[u8]) -> io::Result<()> {
    let mut stdout = io::stdout().lock();
    let len = (data.len() as u32).to_le_bytes();
    stdout.write_all(&len)?;
    stdout.write_all(data)?;
    stdout.flush()
}

fn forward_to_daemon(raw_json: &[u8]) -> GuardResponse {
    let req: GuardRequest = match serde_json::from_slice(raw_json) {
        Ok(r) => r,
        Err(e) => return GuardResponse::err(format!("bad json: {e}")),
    };
    let sock = resolve_client_socket();
    let Ok(mut stream) = UnixStream::connect(&sock) else {
        return GuardResponse::err("sea-guardd not running");
    };
    let mut line = serde_json::to_string(&req).unwrap_or_default();
    line.push('\n');
    if stream.write_all(line.as_bytes()).is_err() {
        return GuardResponse::err("write failed");
    }
    let mut reader = io::BufReader::new(stream);
    let mut resp_line = String::new();
    use io::BufRead;
    if reader.read_line(&mut resp_line).is_err() {
        return GuardResponse::err("read failed");
    }
    serde_json::from_str(resp_line.trim()).unwrap_or_else(|e| GuardResponse::err(e.to_string()))
}

fn main() {
    while let Ok(Some(msg)) = read_native_msg() {
        let resp = forward_to_daemon(&msg);
        if let Ok(bytes) = serde_json::to_vec(&resp) {
            if write_native_msg(&bytes).is_err() {
                break;
            }
        }
    }
}
