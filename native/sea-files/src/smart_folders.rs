//! Smart Virtual Folders for sea-files 9.0.
//! Live saved filters pinned in the sidebar (Screenshots 7d, Large >50 MB, Documents, Recent Downloads).
use crate::core::{self, Entry};
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

const PREFIX: &str = "/.sea-smart/";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SmartKind {
    Screenshots,
    LargeFiles,
    Documents,
    DownloadsRecent,
}

impl SmartKind {
    pub const ALL: &'static [SmartKind] = &[
        SmartKind::Screenshots,
        SmartKind::LargeFiles,
        SmartKind::Documents,
        SmartKind::DownloadsRecent,
    ];

    pub fn slug(self) -> &'static str {
        match self {
            SmartKind::Screenshots => "screenshots",
            SmartKind::LargeFiles => "large",
            SmartKind::Documents => "documents",
            SmartKind::DownloadsRecent => "downloads-recent",
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            SmartKind::Screenshots => "Screenshots (7d)",
            SmartKind::LargeFiles => "Large Files (>50 MB)",
            SmartKind::Documents => "Documents & PDFs",
            SmartKind::DownloadsRecent => "Downloads (7d)",
        }
    }

    pub fn glyph(self) -> &'static str {
        match self {
            SmartKind::Screenshots => "screenshot_monitor",
            SmartKind::LargeFiles => "data_usage",
            SmartKind::Documents => "description",
            SmartKind::DownloadsRecent => "download",
        }
    }

    pub fn path(self) -> PathBuf {
        PathBuf::from(format!("{PREFIX}{}", self.slug()))
    }

    pub fn from_path(p: &Path) -> Option<Self> {
        let s = p.to_str()?;
        let rest = s.strip_prefix(PREFIX)?;
        Self::ALL.iter().copied().find(|k| k.slug() == rest)
    }
}

pub fn is_view(p: &Path) -> bool {
    SmartKind::from_path(p).is_some()
}

pub fn title(p: &Path) -> Option<&'static str> {
    SmartKind::from_path(p).map(SmartKind::label)
}

fn now_unix() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

fn should_skip_dir(name: &str) -> bool {
    matches!(
        name,
        ".git" | ".cache" | "node_modules" | "target" | ".cargo" | ".rustup" | "Steam" | ".venv" | "__pycache__"
    )
}

fn walk_collect(
    dir: &Path,
    depth: usize,
    max_depth: usize,
    limit: usize,
    out: &mut Vec<Entry>,
    pred: &dyn Fn(&str, &fs::Metadata) -> bool,
) {
    if out.len() >= limit || depth > max_depth {
        return;
    }
    let Ok(rd) = fs::read_dir(dir) else { return };
    for item in rd.flatten() {
        if out.len() >= limit {
            return;
        }
        let name = item.file_name().to_string_lossy().into_owned();
        if name.starts_with('.') {
            continue;
        }
        let path = item.path();
        let Ok(meta) = fs::symlink_metadata(&path) else { continue };
        if meta.file_type().is_symlink() {
            continue;
        }
        if meta.is_dir() {
            if !should_skip_dir(&name) && depth < max_depth {
                walk_collect(&path, depth + 1, max_depth, limit, out, pred);
            }
            continue;
        }
        if pred(&name, &meta) {
            out.push(Entry {
                name,
                path,
                is_dir: false,
                size: meta.len(),
                mtime: meta.mtime(),
            });
        }
    }
}

pub fn entries(kind: SmartKind, home: &Path) -> Vec<Entry> {
    let mut out = Vec::new();
    let week_ago = now_unix() - 7 * 86_400;
    match kind {
        SmartKind::Screenshots => {
            let roots = [home.join("Pictures/Screenshots"), home.join("Pictures")];
            for r in roots {
                if r.is_dir() {
                    walk_collect(&r, 0, 2, 180, &mut out, &|name, meta| {
                        let lo = name.to_ascii_lowercase();
                        let img = lo.ends_with(".png")
                            || lo.ends_with(".jpg")
                            || lo.ends_with(".jpeg")
                            || lo.ends_with(".webp");
                        img && meta.mtime() >= week_ago
                    });
                }
            }
            out.sort_by(|a, b| b.mtime.cmp(&a.mtime));
        }
        SmartKind::LargeFiles => {
            const FIFTY_MB: u64 = 50 * 1024 * 1024;
            walk_collect(home, 0, 4, 200, &mut out, &|_name, meta| {
                meta.len() >= FIFTY_MB
            });
            out.sort_by(|a, b| b.size.cmp(&a.size));
        }
        SmartKind::Documents => {
            for sub in ["Documents", "Downloads", "Desktop"] {
                let r = home.join(sub);
                if r.is_dir() {
                    walk_collect(&r, 0, 3, 220, &mut out, &|name, _meta| {
                        let lo = name.to_ascii_lowercase();
                        [".pdf", ".docx", ".doc", ".md", ".txt", ".odt", ".xlsx", ".csv", ".pptx"]
                            .iter()
                            .any(|e| lo.ends_with(e))
                    });
                }
            }
            out.sort_by(|a, b| b.mtime.cmp(&a.mtime).then_with(|| core::natural_cmp(&a.name, &b.name)));
        }
        SmartKind::DownloadsRecent => {
            let r = home.join("Downloads");
            if r.is_dir() {
                walk_collect(&r, 0, 2, 180, &mut out, &|_name, meta| {
                    meta.mtime() >= week_ago
                });
            }
            out.sort_by(|a, b| b.mtime.cmp(&a.mtime));
        }
    }
    // Deduplicate paths (e.g. Pictures/Screenshots vs Pictures)
    let mut seen = std::collections::HashSet::new();
    out.retain(|e| seen.insert(e.path.clone()));
    out
}

/// Quick filter kind pills for the Dolphin-style Ctrl+I filter strip.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FilterKind {
    All,
    Folders,
    Images,
    Media,
    Code,
    Docs,
    Archives,
}

impl FilterKind {
    pub const ALL: &'static [(FilterKind, &'static str)] = &[
        (FilterKind::All, "All"),
        (FilterKind::Folders, "Folders"),
        (FilterKind::Images, "Images"),
        (FilterKind::Media, "Media"),
        (FilterKind::Code, "Code"),
        (FilterKind::Docs, "Docs"),
        (FilterKind::Archives, "Archives"),
    ];

    pub fn matches(self, e: &Entry) -> bool {
        if self == FilterKind::All {
            return true;
        }
        if self == FilterKind::Folders {
            return e.is_dir;
        }
        if e.is_dir {
            return false;
        }
        let lo = e.name.to_ascii_lowercase();
        let has = |exts: &[&str]| exts.iter().any(|x| lo.ends_with(x));
        match self {
            FilterKind::Images => has(&[".png", ".jpg", ".jpeg", ".webp", ".gif", ".svg", ".bmp", ".avif", ".heic"]),
            FilterKind::Media => has(&[".mp4", ".mkv", ".webm", ".mov", ".mp3", ".flac", ".ogg", ".wav", ".opus", ".m4a"]),
            FilterKind::Code => has(&[".rs", ".py", ".qml", ".js", ".ts", ".tsx", ".c", ".cpp", ".h", ".go", ".lua", ".sh", ".json", ".toml", ".yaml", ".yml", ".html", ".css", ".kt", ".java"]),
            FilterKind::Docs => has(&[".pdf", ".md", ".txt", ".docx", ".doc", ".odt", ".xlsx", ".csv", ".pptx", ".epub"]),
            FilterKind::Archives => has(&[".zip", ".7z", ".rar", ".tar", ".gz", ".tgz", ".xz", ".txz", ".zst", ".tzst", ".bz2"]),
            FilterKind::All | FilterKind::Folders => true,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn smart_kind_roundtrips_path() {
        for k in SmartKind::ALL {
            assert_eq!(SmartKind::from_path(&k.path()), Some(*k));
            assert!(is_view(&k.path()));
        }
    }

    #[test]
    fn filter_kind_matches_extensions() {
        let rust = Entry { name: "main.rs".into(), path: PathBuf::from("/a/main.rs"), is_dir: false, size: 10, mtime: 0 };
        let pic = Entry { name: "photo.WEBP".into(), path: PathBuf::from("/a/photo.WEBP"), is_dir: false, size: 10, mtime: 0 };
        let dir = Entry { name: "src".into(), path: PathBuf::from("/a/src"), is_dir: true, size: 0, mtime: 0 };
        assert!(FilterKind::Code.matches(&rust));
        assert!(!FilterKind::Images.matches(&rust));
        assert!(FilterKind::Images.matches(&pic));
        assert!(FilterKind::Folders.matches(&dir));
        assert!(!FilterKind::Code.matches(&dir));
    }
}
