//! Batch Rename Studio: find/replace, template tokens ({name}, {ext}, {n}, {n:03}, {date}),
//! case transforms, live preview, collision checking, and Undo support.
use crate::core::Entry;
use gtk::{gdk, glib, prelude::*};
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::rc::Rc;

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum CaseMode {
    Keep,
    Lower,
    Upper,
    Title,
}

#[derive(Clone)]
pub struct Plan {
    pub find: String,
    pub replace: String,
    pub ignore_case: bool,
    pub template: String,
    pub start_num: usize,
    pub case_mode: CaseMode,
}

impl Default for Plan {
    fn default() -> Self {
        Self {
            find: String::new(),
            replace: String::new(),
            ignore_case: false,
            template: "{name}{ext}".into(),
            start_num: 1,
            case_mode: CaseMode::Keep,
        }
    }
}

fn split_name(name: &str, is_dir: bool) -> (String, String) {
    if is_dir {
        return (name.to_string(), String::new());
    }
    if let Some(dot) = name.rfind('.') {
        if dot > 0 {
            return (name[..dot].to_string(), name[dot..].to_string());
        }
    }
    (name.to_string(), String::new())
}

fn replace_text(src: &str, find: &str, rep: &str, ignore_case: bool) -> String {
    if find.is_empty() {
        return src.to_string();
    }
    if !ignore_case {
        return src.replace(find, rep);
    }
    let low_src = src.to_lowercase();
    let low_find = find.to_lowercase();
    if low_find.is_empty() {
        return src.to_string();
    }
    let mut out = String::with_capacity(src.len());
    let mut pos = 0;
    while let Some(idx) = low_src[pos..].find(&low_find) {
        let abs = pos + idx;
        if abs <= src.len() && abs + find.len() <= src.len() {
            out.push_str(&src[pos..abs]);
            out.push_str(rep);
            pos = abs + find.len();
        } else {
            break;
        }
    }
    out.push_str(&src[pos..]);
    out
}

fn apply_case(s: &str, mode: CaseMode) -> String {
    match mode {
        CaseMode::Keep => s.to_string(),
        CaseMode::Lower => s.to_lowercase(),
        CaseMode::Upper => s.to_uppercase(),
        CaseMode::Title => {
            let mut out = String::with_capacity(s.len());
            let mut cap = true;
            for ch in s.chars() {
                if ch.is_alphanumeric() {
                    if cap {
                        out.extend(ch.to_uppercase());
                        cap = false;
                    } else {
                        out.extend(ch.to_lowercase());
                    }
                } else {
                    out.push(ch);
                    cap = true;
                }
            }
            out
        }
    }
}

fn format_date(mtime: i64) -> String {
    glib::DateTime::from_unix_local(mtime)
        .and_then(|d| d.format("%Y-%m-%d"))
        .map(|s| s.to_string())
        .unwrap_or_else(|_| "0000-00-00".into())
}

pub fn render_one(entry: &Entry, idx: usize, plan: &Plan) -> String {
    let (raw_stem, ext) = split_name(&entry.name, entry.is_dir);
    let stem = replace_text(&raw_stem, &plan.find, &plan.replace, plan.ignore_case);
    let num = plan.start_num + idx;
    let date = format_date(entry.mtime);
    let tpl = if plan.template.trim().is_empty() {
        "{name}{ext}"
    } else {
        plan.template.as_str()
    };
    let mut out = tpl
        .replace("{name}", &stem)
        .replace("{ext}", &ext)
        .replace("{date}", &date)
        .replace("{n:04}", &format!("{num:04}"))
        .replace("{n:03}", &format!("{num:03}"))
        .replace("{n:02}", &format!("{num:02}"))
        .replace("{n}", &num.to_string());
    // Apply find/replace also to full result if template was default and user matched extension
    if tpl == "{name}{ext}" && !plan.find.is_empty() && !raw_stem.contains(&plan.find) {
        out = replace_text(&entry.name, &plan.find, &plan.replace, plan.ignore_case);
    }
    let (new_stem, new_ext) = split_name(&out, entry.is_dir);
    let final_stem = apply_case(&new_stem, plan.case_mode);
    let mut result = format!("{final_stem}{new_ext}");
    result = result.replace('/', "_").trim().to_string();
    if result.is_empty() || result == "." || result == ".." {
        entry.name.clone()
    } else {
        result
    }
}

pub fn preview_plan(entries: &[Entry], plan: &Plan) -> (Vec<(PathBuf, String, bool)>, bool) {
    let mut seen: HashSet<String> = HashSet::new();
    let mut rows = Vec::with_capacity(entries.len());
    let mut any_conflict = false;
    let src_names: HashSet<String> = entries.iter().map(|e| e.name.clone()).collect();
    for (i, e) in entries.iter().enumerate() {
        let next = render_one(e, i, plan);
        let dup = !seen.insert(next.clone());
        let exists_other = e.parent_collision(&next, &src_names);
        let conflict = dup || exists_other;
        if conflict {
            any_conflict = true;
        }
        rows.push((e.path.clone(), next, conflict));
    }
    (rows, any_conflict)
}

trait EntryCollision {
    fn parent_collision(&self, next: &str, moving_set: &HashSet<String>) -> bool;
}
impl EntryCollision for Entry {
    fn parent_collision(&self, next: &str, moving_set: &HashSet<String>) -> bool {
        if next == self.name || moving_set.contains(next) {
            return false;
        }
        self.path.parent().is_some_and(|p| p.join(next).exists())
    }
}

/// Apply a batch rename via two-phase temporary staging so swaps (a->b, b->a) never collide.
pub fn apply_batch(pairs: &[(PathBuf, String)]) -> Result<Vec<(PathBuf, PathBuf)>, String> {
    let todo: Vec<(PathBuf, PathBuf)> = pairs
        .iter()
        .filter_map(|(src, next)| {
            let parent = src.parent()?;
            let dest = parent.join(next);
            if dest == *src { None } else { Some((src.clone(), dest)) }
        })
        .collect();
    if todo.is_empty() {
        return Ok(Vec::new());
    }
    let mut staged: Vec<(PathBuf, PathBuf, PathBuf)> = Vec::with_capacity(todo.len());
    for (i, (src, dest)) in todo.iter().enumerate() {
        let parent = src.parent().unwrap_or_else(|| Path::new("."));
        let tmp = parent.join(format!(".sea-batch-rename-{}-{i}", std::process::id()));
        if let Err(e) = std::fs::rename(src, &tmp) {
            for (t, _, orig) in staged.into_iter().rev() {
                let _ = std::fs::rename(&t, &orig);
            }
            return Err(format!("Rename failed for {}: {e}", src.display()));
        }
        staged.push((tmp, dest.clone(), src.clone()));
    }
    let mut done = Vec::with_capacity(staged.len());
    for (tmp, dest, orig) in staged {
        if let Err(e) = std::fs::rename(&tmp, &dest) {
            let _ = std::fs::rename(&tmp, &orig);
            return Err(format!("Finalize failed for {}: {e}", dest.display()));
        }
        done.push((orig, dest));
    }
    Ok(done)
}

pub fn open(
    parent: &gtk::ApplicationWindow,
    entries: Vec<Entry>,
    on_done: Rc<dyn Fn(Vec<(PathBuf, PathBuf)>)>,
) {
    if entries.is_empty() {
        return;
    }
    let win = gtk::Window::builder()
        .title(format!("Batch Rename ({} items)", entries.len()))
        .transient_for(parent)
        .modal(true)
        .default_width(580)
        .default_height(480)
        .build();
    win.add_css_class("dialog");

    let body = gtk::Box::new(gtk::Orientation::Vertical, 10);
    body.add_css_class("dialog-body");

    let title = gtk::Label::builder().label(&format!("Batch Rename · {} items", entries.len())).xalign(0.0).build();
    title.add_css_class("dialog-title");
    body.append(&title);

    let grid = gtk::Grid::builder().column_spacing(10).row_spacing(8).build();
    let tpl_entry = gtk::Entry::builder().text("{name}{ext}").hexpand(true).placeholder_text("{name}{ext}  ·  IMG_{n:03}{ext}  ·  {date}_{name}{ext}").build();
    let find_entry = gtk::Entry::builder().hexpand(true).placeholder_text("Find text…").build();
    let rep_entry = gtk::Entry::builder().hexpand(true).placeholder_text("Replace with…").build();
    let ic_chk = gtk::CheckButton::with_label("Ignore case");
    let start_spin = gtk::SpinButton::with_range(0.0, 99999.0, 1.0);
    start_spin.set_value(1.0);
    let case_dd = gtk::DropDown::from_strings(&["Keep case", "lowercase", "UPPERCASE", "Title Case"]);

    let lbl = |s: &str| {
        let l = gtk::Label::builder().label(s).xalign(0.0).build();
        l.add_css_class("dim");
        l
    };
    grid.attach(&lbl("Pattern"), 0, 0, 1, 1);
    grid.attach(&tpl_entry, 1, 0, 3, 1);
    grid.attach(&lbl("Find"), 0, 1, 1, 1);
    grid.attach(&find_entry, 1, 1, 1, 1);
    grid.attach(&lbl("Replace"), 2, 1, 1, 1);
    grid.attach(&rep_entry, 3, 1, 1, 1);
    grid.attach(&lbl("Start #"), 0, 2, 1, 1);
    grid.attach(&start_spin, 1, 2, 1, 1);
    grid.attach(&case_dd, 2, 2, 1, 1);
    grid.attach(&ic_chk, 3, 2, 1, 1);
    body.append(&grid);

    let hint = gtk::Label::builder()
        .label("Tokens: {name}  {ext}  {n}  {n:02}  {n:03}  {date}")
        .xalign(0.0)
        .build();
    hint.add_css_class("dim");
    hint.add_css_class("small");
    body.append(&hint);

    let list = gtk::ListBox::new();
    list.set_selection_mode(gtk::SelectionMode::None);
    list.add_css_class("palette-list");
    let scroller = gtk::ScrolledWindow::builder().child(&list).vexpand(true).hexpand(true).build();
    scroller.add_css_class("panel");
    body.append(&scroller);

    let status = gtk::Label::builder().xalign(0.0).build();
    status.add_css_class("dim");
    body.append(&status);

    let actions = gtk::Box::new(gtk::Orientation::Horizontal, 8);
    actions.set_halign(gtk::Align::End);
    let cancel = gtk::Button::with_label("Cancel");
    cancel.add_css_class("plain");
    let apply = gtk::Button::with_label("Rename All");
    apply.add_css_class("accent");
    actions.append(&cancel);
    actions.append(&apply);
    body.append(&actions);
    win.set_child(Some(&body));

    let entries = Rc::new(entries);
    let current_pairs: Rc<std::cell::RefCell<Vec<(PathBuf, String)>>> = Default::default();

    let refresh: Rc<dyn Fn()> = {
        let entries = entries.clone();
        let list = list.clone();
        let tpl_entry = tpl_entry.clone();
        let find_entry = find_entry.clone();
        let rep_entry = rep_entry.clone();
        let ic_chk = ic_chk.clone();
        let start_spin = start_spin.clone();
        let case_dd = case_dd.clone();
        let status = status.clone();
        let apply = apply.clone();
        let current_pairs = current_pairs.clone();
        Rc::new(move || {
            while let Some(c) = list.first_child() {
                list.remove(&c);
            }
            let plan = Plan {
                find: find_entry.text().to_string(),
                replace: rep_entry.text().to_string(),
                ignore_case: ic_chk.is_active(),
                template: tpl_entry.text().to_string(),
                start_num: start_spin.value() as usize,
                case_mode: match case_dd.selected() {
                    1 => CaseMode::Lower,
                    2 => CaseMode::Upper,
                    3 => CaseMode::Title,
                    _ => CaseMode::Keep,
                },
            };
            let (rows, conflict) = preview_plan(&entries, &plan);
            let mut changed = 0usize;
            for (e, (_, next, bad)) in entries.iter().zip(rows.iter()) {
                if *next != e.name {
                    changed += 1;
                }
                let row = gtk::Box::new(gtk::Orientation::Horizontal, 8);
                let old_l = gtk::Label::builder().label(&e.name).xalign(0.0).hexpand(true).ellipsize(gtk::pango::EllipsizeMode::Middle).build();
                old_l.add_css_class("dim");
                let arr = gtk::Label::new(Some("→"));
                arr.add_css_class("dim");
                let new_l = gtk::Label::builder().label(next).xalign(0.0).hexpand(true).ellipsize(gtk::pango::EllipsizeMode::Middle).build();
                if *bad {
                    new_l.add_css_class("hash-bad");
                }
                row.append(&old_l);
                row.append(&arr);
                row.append(&new_l);
                list.append(&row);
            }
            *current_pairs.borrow_mut() = rows.into_iter().map(|(p, n, _)| (p, n)).collect();
            if conflict {
                status.set_text("Name conflict detected — adjust pattern before renaming.");
                apply.set_sensitive(false);
            } else {
                status.set_text(&format!("{changed} of {} item(s) will be renamed.", entries.len()));
                apply.set_sensitive(changed > 0);
            }
        })
    };

    refresh();
    for e in [&tpl_entry, &find_entry, &rep_entry] {
        let r = refresh.clone();
        e.connect_changed(move |_| r());
    }
    {
        let r = refresh.clone();
        ic_chk.connect_toggled(move |_| r());
    }
    {
        let r = refresh.clone();
        start_spin.connect_value_changed(move |_| r());
    }
    {
        let r = refresh.clone();
        case_dd.connect_selected_notify(move |_| r());
    }

    let w_cancel = win.downgrade();
    cancel.connect_clicked(move |_| {
        if let Some(w) = w_cancel.upgrade() {
            w.close();
        }
    });
    let w_apply = win.downgrade();
    let st_apply = status.clone();
    apply.connect_clicked(move |_| {
        let pairs = current_pairs.borrow().clone();
        match apply_batch(&pairs) {
            Ok(done) => {
                on_done(done);
                if let Some(w) = w_apply.upgrade() {
                    w.close();
                }
            }
            Err(err) => st_apply.set_text(&err),
        }
    });
    let keys = gtk::EventControllerKey::new();
    let w_esc = win.downgrade();
    keys.connect_key_pressed(move |_, key, _, _| {
        if key == gdk::Key::Escape {
            if let Some(w) = w_esc.upgrade() {
                w.close();
            }
            return glib::Propagation::Stop;
        }
        glib::Propagation::Proceed
    });
    win.add_controller(keys);
    win.present();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn renders_sequential_pattern_and_case() {
        let e = Entry {
            name: "My Photo.JPG".into(),
            path: PathBuf::from("/tmp/My Photo.JPG"),
            is_dir: false,
            size: 10,
            mtime: 1700000000,
        };
        let plan = Plan {
            find: " ".into(),
            replace: "_".into(),
            ignore_case: false,
            template: "shot_{n:03}_{name}{ext}".into(),
            start_num: 1,
            case_mode: CaseMode::Lower,
        };
        assert_eq!(render_one(&e, 4, &plan), "shot_005_my_photo.JPG");
    }

    #[test]
    fn detects_duplicate_output_conflict() {
        let a = Entry { name: "a.txt".into(), path: PathBuf::from("/tmp/a.txt"), is_dir: false, size: 1, mtime: 0 };
        let b = Entry { name: "b.txt".into(), path: PathBuf::from("/tmp/b.txt"), is_dir: false, size: 1, mtime: 0 };
        let plan = Plan { template: "same{ext}".into(), ..Default::default() };
        let (_, conflict) = preview_plan(&[a, b], &plan);
        assert!(conflict);
    }
}
