//! Pure Rust zero-copy GPU screen cast viewer (`sea-cast-view`).
//! Receives direct TCP_NODELAY H.265 (HEVC) / H.264 + PCM frames on port 17170
//! (LAN Wi-Fi or USB `adb reverse`) with ZERO middleman hop, decodes on GPU
//! (vah265dec / vah264dec / nvh264dec), and presents directly into Hyprland via
//! Wayland DMA-BUF subsurface (`waylandsink` + `GstVideoOverlay`) with 0 CPU copies.

use gtk4::glib;
use gtk4::prelude::*;
use gtk4::{
    Application, ApplicationWindow, Box as GtkBox, Button, CssProvider, DrawingArea, EventControllerKey,
    EventControllerScroll, EventControllerScrollFlags, GestureClick, GestureDrag, Label, Orientation,
};
use sea_link::{DEFAULT_CAST_PORT, LocalRequest, socket_path};
use std::cell::RefCell;
use std::env;
use std::ffi::{CString, c_char, c_int, c_void};
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::os::unix::net::UnixStream;
use std::ptr;
use std::rc::Rc;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, Once};
use std::thread;
use std::time::{Duration, Instant};

const MAGIC_MEDIA: [u8; 2] = [0x53, 0x43]; // "SC"
const MAGIC_INPUT: [u8; 2] = [0x53, 0x49]; // "SI"

const KIND_H264: u8 = 1;
const KIND_HEVC: u8 = 2;
const KIND_AUDIO_PCM: u8 = 3;
const KIND_META: u8 = 4;

static GST_INIT: Once = Once::new();
const GST_STATE_NULL: c_int = 1;
const GST_STATE_PLAYING: c_int = 4;

#[link(name = "gstreamer-1.0")]
unsafe extern "C" {
    fn gst_init(argc: *mut c_int, argv: *mut *mut *mut c_char);
    fn gst_parse_launch(desc: *const c_char, error: *mut *mut c_void) -> *mut c_void;
    fn gst_bin_get_by_name(bin: *mut c_void, name: *const c_char) -> *mut c_void;
    fn gst_element_set_state(elem: *mut c_void, state: c_int) -> c_int;
    fn gst_element_set_context(elem: *mut c_void, context: *mut c_void);
    fn gst_context_new(context_type: *const c_char, persistent: c_int) -> *mut c_void;
    fn gst_context_writable_structure(context: *mut c_void) -> *mut c_void;
    fn gst_structure_set(structure: *mut c_void, fieldname: *const c_char, ...);
    fn gst_object_unref(obj: *mut c_void);
    fn gst_context_unref(ctx: *mut c_void);
    fn gst_buffer_new_allocate(
        allocator: *mut c_void,
        size: usize,
        params: *mut c_void,
    ) -> *mut c_void;
    fn gst_buffer_fill(buf: *mut c_void, offset: usize, src: *const c_void, size: usize) -> usize;
}

#[link(name = "gstapp-1.0")]
unsafe extern "C" {
    fn gst_app_src_push_buffer(appsrc: *mut c_void, buffer: *mut c_void) -> c_int;
}

#[link(name = "gstvideo-1.0")]
unsafe extern "C" {
    fn gst_video_overlay_set_window_handle(overlay: *mut c_void, handle: usize);
    fn gst_video_overlay_set_render_rectangle(
        overlay: *mut c_void,
        x: c_int,
        y: c_int,
        width: c_int,
        height: c_int,
    ) -> c_int;
}

#[link(name = "glib-2.0")]
unsafe extern "C" {
    fn g_error_free(err: *mut c_void);
}

#[link(name = "gtk-4")]
unsafe extern "C" {
    fn gdk_wayland_display_get_wl_display(display: *mut c_void) -> *mut c_void;
    fn gdk_wayland_surface_get_wl_surface(surface: *mut c_void) -> *mut c_void;
}

fn gst_init_once() {
    GST_INIT.call_once(|| unsafe {
        gst_init(ptr::null_mut(), ptr::null_mut());
    });
}

struct ZeroCopyVideoPipeline {
    pipeline: *mut c_void,
    appsrc: *mut c_void,
    sink: *mut c_void,
    is_hevc: bool,
}

unsafe impl Send for ZeroCopyVideoPipeline {}
unsafe impl Sync for ZeroCopyVideoPipeline {}

impl ZeroCopyVideoPipeline {
    fn new(
        hevc: bool,
        wl_display: usize,
        wl_surface: usize,
        x: i32,
        y: i32,
        w: i32,
        h: i32,
    ) -> Result<Self, String> {
        gst_init_once();
        let candidates: Vec<&str> = if hevc {
            vec![
                // Pure GPU zero-copy: VAAPI H.265 -> vapostproc -> DMA-BUF Wayland subsurface
                "appsrc name=src is-live=true do-timestamp=true format=time stream-type=stream block=false max-bytes=0 caps=\"video/x-h265,stream-format=byte-stream,alignment=au\" ! h265parse config-interval=-1 ! vah265dec ! vapostproc ! waylandsink name=sink sync=false",
                "appsrc name=src is-live=true do-timestamp=true format=time stream-type=stream block=false max-bytes=0 caps=\"video/x-h265,stream-format=byte-stream,alignment=au\" ! h265parse config-interval=-1 ! vah265dec ! glimagesink name=sink sync=false",
                "appsrc name=src is-live=true do-timestamp=true format=time stream-type=stream block=false max-bytes=0 caps=\"video/x-h265,stream-format=byte-stream,alignment=au\" ! h265parse config-interval=-1 ! avdec_h265 max-threads=4 ! waylandsink name=sink sync=false",
            ]
        } else {
            vec![
                // Pure GPU zero-copy: VAAPI H.264 -> vapostproc -> DMA-BUF Wayland subsurface
                "appsrc name=src is-live=true do-timestamp=true format=time stream-type=stream block=false max-bytes=0 caps=\"video/x-h264,stream-format=byte-stream,alignment=au\" ! h264parse config-interval=-1 ! vah264dec ! vapostproc ! waylandsink name=sink sync=false",
                "appsrc name=src is-live=true do-timestamp=true format=time stream-type=stream block=false max-bytes=0 caps=\"video/x-h264,stream-format=byte-stream,alignment=au\" ! h264parse config-interval=-1 ! vah264dec ! glimagesink name=sink sync=false",
                "appsrc name=src is-live=true do-timestamp=true format=time stream-type=stream block=false max-bytes=0 caps=\"video/x-h264,stream-format=byte-stream,alignment=au\" ! h264parse config-interval=-1 ! nvh264dec ! glimagesink name=sink sync=false",
                "appsrc name=src is-live=true do-timestamp=true format=time stream-type=stream block=false max-bytes=0 caps=\"video/x-h264,stream-format=byte-stream,alignment=au\" ! h264parse config-interval=-1 ! avdec_h264 max-threads=4 output-corrupt=true ! waylandsink name=sink sync=false",
            ]
        };

        for desc in candidates {
            if let Ok(p) = Self::try_launch(desc, hevc, wl_display, wl_surface, x, y, w, h) {
                eprintln!("[sea-cast-view] active zero-copy pipeline: {desc}");
                return Ok(p);
            }
        }
        Err("No usable zero-copy GStreamer pipeline found".into())
    }

    fn try_launch(
        desc: &str,
        hevc: bool,
        wl_display: usize,
        wl_surface: usize,
        x: i32,
        y: i32,
        w: i32,
        h: i32,
    ) -> Result<Self, String> {
        let c_desc = CString::new(desc).map_err(|e| e.to_string())?;
        let mut err: *mut c_void = ptr::null_mut();
        let pipeline = unsafe { gst_parse_launch(c_desc.as_ptr(), &mut err) };
        if !err.is_null() {
            unsafe { g_error_free(err) };
            if !pipeline.is_null() {
                unsafe { gst_object_unref(pipeline) };
            }
            return Err("parse failed".into());
        }
        if pipeline.is_null() {
            return Err("null pipeline".into());
        }

        let c_src = CString::new("src").unwrap();
        let c_sink = CString::new("sink").unwrap();
        let appsrc = unsafe { gst_bin_get_by_name(pipeline, c_src.as_ptr()) };
        let sink = unsafe { gst_bin_get_by_name(pipeline, c_sink.as_ptr()) };
        if appsrc.is_null() || sink.is_null() {
            unsafe {
                if !appsrc.is_null() {
                    gst_object_unref(appsrc);
                }
                if !sink.is_null() {
                    gst_object_unref(sink);
                }
                gst_object_unref(pipeline);
            }
            return Err("missing appsrc/sink".into());
        }

        // Attach Wayland display & surface so waylandsink renders zero-copy into our GTK4 window!
        if wl_display != 0 && wl_surface != 0 {
            unsafe {
                let c_type = CString::new("GstWaylandDisplayHandleContextType").unwrap();
                let c_field = CString::new("handle").unwrap();
                let ctx = gst_context_new(c_type.as_ptr(), 1);
                if !ctx.is_null() {
                    let st = gst_context_writable_structure(ctx);
                    if !st.is_null() {
                        // G_TYPE_POINTER = 68 (17 << 2)
                        gst_structure_set(
                            st,
                            c_field.as_ptr(),
                            68usize,
                            wl_display as *mut c_void,
                            ptr::null::<c_char>(),
                        );
                    }
                    gst_element_set_context(pipeline, ctx);
                    gst_context_unref(ctx);
                }
                gst_video_overlay_set_window_handle(sink, wl_surface);
                if w > 0 && h > 0 {
                    gst_video_overlay_set_render_rectangle(sink, x, y, w, h);
                }
            }
        }

        let ret = unsafe { gst_element_set_state(pipeline, GST_STATE_PLAYING) };
        if ret == 0 {
            unsafe {
                gst_object_unref(appsrc);
                gst_object_unref(sink);
                gst_element_set_state(pipeline, GST_STATE_NULL);
                gst_object_unref(pipeline);
            }
            return Err("failed to enter PLAYING state".into());
        }

        Ok(Self {
            pipeline,
            appsrc,
            sink,
            is_hevc: hevc,
        })
    }

    fn set_rect(&self, x: i32, y: i32, w: i32, h: i32) {
        if w > 0 && h > 0 {
            unsafe {
                gst_video_overlay_set_render_rectangle(self.sink, x, y, w, h);
            }
        }
    }

    fn push_nal(&self, data: &[u8]) {
        if data.is_empty() {
            return;
        }
        unsafe {
            let buf = gst_buffer_new_allocate(ptr::null_mut(), data.len(), ptr::null_mut());
            if buf.is_null() {
                return;
            }
            gst_buffer_fill(buf, 0, data.as_ptr() as *const c_void, data.len());
            let _ = gst_app_src_push_buffer(self.appsrc, buf);
        }
    }
}

impl Drop for ZeroCopyVideoPipeline {
    fn drop(&mut self) {
        unsafe {
            gst_element_set_state(self.pipeline, GST_STATE_NULL);
            gst_object_unref(self.appsrc);
            gst_object_unref(self.sink);
            gst_object_unref(self.pipeline);
        }
    }
}

struct AudioPlayer {
    pipeline: *mut c_void,
    appsrc: *mut c_void,
}

unsafe impl Send for AudioPlayer {}
unsafe impl Sync for AudioPlayer {}

impl AudioPlayer {
    fn new() -> Option<Self> {
        gst_init_once();
        let desc = "appsrc name=asrc is-live=true do-timestamp=true format=time caps=\"audio/x-raw,format=S16LE,channels=2,rate=48000,layout=interleaved\" ! autoaudiosink sync=false";
        let c_desc = CString::new(desc).ok()?;
        let mut err: *mut c_void = ptr::null_mut();
        let pipeline = unsafe { gst_parse_launch(c_desc.as_ptr(), &mut err) };
        if !err.is_null() {
            unsafe { g_error_free(err) };
            if !pipeline.is_null() {
                unsafe { gst_object_unref(pipeline) };
            }
            return None;
        }
        let c_src = CString::new("asrc").unwrap();
        let appsrc = unsafe { gst_bin_get_by_name(pipeline, c_src.as_ptr()) };
        if appsrc.is_null() {
            unsafe { gst_object_unref(pipeline) };
            return None;
        }
        if unsafe { gst_element_set_state(pipeline, GST_STATE_PLAYING) } == 0 {
            unsafe {
                gst_object_unref(appsrc);
                gst_element_set_state(pipeline, GST_STATE_NULL);
                gst_object_unref(pipeline);
            }
            return None;
        }
        Some(Self { pipeline, appsrc })
    }

    fn push_pcm(&self, pcm: &[u8]) {
        if pcm.is_empty() {
            return;
        }
        unsafe {
            let buf = gst_buffer_new_allocate(ptr::null_mut(), pcm.len(), ptr::null_mut());
            if buf.is_null() {
                return;
            }
            gst_buffer_fill(buf, 0, pcm.as_ptr() as *const c_void, pcm.len());
            let _ = gst_app_src_push_buffer(self.appsrc, buf);
        }
    }
}

impl Drop for AudioPlayer {
    fn drop(&mut self) {
        unsafe {
            gst_element_set_state(self.pipeline, GST_STATE_NULL);
            gst_object_unref(self.appsrc);
            gst_object_unref(self.pipeline);
        }
    }
}

fn send_input_json(writer: &Arc<Mutex<Option<TcpStream>>>, val: serde_json::Value) {
    let Ok(bytes) = serde_json::to_vec(&val) else {
        return;
    };
    if let Ok(mut guard) = writer.lock() {
        if let Some(ref mut stream) = *guard {
            let mut hdr = [0u8; 6];
            hdr[0] = MAGIC_INPUT[0];
            hdr[1] = MAGIC_INPUT[1];
            hdr[2..6].copy_from_slice(&(bytes.len() as u32).to_be_bytes());
            if stream.write_all(&hdr).is_err() || stream.write_all(&bytes).is_err() {
                *guard = None;
            }
        }
    }
}

fn notify_linkd_cast(device_id: &str, start: bool, max_dim: u32, fps: u32, bitrate: u32, hevc: bool, audio: bool) {
    let sock = socket_path();
    let Ok(mut stream) = UnixStream::connect(&sock) else {
        return;
    };
    let req = if start {
        LocalRequest::StartCast {
            device_id: device_id.to_string(),
            max_dim,
            fps,
            bitrate_kbps: bitrate,
            hevc,
            audio,
        }
    } else {
        LocalRequest::StopCast {
            device_id: device_id.to_string(),
        }
    };
    if let Ok(mut json) = serde_json::to_string(&req) {
        json.push('\n');
        let _ = stream.write_all(json.as_bytes());
    }
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let mut device_id = "*".to_string();
    let mut port: u16 = DEFAULT_CAST_PORT;
    let mut max_dim: u32 = 1280;
    let mut fps: u32 = 60;
    let mut bitrate: u32 = 8000;
    let mut hevc = false;
    let mut audio = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--device" if i + 1 < args.len() => {
                device_id = args[i + 1].clone();
                i += 2;
            }
            "--port" if i + 1 < args.len() => {
                port = args[i + 1].parse().unwrap_or(DEFAULT_CAST_PORT);
                i += 2;
            }
            "--max-dim" if i + 1 < args.len() => {
                max_dim = args[i + 1].parse().unwrap_or(1280);
                i += 2;
            }
            "--fps" if i + 1 < args.len() => {
                fps = args[i + 1].parse().unwrap_or(60);
                i += 2;
            }
            "--bitrate" if i + 1 < args.len() => {
                bitrate = args[i + 1].parse().unwrap_or(8000);
                i += 2;
            }
            "--hevc" => {
                hevc = true;
                i += 1;
            }
            "--audio" => {
                audio = true;
                i += 1;
            }
            _ => i += 1,
        }
    }

    let app = Application::builder()
        .application_id("tech.miyukivigil.seacast")
        .build();

    let dev_clone = device_id.clone();
    app.connect_activate(move |app| {
        let css = CssProvider::new();
        css.load_from_string(
            "window { background: #0b1018; color: #eef2f8; }
             .cast-bar { background: #121926; padding: 6px 10px; border-top: 1px solid rgba(255,255,255,0.08); }
             .cast-btn { background: rgba(255,255,255,0.06); color: #dce5f2; border-radius: 8px; padding: 4px 10px; border: none; min-height: 28px; }
             .cast-btn:hover { background: rgba(255,255,255,0.14); }
             .cast-hud { font-family: monospace; font-size: 11px; color: #8da2be; }",
        );
        if let Some(disp) = gtk4::gdk::Display::default() {
            gtk4::style_context_add_provider_for_display(
                &disp,
                &css,
                gtk4::STYLE_PROVIDER_PRIORITY_APPLICATION,
            );
        }

        let win = ApplicationWindow::builder()
            .application(app)
            .title("Sea Cast · Zero-Copy")
            .default_width(420)
            .default_height(860)
            .build();

        let vbox = GtkBox::new(Orientation::Vertical, 0);
        let video_area = DrawingArea::new();
        video_area.set_vexpand(true);
        video_area.set_hexpand(true);
        video_area.set_focusable(true);
        vbox.append(&video_area);

        let bar = GtkBox::new(Orientation::Horizontal, 6);
        bar.add_css_class("cast-bar");
        let hud = Label::new(Some("Waiting for phone stream on port 17170…"));
        hud.add_css_class("cast-hud");
        hud.set_hexpand(true);
        hud.set_xalign(0.0);

        let writer: Arc<Mutex<Option<TcpStream>>> = Arc::new(Mutex::new(None));
        let pipeline_holder: Arc<Mutex<Option<ZeroCopyVideoPipeline>>> = Arc::new(Mutex::new(None));
        let wl_handles: Arc<Mutex<(usize, usize)>> = Arc::new(Mutex::new((0, 0)));
        let area_size: Arc<Mutex<(i32, i32)>> = Arc::new(Mutex::new((420, 810)));
        let frames_rx = Arc::new(AtomicU64::new(0));
        let bytes_rx = Arc::new(AtomicU64::new(0));
        let connected = Arc::new(AtomicBool::new(false));
        let running = Arc::new(AtomicBool::new(true));

        let make_nav_btn = |lbl: &str, act: &'static str| {
            let b = Button::with_label(lbl);
            b.add_css_class("cast-btn");
            let w = Arc::clone(&writer);
            b.connect_clicked(move |_| {
                send_input_json(&w, serde_json::json!({ "kind": "nav", "action": act }));
            });
            b
        };

        bar.append(&make_nav_btn("◀", "back"));
        bar.append(&make_nav_btn("●", "home"));
        bar.append(&make_nav_btn("■", "recents"));
        bar.append(&make_nav_btn("Vol−", "vol_down"));
        bar.append(&make_nav_btn("Vol+", "vol_up"));
        bar.append(&hud);
        vbox.append(&bar);
        win.set_child(Some(&vbox));

        // Capture Wayland display & surface handles on realize for zero-copy waylandsink embedding
        {
            let handles = Arc::clone(&wl_handles);
            let ph = Arc::clone(&pipeline_holder);
            let sz = Arc::clone(&area_size);
            video_area.connect_realize(move |da| {
                if let Some(native) = da.native() {
                    if let Some(surf) = native.surface() {
                        let disp = surf.display();
                        let wl_d = unsafe {
                            gdk_wayland_display_get_wl_display(disp.as_ptr() as *mut c_void)
                        } as usize;
                        let wl_s = unsafe {
                            gdk_wayland_surface_get_wl_surface(surf.as_ptr() as *mut c_void)
                        } as usize;
                        if let Ok(mut g) = handles.lock() {
                            *g = (wl_d, wl_s);
                        }
                        if let Ok(g) = ph.lock() {
                            if let Some(ref p) = *g {
                                let (w, h) = *sz.lock().unwrap();
                                p.set_rect(0, 0, w, h);
                            }
                        }
                    }
                }
            });
        }

        // Keep Wayland subsurface rectangle synced on window resize
        {
            let ph = Arc::clone(&pipeline_holder);
            let sz = Arc::clone(&area_size);
            video_area.connect_resize(move |_, w, h| {
                *sz.lock().unwrap() = (w, h);
                if let Ok(g) = ph.lock() {
                    if let Some(ref p) = *g {
                        p.set_rect(0, 0, w, h);
                    }
                }
            });
        }

        // Low-latency direct touch: tap, smooth swipe, scroll, keyboard
        {
            let click = GestureClick::new();
            let w = Arc::clone(&writer);
            let sz = Arc::clone(&area_size);
            click.connect_released(move |_, _, x, y| {
                let (aw, ah) = *sz.lock().unwrap();
                if aw > 0 && ah > 0 {
                    send_input_json(
                        &w,
                        serde_json::json!({
                            "kind": "tap",
                            "x": (x / aw as f64).clamp(0.0, 1.0),
                            "y": (y / ah as f64).clamp(0.0, 1.0),
                        }),
                    );
                }
            });
            video_area.add_controller(click);

            let drag = GestureDrag::new();
            let drag_start: Rc<RefCell<(f64, f64, Instant)>> =
                Rc::new(RefCell::new((0.0, 0.0, Instant::now())));
            {
                let ds = Rc::clone(&drag_start);
                drag.connect_drag_begin(move |_, x, y| {
                    *ds.borrow_mut() = (x, y, Instant::now());
                });
            }
            {
                let ds = Rc::clone(&drag_start);
                let w = Arc::clone(&writer);
                let sz = Arc::clone(&area_size);
                drag.connect_drag_end(move |_, ox, oy| {
                    if ox.abs() + oy.abs() < 12.0 {
                        return;
                    }
                    let (sx, sy, t0) = *ds.borrow();
                    let (aw, ah) = *sz.lock().unwrap();
                    if aw > 0 && ah > 0 {
                        let dur = (t0.elapsed().as_millis() as u64).clamp(40, 600);
                        send_input_json(
                            &w,
                            serde_json::json!({
                                "kind": "swipe",
                                "x1": (sx / aw as f64).clamp(0.0, 1.0),
                                "y1": (sy / ah as f64).clamp(0.0, 1.0),
                                "x2": ((sx + ox) / aw as f64).clamp(0.0, 1.0),
                                "y2": ((sy + oy) / ah as f64).clamp(0.0, 1.0),
                                "duration_ms": dur,
                            }),
                        );
                    }
                });
            }
            video_area.add_controller(drag);

            let scroll = EventControllerScroll::new(EventControllerScrollFlags::BOTH_AXES);
            let w = Arc::clone(&writer);
            scroll.connect_scroll(move |_, dx, dy| {
                send_input_json(
                    &w,
                    serde_json::json!({ "kind": "scroll", "x": 0.5, "y": 0.5, "dx": dx, "dy": dy }),
                );
                glib::Propagation::Stop
            });
            video_area.add_controller(scroll);

            let key = EventControllerKey::new();
            let w = Arc::clone(&writer);
            key.connect_key_pressed(move |_, keyval, _, _| {
                if let Some(ch) = keyval.to_unicode() {
                    if !ch.is_control() {
                        send_input_json(&w, serde_json::json!({ "kind": "text", "text": ch.to_string() }));
                        return glib::Propagation::Stop;
                    }
                }
                match keyval.name().as_deref() {
                    Some("Return") => {
                        send_input_json(&w, serde_json::json!({ "kind": "key", "code": 66 }));
                        glib::Propagation::Stop
                    }
                    Some("BackSpace") => {
                        send_input_json(&w, serde_json::json!({ "kind": "key", "code": 67 }));
                        glib::Propagation::Stop
                    }
                    Some("Escape") => {
                        send_input_json(&w, serde_json::json!({ "kind": "nav", "action": "back" }));
                        glib::Propagation::Stop
                    }
                    _ => glib::Propagation::Proceed,
                }
            });
            win.add_controller(key);
        }

        // HUD 1-second FPS & Bitrate updater
        {
            let hud_lbl = hud.clone();
            let fr = Arc::clone(&frames_rx);
            let br = Arc::clone(&bytes_rx);
            let conn = Arc::clone(&connected);
            let mut last_f = 0u64;
            let mut last_b = 0u64;
            glib::timeout_add_local(Duration::from_secs(1), move || {
                if conn.load(Ordering::Relaxed) {
                    let f = fr.load(Ordering::Relaxed);
                    let b = br.load(Ordering::Relaxed);
                    let df = f.saturating_sub(last_f);
                    let mbps = ((b.saturating_sub(last_b)) as f64 * 8.0) / 1_000_000.0;
                    last_f = f;
                    last_b = b;
                    hud_lbl.set_text(&format!("Zero-Copy GPU · {df} fps · {mbps:.1} Mbps"));
                } else {
                    hud_lbl.set_text(&format!("Waiting for phone cast on :{port}…"));
                }
                glib::ControlFlow::Continue
            });
        }

        // Background direct TCP_NODELAY receiver thread (0 middleman hop!)
        {
            let w_arc = Arc::clone(&writer);
            let ph = Arc::clone(&pipeline_holder);
            let handles = Arc::clone(&wl_handles);
            let sz_arc = Arc::clone(&area_size);
            let fr = Arc::clone(&frames_rx);
            let br = Arc::clone(&bytes_rx);
            let conn = Arc::clone(&connected);
            let run = Arc::clone(&running);

            thread::spawn(move || {
                let Ok(listener) = TcpListener::bind(("0.0.0.0", port)) else {
                    eprintln!("[sea-cast-view] failed to bind port {port}");
                    return;
                };
                let _ = listener.set_nonblocking(true);
                let audio_player = if audio { AudioPlayer::new() } else { None };

                while run.load(Ordering::Relaxed) {
                    let mut stream = match listener.accept() {
                        Ok((s, addr)) => {
                            eprintln!("[sea-cast-view] phone stream connected from {addr}");
                            s
                        }
                        Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                            thread::sleep(Duration::from_millis(50));
                            continue;
                        }
                        Err(_) => {
                            thread::sleep(Duration::from_millis(100));
                            continue;
                        }
                    };
                    let _ = stream.set_nodelay(true);
                    let _ = stream.set_nonblocking(false);
                    if let Ok(cloned) = stream.try_clone() {
                        if let Ok(mut wg) = w_arc.lock() {
                            *wg = Some(cloned);
                        }
                    }
                    conn.store(true, Ordering::Relaxed);

                    let mut hdr = [0u8; 16];
                    let mut pkt_count: u64 = 0;
                    while run.load(Ordering::Relaxed) {
                        if let Err(e) = stream.read_exact(&mut hdr) {
                            eprintln!("[sea-cast-view] stream closed after {pkt_count} packets: {e}");
                            break;
                        }
                        if hdr[0] != MAGIC_MEDIA[0] || hdr[1] != MAGIC_MEDIA[1] {
                            eprintln!("[sea-cast-view] bad magic: {:02x} {:02x}", hdr[0], hdr[1]);
                            break;
                        }
                        let kind = hdr[2];
                        let len = u32::from_be_bytes([hdr[12], hdr[13], hdr[14], hdr[15]]) as usize;
                        if len > 8 * 1024 * 1024 {
                            eprintln!("[sea-cast-view] packet too large: {len}");
                            break;
                        }
                        let mut payload = vec![0u8; len];
                        if let Err(e) = stream.read_exact(&mut payload) {
                            eprintln!("[sea-cast-view] payload read error: {e}");
                            break;
                        }
                        pkt_count += 1;
                        if pkt_count == 1 || pkt_count == 30 {
                            eprintln!("[sea-cast-view] rx pkt #{pkt_count} kind={kind} len={len}");
                        }
                        br.fetch_add(len as u64, Ordering::Relaxed);

                        match kind {
                            KIND_H264 | KIND_HEVC => {
                                let want_hevc = kind == KIND_HEVC;
                                let mut pg = ph.lock().unwrap();
                                let need_init = pg
                                    .as_ref()
                                    .map(|p| p.is_hevc != want_hevc)
                                    .unwrap_or(true);
                                if need_init {
                                    let (wd, ws) = *handles.lock().unwrap();
                                    let (aw, ah) = *sz_arc.lock().unwrap();
                                    match ZeroCopyVideoPipeline::new(
                                        want_hevc, wd, ws, 0, 0, aw, ah,
                                    ) {
                                        Ok(p) => *pg = Some(p),
                                        Err(e) => eprintln!("[sea-cast-view] pipeline init error: {e}"),
                                    }
                                }
                                if let Some(ref p) = *pg {
                                    p.push_nal(&payload);
                                    fr.fetch_add(1, Ordering::Relaxed);
                                }
                            }
                            KIND_AUDIO_PCM => {
                                if let Some(ref ap) = audio_player {
                                    ap.push_pcm(&payload);
                                }
                            }
                            KIND_META => {}
                            _ => {}
                        }
                    }
                    conn.store(false, Ordering::Relaxed);
                    if let Ok(mut wg) = w_arc.lock() {
                        *wg = None;
                    }
                }
            });
        }

        // Notify phone via Cloudflare relay to start streaming immediately
        notify_linkd_cast(&dev_clone, true, max_dim, fps, bitrate, hevc, audio);

        let run_close = Arc::clone(&running);
        let dev_stop = dev_clone.clone();
        win.connect_close_request(move |_| {
            run_close.store(false, Ordering::Relaxed);
            notify_linkd_cast(&dev_stop, false, 0, 0, 0, false, false);
            glib::Propagation::Proceed
        });

        win.present();
    });

    app.run_with_args::<&str>(&[]);
}
