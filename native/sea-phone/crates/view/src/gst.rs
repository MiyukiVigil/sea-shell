//! Minimal, zero-crate-dependency safe wrapper around system libgstreamer-1.0 + libgstapp-1.0
//! for in-process hardware VAAPI H.264 video decoding and Opus audio playback.

use std::ffi::{CString, c_char, c_int, c_void};
use std::ptr;
use std::sync::Once;

static GST_INIT: Once = Once::new();

#[repr(C)]
struct GstMapInfo {
    memory: *mut c_void,
    flags: u32,
    data: *mut u8,
    size: usize,
    maxsize: usize,
    user_data: [*mut c_void; 4],
    _gst_reserved: [*mut c_void; 4],
}

const GST_MAP_READ: u32 = 1;
const GST_STATE_NULL: c_int = 1;
const GST_STATE_PLAYING: c_int = 4;

#[link(name = "gstreamer-1.0")]
unsafe extern "C" {
    fn gst_init(argc: *mut c_int, argv: *mut *mut *mut c_char);
    fn gst_parse_launch(desc: *const c_char, error: *mut *mut c_void) -> *mut c_void;
    fn gst_bin_get_by_name(bin: *mut c_void, name: *const c_char) -> *mut c_void;
    fn gst_element_set_state(elem: *mut c_void, state: c_int) -> c_int;
    fn gst_object_unref(obj: *mut c_void);
    fn gst_mini_object_unref(obj: *mut c_void);
    fn gst_buffer_new_allocate(
        allocator: *mut c_void,
        size: usize,
        params: *mut c_void,
    ) -> *mut c_void;
    fn gst_buffer_fill(buf: *mut c_void, offset: usize, src: *const c_void, size: usize) -> usize;
    fn gst_buffer_map(buf: *mut c_void, info: *mut GstMapInfo, flags: u32) -> c_int;
    fn gst_buffer_unmap(buf: *mut c_void, info: *mut GstMapInfo);
    fn gst_sample_get_buffer(sample: *mut c_void) -> *mut c_void;
    fn gst_sample_get_caps(sample: *mut c_void) -> *mut c_void;
    fn gst_caps_get_structure(caps: *const c_void, index: u32) -> *const c_void;
    fn gst_structure_get_int(
        structure: *const c_void,
        fieldname: *const c_char,
        value: *mut c_int,
    ) -> c_int;
}

#[link(name = "gstapp-1.0")]
unsafe extern "C" {
    fn gst_app_src_push_buffer(appsrc: *mut c_void, buffer: *mut c_void) -> c_int;
    fn gst_app_sink_try_pull_sample(appsink: *mut c_void, timeout_ns: u64) -> *mut c_void;
}

#[link(name = "glib-2.0")]
unsafe extern "C" {
    fn g_error_free(err: *mut c_void);
}

pub fn init() {
    GST_INIT.call_once(|| unsafe {
        gst_init(ptr::null_mut(), ptr::null_mut());
    });
}

#[derive(Clone)]
pub struct DecodedFrame {
    pub width: i32,
    pub height: i32,
    /// BGRA/BGRx pixels matching vapostproc / MemoryFormat::B8g8r8x8 (no CPU swizzle).
    pub pixels: Vec<u8>,
}

pub struct H264Decoder {
    pipeline: *mut c_void,
    appsrc: *mut c_void,
    appsink: *mut c_void,
}

// GStreamer elements are internally thread-safe for push_buffer / try_pull_sample.
unsafe impl Send for H264Decoder {}
unsafe impl Sync for H264Decoder {}

impl H264Decoder {
    pub fn new() -> Result<Self, String> {
        init();
        let candidates = [
            // GPU VAAPI decode + vapostproc → BGRA (matches GTK MemoryFormat::B8g8r8x8, zero swizzle)
            "appsrc name=src is-live=true do-timestamp=true format=time stream-type=stream block=false max-bytes=0 caps=\"video/x-h264,stream-format=byte-stream,alignment=au\" ! h264parse config-interval=-1 ! vah264dec ! vapostproc ! video/x-raw,format=BGRA ! appsink name=sink sync=false drop=true max-buffers=1",
            "appsrc name=src is-live=true do-timestamp=true format=time stream-type=stream block=false max-bytes=0 caps=\"video/x-h264,stream-format=byte-stream,alignment=au\" ! h264parse config-interval=-1 ! vah264dec ! vapostproc ! video/x-raw,format=BGRx ! appsink name=sink sync=false drop=true max-buffers=1",
            // Hardware VAAPI decode + multithreaded videoconvert fallback
            "appsrc name=src is-live=true do-timestamp=true format=time stream-type=stream block=false max-bytes=0 caps=\"video/x-h264,stream-format=byte-stream,alignment=au\" ! h264parse config-interval=-1 ! vah264dec ! videoconvert n-threads=4 ! video/x-raw,format=BGRA ! appsink name=sink sync=false drop=true max-buffers=1",
            // FFmpeg software H.264 multithreaded fallback
            "appsrc name=src is-live=true do-timestamp=true format=time stream-type=stream block=false max-bytes=0 caps=\"video/x-h264,stream-format=byte-stream,alignment=au\" ! h264parse config-interval=-1 ! avdec_h264 max-threads=4 output-corrupt=true ! videoconvert n-threads=4 ! video/x-raw,format=BGRA ! appsink name=sink sync=false drop=true max-buffers=1",
            // OpenH264 fallback
            "appsrc name=src is-live=true do-timestamp=true format=time stream-type=stream block=false max-bytes=0 caps=\"video/x-h264,stream-format=byte-stream,alignment=au\" ! h264parse config-interval=-1 ! openh264dec ! videoconvert n-threads=4 ! video/x-raw,format=BGRA ! appsink name=sink sync=false drop=true max-buffers=1",
        ];

        for desc in candidates {
            if let Ok(dec) = Self::try_pipeline(desc) {
                return Ok(dec);
            }
        }
        Err("No usable GStreamer H.264 decoder found (tried vah264dec, avdec_h264, openh264dec)".into())
    }

    fn try_pipeline(desc: &str) -> Result<Self, String> {
        let c_desc = CString::new(desc).map_err(|e| e.to_string())?;
        let mut err: *mut c_void = ptr::null_mut();
        let pipeline = unsafe { gst_parse_launch(c_desc.as_ptr(), &mut err) };
        if !err.is_null() {
            unsafe { g_error_free(err) };
            if !pipeline.is_null() {
                unsafe { gst_object_unref(pipeline) };
            }
            return Err("pipeline parse failed".into());
        }
        if pipeline.is_null() {
            return Err("null pipeline".into());
        }
        let c_src = CString::new("src").unwrap();
        let c_sink = CString::new("sink").unwrap();
        let appsrc = unsafe { gst_bin_get_by_name(pipeline, c_src.as_ptr()) };
        let appsink = unsafe { gst_bin_get_by_name(pipeline, c_sink.as_ptr()) };
        if appsrc.is_null() || appsink.is_null() {
            unsafe {
                if !appsrc.is_null() { gst_object_unref(appsrc); }
                if !appsink.is_null() { gst_object_unref(appsink); }
                gst_object_unref(pipeline);
            }
            return Err("missing appsrc/appsink".into());
        }
        let ret = unsafe { gst_element_set_state(pipeline, GST_STATE_PLAYING) };
        if ret == 0 {
            unsafe {
                gst_object_unref(appsrc);
                gst_object_unref(appsink);
                gst_element_set_state(pipeline, GST_STATE_NULL);
                gst_object_unref(pipeline);
            }
            return Err("failed to start pipeline".into());
        }
        Ok(Self {
            pipeline,
            appsrc,
            appsink,
        })
    }

    pub fn push_h264(&self, data: &[u8]) {
        if data.is_empty() {
            return;
        }
        unsafe {
            let buf = gst_buffer_new_allocate(ptr::null_mut(), data.len(), ptr::null_mut());
            if buf.is_null() {
                return;
            }
            gst_buffer_fill(buf, 0, data.as_ptr() as *const c_void, data.len());
            // gst_app_src_push_buffer takes ownership of `buf`.
            let _ = gst_app_src_push_buffer(self.appsrc, buf);
        }
    }

    pub fn pull_frame(&self, timeout_ms: u64) -> Option<DecodedFrame> {
        unsafe {
            let sample = gst_app_sink_try_pull_sample(self.appsink, timeout_ms * 1_000_000);
            if sample.is_null() {
                return None;
            }
            let result = (|| {
                let caps = gst_sample_get_caps(sample);
                if caps.is_null() {
                    return None;
                }
                let st = gst_caps_get_structure(caps, 0);
                if st.is_null() {
                    return None;
                }
                let mut w: c_int = 0;
                let mut h: c_int = 0;
                let cw = CString::new("width").unwrap();
                let ch = CString::new("height").unwrap();
                if gst_structure_get_int(st, cw.as_ptr(), &mut w) == 0
                    || gst_structure_get_int(st, ch.as_ptr(), &mut h) == 0
                    || w <= 0
                    || h <= 0
                {
                    return None;
                }
                let buf = gst_sample_get_buffer(sample);
                if buf.is_null() {
                    return None;
                }
                let mut info: GstMapInfo = std::mem::zeroed();
                if gst_buffer_map(buf, &mut info, GST_MAP_READ) == 0 {
                    return None;
                }
                let expected = (w as usize) * (h as usize) * 4;
                let out = if !info.data.is_null() && info.size >= expected {
                    let slice = std::slice::from_raw_parts(info.data, expected);
                    Some(DecodedFrame {
                        width: w,
                        height: h,
                        pixels: slice.to_vec(),
                    })
                } else {
                    None
                };
                gst_buffer_unmap(buf, &mut info);
                out
            })();
            gst_mini_object_unref(sample);
            result
        }
    }
}

impl Drop for H264Decoder {
    fn drop(&mut self) {
        unsafe {
            gst_element_set_state(self.pipeline, GST_STATE_NULL);
            gst_object_unref(self.appsrc);
            gst_object_unref(self.appsink);
            gst_object_unref(self.pipeline);
        }
    }
}

pub struct AudioPlayer {
    pipeline: *mut c_void,
    appsrc: *mut c_void,
}

unsafe impl Send for AudioPlayer {}
unsafe impl Sync for AudioPlayer {}

impl AudioPlayer {
    pub fn new() -> Option<Self> {
        init();
        // Raw 48kHz stereo S16LE PCM or Opus playback directly to PipeWire
        let candidates = [
            "appsrc name=src is-live=true format=time caps=\"audio/x-raw,format=S16LE,layout=interleaved,rate=48000,channels=2\" ! audioconvert ! audioresample ! pipewiresink sync=false",
            "appsrc name=src is-live=true format=time caps=\"audio/x-raw,format=S16LE,layout=interleaved,rate=48000,channels=2\" ! audioconvert ! audioresample ! autoaudiosink sync=false",
        ];
        for desc in candidates {
            let c_desc = CString::new(desc).ok()?;
            let mut err: *mut c_void = ptr::null_mut();
            let pipeline = unsafe { gst_parse_launch(c_desc.as_ptr(), &mut err) };
            if !err.is_null() {
                unsafe { g_error_free(err) };
                if !pipeline.is_null() {
                    unsafe { gst_object_unref(pipeline) };
                }
                continue;
            }
            if pipeline.is_null() {
                continue;
            }
            let c_src = CString::new("src").unwrap();
            let appsrc = unsafe { gst_bin_get_by_name(pipeline, c_src.as_ptr()) };
            if appsrc.is_null() {
                unsafe { gst_object_unref(pipeline) };
                continue;
            }
            if unsafe { gst_element_set_state(pipeline, GST_STATE_PLAYING) } != 0 {
                return Some(Self { pipeline, appsrc });
            }
            unsafe {
                gst_object_unref(appsrc);
                gst_element_set_state(pipeline, GST_STATE_NULL);
                gst_object_unref(pipeline);
            }
        }
        None
    }

    pub fn push_pcm(&self, data: &[u8]) {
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

impl Drop for AudioPlayer {
    fn drop(&mut self) {
        unsafe {
            gst_element_set_state(self.pipeline, GST_STATE_NULL);
            gst_object_unref(self.appsrc);
            gst_object_unref(self.pipeline);
        }
    }
}
