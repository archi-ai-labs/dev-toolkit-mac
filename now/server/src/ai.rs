//! The AI port (src/ai/proxy.js, keys.js, relay.js): one OpenAI-style door in front of OpenRouter, Groq, Claude and
//! local servers, Claude's own Messages API beside it, and the routes the app uses to manage them. A body passed on in
//! its own format keeps every byte but the model name; claude.rs translates for a chat with Claude.
//! No retries here: the callers' SDKs do that, helped by the headers of the source (`passed_on`).
//! Keys pushed by the app live only in this process's memory; environment variables are the other source.
//! A key in memory belongs to the address its provider had when the key came: once that address changes, through
//! this port, MCP or the file itself, the key is forgotten, so it never goes to an address it was not given for.

use crate::catalog::{self, Catalog, Provider};
use crate::claude;
use crate::http::{self, BodyError, Chunked, Head};
use crate::json::{self, Value};
use crate::upstream::{self, Cancel, Failure, Request, Response};
use std::collections::HashMap;
use std::io::{self, Read};
use std::net::{Shutdown, TcpStream};
use std::ops::Range;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// For the routes that manage the port.
const BODY_LIMIT: usize = 1_000_000;
/// For what goes to a model: Claude's own limit for one message with its images (docs: Claude API errors, 128 MB).
const AI_BODY_LIMIT: usize = 128 * 1024 * 1024;
const LIVE_MS: u64 = 4000;
const LIVE_CAP: usize = 3000;
const LIVE_TTL_MS: u64 = 60 * 60_000;
const LIVE_RETRY_MS: u64 = 5 * 60_000;

pub fn is_ai_path(path: &str) -> bool {
    path == "/v1" || path.starts_with("/v1/") || path == "/api/ai" || path.starts_with("/api/ai/")
}

/// How long a source may stay silent. No limit on the whole answer: as long as something comes, it goes on. A caller
/// that gives up earlier closes its connection, which stops the source too.
pub struct Patience {
    /// A stream, before its first byte (a large local model being loaded) and between two. As long as Anthropic's SDK.
    pub stream: Duration,
    /// An answer in one piece: nothing comes until all of it is written. The longest wait of Anthropic's SDK.
    pub whole: Duration,
}

pub struct Ai {
    pub patience: Patience,
    pub body_limit: usize,
    pub port: u16,
    keys: Mutex<HashMap<String, (String, String)>>, // provider id: key, the address it was given for
    live: Mutex<HashMap<String, (Value, u64, u64)>>, // result, at, until
    asking: Mutex<HashMap<String, Arc<Mutex<()>>>>, // one question at a time per provider
    pub file: Box<dyn Fn() -> PathBuf + Send + Sync>,
    pub env: Box<dyn Fn(&str) -> Option<String> + Send + Sync>,
}

/// An error the caller may see: status, message, type (proxy.js `expose`).
struct Exposed(u16, String, &'static str);
type Answer = Result<(), Exposed>;

fn exposed(status: u16, message: impl Into<String>, kind: &'static str) -> Exposed {
    Exposed(status, message.into(), kind)
}
fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0)
}
fn anthropic_version(p: &Provider) -> String {
    p.api_version.clone().filter(|v| !v.is_empty()).unwrap_or_else(|| catalog::ANTHROPIC_VERSION.into())
}
fn send(client: &mut TcpStream, status: u16, v: &Value) -> io::Result<()> {
    http::respond_json(client, status, &v.to_json())
}
/// Whose words an answer of the port itself is in.
#[derive(Clone, Copy, PartialEq)]
enum Style {
    OpenAi,
    Claude,
}

impl Style {
    fn of(path: &str) -> Style {
        if path == "/v1/messages" || path.starts_with("/v1/messages/") { Style::Claude } else { Style::OpenAi }
    }
    fn error(self, status: u16, message: &str, kind: &str) -> Value {
        if self == Style::OpenAi {
            return error_body(message, kind);
        }
        let kind = match status {
            401 => "authentication_error",
            404 => "not_found_error",
            413 => "request_too_large",
            504 => "timeout_error",
            500.. => "api_error",
            _ => "invalid_request_error",
        };
        Value::obj().with("type", Value::str("error")).with("error", Value::obj().with("type", Value::str(kind)).with("message", Value::str(message)))
    }
    /// The same inside a stream that has begun. The blank line first ends whatever was cut.
    fn stream_error(self, message: &str) -> String {
        let name = if self == Style::Claude { "event: error\n" } else { "" };
        format!("\n\n{name}data: {}\n\n", self.error(504, message, "timeout").to_json())
    }
}

/// Notices that the caller went away, before the first byte of an answer as well as after, and stops the source.
/// The request has been read whole, so a waiting caller sends nothing more: the read ends only when it closes.
struct Watch {
    cancel: Cancel,
    client: Option<TcpStream>,
    done: Arc<AtomicBool>,
}

impl Watch {
    fn start(client: &TcpStream) -> Watch {
        let w = Watch { cancel: Cancel::default(), client: client.try_clone().ok(), done: Arc::default() };
        if let Some(mut c) = client.try_clone().ok().filter(|_| w.client.is_some()) {
            let (cancel, done) = (w.cancel.clone(), w.done.clone());
            std::thread::spawn(move || {
                let mut buf = [0u8; 1024];
                while matches!(c.read(&mut buf), Ok(n) if n > 0) {} // the answer closes the connection: extra bytes have no use
                if !done.load(Ordering::SeqCst) {
                    cancel.cancel();
                }
            });
        }
        w
    }
}

impl Drop for Watch {
    fn drop(&mut self) {
        self.done.store(true, Ordering::SeqCst);
        if let Some(c) = &self.client {
            let _ = c.shutdown(Shutdown::Read); // wakes the thread
        }
    }
}

/// The headers of a source that its SDKs act on or show: when to try again, how much is left, which request it was.
fn passed_on(res: &Response) -> Vec<(String, String)> {
    let wanted = |name: &str| {
        let n = name.to_ascii_lowercase();
        ["retry-after", "retry-after-ms", "x-should-retry", "request-id", "x-request-id"].contains(&n.as_str())
            || n.contains("ratelimit")
            || n.starts_with("anthropic-")
    };
    res.headers.iter().filter(|(k, _)| wanted(k)).cloned().collect()
}

/// The last of the fields called `name`, as JSON.parse picks it.
fn field(fields: &[(String, Range<usize>)], raw: &[u8], name: &str) -> Option<Value> {
    let (_, at) = fields.iter().rev().find(|(k, _)| k == name)?;
    json::parse(std::str::from_utf8(&raw[at.clone()]).ok()?).ok()
}

fn error_body(message: &str, kind: &str) -> Value {
    Value::obj().with("error", Value::obj().with("message", Value::str(message)).with("type", Value::str(kind)))
}

impl Ai {
    pub fn new(port: u16) -> Ai {
        Ai {
            patience: Patience { stream: Duration::from_secs(600), whole: Duration::from_secs(3600) },
            body_limit: AI_BODY_LIMIT,
            port,
            keys: Mutex::new(HashMap::new()),
            live: Mutex::new(HashMap::new()),
            asking: Mutex::new(HashMap::new()),
            file: Box::new(catalog::config_path),
            env: Box::new(|name| std::env::var(name).ok()),
        }
    }

    fn load(&self) -> Catalog {
        catalog::load(&(self.file)())
    }

    // ── Keys (keys.js) ───────────────────────────────────────────────────────────────────────────────

    /// The key held for `p` at the address it has now; one given for another address is dropped.
    fn held(&self, p: &Provider) -> Option<String> {
        let mut keys = self.keys.lock().unwrap();
        if keys.get(&p.id)?.1 != p.base_url {
            keys.remove(&p.id);
        }
        keys.get(&p.id).map(|(key, _)| key.clone())
    }
    /// Drops the keys of providers that moved to another address or are gone.
    fn forget_moved(&self) {
        let cat = self.load();
        self.keys.lock().unwrap().retain(|id, (_, base)| cat.providers.iter().any(|p| p.id == *id && p.base_url == *base));
    }

    /// (ready, from): from is "local", "memory", "env" or None.
    fn key_state(&self, p: &Provider) -> (bool, Option<&'static str>) {
        if p.mode != "key" {
            return (true, Some("local"));
        }
        if self.held(p).is_some() {
            return (true, Some("memory"));
        }
        match &p.api_key_env {
            Some(name) if (self.env)(name).is_some_and(|v| !v.is_empty()) => (true, Some("env")),
            _ => (false, None),
        }
    }
    fn key_value(&self, p: &Provider) -> Option<String> {
        if p.mode != "key" {
            return None;
        }
        self.held(p).or_else(|| p.api_key_env.as_deref().and_then(|n| (self.env)(n)).filter(|v| !v.is_empty()))
    }

    // ── Routes ───────────────────────────────────────────────────────────────────────────────────────

    pub fn handle(&self, head: &Head, early: &[u8], client: &mut TcpStream) -> io::Result<()> {
        let path = head.path().to_string();
        let mut started = false; // set once a streamed answer has begun
        match self.route(head, &path, early, client, &mut started) {
            Ok(()) => Ok(()),
            Err(_) if started => Ok(()), // the head is out: closing is all that is left
            Err(Exposed(status, message, kind)) => {
                eprintln!("[now-server] cổng AI {} {} {} {}", head.method, path, status, message);
                send(client, status, &Style::of(&path).error(status, &message, kind))?;
                if status == 413 {
                    http::linger(client);
                }
                Ok(())
            }
        }
    }

    fn raw(&self, head: &Head, early: &[u8], client: &mut TcpStream, limit: usize) -> Result<Vec<u8>, Exposed> {
        match http::read_body(client, head, early, limit) {
            Ok(b) if b.is_empty() => Ok(b"{}".to_vec()),
            Ok(b) => Ok(b),
            Err(BodyError::TooLarge) => Err(exposed(413, format!("Nội dung yêu cầu quá lớn, tối đa {} MB.", limit / 1_000_000), "proxy_error")),
            Err(BodyError::Io(_)) => Err(exposed(400, "Body không phải JSON.", "bad_request")),
        }
    }
    fn body(&self, head: &Head, early: &[u8], client: &mut TcpStream) -> Result<Value, Exposed> {
        let raw = self.raw(head, early, client, BODY_LIMIT)?;
        json::parse(&String::from_utf8_lossy(&raw)).map_err(|_| exposed(400, "Body không phải JSON.", "bad_request"))
    }
    fn object(&self, head: &Head, early: &[u8], client: &mut TcpStream) -> Result<Value, Exposed> {
        let v = self.body(head, early, client)?;
        if !v.is_obj() {
            return Err(exposed(400, "Body phải là object.", "bad_request"));
        }
        Ok(v)
    }

    fn route(&self, head: &Head, path: &str, early: &[u8], client: &mut TcpStream, started: &mut bool) -> Answer {
        let method = head.method.as_str();
        let only = |m: &str, msg: &str| if method == m { Ok(()) } else { Err(exposed(405, msg, "method_not_allowed")) };
        let io = |_: io::Error| exposed(500, "Cổng AI gặp lỗi nội bộ.", "proxy_error");
        let file = (self.file)();
        let fail = |f: catalog::Fail| exposed(f.status, f.message, "bad_request");

        match path {
            "/v1/models" => {
                only("GET", "GET.")?;
                let cap = head.query("capability").filter(|c| !c.is_empty());
                if let Some(c) = &cap {
                    if !catalog::CAPABILITIES.contains(&c.as_str()) {
                        return Err(exposed(400, format!("capability phải là {}.", catalog::CAPABILITIES.join(", ")), "bad_request"));
                    }
                }
                send(client, 200, &models_of(&self.load(), cap.as_deref())).map_err(io)
            }
            "/v1/chat/completions" | "/v1/embeddings" | "/v1/messages" | "/v1/messages/count_tokens" => {
                only("POST", "POST.")?;
                self.ask(head, path, early, client, started)
            }
            "/api/ai" => {
                only("GET", "GET.")?;
                send(client, 200, &self.status_of(&self.load())).map_err(io)
            }
            "/api/ai/live" => {
                only("GET", "GET.")?;
                send(client, 200, &self.live_all()).map_err(io)
            }
            "/api/ai/nodes" => {
                only("POST", "POST.")?;
                let mut body = self.object(head, early, client)?;
                body.remove("apiKey");
                if body.get("mode").and_then(Value::as_str) == Some("key") && !body.get("apiKeyEnv").is_some_and(Value::truthy) {
                    if let Some(id) = body.get("id").and_then(Value::as_str) {
                        let env = format!("{}_API_KEY", id.to_uppercase().replace('-', "_"));
                        body.set("apiKeyEnv", Value::str(env));
                    }
                }
                let p = catalog::save_node(&file, &body).map_err(fail)?;
                let v = Value::obj().with("ok", Value::Bool(true)).with("id", Value::str(&p.id)).with("plugged", Value::Bool(p.plugged));
                send(client, 201, &v).map_err(io)
            }
            "/api/ai/keys" => {
                only("POST", "POST.")?;
                let body = self.body(head, early, client)?;
                let id = body.get("provider").and_then(Value::as_str).unwrap_or("");
                let cat = self.load();
                let p = cat.providers.iter().find(|p| p.id == id).ok_or_else(|| exposed(404, "Không có nguồn này.", "provider_not_found"))?;
                if p.mode != "key" {
                    return Err(exposed(400, "Nguồn local không nhận khóa.", "bad_request"));
                }
                let key = body.get("apiKey").and_then(Value::as_str).filter(|k| !k.is_empty() && !k.chars().any(char::is_whitespace));
                let key = key.ok_or_else(|| exposed(400, "Khóa trống hoặc có khoảng trắng.", "bad_request"))?;
                self.keys.lock().unwrap().insert(p.id.clone(), (key.to_string(), p.base_url.clone()));
                let v = Value::obj().with("ok", Value::Bool(true)).with("provider", Value::str(&p.id)).with("keyFrom", Value::str("memory"));
                send(client, 200, &v).map_err(io)
            }
            _ => {
                if let Some(rest) = path.strip_prefix("/api/ai/keys/") {
                    only("DELETE", "DELETE.")?;
                    let id = http::decode(rest).ok_or_else(|| exposed(500, "Cổng AI gặp lỗi nội bộ.", "proxy_error"))?;
                    self.keys.lock().unwrap().remove(&id);
                    return send(client, 200, &Value::obj().with("ok", Value::Bool(true)).with("provider", Value::str(id))).map_err(io);
                }
                if let Some(rest) = path.strip_prefix("/api/ai/nodes/") {
                    let decode = |s: &str| http::decode(s).ok_or_else(|| exposed(500, "Cổng AI gặp lỗi nội bộ.", "proxy_error"));
                    if let Some(raw_id) = rest.strip_suffix("/plug").filter(|s| !s.is_empty() && !s.contains('/')) {
                        only("POST", "POST.")?;
                        let id = decode(raw_id)?;
                        let body = self.object(head, early, client)?;
                        let Some(Value::Bool(plugged)) = body.get("plugged") else {
                            return Err(exposed(400, "plugged phải là true hoặc false.", "bad_request"));
                        };
                        let v = catalog::set_plugged(&file, &id, *plugged).map_err(fail)?;
                        return send(client, 200, &v).map_err(io);
                    }
                    if !rest.is_empty() && !rest.contains('/') {
                        let id = decode(rest)?;
                        return match method {
                            "POST" => {
                                let mut body = self.object(head, early, client)?;
                                body.remove("apiKey");
                                let v = catalog::update_node(&file, &id, &body).map_err(fail)?;
                                self.forget_moved();
                                send(client, 200, &v).map_err(io)
                            }
                            "DELETE" => {
                                let v = catalog::remove_node(&file, &id).map_err(fail)?;
                                self.forget_moved();
                                send(client, 200, &v).map_err(io)
                            }
                            _ => Err(exposed(405, "POST hoặc DELETE.", "method_not_allowed")),
                        };
                    }
                }
                Err(exposed(404, "Không có đường này trên cổng AI.", "not_found"))
            }
        }
    }

    fn status_of(&self, cat: &Catalog) -> Value {
        let providers = cat.providers.iter().map(|p| {
            let (ready, from) = self.key_state(p);
            Value::obj()
                .with("id", Value::str(&p.id))
                .with("mode", Value::str(&p.mode))
                .with("adapter", Value::str(&p.adapter))
                .with("baseUrl", Value::str(&p.base_url))
                .with("passthrough", Value::Bool(p.passthrough))
                .with("plugged", Value::Bool(p.plugged))
                .with("builtin", Value::Bool(p.builtin))
                .with("ready", Value::Bool(ready))
                .with("keyFrom", from.map(Value::str).unwrap_or(Value::Null))
                .with("apiKeyEnv", p.api_key_env.as_deref().filter(|s| !s.is_empty()).map(Value::str).unwrap_or(Value::Null))
                .with("vault", p.vault.as_deref().map(Value::str).unwrap_or(Value::Null))
                .with("models", Value::Arr(p.models.iter().map(catalog::model_json).collect()))
        });
        Value::obj()
            .with("port", Value::int(self.port.into()))
            .with("baseUrl", Value::str(format!("http://127.0.0.1:{}/v1", self.port)))
            .with("providers", Value::Arr(providers.collect()))
            .with("ignored", ignored_json(cat))
    }

    // ── Live model lists (/api/ai/live) ──────────────────────────────────────────────────────────────

    fn live_all(&self) -> Value {
        let cat = self.load();
        let plugged: Vec<&Provider> = cat.providers.iter().filter(|p| p.plugged).collect();
        let results: Vec<Value> = std::thread::scope(|s| {
            let jobs: Vec<_> = plugged.iter().map(|p| s.spawn(move || self.live_cached(p))).collect();
            jobs.into_iter().map(|j| j.join().unwrap_or(Value::Null)).collect()
        });
        Value::obj().with("port", Value::int(self.port.into())).with("providers", Value::Arr(results))
    }

    fn live_cached(&self, p: &Provider) -> Value {
        let key = format!("{}|{}|{}", p.id, p.adapter, p.base_url);
        // Whoever comes while the provider is being asked waits here, then finds the answer kept below.
        let gate = self.asking.lock().unwrap().entry(key.clone()).or_default().clone();
        let _turn = gate.lock().unwrap_or_else(|e| e.into_inner());
        let now = now_ms();
        if let Some((result, at, until)) = self.live.lock().unwrap().get(&key) {
            if now < *until {
                return result.clone().with("at", Value::int(*at as i64)).with("next", Value::int(*until as i64));
            }
        }
        let result = self.live_of(p);
        if result.get("reason").and_then(Value::as_str) == Some("no-key") {
            return result; // nothing was sent: ask again as soon as a key comes
        }
        let ok = result.get("ok").is_some_and(Value::is_true);
        let limited = result.get("reason").and_then(Value::as_str) == Some("http") && result.get("status") == Some(&Value::int(429));
        let until = now + if ok || limited { LIVE_TTL_MS } else { LIVE_RETRY_MS };
        self.live.lock().unwrap().insert(key, (result.clone(), now, until));
        result.with("at", Value::int(now as i64)).with("next", Value::int(until as i64))
    }

    fn live_of(&self, p: &Provider) -> Value {
        let t0 = Instant::now();
        let base = Value::obj().with("id", Value::str(&p.id));
        let ms = |t0: Instant| Value::int(t0.elapsed().as_millis() as i64);
        if !self.key_state(p).0 {
            return base.with("ok", Value::Bool(false)).with("reason", Value::str("no-key"));
        }
        let key = self.key_value(p);
        let anthropic = p.adapter == "anthropic";
        let url = if anthropic { format!("{}/v1/models?limit=1000", p.base_url) } else { format!("{}/models", p.base_url) };
        let mut headers = vec![("accept".to_string(), "application/json".to_string())];
        if anthropic {
            if let Some(k) = &key {
                headers.push(("x-api-key".into(), k.clone()));
            }
            headers.push(("anthropic-version".into(), anthropic_version(p)));
        } else if let Some(k) = &key {
            headers.push(("authorization".into(), format!("Bearer {k}")));
        }
        let req = Request { method: "GET", url: &url, headers, body: None, silence: Duration::from_millis(LIVE_MS), total: Some(Duration::from_millis(LIVE_MS)) };
        let mut res = match upstream::send(req, &Cancel::default()) {
            Ok(r) => r,
            Err(f) => {
                let reason = if matches!(f, Failure::Timeout) { "timeout" } else { "unreachable" };
                return base.with("ok", Value::Bool(false)).with("reason", Value::str(reason)).with("ms", ms(t0));
            }
        };
        if !res.ok() {
            return base.with("ok", Value::Bool(false)).with("reason", Value::str("http")).with("status", Value::int(res.status.into())).with("ms", ms(t0));
        }
        let parsed = res.read_all().ok().and_then(|b| json::parse(&String::from_utf8_lossy(&b)).ok());
        let Some(doc) = parsed else {
            return base.with("ok", Value::Bool(false)).with("reason", Value::str("bad-reply")).with("ms", ms(t0));
        };
        let (ids, free, chat) = live_lists(&doc);
        let silent = silent_of(&doc, &ids);
        base.with("ok", Value::Bool(true))
            .with("ms", ms(t0))
            .with("total", Value::int(ids.len() as i64))
            .with("models", Value::strs(&ids[..ids.len().min(LIVE_CAP)]))
            .with("free", Value::strs(&free))
            .with("chat", Value::strs(&chat))
            .with("silent", Value::strs(&silent))
    }

    // ── To a model ───────────────────────────────────────────────────────────────────────────────────

    /// `/v1/chat/completions`, `/v1/embeddings` and Claude's `/v1/messages*`: finds the source of the model, puts in
    /// its key and its name for the model, and passes the answer on as it arrives.
    fn ask(&self, head: &Head, path: &str, early: &[u8], client: &mut TcpStream, started: &mut bool) -> Answer {
        let not_json = |_| exposed(400, "Body không phải JSON.", "bad_request");
        let mut raw = self.raw(head, early, client, self.body_limit)?;
        let fields = json::fields(std::str::from_utf8(&raw).map_err(|_| not_json(String::new()))?).map_err(not_json)?;
        let fields = fields.ok_or_else(|| exposed(400, "Body phải là object.", "bad_request"))?;
        let model = field(&fields, &raw, "model").and_then(|m| m.as_str().filter(|m| !m.is_empty()).map(String::from));
        let model = model.ok_or_else(|| exposed(400, "Thiếu model.", "bad_request"))?;
        let stream = field(&fields, &raw, "stream").is_some_and(|v| v.is_true());

        let cat = self.load();
        let found = catalog::find_model(&cat, &model)
            .ok_or_else(|| exposed(404, format!("Không có model \"{model}\". Xem GET /v1/models."), "model_not_found"))?;
        let p = found.provider;
        let style = Style::of(path);
        let claude = p.adapter == "anthropic";
        if style == Style::Claude && !claude {
            return Err(exposed(400, format!("Model \"{model}\" thuộc nguồn {}, không phải Claude. Gọi nó qua POST /v1/chat/completions.", p.id), "bad_request"));
        }
        if claude && path == "/v1/embeddings" {
            return Err(exposed(400, format!("Nguồn {} không có embeddings.", p.id), "bad_request"));
        }
        if !self.key_state(p).0 {
            let env = p.api_key_env.clone().unwrap_or_else(|| "undefined".into());
            return Err(exposed(401, format!("Thiếu khóa cho {}. Đặt {env}, hoặc POST /api/ai/keys từ app.", p.id), "missing_key"));
        }
        let key = self.key_value(p);

        // Only these headers go out. The caller's own Authorization or x-api-key stays here.
        let mut headers = vec![("content-type".to_string(), "application/json".to_string())];
        let translate = claude && style == Style::OpenAi;
        let mut counting = false;
        if translate {
            let openai = json::parse(std::str::from_utf8(&raw).unwrap_or("")).map_err(not_json)?;
            raw = Vec::new(); // images are large: not kept twice
            counting = openai.get("stream_options").and_then(|o| o.get("include_usage")).is_some_and(Value::is_true);
            let body = claude::to_anthropic_body(&openai, &found.upstream).map_err(|e| exposed(400, e, "bad_request"))?;
            drop(openai);
            raw.extend(body.to_json().into_bytes());
        } else {
            let name = Value::str(&found.upstream).to_json();
            for (_, at) in fields.iter().rev().filter(|(k, _)| k == "model") {
                raw.splice(at.clone(), name.bytes());
            }
        }
        let url = if claude {
            headers.push(("x-api-key".into(), key.unwrap_or_default()));
            let sent = |name: &str| if translate { None } else { head.header(name).map(String::from) };
            headers.push(("anthropic-version".into(), sent("anthropic-version").unwrap_or_else(|| anthropic_version(p))));
            if !translate {
                headers.extend(head.headers.iter().filter(|(k, _)| k.eq_ignore_ascii_case("anthropic-beta")).cloned());
            }
            // The SDK's `client.beta` adds this one to the path.
            let beta = if !translate && head.query("beta").as_deref() == Some("true") { "?beta=true" } else { "" };
            format!("{}{}{beta}", p.base_url, if translate { "/v1/messages" } else { path })
        } else {
            if p.id == "openrouter" {
                headers.push(("x-title".into(), "Dev Buddy".into()));
            }
            if let Some(k) = key {
                headers.push(("authorization".into(), format!("Bearer {k}")));
            }
            format!("{}{}", p.base_url, path.strip_prefix("/v1").unwrap_or(path))
        };

        let io = |_: io::Error| exposed(500, "Cổng AI gặp lỗi nội bộ.", "proxy_error");
        let _ = client.set_nodelay(true);
        let watch = Watch::start(client);
        let silence = if stream { self.patience.stream } else { self.patience.whole };
        let req = Request { method: "POST", url: &url, headers, body: Some(raw), silence, total: None };
        let late = || exposed(504, if claude { "Claude không trả lời kịp." } else { "Nguồn không trả lời kịp." }, "timeout");
        let mut res = match upstream::send(req, &watch.cancel) {
            Ok(r) => r,
            Err(Failure::Gone) => {
                *started = true; // nobody is there to answer
                return Ok(());
            }
            Err(Failure::Timeout) => return Err(late()),
            Err(Failure::Unreachable) => return Err(exposed(502, if claude { "Không nối được tới Claude." } else { "Không nối được tới nguồn." }, "upstream_unreachable")),
        };
        let mut extra = passed_on(&res);
        if translate && res.header("x-request-id").is_empty() && !res.header("request-id").is_empty() {
            extra.push(("x-request-id".into(), res.header("request-id").into())); // where OpenAI's SDKs look
        }

        if stream && res.ok() && (translate || res.is_stream()) {
            *started = true;
            let mut out = Chunked::start(client, res.status, "text/event-stream; charset=utf-8", &extra).map_err(io)?;
            let mut said = translate.then(|| claude::Stream::new(&found.public_id, counting));
            let mut buf = [0u8; 8192];
            loop {
                let end = match res.read(&mut buf) {
                    Ok(0) => said.as_mut().map(|s| s.close()),
                    Ok(n) => {
                        match &mut said {
                            Some(s) => out.send(s.feed(&buf[..n]).as_bytes()).map_err(io)?,
                            None => out.send(&buf[..n]).map_err(io)?,
                        }
                        continue;
                    }
                    Err(_) if watch.cancel.is_cancelled() => return Ok(()),
                    Err(e) => {
                        let silent = e.kind() == io::ErrorKind::TimedOut;
                        match &mut said {
                            Some(s) if silent => Some(s.fail(&late().1, "timeout", None)),
                            Some(s) => Some(s.close()),
                            // In the source's own format a cut is what it is without the port: a broken connection.
                            // Only the port knows about a silence, so it says so first.
                            None => {
                                if silent {
                                    out.send(style.stream_error(&late().1).as_bytes()).map_err(io)?;
                                }
                                return Err(io(e));
                            }
                        }
                    }
                };
                out.send(end.unwrap_or_default().as_bytes()).map_err(io)?;
                return out.finish().map_err(io);
            }
        }

        let raw = match res.read_all() {
            Ok(raw) => raw,
            Err(_) if watch.cancel.is_cancelled() => {
                *started = true;
                return Ok(());
            }
            Err(e) if e.kind() == io::ErrorKind::TimedOut => return Err(late()),
            Err(_) => return Err(exposed(502, "Nguồn ngắt giữa chừng, câu trả lời chưa trọn.", "upstream_cut")),
        };
        let mut head = vec![("Cache-Control", "no-store")];
        head.extend(extra.iter().map(|(k, v)| (k.as_str(), v.as_str())));
        if !translate {
            let ctype = res.header("content-type");
            head.push(("Content-Type", if ctype.is_empty() { "application/json; charset=utf-8" } else { ctype }));
            return http::respond(client, res.status, &head, &raw).map_err(io);
        }
        head.push(("Content-Type", "application/json; charset=utf-8"));
        let reply = json::parse(&String::from_utf8_lossy(&raw));
        let answer = if res.ok() {
            claude::from_anthropic(&reply.map_err(|_| exposed(502, "Claude trả lời không đọc được.", "bad_reply"))?, &found.public_id)
        } else {
            let error = reply.ok().and_then(|v| v.get("error").cloned()).unwrap_or(Value::Null);
            let message = error.get("message").and_then(Value::as_str).filter(|m| !m.is_empty()).map(String::from);
            let mut body = error_body(&message.unwrap_or_else(|| format!("Claude trả HTTP {}.", res.status)), "upstream_error");
            if let (Some(e), Some(kind)) = (body.get_mut("error"), error.get("type")) {
                e.set("code", kind.clone());
            }
            body
        };
        http::respond(client, res.status, &head, answer.to_json().as_bytes()).map_err(io)
    }
}

fn ignored_json(cat: &Catalog) -> Value {
    Value::Arr(cat.ignored.iter().map(|(id, reason)| {
        Value::obj().with("id", id.as_deref().map(Value::str).unwrap_or(Value::Null)).with("reason", Value::str(reason))
    }).collect())
}

fn models_of(cat: &Catalog, capability: Option<&str>) -> Value {
    let mut data = Vec::new();
    for p in cat.providers.iter().filter(|p| p.plugged) {
        for m in &p.models {
            if capability.is_some_and(|c| !m.capabilities.iter().any(|x| x == c)) {
                continue;
            }
            data.push(Value::obj()
                .with("id", Value::str(&m.id))
                .with("object", Value::str("model"))
                .with("owned_by", Value::str(&p.id))
                .with("mode", Value::str(&p.mode))
                .with("capabilities", Value::strs(&m.capabilities)));
        }
    }
    Value::obj().with("object", Value::str("list")).with("data", Value::Arr(data))
}

/// The models that cannot chat (they embed, rank, listen or speak): the port only has a chat address, so the page does
/// not offer them. oMLX says the kind; Ollama's list has only names.
fn silent_of(doc: &Value, ids: &[String]) -> Vec<String> {
    let list = doc.get("data").and_then(Value::as_arr);
    ids.iter().filter(|id| {
        let kind = list.and_then(|l| l.iter().find(|m| m.get("id").and_then(Value::as_str) == Some(id.as_str())))
            .and_then(|m| m.get("model_type")).and_then(Value::as_str).filter(|k| !k.is_empty());
        match kind {
            Some(k) => k != "llm" && k != "vlm",
            None => {
                let low = id.to_lowercase();
                ["embed", "rerank", "bge-"].iter().any(|w| low.contains(w))
            }
        }
    }).cloned().collect()
}

/// All model ids, the free ones (zero price or a ":free" name) and the text-only chat ones, each sorted and unique.
fn live_lists(doc: &Value) -> (Vec<String>, Vec<String>, Vec<String>) {
    let empty = Vec::new();
    let list = doc.get("data").and_then(Value::as_arr).or_else(|| doc.get("models").and_then(Value::as_arr)).unwrap_or(&empty);
    let id_of = |m: &Value| -> Option<String> {
        match m {
            Value::Str(s) => Some(s.clone()),
            _ => m.get("id").filter(|v| v.truthy()).or_else(|| m.get("name")).and_then(Value::as_str).filter(|s| !s.is_empty()).map(String::from),
        }
    };
    let zero = |v: Option<&Value>| v.is_some_and(|v| !matches!(v, Value::Null) && v.as_str() != Some("") && v.number() == 0.0);
    let sorted = |mut v: Vec<String>| {
        v.sort();
        v.dedup();
        v
    };
    let ids = sorted(list.iter().filter_map(id_of).collect());
    let free = sorted(list.iter().filter(|m| m.is_obj()).filter(|m| {
        let price = m.get("pricing");
        (zero(price.and_then(|p| p.get("prompt"))) && zero(price.and_then(|p| p.get("completion"))))
            || id_of(m).is_some_and(|id| id.ends_with(":free"))
    }).filter_map(id_of).collect());
    let chat = sorted(list.iter().filter(|m| {
        m.get("architecture").and_then(|a| a.get("output_modalities")).and_then(Value::as_arr)
            .is_some_and(|o| o.len() == 1 && o[0].as_str() == Some("text"))
    }).filter_map(id_of).collect());
    (ids, free, chat)
}

#[cfg(test)]
#[path = "ai_port_tests.rs"]
mod port_tests;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn live_model_lists() {
        let doc = json::parse(r#"{"data":[
            {"id":"b/x","pricing":{"prompt":"0","completion":"0"},"architecture":{"output_modalities":["text"]}},
            {"id":"a/y:free","architecture":{"output_modalities":["text","image"]}},
            {"id":"c/z","pricing":{"prompt":"0.1","completion":"0"}},"plain",{"name":"named"},{"id":""}]}"#).unwrap();
        let (ids, free, chat) = live_lists(&doc);
        assert_eq!(ids, ["a/y:free", "b/x", "c/z", "named", "plain"]);
        assert_eq!(free, ["a/y:free", "b/x"]);
        assert_eq!(chat, ["b/x"]);
        let doc = json::parse(r#"{"data":[{"id":"bge-m3:latest"},{"id":"gemma-chat","model_type":"vlm"},{"id":"qwen3-embedding:0.6b"},
            {"id":"embed-story","model_type":"llm"},{"id":"judge","model_type":"reranker"}]}"#).unwrap();
        assert_eq!(silent_of(&doc, &live_lists(&doc).0), ["bge-m3:latest", "judge", "qwen3-embedding:0.6b"]);
    }

    #[test]
    fn live_asks_once_for_callers_at_the_same_time() {
        use std::io::Write;
        use std::sync::atomic::{AtomicUsize, Ordering};
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let mut p = catalog::builtin().into_iter().find(|p| p.id == "local").unwrap();
        p.base_url = format!("http://{}", listener.local_addr().unwrap());
        let asked = Arc::new(AtomicUsize::new(0));
        let seen = asked.clone();
        std::thread::spawn(move || {
            for c in listener.incoming() {
                let mut c = c.unwrap();
                seen.fetch_add(1, Ordering::SeqCst);
                let _ = c.read(&mut [0u8; 4096]);
                std::thread::sleep(Duration::from_millis(80));
                let _ = c.write_all(b"HTTP/1.1 200 OK\r\ncontent-length: 21\r\nconnection: close\r\n\r\n{\"data\":[{\"id\":\"m\"}]}");
            }
        });
        let ai = Ai::new(4400);
        let oks = std::thread::scope(|s| {
            let jobs: Vec<_> = (0..4).map(|_| s.spawn(|| ai.live_cached(&p).get("ok").is_some_and(Value::is_true))).collect();
            jobs.into_iter().map(|j| j.join().unwrap()).collect::<Vec<_>>()
        });
        assert_eq!(oks, [true; 4]);
        assert_eq!(asked.load(Ordering::SeqCst), 1);
    }

    #[test]
    fn a_key_stays_with_the_address_it_was_given_for() {
        let dir = std::env::temp_dir().join(format!("now-key-test-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let file = dir.join("ai.json");
        let mut ai = Ai::new(4400);
        let at = file.clone();
        ai.file = Box::new(move || at.clone());
        ai.env = Box::new(|_| None);

        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let post = |path: &str, body: &str| {
            let _caller = TcpStream::connect(listener.local_addr().unwrap()).unwrap();
            let (mut server, _) = listener.accept().unwrap();
            let headers = vec![("Content-Length".to_string(), body.len().to_string())];
            let head = Head { method: "POST".into(), target: path.into(), version: "HTTP/1.1".into(), headers };
            assert!(ai.route(&head, path, body.as_bytes(), &mut server, &mut false).is_ok(), "{path}");
        };
        let held = || {
            let p = ai.load().providers.into_iter().find(|p| p.id == "groq").unwrap();
            assert_eq!(ai.key_state(&p).0, ai.key_value(&p).is_some());
            ai.key_value(&p)
        };
        let give = |key: &str| post("/api/ai/keys", &format!(r#"{{"provider":"groq","apiKey":"{key}"}}"#));
        let (home, elsewhere) = (r#"{"baseUrl":"https://api.groq.com/openai/v1/"}"#, r#"{"baseUrl":"http://127.0.0.1:9/v1"}"#);

        give("fake");
        post("/api/ai/nodes/groq", r#"{"vault":"X"}"#);
        post("/api/ai/nodes/groq", home);
        assert_eq!(held().as_deref(), Some("fake"), "same address: kept");
        post("/api/ai/nodes/groq", elsewhere);
        post("/api/ai/nodes/groq", home);
        assert_eq!(held(), None, "there and back: still forgotten");

        give("fake");
        catalog::update_node(&file, "groq", &json::parse(elsewhere).unwrap()).unwrap(); // as MCP or a text editor would
        assert_eq!(held(), None);
        give("new");
        assert_eq!(held().as_deref(), Some("new"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn one_anthropic_version() {
        let mut p = catalog::builtin().into_iter().find(|p| p.id == "claude").unwrap();
        for v in [None, Some(String::new())] {
            p.api_version = v;
            assert_eq!(anthropic_version(&p), catalog::ANTHROPIC_VERSION);
        }
        p.api_version = Some("2023-06-01".into());
        assert_eq!(anthropic_version(&p), "2023-06-01");
    }
}
