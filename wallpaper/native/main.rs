use std::collections::VecDeque;
use std::ffi::{c_char, c_int, c_void, CString};
use std::io::Write;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const N: usize = 512;
const BINS: usize = 32;
#[allow(dead_code)]
const LOW_END: usize = 8;
const MID_END: usize = 20;
const HOP: usize = 512;

// Seven scalar descriptors appended to the legacy 140-byte frame. Keeping the
// expensive per-sample/Goertzel work here avoids Python PCM copies and FFTs.
#[derive(Clone, Copy, Default)]
struct Features {
    voice: f32,
    brightness: f32,
    flatness: f32,
    harmonic: f32,
    zcr: f32,
    mid: f32,
    flux: f32,
}

#[repr(C)] struct PwMainLoop { _private: [u8; 0] }
#[repr(C)] struct PwLoop { _private: [u8; 0] }
#[repr(C)] struct PwStream { _private: [u8; 0] }
#[repr(C)] struct PwProperties { _private: [u8; 0] }
#[repr(C)] struct PwBuffer { buffer: *mut SpaBuffer }
#[repr(C)] struct SpaBuffer { n_metas: u32, n_datas: u32, metas: *mut c_void, datas: *mut SpaData }
#[repr(C)] struct SpaChunk { offset: u32, size: u32, stride: i32, flags: i32 }
#[repr(C)] struct SpaData { type_: u32, flags: u32, fd: i64, mapoffset: u32, maxsize: u32, data: *mut c_void, chunk: *mut SpaChunk }

struct FastOnset {
    block_energy: [f32; 8],
    cur_energy: f32,
    block_idx: usize,
    filled_blocks: usize,
    prev_energy: f32,
    last_beat: f64,
    since_block: usize,
}
impl FastOnset {
    fn new() -> Self {
        Self { block_energy: [0.0; 8], cur_energy: 0.0, block_idx: 0,
               filled_blocks: 0, prev_energy: 0.0, last_beat: 0.0, since_block: 0 }
    }
    fn process(&mut self, samples: &[f32], now: f64) -> bool {
        let frames = samples.len() / 2;
        let mut beat = false;
        for i in 0..frames {
            let x = 0.5 * (samples[2 * i] + samples[2 * i + 1]);
            self.cur_energy += x * x;
            self.since_block += 1;
            if self.since_block >= 64 {
                self.since_block = 0;
                self.block_energy[self.block_idx] = self.cur_energy;
                self.cur_energy = 0.0;
                self.block_idx = (self.block_idx + 1) & 7;
                if self.filled_blocks < 8 { self.filled_blocks += 1; }
                if self.filled_blocks >= 8 {
                    let e = self.block_energy.iter().sum::<f32>() * (1.0 / 512.0);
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
    ring_l: [f32; N],
    ring_r: [f32; N],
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
            coeff[b] = 2.0 * (2.0 * std::f32::consts::PI * freq / 48000.0).cos();
        }
        let mut window = [0.0f32; N];
        for i in 0..N {
            window[i] = 0.5 - 0.5 * (2.0 * std::f32::consts::PI * i as f32 / (N - 1) as f32).cos();
        }
        Self { coeff, window, prev: [0.0; BINS], prev_flux: 0.0,
            history: VecDeque::with_capacity(256), last_beat: 0.0,
            ring: [0.0; N], ring_l: [0.0; N], ring_r: [0.0; N],
            pos: 0, filled: 0, since_hop: 0 }
    }
    #[cfg(test)]
    fn process(&mut self, samples: &[f32], now: f64) -> Option<([f32; BINS], bool, Features)> {
        let mut last = None;
        self.process_all(samples, now, |bars, beat, features| {
            last = Some((bars, beat, features));
        });
        last
    }
    fn process_all<F>(&mut self, samples: &[f32], now: f64, mut on_hop: F)
    where
        F: FnMut([f32; BINS], bool, Features),
    {
        let frames = samples.len() / 2;
        for i in 0..frames {
            let l = samples[2 * i];
            let r = samples[2 * i + 1];
            let m = 0.5 * (l + r);
            self.ring[self.pos] = m;
            self.ring_l[self.pos] = l;
            self.ring_r[self.pos] = r;
            self.pos = (self.pos + 1) % N;
            if self.filled < N { self.filled += 1; }
            self.since_hop += 1;
            if self.filled >= N && self.since_hop >= HOP {
                self.since_hop = 0;
                let (bars, beat, features) = self.analyze(now);
                on_hop(bars, beat, features);
            }
        }
    }
    fn history_median(&self) -> f64 {
        let len = self.history.len();
        if len == 0 {
            return 0.0;
        }
        let mut scratch = [0.0f64; 256];
        let (a, b) = self.history.as_slices();
        scratch[..a.len()].copy_from_slice(a);
        scratch[a.len()..a.len() + b.len()].copy_from_slice(b);
        let slice = &mut scratch[..len];
        let m = len / 2;
        slice.select_nth_unstable_by(m, |x, y| x.total_cmp(y));
        if len % 2 == 1 {
            slice[m]
        } else {
            let left_max = slice[..m].iter().copied().fold(f64::NEG_INFINITY, f64::max);
            (left_max + slice[m]) * 0.5
        }
    }
    fn analyze(&mut self, now: f64) -> ([f32; BINS], bool, Features) {
        let start = self.pos;
        let first_len = N - start;
        let mut windowed = [0.0f32; N];
        for i in 0..first_len {
            windowed[i] = self.ring[start + i] * self.window[i];
        }
        for i in 0..start {
            windowed[first_len + i] = self.ring[i] * self.window[first_len + i];
        }
        let mut s1 = [0.0f32; BINS];
        let mut s2 = [0.0f32; BINS];
        for &x in &windowed {
            for b in 0..BINS {
                let s0 = x + self.coeff[b] * s1[b] - s2[b];
                s2[b] = s1[b];
                s1[b] = s0;
            }
        }
        let mut bars = [0.0f32; BINS];
        let mut voice = 0.0f32;
        let mut voice_total = 0.0f32;
        let mut total = 0.0f32;
        let mut centroid = 0.0f32;
        let mut log_sum = 0.0f32;
        let mut flat_count = 0u32;
        let mut peak = 0.0f32;
        let inv_norm = 1.0 / (N as f32 * 0.25);
        for b in 0..BINS {
            let c = self.coeff[b];
            let a = s1[b];
            let bb = s2[b];
            let mag2 = (a * a + bb * bb - c * a * bb).max(0.0);
            let mag = mag2.sqrt();
            let power = mag2;
            total += power;
            centroid += power * (b as f32 + 0.5) / BINS as f32;
            // 335..3409 Hz: the Goertzel bins are logarithmically spaced
            // from 50 to 10000 Hz. The previous 2..12 range was sub-400 Hz.
            if mag > peak { peak = mag; }
            if b >= 11 && b <= 25 {
                voice += power;
                voice_total += power;
                log_sum += (power + 1e-12).ln();
                flat_count += 1;
            }
            // Hann window coherent gain is 0.5, so normalize by N * 0.25.
            let amp = mag * inv_norm + 1e-9;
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
        let median = self.history_median();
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
        let flatness = if flat_count > 0 {
            ((log_sum / flat_count as f32).exp() / (voice_total / flat_count as f32 + 1e-12)).clamp(0.0, 1.0)
        } else { 0.0 };
        let (zcr, mid) = self.window_time_features(start);
        let features = Features { voice: voice / (total + 1e-12),
            brightness: centroid / (total + 1e-12), flatness,
            harmonic: if total > 1e-12 { (peak / total.sqrt()).clamp(0.0, 1.0) } else { 0.0 },
            zcr, mid, flux: flux as f32 };
        (sm, beat, features)
    }
    fn window_time_features(&self, start: usize) -> (f32, f32) {
        let mut mid_energy = 0.0f32;
        let mut total_energy = 0.0f32;
        let mut crossings = 0u32;
        let mut previous = 0.0f32;
        let mut first = true;
        for idx in start..N {
            let left = self.ring_l[idx];
            let right = self.ring_r[idx];
            let m = self.ring[idx];
            mid_energy += m * m;
            total_energy += 0.5 * (left * left + right * right);
            if !first && ((m >= 0.0) != (previous >= 0.0)) { crossings += 1; }
            first = false;
            previous = m;
        }
        for idx in 0..start {
            let left = self.ring_l[idx];
            let right = self.ring_r[idx];
            let m = self.ring[idx];
            mid_energy += m * m;
            total_energy += 0.5 * (left * left + right * right);
            if !first && ((m >= 0.0) != (previous >= 0.0)) { crossings += 1; }
            first = false;
            previous = m;
        }
        // mid/(mid+side) = mid_energy / total_energy, where total energy is
        // (L^2+R^2)/2. Computed on the exact same 512-sample window as Goertzel.
        let mid = (mid_energy / (total_energy + 1e-12)).clamp(0.0, 1.0);
        let zcr = crossings as f32 / N as f32;
        (zcr, mid)
    }
    #[cfg(test)]
    fn time_features(samples: &[f32]) -> (f32, f32) {
        let frames = samples.len() / 2;
        if frames == 0 { return (0.0, 0.0); }
        let mut mid_energy = 0.0f32;
        let mut total_energy = 0.0f32;
        let mut crossings = 0u32;
        let mut previous = 0.0f32;
        for i in 0..frames {
            let left = samples[2 * i];
            let right = samples[2 * i + 1];
            let m = 0.5 * (left + right);
            mid_energy += m * m;
            total_energy += 0.5 * (left * left + right * right);
            if i > 0 && ((m >= 0.0) != (previous >= 0.0)) { crossings += 1; }
            previous = m;
        }
        let mid = (mid_energy / (total_energy + 1e-12)).clamp(0.0, 1.0);
        let zcr = crossings as f32 / frames as f32;
        (zcr, mid)
    }
}
struct Shared {
    bars: [AtomicU32; BINS],
    features: [AtomicU32; 7],
    publish_seq: AtomicU64,
    beat_seq: AtomicU64,
    beat_ms: AtomicU64,
}
impl Shared {
    fn new() -> Self {
        Self { bars: std::array::from_fn(|_| AtomicU32::new(0)),
               features: std::array::from_fn(|_| AtomicU32::new(0)),
               publish_seq: AtomicU64::new(0),
               beat_seq: AtomicU64::new(0), beat_ms: AtomicU64::new(0) }
    }
}
struct State {
    stream: *mut PwStream,
    analyze: Analyze,
    fast: FastOnset,
    shared: Arc<Shared>,
    writer_thread: thread::Thread,
}
unsafe impl Send for State {}
fn epoch_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_millis() as u64
}
fn writer_loop(shared: Arc<Shared>) {
    let mut last_seq = shared.beat_seq.load(Ordering::Acquire);
    let mut last_analog = Instant::now();
    let analog_interval = Duration::from_millis(21);
    loop {
        let seq = shared.beat_seq.load(Ordering::Acquire);
        let beat = seq != last_seq;
        let now = Instant::now();
        let elapsed = now.duration_since(last_analog);
        if beat || elapsed >= analog_interval {
            let mut out = [0u8; 168];
            loop {
                let before = shared.publish_seq.load(Ordering::Acquire);
                if before & 1 != 0 { continue; }
                for i in 0..BINS {
                    let bits = shared.bars[i].load(Ordering::Relaxed);
                    out[i * 4..i * 4 + 4].copy_from_slice(&bits.to_le_bytes());
                }
                out[128..132].copy_from_slice(&(if beat { 1u32 } else { 0u32 }).to_le_bytes());
                let ms = if beat { shared.beat_ms.load(Ordering::Acquire) } else { epoch_ms() };
                out[132..140].copy_from_slice(&ms.to_le_bytes());
                for i in 0..7 {
                    let bits = shared.features[i].load(Ordering::Relaxed);
                    out[140 + i * 4..144 + i * 4].copy_from_slice(&bits.to_le_bytes());
                }
                let after = shared.publish_seq.load(Ordering::Acquire);
                if before == after { break; }
            }
            let mut stdout = std::io::stdout().lock();
            let _ = stdout.write_all(&out);
            let _ = stdout.flush();
            if beat { last_seq = seq; } else { last_analog = now; }
            continue;
        }
        let remaining = analog_interval.saturating_sub(elapsed);
        thread::park_timeout(remaining);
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
            let shared = &st.shared;
            st.analyze.process_all(p, now, |bars, flux_beat, features| {
                shared.publish_seq.fetch_add(1, Ordering::AcqRel);
                for i in 0..BINS {
                    shared.bars[i].store(bars[i].to_bits(), Ordering::Relaxed);
                }
                let values = [features.voice, features.brightness, features.flatness,
                              features.harmonic, features.zcr, features.mid, features.flux];
                for i in 0..7 {
                    shared.features[i].store(values[i].to_bits(), Ordering::Relaxed);
                }
                shared.publish_seq.fetch_add(1, Ordering::AcqRel);
                if flux_beat { beat = true; }
            });
            // Keep the low-latency energy onset and the spectral-flux beat:
            // dense hardtekk patterns are missed by the energy-only detector.
            if st.fast.process(p, now) {
                beat = true;
            }
            if beat {
                st.shared.beat_ms.store(epoch_ms(), Ordering::Release);
                st.shared.beat_seq.fetch_add(1, Ordering::Release);
                st.writer_thread.unpark();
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
        // Passive monitor only: never become a clock follower/driver on the
        // sink. A LDAC/A2DP sink has a variable Bluetooth clock; forcing a
        // tiny-quantum driver follower onto it causes audible noise/zischen
        // during playback. want-driver=false keeps us a passive consumer, and
        // a moderate 1024/48000 (21ms) quantum halves wakeup pressure vs the
        // old 32/48000 while staying well under one video frame for beat sync.
        let props = CString::new("media.type=Audio\nmedia.category=Capture\nmedia.role=Music\nstream.capture.sink=true\nnode.want-driver=false\nnode.latency=1024/48000\n").unwrap();
        let props = pw_properties_new_string(props.as_ptr());
        let shared = Arc::new(Shared::new());
        let writer_shared = shared.clone();
        let writer_handle = thread::spawn(move || writer_loop(writer_shared));
        let writer_thread = writer_handle.thread().clone();
        let mut st = State { stream: std::ptr::null_mut(), analyze: Analyze::new(), fast: FastOnset::new(), shared, writer_thread };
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stereo_mid_side_and_descriptors_are_bounded() {
        let mut centered = vec![0.0f32; 1024];
        let mut side_only = vec![0.0f32; 1024];
        for i in 0..512 {
            let x = (i as f32 * 0.07).sin() * 0.4;
            centered[2 * i] = x;
            centered[2 * i + 1] = x;
            side_only[2 * i] = x;
            side_only[2 * i + 1] = -x;
        }
        let (zcr, mid) = Analyze::time_features(&centered);
        assert!(zcr > 0.0 && mid > 0.99);
        let (_, side) = Analyze::time_features(&side_only);
        assert!(side < 0.01);
        let mut panned = vec![0.0f32; 1024];
        for i in 0..512 { panned[2 * i] = (i as f32 * 0.07).sin() * 0.4; }
        let (_, pan) = Analyze::time_features(&panned);
        assert!((pan - 0.5).abs() < 0.02, "panned mid ratio {}", pan);
        let mut analyzer = Analyze::new();
        let (_, _, features) = analyzer.analyze(1.0);
        for value in [features.voice, features.brightness, features.flatness,
                      features.harmonic, features.zcr, features.mid] {
            assert!(value.is_finite() && (0.0..=1.0).contains(&value));
        }
    }

    fn analyze_tone(freq: f32) -> Features {
        let mut analyzer = Analyze::new();
        let mut samples = vec![0.0f32; 2048];
        for i in 0..1024 {
            let x = (i as f32 * freq / 48000.0 * std::f32::consts::TAU).sin() * 0.3;
            samples[2 * i] = x;
            samples[2 * i + 1] = x;
        }
        let mut result = None;
        for _ in 0..4 {
            result = analyzer.process(&samples, 1.0).map(|(_, _, f)| f);
        }
        result.expect("tone frame")
    }

    #[test]
    fn voice_band_prefers_speech_over_low_sine() {
        let mut analyzer = Analyze::new();
        let mut speech = vec![0.0f32; 2048];
        for i in 0..1024 {
            let t = i as f32 / 48000.0;
            let x = 0.18 * (std::f32::consts::TAU * 180.0 * t).sin()
                + 0.08 * (std::f32::consts::TAU * 540.0 * t).sin()
                + 0.04 * (std::f32::consts::TAU * 1260.0 * t).sin();
            speech[2 * i] = x;
            speech[2 * i + 1] = x;
        }
        let _ = analyzer.process(&speech, 1.0);
        let speech_features = analyzer.analyze(1.0).2;
        let sine = analyze_tone(220.0);
        assert!(speech_features.voice > sine.voice,
                "speech voice {} <= sine voice {}", speech_features.voice, sine.voice);
        assert!(sine.flatness < 0.005, "sine flatness {}", sine.flatness);
        assert!(speech_features.flatness > sine.flatness && speech_features.flatness > 0.0002,
                "speech flatness {} vs sine {}", speech_features.flatness, sine.flatness);
    }

    #[test]
    fn analysis_frame_budget() {
        let mut analyzer = Analyze::new();
        let mut samples = vec![0.0f32; 1024];
        for i in 0..512 {
            let x = (i as f32 * 0.07).sin() * 0.4;
            samples[2 * i] = x;
            samples[2 * i + 1] = x;
        }
        analyzer.process(&samples, 0.0);
        let start = Instant::now();
        for _ in 0..1000 { let _ = analyzer.analyze(1.0); }
        let elapsed = start.elapsed().as_secs_f64() * 1000.0;
        println!("native analysis mean={:.3}ms/frame", elapsed / 1000.0);
        assert!(elapsed / 1000.0 < 10.0);
    }

    #[test]
    fn goertzel_frequency_bins_match_2pi() {
        // Verify 2*PI*f/fs: 100 Hz peaks in low (<8), 1000 Hz in voice (11..=25),
        // and 7000 Hz in high (>=20) with Hann coherent-gain normalization.
        for &(freq, lo_bin, hi_bin) in &[(100.0f32, 0usize, 7usize), (1000.0, 11, 25), (7000.0, 20, 31)] {
            let mut analyzer = Analyze::new();
            let mut samples = vec![0.0f32; N * 2];
            for i in 0..N {
                let x = (2.0 * std::f32::consts::PI * freq * i as f32 / 48000.0).sin();
                samples[2 * i] = x;
                samples[2 * i + 1] = x;
            }
            let (bars, _, _) = analyzer.process(&samples, 1.0).expect("one hop");
            let peak_bin = bars.iter().enumerate()
                .max_by(|a, b| a.1.partial_cmp(b.1).unwrap()).unwrap().0;
            assert!(peak_bin >= lo_bin && peak_bin <= hi_bin,
                    "freq={}Hz peaked at bin {} (expected {}..={})", freq, peak_bin, lo_bin, hi_bin);
        }
    }

    #[test]
    fn process_all_handles_multi_hop_quantum_and_windowed_time_features() {
        // 1024-frame PipeWire quantum = 2 hops of 512 frames; neither hop may be dropped.
        let mut analyzer = Analyze::new();
        let mut samples = vec![0.0f32; 1024 * 2];
        for i in 0..512 {
            // First hop: mono center (mid ~= 1.0)
            let x = (2.0 * std::f32::consts::PI * 1000.0 * i as f32 / 48000.0).sin() * 0.5;
            samples[2 * i] = x;
            samples[2 * i + 1] = x;
        }
        for i in 512..1024 {
            // Second hop: anti-phase stereo (mid ~= 0.0)
            let x = (2.0 * std::f32::consts::PI * 1000.0 * i as f32 / 48000.0).sin() * 0.5;
            samples[2 * i] = x;
            samples[2 * i + 1] = -x;
        }
        let mut hops = Vec::new();
        analyzer.process_all(&samples, 1.0, |_, _, f| hops.push(f));
        assert_eq!(hops.len(), 2, "1024-frame buffer must emit 2 hops");
        assert!(hops[0].mid > 0.95, "first hop mono mid={}", hops[0].mid);
        assert!(hops[1].mid < 0.05, "second hop anti-phase mid={}", hops[1].mid);
    }

    #[test]
    fn transposed_goertzel_matches_reference() {
        let mut analyzer = Analyze::new();
        let mut samples = vec![0.0f32; N * 2];
        for i in 0..N {
            let t = i as f32 / 48000.0;
            let x = 0.25 * (std::f32::consts::TAU * 120.0 * t).sin()
                + 0.15 * (std::f32::consts::TAU * 880.0 * t).sin()
                + 0.10 * (std::f32::consts::TAU * 4200.0 * t).sin();
            samples[2 * i] = x;
            samples[2 * i + 1] = x;
        }
        // Shift ring pos away from 0 to exercise split-slice wrapping.
        let _ = analyzer.process(&samples[..200 * 2], 0.5);
        let start = analyzer.pos;
        let (bars, _, _) = analyzer.analyze(1.0);
        let mut ref_bars = [0.0f32; BINS];
        for b in 0..BINS {
            let c = analyzer.coeff[b];
            let (mut s1, mut s2) = (0.0f32, 0.0f32);
            for i in 0..N {
                let x = analyzer.ring[(start + i) % N] * analyzer.window[i];
                let s0 = x + c * s1 - s2;
                s2 = s1;
                s1 = s0;
            }
            let mag2 = (s1 * s1 + s2 * s2 - c * s1 * s2).max(0.0);
            let amp = mag2.sqrt() / (N as f32 * 0.25) + 1e-9;
            let raw = ((20.0 * amp.log10() + 60.0) / 60.0).clamp(0.0, 1.0);
            ref_bars[b] = 0.55 * raw;
        }
        for b in 0..BINS {
            assert!((bars[b] - ref_bars[b]).abs() < 1e-5,
                    "bin {} got {} ref {}", b, bars[b], ref_bars[b]);
        }
    }

    #[test]
    fn fast_onset_rolling_matches_full_energy() {
        let mut fast = FastOnset::new();
        let mut quiet = vec![0.0f32; 512 * 2];
        for i in 0..512 {
            let x = 0.01 * (i as f32 * 0.1).sin();
            quiet[2 * i] = x;
            quiet[2 * i + 1] = x;
        }
        assert!(!fast.process(&quiet, 0.0));
        let mut kick = vec![0.0f32; 256 * 2];
        for i in 0..256 {
            let x = 0.4 * (i as f32 * 0.2).sin();
            kick[2 * i] = x;
            kick[2 * i + 1] = x;
        }
        assert!(fast.process(&kick, 1.0), "rolling FastOnset must fire on sudden energy jump");
        // Verify exact block energy matches sum(x^2)/512 of last 512 frames.
        let mut tail = vec![0.0f32; 512];
        for i in 0..256 { tail[i] = 0.5 * (quiet[512 + 2 * i] + quiet[512 + 2 * i + 1]); }
        for i in 0..256 { tail[256 + i] = 0.5 * (kick[2 * i] + kick[2 * i + 1]); }
        let expected = tail.iter().map(|v| v * v).sum::<f32>() / 512.0;
        assert!((fast.prev_energy - expected).abs() < 1e-6,
                "rolling energy {} != {}", fast.prev_energy, expected);
    }

    #[test]
    fn history_median_matches_sort_odd_even_and_wrapped() {
        let mut analyzer = Analyze::new();
        assert_eq!(analyzer.history_median(), 0.0);
        for len in [1usize, 2, 3, 4, 7, 16, 255, 256] {
            analyzer.history.clear();
            for i in 0..len {
                let v = ((i * 73 + 19) % 257) as f64 / 100.0;
                analyzer.history.push_back(v);
            }
            // Force deque wrap-around for larger lengths.
            if len >= 16 {
                analyzer.history.pop_front();
                analyzer.history.push_back(1.23);
            }
            let mut sorted: Vec<f64> = analyzer.history.iter().copied().collect();
            sorted.sort_by(|a, b| a.total_cmp(b));
            let m = sorted.len() / 2;
            let expected = if sorted.len() % 2 == 1 { sorted[m] } else { (sorted[m - 1] + sorted[m]) * 0.5 };
            assert!((analyzer.history_median() - expected).abs() < 1e-12,
                    "len {} got {} expected {}", len, analyzer.history_median(), expected);
        }
    }
}
