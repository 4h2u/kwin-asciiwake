use std::collections::VecDeque;
use std::ffi::{c_char, c_int, c_void, CString};
use std::io::Write;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const N: usize = 512;
const BINS: usize = 32;
const LOW_END: usize = 8;
const MID_END: usize = 20;
const HOP: usize = 512;

#[repr(C)] struct PwMainLoop { _private: [u8; 0] }
#[repr(C)] struct PwLoop { _private: [u8; 0] }
#[repr(C)] struct PwStream { _private: [u8; 0] }
#[repr(C)] struct PwProperties { _private: [u8; 0] }
#[repr(C)] struct PwBuffer { buffer: *mut SpaBuffer }
#[repr(C)] struct SpaBuffer { n_metas: u32, n_datas: u32, metas: *mut c_void, datas: *mut SpaData }
#[repr(C)] struct SpaChunk { offset: u32, size: u32, stride: i32, flags: i32 }
#[repr(C)] struct SpaData { type_: u32, flags: u32, fd: i64, mapoffset: u32, maxsize: u32, data: *mut c_void, chunk: *mut SpaChunk }

struct FastOnset {
    buf: [f32; 512],
    pos: usize,
    filled: usize,
    prev_energy: f32,
    last_beat: f64,
    since_block: usize,
}
impl FastOnset {
    fn new() -> Self {
        Self { buf: [0.0; 512], pos: 0, filled: 0, prev_energy: 0.0,
               last_beat: 0.0, since_block: 0 }
    }
    fn process(&mut self, samples: &[f32], now: f64) -> bool {
        let frames = samples.len() / 2;
        let mut beat = false;
        for i in 0..frames {
            let x = 0.5 * (samples[2 * i] + samples[2 * i + 1]);
            self.buf[self.pos] = x;
            self.pos = (self.pos + 1) % 512;
            if self.filled < 512 { self.filled += 1; }
            self.since_block += 1;
            if self.since_block >= 64 {
                self.since_block = 0;
                if self.filled >= 512 {
                    let mut e = 0.0f32;
                    for v in self.buf.iter() { e += v * v; }
                    e /= 512.0;
                    if e > 0.0005 && e > self.prev_energy * 1.5
                        && now - self.last_beat >= 0.24 {
                        beat = true;
                        self.last_beat = now;
                    }
                    self.prev_energy = e;
                }
            }
        }
        beat
    }
}
struct Analyze {
    coeff: [f32; BINS],
    window: [f32; N],
    prev: [f32; BINS],
    prev_flux: f64,
    history: VecDeque<f64>,
    last_beat: f64,
    ring: [f32; N],
    pos: usize,
    filled: usize,
    since_hop: usize,
}
impl Analyze {
    fn new() -> Self {
        let mut coeff = [0.0f32; BINS];
        for b in 0..BINS {
            let frac = (b as f32 + 0.5) / BINS as f32;
            let freq = 50.0f32 * (10000.0f32 / 50.0f32).powf(frac);
            coeff[b] = 2.0 * (std::f32::consts::PI * freq / 48000.0).cos();
        }
        let mut window = [0.0f32; N];
        for i in 0..N {
            window[i] = 0.5 - 0.5 * (2.0 * std::f32::consts::PI * i as f32 / (N - 1) as f32).cos();
        }
        Self { coeff, window, prev: [0.0; BINS], prev_flux: 0.0,
            history: VecDeque::with_capacity(256), last_beat: 0.0,
            ring: [0.0; N], pos: 0, filled: 0, since_hop: 0 }
    }
    fn process(&mut self, samples: &[f32], now: f64) -> Option<([f32; BINS], bool)> {
        let frames = samples.len() / 2;
        for i in 0..frames {
            let m = 0.5 * (samples[2 * i] + samples[2 * i + 1]);
            self.ring[self.pos] = m;
            self.pos = (self.pos + 1) % N;
            if self.filled < N { self.filled += 1; }
            self.since_hop += 1;
            if self.filled >= N && self.since_hop >= HOP {
                self.since_hop = 0;
                return Some(self.analyze(now));
            }
        }
        None
    }
    fn analyze(&mut self, now: f64) -> ([f32; BINS], bool) {
        let start = self.pos;
        let mut bars = [0.0f32; BINS];
        for b in 0..BINS {
            let c = self.coeff[b];
            let (mut s1, mut s2) = (0.0f32, 0.0f32);
            for i in 0..N {
                let x = self.ring[(start + i) % N] * self.window[i];
                let s0 = x + c * s1 - s2;
                s2 = s1;
                s1 = s0;
            }
            let mag2 = (s1 * s1 + s2 * s2 - c * s1 * s2).max(0.0);
            let mag = mag2.sqrt();
            let amp = mag / (N as f32 * 0.5) + 1e-9;
            let db = 20.0 * amp.log10();
            bars[b] = ((db + 60.0) / 60.0).clamp(0.0, 1.0);
        }
        // Cava-like smoothing: fast attack, slower release suppresses slow
        // crescendo ramps without delaying sharp beats.
        let mut sm = [0.0f32; BINS];
        let mut flux = 0.0f64;
        for i in 0..BINS {
            let old = self.prev[i];
            let target = bars[i];
            let coeff = if target > old { 0.55f32 } else { 0.18f32 };
            let v = old + coeff * (target - old);
            sm[i] = v;
            if i < MID_END {
                let d = (1.0 + v as f64).ln() - (1.0 + old as f64).ln();
                if d > 0.0 { flux += d; }
            }
        }
        let median = if self.history.is_empty() {
            0.0
        } else {
            let mut v: Vec<f64> = self.history.iter().copied().collect();
            v.sort_by(|a, b| a.partial_cmp(b).unwrap());
            let m = v.len() / 2;
            if v.len() % 2 == 1 { v[m] } else { (v[m - 1] + v[m]) * 0.5 }
        };
        let mut max_bar = 0.0f32;
        for i in 0..MID_END { if bars[i] > max_bar { max_bar = bars[i]; } }
        let beat = now - self.last_beat >= 0.24
            && max_bar >= 0.5
            && flux >= (0.10f64).max(median * 1.6)
            && flux > self.prev_flux;
        if beat { self.last_beat = now; }
        self.prev_flux = flux;
        if self.history.len() >= 256 { self.history.pop_front(); }
        self.history.push_back(flux);
        self.prev = sm;
        (sm, beat)
    }
}
struct Shared {
    bars: [AtomicU32; BINS],
    beat_seq: AtomicU64,
    beat_ms: AtomicU64,
}
impl Shared {
    fn new() -> Self {
        Self { bars: std::array::from_fn(|_| AtomicU32::new(0)),
               beat_seq: AtomicU64::new(0), beat_ms: AtomicU64::new(0) }
    }
}
struct State { stream: *mut PwStream, analyze: Analyze, fast: FastOnset, shared: Arc<Shared> }
unsafe impl Send for State {}
fn epoch_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_millis() as u64
}
fn writer_loop(shared: Arc<Shared>) {
    let mut last_seq = shared.beat_seq.load(Ordering::Acquire);
    let mut last_analog = Instant::now();
    loop {
        let seq = shared.beat_seq.load(Ordering::Acquire);
        let beat = seq != last_seq;
        let now = Instant::now();
        if beat || now.duration_since(last_analog) >= Duration::from_millis(21) {
            let mut out = [0u8; 140];
            for i in 0..BINS {
                let bits = shared.bars[i].load(Ordering::Relaxed);
                out[i * 4..i * 4 + 4].copy_from_slice(&bits.to_le_bytes());
            }
            out[128..132].copy_from_slice(&(if beat { 1u32 } else { 0u32 }).to_le_bytes());
            let ms = if beat { shared.beat_ms.load(Ordering::Acquire) } else { epoch_ms() };
            out[132..140].copy_from_slice(&ms.to_le_bytes());
            let mut stdout = std::io::stdout().lock();
            let _ = stdout.write_all(&out);
            let _ = stdout.flush();
            if beat { last_seq = seq; } else { last_analog = now; }
        }
        thread::sleep(Duration::from_millis(1));
    }
}

type AnyFn = Option<unsafe extern "C" fn()>;
#[repr(C)]
struct PwStreamEvents {
    version: u32, destroy: AnyFn,
    state_changed: Option<unsafe extern "C" fn(*mut State, c_int, c_int, *const c_char)>,
    control_info: AnyFn, io_changed: AnyFn, param_changed: AnyFn, add_buffer: AnyFn,
    remove_buffer: AnyFn, process: Option<unsafe extern "C" fn(*mut State)>,
    drained: AnyFn, command: AnyFn, trigger_done: AnyFn,
}
extern "C" {
    fn pw_init(argc: *const c_int, argv: *const *const c_char);
    fn pw_deinit();
    fn pw_main_loop_new(props: *mut PwProperties) -> *mut PwMainLoop;
    fn pw_main_loop_get_loop(l: *mut PwMainLoop) -> *mut PwLoop;
    fn pw_main_loop_run(l: *mut PwMainLoop) -> c_int;
    fn pw_main_loop_destroy(l: *mut PwMainLoop);
    fn pw_properties_new_string(s: *const c_char) -> *mut PwProperties;
    fn pw_stream_new_simple(loop_: *mut PwLoop, name: *const c_char, props: *mut PwProperties,
        events: *const PwStreamEvents, data: *mut c_void) -> *mut PwStream;
    fn pw_stream_dequeue_buffer(stream: *mut PwStream) -> *mut PwBuffer;
    fn pw_stream_queue_buffer(stream: *mut PwStream, buffer: *mut PwBuffer);
    fn pw_stream_destroy(stream: *mut PwStream);
    fn aw_stream_connect(stream: *mut PwStream) -> c_int;
}
unsafe extern "C" fn on_state(_d: *mut State, old: c_int, state: c_int, err: *const c_char) {
    let es = if err.is_null() { "none".to_string() } else { std::ffi::CStr::from_ptr(err).to_string_lossy().into_owned() };
    eprintln!("state {} -> {} err={}", old, state, es);
}
unsafe extern "C" fn on_process(d: *mut State) {
    let st = &mut *d;
    let b = pw_stream_dequeue_buffer(st.stream);
    if b.is_null() { return; }
    let buf = (*b).buffer;
    if !buf.is_null() && (*buf).n_datas > 0 {
        let sd = &*(*buf).datas;
        if !sd.data.is_null() && !sd.chunk.is_null() {
            let nsamp = (*sd.chunk).size as usize / 4;
            let p = std::slice::from_raw_parts(sd.data as *const f32, nsamp);
            let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_secs_f64();
            let mut beat = false;
            if let Some((bars, flux_beat)) = st.analyze.process(p, now) {
                for i in 0..BINS {
                    st.shared.bars[i].store(bars[i].to_bits(), Ordering::Relaxed);
                }
                beat = flux_beat;
            }
            // Keep the low-latency energy onset and the spectral-flux beat:
            // dense hardtekk patterns are missed by the energy-only detector.
            if st.fast.process(p, now) {
                beat = true;
            }
            if beat {
                st.shared.beat_ms.store(epoch_ms(), Ordering::Release);
                st.shared.beat_seq.fetch_add(1, Ordering::Release);
            }
        }
    }
    pw_stream_queue_buffer(st.stream, b);
}
static EVENTS: PwStreamEvents = PwStreamEvents {
    version: 2, destroy: None, state_changed: Some(on_state), control_info: None,
    io_changed: None, param_changed: None, add_buffer: None, remove_buffer: None,
    process: Some(on_process), drained: None, command: None, trigger_done: None,
};
fn main() {
    unsafe {
        pw_init(std::ptr::null(), std::ptr::null());
        let loop_ = pw_main_loop_new(std::ptr::null_mut());
        let props = CString::new("media.type=Audio\nmedia.category=Capture\nmedia.role=Music\nstream.capture.sink=true\nnode.latency=32/48000\n").unwrap();
        let props = pw_properties_new_string(props.as_ptr());
        let shared = Arc::new(Shared::new());
        let writer_shared = shared.clone();
        thread::spawn(move || writer_loop(writer_shared));
        let mut st = State { stream: std::ptr::null_mut(), analyze: Analyze::new(), fast: FastOnset::new(), shared };
        let name = CString::new("aw-rust-probe").unwrap();
        let stream = pw_stream_new_simple(pw_main_loop_get_loop(loop_), name.as_ptr(), props, &EVENTS, &mut st as *mut State as *mut c_void);
        st.stream = stream;
        let res = aw_stream_connect(stream);
        eprintln!("connect={} stream={:?}", res, stream);
        if res < 0 { return; }
        eprintln!("READY");
        pw_main_loop_run(loop_);
        pw_stream_destroy(stream);
        pw_main_loop_destroy(loop_);
        pw_deinit();
    }
}
