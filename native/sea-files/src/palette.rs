//! Command Palette (Ctrl+K) for sea-files 9.0.
//! Fuzzy jump to bookmarks, smart folders, recent places, tags, or any power action.
use crate::bookmarks;
use crate::smart_folders::SmartKind;
use crate::tags;
use gtk::{gdk, glib, prelude::*};
use std::cell::RefCell;
use std::path::PathBuf;
use std::rc::Rc;

#[derive(Clone)]
pub enum PaletteTarget {
    Navigate(PathBuf),
    Action(&'static str),
}

#[derive(Clone)]
struct PaletteEntry {
    glyph: &'static str,
    title: String,
    kind: &'static str,
    target: PaletteTarget,
}

fn sym(glyph: &str) -> gtk::Label {
    let l = gtk::Label::new(Some(glyph));
    l.add_css_class("sym");
    l
}

fn build_entries() -> Vec<PaletteEntry> {
    let mut out = Vec::new();
    for bm in bookmarks::load() {
        out.push(PaletteEntry {
            glyph: bookmarks::glyph(&bm.path),
            title: bm.name,
            kind: "Place",
            target: PaletteTarget::Navigate(bm.path),
        });
    }
    for sk in SmartKind::ALL {
        out.push(PaletteEntry {
            glyph: sk.glyph(),
            title: sk.label().to_string(),
            kind: "Smart",
            target: PaletteTarget::Navigate(sk.path()),
        });
    }
    for name in tags::NAMES {
        out.push(PaletteEntry {
            glyph: "label",
            title: format!("Tag: {name}"),
            kind: "Tag",
            target: PaletteTarget::Navigate(tags::view(name)),
        });
    }
    let actions: &[(&'static str, &'static str, &'static str)] = &[
        ("view_column_2", "Toggle Split View (F3)", "win.split"),
        ("terminal", "Toggle Embedded Terminal (F4)", "win.toggle-terminal"),
        ("filter_alt", "Toggle Quick Filter Bar (Ctrl+I)", "win.toggle-filter"),
        ("compare", "Compare 2 Selected Files", "win.compare"),
        ("cloud_upload", "Connect to Server (sftp / smb / ftp) (Ctrl+Shift+L)", "win.connect-server"),
        ("inventory_2", "Stage Selection to Drop Shelf", "win.stage-dropshelf"),
        ("qr_code_2", "Share Selection via LAN QR", "win.share-qr"),
        ("wallpaper", "Set Image as Desktop Wallpaper", "win.set-wallpaper"),
        ("drive_file_move", "Copy Selection to Other Split Pane (F5)", "win.copy-to-other"),
        ("swap_horiz", "Move Selection to Other Split Pane (F6)", "win.move-to-other"),
        ("content_copy", "Batch Rename Selection", "win.batch-rename"),
        ("straighten", "Calculate Folder Sizes", "win.calc-folder-sizes"),
        ("privacy_tip", "Strip EXIF / GPS Metadata from Selected Images", "win.strip-exif"),
        ("file_copy", "Find Duplicate Files", "win.find-duplicates"),
        ("visibility", "Toggle Hidden Files (Ctrl+H)", "win.toggle-hidden"),
        ("right_panel_open", "Toggle Preview Inspector (Alt+P)", "win.toggle-preview"),
        ("admin_panel_settings", "Open as Administrator", "win.admin"),
        ("settings", "Preferences (Ctrl+,)", "win.prefs"),
    ];
    for (glyph, title, act) in actions {
        out.push(PaletteEntry {
            glyph,
            title: (*title).to_string(),
            kind: "Action",
            target: PaletteTarget::Action(act),
        });
    }
    out
}

pub fn open(parent: &gtk::ApplicationWindow, on_pick: Rc<dyn Fn(PaletteTarget)>) {
    let win = gtk::Window::builder()
        .transient_for(parent)
        .modal(true)
        .title("Command Palette")
        .default_width(540)
        .default_height(440)
        .build();
    win.add_css_class("sea");
    win.add_css_class("palette");

    let entries = Rc::new(build_entries());
    let shown: Rc<RefCell<Vec<PaletteEntry>>> = Rc::new(RefCell::new(Vec::new()));

    let root = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(10)
        .margin_top(14)
        .margin_bottom(14)
        .margin_start(14)
        .margin_end(14)
        .build();

    let search = gtk::Entry::builder()
        .placeholder_text("Jump to folder, smart view, or command…")
        .hexpand(true)
        .build();
    search.add_css_class("palette-search");

    let list = gtk::ListBox::new();
    list.add_css_class("palette-list");
    list.set_selection_mode(gtk::SelectionMode::Single);

    let scroller = gtk::ScrolledWindow::builder()
        .child(&list)
        .hexpand(true)
        .vexpand(true)
        .build();

    root.append(&search);
    root.append(&scroller);
    win.set_child(Some(&root));

    let populate = {
        let entries = entries.clone();
        let shown = shown.clone();
        let list = list.clone();
        Rc::new(move |q: &str| {
            while let Some(c) = list.first_child() {
                list.remove(&c);
            }
            let q_lo = q.trim().to_lowercase();
            let mut filtered = Vec::new();
            for e in entries.iter() {
                if q_lo.is_empty()
                    || e.title.to_lowercase().contains(&q_lo)
                    || e.kind.to_lowercase().contains(&q_lo)
                {
                    filtered.push(e.clone());
                }
            }
            for e in &filtered {
                let row = gtk::Box::builder().spacing(10).build();
                row.append(&sym(e.glyph));
                row.append(
                    &gtk::Label::builder()
                        .label(&e.title)
                        .xalign(0.0)
                        .hexpand(true)
                        .ellipsize(gtk::pango::EllipsizeMode::End)
                        .build(),
                );
                let badge = gtk::Label::new(Some(e.kind));
                badge.add_css_class("palette-kind");
                row.append(&badge);
                list.append(&row);
            }
            if let Some(first) = list.row_at_index(0) {
                list.select_row(Some(&first));
            }
            *shown.borrow_mut() = filtered;
        })
    };
    populate("");

    {
        let pop = populate.clone();
        search.connect_changed(move |e| pop(&e.text()));
    }

    let activate_selected = {
        let list = list.clone();
        let shown = shown.clone();
        let on_pick = on_pick.clone();
        let w_weak = win.downgrade();
        Rc::new(move || {
            let idx = list.selected_row().map(|r| r.index() as usize).unwrap_or(0);
            if let Some(item) = shown.borrow().get(idx).cloned() {
                if let Some(w) = w_weak.upgrade() {
                    w.close();
                }
                on_pick(item.target);
            }
        })
    };

    {
        let act = activate_selected.clone();
        search.connect_activate(move |_| act());
    }
    {
        let shown = shown.clone();
        let on_pick = on_pick.clone();
        let w_weak = win.downgrade();
        list.connect_row_activated(move |_, row| {
            if let Some(item) = shown.borrow().get(row.index() as usize).cloned() {
                if let Some(w) = w_weak.upgrade() {
                    w.close();
                }
                on_pick(item.target);
            }
        });
    }

    let keys = gtk::EventControllerKey::new();
    keys.set_propagation_phase(gtk::PropagationPhase::Capture);
    let list_k = list.clone();
    let w_weak = win.downgrade();
    keys.connect_key_pressed(move |_, key, _, _| match key {
        gdk::Key::Escape => {
            if let Some(w) = w_weak.upgrade() {
                w.close();
            }
            glib::Propagation::Stop
        }
        gdk::Key::Down => {
            let cur = list_k.selected_row().map(|r| r.index()).unwrap_or(-1);
            if let Some(next) = list_k.row_at_index(cur + 1) {
                list_k.select_row(Some(&next));
            }
            glib::Propagation::Stop
        }
        gdk::Key::Up => {
            let cur = list_k.selected_row().map(|r| r.index()).unwrap_or(1);
            if cur > 0 {
                if let Some(prev) = list_k.row_at_index(cur - 1) {
                    list_k.select_row(Some(&prev));
                }
            }
            glib::Propagation::Stop
        }
        _ => glib::Propagation::Proceed,
    });
    win.add_controller(keys);

    win.present();
    search.grab_focus();
}
