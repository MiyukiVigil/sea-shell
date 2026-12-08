//! Synced Embedded Terminal Drawer (F4, Dolphin style) for sea-files 9.0.
//! Tracks the active pane's working directory automatically, executes shell commands asynchronously,
//! keeps Up/Down command history, supports built-in `cd` syncing back to the file pane,
//! and offers a 1-click pop-out to Kitty.
use gtk::{gdk, gio, glib, prelude::*};
use std::cell::RefCell;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::rc::Rc;

pub struct TerminalDrawer {
    pub root: gtk::Box,
    cwd: RefCell<PathBuf>,
    cwd_label: gtk::Label,
    output_buf: gtk::TextBuffer,
    output_view: gtk::TextView,
    input: gtk::Entry,
    history: RefCell<Vec<String>>,
    hist_idx: RefCell<Option<usize>>,
    on_cd: RefCell<Option<Rc<dyn Fn(PathBuf)>>>,
}

fn sym(glyph: &str) -> gtk::Label {
    let l = gtk::Label::new(Some(glyph));
    l.add_css_class("sym");
    l
}

impl TerminalDrawer {
    pub fn new(start: PathBuf) -> Rc<Self> {
        let root = gtk::Box::builder()
            .orientation(gtk::Orientation::Vertical)
            .spacing(6)
            .visible(false)
            .build();
        root.add_css_class("term-drawer");
        root.set_size_request(-1, 195);

        let header = gtk::Box::builder().spacing(8).build();
        header.add_css_class("term-header");
        let icon = sym("terminal");
        let cwd_label = gtk::Label::builder()
            .xalign(0.0)
            .hexpand(true)
            .ellipsize(gtk::pango::EllipsizeMode::Start)
            .build();
        cwd_label.add_css_class("term-cwd");

        let clear_btn = gtk::Button::builder()
            .child(&sym("delete_sweep"))
            .tooltip_text("Clear output")
            .build();
        clear_btn.add_css_class("round");

        let pop_btn = gtk::Button::builder()
            .child(&sym("open_in_new"))
            .tooltip_text("Pop out in Kitty")
            .build();
        pop_btn.add_css_class("round");

        let close_btn = gtk::Button::builder()
            .child(&sym("close"))
            .tooltip_text("Hide terminal (F4)")
            .build();
        close_btn.add_css_class("round");

        header.append(&icon);
        header.append(&cwd_label);
        header.append(&clear_btn);
        header.append(&pop_btn);
        header.append(&close_btn);

        let output_buf = gtk::TextBuffer::new(None);
        let output_view = gtk::TextView::builder()
            .buffer(&output_buf)
            .editable(false)
            .monospace(true)
            .wrap_mode(gtk::WrapMode::WordChar)
            .build();
        output_view.add_css_class("term-out");

        let scroller = gtk::ScrolledWindow::builder()
            .child(&output_view)
            .hexpand(true)
            .vexpand(true)
            .min_content_height(105)
            .build();

        let input = gtk::Entry::builder()
            .placeholder_text("Run command in current folder (Enter · Up/Down history · cd syncs pane)")
            .hexpand(true)
            .build();
        input.add_css_class("term-in");

        root.append(&header);
        root.append(&scroller);
        root.append(&input);

        let this = Rc::new(Self {
            root: root.clone(),
            cwd: RefCell::new(start.clone()),
            cwd_label,
            output_buf,
            output_view,
            input: input.clone(),
            history: RefCell::new(Vec::new()),
            hist_idx: RefCell::new(None),
            on_cd: RefCell::new(None),
        });
        this.set_cwd(&start);

        let w = Rc::downgrade(&this);
        clear_btn.connect_clicked(move |_| {
            if let Some(t) = w.upgrade() {
                t.output_buf.set_text("");
            }
        });
        let w = Rc::downgrade(&this);
        pop_btn.connect_clicked(move |_| {
            if let Some(t) = w.upgrade() {
                let dir = t.cwd.borrow().clone();
                let _ = Command::new("kitty").arg("--directory").arg(&dir).spawn();
            }
        });
        let w = Rc::downgrade(&this);
        close_btn.connect_clicked(move |_| {
            if let Some(t) = w.upgrade() {
                t.root.set_visible(false);
            }
        });

        let w = Rc::downgrade(&this);
        input.connect_activate(move |e| {
            let cmd = e.text().trim().to_string();
            if cmd.is_empty() {
                return;
            }
            e.set_text("");
            if let Some(t) = w.upgrade() {
                t.run_command(cmd);
            }
        });

        let keys = gtk::EventControllerKey::new();
        let w = Rc::downgrade(&this);
        keys.connect_key_pressed(move |_, key, _, _| {
            let Some(t) = w.upgrade() else { return glib::Propagation::Proceed };
            match key {
                gdk::Key::Up => {
                    t.step_history(-1);
                    glib::Propagation::Stop
                }
                gdk::Key::Down => {
                    t.step_history(1);
                    glib::Propagation::Stop
                }
                gdk::Key::Escape => {
                    t.root.set_visible(false);
                    glib::Propagation::Stop
                }
                _ => glib::Propagation::Proceed,
            }
        });
        input.add_controller(keys);

        this
    }

    pub fn set_on_cd(&self, cb: Rc<dyn Fn(PathBuf)>) {
        *self.on_cd.borrow_mut() = Some(cb);
    }

    pub fn set_cwd(&self, dir: &Path) {
        if !dir.is_dir() {
            return;
        }
        *self.cwd.borrow_mut() = dir.to_path_buf();
        let home = glib::home_dir();
        let pretty = if let Ok(rel) = dir.strip_prefix(&home) {
            if rel.as_os_str().is_empty() {
                "~".to_string()
            } else {
                format!("~/{}", rel.display())
            }
        } else {
            dir.display().to_string()
        };
        self.cwd_label.set_text(&pretty);
    }

    pub fn toggle(&self) {
        let next = !self.root.is_visible();
        self.root.set_visible(next);
        if next {
            self.input.grab_focus();
        }
    }

    fn append_out(&self, text: &str) {
        let mut end = self.output_buf.end_iter();
        self.output_buf.insert(&mut end, text);
        let mark = self.output_buf.create_mark(None, &self.output_buf.end_iter(), false);
        self.output_view.scroll_to_mark(&mark, 0.0, false, 0.0, 1.0);
    }

    fn step_history(&self, delta: i32) {
        let hist = self.history.borrow();
        if hist.is_empty() {
            return;
        }
        let mut idx = self.hist_idx.borrow_mut();
        let next = match (*idx, delta) {
            (None, -1) => Some(hist.len() - 1),
            (Some(i), -1) => Some(i.saturating_sub(1)),
            (Some(i), 1) if i + 1 < hist.len() => Some(i + 1),
            _ => None,
        };
        *idx = next;
        match next {
            Some(i) => {
                self.input.set_text(&hist[i]);
                self.input.set_position(-1);
            }
            None => self.input.set_text(""),
        }
    }

    fn run_command(self: &Rc<Self>, cmd: String) {
        {
            let mut h = self.history.borrow_mut();
            if h.last() != Some(&cmd) {
                h.push(cmd.clone());
                if h.len() > 80 {
                    h.remove(0);
                }
            }
            *self.hist_idx.borrow_mut() = None;
        }
        self.append_out(&format!("$ {cmd}\n"));

        if cmd == "clear" {
            self.output_buf.set_text("");
            return;
        }

        // Built-in `cd` syncs back to the active file pane!
        if cmd == "cd" || cmd.starts_with("cd ") {
            let arg = cmd.strip_prefix("cd").unwrap_or("").trim();
            let target = if arg.is_empty() || arg == "~" {
                glib::home_dir()
            } else if let Some(rest) = arg.strip_prefix("~/") {
                glib::home_dir().join(rest)
            } else {
                let p = PathBuf::from(arg);
                if p.is_absolute() {
                    p
                } else {
                    self.cwd.borrow().join(p)
                }
            };
            match std::fs::canonicalize(&target) {
                Ok(real) if real.is_dir() => {
                    self.set_cwd(&real);
                    if let Some(cb) = self.on_cd.borrow().clone() {
                        cb(real);
                    }
                }
                _ => self.append_out(&format!("cd: no such directory: {arg}\n")),
            }
            return;
        }

        let dir = self.cwd.borrow().clone();
        let weak = Rc::downgrade(self);
        glib::spawn_future_local(async move {
            let res = gio::spawn_blocking(move || {
                Command::new("sh")
                    .args(["-c", &cmd])
                    .current_dir(&dir)
                    .stdin(Stdio::null())
                    .output()
            })
            .await;
            let Some(this) = weak.upgrade() else { return };
            match res {
                Ok(Ok(out)) => {
                    let stdout = String::from_utf8_lossy(&out.stdout);
                    let stderr = String::from_utf8_lossy(&out.stderr);
                    if !stdout.is_empty() {
                        this.append_out(&stdout);
                        if !stdout.ends_with('\n') {
                            this.append_out("\n");
                        }
                    }
                    if !stderr.is_empty() {
                        this.append_out(&stderr);
                        if !stderr.ends_with('\n') {
                            this.append_out("\n");
                        }
                    }
                    if !out.status.success() {
                        this.append_out(&format!("[exit {}]\n", out.status.code().unwrap_or(-1)));
                    }
                }
                Ok(Err(e)) => this.append_out(&format!("error: {e}\n")),
                Err(_) => {}
            }
        });
    }
}
