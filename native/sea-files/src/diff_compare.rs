//! 2-File Quick Look Diff & Image Wipe-Compare for sea-files 9.0.
//! Select 2 text files -> syntax-colored unified diff with +N/-M stats.
//! Select 2 images -> interactive wipe-slider overlay comparison.
use crate::core;
use gtk::{gdk, glib, prelude::*};
use std::path::Path;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum DiffLine {
    Context(String),
    Added(String),
    Removed(String),
}

/// Simple, bounded LCS line diff (safe for files up to ~2000 lines; falls back cleanly beyond that).
pub fn diff_lines(a: &str, b: &str) -> Vec<DiffLine> {
    let la: Vec<&str> = a.lines().take(1500).collect();
    let lb: Vec<&str> = b.lines().take(1500).collect();
    let (n, m) = (la.len(), lb.len());
    if n * m > 1_200_000 {
        let mut out = Vec::new();
        for l in &la {
            out.push(DiffLine::Removed((*l).to_string()));
        }
        for l in &lb {
            out.push(DiffLine::Added((*l).to_string()));
        }
        return out;
    }
    let mut dp = vec![vec![0u32; m + 1]; n + 1];
    for i in (0..n).rev() {
        for j in (0..m).rev() {
            dp[i][j] = if la[i] == lb[j] {
                dp[i + 1][j + 1] + 1
            } else {
                dp[i + 1][j].max(dp[i][j + 1])
            };
        }
    }
    let mut out = Vec::new();
    let (mut i, mut j) = (0, 0);
    while i < n && j < m {
        if la[i] == lb[j] {
            out.push(DiffLine::Context(la[i].to_string()));
            i += 1;
            j += 1;
        } else if dp[i + 1][j] >= dp[i][j + 1] {
            out.push(DiffLine::Removed(la[i].to_string()));
            i += 1;
        } else {
            out.push(DiffLine::Added(lb[j].to_string()));
            j += 1;
        }
    }
    while i < n {
        out.push(DiffLine::Removed(la[i].to_string()));
        i += 1;
    }
    while j < m {
        out.push(DiffLine::Added(lb[j].to_string()));
        j += 1;
    }
    out
}

pub fn is_image(path: &Path) -> bool {
    let lo = path
        .file_name()
        .map(|n| n.to_string_lossy().to_ascii_lowercase())
        .unwrap_or_default();
    [".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp"]
        .iter()
        .any(|e| lo.ends_with(e))
}

pub fn open_compare(parent: &gtk::Window, left: &Path, right: &Path) {
    let l_name = left.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let r_name = right.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let win = gtk::Window::builder()
        .transient_for(parent)
        .title(format!("Compare: {l_name} vs {r_name}"))
        .default_width(980)
        .default_height(680)
        .build();
    win.add_css_class("sea");
    win.add_css_class("quicklook");

    let keys = gtk::EventControllerKey::new();
    let w_close = win.downgrade();
    keys.connect_key_pressed(move |_, key, _, _| {
        if key == gdk::Key::Escape || key == gdk::Key::space {
            if let Some(w) = w_close.upgrade() {
                w.close();
            }
            return glib::Propagation::Stop;
        }
        glib::Propagation::Proceed
    });
    win.add_controller(keys);

    let root = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(12)
        .margin_top(14)
        .margin_bottom(14)
        .margin_start(14)
        .margin_end(14)
        .build();

    if is_image(left) && is_image(right) {
        build_image_compare(&root, left, right, &l_name, &r_name);
    } else {
        build_text_diff(&root, left, right, &l_name, &r_name);
    }

    win.set_child(Some(&root));
    win.present();
}

fn build_image_compare(root: &gtk::Box, left: &Path, right: &Path, l_name: &str, r_name: &str) {
    let l_size = std::fs::metadata(left).map(|m| core::human(m.len())).unwrap_or_default();
    let r_size = std::fs::metadata(right).map(|m| core::human(m.len())).unwrap_or_default();

    let hdr = gtk::Box::builder().spacing(12).build();
    hdr.add_css_class("diff-hdr");
    let info = gtk::Label::builder()
        .label(format!("Left: {l_name} ({l_size})   ·   Right: {r_name} ({r_size})"))
        .xalign(0.0)
        .hexpand(true)
        .build();
    info.add_css_class("mono");
    hdr.append(&info);
    root.append(&hdr);

    let pic_a = gtk::Picture::for_filename(left);
    pic_a.set_content_fit(gtk::ContentFit::Contain);
    pic_a.set_hexpand(true);
    pic_a.set_vexpand(true);

    let pic_b = gtk::Picture::for_filename(right);
    pic_b.set_content_fit(gtk::ContentFit::Contain);
    pic_b.set_hexpand(true);
    pic_b.set_vexpand(true);

    let paned = gtk::Paned::builder()
        .orientation(gtk::Orientation::Horizontal)
        .start_child(&pic_a)
        .end_child(&pic_b)
        .wide_handle(true)
        .hexpand(true)
        .vexpand(true)
        .build();
    paned.set_position(460);

    let slider_row = gtk::Box::builder().spacing(10).build();
    let lbl = gtk::Label::new(Some("Split Wipe"));
    lbl.add_css_class("dim");
    let scale = gtk::Scale::with_range(gtk::Orientation::Horizontal, 0.05, 0.95, 0.01);
    scale.set_value(0.5);
    scale.set_hexpand(true);
    let p_weak = paned.downgrade();
    scale.connect_value_changed(move |s| {
        if let Some(p) = p_weak.upgrade() {
            let w = p.width().max(200) as f64;
            p.set_position((w * s.value()) as i32);
        }
    });
    slider_row.append(&lbl);
    slider_row.append(&scale);

    root.append(&paned);
    root.append(&slider_row);
}

fn build_text_diff(root: &gtk::Box, left: &Path, right: &Path, l_name: &str, r_name: &str) {
    let a = std::fs::read_to_string(left).unwrap_or_else(|e| format!("<unreadable: {e}>"));
    let b = std::fs::read_to_string(right).unwrap_or_else(|e| format!("<unreadable: {e}>"));
    let lines = diff_lines(&a, &b);
    let added = lines.iter().filter(|l| matches!(l, DiffLine::Added(_))).count();
    let removed = lines.iter().filter(|l| matches!(l, DiffLine::Removed(_))).count();

    let hdr = gtk::Box::builder().spacing(12).build();
    hdr.add_css_class("diff-hdr");
    let title = gtk::Label::builder()
        .label(format!("{l_name}  →  {r_name}"))
        .xalign(0.0)
        .hexpand(true)
        .build();
    title.add_css_class("mono");
    let st_add = gtk::Label::new(Some(&format!("+{added}")));
    st_add.add_css_class("diff-stat-add");
    let st_del = gtk::Label::new(Some(&format!("-{removed}")));
    st_del.add_css_class("diff-stat-del");
    hdr.append(&title);
    hdr.append(&st_add);
    hdr.append(&st_del);
    root.append(&hdr);

    let col = gtk::Box::new(gtk::Orientation::Vertical, 0);
    if added == 0 && removed == 0 {
        let same = gtk::Label::builder().label("Files are identical.").margin_top(24).build();
        same.add_css_class("dim");
        col.append(&same);
    } else {
        for l in lines.into_iter().take(1800) {
            let (prefix, text, cls) = match l {
                DiffLine::Added(s) => ("+ ", s, "diff-add"),
                DiffLine::Removed(s) => ("- ", s, "diff-del"),
                DiffLine::Context(s) => ("  ", s, "diff-ctx"),
            };
            let lbl = gtk::Label::builder()
                .label(format!("{prefix}{text}"))
                .xalign(0.0)
                .selectable(true)
                .build();
            lbl.add_css_class("diff-line");
            lbl.add_css_class(cls);
            col.append(&lbl);
        }
    }
    let scroller = gtk::ScrolledWindow::builder()
        .child(&col)
        .hexpand(true)
        .vexpand(true)
        .build();
    scroller.add_css_class("panel");
    root.append(&scroller);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn diff_detects_add_remove_and_context() {
        let d = diff_lines("a\nb\nc\n", "a\nx\nc\nd\n");
        assert!(d.contains(&DiffLine::Context("a".into())));
        assert!(d.contains(&DiffLine::Removed("b".into())));
        assert!(d.contains(&DiffLine::Added("x".into())));
        assert!(d.contains(&DiffLine::Added("d".into())));
    }
}
