//! Per-folder view mode memory (grid/list) and custom folder tint badges.
use serde_json::{Map, Value, json};
use std::cell::RefCell;
use std::fs;
use std::path::{Path, PathBuf};

const MAX_ENTRIES: usize = 200;

pub const TINTS: &[(&str, &str, &str)] = &[
    ("default", "Default", ""),
    ("accent", "Accent", "#535a92"),
    ("ocean", "Ocean", "#2b7fff"),
    ("emerald", "Emerald", "#22c55e"),
    ("amber", "Amber", "#f59e0b"),
    ("rose", "Rose", "#f43f5e"),
    ("violet", "Violet", "#8b5cf6"),
];

thread_local! {
    static STATE: RefCell<Option<Value>> = const { RefCell::new(None) };
}

fn path() -> PathBuf {
    let home = std::env::var("HOME").unwrap_or_default();
    PathBuf::from(home).join(".config/sea-shell/files-folder-prefs.json")
}

fn load_state() -> Value {
    fs::read_to_string(path())
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
        .filter(|v: &Value| v.is_object())
        .unwrap_or_else(|| json!({ "views": {}, "tints": {} }))
}

fn with_state<R>(f: impl FnOnce(&mut Value) -> R) -> R {
    STATE.with(|cell| {
        let mut borrow = cell.borrow_mut();
        if borrow.is_none() {
            *borrow = Some(load_state());
        }
        f(borrow.as_mut().unwrap())
    })
}

fn save(v: &Value) {
    let p = path();
    if let Some(parent) = p.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if let Ok(text) = serde_json::to_string_pretty(v) {
        let _ = fs::write(&p, text);
    }
}

fn trim_map(m: &mut Map<String, Value>) {
    while m.len() > MAX_ENTRIES {
        if let Some(k) = m.keys().next().cloned() {
            m.remove(&k);
        } else {
            break;
        }
    }
}

pub fn get_tint(dir: &Path) -> Option<String> {
    let key = dir.to_string_lossy().to_string();
    with_state(|v| v.get("tints")?.get(&key)?.as_str().map(str::to_string))
}

pub fn set_tint(dir: &Path, tint: &str) {
    let key = dir.to_string_lossy().to_string();
    with_state(|v| {
        if !v.get("tints").is_some_and(Value::is_object) {
            v["tints"] = json!({});
        }
        if let Some(m) = v.get_mut("tints").and_then(Value::as_object_mut) {
            if tint == "default" || tint.is_empty() {
                m.remove(&key);
            } else {
                m.insert(key, json!(tint));
                trim_map(m);
            }
        }
        save(v);
    });
}

#[cfg(test)]
pub fn tint_hex(name: &str) -> Option<&'static str> {
    TINTS.iter().find(|(k, _, _)| *k == name).and_then(|(_, _, h)| if h.is_empty() { None } else { Some(*h) })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tint_lookup_handles_default_and_named() {
        assert_eq!(tint_hex("default"), None);
        assert_eq!(tint_hex("ocean"), Some("#2b7fff"));
        assert_eq!(tint_hex("emerald"), Some("#22c55e"));
    }
}
