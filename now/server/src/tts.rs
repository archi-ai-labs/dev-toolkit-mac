//! Voice: Vietnamese text to speech through archi-tts-lite, an optional kit the user downloads from
//! Settings. Nothing of it ships with the app: the kit (engine, ONNX Runtime, dictionary, voices, ~31 MB)
//! comes from an archi-tts GitHub release pinned here by SHA-256, then the engine's own `fetch`
//! downloads the model (~520 MB) from Hugging Face, every file pinned by SHA-256 in the kit's models.json.
//!
//! The engine runs only while it is used: started on the first request, stopped after `NOW_TTS_IDLE_SECS`
//! (300) without one, and it exits by itself when this server goes (its stdin closes).
//!
//! Routes:
//!   GET  /api/tts            status: installed, the job in progress, engine running, default voice
//!   POST /api/tts/install    download the kit and the model (again: repairs or finishes a partial one)
//!   POST /api/tts/cancel     stop the download; what is already there stays for the next install
//!   POST /api/tts/remove     delete the kit and the model
//!   GET  /api/tts/voices     the preset voices, without starting the engine
//!   POST /api/tts/voice      {voice}: the default voice, for requests that name none
//!   POST /api/tts/speak      {text, voice?} → audio/wav
//!   GET  /v1/audio/voices, POST /v1/audio/speech {input, voice?}: the OpenAI-style door for other apps
//!
//! Environment: NOW_VOICE_DIR (default ~/.now-dashboard/voice), NOW_TTS_KIT_URL with NOW_TTS_KIT_SHA256
//! (another kit, such as a local build: file:///…/archi-tts-lite-….tar.gz), NOW_TTS_IDLE_SECS.

use crate::http::{self, BodyError, Head};
use crate::json::{self, num, Value};
use std::io::{self, BufRead, BufReader, Write};
use std::net::{SocketAddr, TcpStream};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicUsize, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

/// The kit this build of Dev Buddy installs: an archi-tts release asset, checked by SHA-256.
const KIT_VERSION: &str = "0.1.0";
const KIT_URL: &str = "https://github.com/archi-ai-labs/archi-tts/releases/download/lite-v0.1.0/archi-tts-lite-0.1.0-macos-arm64.tar.gz";
const KIT_SHA256: &str = "58f6be93adb2e5c9deb61fe18ea36612ca8f0a6e5d03c83f49782cf634f52355";
const KIT_SIZE: u64 = 30_820_525;
/// What the kit holds besides the model: replaced as a whole by an install, kept model and codec.
const KIT_PARTS: [&str; 7] = ["bin", "lib", "g2p", "voices", "LICENSES", "models.json", "README.txt"];
const ENGINE: &str = "bin/archi-tts-lite";

const BODY_LIMIT: usize = 256 * 1024;
const ENGINE_START: Duration = Duration::from_secs(90);
/// OpenAI's own voice names: apps written for OpenAI send one of these; they get the default voice.
const OPENAI_VOICES: [&str; 13] = ["alloy", "ash", "ballad", "cedar", "coral", "echo", "fable", "marin", "nova", "onyx", "sage", "shimmer", "verse"];

/// Process group of the running download and pid of the engine, for the signal handler. 0 when none.
static JOB_GROUP: AtomicI32 = AtomicI32::new(0);
static ENGINE_PID: AtomicI32 = AtomicI32::new(0);

extern "C" {
    fn kill(pid: i32, sig: i32) -> i32;
}
const SIGTERM: i32 = 15;

/// From the stop signal handler: only async-signal-safe calls.
pub fn stop_children() {
    let g = JOB_GROUP.load(Ordering::Relaxed);
    if g > 0 {
        unsafe { kill(-g, SIGTERM) };
    }
    let p = ENGINE_PID.load(Ordering::Relaxed);
    if p > 0 {
        unsafe { kill(p, SIGTERM) };
    }
}

pub fn is_tts_path(path: &str) -> bool {
    path == "/api/tts" || path.starts_with("/api/tts/") || path.starts_with("/v1/audio/")
}

#[derive(Clone, Default)]
struct Job {
    running: bool,
    stage: String, // kit, verify, unpack, model, done
    file: String,
    done: u64,
    total: u64,
    error: Option<String>,
}

struct Engine {
    child: Child,
    _stdin: ChildStdin, // held open: the engine exits when it closes
    port: u16,
    last: Instant,
}

struct Kit {
    url: String,
    sha256: String,
    size: u64,
}

pub struct Tts {
    port: u16,
    dir: PathBuf,
    kit: Kit,
    idle: Duration,
    job: Mutex<Job>,
    cancel: AtomicBool,
    engine: Mutex<Option<Engine>>,
    in_flight: AtomicUsize,
    voices: Mutex<Option<Value>>, // the kit's voice list, read once per install
}

struct Exposed(u16, String, &'static str);
type Answer = Result<(), Exposed>;
fn exposed(status: u16, message: impl Into<String>, kind: &'static str) -> Exposed {
    Exposed(status, message.into(), kind)
}
fn error_body(message: &str, kind: &str) -> Value {
    Value::obj().with("error", Value::obj().with("message", Value::str(message)).with("type", Value::str(kind)))
}
fn send(client: &mut TcpStream, status: u16, v: &Value) -> io::Result<()> {
    http::respond_json(client, status, &v.to_json())
}

impl Tts {
    pub fn new(port: u16) -> Arc<Tts> {
        let dir = match std::env::var_os("NOW_VOICE_DIR") {
            Some(d) if !d.is_empty() => PathBuf::from(d),
            _ => PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(".now-dashboard").join("voice"),
        };
        let kit = match (std::env::var("NOW_TTS_KIT_URL"), std::env::var("NOW_TTS_KIT_SHA256")) {
            (Ok(url), Ok(sha)) if !url.is_empty() && sha.len() == 64 => Kit { url, sha256: sha.to_ascii_lowercase(), size: 0 },
            _ => Kit { url: KIT_URL.into(), sha256: KIT_SHA256.into(), size: KIT_SIZE },
        };
        let idle = Duration::from_secs(std::env::var("NOW_TTS_IDLE_SECS").ok().and_then(|s| s.parse().ok()).unwrap_or(300));
        let me = Arc::new(Tts {
            port,
            dir,
            kit,
            idle,
            job: Mutex::new(Job::default()),
            cancel: AtomicBool::new(false),
            engine: Mutex::new(None),
            in_flight: AtomicUsize::new(0),
            voices: Mutex::new(None),
        });
        let reaper = me.clone();
        thread::spawn(move || loop {
            thread::sleep(Duration::from_secs(10));
            reaper.stop_if_idle();
        });
        me
    }

    // ── State on disk ─────────────────────────────────────────────────────────────────────────────────

    /// The model files the kit's models.json lists, as (path, size).
    fn model_files(&self) -> Option<Vec<(PathBuf, u64)>> {
        let m = json::parse(&std::fs::read_to_string(self.dir.join("models.json")).ok()?).ok()?;
        let files = m.get("files")?.as_arr()?;
        let mut out = Vec::new();
        for f in files {
            let dest = f.get("dest")?.as_str()?;
            if dest.starts_with('/') || dest.split('/').any(|p| p == ".." || p.is_empty()) {
                return None;
            }
            out.push((self.dir.join(dest), f.get("size")?.number() as u64));
        }
        Some(out)
    }

    fn kit_version(&self) -> Option<String> {
        let v = json::parse(&std::fs::read_to_string(self.dir.join("kit.json")).ok()?).ok()?;
        v.get("version")?.as_str().map(str::to_string)
    }

    /// Kit and model all there (sizes only: `fetch` checked every hash before it moved a file in place).
    fn installed(&self) -> bool {
        self.dir.join(ENGINE).is_file()
            && self.model_files().is_some_and(|fs| !fs.is_empty() && fs.iter().all(|(p, size)| std::fs::metadata(p).map(|m| m.len()) .ok() == Some(*size)))
    }

    fn disk_bytes(&self) -> u64 {
        fn walk(p: &Path) -> u64 {
            match std::fs::symlink_metadata(p) {
                Ok(m) if m.is_dir() => std::fs::read_dir(p).map(|rd| rd.flatten().map(|e| walk(&e.path())).sum()).unwrap_or(0),
                Ok(m) => m.len(),
                Err(_) => 0,
            }
        }
        walk(&self.dir)
    }

    fn settings(&self) -> Value {
        std::fs::read_to_string(self.dir.join("settings.json")).ok().and_then(|t| json::parse(&t).ok()).filter(Value::is_obj).unwrap_or_else(Value::obj)
    }

    fn chosen_voice(&self) -> Option<String> {
        self.settings().get("voice").and_then(Value::as_str).filter(|s| !s.is_empty()).map(str::to_string)
    }

    /// The kit's voices: {voices:[{id, name, label, gender, region, style, description, featured}], default}.
    fn voice_list(&self) -> Result<Value, Exposed> {
        if let Some(v) = self.voices.lock().unwrap().clone() {
            return Ok(v);
        }
        if !self.dir.join(ENGINE).is_file() {
            return Err(not_installed());
        }
        let out = Command::new(self.dir.join(ENGINE))
            .args(["voices", "--json", "--data"])
            .arg(&self.dir)
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .output()
            .map_err(|e| exposed(500, format!("Không chạy được bộ đọc: {e}"), "server_error"))?;
        let mut v = json::parse(String::from_utf8_lossy(&out.stdout).trim()).map_err(|_| exposed(500, "Bộ đọc trả danh sách giọng hỏng.", "server_error"))?;
        if let Some(Value::Arr(list)) = v.get_mut("voices") {
            for item in list.iter_mut() {
                let name = item.get("name").and_then(Value::as_str).unwrap_or_default().to_string();
                let gender = match item.get("gender").and_then(Value::as_str) {
                    Some("female") => "nữ",
                    Some("male") => "nam",
                    _ => "",
                };
                let region = item.get("region").and_then(Value::as_str).unwrap_or_default().to_string();
                let label = if gender.is_empty() || region.is_empty() { name } else { format!("{name} ({gender}, {region})") };
                item.set("label", Value::str(label));
            }
        }
        *self.voices.lock().unwrap() = Some(v.clone());
        Ok(v)
    }

    fn voice_ids(&self) -> Vec<String> {
        self.voice_list()
            .ok()
            .and_then(|v| v.get("voices").and_then(Value::as_arr).cloned())
            .unwrap_or_default()
            .iter()
            .filter_map(|v| v.get("id").and_then(Value::as_str).map(str::to_string))
            .collect()
    }

    fn status(&self) -> Value {
        let job = self.job.lock().unwrap().clone();
        let running = self.engine.lock().unwrap().is_some();
        let installed = self.installed();
        let mut job_v = Value::obj()
            .with("running", Value::Bool(job.running))
            .with("stage", Value::str(job.stage))
            .with("file", Value::str(job.file))
            .with("done", num(job.done as f64))
            .with("total", num(job.total as f64));
        job_v.set("error", job.error.map(Value::str).unwrap_or(Value::Null));
        let default = if installed {
            self.chosen_voice().or_else(|| self.voice_list().ok().and_then(|v| v.get("default").and_then(Value::as_str).map(str::to_string)))
        } else {
            None
        };
        Value::obj()
            .with("installed", Value::Bool(installed))
            .with("kit", self.kit_version().map(Value::str).unwrap_or(Value::Null))
            .with("kit_wanted", Value::str(KIT_VERSION))
            .with("bytes", num(self.disk_bytes() as f64))
            .with("download_bytes", num((KIT_SIZE + 520_281_804) as f64))
            .with("job", job_v)
            .with("engine", Value::Bool(running))
            .with("voice", default.map(Value::str).unwrap_or(Value::Null))
            .with("port", num(self.port as f64))
    }

    // ── Install ──────────────────────────────────────────────────────────────────────────────────────

    fn start_install(self: &Arc<Self>) -> Answer {
        {
            let mut job = self.job.lock().unwrap();
            if job.running {
                return Ok(());
            }
            *job = Job { running: true, stage: "kit".into(), ..Job::default() };
        }
        self.cancel.store(false, Ordering::Relaxed);
        let me = self.clone();
        thread::spawn(move || {
            let result = me.install();
            let mut job = me.job.lock().unwrap();
            job.running = false;
            match result {
                Ok(()) => job.stage = "done".into(),
                Err(e) => {
                    eprintln!("[now-server] giọng đọc: {e}");
                    job.error = Some(e);
                }
            }
        });
        Ok(())
    }

    fn progress(&self, stage: &str, file: &str, done: u64, total: u64) {
        let mut j = self.job.lock().unwrap();
        j.stage = stage.into();
        j.file = file.into();
        j.done = done;
        j.total = total;
    }

    fn install(&self) -> Result<(), String> {
        std::fs::create_dir_all(&self.dir).map_err(|e| format!("Không tạo được {}: {e}", self.dir.display()))?;
        if self.kit_version().as_deref() != Some(KIT_VERSION) || !self.dir.join(ENGINE).is_file() || self.kit.size == 0 {
            self.stop_engine();
            self.install_kit()?;
            *self.voices.lock().unwrap() = None;
        }
        self.fetch_model()
    }

    fn install_kit(&self) -> Result<(), String> {
        let part = self.dir.join(".kit.tar.gz.part");
        let _ = std::fs::remove_file(&part);
        if !(self.kit.url.starts_with("https://") || self.kit.url.starts_with("file://")) {
            return Err("Địa chỉ bộ đọc phải là https://.".into());
        }
        let mut cmd = Command::new("/usr/bin/curl");
        cmd.args(["-q", "--fail", "--location", "--silent", "--show-error", "--retry", "3", "--connect-timeout", "20", "--output"])
            .arg(&part)
            .arg(&self.kit.url);
        let (total, file) = (self.kit.size, "archi-tts-lite");
        self.run_job(cmd, |me| {
            let n = std::fs::metadata(&part).map(|m| m.len()).unwrap_or(0);
            me.progress("kit", file, n, total);
        }, |_, _| {})
        .map_err(|e| {
            let _ = std::fs::remove_file(&part);
            format!("Tải bộ đọc không được: {e}")
        })?;

        self.progress("verify", file, 0, 0);
        let out = Command::new("/usr/bin/shasum").args(["-a", "256"]).arg(&part).output().map_err(|e| e.to_string())?;
        let sum = String::from_utf8_lossy(&out.stdout).split_whitespace().next().unwrap_or_default().to_string();
        if sum != self.kit.sha256 {
            let _ = std::fs::remove_file(&part);
            return Err(format!("Bộ đọc tải về không khớp mã SHA-256 ({sum})."));
        }

        self.progress("unpack", file, 0, 0);
        let stage = self.dir.join(".kit.new");
        let _ = std::fs::remove_dir_all(&stage);
        std::fs::create_dir_all(&stage).map_err(|e| e.to_string())?;
        let ok = Command::new("/usr/bin/tar")
            .args(["-xzf"])
            .arg(&part)
            .args(["--no-same-owner", "--strip-components", "1", "-C"])
            .arg(&stage)
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
        let _ = std::fs::remove_file(&part);
        if !ok || !stage.join(ENGINE).is_file() || !stage.join("models.json").is_file() {
            let _ = std::fs::remove_dir_all(&stage);
            return Err("Gói bộ đọc hỏng.".into());
        }
        for p in KIT_PARTS {
            let to = self.dir.join(p);
            let _ = std::fs::remove_dir_all(&to);
            let _ = std::fs::remove_file(&to);
            let from = stage.join(p);
            if from.exists() {
                std::fs::rename(&from, &to).map_err(|e| e.to_string())?;
            }
        }
        let _ = std::fs::remove_dir_all(&stage);
        let marker = Value::obj().with("version", Value::str(KIT_VERSION)).with("sha256", Value::str(&self.kit.sha256));
        std::fs::write(self.dir.join("kit.json"), marker.to_pretty()).map_err(|e| e.to_string())
    }

    fn fetch_model(&self) -> Result<(), String> {
        let mut cmd = Command::new(self.dir.join(ENGINE));
        cmd.args(["fetch", "--data"]).arg(&self.dir);
        let last_error = Mutex::new(None::<String>);
        self.run_job(cmd, |_| {}, |me, line| {
            let Ok(v) = json::parse(line) else { return };
            let s = |k: &str| v.get(k).and_then(Value::as_str).unwrap_or_default().to_string();
            match s("stage").as_str() {
                "error" => *last_error.lock().unwrap() = Some(s("message")),
                "done" => {}
                stage => me.progress(
                    if stage == "download" { "model" } else { "check" },
                    &s("file"),
                    v.get("done").map(Value::number).unwrap_or(0.0) as u64,
                    v.get("total").map(Value::number).unwrap_or(0.0) as u64,
                ),
            }
        })
        .map_err(|e| last_error.lock().unwrap().clone().unwrap_or(format!("Tải model không được: {e}")))
    }

    /// Runs a step of the install in its own process group (so cancel stops curl under it too), calling
    /// `tick` twice a second and `line` for each line it prints.
    fn run_job(&self, mut cmd: Command, tick: impl Fn(&Self), line: impl Fn(&Self, &str)) -> Result<(), String> {
        use std::os::unix::process::CommandExt;
        if self.cancel.load(Ordering::Relaxed) {
            return Err("Đã dừng.".into());
        }
        let mut child = cmd
            .process_group(0)
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .map_err(|e| e.to_string())?;
        JOB_GROUP.store(child.id() as i32, Ordering::Relaxed);
        let stdout = child.stdout.take().unwrap();
        let stderr = child.stderr.take().unwrap();
        let (tx, rx) = mpsc::channel::<String>();
        thread::spawn(move || {
            for l in BufReader::new(stdout).lines().map_while(Result::ok) {
                if tx.send(l).is_err() {
                    break;
                }
            }
        });
        let err_tail = Arc::new(Mutex::new(String::new()));
        let tail = err_tail.clone();
        thread::spawn(move || {
            for l in BufReader::new(stderr).lines().map_while(Result::ok) {
                *tail.lock().unwrap() = l;
            }
        });
        let status = loop {
            loop {
                match rx.recv_timeout(Duration::from_millis(500)) {
                    Ok(l) => line(self, &l),
                    Err(mpsc::RecvTimeoutError::Timeout) => break,
                    Err(mpsc::RecvTimeoutError::Disconnected) => break,
                }
            }
            if self.cancel.load(Ordering::Relaxed) {
                unsafe { kill(-(child.id() as i32), SIGTERM) };
            }
            tick(self);
            if let Ok(Some(s)) = child.try_wait() {
                while let Ok(l) = rx.recv_timeout(Duration::from_millis(200)) {
                    line(self, &l);
                }
                break s;
            }
        };
        JOB_GROUP.store(0, Ordering::Relaxed);
        if self.cancel.load(Ordering::Relaxed) {
            return Err("Đã dừng.".into());
        }
        if status.success() {
            Ok(())
        } else {
            let tail = err_tail.lock().unwrap().clone();
            Err(if tail.is_empty() { format!("{status}") } else { tail })
        }
    }

    fn remove(&self) -> Answer {
        self.cancel.store(true, Ordering::Relaxed);
        for _ in 0..100 {
            if !self.job.lock().unwrap().running {
                break;
            }
            thread::sleep(Duration::from_millis(100));
        }
        self.stop_engine();
        *self.voices.lock().unwrap() = None;
        // Only the voice folder this server owns: its name, or the one the environment named.
        let ours = self.dir.file_name().is_some_and(|n| n == "voice") || std::env::var_os("NOW_VOICE_DIR").is_some();
        if ours && self.dir.exists() {
            std::fs::remove_dir_all(&self.dir).map_err(|e| exposed(500, format!("Không xoá được {}: {e}", self.dir.display()), "server_error"))?;
        }
        *self.job.lock().unwrap() = Job::default();
        Ok(())
    }

    // ── Engine ───────────────────────────────────────────────────────────────────────────────────────

    fn stop_engine(&self) {
        if let Some(mut e) = self.engine.lock().unwrap().take() {
            let _ = e.child.kill();
            let _ = e.child.wait();
            ENGINE_PID.store(0, Ordering::Relaxed);
        }
    }

    fn stop_if_idle(&self) {
        let mut g = self.engine.lock().unwrap();
        let idle = g.as_ref().is_some_and(|e| e.last.elapsed() >= self.idle) && self.in_flight.load(Ordering::Relaxed) == 0;
        if idle {
            if let Some(mut e) = g.take() {
                let _ = e.child.kill();
                let _ = e.child.wait();
                ENGINE_PID.store(0, Ordering::Relaxed);
                eprintln!("[now-server] giọng đọc: nghỉ sau {} giây không dùng", self.idle.as_secs());
            }
        }
    }

    /// The engine's port, starting it if it is not running.
    fn engine_port(&self) -> Result<u16, Exposed> {
        let mut g = self.engine.lock().unwrap();
        if let Some(e) = g.as_mut() {
            if matches!(e.child.try_wait(), Ok(None)) {
                e.last = Instant::now();
                return Ok(e.port);
            }
            ENGINE_PID.store(0, Ordering::Relaxed);
            *g = None;
        }
        if self.job.lock().unwrap().running {
            return Err(exposed(503, "Bộ giọng đọc đang tải về, chờ xong rồi thử lại.", "server_busy"));
        }
        if !self.installed() {
            return Err(not_installed());
        }
        let mut child = Command::new(self.dir.join(ENGINE))
            .args(["serve", "--port", "0", "--exit-with-stdin", "--data"])
            .arg(&self.dir)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .map_err(|e| exposed(500, format!("Không chạy được bộ đọc: {e}"), "server_error"))?;
        ENGINE_PID.store(child.id() as i32, Ordering::Relaxed);
        let stdin = child.stdin.take().unwrap();
        let (tx, rx) = mpsc::channel::<u16>();
        let stdout = child.stdout.take().unwrap();
        thread::spawn(move || {
            for l in BufReader::new(stdout).lines().map_while(Result::ok) {
                if let Some(p) = l.strip_prefix("archi-tts-lite listening on ").and_then(|p| p.trim().parse().ok()) {
                    let _ = tx.send(p);
                }
            }
        });
        let last_err = Arc::new(Mutex::new(String::new()));
        let tail = last_err.clone();
        let stderr = child.stderr.take().unwrap();
        thread::spawn(move || {
            for l in BufReader::new(stderr).lines().map_while(Result::ok) {
                eprintln!("[archi-tts-lite] {l}");
                *tail.lock().unwrap() = l;
            }
        });
        match rx.recv_timeout(ENGINE_START) {
            Ok(port) => {
                *g = Some(Engine { child, _stdin: stdin, port, last: Instant::now() });
                Ok(port)
            }
            Err(_) => {
                let _ = child.kill();
                let _ = child.wait();
                ENGINE_PID.store(0, Ordering::Relaxed);
                thread::sleep(Duration::from_millis(100));
                let why = last_err.lock().unwrap().clone();
                Err(exposed(500, format!("Bộ đọc không khởi động được. {why}").trim().to_string(), "server_error"))
            }
        }
    }

    /// Sends {input, voice} to the engine and streams its answer (WAV, or its JSON error) to the client.
    fn speak(&self, client: &mut TcpStream, input: &str, voice: Option<&str>) -> Answer {
        if input.trim().is_empty() {
            return Err(exposed(400, "'input' is empty.", "invalid_request_error"));
        }
        let voice = match voice.map(str::trim) {
            None | Some("") => None,
            Some(v) if v.eq_ignore_ascii_case("default") || OPENAI_VOICES.contains(&v.to_ascii_lowercase().as_str()) => None,
            Some(v) => Some(v.to_string()),
        }
        .or_else(|| self.chosen_voice());
        let mut body = Value::obj().with("input", Value::str(input));
        if let Some(v) = voice {
            body.set("voice", Value::str(v));
        }
        let port = self.engine_port()?;
        self.in_flight.fetch_add(1, Ordering::Relaxed);
        let result = (|| -> io::Result<()> {
            let mut up = TcpStream::connect(SocketAddr::from(([127, 0, 0, 1], port)))?;
            let b = body.to_json();
            write!(up, "POST /v1/audio/speech HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", b.len())?;
            up.write_all(b.as_bytes())?;
            io::copy(&mut up, client)?;
            Ok(())
        })();
        self.in_flight.fetch_sub(1, Ordering::Relaxed);
        if let Some(e) = self.engine.lock().unwrap().as_mut() {
            e.last = Instant::now();
        }
        result.map_err(|e| exposed(502, format!("Bộ đọc ngắt giữa chừng: {e}"), "server_error"))
    }

    // ── Routes ───────────────────────────────────────────────────────────────────────────────────────

    pub fn handle(self: &Arc<Self>, head: &Head, early: &[u8], client: &mut TcpStream) -> io::Result<()> {
        let path = head.path().to_string();
        match self.route(head, &path, early, client) {
            Ok(()) => Ok(()),
            Err(Exposed(status, message, kind)) => {
                if status >= 500 {
                    eprintln!("[now-server] giọng đọc {} {} {} {}", head.method, path, status, message);
                }
                let headers: &[(&str, &str)] = if status == 503 { &[("Retry-After", "2")] } else { &[] };
                let mut all = vec![("Content-Type", "application/json; charset=utf-8"), ("Cache-Control", "no-store")];
                all.extend_from_slice(headers);
                http::respond(client, status, &all, error_body(&message, kind).to_json().as_bytes())
            }
        }
    }

    fn body(&self, head: &Head, early: &[u8], client: &mut TcpStream) -> Result<Value, Exposed> {
        let raw = match http::read_body(client, head, early, BODY_LIMIT) {
            Ok(b) => b,
            Err(BodyError::TooLarge) => return Err(exposed(413, "Nội dung yêu cầu quá lớn.", "invalid_request_error")),
            Err(BodyError::Io(_)) => return Err(exposed(400, "Body must be a JSON object.", "invalid_request_error")),
        };
        let text = String::from_utf8_lossy(&raw);
        let v = json::parse(if text.trim().is_empty() { "{}" } else { &text }).map_err(|_| exposed(400, "Body must be a JSON object.", "invalid_request_error"))?;
        if !v.is_obj() {
            return Err(exposed(400, "Body must be a JSON object.", "invalid_request_error"));
        }
        Ok(v)
    }

    fn route(self: &Arc<Self>, head: &Head, path: &str, early: &[u8], client: &mut TcpStream) -> Answer {
        if !same_origin(head, self.port) {
            return Err(exposed(403, "Origin not allowed.", "forbidden"));
        }
        let method = head.method.as_str();
        let only = |m: &str| if method == m { Ok(()) } else { Err(exposed(405, format!("{m} only."), "invalid_request_error")) };
        let io = |_: io::Error| exposed(500, "Lỗi nội bộ.", "server_error");
        match path {
            "/api/tts" => {
                only("GET")?;
                send(client, 200, &self.status()).map_err(io)
            }
            "/api/tts/install" => {
                only("POST")?;
                self.start_install()?;
                send(client, 200, &self.status()).map_err(io)
            }
            "/api/tts/cancel" => {
                only("POST")?;
                self.cancel.store(true, Ordering::Relaxed);
                send(client, 200, &self.status()).map_err(io)
            }
            "/api/tts/remove" => {
                only("POST")?;
                self.remove()?;
                send(client, 200, &self.status()).map_err(io)
            }
            "/api/tts/voices" | "/v1/audio/voices" => {
                only("GET")?;
                let mut v = self.voice_list()?;
                if let Some(chosen) = self.chosen_voice() {
                    v.set("default", Value::str(chosen));
                }
                send(client, 200, &v).map_err(io)
            }
            "/api/tts/voice" => {
                only("POST")?;
                let body = self.body(head, early, client)?;
                let voice = body.get("voice").and_then(Value::as_str).unwrap_or_default().trim().to_string();
                if !voice.is_empty() && !self.voice_ids().contains(&voice) {
                    return Err(exposed(400, format!("Không có giọng '{voice}'."), "invalid_request_error"));
                }
                let mut s = self.settings();
                s.set("voice", if voice.is_empty() { Value::Null } else { Value::str(voice) });
                std::fs::create_dir_all(&self.dir).map_err(io)?;
                std::fs::write(self.dir.join("settings.json"), s.to_pretty()).map_err(io)?;
                send(client, 200, &self.status()).map_err(io)
            }
            "/api/tts/speak" | "/v1/audio/speech" => {
                only("POST")?;
                let body = self.body(head, early, client)?;
                let input = body.get("input").or_else(|| body.get("text")).and_then(Value::as_str).unwrap_or_default().to_string();
                if input.chars().count() > 4096 {
                    return Err(exposed(400, "'input' is longer than 4096 characters.", "invalid_request_error"));
                }
                match body.get("response_format").and_then(Value::as_str) {
                    None | Some("wav") => {}
                    Some(f) => return Err(exposed(400, format!("response_format '{f}' is not supported; use 'wav'."), "invalid_request_error")),
                }
                if let Some(speed) = body.get("speed").map(Value::number) {
                    if (speed - 1.0).abs() > 1e-6 {
                        return Err(exposed(400, "Only speed 1.0 is supported.", "invalid_request_error"));
                    }
                }
                self.speak(client, &input, body.get("voice").and_then(Value::as_str))
            }
            _ => Err(exposed(404, "Not found.", "invalid_request_error")),
        }
    }
}

fn not_installed() -> Exposed {
    exposed(503, "Chưa có bộ giọng đọc: mở Dev Buddy → Cài đặt → Giọng đọc để tải về.", "not_installed")
}

/// A request from the app itself (no Origin) or from the dashboard on this port: a web page elsewhere
/// must not start a 550 MB download or delete the kit.
fn same_origin(head: &Head, port: u16) -> bool {
    match head.header("origin") {
        None => true,
        Some(o) => o == format!("http://localhost:{port}") || o == format!("http://127.0.0.1:{port}"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn head(method: &str, target: &str, origin: Option<&str>) -> Head {
        let mut headers = vec![("Host".to_string(), "localhost".to_string())];
        if let Some(o) = origin {
            headers.push(("Origin".to_string(), o.to_string()));
        }
        Head { method: method.into(), target: target.into(), version: "HTTP/1.1".into(), headers }
    }

    #[test]
    fn paths() {
        for p in ["/api/tts", "/api/tts/install", "/v1/audio/speech", "/v1/audio/voices"] {
            assert!(is_tts_path(p), "{p}");
        }
        for p in ["/api/ttsx", "/v1/models", "/v1/chat/completions", "/api/ai"] {
            assert!(!is_tts_path(p), "{p}");
        }
    }

    #[test]
    fn origins() {
        assert!(same_origin(&head("POST", "/api/tts/remove", None), 4400));
        assert!(same_origin(&head("POST", "/api/tts/remove", Some("http://localhost:4400")), 4400));
        assert!(same_origin(&head("POST", "/api/tts/remove", Some("http://127.0.0.1:4400")), 4400));
        assert!(!same_origin(&head("POST", "/api/tts/remove", Some("https://evil.example")), 4400));
        assert!(!same_origin(&head("POST", "/api/tts/remove", Some("null")), 4400));
        assert!(!same_origin(&head("POST", "/api/tts/remove", Some("http://localhost:4401")), 4400));
    }

    fn temp_dir(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("now-tts-test-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    fn tts_at(dir: &Path) -> Tts {
        Tts {
            port: 4400,
            dir: dir.to_path_buf(),
            kit: Kit { url: KIT_URL.into(), sha256: KIT_SHA256.into(), size: KIT_SIZE },
            idle: Duration::from_secs(300),
            job: Mutex::new(Job::default()),
            cancel: AtomicBool::new(false),
            engine: Mutex::new(None),
            in_flight: AtomicUsize::new(0),
            voices: Mutex::new(None),
        }
    }

    #[test]
    fn installed_needs_engine_and_every_model_file() {
        let d = temp_dir("installed");
        let t = tts_at(&d);
        assert!(!t.installed());
        std::fs::create_dir_all(d.join("bin")).unwrap();
        std::fs::write(d.join(ENGINE), b"#!/bin/sh\n").unwrap();
        std::fs::write(d.join("models.json"), r#"{"files":[{"dest":"model/a.onnx","size":3},{"dest":"codec/b.data","size":2}]}"#).unwrap();
        assert!(!t.installed());
        std::fs::create_dir_all(d.join("model")).unwrap();
        std::fs::create_dir_all(d.join("codec")).unwrap();
        std::fs::write(d.join("model/a.onnx"), b"abc").unwrap();
        std::fs::write(d.join("codec/b.data"), b"x").unwrap();
        assert!(!t.installed(), "a short file is not installed");
        std::fs::write(d.join("codec/b.data"), b"xy").unwrap();
        assert!(t.installed());
        assert_eq!(t.disk_bytes(), 10 + 3 + 2 + std::fs::metadata(d.join("models.json")).unwrap().len());
        std::fs::write(d.join("models.json"), r#"{"files":[{"dest":"../escape","size":1}]}"#).unwrap();
        assert!(!t.installed(), "a path out of the folder is refused");
        std::fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn status_before_install() {
        let d = temp_dir("status");
        let t = tts_at(&d);
        let s = t.status();
        assert!(s.get("installed").unwrap().is_false());
        assert!(s.get("engine").unwrap().is_false());
        assert_eq!(s.get("voice"), Some(&Value::Null));
        assert_eq!(s.get("kit_wanted").and_then(Value::as_str), Some(KIT_VERSION));
        assert!(t.engine_port().is_err());
        std::fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn settings_round_trip() {
        let d = temp_dir("settings");
        let t = tts_at(&d);
        assert_eq!(t.chosen_voice(), None);
        std::fs::write(d.join("settings.json"), r#"{"voice":"ngoc_huyen"}"#).unwrap();
        assert_eq!(t.chosen_voice().as_deref(), Some("ngoc_huyen"));
        std::fs::write(d.join("settings.json"), "not json").unwrap();
        assert_eq!(t.chosen_voice(), None);
        std::fs::remove_dir_all(&d).unwrap();
    }
}
