//! The AI port (src/ai/proxy.js, keys.js, openai.js, anthropic.js, sse.js): one OpenAI-style door in front of
//! OpenRouter, Groq, Claude and local servers, plus the routes the app uses to manage them.
//! Keys pushed by the app live only in this process's memory; environment variables are the other source.
//! A key in memory belongs to the address its provider had when the key came: once that address changes, through
//! this port, MCP or the file itself, the key is forgotten, so it never goes to an address it was not given for.

use crate::catalog::{self, Catalog, Provider};
use crate::http::{self, BodyError, Chunked, Head};
use crate::json::{self, num, Value};
use crate::upstream::{self, Failure, Request};
use std::collections::HashMap;
use std::io::{self, Read};
use std::net::TcpStream;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const BODY_LIMIT: usize = 1_000_000;
const LIVE_MS: u64 = 4000;
const LIVE_CAP: usize = 3000;
const LIVE_TTL_MS: u64 = 60 * 60_000;
const LIVE_RETRY_MS: u64 = 5 * 60_000;

pub fn is_ai_path(path: &str) -> bool {
    path == "/v1" || path.starts_with("/v1/") || path == "/api/ai" || path.starts_with("/api/ai/")
}

pub struct Ai {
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
fn error_body(message: &str, kind: &str) -> Value {
    Value::obj().with("error", Value::obj().with("message", Value::str(message)).with("type", Value::str(kind)))
}

impl Ai {
    pub fn new(port: u16) -> Ai {
        Ai {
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
                send(client, status, &error_body(&message, kind))
            }
        }
    }

    fn body(&self, head: &Head, early: &[u8], client: &mut TcpStream) -> Result<Value, Exposed> {
        let raw = match http::read_body(client, head, early, BODY_LIMIT) {
            Ok(b) => b,
            Err(BodyError::TooLarge) => return Err(exposed(413, "Nội dung yêu cầu quá lớn.", "proxy_error")),
            Err(BodyError::Io(_)) => return Err(exposed(400, "Body không phải JSON.", "bad_request")),
        };
        let text = String::from_utf8_lossy(&raw);
        let text = if text.is_empty() { "{}" } else { &text };
        json::parse(text).map_err(|_| exposed(400, "Body không phải JSON.", "bad_request"))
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
            "/v1/chat/completions" => {
                only("POST", "POST.")?;
                self.chat(head, early, client, started)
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
        let req = Request { method: "GET", url: &url, headers, body: None, timeout: Duration::from_millis(LIVE_MS) };
        let mut res = match upstream::send(&req) {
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

    // ── Chat ─────────────────────────────────────────────────────────────────────────────────────────

    fn chat(&self, head: &Head, early: &[u8], client: &mut TcpStream, started: &mut bool) -> Answer {
        let mut body = self.object(head, early, client)?;
        let model = body.get("model").and_then(Value::as_str).filter(|m| !m.is_empty()).map(String::from);
        let model = model.ok_or_else(|| exposed(400, "Thiếu model.", "bad_request"))?;
        let cat = self.load();
        let found = catalog::find_model(&cat, &model)
            .ok_or_else(|| exposed(404, format!("Không có model \"{model}\". Xem GET /v1/models."), "model_not_found"))?;
        let p = found.provider;
        if !self.key_state(p).0 {
            let env = p.api_key_env.clone().unwrap_or_else(|| "undefined".into());
            return Err(exposed(401, format!("Thiếu khóa cho {}. Đặt {env}, hoặc POST /api/ai/keys từ app.", p.id), "missing_key"));
        }
        let timeout = Duration::from_millis(if p.mode == "local" { 180_000 } else { 120_000 });
        let key = self.key_value(p);
        let io = |_: io::Error| exposed(500, "Cổng AI gặp lỗi nội bộ.", "proxy_error");

        if p.adapter == "anthropic" {
            let converted = to_anthropic_body(&body, &found.upstream).map_err(|e| exposed(400, e, "bad_request"))?;
            let stream = converted.get("stream").is_some_and(Value::is_true);
            let mut headers = vec![("content-type".to_string(), "application/json".to_string())];
            headers.push(("x-api-key".into(), key.unwrap_or_default()));
            headers.push(("anthropic-version".into(), anthropic_version(p)));
            let url = format!("{}/v1/messages", p.base_url);
            let req = Request { method: "POST", url: &url, headers, body: Some(converted.to_json()), timeout };
            let mut res = match upstream::send(&req) {
                Ok(r) => r,
                Err(Failure::Timeout) => return send(client, 504, &error_body("Claude không trả lời kịp.", "timeout")).map_err(io),
                Err(Failure::Unreachable) => return send(client, 502, &error_body("Không nối được tới Claude.", "upstream_unreachable")).map_err(io),
            };
            if !res.ok() {
                let raw = res.read_all().unwrap_or_default();
                let message = json::parse(&String::from_utf8_lossy(&raw))
                    .ok()
                    .and_then(|v| v.get("error").and_then(|e| e.get("message")).filter(|m| m.truthy()).and_then(|m| m.as_str().map(String::from)))
                    .unwrap_or_else(|| format!("Claude trả HTTP {}.", res.status));
                return send(client, res.status, &error_body(&message, "upstream_error")).map_err(io);
            }
            if stream {
                *started = true;
                let mut out = Chunked::start(client, 200, "text/event-stream; charset=utf-8").map_err(io)?;
                let mut pending = String::new();
                let mut bytes = Vec::new();
                let mut done_sent = false;
                let mut buf = [0u8; 8192];
                let counting = body.get("stream_options").and_then(|o| o.get("include_usage")).is_some_and(Value::is_true);
                let mut usage = Value::obj();
                let mut emit = |out: &mut Chunked<TcpStream>, events: Vec<(String, String)>, done_sent: &mut bool| -> io::Result<()> {
                    for (event, data) in events {
                        if counting {
                            usage_so_far(&mut usage, &data);
                        }
                        for line in anthropic_deltas(&event, &data, &found.public_id) {
                            if line == DONE {
                                if *done_sent {
                                    continue;
                                }
                                if matches!(&usage, Value::Obj(o) if !o.is_empty()) {
                                    out.send(format!("data: {}\n\n", usage_chunk(&usage, &found.public_id)).as_bytes())?;
                                }
                                *done_sent = true;
                            }
                            out.send(line.as_bytes())?;
                        }
                    }
                    Ok(())
                };
                loop {
                    let n = res.body.read(&mut buf).map_err(io)?;
                    if n == 0 {
                        break;
                    }
                    bytes.extend_from_slice(&buf[..n]);
                    // Only whole UTF-8 characters go into the text; a split one waits for its next bytes.
                    let valid = match std::str::from_utf8(&bytes) {
                        Ok(s) => s.len(),
                        Err(e) => e.valid_up_to(),
                    };
                    pending.push_str(std::str::from_utf8(&bytes[..valid]).unwrap_or(""));
                    bytes.drain(..valid);
                    let (events, rest) = pull_sse(&pending);
                    pending = rest;
                    emit(&mut out, events, &mut done_sent).map_err(io)?;
                }
                res.ended_well().map_err(io)?; // cut: close without the end, as Node does
                if !pending.trim().is_empty() {
                    let (events, _) = pull_sse(&format!("{pending}\n\n"));
                    emit(&mut out, events, &mut done_sent).map_err(io)?;
                }
                emit(&mut out, vec![("message_stop".into(), "{}".into())], &mut done_sent).map_err(io)?; // the end, if it never came
                return out.finish().map_err(io);
            }
            let raw = res.read_all().map_err(io)?;
            let reply = json::parse(&String::from_utf8_lossy(&raw)).map_err(|_| exposed(500, "Cổng AI gặp lỗi nội bộ.", "proxy_error"))?;
            return send(client, 200, &from_anthropic(&reply, &found.public_id)).map_err(io);
        }

        // OpenAI-style: the same body, with the provider's own model name.
        body.set("model", Value::str(&found.upstream));
        let stream = body.get("stream").is_some_and(Value::is_true);
        let mut headers = vec![("content-type".to_string(), "application/json".to_string())];
        if p.id == "openrouter" {
            headers.push(("x-title".into(), "Dev Buddy".into()));
        }
        if let Some(k) = key {
            headers.push(("authorization".into(), format!("Bearer {k}")));
        }
        let url = format!("{}/chat/completions", p.base_url);
        let req = Request { method: "POST", url: &url, headers, body: Some(body.to_json()), timeout };
        let mut res = match upstream::send(&req) {
            Ok(r) => r,
            Err(Failure::Timeout) => return send(client, 504, &error_body("Nguồn không trả lời kịp.", "timeout")).map_err(io),
            Err(Failure::Unreachable) => return send(client, 502, &error_body("Không nối được tới nguồn.", "upstream_unreachable")).map_err(io),
        };
        if stream && res.ok() && res.content_type.contains("text/event-stream") {
            *started = true;
            let mut out = Chunked::start(client, res.status, "text/event-stream; charset=utf-8").map_err(io)?;
            let mut buf = [0u8; 8192];
            loop {
                let n = res.body.read(&mut buf).map_err(io)?;
                if n == 0 {
                    break;
                }
                out.send(&buf[..n]).map_err(io)?;
            }
            res.ended_well().map_err(io)?;
            return out.finish().map_err(io);
        }
        let raw = res.read_all().map_err(io)?;
        let ctype = if res.content_type.is_empty() { "application/json; charset=utf-8".to_string() } else { res.content_type.clone() };
        http::respond(client, res.status, &[("Content-Type", &ctype), ("Cache-Control", "no-store")], &raw).map_err(io)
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

// ── Claude adapter (anthropic.js, sse.js) ────────────────────────────────────────────────────────────────

fn text_of(content: Option<&Value>) -> Result<String, String> {
    match content {
        Some(Value::Str(s)) => Ok(s.clone()),
        Some(Value::Arr(parts)) => {
            let mut text = String::new();
            for part in parts {
                match part {
                    Value::Str(s) => text.push_str(s),
                    p if p.get("type").and_then(Value::as_str) == Some("text") && p.get("text").and_then(Value::as_str).is_some() => {
                        text.push_str(p.get("text").and_then(Value::as_str).unwrap_or(""))
                    }
                    _ => return Err("Adapter Claude hiện chỉ nhận nội dung chữ.".into()),
                }
            }
            Ok(text)
        }
        _ => Err("content không đọc được".into()),
    }
}

pub fn to_anthropic_body(openai: &Value, upstream_model: &str) -> Result<Value, String> {
    let messages = openai.get("messages").and_then(Value::as_arr).ok_or("Thiếu messages.")?;
    let mut system: Vec<String> = Vec::new();
    let mut out: Vec<(String, String)> = Vec::new();
    for m in messages {
        let role = m.get("role");
        let text = text_of(m.get("content"))?;
        let role_s = role.and_then(Value::as_str);
        if role_s == Some("system") {
            if !text.is_empty() {
                system.push(text);
            }
            continue;
        }
        let Some(role_s) = role_s.filter(|r| *r == "user" || *r == "assistant") else {
            let shown = match role {
                None => "undefined".to_string(),
                Some(Value::Str(s)) => s.clone(),
                Some(Value::Obj(_)) => "[object Object]".to_string(),
                Some(v) => v.to_json(), // null, numbers, booleans read the same; arrays are rare enough
            };
            return Err(format!("Role \"{shown}\" không dùng được với Claude."));
        };
        if text.is_empty() {
            continue;
        }
        match out.last_mut() {
            Some((r, c)) if r == role_s => {
                c.push('\n');
                c.push_str(&text);
            }
            _ => out.push((role_s.into(), text)),
        }
    }
    if out.first().map(|(r, _)| r.as_str()) != Some("user") {
        return Err("Claude cần tin nhắn đầu là user.".into());
    }
    let max = openai.get("max_tokens").map(Value::number).filter(|n| *n > 0.0).unwrap_or(4000.0);
    let mut body = Value::obj()
        .with("model", Value::str(upstream_model))
        .with("max_tokens", num(max))
        .with("messages", Value::Arr(out.into_iter().map(|(r, c)| Value::obj().with("role", Value::str(r)).with("content", Value::str(c))).collect()));
    if !system.is_empty() {
        body.set("system", Value::str(system.join("\n\n")));
    }
    if openai.get("stream").is_some_and(Value::is_true) {
        body.set("stream", Value::Bool(true));
    }
    let rf = openai.get("response_format");
    if rf.and_then(|r| r.get("type")).and_then(Value::as_str) == Some("json_schema") {
        if let Some(schema) = rf.and_then(|r| r.get("json_schema")).and_then(|j| j.get("schema")).filter(|s| matches!(s, Value::Obj(_) | Value::Arr(_))) {
            body.set("output_config", Value::obj().with("format", Value::obj().with("type", Value::str("json_schema")).with("schema", schema.clone())));
        }
    }
    Ok(body)
}

pub fn from_anthropic(reply: &Value, public_model: &str) -> Value {
    let empty = Vec::new();
    let blocks = reply.get("content").and_then(Value::as_arr).unwrap_or(&empty);
    let text: String = blocks.iter().filter(|b| b.get("type").and_then(Value::as_str) == Some("text"))
        .map(|b| b.get("text").and_then(Value::as_str).unwrap_or("")).collect();
    let finish = match reply.get("stop_reason").and_then(Value::as_str) {
        Some("max_tokens") => "length",
        Some("refusal") => "content_filter",
        _ => "stop",
    };
    let id = reply.get("id").filter(|v| v.truthy()).cloned().unwrap_or_else(|| Value::str("chatcmpl-local"));
    let out = Value::obj()
        .with("id", id)
        .with("object", Value::str("chat.completion"))
        .with("model", Value::str(public_model))
        .with("choices", Value::Arr(vec![Value::obj()
            .with("index", Value::int(0))
            .with("message", Value::obj().with("role", Value::str("assistant")).with("content", Value::str(text)))
            .with("finish_reason", Value::str(finish))]));
    match reply.get("usage") {
        Some(u) if u.is_obj() => out.with("usage", openai_usage(u)),
        _ => out,
    }
}

const DONE: &str = "data: [DONE]\n\n";

/// Claude's token counts the OpenAI way: the prompt includes what was read from and written to the cache.
fn openai_usage(u: &Value) -> Value {
    let n = |k: &str| u.get(k).map(Value::number).filter(|v| v.is_finite() && *v > 0.0).unwrap_or(0.0);
    let read = n("cache_read_input_tokens");
    let input = n("input_tokens") + read + n("cache_creation_input_tokens");
    let output = n("output_tokens");
    Value::obj()
        .with("prompt_tokens", num(input))
        .with("completion_tokens", num(output))
        .with("total_tokens", num(input + output))
        .with("prompt_tokens_details", Value::obj().with("cached_tokens", num(read)))
}

/// Adds the counts of message_start and message_delta; a later event replaces the numbers of an earlier one.
fn usage_so_far(all: &mut Value, data: &str) {
    if !data.contains("\"usage\"") {
        return;
    }
    let Ok(v) = json::parse(data) else { return };
    if let Some(Value::Obj(fields)) = v.get("usage").or_else(|| v.get("message").and_then(|m| m.get("usage"))) {
        for (k, n) in fields {
            all.set(k, n.clone());
        }
    }
}

/// The last piece of a stream, with the counts and no choices, as OpenAI sends it.
fn usage_chunk(usage: &Value, model: &str) -> String {
    Value::obj()
        .with("id", Value::str("chatcmpl-local"))
        .with("object", Value::str("chat.completion.chunk"))
        .with("model", Value::str(model))
        .with("choices", Value::Arr(vec![]))
        .with("usage", openai_usage(usage))
        .to_json()
}

/// Whole events out of an SSE buffer, and what is left over.
pub fn pull_sse(buffer: &str) -> (Vec<(String, String)>, String) {
    let text = buffer.replace("\r\n", "\n");
    let mut parts: Vec<&str> = text.split("\n\n").collect();
    let rest = parts.pop().unwrap_or("").to_string();
    let mut events = Vec::new();
    for block in parts {
        let mut event = "message".to_string();
        let mut data = Vec::new();
        for line in block.split('\n') {
            if line.is_empty() || line.starts_with(':') {
                continue;
            }
            if let Some(v) = line.strip_prefix("event:") {
                event = v.trim().to_string();
            } else if let Some(v) = line.strip_prefix("data:") {
                data.push(v.strip_prefix(' ').unwrap_or(v).to_string());
            }
        }
        if !data.is_empty() {
            events.push((event, data.join("\n")));
        }
    }
    (events, rest)
}

fn openai_chunk(text: &str, model: &str) -> String {
    Value::obj()
        .with("id", Value::str("chatcmpl-local"))
        .with("object", Value::str("chat.completion.chunk"))
        .with("model", Value::str(model))
        .with("choices", Value::Arr(vec![Value::obj()
            .with("index", Value::int(0))
            .with("delta", Value::obj().with("content", Value::str(text)))
            .with("finish_reason", Value::Null)]))
        .to_json()
}

pub fn anthropic_deltas(event: &str, data: &str, model: &str) -> Vec<String> {
    let Ok(v) = json::parse(data) else { return vec![] };
    let kind = v.get("type").and_then(Value::as_str);
    let delta = v.get("delta");
    if kind == Some("content_block_delta") && delta.and_then(|d| d.get("type")).and_then(Value::as_str) == Some("text_delta") {
        if let Some(t) = delta.and_then(|d| d.get("text")).and_then(Value::as_str).filter(|t| !t.is_empty()) {
            return vec![format!("data: {}\n\n", openai_chunk(t, model))];
        }
    }
    if kind == Some("message_stop") || event == "message_stop" {
        return vec![DONE.into()];
    }
    vec![]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn claude_body() {
        let req = json::parse(r#"{"model":"claude-haiku-5-5","max_tokens":"200","stream":true,
            "messages":[{"role":"system","content":"Be brief."},{"role":"user","content":"Hi"},{"role":"user","content":[{"type":"text","text":"there"}]}],
            "response_format":{"type":"json_schema","json_schema":{"schema":{"type":"object"}}}}"#).unwrap();
        assert_eq!(
            to_anthropic_body(&req, "up").unwrap().to_json(),
            r#"{"model":"up","max_tokens":200,"messages":[{"role":"user","content":"Hi\nthere"}],"system":"Be brief.","stream":true,"output_config":{"format":{"type":"json_schema","schema":{"type":"object"}}}}"#
        );
        let bad = |s: &str| to_anthropic_body(&json::parse(s).unwrap(), "m").err().unwrap();
        assert_eq!(bad(r#"{}"#), "Thiếu messages.");
        assert_eq!(bad(r#"{"messages":[{"role":"tool","content":"x"}]}"#), "Role \"tool\" không dùng được với Claude.");
        assert_eq!(bad(r#"{"messages":[{"content":"x"}]}"#), "Role \"undefined\" không dùng được với Claude.");
        assert_eq!(bad(r#"{"messages":[{"role":"assistant","content":"x"}]}"#), "Claude cần tin nhắn đầu là user.");
        assert_eq!(bad(r#"{"messages":[{"role":"user","content":[{"type":"image"}]}]}"#), "Adapter Claude hiện chỉ nhận nội dung chữ.");
    }

    #[test]
    fn claude_reply_and_stream() {
        let r = json::parse(r#"{"id":"msg_1","content":[{"type":"text","text":"a"},{"type":"tool_use"},{"type":"text","text":"b"}],"stop_reason":"max_tokens"}"#).unwrap();
        assert_eq!(from_anthropic(&r, "pub").to_json(),
            r#"{"id":"msg_1","object":"chat.completion","model":"pub","choices":[{"index":0,"message":{"role":"assistant","content":"ab"},"finish_reason":"length"}]}"#);
        let r = json::parse(r#"{"content":[],"usage":{"input_tokens":10,"cache_read_input_tokens":5,"cache_creation_input_tokens":2,"output_tokens":3}}"#).unwrap();
        assert_eq!(from_anthropic(&r, "pub").get("usage").unwrap().to_json(),
            r#"{"prompt_tokens":17,"completion_tokens":3,"total_tokens":20,"prompt_tokens_details":{"cached_tokens":5}}"#);
        let mut u = Value::obj();
        usage_so_far(&mut u, r#"{"type":"message_start","message":{"usage":{"input_tokens":9,"output_tokens":1}}}"#);
        usage_so_far(&mut u, r#"{"type":"message_delta","usage":{"output_tokens":7}}"#);
        assert_eq!(usage_chunk(&u, "m"),
            r#"{"id":"chatcmpl-local","object":"chat.completion.chunk","model":"m","choices":[],"usage":{"prompt_tokens":9,"completion_tokens":7,"total_tokens":16,"prompt_tokens_details":{"cached_tokens":0}}}"#);
        let (events, rest) = pull_sse("event: content_block_delta\r\ndata: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"Xin\"}}\r\n\r\n: ping\n\nevent: message_stop\ndata: {\"type\":\"message_stop\"}\n\npart");
        assert_eq!(rest, "part");
        assert_eq!(events.len(), 2);
        assert_eq!(anthropic_deltas(&events[0].0, &events[0].1, "m"),
            vec!["data: {\"id\":\"chatcmpl-local\",\"object\":\"chat.completion.chunk\",\"model\":\"m\",\"choices\":[{\"index\":0,\"delta\":{\"content\":\"Xin\"},\"finish_reason\":null}]}\n\n".to_string()]);
        assert_eq!(anthropic_deltas(&events[1].0, &events[1].1, "m"), vec!["data: [DONE]\n\n".to_string()]);
    }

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
