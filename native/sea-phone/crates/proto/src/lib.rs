pub mod frame;
pub mod msg;
pub mod tls;

pub const DEFAULT_PORT: u16 = 17160;
pub const PROTOCOL_VERSION: u32 = 1;

pub fn config_dir() -> std::path::PathBuf {
    let home = std::env::var_os("HOME")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(|| std::path::PathBuf::from("/tmp"));
    home.join(".config").join("sea-shell").join("phone")
}

pub fn runtime_dir() -> std::path::PathBuf {
    if let Some(d) = std::env::var_os("XDG_RUNTIME_DIR") {
        let p = std::path::PathBuf::from(d);
        if p.is_dir() {
            return p;
        }
    }
    std::path::PathBuf::from("/tmp")
}

pub fn control_socket_path() -> std::path::PathBuf {
    runtime_dir().join("sea-phone.sock")
}

pub fn media_socket_path() -> std::path::PathBuf {
    runtime_dir().join("sea-phone-media.sock")
}

pub fn downloads_dir() -> std::path::PathBuf {
    let home = std::env::var_os("HOME")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(|| std::path::PathBuf::from("/tmp"));
    home.join("Downloads").join("sea-phone")
}

pub fn icons_cache_dir() -> std::path::PathBuf {
    runtime_dir().join("sea-phone-icons")
}
