//! Async git status helper for sea-files 9.0.
//! Runs on a background thread and returns the current branch, dirty count,
//! and per-child emblem state ("M", "A", "?") without blocking directory scans.
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

#[derive(Clone, Debug, Default, PartialEq)]
pub struct RepoState {
    pub root: PathBuf,
    pub branch: String,
    pub dirty_count: usize,
    /// Map from canonical/direct child path in the viewed directory to badge ("M", "A", "?").
    pub badges: HashMap<PathBuf, &'static str>,
}

/// Find the enclosing `.git` directory without spawning a subprocess first.
pub fn find_repo_root(dir: &Path) -> Option<PathBuf> {
    for anc in dir.ancestors() {
        if anc.join(".git").exists() {
            return Some(anc.to_path_buf());
        }
    }
    None
}

/// Inspect git state for `dir`. Safe to call on a worker thread.
pub fn probe(dir: &Path) -> Option<RepoState> {
    let root = find_repo_root(dir)?;
    let out = Command::new("git")
        .args(["-C", &root.to_string_lossy(), "status", "--porcelain=v1", "-b", "--untracked-files=normal"])
        .stdin(Stdio::null())
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&out.stdout);
    Some(parse_porcelain(&root, dir, &text))
}

pub fn parse_porcelain(root: &Path, dir: &Path, text: &str) -> RepoState {
    let mut state = RepoState {
        root: root.to_path_buf(),
        branch: String::new(),
        dirty_count: 0,
        badges: HashMap::new(),
    };
    let rel_dir = dir.strip_prefix(root).ok().unwrap_or_else(|| Path::new(""));
    for line in text.lines() {
        if let Some(rest) = line.strip_prefix("## ") {
            // Examples: "main...origin/main [ahead 1]", "No commits yet on main", "HEAD (no branch)"
            let b = rest.strip_prefix("No commits yet on ").unwrap_or(rest);
            let b = b.split("...").next().unwrap_or(b);
            let b = b.split(" [").next().unwrap_or(b).trim();
            state.branch = b.to_string();
            continue;
        }
        if line.len() < 4 {
            continue;
        }
        let xy = &line[..2];
        let raw_path = line[3..].trim();
        let rel_path_str = raw_path
            .rsplit(" -> ")
            .next()
            .unwrap_or(raw_path)
            .trim_matches('"')
            .trim_end_matches('/');
        state.dirty_count += 1;

        let badge: &'static str = if xy == "??" {
            "?"
        } else if xy.contains('A') {
            "A"
        } else {
            "M"
        };

        let rel_file = Path::new(rel_path_str);
        if let Ok(sub) = rel_file.strip_prefix(rel_dir) {
            if let Some(first) = sub.components().next() {
                let child = dir.join(first.as_os_str());
                // Prefer "M" over "A" over "?" if a folder contains mixed changes.
                let entry = state.badges.entry(child).or_insert(badge);
                if badge == "M" || (*entry == "?" && badge == "A") {
                    *entry = badge;
                }
            }
        }
    }
    state
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_branch_and_nested_folder_badges() {
        let root = Path::new("/repo");
        let dir = Path::new("/repo");
        let sample = "## main...origin/main [ahead 2]\n M src/main.rs\nA  README.md\n?? scratch/tmp.txt\n";
        let st = parse_porcelain(root, dir, sample);
        assert_eq!(st.branch, "main");
        assert_eq!(st.dirty_count, 3);
        assert_eq!(st.badges.get(Path::new("/repo/src")), Some(&"M"));
        assert_eq!(st.badges.get(Path::new("/repo/README.md")), Some(&"A"));
        assert_eq!(st.badges.get(Path::new("/repo/scratch")), Some(&"?"));
    }
}
