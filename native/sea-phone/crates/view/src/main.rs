mod gst;

use clap::Parser;
use gtk::gdk;
use gtk::gio;
use gtk::glib;
use gtk::prelude::*;
use sea_phone_proto::frame::{
    Channel, decode_audio_payload, decode_video_payload, read_frame, write_frame,
};
use sea_phone_proto::msg::{ControlMsg, HubItemState, InputEvent, LocalCmd, LocalResp};
use sea_phone_proto::{control_socket_path, media_socket_path};
use std::cell::{Cell, RefCell};
use std::fs;
use std::io::{BufRead, BufReader as StdBufReader, Write as StdWrite};
use std::os::unix::net::UnixStream as StdUnixStream;
use std::path::PathBuf;
use std::process::Command;
use std::rc::Rc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::net::UnixStream;
use tokio::sync::mpsc;

#[derive(Parser, Debug, Clone)]
#[command(name = "sea-phone-view", about = "Native GTK4 + VAAPI phone screen mirror & Sea Hub for sea-shell")]
struct Args {
    #[arg(long, default_value = "")]
    device: String,
    #[arg(long, default_value_t = 1280)]
    max_dim: u32,
    #[arg(long, default_value_t = 60)]
    fps: u32,
    #[arg(long, default_value_t = 8000)]
    bitrate: u32,
    #[arg(long)]
    audio: bool,
}

fn load_sea_css() -> String {
    let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
    let mut accent = "#535a92".to_string();
    let mut mode = "dark".to_string();
    let mut font = "VAG Rounded Std".to_string();
    let mut radius = 16u32;
    if let Ok(s) = fs::read_to_string(format!("{home}/.config/sea-shell/appearance.json")) {
        if let Ok(j) = serde_json::from_str::<serde_json::Value>(&s) {
            if let Some(a) = j.get("accent").and_then(|v| v.as_str()) {
                if a.starts_with('#') {
                    accent = a.to_string();
                }
            }
            if let Some(m) = j.get("mode").and_then(|v| v.as_str()) {
                mode = m.to_string();
            }
            if let Some(f) = j.get("font").and_then(|v| v.as_str()) {
                if !f.is_empty() {
                    font = f.to_string();
                }
            }
            if let Some(r) = j.get("radius").and_then(|v| v.as_u64()) {
                radius = r as u32;
            }
        }
    }
    let dark = mode != "light";
    let (bg, surface, sunken, ink, ink2, rule, canvas, card) = if dark {
        (
            "#0c0d13",
            "#141622",
            "#0a0b10",
            "#eef0fa",
            "#b4b9d6",
            "rgba(255,255,255,0.08)",
            "#07080c",
            "#191c2b",
        )
    } else {
        (
            "#eceaf4",
            "#fbfaff",
            "#e4e1f0",
            "#16171f",
            "#52566b",
            "rgba(30,32,60,0.12)",
            "#e8e6f2",
            "#ffffff",
        )
    };
    format!(
        r#"
        window {{
            background: {bg};
            color: {ink};
            font-family: "{font}", "Noto Sans", sans-serif;
        }}
        .phone-header {{
            background: {surface};
            border-bottom: 1px solid {rule};
            padding: 7px 12px;
        }}
        .phone-title {{
            font-weight: 700;
            font-size: 13px;
            color: {ink};
            letter-spacing: 0.01em;
        }}
        .live-dot {{
            background: #34d399;
            border-radius: 99px;
            min-width: 8px;
            min-height: 8px;
        }}
        .live-dot.waiting {{
            background: #fbbf24;
        }}
        .phone-pill {{
            background: {sunken};
            color: {ink2};
            border: 1px solid {rule};
            border-radius: 99px;
            padding: 3px 10px;
            font-size: 11.5px;
            font-weight: 600;
        }}
        .phone-canvas {{
            background: {canvas};
        }}
        .phone-placeholder {{
            color: {ink2};
            font-size: 13px;
            background: {surface};
            border: 1px solid {rule};
            border-radius: {radius}px;
            padding: 18px 22px;
        }}
        .drop-scrim {{
            background: {surface};
            border: 2px dashed {accent};
            border-radius: {radius}px;
            margin: 12px;
            padding: 20px;
            opacity: 0.95;
        }}
        .drop-title {{
            color: {ink};
            font-size: 15px;
            font-weight: 700;
        }}
        .drop-sub {{
            color: {ink2};
            font-size: 12px;
        }}
        .hub-drawer {{
            background: {surface};
            border-left: 1px solid {rule};
            min-width: 224px;
        }}
        .hub-head {{
            padding: 10px 12px 8px 12px;
            border-bottom: 1px solid {rule};
        }}
        .hub-title {{
            font-size: 12.5px;
            font-weight: 700;
            color: {ink};
        }}
        .hub-hint {{
            font-size: 10.5px;
            color: {ink2};
        }}
        .hub-card {{
            background: {card};
            border: 1px solid {rule};
            border-radius: 12px;
            padding: 7px;
            transition: background 120ms ease, border-color 120ms ease;
        }}
        .hub-card:hover {{
            border-color: alpha({accent}, 0.55);
        }}
        .hub-thumb {{
            border-radius: 8px;
            background: {sunken};
        }}
        .hub-name {{
            font-size: 11.5px;
            font-weight: 600;
            color: {ink};
        }}
        .hub-meta {{
            font-size: 10px;
            color: {ink2};
        }}
        .phone-bar-wrap {{
            background: {surface};
            border-top: 1px solid {rule};
            padding: 7px 10px;
        }}
        .phone-btn {{
            background: transparent;
            color: {ink2};
            border-radius: 10px;
            padding: 6px 9px;
            min-width: 32px;
            min-height: 30px;
            border: 1px solid transparent;
            box-shadow: none;
            transition: background 120ms ease, border-color 120ms ease;
        }}
        .phone-btn:hover {{
            background: alpha({accent}, 0.24);
            border-color: alpha({accent}, 0.45);
            color: {ink};
        }}
        .phone-btn:active {{
            background: alpha({accent}, 0.40);
        }}
        .phone-btn.active-toggle {{
            background: alpha({accent}, 0.28);
            border-color: alpha({accent}, 0.55);
            color: {ink};
        }}
        .phone-sep {{
            background: {rule};
            min-width: 1px;
            margin: 5px 4px;
        }}
        "#
    )
}

fn hub_files_dir() -> PathBuf {
    let base = std::env::var("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from("/tmp"));
    let d = base.join("sea-phone-hub").join("files");
    let _ = fs::create_dir_all(&d);
    d
}

fn cached_hub_path(uri: &str, name: &str) -> PathBuf {
    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    use std::hash::{Hash, Hasher};
    uri.hash(&mut hasher);
    let safe = name
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() || c == '.' || c == '-' { c } else { '_' })
        .take(48)
        .collect::<String>();
    hub_files_dir().join(format!("{:x}_{safe}", hasher.finish()))
}

fn collect_send_paths(path: &PathBuf, out: &mut Vec<PathBuf>) {
    if path.is_file() {
        out.push(path.clone());
        return;
    }
    if path.is_dir() {
        let Ok(rd) = fs::read_dir(path) else { return };
        for entry in rd.flatten() {
            collect_send_paths(&entry.path(), out);
        }
    }
}

fn quality_profile(name: &str) -> (u32, u32, u32) {
    match name {
        "smooth" => (960, 60, 4500),
        "hd" => (1600, 60, 12000),
        _ => (1280, 60, 8000), // crisp
    }
}

fn send_local_cmd_sync(cmd: &LocalCmd, timeout_secs: u64) -> Option<LocalResp> {
    let mut stream = StdUnixStream::connect(control_socket_path()).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_secs(timeout_secs)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(5)));
    let line = format!("{}\n", serde_json::to_string(cmd).ok()?);
    stream.write_all(line.as_bytes()).ok()?;
    let mut reader = StdBufReader::new(stream);
    let mut resp_line = String::new();
    reader.read_line(&mut resp_line).ok()?;
    serde_json::from_str::<LocalResp>(&resp_line).ok()
}

fn map_point(widget_w: f64, widget_h: f64, frame_w: i32, frame_h: i32, px: f64, py: f64) -> Option<(f32, f32)> {
    if widget_w <= 1.0 || widget_h <= 1.0 || frame_w <= 0 || frame_h <= 0 {
        return None;
    }
    let fw = frame_w as f64;
    let fh = frame_h as f64;
    let scale = (widget_w / fw).min(widget_h / fh);
    let draw_w = fw * scale;
    let draw_h = fh * scale;
    let ox = (widget_w - draw_w) * 0.5;
    let oy = (widget_h - draw_h) * 0.5;
    if px < ox || px > ox + draw_w || py < oy || py > oy + draw_h {
        return None;
    }
    let nx = ((px - ox) / draw_w).clamp(0.0, 1.0) as f32;
    let ny = ((py - oy) / draw_h).clamp(0.0, 1.0) as f32;
    Some((nx, ny))
}

fn resize_window_for_aspect(win: &gtk::ApplicationWindow, fw: i32, fh: i32, hub_open: bool) {
    if win.is_fullscreen() || fw <= 0 || fh <= 0 {
        return;
    }
    const CHROME_H: f64 = 92.0;
    let extra_w = if hub_open { 236.0 } else { 0.0 };
    let (target_w, target_h) = if fw > fh {
        let vw = 960.0_f64;
        let vh = (vw * (fh as f64 / fw as f64)).clamp(360.0, 620.0);
        ((vw + extra_w).round() as i32, (vh + CHROME_H).round() as i32)
    } else {
        let vh = 770.0_f64;
        let vw = (vh * (fw as f64 / fh as f64)).clamp(340.0, 480.0);
        ((vw + extra_w).round() as i32, (vh + CHROME_H).round() as i32)
    };
    win.set_default_size(target_w, target_h);

    std::thread::spawn(move || {
        let size_arg = format!("exact {target_w} {target_h},class:^tech\\.miyukivigil\\.seashell\\.PhoneView$");
        let _ = Command::new("hyprctl")
            .args(["dispatch", "resizewindowpixel", &size_arg])
            .output();
        let _ = Command::new("hyprctl")
            .args(["dispatch", "centerwindow"])
            .output();
    });
}

fn icon_btn(icon_name: &str, tooltip: &str) -> gtk::Button {
    let btn = gtk::Button::from_icon_name(icon_name);
    btn.set_tooltip_text(Some(tooltip));
    btn.add_css_class("phone-btn");
    btn
}

fn format_bytes(b: u64) -> String {
    if b >= 1024 * 1024 {
        format!("{:.1} MB", b as f64 / (1024.0 * 1024.0))
    } else if b >= 1024 {
        format!("{} KB", b / 1024)
    } else if b > 0 {
        format!("{b} B")
    } else {
        String::new()
    }
}

fn main() {
    let args = Args::parse();
    gst::init();

    let app = gtk::Application::builder()
        .application_id("tech.miyukivigil.seashell.PhoneView")
        .build();

    app.connect_activate(move |app| {
        #[allow(deprecated)]
        if let Some(settings) = gtk::Settings::default() {
            settings.set_gtk_application_prefer_dark_theme(true);
        }
        let provider = gtk::CssProvider::new();
        provider.load_from_string(&load_sea_css());
        if let Some(display) = gdk::Display::default() {
            gtk::style_context_add_provider_for_display(
                &display,
                &provider,
                gtk::STYLE_PROVIDER_PRIORITY_APPLICATION,
            );
        }

        let win = gtk::ApplicationWindow::builder()
            .application(app)
            .title("Sea Phone · Screen Mirror")
            .default_width(410)
            .default_height(860)
            .build();

        let root_box = gtk::Box::new(gtk::Orientation::Vertical, 0);

        // ---- Top sleek obsidian header ----
        let header = gtk::Box::new(gtk::Orientation::Horizontal, 8);
        header.add_css_class("phone-header");

        let live_dot = gtk::Box::new(gtk::Orientation::Horizontal, 0);
        live_dot.add_css_class("live-dot");
        live_dot.add_css_class("waiting");
        live_dot.set_valign(gtk::Align::Center);

        let title_lbl = gtk::Label::new(Some("Sea Phone"));
        title_lbl.add_css_class("phone-title");
        title_lbl.set_halign(gtk::Align::Start);

        let spacer = gtk::Box::new(gtk::Orientation::Horizontal, 0);
        spacer.set_hexpand(true);

        let status_lbl = gtk::Label::new(Some("Connecting…"));
        status_lbl.add_css_class("phone-pill");
        status_lbl.set_halign(gtk::Align::End);

        // Toggle Sea Hub drawer (Huawei SuperHub style!)
        let hub_btn = icon_btn("folder-download-symbolic", "Toggle Sea Hub (Drag phone files into sea-files)");

        let fs_btn = icon_btn("view-fullscreen-symbolic", "Fullscreen (F11)");
        {
            let win_fs = win.clone();
            fs_btn.connect_clicked(move |b| {
                if win_fs.is_fullscreen() {
                    win_fs.unfullscreen();
                    b.set_icon_name("view-fullscreen-symbolic");
                    b.remove_css_class("active-toggle");
                } else {
                    win_fs.fullscreen();
                    b.set_icon_name("view-restore-symbolic");
                    b.add_css_class("active-toggle");
                }
            });
        }

        header.append(&live_dot);
        header.append(&title_lbl);
        header.append(&spacer);
        header.append(&status_lbl);
        header.append(&hub_btn);
        header.append(&fs_btn);
        root_box.append(&header);

        // ---- Center row: Video canvas + Collapsible Sea Hub Drawer ----
        let center_row = gtk::Box::new(gtk::Orientation::Horizontal, 0);
        center_row.set_hexpand(true);
        center_row.set_vexpand(true);

        let picture = gtk::Picture::new();
        picture.set_content_fit(gtk::ContentFit::Contain);
        picture.set_can_shrink(true);
        picture.set_hexpand(true);
        picture.set_vexpand(true);
        picture.add_css_class("phone-canvas");
        picture.set_focusable(true);

        let overlay = gtk::Overlay::new();
        overlay.set_hexpand(true);
        overlay.set_vexpand(true);
        overlay.set_child(Some(&picture));

        let placeholder = gtk::Label::new(Some(
            "Waiting for phone screen stream…\nTap 'Screen Mirror & Remote' in the Sea Phone app.",
        ));
        placeholder.add_css_class("phone-placeholder");
        placeholder.set_justify(gtk::Justification::Center);
        placeholder.set_halign(gtk::Align::Center);
        placeholder.set_valign(gtk::Align::Center);
        overlay.add_overlay(&placeholder);

        // Glowing drop overlay when dragging files from sea-files onto the phone mirror
        let drop_scrim = gtk::Box::new(gtk::Orientation::Vertical, 6);
        drop_scrim.add_css_class("drop-scrim");
        drop_scrim.set_halign(gtk::Align::Fill);
        drop_scrim.set_valign(gtk::Align::Fill);
        let drop_center = gtk::Box::new(gtk::Orientation::Vertical, 4);
        drop_center.set_halign(gtk::Align::Center);
        drop_center.set_valign(gtk::Align::Center);
        drop_center.set_vexpand(true);
        let drop_title = gtk::Label::new(Some("Drop to send to Phone"));
        drop_title.add_css_class("drop-title");
        let drop_sub = gtk::Label::new(Some("Photos & files save straight to Downloads/sea-phone"));
        drop_sub.add_css_class("drop-sub");
        drop_center.append(&drop_title);
        drop_center.append(&drop_sub);
        drop_scrim.append(&drop_center);
        drop_scrim.set_visible(false);
        drop_scrim.set_can_target(false);
        overlay.add_overlay(&drop_scrim);

        center_row.append(&overlay);

        // ---- Sea Hub Drawer (drag photos/files straight into sea-files!) ----
        let hub_drawer = gtk::Box::new(gtk::Orientation::Vertical, 0);
        hub_drawer.add_css_class("hub-drawer");
        hub_drawer.set_visible(false);

        let hub_head = gtk::Box::new(gtk::Orientation::Horizontal, 6);
        hub_head.add_css_class("hub-head");
        let hub_head_col = gtk::Box::new(gtk::Orientation::Vertical, 1);
        hub_head_col.set_hexpand(true);
        let hub_title = gtk::Label::new(Some("Sea Hub"));
        hub_title.add_css_class("hub-title");
        hub_title.set_halign(gtk::Align::Start);
        let hub_hint = gtk::Label::new(Some("Drag items into sea-files"));
        hub_hint.add_css_class("hub-hint");
        hub_hint.set_halign(gtk::Align::Start);
        hub_head_col.append(&hub_title);
        hub_head_col.append(&hub_hint);

        let hub_refresh_btn = icon_btn("view-refresh-symbolic", "Refresh phone media");
        hub_head.append(&hub_head_col);
        hub_head.append(&hub_refresh_btn);
        hub_drawer.append(&hub_head);

        let hub_scroll = gtk::ScrolledWindow::new();
        hub_scroll.set_vexpand(true);
        hub_scroll.set_policy(gtk::PolicyType::Never, gtk::PolicyType::Automatic);
        let hub_list_box = gtk::Box::new(gtk::Orientation::Vertical, 8);
        hub_list_box.set_margin_top(10);
        hub_list_box.set_margin_bottom(10);
        hub_list_box.set_margin_start(10);
        hub_list_box.set_margin_end(10);
        hub_scroll.set_child(Some(&hub_list_box));
        hub_drawer.append(&hub_scroll);

        center_row.append(&hub_drawer);
        root_box.append(&center_row);

        // Shared state
        let latest_frame: Arc<Mutex<Option<gst::DecodedFrame>>> = Arc::new(Mutex::new(None));
        let frame_dirty = Arc::new(AtomicBool::new(false));
        let audio_muted = Arc::new(AtomicBool::new(!args.audio));
        let status_text: Arc<Mutex<String>> = Arc::new(Mutex::new("Connecting…".into()));
        let cur_dims = Rc::new(Cell::new((0i32, 0i32)));
        let cur_texture: Rc<RefCell<Option<gdk::MemoryTexture>>> = Rc::new(RefCell::new(None));
        let hub_open = Rc::new(Cell::new(false));
        let hub_signature = Rc::new(RefCell::new(String::new()));

        // Live quality selector: Smooth / Crisp / HD
        let quality_box = gtk::Box::new(gtk::Orientation::Horizontal, 2);
        quality_box.add_css_class("phone-pill");
        let quality_btns: Rc<RefCell<Vec<gtk::Button>>> = Rc::new(RefCell::new(Vec::new()));
        for (label, key) in [("Smooth", "smooth"), ("Crisp", "crisp"), ("HD", "hd")] {
            let btn = gtk::Button::with_label(label);
            btn.add_css_class("flat");
            if key == "crisp" {
                btn.add_css_class("active-toggle");
            }
            let btns = quality_btns.clone();
            let k = key.to_string();
            let st_q = status_text.clone();
            let dev_q = args.device.clone();
            btn.connect_clicked(move |b| {
                for peer in btns.borrow().iter() {
                    peer.remove_css_class("active-toggle");
                }
                b.add_css_class("active-toggle");
                let (max_dim, fps, bitrate) = quality_profile(&k);
                *st_q.lock().unwrap() = format!("Quality · {k} · {max_dim}px");
                let _ = send_local_cmd_sync(
                    &LocalCmd::MirrorStart {
                        device_id: dev_q.clone(),
                        max_dim,
                        fps,
                        bitrate_kbps: bitrate,
                        audio: false,
                    },
                    3,
                );
            });
            quality_box.append(&btn);
            quality_btns.borrow_mut().push(btn);
        }
        header.insert_child_after(&quality_box, Some(&status_lbl));

        // Draggable Grab Frame chip (instant PNG drag — replaces flaky Alt+Drag)
        let grab_chip = gtk::Button::with_label("Grab Frame");
        grab_chip.add_css_class("phone-pill");
        grab_chip.set_tooltip_text(Some(
            "Drag this chip to drop the live phone frame into sea-files / apps",
        ));
        {
            let grab_src = gtk::DragSource::new();
            grab_src.set_actions(gdk::DragAction::COPY);
            let tex_grab = cur_texture.clone();
            let st_grab = status_text.clone();
            grab_src.connect_prepare(move |src, _, _| {
                let tex = tex_grab.borrow().clone()?;
                let ts = std::time::SystemTime::now()
                    .duration_since(std::time::UNIX_EPOCH)
                    .map(|d| d.as_millis())
                    .unwrap_or(0);
                let out = hub_files_dir().join(format!("phone-grab-{ts}.png"));
                if tex.save_to_png(&out).is_ok() {
                    src.set_icon(Some(&tex), 32, 32);
                    *st_grab.lock().unwrap() = "Dragging phone frame…".into();
                    let file = gio::File::for_path(&out);
                    let fl = gdk::FileList::from_array(&[file.clone()]);
                    let uri = format!("{}\r\n", file.uri());
                    return Some(gdk::ContentProvider::new_union(&[
                        gdk::ContentProvider::for_value(&fl.to_value()),
                        gdk::ContentProvider::for_bytes(
                            "text/uri-list",
                            &glib::Bytes::from_owned(uri.into_bytes()),
                        ),
                    ]));
                }
                None
            });
            grab_chip.add_controller(grab_src);
        }
        header.insert_child_after(&grab_chip, Some(&quality_box));

        let (input_tx, mut input_rx) = mpsc::unbounded_channel::<ControlMsg>();

        // Wire Sea Hub drawer toggle + refresh
        {
            let hd = hub_drawer.clone();
            let ho = hub_open.clone();
            let win_h = win.clone();
            let dims_h = cur_dims.clone();
            let dev_h = args.device.clone();
            hub_btn.connect_clicked(move |b| {
                let now = !ho.get();
                ho.set(now);
                hd.set_visible(now);
                if now {
                    b.add_css_class("active-toggle");
                    let dev = dev_h.clone();
                    std::thread::spawn(move || {
                        let _ = send_local_cmd_sync(&LocalCmd::HubRefresh { device_id: dev }, 4);
                    });
                } else {
                    b.remove_css_class("active-toggle");
                }
                let (fw, fh) = dims_h.get();
                if fw > 0 && fh > 0 {
                    resize_window_for_aspect(&win_h, fw, fh, now);
                }
            });
        }
        {
            let dev_r = args.device.clone();
            let st_r = status_text.clone();
            hub_refresh_btn.connect_clicked(move |_| {
                *st_r.lock().unwrap() = "Refreshing Hub…".into();
                let dev = dev_r.clone();
                std::thread::spawn(move || {
                    let _ = send_local_cmd_sync(&LocalCmd::HubRefresh { device_id: dev }, 4);
                });
            });
        }

        // Background Tokio runtime: media socket + VAAPI H.264 decode + PipeWire audio
        let args_bg = args.clone();
        let latest_bg = latest_frame.clone();
        let dirty_bg = frame_dirty.clone();
        let muted_bg = audio_muted.clone();
        let status_bg = status_text.clone();
        std::thread::spawn(move || {
            let rt = tokio::runtime::Builder::new_multi_thread()
                .enable_all()
                .build()
                .expect("tokio runtime");
            rt.block_on(async move {
                let decoder_slot: Arc<Mutex<Arc<gst::H264Decoder>>> = match gst::H264Decoder::new() {
                    Ok(d) => Arc::new(Mutex::new(Arc::new(d))),
                    Err(e) => {
                        *status_bg.lock().unwrap() = e;
                        return;
                    }
                };
                let audio_player = if args_bg.audio {
                    gst::AudioPlayer::new().map(Arc::new)
                } else {
                    None
                };

                let dec_slot_pull = decoder_slot.clone();
                let latest_pull = latest_bg.clone();
                let dirty_pull = dirty_bg.clone();
                let status_pull = status_bg.clone();
                let stop_pull = Arc::new(AtomicBool::new(false));
                let stop_pull_flag = stop_pull.clone();
                std::thread::spawn(move || {
                    let mut frames = 0u64;
                    let mut fps_t = Instant::now();
                    while !stop_pull_flag.load(Ordering::Relaxed) {
                        let dec = dec_slot_pull.lock().unwrap().clone();
                        if let Some(frame) = dec.pull_frame(4) {
                            let (w, h) = (frame.width, frame.height);
                            *latest_pull.lock().unwrap() = Some(frame);
                            dirty_pull.store(true, Ordering::Release);
                            frames += 1;
                            if fps_t.elapsed().as_secs() >= 1 {
                                *status_pull.lock().unwrap() =
                                    format!("{w}×{h} · {frames} fps");
                                frames = 0;
                                fps_t = Instant::now();
                            }
                        }
                    }
                });

                let sock = media_socket_path();
                let stream = match UnixStream::connect(&sock).await {
                    Ok(s) => s,
                    Err(e) => {
                        *status_bg.lock().unwrap() = format!("Daemon offline ({e})");
                        stop_pull.store(true, Ordering::Relaxed);
                        return;
                    }
                };
                let (mut r, mut w) = stream.into_split();

                let sub = serde_json::json!({
                    "device_id": args_bg.device,
                    "max_dim": args_bg.max_dim,
                    "fps": args_bg.fps,
                    "bitrate_kbps": args_bg.bitrate,
                    "audio": args_bg.audio,
                });
                let _ = write_frame(&mut w, Channel::Control, &serde_json::to_vec(&sub).unwrap()).await;
                *status_bg.lock().unwrap() = "Waiting for phone…".into();

                let writer_task = tokio::spawn(async move {
                    while let Some(msg) = input_rx.recv().await {
                        if let Ok(p) = serde_json::to_vec(&msg) {
                            if write_frame(&mut w, Channel::Control, &p).await.is_err() {
                                break;
                            }
                        }
                    }
                });

                let mut last_stream_dims = (0u32, 0u32);
                while let Ok(frame) = read_frame(&mut r).await {
                    match frame.channel {
                        Channel::Video => {
                            if let Some((_pts, _flags, nal)) = decode_video_payload(&frame.payload) {
                                let dec = decoder_slot.lock().unwrap().clone();
                                dec.push_h264(nal);
                            }
                        }
                        Channel::Audio => {
                            if !muted_bg.load(Ordering::Relaxed) {
                                if let Some(ref player) = audio_player {
                                    if let Some((_pts, pcm)) = decode_audio_payload(&frame.payload) {
                                        player.push_pcm(pcm);
                                    }
                                }
                            }
                        }
                        Channel::Control => {
                            if let Ok(ControlMsg::MirrorStatus { active, width, height, error, .. }) =
                                serde_json::from_slice(&frame.payload)
                            {
                                if let Some(err) = error {
                                    *status_bg.lock().unwrap() = err;
                                } else if active {
                                    if last_stream_dims != (0, 0)
                                        && (width, height) != last_stream_dims
                                        && width > 0
                                        && height > 0
                                    {
                                        if let Ok(fresh) = gst::H264Decoder::new() {
                                            *decoder_slot.lock().unwrap() = Arc::new(fresh);
                                        }
                                    }
                                    last_stream_dims = (width, height);
                                    *status_bg.lock().unwrap() = format!("{width}×{height} · live");
                                } else {
                                    *status_bg.lock().unwrap() = "Mirror paused".into();
                                }
                            }
                        }
                        _ => {}
                    }
                }
                writer_task.abort();
                stop_pull.store(true, Ordering::Relaxed);
            });
        });

        // Background Sea Hub poller (keeps thumbnails fresh without blocking GTK)
        let hub_items_shared: Arc<Mutex<Vec<HubItemState>>> = Arc::new(Mutex::new(Vec::new()));
        {
            let shared = hub_items_shared.clone();
            let dev_p = args.device.clone();
            std::thread::spawn(move || {
                loop {
                    if let Some(resp) = send_local_cmd_sync(
                        &LocalCmd::HubList { device_id: dev_p.clone() },
                        3,
                    ) {
                        if resp.ok {
                            if let Some(data) = resp.data {
                                if let Ok(items) = serde_json::from_value::<Vec<HubItemState>>(data) {
                                    *shared.lock().unwrap() = items;
                                }
                            }
                        }
                    }
                    std::thread::sleep(Duration::from_millis(2200));
                }
            });
        }

        // Rebuild Sea Hub cards whenever items change
        {
            let shared = hub_items_shared.clone();
            let list_box = hub_list_box.clone();
            let sig_cell = hub_signature.clone();
            let st_hub = status_text.clone();
            let dev_hub = args.device.clone();
            glib::timeout_add_local(Duration::from_millis(900), move || {
                let items = shared.lock().unwrap().clone();
                let sig: String = items
                    .iter()
                    .map(|i| format!("{}:{}:{}", i.id, i.thumb_path, i.local_path))
                    .collect::<Vec<_>>()
                    .join("|");
                if *sig_cell.borrow() == sig {
                    return glib::ControlFlow::Continue;
                }
                *sig_cell.borrow_mut() = sig;

                while let Some(child) = list_box.first_child() {
                    list_box.remove(&child);
                }
                if items.is_empty() {
                    let empty = gtk::Label::new(Some(
                        "No recent phone photos yet.\nAllow Photos permission in Sea Phone or share any file to Sea Hub.",
                    ));
                    empty.add_css_class("hub-hint");
                    empty.set_wrap(true);
                    empty.set_justify(gtk::Justification::Center);
                    empty.set_margin_top(24);
                    list_box.append(&empty);
                    return glib::ControlFlow::Continue;
                }

                for item in items {
                    let card = gtk::Box::new(gtk::Orientation::Horizontal, 8);
                    card.add_css_class("hub-card");

                    if !item.thumb_path.is_empty() && PathBuf::from(&item.thumb_path).exists() {
                        let thumb = gtk::Picture::for_filename(&item.thumb_path);
                        thumb.add_css_class("hub-thumb");
                        thumb.set_content_fit(gtk::ContentFit::Cover);
                        thumb.set_size_request(46, 46);
                        card.append(&thumb);
                    } else {
                        let ic_name = match item.kind.as_str() {
                            "text" | "url" => "text-x-generic-symbolic",
                            _ => "document-open-symbolic",
                        };
                        let ic = gtk::Image::from_icon_name(ic_name);
                        ic.set_pixel_size(24);
                        ic.set_size_request(46, 46);
                        card.append(&ic);
                    }

                    let col = gtk::Box::new(gtk::Orientation::Vertical, 2);
                    col.set_hexpand(true);
                    col.set_valign(gtk::Align::Center);
                    let lbl = gtk::Label::new(Some(&item.name));
                    lbl.add_css_class("hub-name");
                    lbl.set_halign(gtk::Align::Start);
                    lbl.set_ellipsize(gtk::pango::EllipsizeMode::End);
                    lbl.set_max_width_chars(18);
                    let meta_str = if !item.text.is_empty() {
                        item.text.chars().take(28).collect::<String>()
                    } else {
                        let sz = format_bytes(item.size);
                        if sz.is_empty() {
                            item.kind.clone()
                        } else {
                            format!("{} · {sz}", item.kind)
                        }
                    };
                    let meta = gtk::Label::new(Some(&meta_str));
                    meta.add_css_class("hub-meta");
                    meta.set_halign(gtk::Align::Start);
                    meta.set_ellipsize(gtk::pango::EllipsizeMode::End);
                    col.append(&lbl);
                    col.append(&meta);
                    card.append(&col);

                    // Prefetch indicator + zero-block DragSource (cache only in prepare).
                    let ready_dot = gtk::Box::new(gtk::Orientation::Horizontal, 0);
                    ready_dot.set_size_request(8, 8);
                    ready_dot.set_valign(gtk::Align::Center);
                    ready_dot.add_css_class("live-dot");
                    ready_dot.add_css_class("waiting");
                    let cache_path = if !item.uri.is_empty() {
                        cached_hub_path(&item.uri, &item.name)
                    } else {
                        PathBuf::new()
                    };
                    if !cache_path.as_os_str().is_empty() && cache_path.is_file() {
                        ready_dot.remove_css_class("waiting");
                    }
                    card.append(&ready_dot);

                    if !item.uri.is_empty() {
                        let drag_src = gtk::DragSource::new();
                        drag_src.set_actions(gdk::DragAction::COPY);
                        let it_drag = item.clone();
                        let cache_p = cache_path.clone();
                        let st_d = st_hub.clone();
                        let ready_d = ready_dot.clone();
                        drag_src.connect_prepare(move |src, _, _| {
                            if !it_drag.thumb_path.is_empty() {
                                if let Ok(tex) = gdk::Texture::from_filename(&it_drag.thumb_path) {
                                    src.set_icon(Some(&tex), 24, 24);
                                }
                            }
                            // Never block GTK prepare — only use pre-staged cache.
                            if cache_p.is_file() {
                                ready_d.remove_css_class("waiting");
                                *st_d.lock().unwrap() = format!("Dragging {}", it_drag.name);
                                let file = gio::File::for_path(&cache_p);
                                let fl = gdk::FileList::from_array(&[file.clone()]);
                                let uri = format!("{}\r\n", file.uri());
                                return Some(gdk::ContentProvider::new_union(&[
                                    gdk::ContentProvider::for_value(&fl.to_value()),
                                    gdk::ContentProvider::for_bytes(
                                        "text/uri-list",
                                        &glib::Bytes::from_owned(uri.into_bytes()),
                                    ),
                                ]));
                            }
                            *st_d.lock().unwrap() = format!("Still pulling {}…", it_drag.name);
                            None
                        });
                        card.add_controller(drag_src);

                        // Background prefetch if missing / small enough.
                        if !cache_path.is_file() && item.size > 0 && item.size < 15 * 1024 * 1024 {
                            let it_pf = item.clone();
                            let dev_pf = if item.device_id.is_empty() {
                                dev_hub.clone()
                            } else {
                                item.device_id.clone()
                            };
                            let dest = cache_path.clone();
                            let ready_pf = ready_dot.clone();
                            std::thread::spawn(move || {
                                if let Some(r) = send_local_cmd_sync(
                                    &LocalCmd::PullMedia {
                                        device_id: dev_pf,
                                        uri: it_pf.uri.clone(),
                                        name: it_pf.name.clone(),
                                    },
                                    20,
                                ) {
                                    if let Some(p) = r
                                        .data
                                        .and_then(|d| d.get("path").and_then(|v| v.as_str()).map(|s| s.to_string()))
                                    {
                                        let _ = fs::copy(&p, &dest);
                                        // GTK widgets are !Send — flip ready indicator on next Hub rebuild.
                                        let _ = ready_pf;
                                    }
                                }
                            });
                        }
                    } else if !item.text.is_empty() {
                        let drag_src = gtk::DragSource::new();
                        drag_src.set_actions(gdk::DragAction::COPY);
                        let txt = item.text.clone();
                        drag_src.connect_prepare(move |_, _, _| {
                            Some(gdk::ContentProvider::for_value(&txt.to_value()))
                        });
                        card.add_controller(drag_src);
                    }

                    // Click card to save directly into ~/Downloads/sea-phone or copy text
                    let click = gtk::GestureClick::new();
                    let it_click = item.clone();
                    let st_c = st_hub.clone();
                    let dev_c = if item.device_id.is_empty() { dev_hub.clone() } else { item.device_id.clone() };
                    click.connect_released(move |_, _, _, _| {
                        if !it_click.uri.is_empty() {
                            *st_c.lock().unwrap() = format!("Pulling {}…", it_click.name);
                            let it2 = it_click.clone();
                            let dev2 = dev_c.clone();
                            let st2 = st_c.clone();
                            std::thread::spawn(move || {
                                if let Some(r) = send_local_cmd_sync(
                                    &LocalCmd::PullMedia {
                                        device_id: dev2,
                                        uri: it2.uri.clone(),
                                        name: it2.name.clone(),
                                    },
                                    20,
                                ) {
                                    if let Some(p) = r.data.and_then(|d| d.get("path").and_then(|v| v.as_str()).map(|s| s.to_string())) {
                                        let dest_dir = sea_phone_proto::downloads_dir();
                                        let _ = fs::create_dir_all(&dest_dir);
                                        let dest = dest_dir.join(&it2.name);
                                        let _ = fs::copy(&p, &dest);
                                        *st2.lock().unwrap() = format!("Saved {}", it2.name);
                                        let _ = Command::new("notify-send")
                                            .args(["-a", "Sea Hub", "Saved to Downloads/sea-phone", &it2.name])
                                            .spawn();
                                    }
                                }
                            });
                        } else if !it_click.text.is_empty() {
                            let _ = Command::new("wl-copy").arg(&it_click.text).spawn();
                            *st_c.lock().unwrap() = "Copied to clipboard".into();
                        }
                    });
                    card.add_controller(click);

                    list_box.append(&card);
                }
                glib::ControlFlow::Continue
            });
        }

        // Monitor VSync-locked frame renderer (zero extra clone!)
        {
            let pic_tick = picture.clone();
            let placeholder_tick = placeholder.clone();
            let status_tick = status_lbl.clone();
            let dot_tick = live_dot.clone();
            let win_tick = win.clone();
            let latest_tick = latest_frame.clone();
            let dirty_tick = frame_dirty.clone();
            let status_arc_tick = status_text.clone();
            let dims_tick = cur_dims.clone();
            let tex_tick = cur_texture.clone();
            let ho_tick = hub_open.clone();

            win.add_tick_callback(move |_, _| {
                if let Ok(s) = status_arc_tick.try_lock() {
                    if status_tick.text().as_str() != s.as_str() {
                        status_tick.set_text(&s);
                    }
                }
                if dirty_tick.swap(false, Ordering::Acquire) {
                    let maybe = latest_tick.lock().ok().and_then(|mut g| g.take());
                    if let Some(frame) = maybe {
                        let prev = dims_tick.get();
                        let (fw, fh) = (frame.width, frame.height);
                        let stride = (fw as usize) * 4;
                        let bytes = glib::Bytes::from_owned(frame.pixels);
                        let tex = gdk::MemoryTexture::new(
                            fw,
                            fh,
                            gdk::MemoryFormat::B8g8r8x8,
                            &bytes,
                            stride,
                        );
                        dims_tick.set((fw, fh));
                        pic_tick.set_paintable(Some(&tex));
                        *tex_tick.borrow_mut() = Some(tex);
                        if placeholder_tick.is_visible() {
                            placeholder_tick.set_visible(false);
                            dot_tick.remove_css_class("waiting");
                        }
                        let orient_changed = prev == (0, 0) || (fw > fh) != (prev.0 > prev.1);
                        if orient_changed {
                            resize_window_for_aspect(&win_tick, fw, fh, ho_tick.get());
                        }
                    }
                }
                glib::ControlFlow::Continue
            });
        }

        // ---- Snappy pointer tap, long-press, & swipe gestures ----
        let drag = gtk::GestureDrag::new();
        drag.set_button(1);
        let start_pt = Rc::new(Cell::new((0.0f64, 0.0f64)));
        let start_time = Rc::new(RefCell::new(Instant::now()));

        let sp1 = start_pt.clone();
        let st1 = start_time.clone();
        let pic_focus = picture.clone();
        drag.connect_drag_begin(move |_, x, y| {
            pic_focus.grab_focus();
            sp1.set((x, y));
            *st1.borrow_mut() = Instant::now();
        });

        let sp2 = start_pt.clone();
        let st2 = start_time.clone();
        let pic_drag = picture.clone();
        let dims_drag = cur_dims.clone();
        let tx_drag = input_tx.clone();
        drag.connect_drag_end(move |_, ox, oy| {
            let (sx, sy) = sp2.get();
            let ex = sx + ox;
            let ey = sy + oy;
            let (fw, fh) = dims_drag.get();
            let ww = pic_drag.width() as f64;
            let wh = pic_drag.height() as f64;
            if let Some((x1, y1)) = map_point(ww, wh, fw, fh, sx, sy) {
                let (x2, y2) = map_point(ww, wh, fw, fh, ex, ey).unwrap_or((x1, y1));
                let dist = ox.hypot(oy);
                let elapsed_ms = st2.borrow().elapsed().as_millis() as u32;
                let ev = if dist < 8.0 && elapsed_ms < 320 {
                    InputEvent::Tap { x: x1, y: y1 }
                } else {
                    InputEvent::Swipe {
                        x1,
                        y1,
                        x2,
                        y2,
                        duration_ms: elapsed_ms.clamp(35, 1100),
                    }
                };
                let _ = tx_drag.send(ControlMsg::Input { event: ev });
            }
        });
        picture.add_controller(drag);

        // Right-click = Back, Middle-click = Home
        let rclick = gtk::GestureClick::new();
        rclick.set_button(3);
        let tx_rc = input_tx.clone();
        rclick.connect_released(move |_, _, _, _| {
            let _ = tx_rc.send(ControlMsg::Input {
                event: InputEvent::Nav { action: "back".into() },
            });
        });
        picture.add_controller(rclick);

        let mclick = gtk::GestureClick::new();
        mclick.set_button(2);
        let tx_mc = input_tx.clone();
        mclick.connect_released(move |_, _, _, _| {
            let _ = tx_mc.send(ControlMsg::Input {
                event: InputEvent::Nav { action: "home".into() },
            });
        });
        picture.add_controller(mclick);

        // Scroll wheel -> phone scroll
        let scroll = gtk::EventControllerScroll::new(gtk::EventControllerScrollFlags::BOTH_AXES);
        let tx_sc = input_tx.clone();
        scroll.connect_scroll(move |_, dx, dy| {
            let _ = tx_sc.send(ControlMsg::Input {
                event: InputEvent::Scroll {
                    x: 0.5,
                    y: 0.5,
                    dx: dx as f32,
                    dy: dy as f32,
                },
            });
            glib::Propagation::Stop
        });
        picture.add_controller(scroll);

        // Keyboard shortcuts & typing -> phone input
        let key_ctrl = gtk::EventControllerKey::new();
        let tx_key = input_tx.clone();
        let win_key = win.clone();
        key_ctrl.connect_key_pressed(move |_, keyval, _, mods| {
            if keyval == gdk::Key::F11 {
                if win_key.is_fullscreen() {
                    win_key.unfullscreen();
                } else {
                    win_key.fullscreen();
                }
                return glib::Propagation::Stop;
            }
            if mods.contains(gdk::ModifierType::CONTROL_MASK) && keyval == gdk::Key::v {
                if let Ok(out) = Command::new("wl-paste")
                    .args(["--no-newline", "--type", "text/plain"])
                    .output()
                {
                    if out.status.success() {
                        let text = String::from_utf8_lossy(&out.stdout).to_string();
                        if !text.is_empty() {
                            let _ = tx_key.send(ControlMsg::Input {
                                event: InputEvent::Text { text },
                            });
                        }
                    }
                }
                return glib::Propagation::Stop;
            }
            let special = match keyval {
                gdk::Key::BackSpace => Some("backspace"),
                gdk::Key::Return | gdk::Key::KP_Enter => Some("enter"),
                gdk::Key::Escape => Some("escape"),
                gdk::Key::Tab => Some("tab"),
                gdk::Key::Up => Some("up"),
                gdk::Key::Down => Some("down"),
                gdk::Key::Left => Some("left"),
                gdk::Key::Right => Some("right"),
                _ => None,
            };
            if let Some(k) = special {
                let _ = tx_key.send(ControlMsg::Input {
                    event: InputEvent::Key { key: k.into() },
                });
                return glib::Propagation::Stop;
            }
            if let Some(ch) = keyval.to_unicode() {
                if !ch.is_control() && !mods.contains(gdk::ModifierType::CONTROL_MASK) {
                    let _ = tx_key.send(ControlMsg::Input {
                        event: InputEvent::Text { text: ch.to_string() },
                    });
                    return glib::Propagation::Stop;
                }
            }
            glib::Propagation::Proceed
        });
        win.add_controller(key_ctrl);

        // ---- Multi-MIME DropTarget on root (works even before mirror / over overlays) ----
        let drop_target = gtk::DropTarget::builder()
            .actions(gdk::DragAction::COPY | gdk::DragAction::MOVE)
            .build();
        drop_target.set_types(&[
            gdk::FileList::static_type(),
            gio::File::static_type(),
            String::static_type(),
        ]);
        drop_target.set_propagation_phase(gtk::PropagationPhase::Capture);
        {
            let scrim = drop_scrim.clone();
            drop_target.connect_enter(move |_, _, _| {
                scrim.set_visible(true);
                gdk::DragAction::COPY
            });
        }
        {
            let scrim = drop_scrim.clone();
            drop_target.connect_motion(move |_, _, _| {
                scrim.set_visible(true);
                gdk::DragAction::COPY
            });
        }
        {
            let scrim = drop_scrim.clone();
            drop_target.connect_leave(move |_| {
                scrim.set_visible(false);
            });
        }
        {
            let scrim = drop_scrim.clone();
            let dev_drop = args.device.clone();
            let status_drop = status_text.clone();
            drop_target.connect_drop(move |_, value, _, _| {
                scrim.set_visible(false);
                let mut paths: Vec<PathBuf> = Vec::new();
                if let Ok(list) = value.get::<gdk::FileList>() {
                    for f in list.files() {
                        if let Some(p) = f.path() {
                            collect_send_paths(&p, &mut paths);
                        }
                    }
                } else if let Ok(file) = value.get::<gio::File>() {
                    if let Some(p) = file.path() {
                        collect_send_paths(&p, &mut paths);
                    }
                } else if let Ok(uri_list) = value.get::<String>() {
                    for line in uri_list.lines() {
                        let l = line.trim();
                        if l.is_empty() || l.starts_with('#') {
                            continue;
                        }
                        if let Some(p) = gio::File::for_uri(l).path() {
                            collect_send_paths(&p, &mut paths);
                        }
                    }
                }
                paths.retain(|p| p.is_file());
                if paths.is_empty() {
                    return false;
                }
                let count = paths.len();
                let label = if count == 1 {
                    paths[0]
                        .file_name()
                        .and_then(|s| s.to_str())
                        .unwrap_or("file")
                        .to_string()
                } else {
                    format!("{count} files")
                };
                *status_drop.lock().unwrap() = format!("Sending {label}…");
                let dev = dev_drop.clone();
                let st = status_drop.clone();
                std::thread::spawn(move || {
                    for p in paths {
                        let _ = send_local_cmd_sync(
                            &LocalCmd::SendFile {
                                device_id: dev.clone(),
                                path: p.to_string_lossy().to_string(),
                            },
                            60,
                        );
                    }
                    *st.lock().unwrap() = format!("Sent {label} to phone");
                });
                true
            });
        }
        root_box.add_controller(drop_target);

        // ---- Sleek bottom symbolic navigation & utility toolbar ----
        let bar_wrap = gtk::Box::new(gtk::Orientation::Horizontal, 0);
        bar_wrap.add_css_class("phone-bar-wrap");
        bar_wrap.set_hexpand(true);

        let bar = gtk::Box::new(gtk::Orientation::Horizontal, 3);
        bar.set_halign(gtk::Align::Center);
        bar.set_hexpand(true);

        let nav_group = [
            ("go-previous-symbolic", "Back (Right-click)", "back"),
            ("go-home-symbolic", "Home (Middle-click)", "home"),
            ("view-grid-symbolic", "Recents", "recents"),
        ];
        for (icon, tip, act) in nav_group {
            let btn = icon_btn(icon, tip);
            let tx = input_tx.clone();
            let action = act.to_string();
            btn.connect_clicked(move |_| {
                let _ = tx.send(ControlMsg::Input {
                    event: InputEvent::Nav { action: action.clone() },
                });
            });
            bar.append(&btn);
        }

        let sep1 = gtk::Box::new(gtk::Orientation::Vertical, 0);
        sep1.add_css_class("phone-sep");
        bar.append(&sep1);

        let hw_group = [
            ("audio-volume-low-symbolic", "Volume Down", "vol_down"),
            ("audio-volume-high-symbolic", "Volume Up", "vol_up"),
            ("system-lock-screen-symbolic", "Lock Phone", "lock"),
        ];
        for (icon, tip, act) in hw_group {
            let btn = icon_btn(icon, tip);
            let tx = input_tx.clone();
            let action = act.to_string();
            btn.connect_clicked(move |_| {
                let _ = tx.send(ControlMsg::Input {
                    event: InputEvent::Nav { action: action.clone() },
                });
            });
            bar.append(&btn);
        }

        let sep2 = gtk::Box::new(gtk::Orientation::Vertical, 0);
        sep2.add_css_class("phone-sep");
        bar.append(&sep2);

        let fit_btn = icon_btn("zoom-fit-best-symbolic", "Snap Window to Phone Aspect");
        {
            let win_fit = win.clone();
            let dims_fit = cur_dims.clone();
            let ho_fit = hub_open.clone();
            fit_btn.connect_clicked(move |_| {
                let (fw, fh) = dims_fit.get();
                if fw > 0 && fh > 0 {
                    resize_window_for_aspect(&win_fit, fw, fh, ho_fit.get());
                }
            });
        }
        bar.append(&fit_btn);

        let shot_btn = icon_btn("camera-photo-symbolic", "Save Phone Screenshot (or drag Grab Frame chip)");
        {
            let tex_shot = cur_texture.clone();
            let status_shot = status_text.clone();
            shot_btn.connect_clicked(move |_| {
                if let Some(ref tex) = *tex_shot.borrow() {
                    let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
                    let dir = PathBuf::from(&home).join("Pictures").join("Screenshots");
                    let _ = fs::create_dir_all(&dir);
                    let ts = std::time::SystemTime::now()
                        .duration_since(std::time::UNIX_EPOCH)
                        .map(|d| d.as_secs())
                        .unwrap_or(0);
                    let out = dir.join(format!("sea-phone-{ts}.png"));
                    if tex.save_to_png(&out).is_ok() {
                        *status_shot.lock().unwrap() = "Screenshot saved".into();
                        let _ = Command::new("notify-send")
                            .args(["-a", "Sea Phone", "Phone screenshot saved", &out.to_string_lossy()])
                            .spawn();
                    }
                }
            });
        }
        bar.append(&shot_btn);

        let mute_btn = icon_btn(
            if args.audio { "audio-speakers-symbolic" } else { "audio-volume-muted-symbolic" },
            "Toggle Phone Audio",
        );
        if args.audio {
            mute_btn.add_css_class("active-toggle");
        }
        let muted_btn = audio_muted.clone();
        mute_btn.connect_clicked(move |b| {
            let now = !muted_btn.load(Ordering::Relaxed);
            muted_btn.store(now, Ordering::Relaxed);
            b.set_icon_name(if now { "audio-volume-muted-symbolic" } else { "audio-speakers-symbolic" });
            if now {
                b.remove_css_class("active-toggle");
            } else {
                b.add_css_class("active-toggle");
            }
        });
        bar.append(&mute_btn);

        bar_wrap.append(&bar);
        root_box.append(&bar_wrap);
        win.set_child(Some(&root_box));
        win.present();
    });

    app.run_with_args::<&str>(&[]);
}
